import Foundation
import os

/// The app's loggers. One subsystem, one category per area, so the log can be read with
/// `log show --predicate 'subsystem == "dev.christiancuri.gnative"'` (add `--info` to see the info level).
///
/// Nothing from a mailbox goes in: no subjects, addresses or bodies. Ids are logged as `tag(_:)` (a short hash), counts and durations as
/// they are, and errors as `errorText(_:)` (type and status, never the message).
public enum GNLog {
    public static let subsystem = "dev.christiancuri.gnative"

    /// Sync cycles, status changes, actions.
    public static let sync = Logger(subsystem: subsystem, category: "sync")
    /// Mailbox pages and the full-thread fetches behind the reader.
    public static let pages = Logger(subsystem: subsystem, category: "pages")
    /// The background download of bodies.
    public static let prefetch = Logger(subsystem: subsystem, category: "prefetch")
    /// Waits for the Gmail quota.
    public static let quota = Logger(subsystem: subsystem, category: "quota")
    /// The footer and other state the window derives.
    public static let ui = Logger(subsystem: subsystem, category: "ui")

    /// A stable 8-hex-digit tag for an id (FNV-1a), enough to follow one thread through the log without writing the id itself.
    public static func tag(_ id: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in id.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return String(hash, radix: 16).leftPadded(to: 8)
    }

    /// The kind of an error, without its message (which can quote the mailbox): the type name.
    public static func errorKind(_ error: any Error) -> String {
        error is CancellationError ? "cancelled" : String(describing: type(of: error))
    }
}

private extension String {
    func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}
