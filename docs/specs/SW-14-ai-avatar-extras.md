# SW-14 — GNAI, GNAvatar e o resto do domínio de leitura (quote, unsubscribe)
- **Executor:** executor-swift-core · **Fase:** M1/M5 · **Depende de:** SW-11, SW-12 · **Bloqueia:** SW-52 (UI de IA), SW-33 (avatares)

## Objetivo
Portar a lógica sem UI que ainda falta:
- os provedores de IA;
- a resolução de avatares e logos;
- a detecção de texto citado;
- o unsubscribe.

## Contexto
Referências:
- `legacy/crates/gn-ai`;
- `legacy/crates/gn-avatar`;
- `legacy/crates/gn-mime/src/quote.rs` e o unsubscribe (`gn-mime` e `gn-core`);
- as specs P8 e P9-04 em `docs/specs/`, como histórico do comportamento.

## Arquivos sob responsabilidade
- `Sources/GNAI/**` e `Tests/GNAITests/**`
- `Sources/GNAvatar/**` e `Tests/GNAvatarTests/**`
- Em `Sources/GNMime/`, os arquivos novos `Quote*.swift` e `Unsubscribe*.swift`, com os testes deles
- `Package.swift`: só essas linhas

## Requisitos
1. **GNAI:**
   - **Provedores:** Anthropic (Messages API, streaming SSE), OpenAI e endpoints compatíveis, e os CLIs `claude` e `codex` como processo filho sem ferramentas (`Process`, com stdout em stream e cancelamento).
   - **Detecção dos CLIs:** no PATH do usuário, inclusive os caminhos comuns do Homebrew e do npm.
   - **Chaves:** no Keychain, serviço `dev.christiancuri.gnative.ai`, com a conta igual ao id do provedor e um store injetável.
   - **Tarefas, com os prompts do legado:** Draft with AI (dado um pedido, mais a conversa opcional, devolve assunto e corpo), resumo de conversa, respostas sugeridas (3 curtas), "More ideas" e escolha automática da conta remetente ("Compose From: Automatically select best account").
   - **Privacidade:** nada é enviado sem provedor configurado.
2. **GNAvatar:** resolve pela ordem do legado (contato, perfil próprio, BIMI, favicon, depois nada), com cache em disco de 7 dias para acerto e 1 dia para falha. Também detecta remetente automático ("no-reply" e afins), para a UI mostrar o ícone neutro. Nenhum teste usa rede real.
3. **Quote:** detecta e separa o texto citado em HTML e em texto puro (`gmail_quote`, `blockquote type=cite`, "On … wrote:"), para a UI recolher.
4. **Unsubscribe:** `List-Unsubscribe` e `List-Unsubscribe-Post` (one-click, RFC 8058), mailto e http, como no legado.
5. **Testes:** porte os 39 testes de `quote.rs` e `unsubscribe.rs` e os testes de `gn-ai` e `gn-avatar`, com `URLProtocol` fake e um processo fake para os CLIs.

## Critérios de aceite
`make lint && make test` verde, com a contagem legado × Swift. Se outro módulo estiver quebrado no momento, rode isolado, como na SW-12, e reporte.

## Verificação
`make lint && make test`
