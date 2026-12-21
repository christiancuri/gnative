import GNDesign
import SwiftUI

/// Header of a group of settings ("Keys and sounds"), above its card.
struct SettingsSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(GNFont.control)
            .foregroundStyle(GNToken.text3.color)
            .padding(.leading, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A header, then a card (or anything) under it, and an optional footnote.
struct SettingsGroup<Content: View>: View {
    let title: String?
    var footnote: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { SettingsSectionHeader(title: title) }
            content
            if let footnote {
                Text(footnote).font(GNFont.hint).foregroundStyle(GNToken.text3.color).padding(.leading, 2)
            }
        }
    }
}

/// Two columns of groups, as the panes with a preview lay out.
struct SettingsColumns<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: GNSpacing.xl) {
            VStack(alignment: .leading, spacing: GNSpacing.xl) { leading }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: GNSpacing.xl) { trailing }
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

/// The darker panel the previews sit in (bg-inset, radius 12).
struct PreviewPanel<Content: View>: View {
    var padding: CGFloat = GNSpacing.l
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GNRadius.card, style: .continuous).strokeBorder(GNToken.border.color))
            .accessibilityElement(children: .contain)
    }
}

/// A raised mini card inside a preview (a message, a banner).
struct PreviewCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(GNSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous).strokeBorder(GNToken.border.color))
    }
}

/// Text field on bg-inset, radius 8.
struct SettingsTextField: View {
    let placeholder: String
    @Binding var text: String
    var mono = false
    var width: CGFloat?

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(mono ? GNFont.mono : GNFont.control)
            .foregroundStyle(GNToken.text.color)
            .padding(.horizontal, 10)
            .frame(width: width, height: 30)
            .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
            .accessibilityLabel(placeholder)
    }
}

/// A row with a title and a field, the form rows of the account page and the filter editor.
struct SettingsFieldRow: View {
    let title: String
    @Binding var text: String
    var placeholder = ""
    var fieldWidth: CGFloat = 260
    var mono = false

    var body: some View {
        GNSettingsRow(title) { SettingsTextField(placeholder: placeholder.isEmpty ? title : placeholder, text: $text, mono: mono, width: fieldWidth) }
    }
}

extension View {
    /// Settings switch: `btn` when on, or the account colour.
    func settingsSwitch(_ isOn: Binding<Bool>, tint: AccountTint? = nil, label: String) -> some View {
        // GNSwitchStyle draws its own label; a zero-size, clipped label keeps the accessibility name without showing the text twice.
        Toggle(isOn: isOn) { Text(label).frame(width: 0, height: 0).clipped() }.toggleStyle(GNSwitchStyle(tint: tint)).labelsHidden()
    }
}

/// A switch row: title, optional hint, switch on the right.
struct SwitchRow: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool
    var tint: AccountTint?

    var body: some View {
        GNSettingsRow(title, hint: hint) {
            Color.clear.frame(width: 0, height: 0).settingsSwitch($isOn, tint: tint, label: title)
        }
    }
}

/// A popup row for an enum, titles from `title`.
struct PopupRow<Value: Hashable & CaseIterable>: View where Value.AllCases: RandomAccessCollection {
    let title: String
    var hint: String?
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        GNSettingsRow(title, hint: hint) {
            GNPopup(selection: $selection, options: Value.allCases.map { .init(label($0), value: $0) })
        }
    }
}

/// Segmented control: a pill track on bg-inset, the chosen segment in btn.
struct GNSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(title: String, value: Value)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let selected = option.value == selection
                Text(option.title)
                    .font(GNFont.control)
                    .foregroundStyle(selected ? GNToken.onBtn.color : GNToken.text2.color)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(selected ? GNToken.btn.color : .clear, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { selection = option.value }
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
    }
}

/// A status dot with text ("● not found").
struct StatusDot: View {
    enum Kind { case ok, off, bad }
    let kind: Kind

    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
    }

    private var color: Color {
        switch kind {
        case .ok: GNToken.ok.color
        case .off: GNToken.text3.color
        case .bad: GNToken.danger.color
        }
    }
}

/// The small round badge with a number that links a control to its place in a preview.
struct NumberBadge: View {
    let number: Int
    var tint: Color = GNToken.accP.color

    var body: some View {
        Text("\(number)")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(GNToken.onAcc.color)
            .frame(width: 18, height: 18)
            .background(tint, in: Circle())
            .accessibilityLabel("Marker \(number)")
    }
}

/// +, − and a count under a list in a card.
struct ListFooter: View {
    let count: String
    var canRemove: Bool
    var onAdd: () -> Void
    var onRemove: () -> Void

    var body: some View {
        HStack(spacing: GNSpacing.s) {
            GNIconButton("plus", label: "Add", action: onAdd)
            GNIconButton("minus", label: "Remove", action: onRemove).disabled(!canRemove)
            Spacer()
            Text(count).font(GNFont.control).foregroundStyle(GNToken.text3.color)
        }
        .padding(.horizontal, GNSpacing.s)
        .frame(height: 40)
    }
}
