# Changelog

All notable changes to gnative. Each `## <version>` section is used as the
GitHub Release notes and the in-app (Sparkle) update notes.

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
