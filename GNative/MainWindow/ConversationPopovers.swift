import GNCore
import GNDesign
import SwiftUI

private struct PopoverShell<Content: View>: View {
    let title: String
    let account: String?
    let tint: AccountTint?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(GNFont.title).foregroundStyle(GNToken.text.color).lineLimit(2)
            if let account, let tint {
                HStack(spacing: 6) {
                    Circle().fill(tint.color).frame(width: 8, height: 8)
                    Text(account).font(GNFont.hint).foregroundStyle(GNToken.text3.color)
                }
            }
            content
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
        .background(GNToken.bgRaised.color)
    }
}

private struct FindField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(GNToken.text2.color)
            TextField(prompt, text: $text).textFieldStyle(.plain).font(GNFont.control)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous).strokeBorder(text.isEmpty ? GNToken.border.color : GNToken.text2.color))
    }
}

/// Label popover: labels of one account with checkboxes (fictional data from the model).
struct LabelsPopover: View {
    let subject: String
    let account: RailAccount?
    let tint: AccountTint?
    let labels: [SidebarLabel]
    @State private var query = ""
    @State private var checked: Set<String> = []

    var body: some View {
        PopoverShell(title: "Labels for “\(subject)”", account: account.map { "Labels in \($0.name)" }, tint: tint) {
            FindField(prompt: "Find or create a label", text: $query)
            VStack(spacing: 0) {
                ForEach(labels.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { label in
                    Button {
                        if checked.contains(label.id) { checked.remove(label.id) } else { checked.insert(label.id) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: checked.contains(label.id) ? "checkmark.square.fill" : "square")
                                .foregroundStyle(checked.contains(label.id) ? GNToken.text.color : GNToken.text3.color)
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(label.colorHex.flatMap(GNRGB.init(hex:)).map { Color(nsColor: $0.nsColor) } ?? GNToken.text3.color)
                                .frame(width: 10, height: 10)
                            Text(label.name).font(GNFont.control).foregroundStyle(GNToken.text.color)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .frame(height: GNSize.menuItem)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            GNMenuDivider()
            GNMenuItem("New Label…", systemImage: "plus")
            GNMenuItem("Edit Labels…", systemImage: "slider.horizontal.3")
        }
    }
}

/// Move popover: mailboxes first, then the account labels; single choice.
struct MovePopover: View {
    let subject: String
    let account: RailAccount?
    let tint: AccountTint?
    let labels: [SidebarLabel]
    let onMove: (ThreadAction) -> Void
    @State private var query = ""

    var body: some View {
        PopoverShell(title: "Move “\(subject)” to", account: account.map { "Mailboxes in \($0.name)" }, tint: tint) {
            FindField(prompt: "Find a mailbox or label", text: $query)
            VStack(spacing: 0) {
                ForEach([SystemMailbox.allMail, .inbox, .spam, .trash].filter { matches($0.title) }, id: \.self) { box in
                    Button { onMove(box == .trash ? .trash : box == .spam ? .reportSpam : box == .inbox ? .restoreToInbox : .archive) } label: {
                        GNMenuItem(box == .allMail ? "Archive" : box.title, systemImage: box == .allMail ? "archivebox" : box.symbol)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(labels.filter { matches($0.name) }) { label in
                    GNMenuItem(label.name, systemImage: "tag")
                }
            }
        }
    }

    private func matches(_ text: String) -> Bool { query.isEmpty || text.localizedCaseInsensitiveContains(query) }
}

/// Snooze presets; the last row opens the "Snooze Until" sheet.
struct SnoozePopover: View {
    let count: Int
    let now: Date
    let calendar: Calendar
    let onSnooze: (Date) -> Void
    let onPickDate: () -> Void

    var body: some View {
        PopoverShell(title: count == 1 ? "Snooze 1 message" : "Snooze \(count) messages", account: nil, tint: nil) {
            VStack(spacing: 0) {
                preset("sunset", "This evening", time(0, 18))
                preset("sunrise", "Tomorrow", time(1, 8))
                preset("calendar", "Later this week", time(3, 8))
                preset("calendar.badge.clock", "Next week", time(7, 8))
                GNMenuDivider()
                Button(action: onPickDate) { GNMenuItem("Select Snooze Date…", systemImage: "calendar.badge.clock") }.buttonStyle(.plain)
            }
        }
    }

    private func time(_ days: Int, _ hour: Int) -> Date {
        let day = calendar.date(byAdding: .day, value: days, to: now) ?? now
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }

    private func preset(_ symbol: String, _ title: String, _ date: Date) -> some View {
        let clock = ThreadDateFormatter.futureText(for: date, now: now, calendar: calendar).split(separator: " ").last ?? ""
        return Button { onSnooze(date) } label: {
            GNMenuItem("\(title) @ \(clock)", systemImage: symbol)
        }
        .buttonStyle(.plain)
    }
}

/// The "Snooze Until" sheet: date and time.
struct SnoozeUntilSheet: View {
    @State var date: Date
    let onCancel: () -> Void
    let onSnooze: (Date) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Snooze Until").font(GNFont.title).foregroundStyle(GNToken.text.color)
            Text("The conversation leaves the Inbox and comes back unread at this time.")
                .font(GNFont.control)
                .foregroundStyle(GNToken.text2.color)
                .fixedSize(horizontal: false, vertical: true)
            DatePicker("Date", selection: $date, displayedComponents: .date)
            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel).buttonStyle(GNSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Snooze") { onSnooze(date) }.buttonStyle(GNPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 360)
        .background(GNToken.bgRaised.color)
    }
}
