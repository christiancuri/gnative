import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// "Send Later": presets and a date and time (overlay style, HANDOFF-2 §4).
struct SendLaterPopover: View {
    let model: ComposerModel
    let tint: AccountTint
    let dismiss: () -> Void
    @State private var custom: Date
    @State private var customOpen = false

    init(model: ComposerModel, tint: AccountTint, dismiss: @escaping () -> Void) {
        self.model = model
        self.tint = tint
        self.dismiss = dismiss
        _custom = State(initialValue: model.schedule ?? model.now.addingTimeInterval(3600 * 24))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Send Later")
                .font(GNFont.hint)
                .foregroundStyle(GNToken.text3.color)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            ForEach(model.sendLaterPresets) { preset in
                Button { choose(preset.date) } label: {
                    HStack {
                        GNMenuItem(preset.title)
                        Text(time(preset.date)).font(GNFont.mono).foregroundStyle(GNToken.text3.color).lineLimit(1).fixedSize().padding(.trailing, 10)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            GNMenuDivider()
            Button { customOpen.toggle() } label: {
                GNMenuItem("Pick date & time…", systemImage: "calendar", isHighlighted: customOpen).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if customOpen {
                VStack(alignment: .leading, spacing: 10) {
                    DatePicker("", selection: $custom, in: model.now.addingTimeInterval(120)..., displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                        .datePickerStyle(.compact)
                    Button("Schedule") { choose(custom) }.buttonStyle(GNPillButtonStyle(tint: tint))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            if model.schedule != nil {
                GNMenuDivider()
                Button { try? model.setSchedule(nil); dismiss() } label: {
                    GNMenuItem("Send now instead", systemImage: "arrow.up").contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 320)
        .gnOverlaySurface()
        .padding(8)
    }

    private func choose(_ date: Date) {
        try? model.setSchedule(date)
        dismiss()
    }

    private func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = model.calendar
        formatter.timeZone = model.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE HH:mm"
        return formatter.string(from: date)
    }
}

/// Template picker: name and subject; the body is inserted with the variables filled in.
struct TemplatesPopover: View {
    let model: ComposerModel
    let session: ComposerSession
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Templates")
                .font(GNFont.hint)
                .foregroundStyle(GNToken.text3.color)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            if model.templates.isEmpty {
                Text("No templates yet. Add them in Settings, Templates.")
                    .font(GNFont.hint)
                    .foregroundStyle(GNToken.text3.color)
                    .padding(10)
            }
            ForEach(model.templates) { template in
                Button { session.insert(template); dismiss() } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(template.name).font(GNFont.control).foregroundStyle(GNToken.text.color)
                        if let subject = template.subject {
                            Text(subject).font(GNFont.hint).foregroundStyle(GNToken.text3.color).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 280)
        .gnOverlaySurface()
        .padding(8)
    }
}

/// "Other address…": an address that is not one of the account's, used as From.
struct OtherAddressPopover: View {
    let model: ComposerModel
    let dismiss: () -> Void
    @State private var text = ""
    @State private var invalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Send from another address").font(GNFont.control).foregroundStyle(GNToken.text2.color)
            TextField("name@example.com", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit { apply() }
            if invalid { Text("That is not a valid address.").font(GNFont.hint).foregroundStyle(GNToken.danger.color) }
            HStack {
                Spacer()
                Button("Use Address") { apply() }.buttonStyle(GNPrimaryButtonStyle())
            }
        }
        .padding(14)
    }

    private func apply() {
        if model.useOtherAddress(text) { dismiss() } else { invalid = true }
    }
}
