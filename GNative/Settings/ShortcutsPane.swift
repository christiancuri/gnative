import GNCore
import GNDesign
import SwiftUI

struct ShortcutsPane: View {
    let model: SettingsModel

    private var set: ShortcutSet { model.preferences.app.shortcuts.set }

    /// The keys that do something on their own (no modifier, no chord) in the chosen set.
    private var singleKeys: Set<String> {
        Set(ShortcutTable.bindings(for: set).filter { $0.isSingleKey && $0.then == nil }.map { $0.stroke.key.uppercased() })
    }

    private var listed: [ShortcutBinding] {
        ShortcutTable.bindings(for: set).filter { $0.command.settingsTitle != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GNSpacing.l) {
            GNSettingsCard {
                GNSettingsRow("Shortcut Set",
                    hint: "gnative’s own keys, Apple Mail’s, or Gmail’s single keys and g-chords. ⌃1…⌃9 and ⌃0 switch accounts in every set.") {
                    GNSegmented(
                        selection: model.binding(\.shortcuts.set),
                        options: ShortcutSet.allCases.map { (title: $0.settingsTitle, value: $0) }
                    )
                }
            }
            HStack(alignment: .top, spacing: GNSpacing.xl) {
                VStack(alignment: .leading, spacing: 10) {
                    PreviewPanel { KeyboardPreview(highlighted: singleKeys) }
                    Text("Single keys work only when the message list or the conversation is focused.")
                        .font(GNFont.hint).foregroundStyle(GNToken.text3.color).padding(.leading, 2)
                }
                .frame(maxWidth: .infinity)
                GNSettingsCard {
                    ForEach(Array(listed.enumerated()), id: \.offset) { _, binding in
                        HStack {
                            Text(binding.command.settingsTitle ?? "").font(GNFont.control).foregroundStyle(GNToken.text.color)
                            Spacer()
                            StrokeChips(binding: binding)
                        }
                        .padding(.horizontal, GNSpacing.l)
                        .frame(height: 38)
                    }
                }
                .frame(width: 300)
            }
        }
    }
}

/// The key chips of a binding ("⇧⌘R", or "G then I").
private struct StrokeChips: View {
    let binding: ShortcutBinding

    var body: some View {
        HStack(spacing: 4) {
            GNKeyChip(Self.text(binding.stroke))
            if let then = binding.then {
                Text("then").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                GNKeyChip(then.uppercased())
            }
        }
    }

    static func text(_ stroke: KeyStroke) -> String {
        var text = ""
        if stroke.modifiers.contains(.control) { text += "⌃" }
        if stroke.modifiers.contains(.option) { text += "⌥" }
        if stroke.modifiers.contains(.shift) { text += "⇧" }
        if stroke.modifiers.contains(.command) { text += "⌘" }
        return text + stroke.key.uppercased()
    }
}

/// An ANSI keyboard, with the keys the set uses on their own lit.
private struct KeyboardPreview: View {
    let highlighted: Set<String>

    private let rows = ["`1234567890-=", "QWERTYUIOP[]", "ASDFGHJKL;'", "ZXCVBNM,./"]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 6) {
                    ForEach(Array(row), id: \.self) { key in cap(String(key)) }
                }
                .padding(.leading, CGFloat(index) * 12)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Keyboard")
        .accessibilityValue(highlighted.sorted().joined(separator: ", "))
    }

    private func cap(_ key: String) -> some View {
        let lit = highlighted.contains(key)
        return Text(key)
            .font(.system(size: 12, weight: lit ? .bold : .regular, design: .monospaced))
            .foregroundStyle(lit ? GNToken.text.color : GNToken.text3.color)
            .frame(width: 30, height: 30)
            .background(lit ? GNToken.bgHover.color : GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GNRadius.control, style: .continuous).strokeBorder(lit ? GNToken.text3.color : GNToken.border.color))
    }
}
