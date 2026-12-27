<div align="center">

<img src="docs/images/icon.png" width="128" alt="gnative app icon">

# gnative

**A fast, native Gmail client for the Mac, built for more than one account.**

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-5B3FD9?logo=apple&logoColor=white)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-5B3FD9)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![Latest release](https://img.shields.io/github/v/release/christiancuri/gnative?color=7A5CFF&label=release)](https://github.com/christiancuri/gnative/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/hero-light.png">
  <img src="docs/images/hero.png" alt="gnative's main window: the account rail with three colored accounts, the sidebar with mailboxes and labels by account, the unified inbox, and a conversation with attachments, reply suggestions and a reply box sending from the Personal account" width="100%">
</picture>

</div>

> [!IMPORTANT]
> **This repository is discontinued.** Development continues at
> **[Copera-ai/copera-mail](https://github.com/Copera-ai/copera-mail)** as Copera Mail.
> The apps stay open source there. This repository is no longer maintained, and gnative 0.5.0 (macOS)
> and 0.2.0 (Windows) are its final releases.

## Download

**[Download the latest release](https://github.com/christiancuri/gnative/releases/latest)**: open the `.dmg` and drag gnative to Applications.

- Signed with a Developer ID and notarized by Apple, so it opens without Gatekeeper warnings.
- Updates itself through [Sparkle](https://sparkle-project.org). It checks once an hour; you can turn automatic checks off in Settings › Advanced › Software Updates.
- On first launch, a short onboarding signs you in with Google in your browser, asks for notifications and offers to make gnative your default mail app.

### Requirements

macOS 26 (Tahoe) or later on an Apple Silicon Mac (M1 or newer), and one or more Gmail or Google Workspace accounts.

## Features

- **Every account, always clear.** Each account has its own color. It shows on the account rail, on the ring around every sender's avatar, on the conversation line and on the Send button, so you always know which inbox a message belongs to and which address you're writing from.
- **Unified or focused.** Read every account in one inbox, or pick one from the rail (⌃1…⌃9, ⌃0 for all). Mail that arrives for another account only shows up as a notification and a counter. It never takes over the account you're reading, and clicking the notification opens that account and conversation.
- **Native and fast.** Built in Swift with SwiftUI and AppKit. A local cache with full-text search keeps the list instant, offline included.
- **Conversations that read well.** Messages stack as a conversation with quoted text folded, attachments with previews, remote images and trackers blocked until you allow them, and one-click unsubscribe.
- **Write without leaving the list.** Compose and reply in the side panel, or pop the draft out into its own window. Undo Send, Send Later, templates, signatures and an offline outbox are built in.
- **Triage at a glance.** Hover actions, configurable swipes, snooze, labels, favorites and Gmail filters, with ⌘Z to undo any action.
- **Login codes, handled.** Verification codes and sign-in links show up in a small HUD and in the menu bar, ready to copy.
- **AI that you control.** Draft, summarize and get reply suggestions with your own Anthropic or OpenAI key, or your local `claude` and `codex` CLI. Nothing is sent anywhere unless you set it up.
- **Fits in.** Three shortcut sets (gnative, Apple Mail, Gmail with single keys), a menu bar extra, a Focus Filter that picks which accounts show and notify, `mailto:` links and settings per account.

<table>
  <tr>
    <td width="50%"><img src="docs/images/composer-panel.png" alt="New message in the side panel, sending from the Atelier account, with the Send button in the account color"></td>
    <td width="50%"><img src="docs/images/ai-home.png" alt="Draft with AI: a prompt box with a gradient in the account colors and the account picked automatically for the recipient"></td>
  </tr>
  <tr>
    <td align="center"><sub>Compose in the side panel, from the account you pick</sub></td>
    <td align="center"><sub>Draft with AI picks the right account for the recipient</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/account-colour.png" alt="Settings › Account: 16 thread colors, a custom color with a hue slider, and a preview in dark and light themes"></td>
    <td><img src="docs/images/list-swipes.png" alt="Settings › List &amp; Swipes: a sample row with Star, Unread, Archive and Trash on short and long swipes"></td>
  </tr>
  <tr>
    <td align="center"><sub>A color for each account, with dark and light variants</sub></td>
    <td align="center"><sub>Swipe actions you choose</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/code-hud.png" alt="Code HUD: a GitHub code with Copy Code, a Notion sign-in link with Open Link, and a Sent late notice"></td>
    <td><img src="docs/images/menu-bar.png" alt="Menu bar menu: unread messages per account, codes from the last 15 minutes, New Message, Check for Mail, Settings and Quit"></td>
  </tr>
  <tr>
    <td align="center"><sub>Login codes and links in a HUD over any app</sub></td>
    <td align="center"><sub>Unread counts and recent codes in the menu bar</sub></td>
  </tr>
</table>

## Keyboard shortcuts

The default (gnative) set. Settings › Shortcuts switches to the Apple Mail or Gmail set.

| Shortcut | Action |
| --- | --- |
| ⌘N | New message |
| ⌘R / ⇧⌘R / ⇧⌘F | Reply / Reply All / Forward |
| ⌃⌘A | Archive |
| ⌘⌫ | Move to Trash |
| ⇧⌘U | Mark as Unread |
| ⇧⌘L | Star |
| ⌘L / ⇧⌘M | Edit Labels / Move to… |
| ⌘] / ⌘[ | Next / previous conversation |
| ⌥⌘F | Search mail |
| ⇧⌘O | Go to Folder… |
| ⌘1…⌘7 | Inbox, Starred, Drafts, Sent, All Mail, Spam, Trash |
| ⌃1…⌃9 / ⌃0 | Switch to an account / all accounts |
| ⌘Z | Undo the last action |

The Gmail set adds single keys when no text field has focus: `c` compose, `r` `a` `f` reply, reply all and forward, `e` archive, `#` trash, `j` `k` next and previous, `s` star, `u` unread, `/` search, and `g` then `i` `s` `d` `t` `a` to go to a mailbox.

## Privacy

- **Your mail goes between your Mac and Google.** gnative talks to the Gmail and People APIs directly with an OAuth token that stays in your Keychain. There is no gnative account, no analytics and no tracking.
- **New-mail push.** To learn about new mail within seconds, gnative keeps a WebSocket open to a small push relay. The relay receives a hash of your address and a Google ID token to verify it, and only ever sends "something changed". It never sees your mail.
- **Sender logos.** Logos come from the sender's own domain (BIMI and the site icon), with no third-party service. Turn them off in Settings › Reading & Privacy.
- **AI is opt-in.** Messages are only sent to Anthropic or OpenAI with your own key, or to your local CLI, and only when you use an AI feature.
- **Updates.** The update check reads this repository's GitHub Releases.
- Data lives on your Mac: the mail cache in `~/Library/Application Support/gnative/mail.sqlite`, tokens and AI keys in the Keychain (services `dev.christiancuri.gnative` and `dev.christiancuri.gnative.ai`), preferences under `gn.pref.*`. Removing an account deletes its cache and its token from this Mac; revoking gnative's access at Google is optional (a checkbox in the removal dialog) because it may sign out your other devices.

## Build from source

Requirements: macOS 26+, Apple Silicon, Xcode 26+, an Apple Development signing identity and

```sh
brew install xcodegen swiftlint
echo "<your team id>" > .team-id   # gitignored; or export TEAM_ID
```

To sign in from a build of your own you need a Google OAuth client of type Desktop with the Gmail API and People API enabled. Put it in `~/.config/gnative/oauth-client.json` (the JSON Google Cloud Console downloads), or set `GNATIVE_OAUTH_CLIENT_ID` and `GNATIVE_OAUTH_CLIENT_SECRET`. It is never read from the repository.

| Command | What it does |
| --- | --- |
| `make gen` | Generate `gnative.xcodeproj` from `project.yml` (the project is not committed) |
| `make build` | Signed Debug build (arm64) into `build/DerivedData` |
| `make run` | `make build`, then open the app |
| `make test` | Run the `GNativeKit` test suite (`swift test`) |
| `make lint` | `swiftlint lint --strict` |
| `make sparkle-key` | Create (first use) and print the Sparkle EdDSA public key |
| `make clean` | Remove `build/`, the generated project and the package build |

Run with `GN_FIXTURES=1` to open the app on fictitious accounts and mail, with no network, for UI work and screenshots.

Logs use the subsystem `dev.christiancuri.gnative`:

```sh
log stream --info --predicate 'subsystem == "dev.christiancuri.gnative"'
```

## Project structure

```
GNative/                 The app (SwiftUI + AppKit)
  App/                   Boot, live services, preferences, notifications
  MainWindow/            Account rail, sidebar, thread list, label sheets
  Reader/                Conversation view, reply box, message window
  Composer/              Side panel and window composer
  AIHome/                Draft with AI
  Settings/              App panes, per-account pages, filters
  Onboarding/            First-run steps
  Menus/                 Menu bar commands and single-key shortcuts
  MenuBarExtra/          Status item menu
  CodeHUD/               Login code and link HUD
  System/                mailto:, default mail app, Focus Filter
  Fixtures/              Fictitious data for GN_FIXTURES=1
Packages/GNativeKit/     All logic and its tests
  GNCore                 Ids, models, preferences, shortcuts, selection
  GNStore                SQLite cache (GRDB), full-text search, outbox
  GNGmail                Gmail and People API client, batching, quota
  GNAuth                 Google sign-in (PKCE, loopback), Keychain tokens
  GNMime                 MIME parsing and building, quotes, login codes
  GNSync                 One sync actor per account
  GNPush                 Push relay client
  GNSearch               Gmail query parser and local search
  GNAI                   Anthropic, OpenAI and local CLI providers
  GNAvatar               Contact photos, BIMI and domain logos
  GNWeb                  Message rendering (WKWebView, CSP), composer bridge
  GNDesign               Colors, account palette, components
  GNAppCore              Services that tie it together
web/composer/            The composer's rich-text editor
Branding/                App icon source
scripts/                 release.sh, publish.sh, sparkle-tools.sh
project.yml              XcodeGen spec
```

## Releasing

Releases are tagged `v<x.y.z>` and published as GitHub Releases. The build number is the commit count, so it always grows.

```sh
make release VERSION=0.3.0              # signed, notarized and stapled DMG + zip + checksums in build/release/dist
make publish VERSION=0.3.0 DRY_RUN=1    # preview the whole publish without building or uploading
make publish VERSION=0.3.0              # build, extend the Sparkle appcast, tag, push and create the release
```

Before publishing, add a `## 0.3.0` section to [`CHANGELOG.md`](CHANGELOG.md): it becomes both the GitHub Release notes and the Sparkle update notes. `make publish` runs on a clean `main` that matches `origin/main`.

Every release carries the full Sparkle appcast (`appcast.xml`, all versions, newest first) as an asset, so the app's feed is always `https://github.com/christiancuri/gnative/releases/latest/download/appcast.xml`. Each item points at that version's DMG and is signed with the EdDSA key.

One-time setup:

- A Developer ID signing identity for your team (`TEAM_ID` or `.team-id`). Xcode's cloud-managed signing works.
- A notarytool keychain profile named `apple-notary` (`xcrun notarytool store-credentials apple-notary ...`). Override it with `NOTARY_PROFILE`.
- The Sparkle EdDSA key in the login keychain under the account `gnative`. `make sparkle-key` prints the public key (`SUPublicEDKey` in `project.yml`) and creates the key on first use. Back up the private key safely: without it, existing installs can't verify new updates.

See [`scripts/release.sh`](scripts/release.sh) and [`scripts/publish.sh`](scripts/publish.sh) for every step and environment variable.

## Acknowledgements

- [GRDB](https://github.com/groue/GRDB.swift) by Gwendal Roué.
- [Sparkle](https://sparkle-project.org) for updates.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) and [SwiftLint](https://github.com/realm/SwiftLint).

## License

[MIT](LICENSE) © Christian Curi
