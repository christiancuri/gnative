import AppKit
import GNCore
import GNDesign
import SwiftUI

/// What the provider popup offers: "Off" is `ai.enabled == false`.
private enum AIChoice: Hashable, CaseIterable {
    case off, anthropic, openAI, compatible, claudeCode, codex

    var title: String {
        switch self {
        case .off: "Off"
        case .anthropic: "Anthropic (API key)"
        case .openAI: "OpenAI (API key)"
        case .compatible: "OpenAI-compatible server"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }

    var provider: GNCore.AIProvider? {
        switch self {
        case .off: nil
        case .anthropic: .anthropic
        case .openAI: .openai
        case .compatible: .openAICompatible
        case .claudeCode: .claudeCode
        case .codex: .codex
        }
    }

    /// The name in the "What leaves your Mac" diagram.
    var destination: String {
        switch self {
        case .off: "No provider"
        case .anthropic: "Anthropic"
        case .openAI: "OpenAI"
        case .compatible: "Your server"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }

    var usesKey: Bool { self == .anthropic || self == .openAI || self == .compatible }
    var isCLI: Bool { self == .claudeCode || self == .codex }

    init(_ preferences: AIPreferences) {
        guard preferences.enabled else { self = .off; return }
        switch preferences.provider {
        case .anthropic: self = .anthropic
        case .openai: self = .openAI
        case .openAICompatible: self = .compatible
        case .claudeCode, .localAgent: self = .claudeCode
        case .codex: self = .codex
        case .google: self = .off
        }
    }
}

struct AIPane: View {
    let model: SettingsModel
    @State private var tools: [CLIInfo] = []
    @State private var models: [ModelOption] = []
    @State private var connection = ConnectionResult.idle
    @State private var keyDraft = ""
    @State private var keyError: String?
    @State private var keySaved = false

    private var ai: any AISettings { model.services.ai }
    private var preferences: AIPreferences { model.preferences.app.ai }
    private var choice: AIChoice { AIChoice(preferences) }

    private var choiceBinding: Binding<AIChoice> {
        Binding(
            get: { choice },
            set: { value in
                var next = model.preferences.app.ai
                next.enabled = value != .off
                if let provider = value.provider, provider != next.provider {
                    next.provider = provider
                    next.model = ""
                }
                model.preferences.app.ai = next
                connection = .idle
            }
        )
    }

    var body: some View {
        SettingsColumns {
            SettingsGroup(title: "Provider") {
                GNSettingsCard {
                    GNSettingsRow("Provider") { GNPopup(selection: choiceBinding, options: AIChoice.allCases.map { .init($0.title, value: $0) }) }
                    if choice.usesKey { keyRow }
                    if choice == .compatible {
                        GNSettingsRow("Server URL", hint: "For example http://localhost:11434/v1") {
                            SettingsTextField(placeholder: "Server URL", text: model.binding(\.ai.compatibleBaseURL), mono: true, width: 220)
                        }
                    }
                    if choice.isCLI || choice == .anthropic || choice == .openAI || choice == .compatible { modelRow }
                    if choice == .codex { speedRow }
                    if choice.isCLI { effortRow }
                    if choice.isCLI { toolsRows }
                    if choice != .off { connectionRow }
                }
            }
            if choice != .off {
                SettingsGroup(title: "Writing Instructions", footnote: "How you write, the language of summaries, how you sign off.") {
                    GNSettingsCard {
                        TextEditor(text: model.binding(\.ai.writingInstructions))
                            .font(GNFont.control)
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .frame(height: 130)
                            .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
                            .padding(GNSpacing.s)
                            .accessibilityLabel("Writing instructions")
                    }
                }
            }
        } trailing: {
            SettingsGroup(title: "What leaves your Mac", footnote: "Nothing is sent in the background.") {
                PreviewPanel { LeavesYourMacDiagram(destination: choice.destination, local: choice.isCLI, enabled: choice != .off) }
            }
        }
        .task(id: choice) { await refresh() }
    }

    private var keyRow: some View {
        GNSettingsRow(choice == .compatible ? "API key (optional)" : "API key", hint: keyError ?? "Kept in your Keychain, never in a file.") {
            HStack(spacing: 8) {
                if keySaved {
                    Label("Saved in the Keychain", systemImage: "lock").font(GNFont.hint).foregroundStyle(GNToken.ok.color)
                    Button("Remove") { removeKey() }.buttonStyle(GNSecondaryButtonStyle())
                } else {
                    SecureField("Paste a key", text: $keyDraft)
                        .textFieldStyle(.plain).font(GNFont.mono).padding(.horizontal, 10).frame(width: 190, height: 30)
                        .background(GNToken.bgInset.color, in: RoundedRectangle(cornerRadius: GNRadius.field, style: .continuous))
                        .accessibilityLabel("API key")
                    Button("Save") { saveKey() }.buttonStyle(GNSecondaryButtonStyle()).disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    /// Codex only: its fast service tier. The CLI has no flag for it, so gnative passes the `service_tier` setting.
    private var speedRow: some View {
        GNSettingsRow("Speed", hint: "Fast asks Codex for its fast service tier: quicker answers that use your plan faster.") {
            GNPopup(selection: model.binding(\.ai.speed), options: [.init("Standard", value: AISpeed.standard), .init("Fast", value: AISpeed.fast)])
        }
    }

    /// Reasoning effort of the command-line agent; `Default` leaves the tool's own setting.
    private var effortRow: some View {
        let levels: [AIEffortChoice] = choice == .codex ? [.low, .medium, .high, .xhigh] : [.low, .medium, .high, .xhigh, .max]
        let titles: [AIEffortChoice: String] = [.default: "Default", .low: "Low", .medium: "Medium", .high: "High", .xhigh: "Extra high", .max: "Max"]
        return GNSettingsRow("Effort", hint: "How much the model thinks before it answers. Higher is slower.") {
            GNPopup(
                selection: model.binding(\.ai.effort),
                options: ([.default] + levels).map { .init(titles[$0] ?? "", value: $0) }
            )
        }
    }

    private var modelRow: some View {
        GNSettingsRow("Model") {
            GNPopup(
                selection: model.binding(\.ai.model),
                options: (models.isEmpty ? [ModelOption(id: "", title: "Default")] : models).map { .init($0.title, value: $0.id) }
            )
        }
    }

    @ViewBuilder private var toolsRows: some View {
        GNSettingsRow("Command-line Tools", hint: "gnative looks for these on your Mac.") {
            Button("Re-check") { Task { await refresh() } }.buttonStyle(GNSecondaryButtonStyle())
        }
        ForEach(CLITool.allCases, id: \.self) { tool in
            let info = tools.first { $0.tool == tool }
            GNSettingsRow(tool.title) {
                HStack(spacing: 8) {
                    StatusDot(kind: info?.state == .ready ? .ok : (info?.state == .problem ? .bad : .off))
                    Text(statusText(info)).font(info?.path == nil ? GNFont.control : GNFont.mono)
                        .foregroundStyle(GNToken.text2.color).lineLimit(1).truncationMode(.middle)
                        .help(info?.detail ?? "")
                    Button("Locate…") { locate(tool) }.buttonStyle(GNSecondaryButtonStyle())
                }
            }
        }
    }

    private func statusText(_ info: CLIInfo?) -> String {
        guard let info else { return "checking…" }
        switch info.state {
        case .ready: return info.path ?? "ready"
        case .notSignedIn: return "not signed in"
        case .notFound: return "not found"
        case .problem: return "can’t run"
        }
    }

    private var connectionRow: some View {
        GNSettingsRow("Connection") {
            HStack(spacing: 8) {
                switch connection {
                case .idle: EmptyView()
                case .testing: ProgressView().controlSize(.small)
                case let .ok(model, seconds):
                    StatusDot(kind: .ok)
                    Text(String(format: "Replied in %.1f s", seconds)).font(GNFont.control).foregroundStyle(GNToken.text2.color).help(model)
                case let .failed(message):
                    StatusDot(kind: .bad)
                    Text(message).font(GNFont.hint).foregroundStyle(GNToken.danger.color).lineLimit(2).frame(maxWidth: 220, alignment: .trailing)
                }
                Button("Test Connection") { test() }.buttonStyle(GNSecondaryButtonStyle()).disabled(connection == .testing)
            }
        }
    }

    private func refresh() async {
        if let provider = choice.provider { keySaved = ai.hasKey(provider) }
        if choice.isCLI { tools = await ai.cliInfo() }
        if choice != .off { models = await ai.models(for: preferences) }
    }

    private func saveKey() {
        guard let provider = choice.provider else { return }
        do {
            try ai.saveKey(keyDraft, for: provider)
            keyDraft = ""
            keyError = nil
            keySaved = true
            Task { models = await ai.models(for: preferences) }
        } catch {
            keyError = "The Keychain refused the key."
        }
    }

    private func removeKey() {
        guard let provider = choice.provider else { return }
        do {
            try ai.removeKey(for: provider)
            keySaved = false
            keyError = nil
            connection = .idle
        } catch {
            keyError = "The Keychain could not remove the key."
        }
    }

    private func locate(_ tool: CLITool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose the \(tool.title.lowercased()) command-line tool."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await ai.locate(tool, path: url)
            tools = await ai.cliInfo()
        }
    }

    private func test() {
        connection = .testing
        Task { connection = await ai.testConnection(preferences) }
    }
}

/// Your Mac, what leaves it and where it goes. With a CLI the text goes to the tool on this Mac, which talks to its own service.
private struct LeavesYourMacDiagram: View {
    let destination: String
    let local: Bool
    let enabled: Bool

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Label("Your Mac", systemImage: "laptopcomputer").font(GNFont.control).foregroundStyle(GNToken.text2.color).padding(.bottom, 10)
                item("doc.text", "Text of the email you asked about", "Sent on request", "arrow.down", GNToken.accP.color)
                Divider().overlay(GNToken.border.color)
                item("paperclip", "Attachments", "Never leave", "lock", GNToken.ok.color)
                Divider().overlay(GNToken.border.color)
                item("key", "Your key, in the Keychain", "Never leaves", "lock", GNToken.ok.color)
            }
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous).strokeBorder(GNToken.text3.color,
                style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            Rectangle().fill(GNToken.accP.color).frame(width: 2, height: 16)
            Text("Only when you use").font(GNFont.hint).foregroundStyle(GNToken.text3.color)
            FlowChips(items: ["Draft with AI", "Summarize", "Suggest Replies", "Sparkle in quick reply"])
            Rectangle().fill(GNToken.accP.color).frame(width: 2, height: 16)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(GNToken.accP.color)
            HStack(spacing: 12) {
                Image(systemName: local ? "terminal" : "cloud").foregroundStyle(GNToken.text2.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(destination).font(GNFont.control).fontWeight(.bold).foregroundStyle(GNToken.text.color)
                    Text(enabled ? (local ? "The tool on this Mac you chose" : "The provider you chose") : "Nothing is sent").font(GNFont.hint)
                        .foregroundStyle(GNToken.text3.color)
                }
                Spacer()
            }
            .padding(14)
            .background(GNToken.bgRaised.color, in: RoundedRectangle(cornerRadius: GNRadius.sheet, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }

    private func item(_ symbol: String, _ title: String, _ note: String, _ noteSymbol: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(GNToken.text2.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(GNFont.control).foregroundStyle(GNToken.text.color)
                Label(note, systemImage: noteSymbol).font(GNFont.hint).foregroundStyle(tint)
            }
            Spacer()
        }
        .padding(.vertical, 8)
    }
}

/// Pills that wrap onto a second line.
private struct FlowChips: View {
    let items: [String]

    var body: some View {
        let half = (items.count + 1) / 2
        VStack(spacing: 8) {
            HStack(spacing: 8) { ForEach(items.prefix(half), id: \.self, content: chip) }
            HStack(spacing: 8) { ForEach(items.dropFirst(half), id: \.self, content: chip) }
        }
    }

    private func chip(_ title: String) -> some View {
        Label(title, systemImage: "sparkles").font(GNFont.control).foregroundStyle(GNToken.text.color)
            .padding(.horizontal, 12).frame(height: 30)
            .background(GNToken.bgRaised.color, in: Capsule())
            .overlay(Capsule().strokeBorder(GNToken.border.color))
    }
}
