import SwiftUI

/// Primary button: `btn` fill, `on-btn` text (Compose, Sign in again).
public struct GNPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GNFont.control)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(GNToken.onBtn.color)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(GNToken.btn.color, in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// Quiet button: raised fill with a hairline border (Preview).
public struct GNSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GNFont.control)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(GNToken.text.color)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(
                configuration.isPressed ? GNToken.bgHover.color : GNToken.bgRaised.color,
                in: RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous).strokeBorder(GNToken.border.color))
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Pill button (toast actions, "Show N earlier messages"). Optional account tint.
public struct GNPillButtonStyle: ButtonStyle {
    private let tint: AccountTint?
    @Environment(\.isEnabled) private var isEnabled

    public init(tint: AccountTint? = nil) {
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        let filled = tint != nil
        configuration.label
            .font(GNFont.control)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(filled ? GNToken.onAcc.color : GNToken.text.color)
            .padding(.horizontal, 12)
            .frame(minHeight: 28)
            .background(filled ? tint?.color ?? GNToken.btn.color : GNToken.bgHover.color, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// Send in the sender account colour: round 32 px, or a pill with a label.
public struct GNSendButton: View {
    private let tint: AccountTint
    private let title: String?
    private let action: () -> Void

    public init(tint: AccountTint, title: String? = nil, action: @escaping () -> Void) {
        self.tint = tint
        self.title = title
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let title { Text(title).font(GNFont.control).lineLimit(1) }
                Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(GNToken.onAcc.color)
            .padding(.horizontal, title == nil ? 0 : 14)
            .frame(minWidth: GNSize.sendButton, minHeight: GNSize.sendButton)
            .background(tint.color, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title ?? "Send")
    }
}

/// 28 px icon button with hover and active states.
public struct GNIconButton: View {
    private let systemName: String
    private let label: String
    private let isActive: Bool
    private let action: () -> Void
    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    public init(_ systemName: String, label: String, isActive: Bool = false, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.isActive = isActive
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(isHovering || isActive ? GNToken.text.color : GNToken.text2.color)
                .frame(width: GNSize.iconButton, height: GNSize.iconButton)
                .background(
                    isHovering || isActive ? GNToken.bgHover.color : .clear,
                    in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(label)
        .help(label)
    }
}

#Preview("Buttons · dark") { ButtonSamples().gnPreview(.dark) }
#Preview("Buttons · light") { ButtonSamples().gnPreview(.light) }

struct ButtonSamples: View {
    var body: some View {
        HStack(spacing: GNSpacing.m) {
            Button("Preview") {}.buttonStyle(GNSecondaryButtonStyle())
            Button("Compose") {}.buttonStyle(GNPrimaryButtonStyle())
            GNSendButton(tint: .sampleBlue, title: "Send") {}
            GNSendButton(tint: .sampleBlue) {}
            Button("Undo") {}.buttonStyle(GNPillButtonStyle())
            GNIconButton("archivebox", label: "Archive") {}
            GNIconButton("trash", label: "Trash", isActive: true) {}
        }
    }
}
