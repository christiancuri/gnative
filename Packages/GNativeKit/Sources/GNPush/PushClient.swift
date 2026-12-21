import Foundation

public struct PushConfig: Sendable {
    public var endpoint: PushEndpoint
    /// How often a `test` frame checks that the connection is alive (the relay sends no pings).
    public var keepaliveInterval: TimeInterval
    public var keepaliveTimeout: TimeInterval
    /// How long the relay has to send `ready` after the handshake.
    public var readyTimeout: TimeInterval

    public init(
        endpoint: PushEndpoint = PushEndpoint(),
        keepaliveInterval: TimeInterval = 30,
        keepaliveTimeout: TimeInterval = 10,
        readyTimeout: TimeInterval = 10
    ) {
        self.endpoint = endpoint
        self.keepaliveInterval = keepaliveInterval
        self.keepaliveTimeout = keepaliveTimeout
        self.readyTimeout = readyTimeout
    }
}

public enum PushState: Sendable, Equatable {
    case idle
    case connecting
    /// `ready` received.
    case connected
    case waitingToRetry(after: TimeInterval)
    case stopped(PushStopReason)
}

public enum PushSignal: Sendable, Equatable {
    case state(PushState)
    /// The relay accepted the connection: run a recovery sync (notices sent while offline are lost).
    case ready
    /// The mailbox changed up to this history id (a hint: sync from the stored id).
    case changed(historyID: String)
}

/// One WebSocket to the relay for one account, kept alive with backoff.
public actor PushClient {
    public typealias TokenProvider = @Sendable (_ forceRefresh: Bool) async throws -> String
    public typealias Sleeper = @Sendable (TimeInterval) async throws -> Void

    public nonisolated let signals: AsyncStream<PushSignal>
    private let continuation: AsyncStream<PushSignal>.Continuation
    private let accountHash: String
    private let deviceID: String
    private let config: PushConfig
    private let transport: any PushTransport
    private let token: TokenProvider
    private let sleeper: Sleeper
    private let now: @Sendable () -> Date
    private var policy: ReconnectPolicy

    private var runner: Task<Void, Never>?
    private var connection: (any PushConnection)?
    private var pause: Task<Void, any Error>?
    private var forceRefresh = false
    private var forcedReconnect = false
    private var sawReady = false
    private var sawPong = false
    private var stopRequested = false
    private var updateRequired = false

    public init(
        email: String,
        deviceID: String,
        config: PushConfig = PushConfig(),
        transport: any PushTransport = URLSessionPushTransport(),
        policy: ReconnectPolicy = ReconnectPolicy(),
        token: @escaping TokenProvider,
        sleeper: @escaping Sleeper = { try await Task.sleep(for: .seconds($0)) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        (signals, continuation) = AsyncStream<PushSignal>.makeStream(bufferingPolicy: .unbounded)
        accountHash = PushAccount.hash(email: email)
        self.deviceID = deviceID
        self.config = config
        self.transport = transport
        self.policy = policy
        self.token = token
        self.sleeper = sleeper
        self.now = now
    }

    // MARK: Control

    public func start() {
        guard runner == nil else { return }
        stopRequested = false
        runner = Task { [weak self] in
            await self?.run()
            await self?.runEnded()
        }
    }

    /// The loop ended by itself (the relay refused for good): `start()` may run it again.
    private func runEnded() {
        runner = nil
    }

    /// Closes the connection for good and finishes `signals`.
    public func stop() async {
        stopRequested = true
        runner?.cancel()
        pause?.cancel()
        await connection?.close(code: 1000)
        _ = await runner?.value
        runner = nil
        continuation.yield(.state(.stopped(.stopped)))
        continuation.finish()
    }

    /// The network changed or the Mac woke: drop the (possibly dead) connection and reconnect now, without backoff.
    public func reconnectNow() async {
        guard runner != nil, !stopRequested else { return }
        forcedReconnect = true
        if let connection {
            await connection.close(code: 1000)
        } else {
            pause?.cancel()
        }
    }

    // MARK: Loop

    private func run() async {
        while !Task.isCancelled, !stopRequested {
            continuation.yield(.state(.connecting))
            let decision = await attempt()
            guard !Task.isCancelled, !stopRequested else { return }
            switch decision {
            case let .stop(reason):
                continuation.yield(.state(.stopped(reason)))
                return
            case let .reconnect(delay, freshToken):
                forceRefresh = freshToken
                if forcedReconnect {
                    forcedReconnect = false
                    continue
                }
                if delay > 0 { await wait(delay) }
            }
        }
    }

    private func wait(_ delay: TimeInterval) async {
        continuation.yield(.state(.waitingToRetry(after: delay)))
        let sleeper = self.sleeper
        let task = Task { try await sleeper(delay) }
        pause = task
        _ = try? await task.value
        pause = nil
    }

    private func attempt() async -> ReconnectDecision {
        let bearer: String
        do {
            bearer = try await token(forceRefresh)
        } catch {
            return policy.onNetworkFailure()
        }
        let url = config.endpoint.url(accountHash: accountHash, deviceID: deviceID)
        let opened: any PushConnection
        do {
            opened = try await transport.connect(url: url, bearer: bearer)
        } catch let error as PushTransportError {
            return decide(for: error, uptime: 0)
        } catch {
            return policy.onNetworkFailure()
        }
        connection = opened
        sawReady = false
        sawPong = false
        let started = now()
        let watchdog = Task { [weak self] in await self?.watch(opened) }
        let ending = await read(opened)
        watchdog.cancel()
        connection = nil
        if updateRequired { return .stop(.updateRequired) }
        return decide(for: ending, uptime: now().timeIntervalSince(started))
    }

    private func decide(for error: PushTransportError, uptime: TimeInterval) -> ReconnectDecision {
        if forcedReconnect, case .closed = error { return .reconnect(delay: 0, freshToken: false) }
        switch error {
        case let .rejected(status, retryAfter): return policy.onRejected(status: status, retryAfter: retryAfter)
        case let .closed(code): return policy.onClose(code: code, uptime: uptime)
        case .network: return policy.onNetworkFailure()
        }
    }

    /// Reads frames until the connection ends; returns how.
    private func read(_ connection: any PushConnection) async -> PushTransportError {
        while true {
            do {
                let text = try await connection.receive()
                if await handle(text, on: connection) == false { return .closed(code: 1000) }
            } catch let error as PushTransportError {
                return error
            } catch {
                return .network(String(describing: error))
            }
        }
    }

    /// `false` ends the connection (an unsupported protocol version).
    private func handle(_ text: String, on connection: any PushConnection) async -> Bool {
        guard let message = PushCodec.decode(text) else { return true }
        switch message {
        case let .ready(version):
            if version > PushCodec.supportedProtocol {
                updateRequired = true
                await connection.close(code: 1000)
                return false
            }
            sawReady = true
            policy.markReady()
            forceRefresh = false
            continuation.yield(.state(.connected))
            continuation.yield(.ready)
        case let .changed(historyID):
            continuation.yield(.changed(historyID: historyID))
        case .testOK:
            sawPong = true
        case .error, .unknown:
            break
        }
        return true
    }

    /// Closes a connection that never says `ready` or stops answering `test`.
    private func watch(_ connection: any PushConnection) async {
        do {
            try await sleeper(config.readyTimeout)
            guard sawReady else { return await connection.close(code: 1000) }
            while !Task.isCancelled {
                try await sleeper(config.keepaliveInterval)
                sawPong = false
                try await connection.send(PushCodec.testFrame)
                try await sleeper(config.keepaliveTimeout)
                guard sawPong else { return await connection.close(code: 1000) }
            }
        } catch {
            return
        }
    }
}
