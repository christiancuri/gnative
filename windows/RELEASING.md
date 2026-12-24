# Releasing gnative for Windows

Installer and updates are made with [Velopack](https://velopack.io) and hosted on one GitHub release with a fixed tag,
`windows-feed`. The app reads it 30 seconds after launch and then every hour, downloads a new version in the background,
and installs it when the user clicks "Restart to update" (bottom of the account rail) or closes the app.

macOS releases are separate (`make publish`). The two share the repository, so one rule matters above all:
**`windows-feed` must never be "latest"**. Sparkle reads `releases/latest/download/appcast.xml`; if "latest" were a Windows
release, every Mac would stop updating. The release is therefore a prerelease created with `--latest=false`, and
`publish.sh` checks that "latest" is the same before and after.

Windows tags of the form `win-v<x.y.z>` are not used for releases: there is one fixed `windows-feed` release whose
`releases.win-x64.json` lists every version.

## What is published

| Asset of `windows-feed` | Rule |
|---|---|
| `releases.win-x64.json` | The feed. Replaced each time; always lists every version |
| `gnative-<v>-win-x64-delta.nupkg` | Never replaced, never deleted: a client that skipped versions needs them all |
| `gnative-<v>-win-x64-full.nupkg` | Never replaced. The current and the previous one stay |
| `gnative-win-x64-Setup.exe` | The download link for users. Replaced each time |
| `gnative-win-x64-checksums.txt` | SHA-256 of the files of the newest version. Replaced each time |

Download link:
`https://github.com/christiancuri/gnative/releases/download/windows-feed/gnative-win-x64-Setup.exe`

Keep GitHub's "immutable releases" setting off: it would freeze this release. Never reuse a version number, not even for a
release that was withdrawn or never finished: installed apps patch from their own copy of it.

## Names

- PackId `gnative`: the install folder is `%LOCALAPPDATA%\gnative`. Velopack empties it on every update.
- The user's data is in `%LOCALAPPDATA%\gnative Data`. No install or uninstall step touches it.
- Publisher shown in Settings › Apps: Copera LLC. Shortcut: Start menu only.
- The version is `<Version>` in `windows/Directory.Build.props`; `build.ps1 -Version` overrides it. The first public version is 0.1.0.

## A normal release

There is no GitHub workflow for Windows. The app is built on a Windows machine; signing, packing and publishing happen on the
owner's Mac, so no signing credential reaches GitHub or a Windows machine.

1. Commit everything to `main`. Pick a version greater than the live one (Windows has its own numbers) and set it in
   `windows/Directory.Build.props`.
2. On the Windows machine, with the .NET 10 SDK and the repository at that commit:

   ```powershell
   ./windows/scripts/build.ps1 -Version <version>     # windows/artifacts/build/<version>
   ```

   Run the tests there too (`dotnet test windows/GNative.slnx`). Copy the folder to the Mac as `build/windows-build-<version>`.
3. On the Mac, sign and pack it, then try the installer on a Windows PC:

   ```bash
   windows/scripts/pack.sh build/windows-build-<version>          # result in build/windows-<version>
   ```

4. Publish **those same files**:

   ```bash
   windows/scripts/publish.sh build/windows-<version>             # dry run, the default
   windows/scripts/publish.sh build/windows-<version> --publish
   ```

5. On a PC with the previous version, wait 30 seconds after opening the app and check that "Restart to update" appears.

Keep `build/windows-<version>` of the last versions: a rollback needs the previous Setup.exe.

`publish.sh` uploads in an order that is safe to stop at any point: packages under new names, verified through the public
URL; then the feed, which is the moment the version goes live; then Setup.exe and the checksums; then old full packages are
deleted. If it stops, run it again with the same folder. While the feed file is being replaced it is missing for a moment;
apps that check right then find no update and try again an hour later.

## The first release

The same, with `--first-release` for both `pack.sh` and `publish.sh`. That creates `windows-feed`. Without the flag, a missing
feed is an error, because starting a new one by accident would drop every older version.

Before it, try the installer on a real Windows 11 PC. Afterwards, check that
`gh release view --repo christiancuri/gnative --json tagName` still shows the macOS version.

## Signing

Program files and Setup.exe are signed with **Azure Artifact Signing** (publisher: Copera LLC). The key never leaves Azure.

Set up a Mac once:

```bash
brew install azure-cli jsign osslsigncode jq
dotnet tool install -g vpk --version <the Velopack version in windows/Directory.Packages.props>
az login        # a user with the role "Artifact Signing Certificate Profile Signer"
```

and write the gitignored `.azure-signing` in the repo root; `pack.sh` lists its three keys (copy it from another Windows
app of the same publisher). Never commit it.

- `sign.sh` signs only what has no signature. The .NET, Windows App SDK and WebView2 files keep Microsoft's.
- The certificate lasts three days and Azure renews it. Every signature is timestamped, so it stays valid afterwards.
- `pack.sh` opens the finished package and stops if any program file has no signature, or if one of ours has another publisher
  or was changed. Windows has the last word: `Get-AuthenticodeSignature <file>` must say `Valid`.

## Rollback

Apps never go back to a lower version. The fix for people who already have the bad version is always **a new, higher
version** made from the old code (`git revert`, then a normal release). To stop more people from getting the bad one
meanwhile, take it out of the feed:

```bash
R=christiancuri/gnative; BAD=0.1.2; F=releases.win-x64.json
gh release download windows-feed --repo $R --pattern $F --dir rollback
jq -c --arg v "$BAD" '.Assets |= map(select(.Version != $v))' rollback/$F > rollback/new.json
mv rollback/new.json rollback/$F
gh release upload windows-feed rollback/$F --repo $R --clobber
```

Then put back the previous Setup.exe and checksums, from that version's `build/windows-<version>`:
`gh release upload windows-feed <folder>/gnative-win-x64-Setup.exe <folder>/gnative-win-x64-checksums.txt --repo $R --clobber`.
Leave the bad version's packages alone. The next release must have a number above the bad one, even though the feed no longer
lists it.

## What users see

SmartScreen looks at the signature and at reputation, which a new publisher builds over weeks, so a warning is possible. If it
shows up, **More info** names Copera LLC as the publisher and offers **Run anyway**. Always sign with the same certificate
profile, because reputation belongs to the publisher. On the test VM (Windows Server 2025) a signed Setup.exe marked as
downloaded opened with no warning; Windows 11, Smart App Control and other antivirus programs are not checked.

## Install and uninstall

Setup needs no administrator rights and asks nothing: it shows a small progress window for a few seconds. It installs to
`%LOCALAPPDATA%\gnative`, adds a Start menu shortcut and an entry in Settings › Apps, and opens the app. Uninstalling removes
those three. The data in `%LOCALAPPDATA%\gnative Data` stays. The program folder disappears a few seconds after the uninstaller
ends; installing again within those seconds can fail once.

## Tests

- `dotnet test windows/GNative.Portable.slnf` includes `windows/tests/GNative.Updates.Tests`.
- `windows/scripts/test-publish.sh` runs `publish.sh` against a stand-in for GitHub.
- `gnative.exe --update-feed http://127.0.0.1:<port>/` makes that one launch read updates from a server on the same machine,
  to rehearse an update of the installed app. Only plain `http` to a loopback address is accepted, and it is neither stored nor
  passed on when the app restarts.
- `FEED_URL=http://127.0.0.1:<port> windows/scripts/pack.sh <build> --out <folder>` rehearses a release against a local feed.
