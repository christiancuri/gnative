# gnative — project rules

A native Gmail client. Name `gnative`, bundle id `dev.christiancuri.gnative`.
- **macOS** (released): macOS 26+ on Apple Silicon, in **Swift** (Swift 6, SwiftUI + AppKit), at the repository root.
- **Windows** (in development): Windows 11 x64, in **C# / .NET 10 with WinUI 3**, in `windows/`. Plan: `docs/plans/windows.md`. The sections below are about macOS unless they say otherwise.
- The app was rewritten from Rust to Swift in December 2026. The Rust app is kept locally in `legacy/` (not in git) as a behavior reference only: read it, never edit or build it.
- **UI direction:** the design handoff in `~/workspace/design/gnative/` (account rail, account ring, conversation line, per-account Settings).
- Everything in the repository is in English: code, comments, logs, UI text and docs.

## Roles (non-negotiable)
- **Orchestrator:** the main session runs **Claude Opus 5.5** (`claude-opus-5-5`). Start it with `claude --model claude-opus-5-5 --add-dir ../gnative-server`.
- **What the orchestrator does:** plans; writes specs and docs; hands out work; reviews diffs; runs verification. **The orchestrator never writes or edits code.**
- **Who writes code:** **Claude Sonnet 5.5** executors (`claude-sonnet-5-5`), the `executor-*` agents in `.claude/agents/`. That covers Swift, C#/XAML, JS/CSS, the server's TypeScript, scripts, `project.yml`, `Package.swift`, the `Makefile`, tests, CI and hooks.
- **Orchestrator-owned:** docs and declarative config (`docs/**`, `*.md`, `.claude/agents/*.md`, `.claude/settings.json`).
- **Cost:** at most 2–3 executors at a time. Larger batches only with the user's go-ahead.

## Work cycle
1. The orchestrator writes the spec in `docs/specs/<ID>.md` (template `_template.md`), with the files each executor owns and measurable acceptance criteria.
2. Executors run in parallel in the same worktree, each only in its own files. Don't use `isolation: worktree` unless a spike is approved.
3. The executor runs the spec's verification and reports in the fixed format.
4. The orchestrator reads the diff, reruns verification and accepts or sends it back to the **same** agent (`SendMessage`).
5. The orchestrator updates `docs/HANDOFF.md` and `docs/lessons.md`.

## Working notes are local
`docs/` holds the working notes (specs, plans, design decisions, handoff, lessons, screenshot evidence). They are **not versioned**: only `docs/images/` (the README images) is in git. When resuming a session, read `docs/HANDOFF.md` first.

## Project (same pattern as UltraShot, `~/workspace/personal/screenshot`)
- **XcodeGen:** `project.yml` is the single source of identifiers, signing, entitlements and Info.plist. The generated `.xcodeproj` is not in git (`make gen`).
- **Logic:** all logic and tests live in the local SwiftPM package `Packages/GNativeKit`. The app target only holds the interface and composition.
- **Makefile:** `make gen | build | run | test | lint | release VERSION=x.y.z | publish VERSION=x.y.z`.
- **Signing:** Debug is signed with Apple Development. Release goes through `scripts/release.sh`: archive with `-allowProvisioningUpdates`, Developer ID export (Xcode cloud-managed signing, no local certificate), notarization, staple and DMG.
- **Team id:** in `.team-id` (gitignored) or `$TEAM_ID`. Never printed or committed.
- **Notarization:** the `apple-notary` notarytool profile, shared with the other apps.
- **Updates:** Sparkle 2 through GitHub Releases, with `appcast.xml` at `releases/latest/download`.
  - The EdDSA key is in the login keychain, account `gnative` (`make sparkle-key`).
  - Only the public key goes in `project.yml` (`SUPublicEDKey`).
- **Distribution:** no App Sandbox, hardened runtime on.

## Swift conventions
- **Language and platform:** Swift 6 with `SWIFT_STRICT_CONCURRENCY: complete` and `ExistentialAny`. arm64 only, macOS 26.0 minimum.
- **UI:** state in `@Observable` types isolated to the `@MainActor`; AppKit only on the main thread. SwiftUI by default; AppKit (`NSTableView`, `NSOutlineView`, token field) when performance or behavior calls for it.
- **Sync:** sync and networking in `actor`s, one per account, that never touch the UI.
- **Stable selection:** selection, notifications and navigation always by stable id (`accountId` + mailbox + thread). An event from one account never changes another account's selection.
- **Logs and errors:** `os.Logger` for logs, no `print` in product code. Typed errors in the packages.
- **Tests and style:** Swift Testing; `swiftlint lint --strict` with no violations.
- **Dependencies:** only what's needed, pinned to exact versions in `project.yml` (GRDB, Sparkle).

## Windows (`windows/`)
- **Layout:** `GNative.Core` (`net10.0`, no Windows APIs, also tested on the Mac), `GNative.Desktop` (view models and services, no XAML), `GNative.App` (WinUI 3), `tests/` (xUnit).
- **Behavior reference:** the Swift app. Port its tests with the code. Cases both engines must agree on go in `shared/vectors/*.json` and are read by both test suites.
- **Same rules as the Mac:** one sync worker per account that never touches the UI, selection by stable id, no loose colors, no real data.
- **Code:** nullable on, warnings as errors, exact package versions in `windows/Directory.Packages.props`.
- **Data:** `%LOCALAPPDATA%\gnative Data\` (never `%LOCALAPPDATA%\gnative`, which is the install folder). Tokens and AI keys in DPAPI files, never in plain text.
- **Two devices, one account:** quitting or removing an account on one device must not stop push or sign out the other.
- **Releases:** one fixed GitHub release `windows-feed` (prerelease, `--latest=false`) holding the Velopack feed; `windows/RELEASING.md` and `windows/scripts/publish.sh`. It must never be "latest": the Mac's Sparkle feed is read from the "latest" release. Signed with Azure Artifact Signing (Copera LLC) from the Mac.
- **Building and testing:** Core and Desktop on the Mac with `~/.dotnet/dotnet`; the app and every screen on the remote machine through the `windows-native-testing` user skill. Only allowlisted test accounts may sign in there, and they are removed afterwards.

## Stable contracts (don't change)
- **Keychain:** services `dev.christiancuri.gnative` (tokens) and `dev.christiancuri.gnative.ai` (AI keys).
- **Data:** `~/Library/Application Support/gnative/mail.sqlite`.
- **Preferences:** `gn.pref.*` in user defaults.
- **Push:** protocol v1 of `../gnative-server`.
- **Web:** the `gn` JS bridge and the `x-gn://app` scheme for the assets in `web/`.

## Minimum verification
- App: `make lint && make test`, then `make build` with no warnings.
- Windows: `~/.dotnet/dotnet test windows/GNative.Portable.slnf`, then build the app on the remote machine with no warnings.
- Server: `pnpm lint && pnpm type-check && pnpm test` in `../gnative-server`.
- UI: screenshots with fictitious data in light and dark themes, compared with the design handoff when the spec asks.

## Commits
- Only when the user asks, with `git commit -m "$(ccm)"`. `ccm` rejects diffs over ~1 MB: split large changes into several commits.
- Never `--no-verify`. Never push, rebase or switch branches without being asked.

## Clean room and privacy
- **Mimestream:** black-box observation only. Decompiling, intercepting TLS, or opening or copying the bundle's resources is forbidden.
- **Design folder:** shaders, scripts and `generated*.png` images belong to the mock and never go in the repository. Mock icons (Lucide) are replaced by the app's own.
- **Personal data:** no real personal data in screenshots, logs, fixtures or commits; only test accounts and fictitious data. Tools that write to Gmail check the allowlist in `~/.config/gnative/test-accounts.toml`.
- **Secrets:** the OAuth client (`~/.config/gnative/oauth-client.json`), tokens and Sparkle keys live only in the Keychain or in 0600 files outside the repository. Never in chat, logs or git.
- **Public repository:** this repo is public. Before committing, make sure nothing from `legacy/`, `docs/` (except `docs/images/`) or the design folder is staged.
