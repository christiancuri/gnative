import Foundation

/// Where the model runs.
public enum ProviderKind: Sendable, Hashable {
    case anthropic
    case openAI
    case openAICompatible
    case claudeCLI
    case codexCLI
}

/// What a model accepts besides the basic request.
public struct ModelCaps: Equatable, Sendable {
    /// Effort levels accepted; empty when the model takes no effort (the UI hides the control).
    public var effortLevels: [Effort]
    /// The effort the model uses when the field is omitted ("Model default").
    public var defaultEffort: Effort?
    /// Accepts fast mode (Anthropic API only).
    public var fast: Bool

    public init(effortLevels: [Effort] = [], defaultEffort: Effort? = nil, fast: Bool = false) {
        self.effortLevels = effortLevels
        self.defaultEffort = defaultEffort
        self.fast = fast
    }

    public func supportsEffort(_ effort: Effort) -> Bool { effortLevels.contains(effort) }
}

/// A model of the list.
public struct ModelInfo: Equatable, Sendable {
    /// The identifier sent to the provider; empty is "the CLI default".
    public var id: String
    /// The name shown in the list (Anthropic's `display_name`; the `id` when there is none).
    public var displayName: String
    public var caps: ModelCaps

    public init(id: String, displayName: String, caps: ModelCaps) {
        self.id = id
        self.displayName = displayName
        self.caps = caps
    }
}

/// The two chosen models: the main one (draft and quick reply) and the one for quick tasks (summary and suggestions). An empty id
/// means "the CLI default" in the CLI providers.
public struct ModelSelection: Equatable, Sendable {
    public var model: String
    public var fastModel: String

    public init(model: String, fastModel: String) {
        self.model = model
        self.fastModel = fastModel
    }

    /// The current defaults of each provider.
    public static func defaults(_ kind: ProviderKind) -> ModelSelection {
        switch kind {
        case .anthropic, .claudeCLI: ModelSelection(model: AnthropicProvider.defaultModel, fastModel: AnthropicProvider.defaultShortModel)
        case .openAI: ModelSelection(model: OpenAIProvider.defaultModel, fastModel: OpenAIProvider.defaultShortModel)
        case .openAICompatible, .codexCLI: ModelSelection(model: "", fastModel: "")
        }
    }

    /// The model of the task: the short ones use the second.
    public func model(for task: AITask) -> String { task.isShort ? fastModel : model }
}

/// Model capabilities from the built-in tables. For Anthropic with `/v1/models`, prefer `ModelInfo.caps` (which use the
/// server's `capabilities` when it reports them).
public func modelCaps(_ kind: ProviderKind, _ id: String) -> ModelCaps {
    switch kind {
    case .anthropic: ModelTables.anthropic(id)
    case .openAI: ModelTables.openAI(id)
    case .openAICompatible: ModelCaps()
    case .claudeCLI: ModelTables.claudeCLI(id)
    case .codexCLI: ModelTables.codex()
    }
}

enum ModelTables {
    static let allEfforts: [Effort] = [.low, .medium, .high, .xhigh, .max]
    static let noXHighEfforts: [Effort] = [.low, .medium, .high, .max]
    static let basicEfforts: [Effort] = [.low, .medium, .high]
    /// Anthropic models with fast mode (`speed: "fast"`).
    static let fastModels: Set<String> = ["claude-opus-5-5", "claude-opus-5", "claude-opus-4-8"]

    /// Strips the date suffix (`-20260101`) of an Anthropic id.
    static func stripDate(_ id: String) -> String {
        guard let dash = id.lastIndex(of: "-") else { return id }
        let tail = id[id.index(after: dash)...]
        return tail.utf8.count == 8 && tail.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 } ? String(id[..<dash]) : id
    }

    /// `claude-<family>-<major>[-<minor>]` gives (family, major, minor).
    static func anthropicVersion(_ base: String) -> (family: String, major: Int, minor: Int)? {
        guard base.hasPrefix("claude-") else { return nil }
        let parts = base.dropFirst("claude-".count).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count >= 2, let major = Int(parts[1]) else { return nil }
        let minor = parts.count > 2 ? Int(parts[2]) ?? 0 : 0
        return (String(parts[0]), major, minor)
    }

    static func anthropic(_ id: String) -> ModelCaps {
        let base = stripDate(id)
        var levels: [Effort] = []
        if let version = anthropicVersion(base) {
            switch (version.family, version.major, version.minor) {
            // Fable 5.x, Opus/Sonnet/Haiku 5.x and Opus 4.7/4.8: all five levels.
            case (_, 5..., _), ("opus", 4, 7), ("opus", 4, 8): levels = allEfforts
            // 4.6: no `xhigh`.
            case ("opus", 4, 6), ("sonnet", 4, 6): levels = noXHighEfforts
            case ("opus", 4, 5): levels = basicEfforts
            // Sonnet 4.5, Haiku 4.x and the rest: no `effort`.
            default: levels = []
            }
        }
        let defaultEffort: Effort? = levels.isEmpty ? nil : (["claude-opus-5-5", "claude-haiku-5-5"].contains(base) ? .medium : .high)
        return ModelCaps(effortLevels: levels, defaultEffort: defaultEffort, fast: fastModels.contains(base))
    }

    static func openAI(_ id: String) -> ModelCaps {
        var levels: [Effort] = []
        if id.hasPrefix("gpt-5"), !id.contains("chat") {
            levels = [.minimal, .low, .medium, .high]
        } else if ["o1", "o3", "o4"].contains(where: id.hasPrefix) {
            levels = basicEfforts
        }
        return ModelCaps(effortLevels: levels, defaultEffort: levels.isEmpty ? nil : .medium, fast: false)
    }

    /// The `claude --model` aliases and the newest model of each.
    static func claudeAlias(_ alias: String) -> String? {
        ["opus": "claude-opus-5-5", "sonnet": "claude-sonnet-5-5", "haiku": "claude-haiku-5-5"][alias]
    }

    static func claudeCLI(_ id: String) -> ModelCaps {
        // The CLI has no fast mode (`claude --help` only has `--effort`).
        var caps: ModelCaps
        if let full = claudeAlias(id) {
            caps = anthropic(full)
        } else if id.isEmpty {
            caps = ModelCaps(effortLevels: basicEfforts)
        } else {
            caps = anthropic(id)
        }
        caps.fast = false
        return caps
    }

    static func codex() -> ModelCaps {
        // Without Codex's models file there is no way to know: the levels common to all its models.
        ModelCaps(effortLevels: [.low, .medium, .high, .xhigh])
    }

    static func staticAnthropic() -> [ModelInfo] {
        [
            ("claude-opus-5-5", "Claude Opus 5.5"), ("claude-sonnet-5-5", "Claude Sonnet 5.5"), ("claude-haiku-5-5", "Claude Haiku 5.5"),
            ("claude-fable-5-1", "Claude Fable 5.1"), ("claude-opus-5", "Claude Opus 5"), ("claude-sonnet-5", "Claude Sonnet 5"),
        ].map { ModelInfo(id: $0.0, displayName: $0.1, caps: anthropic($0.0)) }
    }

    static func staticOpenAI() -> [ModelInfo] {
        [OpenAIProvider.defaultModel, OpenAIProvider.defaultShortModel].map { ModelInfo(id: $0, displayName: $0, caps: openAI($0)) }
    }

    /// The Claude CLI list: the CLI default, the aliases and the same models as Anthropic.
    static func claudeCLIModels() -> [ModelInfo] {
        var out = [ModelInfo(id: "", displayName: "Default (CLI setting)", caps: claudeCLI(""))]
        for (alias, name) in [("opus", "Opus (latest)"), ("sonnet", "Sonnet (latest)"), ("haiku", "Haiku (latest)")] {
            out.append(ModelInfo(id: alias, displayName: name, caps: claudeCLI(alias)))
        }
        out += staticAnthropic().map { model in
            var model = model
            model.caps.fast = false
            return model
        }
        return out
    }
}
