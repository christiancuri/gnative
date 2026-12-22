import Foundation
import Synchronization

/// A fake revoke endpoint behind a URLSession. For each call it notes how many `users.stop` calls the fake mailboxes had already seen,
/// which proves the order "stop the watch, then revoke".
final class RevokeRecorder: Sendable {
    struct Call: Sendable, Equatable {
        var token: String
        var stopsSoFar: Int
    }

    private final class Log: Sendable {
        let calls = Mutex<[Call]>([])
    }

    let server: StubServer
    private let log = Log()

    init(gmails: [String: FakeGmail]) {
        let log = log
        server = StubServer { request in
            // The session also serves token refreshes; only the revoke endpoint counts.
            guard request.path.hasSuffix("/revoke") else { return StubResponse(status: 200) }
            let stops = gmails.values.reduce(0) { total, gmail in total + gmail.with { $0.stops } }
            let token = request.bodyText.replacingOccurrences(of: "token=", with: "")
            log.calls.withLock { $0.append(Call(token: token, stopsSoFar: stops)) }
            return StubResponse(status: 200)
        }
    }

    var recorded: [Call] { log.calls.withLock { $0 } }
}
