import GNCore
import GNDesign
import SwiftUI

/// The conversation actions of the reader header: Archive, Snooze, Move, Label, Trash in a Liquid Glass capsule, then
/// Star and ⋯ as glass circles. Used by the main window reader and by the message window. Wrap it in a
/// `GlassEffectContainer`.
struct ConversationActionGroup: View {
    let model: MainWindowModel
    let key: ThreadKey?
    @State private var showLabels = false
    @State private var showMove = false
    @State private var showSnooze = false
    @State private var showSnoozeUntil = false

    /// Threads the actions apply to: the selection in the main window, the open conversation in its own window.
    var targets: [ThreadKey]

    private var row: ThreadRow? { key.flatMap { key in model.selection.rows.first { $0.key == key } } }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                archiveButton
                GNIconButton("alarm", label: "Snooze") { showSnooze = true }
                    .popover(isPresented: $showSnooze, arrowEdge: .bottom) { snoozePopover }
                GNIconButton("folder", label: "Move") { showMove = true }
                    .popover(isPresented: $showMove, arrowEdge: .bottom) { movePopover }
                GNIconButton("tag", label: "Label") { showLabels = true }
                    .popover(isPresented: $showLabels, arrowEdge: .bottom) { labelsPopover }
                GNIconButton("trash", label: "Move to Trash") { model.perform(.trash, on: targets) }
            }
            .padding(.horizontal, 4)
            .frame(height: 38)
            .glassEffect(.regular, in: .capsule)
            GNIconButton(row?.isStarred == true ? "star.fill" : "star", label: "Star") {
                if let key { model.toggleStar(key) }
            }
            .frame(width: 38, height: 38)
            .glassEffect(.regular, in: .circle)
            moreMenu
        }
        .onChange(of: model.pendingPanel) { _, panel in
            guard let panel else { return }
            model.pendingPanel = nil
            if panel == .move { showMove = true } else { showLabels = true }
        }
        .sheet(isPresented: $showSnoozeUntil) {
            SnoozeUntilSheet(
                date: tomorrowMorning,
                onCancel: { showSnoozeUntil = false },
                onSnooze: { date in
                    showSnoozeUntil = false
                    model.perform(.snooze(until: date), on: targets)
                }
            )
        }
    }

    private var tomorrowMorning: Date {
        let tomorrow = model.calendar.date(byAdding: .day, value: 1, to: model.now) ?? model.now
        return model.calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    private var archiveButton: some View {
        Button { model.perform(.archive, on: targets) } label: {
            HStack(spacing: 8) {
                Image(systemName: "archivebox").font(.system(size: 14))
                Text("Archive").font(GNFont.control)
                Text("E").font(GNFont.mono).foregroundStyle(GNToken.text3.color)
            }
            .foregroundStyle(GNToken.text.color)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Archive")
    }

    private var moreMenu: some View {
        Menu {
            Button("Mark as Unread") { model.perform(.markUnread, on: targets) }
            Button("Mark as Important") {}
            Button("Report Spam") { model.perform(.reportSpam, on: targets) }
            Divider()
            Button("Summarize") { if let key { model.summarizeHandler(key) } }
            Button("Print…") {}
            Button("Show in Gmail") {}
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14)).foregroundStyle(GNToken.text.color).frame(width: 38, height: 38)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .glassEffect(.regular, in: .circle)
        .accessibilityLabel("More")
    }

    private var snoozePopover: some View {
        SnoozePopover(count: max(targets.count, 1), now: model.now, calendar: model.calendar, onSnooze: { date in
            showSnooze = false
            model.perform(.snooze(until: date), on: targets)
        }, onPickDate: {
            showSnooze = false
            showSnoozeUntil = true
        })
    }

    private var movePopover: some View {
        MovePopover(
            subject: row?.subject ?? "conversation",
            account: row.flatMap { model.account($0.key.accountID) },
            tint: row.map { model.tintFor($0.key.accountID) },
            labels: row.flatMap { model.labels[$0.key.accountID] } ?? [],
            onMove: { action in
                showMove = false
                model.perform(action, on: targets)
            }
        )
    }

    private var labelsPopover: some View {
        LabelsPopover(
            subject: row?.subject ?? "conversation",
            account: row.flatMap { model.account($0.key.accountID) },
            tint: row.map { model.tintFor($0.key.accountID) },
            labels: row.flatMap { model.labels[$0.key.accountID] } ?? []
        )
    }
}
