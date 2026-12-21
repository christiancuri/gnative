// AI of gnative: providers with the user's own key, and the agents of the user's CLIs.
//
// - `AIProvider.stream(_:)` returns a cancellable `AIStream` (dropping the stream closes the connection or kills the child process)
//   and `test()` is "Test Connection", returning the model that answered.
// - With a key: `AnthropicProvider` (default `claude-sonnet-5-5`; `claude-haiku-5-5` on the short tasks) and `OpenAIProvider` (OpenAI and
//   compatible servers: Ollama, LM Studio, OpenRouter, Groq).
// - Without a key: `ClaudeAgentProvider` and `CodexAgentProvider` run the user's `claude` or `codex` CLI without tools;
//   `LocalAgents` says what is installed and signed in.
// - `ModelCatalog`: models per provider (live list with cache and a static fallback), `modelCaps` (effort levels and fast mode per
//   model) and `ModelSelection` (the main model and the one for quick tasks).
// - `AITasks`: e-mail-only prompts and the per-task functions (draft, quick reply, summary, suggested replies, "More ideas", sender
//   account choice); `AIAssistant` is the facade and `AIProviderFactory` builds the provider the user configured.
// - `APIKeyStore`: the key in the Keychain (service `dev.christiancuri.gnative.ai`, account = provider id), injectable.
//
// Privacy: keys live in `APIKey` (redacted in every description); neither key nor e-mail content goes to a log, and `AIRequest` shows
// only sizes when printed. Without a configured provider nothing is sent anywhere. The CLIs get the prompt on stdin, not in `argv`.

/// Module marker for `GNAI`.
public enum GNAIModule {
    public static let name = "GNAI"
}
