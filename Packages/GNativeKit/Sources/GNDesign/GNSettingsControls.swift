import SwiftUI

/// 36×22 switch: on in `btn`, or in the account colour when `tint` is given.
public struct GNSwitchStyle: ToggleStyle {
    private let tint: AccountTint?
    @Environment(\.isEnabled) private var isEnabled

    public init(tint: AccountTint? = nil) {
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        HStack {
            configuration.label
            Spacer(minLength: GNSpacing.s)
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? (tint?.color ?? GNToken.btn.color) : GNToken.bgHover.color)
                Circle()
                    .fill(isOn ? (tint == nil ? GNToken.onBtn.color : GNToken.onAcc.color) : GNToken.text3.color)
                    .padding(2)
                    .frame(width: GNSize.switchHeight, height: GNSize.switchHeight)
            }
            .frame(width: GNSize.switchWidth, height: GNSize.switchHeight)
            .animation(.easeOut(duration: 0.14), value: isOn)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
            .onTapGesture { configuration.isOn.toggle() }
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// 28 px popup (native `Menu` underneath, so the menu itself stays a system menu).
public struct GNPopup<Value: Hashable>: View {
    public struct Option: Hashable {
        public let value: Value
        public let title: String

        public init(_ title: String, value: Value) {
            self.value = value
            self.title = title
        }
    }

    @Binding private var selection: Value
    private let options: [Option]
    private let width: CGFloat?

    public init(selection: Binding<Value>, options: [Option], width: CGFloat? = nil) {
        _selection = selection
        self.options = options
        self.width = width
    }

    public var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button(option.title) { selection = option.value }
            }
        } label: {
            HStack(spacing: GNSpacing.s) {
                Text(options.first { $0.value == selection }?.title ?? "")
                    .font(GNFont.control)
                    .foregroundStyle(GNToken.text.color)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(GNToken.text3.color)
            }
            .padding(.horizontal, 10)
            .frame(width: width, height: GNSize.popup)
            .background(GNToken.bgHover.color, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// Settings card: radius 12 on `bg-raised`, hairline dividers between rows.
public struct GNSettingsCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(subviews.indices, id: \.self) { index in
                    if index > 0 { Rectangle().fill(GNToken.border.color).frame(height: 1) }
                    subviews[index]
                }
            }
        }
        .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
    }
}

/// Settings row, at least 44 px high: title and optional hint on the left, control on the right.
public struct GNSettingsRow<Trailing: View>: View {
    private let title: String
    private let hint: String?
    private let trailing: Trailing

    public init(_ title: String, hint: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.hint = hint
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: GNSpacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(GNFont.control).foregroundStyle(GNToken.text.color)
                if let hint { Text(hint).font(GNFont.hint).foregroundStyle(GNToken.text3.color) }
            }
            Spacer(minLength: GNSpacing.m)
            trailing
        }
        .padding(.horizontal, GNSpacing.l)
        .padding(.vertical, GNSpacing.s)
        .frame(maxWidth: .infinity, minHeight: GNSize.settingsRow, alignment: .leading)
    }
}

#Preview("Settings controls · dark") { SettingsControlSamples().gnPreview(.dark) }
#Preview("Settings controls · light") { SettingsControlSamples().gnPreview(.light) }

struct SettingsControlSamples: View {
    @State private var first = true
    @State private var second = true
    @State private var third = false
    @State private var choice = 1

    var body: some View {
        GNSettingsCard {
            GNSettingsRow("Notifications", hint: "Show a banner for new mail") {
                Toggle("", isOn: $first).toggleStyle(GNSwitchStyle()).labelsHidden()
            }
            GNSettingsRow("Account colour on Send") {
                Toggle("", isOn: $second).toggleStyle(GNSwitchStyle(tint: .sampleBlue)).labelsHidden()
            }
            GNSettingsRow("Badge") {
                Toggle("", isOn: $third).toggleStyle(GNSwitchStyle()).labelsHidden()
            }
            GNSettingsRow("After archiving") {
                GNPopup(
                    selection: $choice,
                    options: [.init("Row Below", value: 1), .init("Row Above", value: 2), .init("Close", value: 3)]
                )
            }
        }
        .frame(width: 420)
    }
}
