import SwiftUI

/// Corner radii (HANDOFF §4 and HANDOFF-2 §4).
public enum GNRadius {
    public static let chip: CGFloat = 4
    public static let menuItem: CGFloat = 6
    public static let control: CGFloat = 7
    public static let field: CGFloat = 8
    public static let row: CGFloat = 9
    public static let card: CGFloat = 12
    public static let sheet: CGFloat = 14
    public static let toast: CGFloat = 22
}

/// Spacing scale.
public enum GNSpacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

/// Fixed control sizes from the design.
public enum GNSize {
    public static let spool: CGFloat = 40
    public static let spoolActiveRing: CGFloat = 50
    public static let rail: CGFloat = 76
    public static let iconButton: CGFloat = 28
    public static let sendButton: CGFloat = 32
    public static let popup: CGFloat = 28
    public static let chip: CGFloat = 22
    public static let menuItem: CGFloat = 28
    public static let settingsRow: CGFloat = 44
    public static let switchWidth: CGFloat = 36
    public static let switchHeight: CGFloat = 22
    public static let toastWidth: CGFloat = 320
    public static let toastHeight: CGFloat = 44
}

/// One drop shadow layer.
public struct GNShadow: Hashable, Sendable {
    public var opacity: Double
    public var radius: CGFloat
    public var x: CGFloat
    public var y: CGFloat

    public init(opacity: Double, radius: CGFloat, x: CGFloat = 0, y: CGFloat) {
        self.opacity = opacity
        self.radius = radius
        self.x = x
        self.y = y
    }

    /// Menus, popovers and sheets: `0 12 32` at 35% plus `0 2 6` at 20% (HANDOFF-2 §4).
    public static let overlay: [GNShadow] = [
        GNShadow(opacity: 0.35, radius: 16, y: 12),
        GNShadow(opacity: 0.20, radius: 3, y: 2),
    ]

    /// Toast: `0 10 28` at 45% (HANDOFF-3 §2.1).
    public static let toast: [GNShadow] = [GNShadow(opacity: 0.45, radius: 14, y: 10)]
}

extension View {
    /// Applies shadow layers. SwiftUI's radius is the blur sigma, which is half of the CSS-style blur
    /// used in the design file; the layers above already carry the halved values.
    public func gnShadows(_ layers: [GNShadow]) -> some View {
        layers.reduce(AnyView(self)) { view, layer in
            AnyView(view.shadow(color: .black.opacity(layer.opacity), radius: layer.radius, x: layer.x, y: layer.y))
        }
    }
}

/// Type scale (HANDOFF §5) in SF Pro and SF Mono.
public enum GNFont {
    /// Conversation subject, 22 / 600.
    public static let subject = Font.system(size: 22, weight: .semibold)
    /// Pane and column titles, 15 / 600.
    public static let title = Font.system(size: 15, weight: .semibold)
    /// Sender of an unread message, 13.5 / 700.
    public static let senderUnread = Font.system(size: 13.5, weight: .bold)
    /// Sender of a read message, 13.5 / 500.
    public static let senderRead = Font.system(size: 13.5, weight: .medium)
    /// Message body, 14. Pair with `bodyLineSpacing` for the 1.5 line height.
    public static let body = Font.system(size: 14)
    /// Labels and controls, 13 / 500.
    public static let control = Font.system(size: 13, weight: .medium)
    /// Hints and captions, 12.
    public static let hint = Font.system(size: 12)
    /// Times, counts and sizes, SF Mono 11.
    public static let mono = Font.system(size: 11, design: .monospaced)
    /// Counter pills, SF Mono 10 / 600.
    public static let counter = Font.system(size: 10, weight: .semibold, design: .monospaced)

    /// Extra line spacing that turns SF Pro 14 into a 1.5 line height.
    public static let bodyLineSpacing: CGFloat = 4
}
