# Changelog

All notable changes to gnative. Each `## <version>` section is used as the
GitHub Release notes and the in-app (Sparkle) update notes.

## 0.4.0

- **Views**: group two or more accounts into a view of their own. Click "+" in the account bar and choose Add View…, pick a name and the accounts, and the view gets its own circle under "All accounts". It works like the unified inbox, but only for those accounts: the mailboxes, counters, labels and search show only their mail, and the circle's badge is their unread total. Right-click a view to edit, mark all as read or delete it; drag to reorder.
- **Account order is kept**: the order you set by dragging accounts in the bar now survives a restart.

## 0.3.9

- **Quitting no longer affects your other devices**: closing gnative used to turn off Gmail push for the whole mailbox, so gnative on another device could stop getting new mail right away. It now leaves push on.
- **Removing an account stays on this Mac**: it deletes the local mail and sign-in only. If you also want to revoke gnative's access to the Google account, tick the new option in the confirmation. That may sign out gnative on your other devices.

## 0.3.8

- **Sign-in code banner**: opening a verification email shows the code at the top of the conversation in large digits with a Copy Code button (⇧⌘C). When a thread holds several code emails, it shows the latest one. Copying marks the thread read and respects the clear-clipboard setting. Magic-link emails get an "Open Sign-in Link" button.
- **Fewer false codes**: CI notifications (like a GitHub Actions run with a commit hash) no longer trigger the code pop-up. Codes now need a real verification phrase, and commit hashes, order numbers and promo codes are ignored.

## 0.3.7

- **No more endless "Syncing…"**: when Gmail's rate limit is hit, the whole account pauses for the time Gmail asks, what you are doing goes first when it resumes, and background downloads wait a few minutes. The footer says "Gmail limit reached — retrying in Ns" or "Waiting for Gmail…" instead of a bare "Syncing…". Every sync step now has a deadline and fails visibly instead of hanging.
- **Preview the code pop-up**: a Preview button in Settings › General › Sign-in Codes shows the pop-up with an example code, and it moves live as you change the position or distance.
- **Diagnostics**: privacy-safe logs (no subjects, addresses or content) to find sync problems.

## 0.3.6

- **Dark mode catches every hard-to-read email**: after a message renders, gnative checks the colours the text actually ended up with and lightens anything too dark for its background, including colours set with transparency, CSS classes or variables. Message scripts stay off, and the check runs isolated from the email.

## 0.3.5

- **True dark mode for emails**: light emails are adapted to dark the way Gmail's mobile app does it (dark backgrounds, light text, brand colors kept, images untouched). Emails that are already dark show as designed. "Always light" is still available in Settings › Reading & Privacy.
- **Tables keep their layout**: columns no longer collapse letter by letter, and icons keep their size.
- **Image-only emails show again**: the tracker blocker now removes only tracking pixels, not every image from mailing platforms.
- **Code pop-up placement**: the sign-in code pop-up now appears at the bottom center, above the Dock. Choose the position and the distance from the edge in Settings › General › Sign-in Codes.

## 0.3.4

- **Readable emails in Dark Mode**: text that would be too dark on its background is lightened automatically, designed emails show on a light card at full brightness (no more washed-out look), and you can choose Automatic, Always light or Match app theme in Settings › Reading & Privacy, or flip a single message from its ⋯ menu.
- **Copying a one-time code marks the email read**, from the notification, the reader, the menu bar or the code HUD.

## 0.3.3

- **Write with AI, inline**: "Draft with AI" opens a prompt bar in the composer with live progress, a Stop button and streaming text. Afterwards, refine it with "Describe your change", Polish, Shorter, Longer, More formal, More casual or Fix grammar, with undo and redo.
- **Set up AI works**: without a provider, Draft with AI explains what's needed and opens Settings › AI.
- **Discard drafts**: a trash button in the composer (⇧⌘D) deletes the draft, with Undo.
- **Cleaner reply drafts**: a draft shows in the conversation as a compact "Draft" row, and empty drafts are no longer saved.
- **Opening from a notification marks it read**, following your Mark as Read setting.
- **Check for Updates in Settings › Advanced**, with the last check time.
- **Codex speed and effort**: choose Fast mode and reasoning effort for Codex, and effort for Claude.

## 0.3.2

- **Sync no longer loops**: an idle account waits between checks again, so CPU stays low and the footer returns to "Synced".
- **Every mailbox loads**: Starred, Sent, Drafts, Spam, Trash, All Mail and labels fetch their first page when opened and keep loading as you scroll.
- **Background download**: unopened mail (unread first) downloads in the background using spare quota, so it shows attachments, appears in local search and works offline. Turn it off in Settings › Advanced.
- **Instant new mail**: Gmail push is on again and new messages are downloaded in full before the notification appears; the app also resyncs after wake and network changes.

## 0.3.1

- **Scrolling loads more mail**: reaching the end of the list loads the next page right away, based on the scroll position.
- **Faster pages, no more stuck "Syncing…"**: the list downloads only headers and snippets (bodies load when you open a conversation), Gmail quota costs match Google's current limits, and background sync never waits behind a page load. Requests now time out instead of hanging.
- **Lower CPU**: the syncing ring on the account rail no longer redraws the whole window every frame.
- **Snippets**: text like "We&#39;re" now shows as "We're".

## 0.3.0

- **Smoother list**: the message list no longer reloads every row on each update; scrolling while mail syncs stays responsive and idle CPU use drops sharply.
- **Sync status**: the footer no longer gets stuck on "Syncing 100 of 100"; it returns to "Synced" after each load, error or cancel.
- **Each account keeps its place**: every account (and All accounts) remembers its mailbox, label, open conversation, filter, sort and search, also across launches.
- **Add Account can be cancelled**: closing the Google tab no longer leaves the button stuck; Cancel, Open the page again and a 5-minute timeout.
- **Remote images**: images load normally; they stay blocked in Spam (and everywhere if you turn on Prevent remote images). Known trackers are still blocked.

## 0.2.0

- **Swift rewrite**: gnative is now a 100% native Swift app (SwiftUI + AppKit), replacing the Rust build.
- **Accounts with color**: each Gmail account has its own color and avatar ring, and an account bar switches between them without mixing selection or notifications.
- **Conversation view**: threads render as a conversation with per-message rows, quoted-text folding and remote-content blocking.
- **Composer**: new message, reply and forward with signatures, drafts and mailto: links.
- **AI**: bring-your-own-key assistance for summaries and replies, kept per account.
- **Per-account Settings**: sync, signature, notifications and AI are configured for each account separately.
- **Menu bar and HUD**: unread count in the menu bar and a quick HUD, plus a Focus Filter to pick which accounts notify you.
- **Updates**: automatic Sparkle checks every hour, with EdDSA-signed releases.

## 0.1.0

- **First Swift build**: native Swift project skeleton with an empty main window and automatic update checks (Sparkle).
