import AppKit
import Foundation
import Network
import os

public enum SystemEvent: Sendable, Equatable {
    /// The network path went from unsatisfied to satisfied, or its interfaces changed.
    case networkChanged
    case macWoke
}

/// Network and sleep/wake notifications, as a stream (`NWPathMonitor` and `NSWorkspace`).
public enum SystemEvents {
    // Holds the observer token only to hand it back to `removeObserver`, which is thread-safe; never otherwise touched.
    private final class ObserverToken: @unchecked Sendable {
        let value: any NSObjectProtocol
        init(_ value: any NSObjectProtocol) { self.value = value }
    }

    public static func stream() -> AsyncStream<SystemEvent> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            let last = OSAllocatedUnfairLock<NWPath.Status?>(initialState: nil)
            monitor.pathUpdateHandler = { path in
                let previous = last.withLock { state -> NWPath.Status? in
                    let old = state
                    state = path.status
                    return old
                }
                if path.status == .satisfied, previous != nil { continuation.yield(.networkChanged) }
            }
            monitor.start(queue: DispatchQueue(label: "gnative.push.path"))
            let wake = ObserverToken(NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
            ) { _ in continuation.yield(.macWoke) })
            continuation.onTermination = { _ in
                monitor.cancel()
                NSWorkspace.shared.notificationCenter.removeObserver(wake.value)
            }
        }
    }
}
