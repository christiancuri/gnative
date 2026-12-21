import SwiftUI

/// Small chip, 22 px high. With `dot` it is the account chip (coloured dot plus name).
public struct GNChip: View {
    private let title: String
    private let dot: AccountTint?

    public init(_ title: String, dot: AccountTint? = nil) {
        self.title = title
        self.dot = dot
    }

    public var body: some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot.color).frame(width: 8, height: 8) }
            Text(title).font(GNFont.control).foregroundStyle(GNToken.text2.color)
        }
        .padding(.horizontal, 9)
        .frame(height: GNSize.chip)
        .background(GNToken.bgRaised.color, in: Capsule())
        .overlay(Capsule().strokeBorder(GNToken.border.color))
    }
}

/// Key-style chip ("E", "⌘Z"): 22 px high rounded square.
public struct GNKeyChip: View {
    private let key: String

    public init(_ key: String) {
        self.key = key
    }

    public var body: some View {
        Text(key)
            .font(GNFont.control)
            .foregroundStyle(GNToken.text.color)
            .padding(.horizontal, 6)
            .frame(minWidth: GNSize.chip, minHeight: GNSize.chip)
            .overlay(RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous).strokeBorder(GNToken.text2.color))
    }
}

/// Toast: 320×44 pill with the account dot, text, an optional action and a countdown ring.
/// `countdown` is the remaining fraction (1 → 0), shown as a ring that empties in the account colour.
public struct GNToast: View {
    private let message: String
    private let tint: AccountTint?
    private let actionTitle: String?
    private let shortcut: String?
    private let countdown: Double?
    private let action: () -> Void

    public init(
        _ message: String,
        tint: AccountTint? = nil,
        actionTitle: String? = nil,
        shortcut: String? = nil,
        countdown: Double? = nil,
        action: @escaping () -> Void = {}
    ) {
        self.message = message
        self.tint = tint
        self.actionTitle = actionTitle
        self.shortcut = shortcut
        self.countdown = countdown
        self.action = action
    }

    public var body: some View {
        HStack(spacing: 10) {
            if let tint { Circle().fill(tint.color).frame(width: 8, height: 8) }
            Text(message)
                .font(GNFont.control)
                .foregroundStyle(GNToken.text.color)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if let countdown { CountdownRing(fraction: countdown, color: tint?.color ?? GNToken.text2.color) }
            if let actionTitle {
                Button(action: action) {
                    HStack(spacing: 6) {
                        Text(actionTitle)
                        if let shortcut { Text(shortcut).font(GNFont.mono).opacity(0.6) }
                    }
                }
                .buttonStyle(GNToastActionStyle())
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 7)
        .frame(width: GNSize.toastWidth, height: GNSize.toastHeight)
        .background(GNToken.bgRaised.color, in: Capsule())
        .overlay(Capsule().strokeBorder(GNToken.border.color))
        .gnShadows(GNShadow.toast)
    }
}

struct GNToastActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GNFont.control)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(GNToken.onBtn.color)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(GNToken.btn.color, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct CountdownRing: View {
    let fraction: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(GNToken.bgHover.color, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 18, height: 18)
    }
}

extension View {
    /// Menu and popover surface: `bg-raised`, radius 12, hairline border, overlay shadow, padding 6.
    public func gnOverlaySurface(radius: CGFloat = GNRadius.card) -> some View {
        padding(6)
            .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(GNToken.border.color))
            .gnShadows(GNShadow.overlay)
    }
}

/// Menu or popover row, 28 px, radius 6, highlight in `bg-hover`.
public struct GNMenuItem: View {
    private let title: String
    private let systemImage: String?
    private let shortcut: String?
    private let isHighlighted: Bool
    private let isDestructive: Bool

    public init(_ title: String, systemImage: String? = nil, shortcut: String? = nil, isHighlighted: Bool = false, isDestructive: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.isHighlighted = isHighlighted
        self.isDestructive = isDestructive
    }

    public var body: some View {
        HStack(spacing: GNSpacing.s) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 13)).frame(width: 16)
            }
            Text(title).font(GNFont.control)
            Spacer(minLength: GNSpacing.l)
            if let shortcut { Text(shortcut).font(GNFont.mono).foregroundStyle(GNToken.text3.color) }
        }
        .foregroundStyle(isDestructive ? GNToken.danger.color : GNToken.text.color)
        .padding(.horizontal, 8)
        .frame(height: GNSize.menuItem)
        .background(isHighlighted ? GNToken.bgHover.color : .clear, in: RoundedRectangle(cornerRadius: GNRadius.menuItem, style: .continuous))
    }
}

/// 1 px separator for menus.
public struct GNMenuDivider: View {
    public init() {}

    public var body: some View {
        Rectangle().fill(GNToken.border.color).frame(height: 1).padding(.vertical, 4)
    }
}

#Preview("Chips, toast and menu · dark") { OverlaySamples().gnPreview(.dark) }
#Preview("Chips, toast and menu · light") { OverlaySamples().gnPreview(.light) }

struct OverlaySamples: View {
    var body: some View {
        VStack(alignment: .leading, spacing: GNSpacing.l) {
            HStack(spacing: GNSpacing.s) {
                GNChip("Nodo", dot: .sampleBlue)
                GNChip("Inbox")
                GNKeyChip("E")
            }
            GNToast("Archived “Quarterly plan”", tint: .sampleBlue, actionTitle: "Undo", shortcut: "⌘Z")
            GNToast("Sending in 4 s", tint: .sampleBlue, actionTitle: "Undo", countdown: 0.6)
            VStack(spacing: 0) {
                GNMenuItem("Mark as Unread", systemImage: "envelope.badge", isHighlighted: true)
                GNMenuItem("Report Spam", systemImage: "exclamationmark.octagon")
                GNMenuDivider()
                GNMenuItem("Trash", systemImage: "trash", shortcut: "⌫", isDestructive: true)
            }
            .frame(width: 220)
            .gnOverlaySurface()
        }
    }
}
