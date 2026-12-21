import Foundation
import GNAppCore
import GNAuth
import GNCore
import GNStore
import GNSync

// gnative-probe: dev-only. Logs into ONE test account (the allowlist ~/.config/gnative/test-accounts.toml decides), runs the initial
// sync and prints counts only. Never subjects, addresses or content.
//
//   swift run gnative-probe            initial sync, then counts
//   swift run gnative-probe --watch    keep the push connection and print events (kind, account number, count)

func say(_ text: String) {
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data(("gnative-probe: " + text + "\n").utf8))
    exit(1)
}

func kindName(_ kind: SyncEvent.Kind) -> (String, Int) {
    switch kind {
    case let .threadsChanged(ids): ("threadsChanged", ids.count)
    case .labelsChanged: ("labelsChanged", 0)
    case let .newMessages(messages): ("newMessages", messages.count)
    case let .progress(done, _): ("progress", done)
    case let .status(status): ("status." + String(describing: status).split(separator: "(").first.map(String.init)!, 0)
    case .actionFailed: ("actionFailed", 0)
    case .send: ("send", 0)
    case .snoozeWoke: ("snoozeWoke", 0)
    case .contactsChanged: ("contactsChanged", 0)
    case .waiting: ("waiting", 0)
    }
}

let usage = """
usage: gnative-probe [--watch]
  (no flags)  log in with ONE test account (browser), run the initial sync, print counts only
  --watch     same, then keep the push connection and print events (kind, account, count)
  -h, --help  print this text and exit
The account must be listed in ~/.config/gnative/test-accounts.toml.
"""
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.contains("--help") || arguments.contains("-h") {
    say(usage)
    exit(0)
}
if let unknown = arguments.first(where: { $0 != "--watch" }) {
    FileHandle.standardError.write(Data("gnative-probe: unknown argument \(unknown)\n\(usage)\n".utf8))
    exit(64)
}
let watch = arguments.contains("--watch")
guard let allowlist = TestAccountAllowlist.load(), !allowlist.accounts.isEmpty else {
    fail("no allowlist at ~/.config/gnative/test-accounts.toml (accounts = [\"...\"]); refusing to run")
}
let oauth: OAuthClient
do { oauth = try OAuthClient.load() } catch { fail("OAuth client not configured (GNATIVE_OAUTH_CLIENT_ID/SECRET or ~/.config/gnative/oauth-client.json)") }
let google = GoogleSignIn(client: oauth)

struct Refused: Error {}
let signIn: @Sendable (String?) async throws -> SignInResult = { hint in
    let result = try await google.signIn(loginHint: hint) { url in
        say("Open the browser to sign in with a TEST account...")
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = [url.absoluteString]
        try? open.run()
    }
    // The allowlist is checked before anything is stored: a refused account leaves no credential behind.
    guard allowlist.allows(result.email) else {
        // The grant exists at Google already: revoke it so a refused account keeps no live token.
        let throwaway = try? await AccountAuthenticator.enroll(result, client: oauth, store: InMemoryTokenStore())
        try? await throwaway?.signOut(revoke: true)
        say("refused: the signed-in account is not in the allowlist; its token was revoked")
        throw Refused()
    }
    return result
}

let scratch = FileManager.default.temporaryDirectory.appending(path: "gnative-probe-\(UUID().uuidString)", directoryHint: .isDirectory)
defer { try? FileManager.default.removeItem(at: scratch) }
let store: MailStore
do { store = try MailStore.open(at: scratch.appending(path: "mail.sqlite")) } catch { fail("could not open the scratch store") }
var configuration = AppServicesConfiguration(
    store: store, tokenStore: InMemoryTokenStore(), oauthClient: oauth, signIn: signIn, colors: NoColors()
)
configuration.revokeOnRemove = false
let services = AppServices(configuration: configuration)

struct NoColors: AccountColorAssigning {
    func assignColor(to account: AccountID) async {}
    func removeColor(of account: AccountID) async {}
}

let events = services.syncEvents
let started = Date()
let finished = Task { () -> Bool in
    for await event in events {
        if case let .status(status) = event.kind, case .idle = status { return true }
        if case let .status(status) = event.kind, case .loginExpired = status { return false }
    }
    return false
}

do { try await services.start() } catch { fail("start failed") }
let account: Account
do { account = try await services.addAccount() } catch is Refused { exit(2) } catch { fail("sign-in failed: \(error)") }
say("signed in (test account allowlisted); syncing...")

let timeout = Task { try? await Task.sleep(for: .seconds(600)); finished.cancel() }
let ok = await finished.value
timeout.cancel()
guard ok else { fail("initial sync did not finish") }
let elapsed = Date().timeIntervalSince(started)

let labels = (try? await store.labels(accountID: account.id)) ?? []
say("labels: \(labels.count) (user: \(labels.filter { $0.kind == .user }.count))")
for (name, id) in [("Inbox", SystemLabel.inbox), ("Sent", SystemLabel.sent), ("Drafts", SystemLabel.draft), ("Spam", SystemLabel.spam),
                   ("Trash", SystemLabel.trash), ("Starred", SystemLabel.starred)] {
    let count = (try? await store.threads(in: .label(account.id, id), limit: 100_000).threads.count) ?? 0
    say("threads \(name): \(count)")
}
let all = (try? await store.threads(in: .allMail(account.id), limit: 100_000).threads.count) ?? 0
say("threads All Mail: \(all)")
let unread = await services.unreadSummary()
say("unread inbox: \(unread.total)")
say(String(format: "initial sync: %.1fs", elapsed))

if watch {
    say("watching (Ctrl-C to stop); events print as: kind account=1 count")
    for await event in services.syncEvents {
        let (name, count) = kindName(event.kind)
        say("\(name) account=1 count=\(count)")
    }
}
await services.shutdown()
