# Plano — Clone nativo do Mimestream em Rust (macOS · Apple Silicon)

> **Codinome:** `gnative`. O nome final do produto ainda será definido e não pode ser "Mimestream" (D-02).
> **Versão:** 1.2 · 2026-10-10 · **Status:** aprovado; **Fase 0 em andamento** (quadro no §8). Todas as decisões estão no §13; as capturas de referência, no §15.
> **Orquestração:** o **Claude Opus 5.5 (`claude-opus-5-5`) é sempre o orquestrador**. O **Claude Sonnet 5.5 (`claude-sonnet-5-5`) é sempre o executor do código** (§10).

## Sumário
1. Objetivo, escopo e definição de "100% igual"
2. O que já sabemos (evidências verificadas)
3. Sala limpa: restrições jurídicas, éticas e de privacidade
4. Arquitetura
5. Stack técnica
6. Estrutura do projeto
7. Inventário funcional (base da matriz de paridade)
8. Implementação em fases
9. Validação da equivalência (critérios de "100%")
10. Orquestração com IA: o Opus 5.5 orquestra, o Sonnet 5.5 executa
11. Riscos e limitações
12. Incertezas e como validá-las
13. Decisões pendentes
14. Próximos passos
15. Referências visuais (capturas do Mimestream)

---

## 1. Objetivo, escopo e definição de "100% igual"

**Objetivo.** Construir um cliente Gmail nativo para macOS, escrito em Rust e exclusivo para Macs com Apple Silicon. Ele deve ser indistinguível do Mimestream em aparência, comportamento, funcionalidades e experiência de uso. As únicas diferenças permitidas são as divergências obrigatórias listadas abaixo.

**Produto:** `gnative`, bundle id `dev.christiancuri.gnative`, ícone próprio (`resources/icon/`).

**Referência congelada (baseline).** "Igual" sempre significa igual a um alvo fixo e reproduzível:

| Item | Valor |
|---|---|
| App de referência | Mimestream **1.10.8 (build 398)**, publicado em 2026-09-04 e instalado em `/Applications/Mimestream.app`. Capturas de referência em `screenshots/` (§15) |
| Sistema | macOS **27.0 (26A428)**, Apple Silicon |
| Ferramentas | Xcode 27.0 (27A266a), Rust 1.98.1 (edition 2024) |
| Dados | Contas Google **de teste**, com caixa populada de forma determinística (§8, Fase 0, item 3). Nunca a caixa real do usuário. |
| Ambiente | Perfil fixo de aparência, cor de destaque, papel de parede sólido, barras de rolagem, tamanho de texto e tela (§9.2) |
| Idioma | en-US. Por decisão (D-11), o gnative só tem inglês; os outros 9 idiomas do Mimestream ficam como divergência aceita. |

Versões novas do Mimestream só viram referência por decisão explícita (processo de delta, §8 "Contínuo").

**O que "100% igual" significa na prática.** Não é uma impressão subjetiva. É o estado em que **todas** as linhas da matriz de paridade (`docs/parity/matrix.md`) estão `verificado-equivalente` ou `exceção-aprovada`, e todos os portões de verificação (§9) passam em 3 execuções seguidas. Os critérios cobrem 8 dimensões: visual, estrutura e acessibilidade, menus e atalhos, comportamento, efeitos no Gmail (MIME e rótulos), desempenho, configurações e localização.

**Divergências obrigatórias.** Estes itens não podem ser iguais. São exigências jurídicas ou técnicas, não falhas de paridade:
- **Identidade e conteúdo do Mimestream:** nome, ícone, logotipo, marca, textos autorais (ajuda, boas-vindas, marketing), artes, sons e qualquer recurso do pacote do app (JS, CSS, nibs, storyboards, `Assets.car`, `.strings`).
- **Infraestrutura da Mimestream:** `push.mimestream.com` (Private Push), `links.mimestream.com` (deep links), appcast/CDN, a conta de licenciamento e a Paddle. Teremos equivalentes próprios ou a ausência ficará documentada.
- **OAuth:** o cliente OAuth será o nosso, no nosso projeto Google Cloud, e o nome exibido na tela de consentimento do Google será diferente.
- **Assinatura:** sem paywall nem fluxo de licença. A aba "Subscription" será substituída ou omitida (D-12).
- **Identificadores técnicos:** bundle id, domínios, `User-Agent`/`X-Mailer` e o destino dos relatórios de crash.
- **Idiomas:** só inglês (D-11); o Mimestream tem 10.

**Fora do escopo por enquanto:**
- App iOS/iPadOS (o Mimestream tem um beta no TestFlight).
- Intel (x86_64). O Mimestream é universal; o nosso é só arm64, por requisito.
- Contas que não sejam Gmail. O Mimestream também não as suporta: IMAP, Outlook e JMAP aparecem apenas como "Considering" no roadmap dele.

## 2. O que já sabemos (evidências verificadas)

A pesquisa foi feita em 2026-10-09/10, em cinco frentes paralelas, e o orquestrador reconferiu os pontos críticos. Legenda: ✅ verificado diretamente · 🔎 fonte secundária ou relato de agente · ❓ incerto (§12).

**Como o Mimestream é construído.** Só metadados do pacote foram lidos; nenhum conteúdo foi aberto.
- ✅ **Build:** Xcode 26.0.1 com SDK 26.0, `LSMinimumSystemVersion` 12.0, binário universal (x86_64 + arm64). `NSPrincipalClass = NSApplication` e `NSMainStoryboardFile = MainMenu` indicam que a casca do app e o menu são AppKit.
- ✅ **Frameworks:** AppKit, SwiftUI (mais `_PhotosUI_SwiftUI` e `_QuickLook_SwiftUI`), WebKit, CoreData, Combine, AppIntents, FoundationModels, StoreKit, AuthenticationServices, Contacts/ContactsUI, EventKit, UserNotifications, QuickLookUI, QuickLookThumbnailing, CryptoKit e AVFoundation.
- ✅ **Componentes embutidos:** `MimestreamCore.framework`, `Sparkle.framework`, `ShareExtension.appex` e `MimestreamHelperAgent.xpc`.
- ✅ **Nomes de recursos:** `ThreadContentView.js/.css`, `Message.css`, `CalendarBanner.css`, `ComposeBodyController.js`, `HTMLEditor_HTMLEditor.bundle`, `TokenControls_TokenControls.bundle`, `MessageListRowView.nib`, `Standalone.storyboardc`, `Mimestream.sdef`, bundles de AppAuth/GTMAppAuth/GoogleAPIClientForREST, `linkify.js` e `DOMConfetti.js`. Isso indica que a conversa e o editor de composição são renderizados em WebKit, que a linha da lista é AppKit (nib) e que o OAuth usa AppAuth.
- ✅ **Entitlements:** App Sandbox, `network.client`, leitura e escrita em arquivos escolhidos pelo usuário e em Downloads, impressão, contatos, calendários, `application-groups`, `aps-environment`, `associated-domains` e exceções de `mach-lookup` (Sparkle).
- 🔎 **Classes importadas:**
  - AppKit: NSSplitViewController/Item, NSSplitViewItemAccessoryViewController (macOS 26), NSOutlineView, NSTableView (com RowView e RowAction), NSToolbar com NSToolbarItemGroup, NSTrackingSeparatorToolbarItem, NSSearchToolbarItem, NSMenuToolbarItem, NSTokenField, NSTextView, NSWritingToolsCoordinator, NSPopover e NSVisualEffectView.
  - Outros frameworks: QLPreviewPanel, WKContentRuleListStore, WKUserScript e ASWebAuthenticationSession.
  - **Não usa NSGlassEffectView:** o Liquid Glass vem dos componentes padrão.
- 🔎 Cerca de 1.000 símbolos SwiftUI aparecem hospedados dentro do AppKit. As Preferências usam SwiftUI desde a 0.36, e o editor de composição foi reconstruído "para compatibilidade com SwiftUI" na 1.4.

**Como o Mimestream se comporta** (site oficial, notas de versão e ajuda):
- ✅ **Gmail API direta:** fala com a Gmail API sem servidor intermediário para o conteúdo.
- ✅ **"Private Push":**
  - Fluxo: o app chama `users.watch` → o Gmail publica num tópico Pub/Sub da Mimestream → `push.mimestream.com` repassa o aviso (conexão direta no macOS; APNs no iOS) → o app chama `users.history.list`.
  - O payload tem só `{emailAddress, historyId}`.
  - Ligado por padrão no macOS 26+. Versões anteriores usam IMAP IDLE.
- 🔎 **Cache e ações offline:** cache local parcial (o próprio Mimestream se descreve como "streaming client"), em SQLite/Core Data dentro do container. Tokens no Keychain. Ações feitas offline ficam num diário e são reenviadas depois.
- 🔎 Inventário completo de funcionalidades, atalhos e telas de configuração: §7.

**Observação direta do app em execução** (2026-10-10, na sua conta, com dados pessoais tarjados). `[NN]` remete a `screenshots/NN-*.png` (§15).
- ✅ **Janela principal (AppKit):** `MainWindow` com `MainSplitView`: sidebar `NSOutlineView` (~176 pt), lista `NSTableView` de uma coluna (~302 pt) e painel de detalhe. A toolbar (52 pt) tem, da esquerda para a direita: Compose alinhado à borda da sidebar; título da lista + botão Filter alinhado à borda da lista; cápsula Archive/Trash/Unread/Move…/Labels…; cápsula Reply/Reply All/Forward; espaço flexível; campo "Search for messages". [01]
- ✅ **Ilhas SwiftUI** (`AXHostingView`): o banner do trial ("Trial ends in N days" + "Buy Now"), todo o conteúdo de Settings e a área do corpo do compositor. [01, 06, 30–41]
- ✅ **Conversa em WebKit:** uma `AXWebArea` externa (assunto, chips de rótulo, cabeçalho de cada mensagem) com uma `AXWebArea` aninhada por corpo de mensagem, ou seja, um iframe. Confirma o desenho do §4.5. [01, 05]
- ✅ **Settings:** janela `SettingsWindow` no estilo toolbar, com 12 abas nesta ordem: General, Subscription, Accounts, Notifications, Profiles, Sidebar & List, Viewing, Composing, Templates, Signatures, Filters, Advanced.
  - Subabas (`AXTabButton`): Accounts → Account Information/Inbox Categories/Vacation; Profiles → Profile Information/Notification Schedule.
  - O título da janela é o nome da aba, e a altura muda de aba para aba. [30–41]
- ✅ **Menus:** estrutura completa em `screenshots/menus-structure.txt`. Alguns atalhos do conjunto Default **diferem da ajuda oficial**: Send Again ⌘↩, Report Spam ⌃⌘⌫, Move to Trash ⌘⌫, Archive ⌃⌘A, Expand Messages ⇧⌘E. O app em execução prevalece sobre a documentação. [20–28]
- ✅ **Outras janelas:** mensagem avulsa `StandaloneWindow` (640×480), compositor `ComposeWindow` (800×584), popovers "Assign labels to…" e "Move…", painel flutuante "Go to Folder…" e folha Customize Toolbar. [05, 06, 09–12]

**Gmail API** (documentação oficial):
- ✅ **Cotas novas desde 2026-05-01** (página atualizada em 2026-09-10):
  - **6.000 unidades/min por usuário** e 1.200.000/min por projeto.
  - Limite de cobrança de 80 milhões de unidades/dia por projeto.
  - Custos por chamada: `messages.get` 20, `threads.get` 40, `messages.list` 5, `history.list` 2, `messages.send` 100, `batchModify` 50, `insert` 25.
- 🔎 **O que a API não oferece:** adiar (snooze), envio programado, silenciar (mute), configuração das abas de categorias, modo confidencial e tipos de estrela. O Mimestream tem as mesmas limitações: snooze só local, sem mute e sem envio programado.

**Ecossistema Rust** (crates.io, conferido em 2026-10-10): §5.
- ✅ O `objc2` 0.6.5 (2026-10-05) corrige a issue #861, que afeta a 0.6.4: um use-after-free em builds de release envolvendo `objc_retainAutoreleasedReturnValue`, no macOS 13–26.

**Termos do Mimestream:**
- ✅ A §2.3 (atualizada em 2025-11-30, sob a lei da Flórida) proíbe:
  - engenharia reversa e descompilação;
  - "qualquer uso derivado do Mimestream ou de seu conteúdo";
  - "qualquer uso de mineração de dados, robôs ou ferramentas similares de coleta e extração de dados".
- Consequências para o projeto: §3.

**Projeto de referência `cameras` (CamFast).** É um workspace Rust com GPUI, e todo o objc2 fica isolado em `cam_platform`.
- **Padrões que vamos reaproveitar:**
  - crate de plataforma isolada, com guards RAII e checagem de main thread;
  - estado global com atualizações transacionais;
  - runtime tokio privado, pertencente a um objeto de serviço;
  - sinal de mudança `bounded(1)` que agrupa notificações;
  - configuração salva atomicamente com permissão 0600, mais o tipo `Secret`;
  - logs rotativos e panic hook;
  - scripts de bundle e DMG;
  - perfis de compilação.
- **O que evitar ou melhorar:**
  - assinatura ad-hoc;
  - ausência de lints, fmt e CI;
  - writer de log bloqueante;
  - widgets desenhados à mão (o GPUI não tem controles nativos);
  - objc2 0.6.4.

**Projeto de referência `copera` (para o servidor).**
- `apps/api`: Fastify 5 + fastify-decorators (controllers com `@Controller`/`@GET`/`@POST`, export default, carregados de `dist/service/**/*.controller.js`), TypeScript 7.0.2 (tsc nativo, decorators legados + `reflect-metadata`), ESM com aliases `#*`, zod para env, pino, Biome, Vitest (unit × integration) e Docker com Node 24.18.
- `apps/socket`: Socket.IO + adapter Redis, handshake autenticado e salas por usuário.
- `apps/browser-gateway`: `ws` puro, frame `hello`, ping de aplicação e roteamento por Redis.
- Como isso vira o nosso servidor (Cloudflare, mantendo as convenções): §4.12.

## 3. Sala limpa: restrições jurídicas, éticas e de privacidade

> Isto não é aconselhamento jurídico. Antes de (a) automatizar a observação do Mimestream, (b) usá-lo no dia a dia como referência pagando assinatura, ou (c) distribuir o app, obtenha parecer de um advogado na jurisdição aplicável. Os Termos do Mimestream escolhem a lei da Flórida (EUA).

Regras obrigatórias, para pessoas e agentes:
1. **Só observação de caixa-preta.** Use o app como um usuário comum.
   - **Proibido:** desmontar ou descompilar o binário, inspecionar a memória, interceptar TLS (MITM) e abrir ou copiar recursos do pacote (JS, CSS, nibs, storyboards, `Assets.car`, sons, fontes, `.strings`).
   - **Permitido:** ler metadados (Info.plist, frameworks linkados, entitlements, nomes de arquivos), documentação pública e notas de versão.
2. **Automação contra o Mimestream: liberada (D-03).** A cláusula sobre "robôs e ferramentas de extração" pode alcançar dumps de acessibilidade e roteiros automatizados; você decidiu assumir esse risco.
   - O harness (`tools/fidelity`) só roda com contas de teste e com a sua conta real **desativada** no Mimestream, em janelas de captura combinadas.
   - Continuam proibidos: descompilar, interceptar TLS e abrir ou copiar recursos do pacote.
3. **Tudo é de autoria própria:** o JS e o CSS do visualizador e do editor, o algoritmo de modo escuro, os textos de ajuda e as traduções. Tudo é escrito do zero a partir do comportamento observado.
   - Rótulos genéricos de interface ("Archive", "Reply") podem coincidir.
   - Para as traduções, use os glossários de localização da Apple como fonte limpa.
   - A fonte Roboto vem do Google Fonts (licença Apache-2.0), nunca do pacote do Mimestream.
4. **Marca própria:** nome, ícone, cores de marca e domínio próprios (D-02). A App Store proíbe apps imitadores (diretriz 4.1). A marca "Gmail" segue as diretrizes do Google: "para Gmail" é aceitável; não pode sugerir endosso.
5. **Diário de sala limpa** (`docs/cleanroom/journal.md`). Cada observação registra data, autor, método, versão do app e onde está a evidência. O diário serve como prova de autoria independente.
6. **Privacidade (regra da organização).** Nenhuma captura, dump ou log pode conter dados pessoais reais.
   - O baseline usa só contas de teste. Roda no seu usuário macOS, com a conta real **desativada** no Mimestream: a automação de GUI só controla a sessão ativa, então um usuário dedicado não seria controlável daqui.
   - Das preferências do Mimestream, exporte **apenas os nomes das chaves**: os valores podem conter endereços de e-mail.
   - Agentes nunca recebem conteúdo da caixa de e-mail real do usuário.

## 4. Arquitetura

### 4.1 Visão geral

```
┌──────────────────────────── Processo do app (sandbox, hardened runtime) ────────────────────────────┐
│ Main thread (run loop do NSApplication)                                                              │
│  gn-ui (AppKit via objc2) ── janelas, split view, toolbar, sidebar, lista, settings, menus           │
│     │  ▲                     gn-web (WKWebView: conversa + compositor, scheme handlers, regras)       │
│     │  │ eventos agrupados (DispatchSource/bounded(1)) · executor async na main thread                │
│     ▼  │                                                                                              │
│  gn-core (estado do app, comandos, reducers, preferências — Rust puro, sem AppKit)                    │
│     │  ▲                                                                                              │
│ ────┼──┼──────────────────────── runtime tokio (threads de fundo) ─────────────────────────────────── │
│     ▼  │                                                                                              │
│  gn-sync (um ator por conta: sync inicial/incremental, diário de operações, envio, desfazer)          │
│  gn-gmail (REST Gmail/People/Calendar, batch, cotas, retries)   gn-auth (OAuth PKCE, Keychain)        │
│  gn-store (SQLite + FTS5 + cache de blobs)   gn-mime (MIME/ICS)   gn-search   gn-notify               │
│  gn-platform (NSWorkspace, sono/rede, app de e-mail padrão)                                           │
│ Shim Swift estático (só APIs exclusivas de Swift): ilhas SwiftUI, App Intents, FoundationModels       │
└──────────────────────────────────────────────────────────────────────────────────────────────────────┘
  Extensões: ShareExtension (.appex) · Helper XPC (fora da sandbox; ex.: definir o app de e-mail padrão)
  gn-push (WebSocket) ⇄ gnative-server (Cloudflare Workers + Durable Objects, §4.12) ⇐ Pub/Sub ⇐ Gmail users.watch — equivalente ao Private Push
```

### 4.2 Princípios
- **O SQLite local é a fonte da verdade da UI.** A UI nunca espera a rede para mostrar algo: a rede atualiza o banco, e o banco avisa a UI. É o mesmo modelo de "streaming client" do Mimestream.
- **Fluxo unidirecional:** UI → `Command` → `gn-core` (reducer + efeitos) → serviços no tokio → `Event` → novo estado → atualização da UI na main thread.
- **Ações otimistas com diário:**
  - Toda ação (arquivar, rotular, marcar como lida…) é aplicada localmente, gravada num diário durável e enviada ao Gmail em lote (`batchModify`).
  - Se falhar, a ação é revertida e o usuário é avisado.
  - ⌘Z desfaz a partir da entrada do diário.
- **Domínio puro e testável:** `gn-core`, `gn-sync`, `gn-gmail`, `gn-store`, `gn-mime` e `gn-search` não dependem de AppKit e rodam com `cargo test` comum.
- **AppKit confinado:** só `gn-ui`, `gn-ui-kit`, `gn-web`, `gn-notify` e `gn-platform` chamam Objective-C. Todo `unsafe` leva um comentário `// SAFETY:`.
- **Usar as mesmas classes que o Mimestream:** as mesmas classes AppKit e WebKit que ele importa. Assim herdamos de graça aparência, Liquid Glass, acessibilidade, IME, Serviços e Writing Tools.

### 4.3 Threads e concorrência
- A main thread roda `NSApplication.run()`. O runtime tokio multi-thread pertence a um objeto `Services` (padrão do `cameras`) e é criado antes do loop.
- **Executor async na main thread.** As futures da UI são agendadas na fila principal (dispatch2) com `async-task`, o mesmo modelo do GPUI. Assim a UI pode fazer `await` em resultados do core sem travar.
- **Comunicação do core para a UI:**
  - Eventos `Send` agrupados por um `DispatchSource` de merge ou por um canal `bounded(1)`.
  - Objetos de UI são acessados via `MainThreadBound`.
  - Nunca usar `exec_sync`/`run_on_main` síncrono: há risco de deadlock.
  - A fila principal só é drenada nos modos *common* do run loop.
- **Autorelease:** chamadas Objective-C fora da main thread rodam dentro de `autoreleasepool`, porque as threads do tokio não têm pool próprio.
- **Memória Objective-C:**
  - Os delegates de NSTableView, NSOutlineView, NSToolbar, NSSplitView, NSWindow e NSTextView são `weak`. Por isso o controlador guarda o delegate como ivar `Retained`.
  - Blocos de observers, monitores de evento, script handlers e scheme handlers seguram referências fortes. Eles devem capturar `Weak` e ser desmontados explicitamente.
- **Exceções Objective-C viram panic:** feature `exception` do objc2, mais `catch-all` em debug.

### 4.4 Camada de UI (AppKit via objc2)
Referências visuais: janela principal [01], layout em 2 colunas [03], janela avulsa [05], itens da toolbar [12] e menus [20–28] (§15).

- **Janela principal:** `NSWindow` com `FullSizeContentView` e toolbar unificada.
  - `NSSplitViewController` com três itens:
    - sidebar: `sidebarWithViewController`, com `NSOutlineView` no estilo source list;
    - lista: `contentListWithViewController`, com `NSTableView` virtualizado e `NSTableRowView`/`NSTableCellView` próprios;
    - conversa: `WKWebView`.
  - Recursos do macOS 26 disponíveis: `automaticallyAdjustsSafeAreaInsets`, acessórios de split view (`NSSplitViewItemAccessoryViewController`) e `NSBackgroundExtensionView`. Quais deles o Mimestream mostra na tela precisa ser observado (❓U-03).
- **Toolbar:** `NSToolbarDelegate` com itens padrão e permitidos, personalizável como no Mimestream.
  - `NSTrackingSeparatorToolbarItem` para alinhar a toolbar com as colunas.
  - `NSSearchToolbarItem`, `NSToolbarItemGroup` e `NSMenuToolbarItem`.
- **Lista:**
  - 4 estilos (Dense, Compact, Default, Expanded), chips de rótulo e de anexo, badge de conta.
  - Ações de swipe via `rowActionsForRow:edge:`.
  - Seleção seguinte configurável e type-select.
  - Arrastar para rótulos (com ⌥ adiciona o rótulo em vez de mover).
- **Campos de endereço e de busca com tokens:** `NSTokenField` ou controle próprio. O Mimestream inclui um pacote `TokenControls` (❓U-05).
- **Menus:** construídos em código, porque o storyboard do Mimestream não pode ser copiado. Títulos, ordem, separadores, atalhos e validação (`validateMenuItem:`) devem ser idênticos ao baseline em cada contexto.
  - Três conjuntos de atalhos: Default, Apple Mail e Gmail.
  - O conjunto Gmail inclui teclas simples e acordes `g`+tecla.
- **Telas que são SwiftUI no Mimestream** (Preferências, popovers, possivelmente os blocos de perfil): para cada uma, a árvore de acessibilidade (❓U-01) decide entre reproduzir em AppKit ou hospedar SwiftUI pelo shim Swift. Vence o que der paridade de pixel; cada escolha vira uma ADR.
- **Outros elementos:**
  - `QLPreviewPanel` para anexos e `NSPopover`.
  - `NSStatusItem` com o contador na barra de menus (até 50 itens não lidos).
  - Restauração do estado das janelas, várias janelas, abas do sistema e tela cheia.
- **Bindings que faltam:** as crates `objc2-*` 0.3.2 são geradas a partir do SDK do Xcode 26.0.1.
  - APIs do macOS 26.1+ e 27 (ex.: `NSScrollEdgeEffectStyle`, `NSRefreshController`) são declaradas à mão em `gn-ui-kit::ffi`, com `extern_class!`/`extern_methods!` e protegidas por `available!(macos = …)`.
  - A migração para objc2 0.7 / crates 0.4 (geradas do Xcode 27) terá uma ADR própria.

### 4.5 Camada web (conversa e compositor)
Referências visuais: conversa [01], [02] e [05]; compositor [06] (§15).

**Visualizador de conversa**
- **Uma view por conversa:** um `WKWebView` por conversa aberta, com cada mensagem num `iframe` de mesma origem servido por um `WKURLSchemeHandler` (`x-gn://`).
  - Mensagens recolhidas não carregam conteúdo.
  - Medição de um protótipo da pesquisa (🔎): 15 mensagens numa só view usaram cerca de 1 processo WebContent (~39 MB), contra ~17 MB por processo quando cada mensagem fica numa view separada.
- **JavaScript e CSP:**
  - O JavaScript do e-mail fica desligado (`allowsContentJavaScript = false`).
  - Os scripts do próprio app rodam num `WKContentWorld` isolado.
  - A CSP vai como cabeçalho de resposta: `script-src 'none'`; imagens só de `cid:` e `data:`, mais remotas quando permitido.
- **Conteúdo remoto e rastreadores:**
  - Bloqueados com `WKContentRuleList`. O botão "Load Images" troca a regra ou a CSP.
  - Meta: proteção contra rastreamento comparável à do Mimestream no emailprivacytester.com.
- **Imagens e links:**
  - Imagens `cid:` são reescritas para o nosso scheme.
  - Links são interceptados em `decidePolicyForNavigationAction` e abertos via `NSWorkspace`; `mailto:` abre o compositor.
  - O menu de contexto é ajustado numa subclasse de `WKWebView` (`willOpenMenu:withEvent:`).
- **Modo escuro próprio:**
  - Reescreve as cores dos estilos inline, sem filtro de inversão.
  - Respeita `color-scheme: light` e a classe `apple-mail-implicit-dark-support`.
  - Alternância Light/Dark por visualização (⌃⌘L).
  - O algoritmo é de autoria nossa, calibrado com e-mails-sonda.
- **Outros recursos:** corte do texto citado, Find, zoom, impressão e exportação para PDF (`printOperationWithPrintInfo:`, como sheet modal na janela).

**Compositor**
- **Editor:** `WKWebView` com `contenteditable` e editor próprio (uma base possível é o Squire, licença MIT), num mundo JS isolado.
  - No Mimestream, o corpo do compositor fica numa ilha SwiftUI (`AXHostingView`), provavelmente com o editor WebKit dentro (U-02) [06].
- **HTML de saída:** um serializador gera HTML no formato do Gmail (`gmail_quote`, `gmail_attr`, `gmail_signature`, estilos inline).
- **Edição:** substituições de Markdown e de listas inteligentes, emoji, menções `@Nome`/`+Nome`, formatação e atalhos iguais ao baseline.
- **Writing Tools:** `writingToolsBehavior = complete` via `msg_send!`, porque segundo a pesquisa a propriedade não está nas bindings 0.3.2 (confirmar no S3).
- **Do sistema:** correção ortográfica e texto preditivo.
- **Como reproduzir os detalhes:** cada detalhe é inferido observando o comportamento, nunca lendo o `ComposeBodyController.js`.

### 4.6 Shim Swift mínimo (só o que Rust e Objective-C não alcançam)
- **Build:** biblioteca estática compilada pelo `build.rs` (`swiftc -emit-library -static … -emit-clang-header-path`).
  - Expõe funções `@_cdecl`/`@c` ou classes `@objc`, mapeadas no Rust com `extern_class!`.
  - O runtime Swift vem do sistema, sem rpath.
- **Conteúdo previsto:**
  1. Ilhas SwiftUI (`NSHostingController`), quando a paridade exigir.
  2. App Intents: o Focus Filter "Filter Profiles". Exige o `appintentsmetadataprocessor` do Xcode.
  3. FoundationModels, se descobrirmos qual recurso do Mimestream o usa (❓U-10).
  4. A Share extension (`.appex`).
- **Regra de contenção (ADR-0001):** se o shim passar de cerca de 20% da UI, ou se o spike S1 mostrar produtividade inviável, reavaliar a alternativa híbrida (casca em Swift/AppKit + núcleo em Rust via UniFFI).

### 4.7 Domínio e persistência
- **Entidades:** `Account`, `Profile`, `Label`, `Thread`, `Message`, `Draft`, `SendAs`, `Signature`, `Template`, `Filter`, `Vacation`, `Contact`, `CalendarInvite`, `Operation` (diário), `Snooze` (local) e `Preferences`.
- **SQLite:** `rusqlite` com a feature `bundled`, que já inclui FTS5. Fica no container da sandbox, em modo WAL, com migrações versionadas.
  - FTS5 cobre a parte local da busca.
  - Uma tabela de trigramas cobre os idiomas CJK.
- **Cache em disco:** corpos e anexos ficam em disco com LRU e "Adaptive Cache Management". A janela de sync é definida por rótulo.
- **Tokens no Keychain** (`security-framework` ou `keyring-core` + `apple-native-keyring-store`). Nunca em arquivos.
- **Preferências de UI** no `NSUserDefaults`, com chaves próprias. Posição das janelas e das divisórias via autosave e restauração do AppKit.

### 4.8 Motor de sincronização (um ator por conta)
- **Sync inicial:**
  1. `getProfile` para guardar o `historyId` H0, seguido de `labels.list`, `sendAs.list` e `filters.list`.
  2. INBOX primeiro: cerca de 200 mensagens com `format=full`, em lotes de até 50 chamadas.
  3. Janela recente (30–90 dias), depois as janelas de cada rótulo.
  4. Mensagens antigas sob demanda (rolagem ou busca), ou um backfill opcional limitado a no máximo 50% da cota.
  5. Reaplicar `history.list` desde H0.
- **Sync incremental:** `history.list` com 500 itens por página e os quatro tipos de evento.
  - Mensagens novas: `get` em lote.
  - Mensagens removidas: apagar localmente.
  - Mudanças de rótulo: aplicar localmente, sem buscar a mensagem.
  - Criar, renomear ou remover rótulos não aparece no histórico, por isso `labels.list` (1 unidade) roda a cada ciclo.
- **Histórico expirado** (`history.list` retorna 404): listar os IDs de novo, comparar com o banco local e reconciliar os rótulos com consultas, sem baixar tudo outra vez.
- **Quando sincronizar:**
  - Polling a cada 30–60 s em primeiro plano e a cada 3–5 min em segundo plano.
  - Também ao acordar o Mac, ao trocar de rede e quando o app ganha foco.
  - Push (D-06, decidido): sinal do `gnative-server` via WebSocket (§4.12), equivalente ao Private Push que o Mimestream usa por padrão no macOS 26+. O polling continua como fallback. IMAP IDLE (exige o escopo `https://mail.google.com/` e o IMAP ligado na conta) só entra se o macOS mínimo ficar abaixo de 26 (D-05).
- **Cotas:**
  - Orçamento `governor` de 6.000 unidades/min por conta, mirando no máximo 80%.
  - Lotes de até 50 chamadas, no máximo 2 lotes simultâneos.
  - `backon` com jitter para respostas 429, 403 de limite de taxa e 5xx.
  - Um envio que bateu no limite de envios nunca é repetido automaticamente.
- **Envio:** `drafts.create` → janela de desfazer (5/10/20/30 s, configurável) → `drafts.send`. Se o resultado for ambíguo, procurar em Enviados (`in:sent after:`) pelo cabeçalho `X-Gnative-Send-Id` antes de tentar de novo; o Gmail reescreve o Message-ID (U-23 respondida).
- **Conflitos:** o servidor manda.
  - Operações pendentes são reaplicadas por cima do histórico recebido.
  - Um rascunho editado em outro lugar fica com as duas versões.
- **Ordem de grandeza, com as cotas novas:**
  - Baixar os metadados de 100 mil mensagens custa cerca de 2 milhões de unidades, ou pelo menos 5,6 h por usuário.
  - O uso estável fica em torno de 5 mil unidades por usuário por dia.
  - Conclusão: o backfill é opcional e lento por natureza. A experiência de uso precisa nascer com sync por janelas, como no Mimestream.

### 4.9 Autenticação e escopos
- **Fluxo:** OAuth 2.0 com PKCE S256 e `state`.
  - O Mimestream usa `ASWebAuthenticationSession` (AppAuth) com retorno por esquema próprio; ⌥-clique abre o navegador.
- **Redirect:** a orientação atual do Google para clientes **Desktop** é redirect de loopback (`127.0.0.1:porta`).
  - Para clientes novos, esquemas customizados aparecem como não suportados, mas a própria documentação se contradiz (❓U-06/U-07, spike S4).
  - Dentro da sandbox, o loopback exige o entitlement `network.server`.
- **Escopos:** `gmail.modify`, `gmail.settings.basic`, `contacts.readonly`, `contacts.other.readonly`, `directory.readonly` (Workspace), um escopo de calendário para RSVP, e `openid email`.
  - Acrescentar `https://mail.google.com/` se adotarmos IMAP IDLE ou exclusão permanente.
- **Interruptores da folha "Add Account":** os quatro interruptores (Gmail, Google Contacts, Google Calendar, Gmail Settings) correspondem a conjuntos de escopos. Apps instalados não têm autorização incremental, então mudar um interruptor refaz o consentimento com a união dos escopos.
- **Escopos do Mimestream:** podem ser **observados na tela de consentimento** ao adicionar a conta de teste (❓U-15).
- **Decidido (D-18):** projeto GCP pessoal novo e cliente OAuth **Desktop**. A tela de consentimento é **External**, publicada em produção sem verificação: até 100 usuários, aviso único no login e sem a expiração de 7 dias do modo Testing. No dia a dia, só contas @pasito.ai; o admin do Workspace pode precisar marcar o app como confiável (U-35).

### 4.10 Integrações com o sistema
- **Notificações:** `UNUserNotificationCenter` com autorização provisória.
  - Ações: Archive, Trash e menu.
  - Configuração por conta: Primary Inbox, Inbox ou None.
  - Agendas por perfil, que também ajustam o badge do Dock.
- **Badge do Dock, item na barra de menus e Focus Filters** (App Intents via shim).
- **mailto:** `CFBundleURLTypes` + handler `GURL` no `NSAppleEventManager`.
  - "Default Email Reader" é definido pelo helper XPC, fora da sandbox, como faz o Mimestream.
  - Soltar arquivos no ícone do Dock abre uma mensagem nova.
- **Contatos:** `CNContactStore` + People API, para o autocompletar.
- **Calendário:** EventKit + Calendar API para o banner de convite:
  - RSVP via `events.patch` com `attendeesOmitted`;
  - agenda e conflitos;
  - links de Meet, Teams e Skype.
- **Outras integrações:**
  - Share extension.
  - Deep links com domínio próprio e associated domains.
  - Dicionário AppleScript: Standard Suite + `selection`.
  - Atualizações pelo Sparkle 2.10.0, com appcast próprio.
  - Impressão/PDF e "View Raw Source".

### 4.11 Observabilidade e segurança
- **Logs:** `tracing` → `os_log` (`tracing-oslog`) + arquivos rotativos com writer `non_blocking`.
  - Signposts para medir desempenho e panic hook com backtrace.
  - Tipo `Secret` para tokens, mascarado em Debug e Display.
- **Segurança:**
  - O HTML é tratado como hostil: JS desligado, CSP e regras de conteúdo. Como defesa extra, uma sanitização mínima que não altere a renderização, validada com diffs.
  - Sandbox, hardened runtime e Keychain.
  - Nenhum dado de e-mail sai do dispositivo. Isso também importa para a avaliação de segurança do Google (§11).

### 4.12 Servidor `gnative-server` (equivalente ao Private Push)
**Decisão (2026-10-10; D-06, D-14 a D-17, D-21; ADR-0002):** Cloudflare Workers + Durable Objects, em TypeScript 7, no repositório `/Users/christiancuri/workspace/personal/gnative-server`. O GCP entra só com o obrigatório: o projeto (cliente OAuth e Gmail API), o tópico Pub/Sub e a assinatura push. O endereço começa em `*.workers.dev`. Implementado e testado no P0-05; o protocolo está em `gnative-server/docs/protocol.md`.

**O que o servidor faz:**
1. `POST /v1/pubsub/gmail`:
   - recebe o push do Pub/Sub e valida o JWT OIDC (`iss`, `aud`, e-mail da service account, `email_verified`);
   - decodifica `{emailAddress, historyId}` e entrega ao Durable Object da conta;
   - responde 204; payload inválido também recebe 204, para não haver retentativa infinita; auth inválida recebe 401; falha ao entregar recebe 503, e o Pub/Sub tenta de novo.
2. `GET /v1/push` (WebSocket):
   - o Mac envia `Authorization: Bearer <ID token do Google>`, `account=<sha256(email)>` e `device=<uuid>`;
   - o Worker valida o token (audience = client ID do app, `email_verified`, hash igual) e passa a conexão ao Durable Object daquela conta.
3. `AccountHub` (um Durable Object por conta):
   - aceita as conexões com a **API de hibernação** e envia `ready {protocol: 1}`;
   - repassa `gmail.changed {historyId}` e responde `test` com `test.ok` (botão "Test Push Notifications" [41]);
   - uma conexão por dispositivo: a nova fecha a antiga com o código 4001.
4. `GET /health`.

O servidor nunca recebe tokens OAuth nem conteúdo de e-mail; os logs só levam o hash.

**Fluxo**

```
App ──users.watch(topicName = projects/<proj>/topics/gmail-push)──▶ Gmail API
Gmail ──{emailAddress, historyId}──▶ Pub/Sub (projeto GCP pessoal)
Pub/Sub ──push + JWT OIDC──▶ Worker  POST /v1/pubsub/gmail ──▶ AccountHub[sha256(email)]
AccountHub ──WebSocket {type: "gmail.changed", historyId}──▶ App ──history.list──▶ Gmail
```

- **`users.watch`:** chamado pelo app, ao ativar e uma vez por dia. O tópico fica no mesmo projeto do cliente OAuth, e `gmail-api-push@system.gserviceaccount.com` publica nele.
- **Fallback:** o Gmail manda no máximo 1 evento por segundo por usuário e pode atrasar ou perder eventos, então o polling de `history.list` continua no app.
- **Hibernação:** sem eventos, o Durable Object dorme sem cobrar duração e as conexões continuam abertas na rede da Cloudflare; os pings de protocolo são respondidos sem acordá-lo. Cada deploy derruba as conexões, e o cliente reconecta com backoff + jitter.
- **Custo:** o plano Free (Durable Objects com backend SQLite, 100 mil requests/dia) deve bastar para uso pessoal; o pago começa em US$ 5/mês.
- **Cliente Rust:** `tokio-tungstenite` no crate `gn-push`, com uma conexão por conta.
- **Endurecimento pendente** (S9 e Fase 7): teto de conexões por conta, limite de taxa de frames e reautenticação periódica. A U-37 cobre a divergência de alias de e-mail.

**Convenções mantidas do copera:** TypeScript estrito sem `any`/`as unknown`, Biome com plugins GritQL, testes `.unit.test.ts` × `.test.ts`, webhook que só valida, responde e repassa, e commits com `ccm`.

**Fica de fora:** Fastify/fastify-decorators (não rodam em Workers), Redis e banco de dados.

## 5. Stack técnica

Versões conferidas no crates.io em 2026-10-10.

| Área | Escolha | Versão | Observações |
|---|---|---|---|
| Linguagem/toolchain | Rust stable, edition 2024, resolver 3 | 1.98.1 | `rust-toolchain.toml` fixa a versão e os componentes (rustfmt, clippy) |
| Alvo | `aarch64-apple-darwin` | — | `-C target-cpu=apple-m1`. `MACOSX_DEPLOYMENT_TARGET` explícito em `.cargo/config.toml`: sem ele o rustc grava minos 11.0 (lição do `cameras`) |
| Ponte Objective-C | `objc2` | **≥ 0.6.5** | A 0.6.4 tem use-after-free (#861). Features `exception` (+ `catch-all` em debug) |
| Blocos / GCD | `block2` / `dispatch2` | 0.6.2 / 0.3.1 | |
| Frameworks Apple | `objc2-foundation`, `-app-kit`, `-web-kit`, `-quartz-core`, `-user-notifications`, `-quick-look-ui`, `-authentication-services`, `-uniform-type-identifiers`, `-contacts`, `-event-kit`, `-security` | 0.3.2 | `default-features = false` + features explícitas. Bindings manuais para APIs do macOS 26.1+ e 27 |
| Async | `tokio` | 1.53.2 | runtime privado do `Services` |
| Executor na main thread | `async-task` | 4.7.1 | sobre a fila principal (dispatch2) |
| HTTP | `reqwest` (rustls por padrão, HTTP/2) | 0.13.5 | cliente REST próprio e enxuto para Gmail/People/Calendar, com batch multipart |
| OAuth | `oauth2` | 5.0.0 | PKCE. Adaptador próprio para o reqwest 0.13 (a crate depende do ^0.12) |
| Cotas / retries | `governor` / `backon` | 0.10.4 / 1.6.0 | **não** usar `backoff` (RUSTSEC-2025-0012) |
| Banco | `rusqlite` (`bundled`, FTS5) | 0.40.2 | `tantivy` só se o FTS5 não bastar |
| MIME | `mail-parser` / `mail-builder` | 0.11.9 / 1.0.0 | winmail.dat (TNEF) ainda precisa ser implementado |
| HTML | `ammonia` | 4.2.1 | só como defesa extra; não pode mudar a renderização |
| iCalendar | `calcard` | 0.3.14 | convites, RSVP, VTIMEZONE |
| Keychain | `security-framework` ou `keyring-core` + `apple-native-keyring-store` | 3.7.0 / 1.0.0 + 1.0.2 | |
| Erros / logs | `thiserror` (libs), `anyhow` (bins), `tracing`, `tracing-oslog` | 2.0.21 / — / — / 0.3.0 | |
| Shim Swift | `swiftc` via `build.rs` (opcional: `swift-rs`) | Swift do Xcode 27 / 1.0.8 | UniFFI 0.32.2 só se a ADR-0001 mudar para híbrido |
| Empacotamento | `cargo xtask` próprio + `plist`, `actool`, `ibtool`, `codesign`, `notarytool`, `stapler`, `hdiutil` | plist 1.10.1 | exige o Xcode completo: `actool` e `ibtool` não vêm nas Command Line Tools |
| Atualização | Sparkle | 2.10.0 | appcast próprio |
| Testes | `#[test]`, `libtest-mimic` (testes AppKit na main thread), `wiremock` (Gmail falso) | 0.8.2 / 0.6.5 | |
| Fidelidade | `objc2-application-services` (AX), `objc2-screen-capture-kit`, `image-compare`; odiff e pixelmatch como CLI | 0.3.2 / 0.3.2 / 0.5.0 | `dssim` é AGPL e nunca entra no produto |

**Perfis de compilação** (herdados do `cameras`): `[profile.dev.package."*"] opt-level = 2`; em release, `lto = "thin"`, `codegen-units = 1`, `debug = "line-tables-only"`.

**Lints desde o primeiro dia:** `[workspace.lints]` (clippy com `-D warnings`), `rustfmt.toml` e `cargo-deny` para advisories e licenças.

**Servidor (`gnative-server`, Cloudflare):** versões em uso, conferidas em 2026-10-10.

| Área | Escolha | Versão | Observações |
|---|---|---|---|
| Plataforma | Cloudflare Workers + Durable Objects (backend SQLite) | `compatibility_date` 2026-10-06 | API de hibernação de WebSocket |
| CLI / deploy | wrangler | 4.149.0 | devDependency; deploy só com pedido |
| Linguagem | TypeScript 7 (tsc nativo, só type-check) | 7.0.2 | o bundling é do wrangler |
| HTTP | Hono | 4.13.13 | roteador nativo de Workers |
| JWT | jose | 6.2.12 | JWKS do Google em cache |
| Validação | zod | 4.6.5 | envelope do Pub/Sub e mensagens do protocolo |
| Testes | Vitest + `@cloudflare/vitest-plugin` | 4.1.11 / 1.4.0 | o antigo `vitest-pool-workers` foi deprecado |
| Tipos | `@cloudflare/workers-types` | 5.20261010.1 | |
| Lint/format | Biome | 2.5.15 | regras do copera, mais estritas |
| Ferramentas | Node.js / pnpm | 24.21.0 / 11.11.0 | versões instaladas nesta máquina |
| Cliente (Rust) | `tokio-tungstenite` | 0.30.0 | crate `gn-push` |

**Rejeitados:**
- **GPUI:** desenha os próprios controles (sem NSTableView, toolbar nativa ou Writing Tools), então nunca ficaria idêntico.
- **cacao:** abandonado.
- **Slint, iced e egui:** não são nativos.
- **Tauri e Dioxus:** controles HTML perdem os comportamentos do AppKit.
- **`google-gmail1` (google-apis-rs):** sem manutenção (RUSTSEC-2025-0066) e sem batch.
- **`yup-oauth2`:** sem PKCE.

## 6. Estrutura do projeto

```
gnative/
├── Cargo.toml                 # workspace: resolver 3, edition 2024, [workspace.lints], perfis
├── rust-toolchain.toml        # 1.98.1 + rustfmt + clippy
├── rustfmt.toml · deny.toml   # formatação · auditoria (cargo-deny: advisories e licenças)
├── .cargo/config.toml         # target aarch64-apple-darwin, target-cpu, MACOSX_DEPLOYMENT_TARGET
├── CLAUDE.md                  # regras do projeto: orquestração, sala limpa, verificação, commits
├── .claude/
│   ├── settings.json          # modelo Opus 5.5, Sonnet 5.5 fixado, hooks
│   ├── agents/                # executores Sonnet 5.5 + revisor (só leitura)
│   └── hooks/                 # guarda: código só é editado por executores
├── docs/
│   ├── PLAN.md                # este plano
│   ├── lessons.md             # regras aprendidas a partir de correções
│   ├── adr/                   # ADR-0001… + _template.md
│   ├── specs/                 # especificações de tarefa escritas pelo Opus + _template.md
│   ├── parity/                # matrix.md, menus.md, shortcuts.md, settings.md, screens.md, exceptions.md
│   │   └── baseline-1.10.8/   # evidências do Mimestream (só contas de teste)
│   └── cleanroom/journal.md   # diário de observações
├── screenshots/               # capturas de referência do Mimestream 1.10.8 + menus-structure.txt (§15)
├── crates/
│   ├── gn-app/                # binário: bootstrap do NSApplication, AppDelegate, ligação dos serviços
│   ├── gn-ui/                 # telas AppKit: janela principal, sidebar, lista, toolbar, settings, host do compositor
│   ├── gn-ui-kit/             # base objc2: executor na main thread, helpers de define_class!, bindings manuais (ffi)
│   ├── gn-web/                # WKWebView: conversa, compositor, scheme handlers, CSP, regras, modo escuro
│   ├── gn-core/               # domínio puro: modelos, comandos, estado, reducers, preferências
│   ├── gn-sync/               # ator de sync por conta, diário de operações, desfazer, pipeline de envio
│   ├── gn-gmail/              # REST Gmail/People/Calendar, batch, governor, backon
│   ├── gn-auth/               # OAuth PKCE (ASWebAuthenticationSession ou loopback), Keychain
│   ├── gn-store/              # SQLite: schema, migrações, FTS5, cache de blobs com LRU
│   ├── gn-mime/               # parse/build de MIME, citação em resposta/encaminhamento, TNEF, ICS
│   ├── gn-search/             # parser da sintaxe de busca do Gmail, tokens, busca local
│   ├── gn-notify/             # notificações, badge, item da barra de menus, agendas
│   ├── gn-push/               # cliente WebSocket do gnative-server (tokio-tungstenite), protocolo v1
│   └── gn-platform/           # NSWorkspace, sono/rede (nw_path_monitor), app padrão, login
├── shim/swift/                # Swift estático: ilhas SwiftUI, App Intents, FoundationModels
├── extensions/{share,helper}/ # Share extension (.appex) · helper XPC
├── web/                       # JS/CSS próprios do visualizador e do editor (autoria própria)
├── resources/                 # Info.plist (template), entitlements, AppIcon.icon próprio, *.lproj, .sdef
├── xtask/                     # bundle, swift, icon (actool), sign, notarize, dmg, appcast, ci, fidelity
├── tools/
│   ├── seed-mailbox/          # Rust: popula contas Gmail de teste (determinístico, com allowlist)
│   └── fidelity/              # Swift (ADR-0003): AX, menus, eventos, captura, OCR/tarja, roteiros, runner do baseline
├── spikes/                    # spikes da Fase 0 (S1–S9), fora do produto
└── tests/                     # integração com o Gmail falso (wiremock) + fixtures MIME
```

**Por que tantas crates:**
- Cada crate tem um dono claro dos seus arquivos. Isso permite vários executores Sonnet em paralelo sem conflito (§10).
- O domínio fica testável sem AppKit.
- A compilação incremental fica mais curta.

**Comandos padrão** (implementados no `xtask` na Fase 1):

| Comando | O que faz |
|---|---|
| `cargo xtask ci` | fmt, clippy com `-D warnings`, testes e `cargo-deny` |
| `cargo xtask bundle [--release]` | monta o pacote `.app` |
| `cargo xtask run` | roda o app |
| `cargo xtask fidelity <tela\|suite>` | compara uma tela ou suíte com o baseline |
| `cargo xtask sign\|notarize\|dmg` | assinatura, notarização e DMG |

**Repositório irmão: `gnative-server`** (Cloudflare Workers; estado depois do P0-05):

```
gnative-server/
├── package.json · pnpm-lock.yaml · pnpm-workspace.yaml   # scripts dev/lint/type-check/test/deploy
├── wrangler.jsonc        # Worker gnative-push + Durable Object AccountHub (new_sqlite_classes), vars, workers.dev
├── tsconfig.json         # TS 7 estrito
├── biome.json · biome-plugins/ · .editorconfig
├── vitest.config.ts      # @cloudflare/vitest-plugin
├── CLAUDE.md · AGENTS.md → CLAUDE.md · .claude/   # mesmas regras de orquestração (§10)
├── docs/protocol.md      # protocolo WebSocket v1
└── src/
    ├── index.ts · app.ts · env.ts · config.ts
    ├── account-hub.ts    # Durable Object com hibernação
    ├── auth/google-jwt.ts · pubsub/envelope.ts
    ├── routes/{push,pubsub}.ts · protocol.ts
    ├── hash.ts · http.ts · json.ts · log.ts
    └── *.unit.test.ts · *.test.ts · test-utils/
```

## 7. Inventário funcional (base da matriz de paridade)

**Fontes:** mimestream.com (ajuda, notas de versão, FAQ), análises de terceiros e metadados do app.
- ⚠️ marca itens lidos em screenshots ou fontes secundárias: precisam ser confirmados no baseline.
- Na Fase 0, cada item vira uma ou mais linhas `F-xxx` em `docs/parity/matrix.md`.

**Contas e perfis**
- **Folha "Add Account":** interruptores de serviço; nome, perfil e caixa categorizada já definidos ao adicionar.
- **Gestão de contas:** ativar e desativar, renomear, reordenar. Cor da conta (nenhuma ou 12 opções), mostrada como badge.
- **Perfis:**
  - Padrões Personal e Work, cada um com nome, ícone, cor e contas.
  - Blocos na sidebar (até 6; depois disso, um seletor) e opções "All"/"None" (1.10).
  - Agenda de notificações por perfil e Focus Filters.
- **Pastas unificadas** por perfil, expansíveis por conta.

**Sidebar e rótulos**
- **Ordem ⚠️:** blocos de perfil → Inboxes (Primary + categorias) → Favorites (Inbox, Starred, Snoozed, Drafts, Sent, All Mail, Spam, Trash) → seção por conta (Important, rótulos aninhados) → "More".
  - ✅ Observado (conta única, perfis sem contas, snooze do Labs desligado): Favorites (Inbox, Starred, Drafts, Sent, All Mail, Spam, Trash) → seção da conta (Important, Categories ▸ Promotions, Social, Updates, Forums). Nesse estado não aparecem blocos de perfil. Os ícones da sidebar são coloridos por tipo de caixa. [01, 04]
- **Favoritos editáveis:** "+", arrastar e "Reset Favorites". "Go to Folder…" (⇧⌘O) com busca aproximada.
- **Menu de contexto do rótulo:**
  - Mark All as Read, Rename, Delete, Add to Favorites, New Label.
  - Color: None + 24 cores do Gmail.
  - Hide from Sidebar / Hide from Message List, sincronizados com o Gmail.
  - Aninhamento arrastando.
- **Badges:**
  - Não lidas, por padrão; totais para Starred e Drafts.
  - Interruptores para os badges de Starred/Drafts/Spam e para `Show "More" Sections`.

**Lista de mensagens**
- **Estilos:** Dense, Compact, Default, Expanded.
- **Linha:**
  - Ponto de não lida, remetente(s) em negrito com contagem e data (azul se não lida).
  - Assunto e trecho.
  - Chips de rótulo e de anexo, badge de conta, marcador de importância e tag Draft.
  - Remetente desconhecido mostra o endereço completo (1.10). ⚠️ Sem avatares nas linhas.
- **Filtro e seleção:**
  - Filtro Unread/Starred/Important (combinados com OU), mais In Inbox, por pasta, com a barra "Filtered by:" (⌥⌘L).
  - Seleção seguinte: Row Below, Row Above ou None.
- Swipes primário e secundário configuráveis. Ordenação só por data.

**Conversa**
- **Agrupamento:**
  - Agrupamento em conversas (liga/desliga), da mais antiga para a mais nova.
  - Mensagens antigas recolhidas; sequências já lidas dobradas numa bolha com contagem; expandir tudo.
  - Clicar numa mensagem e apertar ⌘R responde a ela.
- **Menu "(…)" por mensagem ⚠️:** Reply, Reply All, Forward, Send Again, Mark as Unread, Export as PDF, Print, Trash Message, Open in Gmail, Open in Separate Window, Copy Gmail URL, Copy Server ID, View Raw Source.
- **Leitura:** corte do texto citado, Find, barra de status de links, zoom. Modo escuro reformatado, com Light/Dark por visualização (⌃⌘L).
- **Privacidade:** imagens remotas bloqueadas ("Load Images") e proteção contra rastreamento. Marcar como lida: Immediately, After a delay ou Manually.
- **Anexos:** Quick Look, Save All, Open With, Share, arrastar para fora, "Open Attachments In" e decodificação de winmail.dat.
- **Banner de calendário:**
  - Yes/Maybe/No com nota.
  - Agenda com conflitos (Google/Apple) e horários propostos.
  - Links de reunião e "Add to Calendar".
- **Links:** ⌘C "Copy Link" (universal link), "Copy Gmail Link", "Open in Gmail" (⌃⌘G) e "Send Link to ▸".

**Busca**
- **Escopo:**
  - Busca no servidor do Gmail (padrão: All Mail).
  - Barra de escopo "Search: <pasta> | All Mail".
  - Resultados locais mesclados.
- **Tokens:** endereço (com menu Any/From/To/Cc/Bcc), assunto, rótulo, atributos e tipo de anexo.
- **Regras:**
  - Os operadores do Gmail funcionam.
  - Casa só palavras inteiras.
  - Não há busca avançada nem buscas salvas.

**Triagem**
- **Ações:**
  - Archive, Trash, Spam/Not Spam, Star, Unread e Important.
  - Label: popover ⌘L que também cria rótulos.
  - Move (⇧⌘M), arrastar para um rótulo e ⌘Z.
- **Tecla Delete configurável:** Prompt, Archive (removendo o rótulo atual), Archive (removendo da Inbox) ou Trash.
- **Snooze local** (recurso Labs):
  - Opções predefinidas e "Pick Date & Time"; ⌥⌘S aceita datas em linguagem natural.
  - Pasta Snoozed e notificação quando a mensagem volta.
- **Mute:** não existe, por limitação da API.

**Atalhos**
- **Três conjuntos** (Default, Apple Mail, Gmail), conforme a tabela da ajuda oficial. O conjunto Gmail inclui teclas simples: j/k, e, #, !, /, ;, y, v, b, crase, z, ⇧I, [, ], g+i, g+l.
- **Atalhos comuns aos três conjuntos:**
  - Formatação: ⌘B/I/U, ⌥⌘C/⌥⌘V, ⌘\, alinhamento, código (⇧⌘I/⇧⌘B), recuo, citação (⌘'/⌥⌘'), tamanho (⌘+/⌘-).
  - Navegação: ⌘1–8 ou ⌃⌘1–8, ⌘0, ⌘~, abas com ⌃⇥.
- **Pendências e correções:**
  - ✅ Expandir/recolher é ⇧⌘E ("Expand Messages", menu View); U-12 resolvida.
  - ✅ No conjunto Default observado, alguns atalhos diferem da tabela da ajuda: Send Again ⌘↩ e Report Spam ⌃⌘⌫. Vale o app (`screenshots/menus-structure.txt`).
  - Não há editor de atalhos.

**Compositor**
- **Janela e campos:**
  - Sempre em janela separada; não há resposta inline.
  - Campos To/Cc/Bcc/Subject e pop-up From com a tag "Updated".
- **Toolbar personalizável:** Aa, emoji, anexo, Template, Signature, Apple Intelligence e Send; Label e Star opcionais.
- **Formatação rica:**
  - Fontes padrão Sans Serif, Serif, Monospace, Wide e Narrow, mais 6 fontes nomeadas ⚠️.
  - Listas, níveis de citação, links (⌘K), código e direção da escrita.
  - Não há modo de texto puro.
- **Substituições e menções:** Markdown, listas e emoji (⌘Z desfaz), além de menções.
- **Templates locais** com variáveis (`{{ recipient.first_name }}`, mais campos personalizados preenchidos num formulário).
- **Assinaturas:**
  - A padrão do Gmail é sincronizada; as outras são locais ("On My Mac").
  - Por endereço, separadas para mensagens novas e respostas.
  - Opção de inserir antes da citação sem a linha "--". Reordenáveis.
- **Aliases e From:**
  - Aliases do "Send mail as".
  - From: escolha automática, a conta selecionada ou um endereço fixo.
  - Reply From: o endereço que recebeu.
- **Envio:**
  - Desfazer envio (Disabled/5/10/20/30 s, com bandeja no canto inferior esquerdo e ⌘Z).
  - Send and Archive (⇧⌘⏎), Send Again, Forward as Attachment, Include Original Attachments.
  - Aviso de anexo esquecido.
  - Selection Quoting: Ask, Entire ou Selected.
- **Imagens e anexos:**
  - Imagem de arquivo, URL, Fotos ou iPhone (foto, escaneamento, esboço).
  - Markup, redimensionar, limite de 25 MB, tipos bloqueados.
- **Rascunhos** sincronizados com o Gmail; podem ter rótulo e estrela.
- **Autocompletar:**
  - Várias fontes, ordenadas por frequência e recência.
  - Lista de bloqueio e opção "Show entire address".
- **Ajuda à escrita:** Writing Tools, texto preditivo e ortografia.

**Gerenciamento**
- **Resposta de férias:** início e fim, assunto, corpo rico, só para contatos, só para o domínio.
- **Filtros do servidor:**
  - Seções "If the message matches" e "Perform the following actions".
  - Podem ser aplicados a mensagens existentes.
  - Editar um filtro = criar um novo e apagar o antigo.
- **Categorias por conta:** configuradas manualmente, porque o Gmail não tem API para isso.

**Notificações e sistema**
- **Notificações:** por conta, com ação no banner (1.10) e som do sistema. O badge do Dock respeita as agendas. Contador na barra de menus.
- **Janelas:** várias janelas, abas do sistema, restauração do estado, tela cheia e toolbar personalizável.
- **Exportar e e-mail padrão:** Print/PDF, encaminhar como .eml, Raw Source (⌥⌘U), leitor de e-mail padrão, `mailto:`, soltar arquivos no Dock.
- **Compartilhamento e automação:** Share extension, "Send Link to" (Reminders, Notes, OmniFocus, Hookmark) e AppleScript básico.

**Settings** (✅ observado na 1.10.8; [30–41])
- **Abas, nesta ordem:** General, Subscription, Accounts (subabas Account Information, Inbox Categories, Vacation), Notifications, Profiles (subabas Profile Information, Notification Schedule), Sidebar & List, Viewing, Composing, Templates, Signatures, Filters, Advanced.
- **General:** Group messages into conversations; Text Size (slider com 9 marcas; a ajuda fala em 7 ⚠️ U-29); Keyboard Shortcuts; Delete Key; Play sound effects for actions; Default Email Reader; Software Updates (Stable/Latest).
- **Accounts:** Enable account, Description, Address, Color (nenhuma + 13 cores observadas), Profile, Notifications, Reply From e os serviços (Gmail, Google Contacts, Google Calendar, Gmail Settings). Inbox Categories: Social, Promotions, Updates, Forums. Vacation: responder, início/fim, assunto, corpo rico, só contatos, só o domínio.
- **Notifications:** resumo dos alertas do sistema + "Manage in System Settings"; Banner Action; Show unread count in menu bar; lista de contas com o escopo de notificação de cada uma.
- **Profiles:** Personal, Work e All (desativado); nome, cor, ícone e contas; Notification Schedule (Every day, Weekdays, Custom, com horário).
- **Sidebar & List:** swipes de borda (primário e secundário, esquerda e direita); Next Selection; List Style; Mailbox Badges (Starred, Drafts, Spam); Show "More" Sections.
- **Viewing:** Mark Messages Read; Conversation Order; Open Attachments In; Use dark backgrounds for messages; Privacy (bloquear imagens remotas, prevenir rastreamento).
- **Composing:** Compose From; Default Font; Undo Send Delay; Selection Quoting; Show entire address when composing; Manage Address Suggestions Blocklist….
- **Templates / Signatures / Filters:** lista + editor, com estados vazios próprios ("No Templates" + Create Template; "Mimestream Signatures", com a opção de inserir antes da citação; filtros por conta).
- **Advanced:** Labs (Client-side Snoozing, Adaptive Cache Management; o Private Push não aparece mais em Labs); Reset Favorites…, Reset Cache…; Debug (Retry Failed User Actions, Test Push Notifications); Environment (Production).
- Os valores vistos são provavelmente os padrões, porque a instalação é recente; confirmar numa instalação limpa (U-30).

**Localização:** inglês, chinês, tcheco, holandês, francês, alemão, italiano, japonês, russo e espanhol.

**Limitações que também devem ser reproduzidas** (a paridade inclui o que o app não faz):
- **Não existe:** envio programado, mute, ordenação, buscas salvas, S/MIME/PGP, texto puro, resposta inline, anexos do Drive.
- **Funciona com restrições:**
  - snooze só local;
  - categorias configuradas à mão;
  - o app precisa estar aberto para notificar.

## 8. Implementação em fases

Cada fase termina num **portão** verificado pelo Opus. Os tamanhos são relativos (P/M/G/GG), sem datas.

> Escala: o Mimestream acumula cerca de 7 anos de desenvolvimento e ~249 versões. O plano prioriza o caminho crítico e mede o avanço pela matriz de paridade, não pela sensação de estar pronto.

### Fase 0 — Governança, sala limpa, baseline e spikes (G)
1. **Governança.** O Opus escreve docs e configuração; o Sonnet escreve código.
   - Opus: `CLAUDE.md`, `.claude/settings.json`, `.claude/agents/*`, `docs/lessons.md`, os modelos de ADR e de spec, e o esqueleto da matriz de paridade.
   - Sonnet: o script do hook de guarda e o teste dele.
   - Teste rápido da orquestração (U-28).
2. **Decisões:** todas registradas em 2026-10-10 (§13).
3. **Ambiente de fidelidade.**
   - **Janela de captura no seu usuário macOS:** conta real desativada no Mimestream (Settings → Accounts → Enable account), contas de teste adicionadas e atualização automática desligada. Um usuário dedicado não serve: a automação de GUI só controla a sessão ativa.
   - **Perfil de ambiente** aplicado e conferido por script: aparência, cor de destaque, papel de parede sólido, barras de rolagem, Reduce Transparency, tamanho de texto, resolução.
   - **Contas Google de teste:** domínio Workspace de teste com app OAuth "Internal" (recomendado), ou contas comuns em modo "Testing".
   - **População determinística** com `tools/seed-mailbox`:
     - `messages.insert` com `internalDateSource=dateHeader`;
     - Message-IDs fixos, threads, rótulos coloridos e categorias;
     - newsletters `multipart/related`, convites `text/calendar` e anexos variados;
     - e-mails-sonda de CSS e de modo escuro.
4. **Baseline do Mimestream 1.10.8.** Coleta automatizada com o runner do `tools/fidelity` (D-03), **até 22/10**: o trial expira em 23/10 e não haverá assinatura (D-13). Tudo que exige o app vivo sai nessa rodada: capturas, dumps AX, menus por contexto, vídeos e medições. As capturas exploratórias de 2026-10-10 (§15) adiantam parte do catálogo.
   - **Catálogo de ~60–100 estados canônicos:**
     - vazio e boas-vindas;
     - inbox em cada estilo de lista;
     - conversa curta e longa;
     - compositor;
     - cada aba de Settings;
     - menus de contexto e popovers;
     - claro e escuro.
   - **Menus e configurações:** menus e atalhos por contexto; opções e valores padrão de cada configuração.
   - **Vídeos** das interações a 120 fps, para as animações.
   - **Outras observações:**
     - escopos pedidos na tela de consentimento;
     - hosts de rede vistos com `nettop`, sem interceptar TLS;
     - nomes das chaves de preferências.
   - Tudo registrado no diário de sala limpa.
5. **Spikes técnicos** (com prazo fixo; o Sonnet executa e o Opus avalia com base nas evidências):
   - **S1 — Casca AppKit em objc2:** split view de 3 colunas, toolbar com separadores rastreados, sidebar source list e NSTableView com 100 mil linhas. Decide a ADR-0001. **Sucesso se:**
     1. a interface vazia (sem conteúdo) tiver diff ≤ piso de ruído em relação ao baseline;
     2. a rolagem rodar a 120 fps;
     3. o custo por tela for compatível com o plano (≤ 2× a estimativa).
   - **S2 — Visualizador WKWebView:** iframes, scheme handler, JS desligado, regras de conteúdo, altura dinâmica e protótipo do modo escuro. Medir a memória com 50 conversas.
   - **S3 — Compositor:** contenteditable, HTML no formato do Gmail, Writing Tools `.complete`, ortografia e tokens de endereço.
   - **S4 — OAuth:** `ASWebAuthenticationSession` com esquema próprio vs loopback na sandbox; tipo de cliente (Desktop/iOS); Keychain; refresh.
   - **S5 — Sync:** sync inicial, `history.list`, batch e governor na conta populada, medindo as unidades de cota reais.
   - **S6 — Shim Swift:** `build.rs`, SwiftUI hospedado em AppKit, Focus Filter (App Intents) e assinatura.
   - **S7 — Empacotamento:**
     - `xtask bundle` e ícone `.icon` via `actool`;
     - codesign com hardened runtime e sandbox;
     - notarização (se D-08 permitir);
     - A/B do carimbo de SDK 26 vs 27 (`vtool`) na aparência.
   - **S8 — Kit de fidelidade:** captura via ScreenCaptureKit, máscaras, diff e dump AX no nosso app. Também mede o piso de ruído (Mimestream contra ele mesmo em 5 relançamentos, com o harness).
   - **S9 — Push ponta a ponta:** tópico Pub/Sub + assinatura push com OIDC → `gnative-server` mínimo → WebSocket → cliente Rust de teste (`gn-push`), com o `users.watch` feito pelo cliente. Medir a latência contra o Mimestream (até 22/10) e validar a hospedagem (D-16, U-33).
6. **Portão G0:**
   - ADR-0001 (técnica da UI em AppKit) e ADR-0002 (protocolo e hospedagem do push) registradas com dados.
   - Matriz de paridade v1 com todas as linhas do §7 e suas fontes.
   - Baseline v1 completo para o caminho de leitura.
   - Ambiente reproduzível e piso de ruído medido.
   - Teste rápido da orquestração aprovado.

#### Quadro da Fase 0 (atualizado em 2026-10-10)
**Prazo duro:** baseline do Mimestream até **22/10/2026**. As suas ações estão em `docs/setup/checklist.md`.

| ID | Tarefa | Dono | Depende de | Status |
|---|---|---|---|---|
| P0-01 | Workspace Rust (14 crates stub, lints, perfis) e `cargo xtask ci` | executor-platform | — | ✅ aceito |
| P0-02 | Hook de guarda (só executores editam código), 160 testes | executor-platform | — | ✅ aceito; ligado e validado ao vivo |
| P0-03 | Ícone do app (`resources/icon/`) | executor-platform | — | ✅ aceito |
| P0-04 | `tools/fidelity` (AX, menus, captura, OCR/tarja, roteiros) | executor-tools | — | ✅ aceito |
| P0-05 | `gnative-server` em Cloudflare (156 testes) | executor-server | — | ✅ aceito |
| P0-06 | `seed-mailbox` (allowlist, OAuth PKCE, fixture de 57 mensagens) | executor-core | P0-01 | ✅ aceito (validado ao vivo em 2026-10-10: auth, apply e reaplicação idempotente) |
| P0-12a | Catálogo do baseline (71 estados) + runner | executor-tools | P0-04 | ✅ aceito (fumaça ao vivo ok, J-006/J-007) |
| P0-12b | Consertos da fumaça: rótulos SwiftUI por prefixo, `select-row` rola ao topo | executor-tools | P0-12a | ✅ aceito |
| S1 | Spike: janela principal em AppKit/objc2 | executor-appkit | P0-01 | ✅ aceito (120 fps; geometria igual à [01]) |
| S7 | Spike: `cargo xtask bundle` (Info.plist, ícone, ad-hoc + runtime) | executor-platform | P0-01, P0-03 | ✅ aceito |
| P0-07 | Projeto GCP, APIs, OAuth Desktop, Pub/Sub | você | — | ✅ feito em 2026-10-10 (projeto `gnative`; In production sem verificação, D-24) |
| P0-08 | Contas de teste + allowlist | você | — | ✅ feito em 2026-10-10 (2 contas Gmail; Workspace adiado: só para o Directory) |
| P0-09 | Conta Cloudflare + `wrangler login` | você | — | ⏳ pendente |
| P0-10 | Certificados Developer ID + `notarytool` | você | — | ⏳ pendente |
| P0-11 | Popular as contas de teste (`seed-mailbox apply`) | você + Opus | P0-06, P0-07, P0-08 | ✅ feito em 2026-10-10 (2 contas × 14 rótulos e 57 mensagens em 17 threads) |
| P0-12 | Rodada do baseline formal (claro/escuro, vídeos, perf) | executor-tools + Opus + você | P0-11, permissão de Automação | despriorizado (D-26); harness pronto |
| S6 | Spike: shim Swift (aba General em SwiftUI, Focus Filter) | executor-platform | P0-01 | ✅ aceito (geometria igual à [30], exceto a largura de 2 pop-ups; +245 KiB; registro do Focus Filter pelo sistema pendente do P0-10) |
| S2 | Spike: visualizador WKWebView (gn-web) | executor-web | P0-01 | ✅ aceito (32 testes; ~49 MB de WebContent por conversa aberta: política de reciclagem na Fase 2; recuo do corpo inconsistente entre mensagens e margem da newsletter com tom esverdeado) |
| S3 | Spike: compositor (NSTokenField, editor WKWebView, serializador Gmail, Writing Tools) | executor-web | P0-01 | ✅ aceito (51 testes; geometria igual à [06]; tokens planos em vez de pílula, Cc/Bcc e Connect… alguns pt menores, ⌘Z só simulado: Fase 4) |
| P1-01 | Casca do app: menus (golden), janela principal, Settings, About, logs | executor-appkit | S1, S7 | ✅ aceito (golden de menus exato; diff ao vivo só com diferenças permitidas) |
| P1-05 | Endurecimento do servidor (429, 4008, 4401 por alarm, prefixo do hash nos logs) | executor-server | P0-05 | ✅ aceito (235 testes) |
| P1-03 | gn-gmail (endpoints, batch, cota, retentativas, Gmail falso) + gn-auth (PKCE, loopback, Keychain) | executor-core | P0-01 | ✅ aceito (259 testes; falta validar contra o Google real no S4/S5 e rodar o teste de Keychain com `--ignored`) |
| P1-02 | gn-core (tipos, preferências, reducer, diário otimista) + gn-store (schema v1, FTS/trigram, repositórios, blobs LRU) | executor-core | P0-01 | ✅ aceito (243 testes; padrões de Preferences sujeitos ao U-30) |
| P1-04 | gn-mime (leitura, montagem, citação, sanitização), gn-search (parser, FTS5), gn-push (cliente do relay) | executor-core | P0-01 | ✅ aceito (404 testes; formato do HTML de resposta e keepalive a confirmar no baseline e no S9) |
| S4, S5 | Spikes OAuth e sync | executor-core | P0-07 | absorvidos pelo P2-01 (login real e sync da test1 ok) |
| S9 | Spike push ponta a ponta | executores | P0-09 | aguardando você (Cloudflare) |
| P2-01 | gn-sync (ator por conta, inicial, incremental, 404) + login real | executor-core | P1-02..04 | ✅ aceito (11 testes; test1 sincronizada: 118 unidades, 3 s) |
| P2-02 | Janela principal lida do gn-store + conversa no gn-web | executor-appkit | P2-01 | ✅ aceito (CI verde; captura em docs/evidence/P2-02) |
| P2-03 | App de verdade: Add Account, Services, sync vivo, leituras fora da main | executor-appkit | P2-01, P2-02 | ✅ aceito (login real no app; 1554 testes; falta assinatura estável para o Keychain não pedir senha a cada build) |
| P2-04 | Conversa igual ao Mimestream (avatares, cabeçalhos, ações) | executor-web | S2, P2-02 | ✅ aceito (dx/dy ≤ 1 pt no escuro; sobra: glifos de abrir em janela e responder-a-todos, peso do título) |
| P3-01 | Motor de ações (diário otimista, batchModify, ⌘Z, fila persistente) | executor-core | P2-01 | ✅ aceito (12 testes; probe real na test1: 6 passos, estado final igual ao inicial) |
| P3-02 | Ações na UI (toolbar, menus, atalhos, seleção múltipla, Undo) | executor-appkit | P2-03, P3-01 | testes ok; aguardando prova manual do usuário e CI verde (gn-compose em andamento) |
| P4-01 | Compositor de produto (gn-compose) | executor-web | S3 | ✅ aceito (45 testes main thread; sobra: formato da data da citação no gn-mime, itens do menu Format, cor do token) |
| P4-02 | Rascunhos e envio (janela de desfazer, conferência por X-Gnative-Send-Id, outbox persistente) | executor-core | P3-01 | ✅ aceito (17 testes; send_probe real ok: Sent em 6,4 s, cancelamento nunca saiu; Bcc com destinatário distinto pendente da test2) |
| P2-05 | Conteúdo da conversa (anexos, convite, imagens remotas/cid, grupo de antigas) | executor-web | P2-04 | ✅ aceito (228 testes; segue o layout ao vivo do Mimestream) |
| P4-03 | Compositor, envio e PartProvider ligados ao app | executor-appkit | P3-02, P4-01, P4-02, P2-05 | ✅ aceito (testes ok; prova manual de envio pendente com o usuário) |
| P2-06 | Partes sob demanda (attachments.get, prefetch de cid:, LRU) | executor-core | P2-01, P2-05 | ✅ aceito (parts_probe real: 10 partes, tamanhos conferidos) |
| P2-07 | Busca local na janela principal | executor-appkit | P2-03 | ✅ aceito (busca enquanto digita, escopo Inbox/All Mail, Esc restaura; sem popup/tokens, como o Mimestream; remota pendente) |
| P4-04 | Compositor: anexos, imagens inline, assinaturas | executor-web | P4-01 | ✅ aceito (106 testes; lado a lado de anexos igual) |
| P2-08 | Lista nos 4 estilos, não lida, preferências reais | executor-appkit | P2-03 | ✅ aceito (lado a lado próximo; Settings em AppKit puro, emenda ao ADR-0004; sobra: glifos de anexo, janela inativa) |
| P4-05 | Campo de tokens próprio + regra do Send + QLPreviewPanel | executor-web | P4-04 | ✅ aceito (geometria ≤ 1 pt, cores ΔE ≤ 2 nas duas aparências) |
| P4-06 | Contatos para autocompletar (People API só leitura, enviados, bloqueio) | executor-core | P2-01 | ✅ aceito (testes ok; consulta ~3 ms/5 mil; probe real na sessão com o usuário) |
| P5-01 | Gerenciamento da conta (rótulos CRUD, assinaturas, vacation, filtros) | executor-core | P2-01, P3-01 | ✅ aceito (12 testes; settings_probe na sessão com o usuário) |
| P3-04 | Snooze local (motor) | executor-core | P3-01 | ✅ aceito (8 testes; horários a conferir no menu do Mimestream) |
| P2-12 | Mensagens antigas sob demanda + cache adaptativo | executor-core | P2-01, P2-09 | ✅ aceito (6 testes com 5 mil threads; rustix para statvfs) |
| P2-13 | Caixas unificadas entre contas (store) | executor-core | P2-01 | ✅ aceito (0,14 ms/página com 2×50 mil threads; estresse com 2 atores ok) |
| P4-08 | Templates, critérios de filtro a partir de mensagens, Go to Folder (motor) | executor-core | P1-02, P5-01 | ✅ aceito (variáveis reais do Mimestream, J-014; List-Id guardado) |
| P4-09 | Templates no compositor (popover Insert Template, folha Custom Fields) | executor-web | P4-08 | ✅ aceito (126 testes no gn-compose) |
| P2-15 | Imprimir, tamanho do texto, Raw Source, várias ThreadViews (gn-web) | executor-web | P2-05 | ✅ aceito (254 testes no gn-web; crash de impressão em thread de fundo corrigido) |
| P2-16 | Print, zoom, Raw Source, janela separada no app | executor-appkit | P2-15 | ✅ aceito (fetch_raw sob demanda e janela viva a seguir) |
| P2-14 | Conta grande: desempenho e cota do sync | executor-core | P2-01..13 | ✅ aceito (100 mil msgs: cota do inicial −62% com threads.get full; +29 MiB RSS; incremental 500 eventos em 130 ms) |
| P5-03 | Assinaturas locais (D-28), templates com nomes exatos e Cc/Bcc, limpar cor de rótulo (motor) | executor-core | P4-08, P5-01 | ✅ aceito (limpar cor a confirmar no Gmail real pelo settings_probe) |
| P5-04 | Rolagem infinita, Settings → Advanced, favoritos, Mark All as Read, arrastar rótulo (UI) | executor-appkit | P2-12, P5-02 | ✅ aceito (load_older real a provar com o usuário) |
| P3-05 | Snooze UI, Go to Folder, Filter Like These, Settings → Templates; assinaturas locais na UI | executor-appkit | P3-04, P4-08, P5-03 | ✅ aceito (horários do Snooze a observar com o Labs ligado) |
| P3-06 | Observar menu Snooze, des-adiar, menu de contexto completo da linha | executor-appkit | P3-05 | ✅ aceito (J-019; popover e faixa Snoozed no P3-07) |
| P3-07 | Popover "Select Snooze Date…", ⌥⌘S, "Tomorrow" na linha Snoozed (appkit) e faixa "Snoozed until…" com Unsnooze (web) | executor-appkit, executor-web | P3-06 | ✅ aceito (popover sem captura do app real) |
| P2-17 | Sidebar multi-conta e caixas unificadas (UI) | executor-appkit | P2-13, P5-02 | ✅ aceito (títulos "All …" do PLAN; lacunas no P2-18) |
| P2-18 | Várias contas: notificações, busca remota/load older, partes por conta, Settings, seleção mista | executor-appkit | P2-17 | ✅ aceito |
| P6-01 | `cargo xtask dmg` (DMG sem allowlist, para outro Mac) | executor-platform | S7, P2-03 | ✅ aceito (ad-hoc; Gatekeeper pede "Abrir Mesmo Assim") |
| P6-02 | Relay de push publicado em gnative.copera.ai (Cloudflare Feracode) + assinatura Pub/Sub `gmail-push-relay` | executor-server | P6-01 | ✅ aceito (versão e3b7ac44; /health ok, pubsub 401 sem token) |
| P2-19 | Push em tempo real no app | executor-core, executor-appkit | P6-02 | ✅ aceito (e2e test1: Gmail→relay ~15 s, relay→store ~1,7 s) |
| P7-01 | Bugs do primeiro uso: onboarding, Add Account reiniciável, ações ≤1 s, Settings, permissão de notificação, refresh, polling 60 s | core, appkit ×2 | P2-19 | ✅ aceito (CI 2106; ação sob sync longo 54,5 s → 0,76 s) |
| P8-01 | Motor GotEmail: códigos de login, List-Unsubscribe, pin, Send Later, snooze no servidor, duplicatas, rede | executor-core | P7-01 | ✅ aceito |
| P8-02 | Conversa/compositor GotEmail: unsubscribe, rastreadores, quick reply, IA (eventos), resumo, ajustes de leitura | executor-web | P8-01 | ✅ aceito |
| P8-03 | Janela principal GotEmail: pílula de código, pin, Show Unread, Send Later/Scheduled, atalhos | executor-appkit | P8-01, P8-02 | ✅ aceito |
| P8-04 | App/Settings GotEmail: HUD, barra de menus, Dock, aparência, mailto, Reading/Shortcuts/AI | executor-appkit, executor-platform | P8-01, P8-05 | ✅ aceito |
| P8-05 | gn-ai: BYOK (Anthropic/OpenAI/compatível) e agent SDK (claude/codex) | executor-core | — | ✅ aceito |
| P8-06 | Remover conta ("−" em Accounts, limpeza completa, volta ao onboarding) | executor-appkit | P7-01 | ✅ aceito |
| P8-07 | Uso real: barra presa, abas de Settings, CLIs não achados (sem sandbox, D-30) | platform, core, appkit | P8-05 | ✅ aceito |
| P8-08 | Estados vazios, sem auto-abrir o 1º e-mail, sidebar estável (More), sync por quantidade (50/página) | executor-core, executor-appkit | P8-07 | ✅ aceito |
| P8-09 | IA configurável (modelos, effort, fast) e som da notificação | executor-core, executor-appkit | P8-05 | ✅ aceito |
| P9-01 | Settings no estilo dos Ajustes do Sistema | executor-appkit | P8-09 | ✅ aceito |
| P9-02 | Compositor: formatação completa e Draft with AI inline | executor-web | — | ✅ aceito |
| P9-03 | Janela principal: Draft with AI global, busca no topo, sidebar | executor-appkit | P9-01 | ✅ aceito |
| P9-04 | Fotos e logos de remetente (People, BIMI, favicon) | executor-core | — | ✅ aceito |
| P9-05 | Visual da conversa | executor-web | P9-02, P9-04 | ✅ aceito |
| P2-10 | Proteção de rastreamento + remedição de cores em sRGB | executor-web | P2-05 | ✅ aceito (246 testes no gn-web; paleta de avatares confirmada em sRGB; vermelho do calendário corrigido) |
| P2-11 | Badge, notificações, acordar/rede | executor-appkit | P2-08 | ✅ aceito (testes ok; banner real só no app empacotado) |
| P4-07 | Banner abre conversa, autocompletar ligado, reconectar conta | executor-appkit | P2-11, P4-06 | ✅ aceito (provedor assíncrono e ConnectContacts pedidos ao web; kind estruturado ao core) |
| P3-03 | Swipes da lista | executor-appkit | P3-02, P2-08 | ✅ aceito (cores/ícones convencionais; conferir com trackpad no app) |
| P5-02 | UI de gerenciamento (rótulos na sidebar, Signatures, Vacation, Filters) | executor-appkit | P5-01 | ✅ aceito (assinaturas passam a locais, D-28; faltam Mark All as Read, favoritos, arrastar rótulo) |
| P2-09 | Busca remota no Gmail (search_remote, hidratação por metadata) | executor-core | P2-07 | ✅ aceito (search_probe real: has:attachment 9 = Mimestream; `da` 1 vs 8 porque o Gmail casa palavra inteira — a busca local por prefixo cobre) |
| P2-07b | Mescla da busca remota com a local, paginação | executor-appkit | P2-09 | ✅ aceito (teste com dublê; falta prova real) |
| S8 | Piso de ruído e diffs (junto com o P0-12) | executor-tools | P0-12 | aguardando |
| G0 | Matriz v1, ADRs validadas, portão | Opus | tudo acima | — |

### Fase 1 — Esqueleto e infraestrutura (M)
- **Base do workspace:** lints, fmt, `cargo-deny` e `xtask ci`.
- **App mínimo:** abre empacotado e assinado (modo dev).
  - Barra de menus **completa**: estrutura e atalhos iguais ao baseline, ainda sem ação.
  - Janela principal vazia, com split view e toolbar no lugar, e restauração de estado.
- **Fundações:**
  - `gn-ui-kit`: executor na main thread, helpers, bindings manuais.
  - Logs e panic hook.
  - `gn-store` com migrações.
  - `gn-auth` com o fluxo decidido no S4, mais Keychain.
- **Cliente Gmail:** `gn-gmail` com batch, governor e backon, mais um Gmail falso (`wiremock`) com fixtures.
- **Servidor:** deploy em `*.workers.dev` e ligação com o Pub/Sub real (depois do S9); endurecimento (limites por conta e de taxa).
- **Portão G1:**
  - Diff de menus = 100%.
  - Login na conta de teste funcionando e tokens no Keychain.
  - `xtask ci` verde e testes AppKit rodando na main thread (libtest-mimic).
  - Servidor: lint, type-check e testes verdes, incluindo um teste de integração Pub/Sub → WebSocket com mensagens falsas.

### Fase 2 — Caminho de leitura (GG)
- **Motor de sync:** inicial, incremental, tratamento do 404, janelas, cache adaptativo.
- **Sidebar completa:** perfis, inboxes, favoritos, contas, rótulos aninhados e coloridos, badges.
- **Lista:** 4 estilos, anatomia da linha, chips, filtro, seleção seguinte.
- **Conversa:**
  - Agrupamento, mensagens recolhidas e citação.
  - Modo escuro; imagens remotas e rastreadores.
  - Anexos com Quick Look e banner de calendário (só leitura).
- **Busca e pastas:** busca com tokens, operadores, escopo e mescla local; pastas unificadas.
- **Sistema:** notificações básicas, badge, item na barra de menus, várias janelas e abas.
- **Push:** `gn-push` integrado ao motor de sync (renovação diária do `users.watch`, reconexão, fallback para polling).
- **Portão G2:**
  - Estados canônicos de leitura dentro dos limiares visuais.
  - Paridade AX nas telas de leitura.
  - Cenários de leitura idênticos nos dois apps.
  - Orçamentos de desempenho: abertura, tempo até a inbox, FPS de rolagem, memória ociosa.
  - Latência de push equivalente à do Mimestream.

### Fase 3 — Triagem e ações (G)
- **Ações:** todas, com diário otimista, ⌘Z e agrupamento em `batchModify`. Tecla Delete configurável.
- **Interação:**
  - Swipes e os três conjuntos de atalhos (inclusive teclas simples e acordes).
  - Menus de contexto, seleção múltipla, arrastar e soltar (com ⌥).
- **Recursos:** fila offline, snooze local, "Go to Folder" e "Filter Messages Like These…".
- **Portão G3:**
  - Os roteiros de triagem produzem a mesma sequência de `history` no Gmail e o mesmo estado AX nos dois apps.
  - Atalhos 100% iguais em cada contexto.

### Fase 4 — Composição (GG)
- **Janela e editor:**
  - Janela do compositor e toolbar personalizável.
  - Editor rico com atalhos de formatação, substituições e menções.
- **Autocompletar:** Contacts, People, Other Contacts, Directory e enviados, com ordenação e lista de bloqueio.
- **Anexos e imagens:** Fotos, Continuity Camera, Markup, redimensionamento e limites.
- **Recursos de escrita e envio:**
  - Assinaturas, aliases e templates com variáveis.
  - Desfazer envio com a bandeja, Send and Archive, Send Again, encaminhar como anexo, Selection Quoting.
- **Rascunhos e sistema:** rascunhos sincronizados (com rótulo e estrela), `mailto:`, Writing Tools e texto preditivo.
- **Portão G4:**
  - Equivalência **estrutural de MIME** entre mensagens enviadas e rascunhos dos dois apps. Na comparação, normalizar boundaries, IDs, datas e cabeçalhos de identidade.
  - Paridade visual e de atalhos no compositor.

### Fase 5 — Gerenciamento e integrações (G)
- **Configurações:**
  - Janela de Settings com todas as abas e opções, com os mesmos valores padrão.
  - Editor de filtros e resposta de férias.
  - Criar, editar, remover e colorir rótulos; categorias.
  - Perfis com agendas e Focus Filters (via shim).
- **Integrações:**
  - RSVP e conflitos de calendário.
  - Share extension e helper XPC (leitor padrão).
  - Deep links próprios, AppleScript e Sparkle com appcast próprio.
- **Extras:**
  - Print/PDF e Raw Source.
  - Feedback e crash opt-in, enviados pela conta do próprio usuário.
  - "Test Push Notifications" e o seletor "Environment" (Advanced), contra o `gnative-server`.
- **Portão G5:**
  - Settings 100% iguais: opções, padrões e efeitos.
  - Integrações verificadas por cenário.

### Fase 6 — Paridade fina (GG, iterativa)
- **Diffs sistemáticos** em todos os estados canônicos, cruzando claro/escuro × 7 tamanhos de texto × 4 estilos de lista × tamanhos de janela.
- **Animações:** ajuste de curva e duração a partir dos vídeos.
- **Acessibilidade e idiomas:** VoiceOver e Full Keyboard Access; localização nos 10 idiomas, com traduções próprias baseadas nos glossários da Apple.
- **Casos extremos:** threads enormes, 100 mil mensagens, offline prolongado, troca de rede, sono.
- **Portão G6:** auditoria de equivalência (§9.4).

### Fase 7 — Distribuição e conformidade (M, depende de D-01)
- Developer ID, notarização, DMG assinado e Sparkle.
- Verificação OAuth do Google, mais a avaliação de segurança CASA para escopos restritos, se aplicável.
- Política de privacidade, revisão de segurança e processo de release.
- `gnative-server` em produção: deploy, monitoramento, limites de taxa e revisão de segurança do endpoint Pub/Sub e do WebSocket.

### Contínuo — Acompanhar o Mimestream
- **Monitorar** `mimestream.com/releases` e o appcast. O Mimestream lança uma versão a cada 2–3 semanas.
- **Para cada versão:** analisar o delta, decidir se o baseline avança e atualizar a matriz.
- **Mudanças já previstas:**
  - as próximas versões exigirão macOS 14+;
  - uma recompilação com o SDK 27 pode mudar a aparência no macOS 27.

### Frentes paralelas em cada fase
Para que os executores Sonnet trabalhem em paralelo sem conflito, o trabalho de cada fase se divide em seis frentes:
- core/sync/gmail/store;
- UI AppKit;
- web (JS/CSS + gn-web);
- plataforma, empacotamento e shim;
- testes e ferramentas de fidelidade;
- servidor (`gnative-server`).

## 9. Validação da equivalência (critérios de "100%")

### 9.1 Dimensões e limiares
Os limiares abaixo são propostas iniciais. Antes de valerem, serão calibrados contra o piso de ruído medido (o Mimestream comparado com ele mesmo).

| # | Dimensão | Como medir | Critério de aceite |
|---|---|---|---|
| V | Visual | Captura da janela via ScreenCaptureKit (sRGB, sem cursor nem sombra), no mesmo quadro, com máscaras sobre regiões dinâmicas (datas, cursor de texto, spinners) | **Interface nativa do AppKit:** meta de diff = 0 px fora das máscaras; tolerância máxima = piso de ruído. **Conteúdo web:** ≤ 0,05% dos px (odiff `-t 0.05 --aa`) e SSIMULACRA2 ≥ 90. ΔE94 ≤ 2 em ≥ 99,5% dos px |
| E | Estrutura/AX | Dump AX normalizado (papéis, subpapéis, ordem, rótulos, quadros) | Papéis e ordem idênticos; quadros ±0,5 pt; rótulos idênticos (exceto marca) |
| M | Menus e atalhos | Extração da barra de menus por contexto e por conjunto de atalhos; teste das teclas simples | 100% igual: títulos, ordem, separadores, atalhos, estados habilitado/marcado |
| C | Comportamento | Roteiros YAML executados nos dois apps; estado AX final + `history.list` do Gmail | Mesmos efeitos no Gmail e mesmo estado de UI em 100% dos roteiros |
| S | Saída no Gmail | `messages.get format=raw` dos envios e rascunhos dos dois apps; árvore MIME normalizada | Estrutura multipart, HTML (formato `gmail_*`), citação e cabeçalhos equivalentes, exceto os de identidade |
| P | Desempenho | Abertura a frio e a quente, tempo até a inbox, FPS de rolagem, memória (`footprint`), CPU ociosa, unidades de cota por hora, latência de push (chegada no Gmail → lista atualizada/notificação) | Mediana e p90 dentro de ±10% do Mimestream, ou melhores |
| A | Acessibilidade | VoiceOver (rótulos, rotores, ordem) e Full Keyboard Access | Paridade em todas as telas canônicas |
| L | Localização | Só en-US (D-11); os outros 9 idiomas do Mimestream são exceção aprovada | Strings e layout idênticos em en-US |

### 9.2 Ambiente controlado
- **Sistema:** seu usuário macOS, numa janela de captura combinada (conta real desativada no Mimestream, Mac sem uso); macOS 27.0 fixo, sem atualizações no meio de uma rodada. O Mimestream fica com a atualização automática desligada.
- **Tela e aparência:**
  - Mesma tela, escala e taxa de atualização.
  - Aparência, cor de destaque, papel de parede sólido, Reduce Transparency/Motion e barras de rolagem são fixados por script, que relê os valores para confirmar.
- **Abertura dos apps:**
  - Ambos abrem com `-AppleLanguages (en-US)` e `-ApplePersistenceIgnoreState YES`.
  - A janela fica no mesmo quadro e as divisórias nas mesmas larguras.
  - O cursor fica fora da janela.
- **Dados:** a mesma população de dados, esperando o `history.list` estabilizar antes de abrir os apps.
- **Carimbo de SDK no binário:** o AppKit ativa comportamentos de acordo com o SDK usado no link, e o Mimestream usa o SDK 26.0. O A/B do S7 mede o efeito, e o comportamento escolhido é fixado.

**Prazo (D-13):** como o Mimestream não será assinado, tudo que exige o app vivo (roteiros C, medições P, dumps E/A, vídeos) precisa ser gravado até 22/10. Depois disso, as comparações usam o baseline gravado em `docs/parity/baseline-1.10.8/`.

### 9.3 Matriz de paridade
- **Arquivo e colunas:** `docs/parity/matrix.md`, uma linha por item: `ID | área | item | fonte | evidência baseline | evidência nossa | métricas | status | spec`.
- **Status possíveis:**
  - Fluxo normal: `não-iniciado` → `implementado` → `verificado-equivalente`.
  - `exceção-aprovada`, com justificativa e a sua aprovação registradas em `exceptions.md`.
  - `incerto`, ligado a uma U-xx.
- **Quem promove:** só o **Opus** muda o status para `verificado-equivalente`, depois de rodar a verificação ele mesmo.

### 9.4 Definição de pronto ("100% igual")
1. 100% das linhas estão em `verificado-equivalente` ou `exceção-aprovada`.
2. Os portões V, E, M, C, S, P, A e L passam em 3 execuções seguidas.
3. **Teste cego A/B:** com a marca oculta (ícone e nome cobertos), pelo menos 5 avaliadores × 20 tarefas não identificam qual app é qual acima do acaso (≤ 55% de acerto).
4. Nenhuma divergência não documentada numa auditoria final do Opus, feita sobre uma amostra aleatória de 10% das linhas.

## 10. Orquestração com IA: o Opus 5.5 orquestra, o Sonnet 5.5 executa

### 10.1 Regra inegociável
- **O Claude Opus 5.5 (`claude-opus-5-5`) é sempre o orquestrador.** Ele roda como a sessão principal do Claude Code e:
  - planeja, decompõe e prioriza o trabalho;
  - escreve especificações, ADRs e documentação;
  - distribui as tarefas aos executores e revisa todo diff;
  - roda a verificação por conta própria (build, testes, clippy, fidelidade) e decide aceitar ou devolver;
  - mantém a matriz de paridade e o `lessons.md`.
- **O Opus nunca escreve nem edita código.**
- **O Claude Sonnet 5.5 (`claude-sonnet-5-5`) é sempre o executor do código.**
  - Todo código é escrito por subagentes Sonnet 5.5: Rust, Swift, JS/CSS, scripts, `build.rs`, `xtask`, testes, CI, hooks executáveis, `Cargo.toml` e todo o TypeScript do `gnative-server`.
  - Eles também rodam as checagens locais antes de entregar.
- **O que conta como código e o que conta como doc:**
  - Código: tudo que compila, executa ou configura o build.
  - Docs e configuração declarativa dos agentes (`docs/**`, `*.md`, `.claude/agents/*.md`, `.claude/settings.json`): ficam com o Opus.
- **Pesquisa e revisão:** esses subagentes também rodam em Sonnet 5.5, forçado pela configuração. A revisão do Sonnet é consultiva; a revisão final é sempre do Opus.

### 10.2 Configuração (conferida na documentação do Claude Code 2.1.296)

**`.claude/settings.json`**
```json
{
  "model": "claude-opus-5-5",
  "env": {
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "claude-opus-5-5",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "claude-sonnet-5-5",
    "CLAUDE_CODE_SUBAGENT_MODEL": "claude-sonnet-5-5",
    "CLAUDE_CODE_SUBAGENT_MODEL_FORCE": "1"
  },
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit|Write|NotebookEdit",
        "hooks": [
          { "type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/guard-code-edits.sh", "onFailure": "block" }
        ]
      }
    ]
  }
}
```

**O que cada parte faz:**
- **`model`:** é só a seleção inicial, não uma imposição. Por isso o `CLAUDE.md` manda iniciar a sessão com `claude --model claude-opus-5-5`. A imposição rígida (`availableModels` + `enforceAvailableModels`) só existe em *managed settings* (opcional, via admin).
- **`ANTHROPIC_DEFAULT_*`:** impedem que os aliases `opus` e `sonnet` mudem de versão sozinhos.
- **`CLAUDE_CODE_SUBAGENT_MODEL` + `CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1`** (exige v2.1.257+): forçam **todos** os subagentes para o Sonnet 5.5. Têm precedência sobre o parâmetro por chamada e sobre o frontmatter.
- **Hook `guard-code-edits.sh`** (escrito por um executor Sonnet na Fase 0):
  - O payload do PreToolUse traz `agent_id`/`agent_type` **somente** quando a chamada vem de um subagente.
  - Edição num caminho de código **sem** `agent_id` (thread principal, ou seja, o Opus): negada com o motivo "delegue a um executor".
  - Edição feita por um `agent_type` que não está na lista de executores: negada.
  - `onFailure: block` (v2.1.295+): se o próprio hook falhar, a edição é bloqueada.
- **Limitação:** edições feitas via Bash não passam por esse hook.
  - Mitigação principal: a regra no `CLAUDE.md` e a revisão do Opus.
  - Opcional: um hook de Bash que barre escritas óbvias em caminhos de código vindas da thread principal.

**Agentes em `.claude/agents/`** (frontmatter `model: claude-sonnet-5-5`, redundante de propósito):

| Agente | Arquivos sob responsabilidade | Notas |
|---|---|---|
| `executor-core` | `crates/gn-{core,sync,gmail,auth,store,mime,search}`, `tests/` | Rust puro; testes obrigatórios |
| `executor-appkit` | `crates/gn-{ui,ui-kit,notify,platform,app}` | checklist objc2 (§10.5) |
| `executor-web` | `web/`, `crates/gn-web` | CSP e sandbox; autoria própria |
| `executor-platform` | `shim/`, `extensions/`, `xtask/`, `resources/`, CI | assinatura, notarização, Swift |
| `executor-tools` | `tools/`, scripts de fidelidade | roda só contra o nosso app, salvo decisão em D-03 |
| `executor-server` | `../gnative-server/**` | TypeScript 7 + Cloudflare Workers; regras do copera (sem `any`/`as unknown`, Biome sem supressões, testes) |
| `reviewer` (só leitura) | — | pré-revisão consultiva; sem as ferramentas Edit/Write |

**Dois repositórios:** o Opus orquestra a partir do `gnative`, com `claude --model claude-opus-5-5 --add-dir ../gnative-server`. O `gnative-server` recebe o próprio `CLAUDE.md` e `.claude/` com as mesmas regras (Opus orquestra, Sonnet escreve código). O hook de guarda também trata `.ts`, `package.json` e as configs de build do servidor como código.

**Sessão atual × próximas:** os agentes de `.claude/agents/` e as variáveis de ambiente só valem em sessões novas. O hook já está ativo: foi validado ao vivo em 2026-10-10, quando negou uma escrita do Opus em `spikes/`.

**Regras gravadas em cada agente:**
- não fazer commit;
- não mexer em arquivos fora dos declarados na spec;
- sala limpa: nunca abrir recursos do pacote do Mimestream;
- nenhum dado pessoal;
- só contas Google de teste;
- relatório no formato fixo: resumo do diff, comandos executados (com o final da saída), desvios e dúvidas.

### 10.3 Ciclo de trabalho
1. **O Opus seleciona** linhas da matriz e escreve `docs/specs/<ID>.md`. A spec contém:
   - objetivo;
   - referência no baseline (capturas, AX, menus);
   - escopo e **arquivos sob responsabilidade**;
   - o que está fora do escopo;
   - contratos e interfaces;
   - critérios de aceite mensuráveis;
   - comandos de verificação;
   - riscos e incertezas.
2. **O Opus despacha** executores Sonnet em paralelo, numa única mensagem com várias chamadas `Agent`. Só para specs independentes, cada uma com seus próprios arquivos.
3. **O Sonnet implementa** e roda `cargo fmt --check`, `cargo clippy --workspace --all-targets -- -D warnings` e os testes da crate. Quando há UI, roda também `cargo xtask bundle` e, quando se aplica, a captura de fidelidade. Depois reporta.
4. **O Opus revisa:**
   - lê o diff e confere com a spec e os checklists;
   - **roda de novo**, ele mesmo, a verificação e o diff de fidelidade;
   - aceita, ou devolve um feedback preciso ao **mesmo** agente via `SendMessage`, preservando o contexto.
5. **O Opus registra:**
   - status e evidência na matriz;
   - uma regra nova em `docs/lessons.md` quando houver correção;
   - commits com `git commit -m "$(ccm)"` ao fim de cada portão aprovado (D-19); fora disso, só quando você mandar.
6. **No fim de cada fase,** o Opus roda o portão completo e apresenta o relatório: o que mudou, o que foi verificado e quais riscos ficam.

### 10.4 Paralelismo e isolamento (D-09)
- **Padrão recomendado:** mesma worktree, com arquivos disjuntos entre as specs. É compatível com a regra de não fazer commit sem ordem.
- **Por que não usar `isolation: worktree` por padrão:** a worktree isolada nasce do branch padrão, não do HEAD da sessão. Mudanças ainda não commitadas não aparecem lá, e trazer o resultado de volta exige commits ou patches.
- **Uso reservado:** spikes e experimentos, com a sua autorização para commits nesses branches.

### 10.5 Checklist de revisão objc2 (Opus)
- [ ] Todo `unsafe` tem um `// SAFETY:` correto. As assinaturas de `msg_send!` e `extern_methods!` foram conferidas no header do SDK.
- [ ] Objetos AppKit só na main thread (`MainThreadMarker`/`MainThreadOnly`). Nenhum `exec_sync` na main.
- [ ] Delegates mantidos por `Retained` no objeto dono; referências de volta como `Weak`; blocos capturam `Weak`; observers removidos.
- [ ] `autoreleasepool` nas chamadas Objective-C fora da main thread.
- [ ] Nenhum panic atravessa a FFI (`extern "C-unwind"` + `catch_unwind` nos callbacks).
- [ ] Teste de vazamento (Instruments Leaks/Allocations) nas telas alteradas; nenhum dado pessoal nos logs.

### 10.6 Riscos do processo com IA
- **Código objc2 inseguro escrito com confiança:** checklist, testes na main thread e Instruments.
- **Deriva de contexto entre muitos agentes:** specs e ADRs são a fonte da verdade; `lessons.md` guarda as lições.
- **Conflitos de edição:** cada agente trabalha num conjunto disjunto de arquivos.
- **Custo:** pela tabela pública da API, o Sonnet 5.5 custa metade do Opus 5.5 por token, o que favorece essa divisão. O custo real depende do plano contratado.

## 11. Riscos e limitações

| ID | Risco / limitação | Impacto | Mitigação | Como validar |
|---|---|---|---|---|
| R1 | **Jurídico:** Termos §2.3 (engenharia reversa, uso derivado, robôs), trade dress, marcas, App Store 4.1 | Alto | Sala limpa (§3), marca própria e uso pessoal/interno (D-01). O harness automatizado foi liberado por você, com o risco assumido (D-03). Parecer jurídico antes de qualquer distribuição | Diário de sala limpa |
| R2 | **Prazo e alvo móvel:** sem assinatura (D-13), o trial expira em 23/10 e depois não há como comparar com o app vivo; o Mimestream lança versões a cada 2–3 semanas | Alto | Baseline congelado na 1.10.8 e capturado por completo até 22/10 (capturas, dumps, vídeos, medições); atualização automática desligada; depois disso, comparação contra o baseline gravado | Checklist do baseline fechado até 22/10 |
| R3 | **objc2:** bindings faltando (26.1+/27), migração 0.7 com quebras, comportamento indefinido por assinatura errada, poucos precedentes de apps grandes | Alto | Bindings manuais centralizados; checagem de encodings em debug; spike S1; ADR de upgrade | Métricas do S1; testes de leak e ASan |
| R4 | **APIs só em Swift:** SwiftUI, App Intents, FoundationModels, extensão | Médio | Shim Swift mínimo (regra dos 20%) | S6; proporção de linhas Swift vs Rust |
| R5 | **Telas SwiftUI do Mimestream** (ex.: Preferências), difíceis de igualar em AppKit | Médio | Decisão por tela com evidência AX; ilhas SwiftUI via shim | Diff visual da tela |
| R6 | **Conteúdo web:** o CSS/JS do Mimestream é desconhecido e não pode ser copiado | Médio | Inferência por e-mails-sonda + diffs | Limiares V para conteúdo web |
| R7 | **Google:** escopos restritos (verificação + CASA para distribuir); tokens de 7 dias em "Testing"; limite de 100 usuários sem verificação; cotas novas (6.000 unidades/min por usuário); política de esquemas customizados; sem autorização incremental | Alto | Workspace "Internal" para uso interno; sync por janelas; escopos mínimos; D-01 | S4/S5; console do Google Cloud |
| R8 | **Recursos que dependem de servidor:** Private Push, deep links, appcast | Médio | `gnative-server` (§4.12) com polling de fallback; domínio próprio | Latência de notificação medida |
| R9 | **Lacunas da Gmail API:** snooze, mute, envio programado, categorias | Baixo | O Mimestream tem as mesmas lacunas; replicar o comportamento (local ou ausente) | Linhas da matriz |
| R10 | **Pixel sensível ao ambiente:** papel de parede e tingimento, cor de destaque, versão do macOS, escala, carimbo de SDK | Médio | Usuário dedicado, perfil de ambiente verificado, piso de ruído, A/B de SDK | S7/S8 |
| R11 | **Desempenho e memória:** processos WebContent, caixa com 100 mil mensagens, SQLite | Médio | Orçamentos; iframes numa view por conversa; LRU | Portão P |
| R12 | **Segurança:** HTML hostil, tokens, sandbox | Alto | JS desligado, CSP, regras de conteúdo, Keychain, sandbox, revisão de segurança | Testes com e-mails maliciosos; revisão na Fase 7 |
| R13 | **Processo com IA** (§10.6) | Médio | Specs, checklists, hooks, revisão do Opus | Taxa de devolução por spec |
| R14 | **Ferramentas:** o Xcode completo é obrigatório. Developer ID, notarização e provisioning (push, associated domains) exigem certificados, ainda não instalados nesta máquina | Médio | Assinatura ad-hoc até o P0-10; `cargo xtask bundle --identity` já aceita Developer ID | S7 ✅; P0-10 |
| R15 | **Permissões TCC** (Acessibilidade, Gravação de Tela) para o kit de fidelidade | Baixo | Conceder ao terminal ou harness no usuário dedicado | S8 |
| R16 | **Escala do esforço:** risco de nunca chegar a 100% | Alto | Portões, priorização pela matriz, exceções explícitas | Burn-down da matriz |
| R17 | **Operação do `gnative-server`:** disponibilidade, custo, segurança do endpoint Pub/Sub e do WebSocket (autenticação, abuso), conexões longas no host escolhido | Médio | Payload mínimo (só `hash(email)` e `historyId`); o app funciona sem servidor (polling); rate limit; monitoramento | S9; teste de 24 h; revisão de segurança na Fase 7 |
| R18 | **Verificação do Google com servidor:** um relay que recebe `{emailAddress, historyId}` pode contar como "transmitir dados de escopo restrito" | Médio | Não guardar nada além do hash; perguntar no processo de verificação (U-32) | Resposta do Google |

**Limitações já conhecidas:**
- Nome, ícone e infraestrutura nunca serão iguais.
- O equivalente ao Private Push depende do `gnative-server`, uma infraestrutura própria que precisa ser operada.
- A semelhança do conteúdo web depende de inferência.
- A paridade só vale no ambiente e no baseline fixados.

## 12. Incertezas e como validá-las

| ID | Incerteza | Como validar | Fase |
|---|---|---|---|
| U-01 | Quais telas do Mimestream são SwiftUI. **Parcial (2026-10-10):** Settings, banner do trial e corpo do compositor são `AXHostingView`; janela principal, sidebar, lista e toolbar são AppKit | Falta: popovers e blocos de perfil (Accessibility Inspector na conta de teste) | 0 |
| U-02 | O compositor é WKWebView (alta probabilidade: `ComposeBodyController.js`, `HTMLEditor` e a regressão do WebKit no macOS 15). **Parcial:** o corpo é uma `AXHostingView` sem filhos AX expostos, mesmo com foco | Accessibility Inspector com texto digitado, na conta de teste | 0 |
| U-03 | Ordem e seções da sidebar, layout da toolbar no Liquid Glass e acessórios de split view no macOS 27. **Parcial:** estado atual capturado [01, 03, 04, 12] | Falta: com perfis, rótulos, várias contas e modo claro | 0 |
| U-04 | Avatares: fontes (People API, iniciais) e onde aparecem | Observação com remetentes conhecidos e desconhecidos | 0 |
| U-05 | Campos de token: NSTokenField ou controle próprio (`TokenControls`) | Papel/subpapel AX e comportamento (arrastar, menu do token) | 0 |
| U-06 | Tipo de cliente OAuth e aceitação de esquema customizado em clientes novos | Criar clientes Desktop e iOS num projeto de teste do Google Cloud Console (S4) | 0 |
| U-07 | `ASWebAuthenticationSession` com redirect de loopback na sandbox | Spike S4 | 0 |
| U-08 | Efeito do carimbo de SDK (26 vs 27) na aparência. **Resolvida (S1):** idêntico ao piso de ruído no macOS 27 | — | — |
| U-09 | CSS exato da conversa (fontes, margens, citação) e algoritmo do modo escuro | E-mails-sonda + diffs iterativos | 2/6 |
| U-10 | Qual recurso do Mimestream usa FoundationModels (`SystemLanguageModel`) | Notas de versão + observação da UI | 0 |
| U-11 | Conteúdo e posição das abas Notifications e Profiles (1.10) e opções do badge. **Resolvida** para as abas [33, 34a, 34b] | Falta: opções do badge do Dock | 0 |
| U-12 | Atalho de expandir/recolher (⇧⌘Z vs ⇧⌘E). **Resolvida:** ⇧⌘E | — | — |
| U-13 | Existência de Unsubscribe/Block Sender (provavelmente ausentes). Indício: não aparecem nos menus nem no menu de contexto de e-mails de marketing | Confirmar com um e-mail que tenha List-Unsubscribe, na conta de teste | 0 |
| U-14 | Comportamento de abas e de janelas avulsas. **Parcial:** o menu Window traz os itens de abas do sistema, e a janela avulsa existe [05, 27] | Testar o agrupamento em abas | 0 |
| U-15 | Escopos pedidos pelo Mimestream (inclui `https://mail.google.com/`?) | Tela de consentimento ao adicionar a conta de teste | 0 |
| U-16 | Chaves de preferências e seus valores padrão | `defaults export … \| chaves` (só os nomes) | 0 |
| U-17 | Durações e curvas das animações | Gravação a 120 fps + ajuste de curva | 6 |
| U-18 | Se a automação da observação é permitida (Termos §2.3) | Parecer jurídico (D-03) | 0 |
| U-19 | Classe de cota do projeto Google (novo vs legado) | Console do Google Cloud → Quotas | 0 |
| U-20 | Se `calendar.events.owned` basta para RSVP, e se o RSVP via API notifica um organizador externo | OAuth Playground com organizador no Outlook | 5 |
| U-21 | Se `batchModify +TRASH` equivale a `messages.trash` | API Explorer na conta de teste | 3 |
| U-22 | Se `in:snoozed`, `is:muted` e `in:scheduled` funcionam na busca | API Explorer | 3 |
| U-23 | Se o Gmail preserva o Message-ID do cliente no envio | ✅ Respondida em 2026-10-11 (send_probe, test1): **não** — `drafts.send` reescreve o Message-ID (e também no rascunho); o cabeçalho `X-Gnative-Send-Id` é preservado. A conferência de envio ambíguo passou a usar o cabeçalho `X-Gnative-Send-Id` + `in:sent after:` com fallbacks (P4-02). Auto-envio gera uma só mensagem INBOX+SENT | 4 |
| U-24 | Uso de `aps-environment` no Mac e o evento ligado a `DOMConfetti.js` | Observação (sem abrir arquivos) | 0 |
| U-25 | Se Writing Tools `.complete` no WKWebView fica igual ao do Mimestream | Spike S3 | 0 |
| U-26 | Chave da configuração Liquid Glass Clear/Tinted | `defaults read -g` antes e depois | 0 |
| U-27 | Limiares visuais realistas (piso de ruído) | S8 | 0 |
| U-28 | Se forçar o Sonnet 5.5 nos subagentes funciona na prática. **Parcial (2026-10-10):** os 9 executores desta sessão relataram `claude-sonnet-5-5` (com `model: sonnet` explícito), e o hook de guarda funciona ao vivo. **Confirmado (2026-10-10, retomada):** um `executor-web` lançado sem `model` explícito numa sessão nova relatou `claude-sonnet-5-5` | Primeira tarefa da próxima sessão: lançar um `executor-*` e conferir o modelo | 0 |
| U-29 | Número real de níveis do Text Size (9 marcas observadas; a ajuda diz 7) | Contar arrastando o slider, na conta de teste | 0 |
| U-30 | Se os valores vistos em Settings são os padrões de fábrica (instalação recente, trial com 13 dias) | Conferir numa instalação limpa, no usuário de fidelidade | 0 |
| U-31 | O que o seletor "Environment" (Advanced) alterna e quais opções existem | Abrir o popup sem trocar o valor | 0 |
| U-32 | Se um relay que recebe só `{emailAddress, historyId}` conta como "transmitir dados de escopo restrito" na verificação do Google | Perguntar no processo de verificação OAuth | 7 |
| U-33 | Comportamento do WebSocket nos Durable Objects em produção: hibernação, ping/pong do edge, desconexão a cada deploy, custo real no plano Free | Spike S9 + teste de 24 h | 0 |
| U-34 | Se contas de teste novas ganham um trial novo do Mimestream (o que estenderia o prazo de 23/10) | Observar a aba Subscription ao adicionar as contas; não contar com isso | 0 |
| U-35 | Se o Workspace pasito.ai bloqueia apps OAuth não verificados com escopos restritos | Primeiro login com conta @pasito.ai; se bloquear, o admin marca o client ID como confiável | 0 |
| U-36 | Ícone em camadas (`.icon`, Liquid Glass) vs `.icns`. **Parcial (S7):** o `actool` compila `.icon` sem projeto Xcode, e o `.icns` atual não ganha moldura no macOS 27 | Desenhar a versão em camadas quando o design estabilizar | 1 |
| U-37 | Divergência entre o `emailAddress` do Pub/Sub e o `email` do ID token (alias, `googlemail.com`), quebrando o roteamento por hash | Testar no S9 com cada tipo de conta | 0 |
| U-38 | Rótulos e elementos do catálogo do baseline que só a primeira olhada confirma (índices das listas, papel das abas, botões de descarte) | Primeira rodada do runner na janela de captura (P0-12) | 0 |

## 13. Decisões (registradas em 2026-10-10)

| ID | Decisão | Escolha |
|---|---|---|
| D-01 | Uso | Pessoal/interno |
| D-02 | Nome, bundle id e ícone | `gnative`, `dev.christiancuri.gnative`, ícone próprio gerado no P0-03 |
| D-03 | Observação automatizada do Mimestream | Liberada (harness), com o risco dos Termos §2.3 assumido por você; só contas de teste e conta real desativada |
| D-04 | Pilha de UI | AppKit via objc2 + shim Swift mínimo (ADR-0001; o S1 validou a técnica) |
| D-05 | macOS mínimo | 26.0 |
| D-06 | Push | Servidor próprio, equivalente ao Private Push (ADR-0002) |
| D-07 | Contas de teste | Contas Gmail gratuitas + 1 usuário Workspace de teste |
| D-08 | Apple Developer Program | Já existe; certificados ainda não instalados nesta máquina (P0-10) |
| D-09 | Isolamento dos executores | Mesma worktree, com arquivos disjuntos |
| D-10 | Baseline | Congelado na 1.10.8 |
| D-11 | Idiomas | Só inglês (os outros 9 idiomas do Mimestream viram exceção aprovada) |
| D-12 | Aba "Subscription" | Trocada por uma aba própria de About/License |
| D-13 | Assinatura do Mimestream | Não assinar; baseline fechado até 22/10 (o trial expira em 23/10) |
| D-14 | Transporte do push | WebSocket puro, com um Durable Object por conta e hibernação |
| D-15 | Armazenamento do servidor | Nenhum no MVP |
| D-16 | Hospedagem do servidor | Cloudflare Workers + Durable Objects; GCP só para o Pub/Sub |
| D-17 | Stack do servidor | TypeScript 7, Hono, jose, zod, Biome e Vitest + `@cloudflare/vitest-plugin`; Fastify fica de fora |
| D-18 | App OAuth | Projeto GCP pessoal novo; cliente Desktop; consentimento External em produção, sem verificação; uso diário só com contas @pasito.ai |
| D-19 | Commits | Autorizados com `ccm` ao fim de cada portão aprovado |
| D-20 | Início | Fase 0 iniciada em 2026-10-10 |
| D-21 | Domínio | `*.workers.dev` no início; domínio próprio depois (deep links, appcast) |
| D-23 | `objc2-core-foundation` no `[workspace.dependencies]` | Sim, na Fase 1 (pedido do S1; decidido pelo Opus) |
| D-24 | Status de publicação do OAuth (projeto GCP `gnative`) | **In production, sem verificação** (2026-10-10). O Branding tem home page, privacidade e termos em `gnative.copera.ai`, domínio autorizado `copera.ai`, e não tem logo: o logo exige verificação. Login com a tela "unverified app"; o refresh token não expira; limite de 100 usuários em toda a vida do projeto. Não enviar para verificação: os escopos restritos do Gmail exigiriam CASA anual |
| D-22 | Onde guardar o baseline | Fora do git, em `~/gnative-baseline/1.10.8` (`BASELINE_OUT`); só o `index.json` (com hashes) vai para `docs/parity/`. Decidido pelo usuário em 2026-10-10 |
| D-25 | Escopo de contatos | `contacts.readonly` (sem escrita), decidido pelo usuário em 2026-10-10. O Mimestream pede `contacts` com escrita (J-005); a diferença fica como exceção de paridade EX-08 |
| D-26 | Prioridade: produto antes do baseline | Decidido pelo usuário em 2026-10-10: foco total em construir o app, olhando o Mimestream ao vivo quando preciso. A rodada formal do baseline (P0-12) deixa de bloquear o trabalho; o harness e a fumaça ficam prontos (P0-12b). Risco aceito: depois de 23/10 o Mimestream não abre mais (D-13) |
| D-27 | Imagens remotas até existir proteção de rastreamento | Decidido pelo Opus em 2026-10-11: o padrão do Mimestream carrega imagens remotas, mas o gnative ainda não tem o "Prevent tracking" funcionando. Até ele existir (P2-10), imagens remotas ficam bloqueadas por padrão, com o botão "Load Images" por conversa. Ao entregar o P2-10, volta ao padrão do Mimestream. **Encerrada em 2026-10-11:** P2-10 aceito; o app volta ao padrão do Mimestream com a proteção ligada |
| D-28 | Assinaturas locais | Decidido pelo Opus em 2026-10-11: seguir o Mimestream, que usa assinaturas locais ("Mimestream Signatures", com +/−) e não as do Gmail (`sendAs.signature`). O `sendAs` continua definindo os remetentes. As do Gmail podem ser importadas depois, se o usuário quiser |
| D-29 | Ideias do GotEmail | Decidido pelo usuário em 2026-10-14: trazer as funcionalidades do GotEmail (Mac) ao gnative, conforme `docs/plans/gotemail-parity.md`. Fases A, B e C agora (P8-01 a P8-05); rastreamento de aberturas fora; IMAP genérico fora; Outlook e Microsoft 365 via Microsoft Graph só depois do DMG de teste, com o app registrado num tenant Entra pessoal. IA por BYOK e pelo agent SDK do usuário (claude, codex). Sala limpa: só ideias, sem assets nem textos |
| D-30 | Sem App Sandbox | Decidido pelo Opus em 2026-10-15: o app é pessoal e sai por DMG, fora da App Store, e o sandbox impede a IA pelo CLI do usuário (claude e codex), pedida no D-29. Os dados migram do container para `~/Library/Application Support/gnative`. O hardened runtime fica. Os filhos de CLI continuam sem ferramentas e num diretório vazio |
| D-31 | Visual no estilo do GotEmail | Decidido pelo usuário em 2026-10-15: Settings no estilo dos Ajustes do Sistema (janela maior), Draft with AI global e inline no compositor, busca no topo da lista, logos e fotos de remetente, conversa com linhas compactas. Visão geral em docs/specs/P9-00-ui-refresh-overview.md. Sala limpa: ideias e layout, sem textos nem assets. As capturas do usuário não entram no repositório (dados pessoais) |

**Decisão (fechada em 2026-10-10: fora do git, só o `index.json` versionado; ver a tabela acima)**

**D-22 — Onde guardar o baseline gravado.** A rodada completa passa de 100 MB (PNGs + vídeos). Recomendo a opção B até o G0.

| Opção | Como funciona |
|---|---|
| A | Git LFS (não está instalado nesta máquina) |
| B | Baseline fora do git, versionando só o `index.json` com os sha256 |
| C | Commitar só os PNGs e deixar os vídeos fora |

## 14. Andamento e próximos passos
- **Fase 0 iniciada em 2026-10-10** (D-20). O status de cada tarefa está no quadro do §8.
- **Caminho crítico:** as suas ações P0-07 e P0-08 (`docs/setup/checklist.md`) → popular as contas de teste (P0-11) → rodada do baseline (P0-12), até 22/10.
- **Em paralelo, sem depender de você:** spikes S2 (visualizador WKWebView), S3 (compositor) e S6 (shim Swift).
- **Depois das credenciais:** S4 (OAuth), S5 (sync) e S9 (push ponta a ponta, com deploy no `*.workers.dev`).
- **Próxima sessão:** abrir com `claude --model claude-opus-5-5 --add-dir ../gnative-server`, para carregar os agentes `executor-*` e as variáveis de modelo. O hook já está ativo, e nesta sessão os subagentes `general-purpose` não conseguem mais editar código.
- **Commits:** autorizados ao fim do portão G0 (D-19).

## 15. Referências visuais (capturas do Mimestream 1.10.8)

Todas as capturas estão em `screenshots/`; no texto, `[NN]` remete a `screenshots/NN-*.png`.

**Como foram feitas** (2026-10-10, com a sua autorização; na Fase 0, viram a primeira entrada do diário de sala limpa):
- **Ambiente:** Mimestream 1.10.8 no macOS 27.0, modo escuro, cor de destaque Multicolor, tela de 1800×1169 pt @2x.
- **Conta:** a sua conta real (uma conta Google, trial com 13 dias). Só foram abertos e-mails da PostHog; a lista foi filtrada com `from:posthog.com`.
- **Método:** navegação por Acessibilidade (menus, abas, toolbar) e eventos de teclado; captura de janela com `screencapture -l` (PNG @2x).
- **Tarjas:** automáticas por OCR (Vision) sobre e-mails que não sejam da PostHog, nome e telefone, mais tarjas manuais nos tokens de rastreamento da barra de status. A varredura final por OCR não encontrou resíduos, e uma segunda, com o `gn-fidelity sweep` (OCR em duas passagens), também deu 0 achados.
- **Limpeza:** as capturas brutas foram apagadas.
- **Estado devolvido ao app:** busca limpa, fundo escuro, painel de leitura visível, filtro desligado.
- **Efeito colateral:** os dois e-mails da PostHog abertos ficaram marcados como lidos (Mark Messages Read: Immediately).
- **Não é o baseline formal:** só modo escuro, dados reais, uma conta e nenhum perfil. O baseline pixel a pixel (§9) continua sendo feito com contas de teste no usuário macOS dedicado.

| Arquivo | O que mostra | Usado em |
|---|---|---|
| `01-main-window-search-dark.png` | Janela principal: sidebar, lista (busca com barra de escopo), conversa, toolbar Liquid Glass e banner do trial | §4.4, §4.5, §7 |
| `02-main-window-light-message-background.png` | "Show with Light Background" (⌃⌘L): a conversa com o design original do e-mail. Comparada com a 01, mostra a reformatação escura | §4.5, U-09 |
| `03-main-window-viewing-pane-hidden.png` | Layout em 2 colunas (⌃⌘V) e a toolbar compacta | §4.4 |
| `04-sidebar-categories-expanded.png` | Sidebar com Categories expandido (Promotions, Social, Updates, Forums) | §7 |
| `05-standalone-message-window.png` | Janela de mensagem avulsa (640×480), com toolbar própria e barra de status de links | §4.4, §7 |
| `06-composer-new-message.png` | Compositor vazio (800×584): toolbar Aa/emoji/anexo/imagem/template/Send e banner "Connect Google Contacts" | §4.5, Fase 4 |
| `07-context-menu-message-row.png` | Menu de contexto de uma linha da lista | §7 |
| `08-context-menu-sidebar-mailbox.png` | Menu de contexto de uma caixa em Favorites | §7 |
| `09-popover-labels.png` | Popover "Assign labels to …" (⌘L) | §7 |
| `10-popover-move.png` | Popover "Move …" (⇧⌘M), com busca e a seção Mailboxes | §7 |
| `11-go-to-folder-panel.png` | Painel flutuante "Go to Folder…" (⇧⌘O) | §7 |
| `12-customize-toolbar-sheet.png` | Folha Customize Toolbar: todos os itens e o conjunto padrão | §4.4 |
| `13-about-window.png` | Janela About (marca do Mimestream; só referência de layout, nunca copiar) | §3 |
| `20-menu-mimestream.png` … `28-menu-help.png` | Os 9 menus da barra: Mimestream, File, Edit, Format, View, Go, Message, Window, Help | §4.4, §7, §9 (M) |
| `menus-structure.txt` | Estrutura completa dos menus em texto: títulos, atalhos, submenus e estados | §7, §9 (M) |
| `30-settings-general.png` … `41-settings-advanced.png` | As 12 abas de Settings, mais as subabas `32b`/`32c` (Accounts) e `34b` (Profiles) | §7, Fase 5 |

**O que as capturas acrescentam ou corrigem no inventário:**
- **Atalhos:** no conjunto Default, alguns diferem da ajuda (Send Again ⌘↩, Report Spam ⌃⌘⌫). Expandir mensagens é ⇧⌘E.
- **Advanced:** o Private Push não aparece mais em Labs (é padrão no macOS 26+), e há um seletor "Environment".
- **Menus:** o submenu Substitutions do Edit tem itens próprios (Smart Lists, Markdown, Emoji Replacement, Mentions) ao lado dos do sistema. O File traz "Import from iPhone or iPad" (Continuity Camera).
- **Lista e conversa:** linha selecionada em azul de destaque com cantos arredondados; chip "Inbox" contornado; avatar do remetente em círculo com inicial, colorido por remetente. Sem foto, porque o Google Contacts está desligado.
- **Toolbar:** cápsulas Liquid Glass agrupando as ações. Compose e Filter são botões circulares alinhados às bordas das colunas.
