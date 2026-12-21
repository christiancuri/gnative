# S2 — Visualizador de conversa em WKWebView (gn-web)
- **Executor:** executor-web (Claude Sonnet 5.5)
- **Fase / portão:** Fase 0 / G0
- **Depende de:** P0-01 · **Bloqueia:** a conversa (Fase 2)

## Objetivo
Construir, no crate `gn-web`, o visualizador de conversa do PLAN §4.5: um `WKWebView` por conversa e um iframe por mensagem, com JavaScript do e-mail desligado, CSP, bloqueio de conteúdo remoto, `cid:` e um modo escuro próprio. Medir memória e fidelidade.

## Contexto e referências
- PLAN §4.5; capturas [01], [02], [05] (cabeçalho da conversa, chips, cabeçalho de mensagem, fundo claro).
- A AX do Mimestream mostrou uma `AXWebArea` externa com uma `AXWebArea` aninhada por mensagem.
- **Sala limpa:** nunca abra `ThreadContentView.js/.css` nem `Message.css` do Mimestream. O HTML, o CSS e o JS são de autoria própria, a partir das capturas.

## Arquivos sob responsabilidade
`crates/gn-web/**` e `web/thread/**`.

## Fora de escopo
Compositor (S3), Gmail API, a janela principal (`gn-ui`).

## Requisitos
1. **`ThreadView`:** NSView que embrulha o WKWebView e recebe uma lista de mensagens (cabeçalhos + HTML ou texto + anexos inline).
   - **Documento externo:** template próprio, com assunto, chips, cabeçalho de cada mensagem e estados recolhido/expandido.
   - **Mensagens:** cada uma num iframe servido por `WKURLSchemeHandler` (`x-gn://`).
2. **Segurança:**
   - `allowsContentJavaScript = false`;
   - scripts do app num `WKContentWorld` isolado (altura dos iframes via ResizeObserver, expandir/recolher);
   - CSP por cabeçalho de resposta (`script-src 'none'`; imagens só `x-gn:`/`data:`, ou remotas quando permitido);
   - `WKContentRuleList` bloqueando `http(s)`, com a alternância "Load Images";
   - links interceptados (`decidePolicyForNavigationAction` → `NSWorkspace`) e `createWebViewWith…` devolvendo nil.
3. **Modo escuro próprio:**
   - recolore estilos inline quando o e-mail não declara `color-scheme`;
   - respeita `color-scheme: light` e `apple-mail-implicit-dark-support`;
   - alternância "Show with Light Background".
4. **Exemplo** `cargo run -p gn-web --example thread_viewer`, com fixtures próprias: texto puro, newsletter HTML, sonda de modo escuro, resposta com citação e imagem `cid:`.
5. **Medição:** footprint com 1, 15 e 50 conversas abertas; número de processos WebContent.
6. **Evidência:** capturas claro/escuro em `crates/gn-web/evidence/`, comparadas no relatório com [01] e [02].

## Critérios de aceite
- O exemplo roda.
- Testes de main thread (libtest-mimic) cobrem CSP, regra de conteúdo, scheme handler, `cid:` e o formatador escuro (funções puras).
- Medições e capturas no relatório.
- `cargo xtask ci` passa (se falhar por causa de outro crate em andamento, reporte).

## Verificação (comandos)
- `cargo clippy -p gn-web --all-targets -- -D warnings && cargo test -p gn-web`
- `cargo run -p gn-web --example thread_viewer` (com capturas e medições)
- `cargo xtask ci`

## Riscos e incertezas
Algumas APIs do WebKit podem faltar nas bindings 0.3.2 (`WKContentWorldConfiguration` é do macOS 27). Use bindings manuais com `available!` e reporte.
