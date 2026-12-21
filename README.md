<div align="center">

<img src="Branding/AppIcon-1024.png" width="128" alt="gnative app icon">

# gnative

**A fast, native Gmail client for the Mac, built for more than one account.**

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-5B3FD9?logo=apple&logoColor=white)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-5B3FD9)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![Latest release](https://img.shields.io/github/v/release/christiancuri/gnative?color=7A5CFF&label=release)](https://github.com/christiancuri/gnative/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

</div>

> **Status:** in active development. The first public release is on its way.

## Download

**[Download the latest release](https://github.com/christiancuri/gnative/releases/latest)**: open the `.dmg` and drag gnative to Applications.

- Signed with a Developer ID and notarized by Apple, so it opens without Gatekeeper warnings.
- Updates itself through [Sparkle](https://sparkle-project.org).
- Sign in with Google in your browser. gnative talks to the Gmail API directly from your Mac; your mail never passes through anyone else's server.

### Requirements

macOS 26 (Tahoe) or later on an Apple Silicon Mac (M1 or newer).

## Features

- **Every account, always clear.** Each account has its own colour. It shows up in the account rail, on the ring around every sender's avatar and along the conversation line, so you always know which inbox a message landed in.
- **Unified or focused.** Read every account in one inbox, or pick one from the rail (⌃1…⌃9). Mail from another account only shows up as a notification. It never takes over the account you're reading.
- **Native and fast.** Built in Swift with SwiftUI and AppKit. There's a local cache with full-text search, and push updates arrive within seconds.
- **Write without leaving the list.** Compose and reply in the side panel, or pop the draft out into its own window. You get Undo Send, Send Later, templates and signatures.
- **Triage at a glance.** Use hover actions, swipes, snooze, labels, pins and filters, and undo any action with ⌘Z.
- **Login codes, handled.** Verification codes show up in a small HUD and in the menu bar, ready to copy.
- **AI that you control.** Draft, summarize and get reply suggestions with your own API key or your local `claude` and `codex` CLI. Nothing is sent unless you set it up.

## Building from source

Requires Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and [SwiftLint](https://github.com/realm/SwiftLint) (`brew install xcodegen swiftlint`).

```sh
echo <YOUR_TEAM_ID> > .team-id     # Apple development team, kept out of git
make run                            # signed Debug build
make test                           # tests of the GNativeKit package
make lint
```

To sign in from a source build, you need your own Google OAuth Desktop client in `~/.config/gnative/oauth-client.json`.

## License

[MIT](LICENSE)
