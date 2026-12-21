import Foundation
@testable import GNPush
import os

/// An in-process relay: a script of what each connection attempt gets.
enum RelayPlan {
    case reject(status: Int, retryAfter: TimeInterval?)
    case offline
    case accept(frames: [String], autoPong: Bool = false)
}

final class FakeConnection: PushConnection {
    private let stream: AsyncThrowingStream<String, any Error>
    private let feed: AsyncThrowingStream<String, any Error>.Continuation
    private let autoPong: Bool
    let sent = Locked<[String]>([])
    let closedWith = Locked<Int?>(nil)

    init(frames: [String], autoPong: Bool) {
        (stream, feed) = AsyncThrowingStream<String, any Error>.makeStream()
        self.autoPong = autoPong
        for frame in frames { feed.yield(frame) }
    }

    func emit(_ frame: String) { feed.yield(frame) }
    func drop(code: Int?) { feed.finish(throwing: PushTransportError.closed(code: code)) }

    func receive() async throws -> String {
        var iterator = stream.makeAsyncIterator()
        guard let next = try await iterator.next() else { throw PushTransportError.closed(code: nil) }
        return next
    }

    func send(_ text: String) async throws {
        sent.withValue { $0.append(text) }
        if autoPong { feed.yield(Frames.testOK) }
    }

    func close(code: Int) async {
        closedWith.withValue { $0 = code }
        feed.finish(throwing: PushTransportError.closed(code: code))
    }
}

/// A tiny lock so the fakes can be `Sendable` without `@unchecked`.
final class Locked<Value: Sendable>: Sendable {
    private let lock: OSAllocatedUnfairLock<Value>
    init(_ value: Value) { lock = OSAllocatedUnfairLock(initialState: value) }
    func withValue<R>(_ body: (inout Value) -> R) -> R { lock.withLockUnchecked { body(&$0) } }
    var value: Value { lock.withLock { $0 } }
}

struct Attempt: Sendable, Equatable {
    var url: URL
    var bearer: String
}

final class FakeRelay: PushTransport {
    private let plans: Locked<[RelayPlan]>
    let attempts = Locked<[Attempt]>([])
    let connections = Locked<[FakeConnection]>([])
    /// What a connection gets once the plans run out: it stays silent and open.
    init(_ plans: [RelayPlan]) { self.plans = Locked(plans) }

    func connect(url: URL, bearer: String) async throws -> any PushConnection {
        attempts.withValue { $0.append(Attempt(url: url, bearer: bearer)) }
        let plan = plans.withValue { $0.isEmpty ? RelayPlan.accept(frames: []) : $0.removeFirst() }
        switch plan {
        case let .reject(status, retryAfter): throw PushTransportError.rejected(status: status, retryAfter: retryAfter)
        case .offline: throw PushTransportError.network("offline")
        case let .accept(frames, autoPong):
            let connection = FakeConnection(frames: frames, autoPong: autoPong)
            connections.withValue { $0.append(connection) }
            return connection
        }
    }
}

enum Frames {
    static let ready = #"{"type":"ready","protocol":1}"#
    static let testOK = #"{"type":"test.ok"}"#
    static func changed(_ id: String) -> String { #"{"type":"gmail.changed","historyId":"\#(id)"}"# }
}

/// Records every signal the client emits.
actor SignalLog {
    private(set) var signals: [PushSignal] = []

    func start(_ stream: AsyncStream<PushSignal>) -> Task<Void, Never> {
        Task { for await signal in stream { self.append(signal) } }
    }

    private func append(_ signal: PushSignal) { signals.append(signal) }

    func wait(timeout: Duration = .seconds(5), until predicate: @Sendable ([PushSignal]) -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if predicate(signals) { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return predicate(signals)
    }

    var readyCount: Int { signals.filter { $0 == .ready }.count }
    var changes: [String] {
        signals.compactMap { if case let .changed(id) = $0 { id } else { nil } }
    }
    var stopReason: PushStopReason? {
        for signal in signals { if case let .state(.stopped(reason)) = signal { return reason } }
        return nil
    }
    var waits: [TimeInterval] {
        signals.compactMap { if case let .state(.waitingToRetry(after)) = $0 { after } else { nil } }
    }
}

/// Records the delays the client asks for and returns at once; delays of 1000 s or more never return (long timers).
final class TestSleeper: Sendable {
    let delays = Locked<[TimeInterval]>([])
    private let realPauses: [TimeInterval]

    /// `realPauses`: delays that really sleep 20 ms (to give the other side time to answer).
    init(realPauses: [TimeInterval] = []) { self.realPauses = realPauses }

    var sleep: PushClient.Sleeper {
        { [self] delay in
            delays.withValue { $0.append(delay) }
            if delay >= 1_000 { try await Task.sleep(for: .seconds(3_600)) }
            if realPauses.contains(delay) { try await Task.sleep(for: .milliseconds(20)) } else { await Task.yield() }
        }
    }
}

struct TokenLog {
    let calls = Locked<[Bool]>([])
    var provider: PushClient.TokenProvider {
        { [calls] force in
            calls.withValue { $0.append(force) }
            return "test-id-token"
        }
    }
}
