import AppKit
import GNCore
import GNDesign
import SwiftUI

/// One list row, 60 pt high with a 54 pt card (3 pt vertical and 8 pt horizontal inset, radius 9).
/// States: read, unread, hover, selected, checked, pinned and starred, sign-in code, snoozed, scheduled, draft.
struct ThreadRowView: View {
    let row: ThreadRow
    let tint: AccountTint
    let isSelected: Bool
    let isChecked: Bool
    let now: Date
    let calendar: Calendar
    let searchTerm: String
    let snoozeUntil: Date
    let onAction: (ThreadAction) -> Void
    @State private var isHovering = false
    @State private var copied = false

    var body: some View {
        HStack(spacing: 12) {
            SenderAvatar(avatarState, tint: tint, initials: row.initials, gapColor: cardColor)
            VStack(alignment: .leading, spacing: 3) {
                firstLine
                secondLine
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .frame(maxHeight: .infinity)
        .background(card)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.senderName), \(row.subject)")
    }

    private var avatarState: SenderAvatarState {
        if isChecked { return .marked }
        if row.isDraft { return .draft }
        if row.isAutomatic { return row.isUnread ? .unread : .automatic }
        return row.isUnread ? .unread : .read
    }

    private var cardColor: Color {
        if isSelected || isChecked { return GNToken.bgRaised.color }
        return isHovering ? GNToken.bgHover.color : GNToken.bgSurface.color
    }

    private var card: some View {
        ZStack {
            if isSelected || isChecked || isHovering {
                RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous).fill(cardColor)
            }
            if isSelected {
                LinearGradient(
                    stops: [.init(color: tint.color.opacity(0.16), location: 0), .init(color: .clear, location: 0.6)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .clipShape(RoundedRectangle(cornerRadius: GNRadius.row, style: .continuous))
            }
        }
    }

    // MARK: Lines

    private var firstLine: some View {
        HStack(spacing: 6) {
            if row.isDraft { DraftTag(tint: tint) }
            Text(row.senderName)
                .font(row.isUnread ? GNFont.senderUnread : GNFont.senderRead)
                .foregroundStyle(GNToken.text.color)
                .lineLimit(1)
            if row.messageCount > 1 {
                Text("\(row.messageCount)").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            }
            Spacer(minLength: 8)
            if isHovering {
                QuickActions(snoozeUntil: snoozeUntil, onAction: onAction)
            } else {
                trailingMeta
            }
        }
        .frame(height: 20)
    }

    private var trailingMeta: some View {
        HStack(spacing: 6) {
            if row.isPinned { Image(systemName: "pin").font(.system(size: 10)).foregroundStyle(GNToken.text3.color) }
            if row.hasAttachment { Image(systemName: "paperclip").font(.system(size: 11)).foregroundStyle(GNToken.text3.color) }
            if let until = row.snoozedUntil {
                Image(systemName: "alarm").font(.system(size: 10)).foregroundStyle(GNToken.text3.color)
                timeText(ThreadDateFormatter.futureText(for: until, now: now, calendar: calendar).replacingOccurrences(of: " 08:00", with: ""))
            } else if let scheduled = row.scheduledAt {
                Image(systemName: "clock").font(.system(size: 10)).foregroundStyle(GNToken.text3.color)
                timeText(ThreadDateFormatter.futureText(for: scheduled, now: now, calendar: calendar))
            } else {
                timeText(ThreadDateFormatter.text(for: row.date, now: now, calendar: calendar))
            }
            if row.isStarred { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(AccountTint.starYellow) }
        }
    }

    private func timeText(_ text: String) -> some View {
        Text(text)
            .font(GNFont.mono.weight(row.isUnread ? .semibold : .regular))
            .foregroundStyle(row.isUnread ? GNToken.text.color : GNToken.text3.color)
    }

    private var secondLine: some View {
        HStack(spacing: 8) {
            subjectAndSnippet
            Spacer(minLength: 4)
            if let code = row.code { codePill(code) }
            if let chip = row.mailboxChip {
                Text(chip)
                    .font(GNFont.hint)
                    .foregroundStyle(GNToken.text2.color)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(GNToken.border.color))
            }
        }
        .frame(height: 20)
    }

    private var subjectAndSnippet: some View {
        var attributed = AttributedString(row.subject)
        attributed.font = row.isUnread ? GNFont.senderUnread : GNFont.senderRead
        attributed.foregroundColor = GNToken.text.color
        highlight(&attributed)
        var snippet = AttributedString(row.snippet.isEmpty ? "" : "  " + row.snippet)
        snippet.font = GNFont.control.weight(.regular)
        snippet.foregroundColor = GNToken.text3.color
        return Text(attributed + snippet).lineLimit(1).truncationMode(.tail)
    }

    private func highlight(_ text: inout AttributedString) {
        let term = searchTerm.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty, let range = text.range(of: term, options: .caseInsensitive) else { return }
        text[range].font = GNFont.senderUnread
        text[range].backgroundColor = GNToken.bgHover.color
    }

    private func codePill(_ code: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.replacingOccurrences(of: " ", with: ""), forType: .string)
            copied = true
        } label: {
            HStack(spacing: 6) {
                Text(code).font(GNFont.mono.weight(.semibold))
                Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 10))
            }
            .foregroundStyle(GNToken.text.color)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(GNToken.bgInset.color, in: Capsule())
            .overlay(Capsule().strokeBorder(GNToken.border.color))
        }
        .buttonStyle(.plain)
        .help("Copy code")
    }
}

extension AccountTint {
    /// Star colour (the `acc-a` yellow in both themes).
    static var starYellow: Color { GNToken.accA.color }
}

struct DraftTag: View {
    let tint: AccountTint

    var body: some View {
        Text("Draft")
            .font(GNFont.hint.weight(.medium))
            .foregroundStyle(tint.color)
            .padding(.horizontal, 5)
            .frame(height: 17)
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(tint.color, style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
    }
}

/// Hover actions that replace the time: archive (the Right Edge Swipe action), trash, snooze, mark unread.
struct QuickActions: View {
    let snoozeUntil: Date
    let onAction: (ThreadAction) -> Void

    var body: some View {
        HStack(spacing: 4) {
            quick("archivebox", "Archive", .archive)
            quick("trash", "Move to Trash", .trash)
            quick("alarm", "Snooze", .snooze(until: snoozeUntil))
            quick("envelope", "Mark as Unread", .markUnread)
        }
    }

    private func quick(_ symbol: String, _ label: String, _ action: ThreadAction) -> some View {
        Button { onAction(action) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(GNToken.text.color)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Group title row, 28 pt.
struct ThreadGroupTitleView: View {
    let title: String

    var body: some View {
        Text(title)
            .font(GNFont.control)
            .foregroundStyle(GNToken.text3.color)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// "Narrow it down" operator suggestions under the search results.
struct NarrowItDownView: View {
    let suggestions: [String]
    let onPick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Narrow it down").font(GNFont.control).foregroundStyle(GNToken.text3.color)
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button { onPick(suggestion) } label: {
                        Text(suggestion)
                            .font(GNFont.mono)
                            .foregroundStyle(GNToken.text2.color)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .overlay(Capsule().strokeBorder(GNToken.border.color))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
