import AppKit
import Foundation
import GNCore

/// Unread counts for the Dock badge and the menu bar: the total and each account's.
public struct UnreadSummary: Hashable, Sendable {
    public var perAccount: [AccountID: Int]

    public init(perAccount: [AccountID: Int] = [:]) {
        self.perAccount = perAccount
    }

    public var total: Int { perAccount.values.reduce(0, +) }
}

public protocol BadgeSink: Sendable {
    func update(_ summary: UnreadSummary) async
}

/// The Dock tile badge: the total, hidden at zero.
public struct DockBadgeSink: BadgeSink {
    public init() {}

    public func update(_ summary: UnreadSummary) async {
        await MainActor.run {
            NSApplication.shared.dockTile.badgeLabel = summary.total > 0 ? String(summary.total) : nil
        }
    }
}

public struct NoBadge: BadgeSink {
    public init() {}
    public func update(_ summary: UnreadSummary) async {}
}
