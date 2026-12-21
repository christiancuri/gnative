# Migração 100% Rust → Swift

> Decisão do usuário em 2026-12-20: reescrever o gnative inteiro em Swift, no mesmo padrão dos outros apps dele. Não há convivência nem ponte com Rust. O app Rust fica congelado como referência e só é aposentado quando o Swift atingir a paridade (§6).

## 1. Objetivo e escopo
- Um app nativo Swift com as funcionalidades do app Rust aceitas até P9, com o layout novo que o usuário está redesenhando.
- Ele lê os mesmos dados, tokens e preferências, então quem instala o Swift por cima do Rust não precisa logar de novo.
- **Fora da v1 (o mesmo diferido de hoje):** Outlook/Graph, IMAP, rastreamento de aberturas, Calendar RSVP, share extension, AppleScript e editor de atalhos personalizados.
- **Entra na v1:** Sparkle ou o auto-update do padrão dos outros apps, que hoje não existe.

## 2. Decisões de stack (propostas; o usuário confirma em §9)
| Tema | Escolha | Motivo |
|---|---|---|
| Linguagem/UI | Swift 6 (concorrência estrita), SwiftUI com AppKit onde o SwiftUI não basta (lista grande, sidebar outline, toolbar, token field) | Padrão dos outros apps |
| Projeto | XcodeGen (`project.yml`) + Makefile + pacotes SwiftPM locais em `Packages/` | Skill `macos-native-app` |
| Banco | GRDB.swift sobre SQLite (WAL, FTS5) | Lê o `mail.sqlite` atual sem conversão; tem migrações e observação |
| Rede | URLSession async/await; WebSocket com `URLSessionWebSocketTask` | Sem dependência externa |
| OAuth | PKCE + loopback 127.0.0.1 (Network.framework) | O mesmo fluxo e o mesmo cliente de hoje |
| Keychain | Security.framework, com os mesmos serviços e contas | Tokens continuam válidos |
| MIME | Parser e montador próprios em Swift, portados de gn-mime/gn-compose com os mesmos testes | Não há lib Swift madura e o Rust já tem os casos |
| Web | WKWebView reaproveitando `web/thread` e `web/composer` como estão | 4k LOC prontos e testados |
| Testes | Swift Testing; fixtures copiadas dos testes Rust | Prova de equivalência |
| Distribuição | Developer ID, notarytool com o perfil `apple-notary`, DMG, auto-update | Igual aos outros apps |

## 3. Contratos que não podem mudar
> **Atualização de 2026-12-20:** não haverá migração de instalação antiga. O app Swift roda num Mac novo e é o único cliente. Por isso o banco e as preferências podem ter **esquema novo, desenhado do zero** em GRDB; o esquema do Rust é só referência. Continuam valendo: bundle id, serviços do Keychain, protocolo de push, scheme `x-gn` e a ponte JS dos assets web. O `legacy/` será apagado depois da paridade.

- **Identidade:** bundle id `dev.christiancuri.gnative`, nome `gnative`, macOS 26+, sem sandbox (D-30), hardened runtime.
- **Keychain:** serviço `dev.christiancuri.gnative` (conta = e-mail normalizado; JSON `{version:1, refresh_token, scopes}`) e serviço `dev.christiancuri.gnative.ai` (chaves BYOK).
  - A troca de assinatura muda a ACL dos itens: na primeira leitura o macOS pede permissão uma vez. Aceitável; documentar.
- **Dados:** `~/Library/Application Support/gnative/mail.sqlite` e o cache de blobs.
  - O GRDB continua do `PRAGMA user_version = 13`; migrações novas começam em 14.
  - O esquema atual vira o ponto de partida, sem redesenho na v1.
- **Preferências:** NSUserDefaults `gn.pref.*` em JSON, decodificadas com valores padrão tolerantes.
- **OAuth:** o mesmo cliente Desktop do projeto GCP `gnative` e os mesmos escopos. A config vem do bundle, embutida no build fora do git.
- **Push:** protocolo v1 de `gnative-server/docs/protocol.md`, sem mudança no servidor.
- **URL schemes:** `mailto`; o scheme interno `x-gn://app/...` e as mensagens da ponte JS (`gn`) idênticas, para os assets web rodarem sem alteração.

## 4. Arquitetura (mapa crate → módulo Swift)
| Módulo Swift (`Packages/`) | Vem de | Conteúdo |
|---|---|---|
| GNCore | gn-core | Modelos, reducer/estado, comandos, preferências, login code, unsubscribe |
| GNStore | gn-store | GRDB, migrações, FTS, blobs, outbox, journal de operações |
| GNGmail | gn-gmail | REST Gmail/People, batch, governor de cota, retry |
| GNAuth | gn-auth | PKCE, loopback, Keychain |
| GNMime | gn-mime + parte de gn-compose | Parse, montagem, ICS |
| GNSync | gn-sync | Um `actor` por conta: sync inicial/incremental, flusher, envio, snooze, agendados |
| GNSearch | gn-search | Operadores, FTS local + remoto |
| GNPush | gn-push | WebSocket do relay, backoff |
| GNAI | gn-ai | Provedores BYOK, CLI claude/codex, SSE |
| GNAvatar | gn-avatar | Avatares/BIMI/favicon |
| GNWeb | gn-web | WKWebView da conversa e do compositor, scheme handler, CSP, bloqueio de rastreadores |
| App (alvo) | gn-app, gn-ui, gn-notify, gn-platform, shim | Janela, sidebar, lista, Settings, menus, atalhos, notificações, menu bar, HUD, Focus Filter |

**Regras de projeto:**
- Estado da UI por `@Observable`, isolado na `@MainActor`.
- O sync roda em actors, sem tocar na UI.
- **Seleção por id estável (`accountId` + caixa).** Notificações levam `accountId`, `threadId` e caixa no `userInfo`; o clique abre exatamente aquela conta e aquela caixa. Um evento de outra conta nunca altera a seleção. É a correção, por desenho, do bug P10-01 e do `select_first_item` da sidebar.

## 5. Ordem de construção (tudo entra na mesma v1; a ordem só reduz risco)
1. **M0 Fundação:** projeto XcodeGen, módulos vazios, CI local (`make test`, swiftlint/swift-format), assinatura Developer ID e notarização do primeiro build vazio.
2. **M1 Dados:**
   - GNStore abrindo o banco atual (teste contra uma cópia de um banco de contas de teste);
   - GNAuth lendo os tokens atuais;
   - GNGmail e GNMime com os testes portados.
3. **M2 Sync:** GNSync e GNPush; sync real nas 2 contas de teste; o push chega pelo relay.
4. **M3 Leitura:** janela, sidebar, lista, conversa (GNWeb + `web/thread`), busca, ações (arquivar, lixo, ler, estrela, rótulos, ⌘Z).
5. **M4 Escrita:** compositor (`web/composer`), rascunhos, envio, undo send, agendados, anexos, assinaturas, templates, contatos.
6. **M5 Resto:**
   - snooze, filtros, férias, pins, códigos/HUD, unsubscribe;
   - notificações, badge, menu bar;
   - IA, mailto/leitor padrão, Focus Filter, todos os painéis de Settings, atalhos (3 conjuntos), menus.
7. **M6 Layout novo:** aplicar o redesign do usuário. Ele pode entrar já no M3 se chegar antes; as telas são feitas direto no layout novo, sem copiar o atual.
8. **M7 Paridade e corte:** checklist §6, uso real em paralelo e troca do app instalado.

## 6. Critério de "pronto" (substitui o app Rust)
- Matriz de paridade (`docs/parity/swift-matrix.md`, gerada do inventário) com todas as linhas da v1 marcadas, cada uma com evidência.
- Os testes de domínio portados passam: MIME, busca, sync com fakes e store.
- Instalado por cima do Rust: abre sem novo login, mostra as caixas já sincronizadas e mantém as preferências.
- Cenário das duas contas: e-mail novo na conta B com a conta A aberta → só notificação e contador; o clique leva à conta B e à conversa.
- DMG Developer ID notarizado e grampeado; `spctl` accepted; auto-update testado de uma versão para a seguinte.
- O usuário usa por alguns dias nas contas reais e aprova.

## 7. Verificação por etapa
- `make test` (Swift Testing) e build Release sem warnings em cada entrega.
- Sync e push contra as 2 contas de teste (allowlist `~/.config/gnative/test-accounts.toml`), nunca contra contas reais em teste automatizado.
- Capturas das telas novas com contas de teste, em claro e escuro.

## 8. Riscos
- **Tamanho:** são ~140k LOC de Rust. O domínio (MIME, sync, store) é a parte longa; portar os testes junto é o que garante a equivalência.
- **Lista grande no SwiftUI:** usar NSTableView/NSOutlineView via representable onde a performance pedir.
- **ACL do Keychain** com a nova assinatura: um pedido de acesso por item na primeira abertura.
- **Esquema do banco:** qualquer diferença de leitura corrompe dados. Abrir só cópias até o M7; o app Swift faz backup do `mail.sqlite` antes da primeira migração.
- **Custo de agentes:** máximo de 2–3 executores por vez (lição 21/22); levas grandes só com confirmação.

## 9. Decisões do usuário (2026-12-20)
1. O Rust vai para `legacy/` neste mesmo repositório, e o app Swift nasce na raiz.
2. O projeto segue o mesmo padrão do UltraShot (`~/workspace/personal/screenshot`):
   - XcodeGen, Makefile e `Packages/`;
   - `scripts/release.sh`, com Developer ID gerenciado pelo Xcode (`-allowProvisioningUpdates`), o mesmo team id (`.team-id`, fora do git) e o perfil `apple-notary`.
3. Atualização por Sparkle 2 via GitHub Releases (o repositório GitHub ainda precisa ser definido).
4. O CLAUDE.md foi atualizado para Swift.
5. UI: segue o handoff de design (`~/workspace/design/gnative/HANDOFF.md`). As decisões do §7 dele estão pendentes com o usuário.
6. GRDB: proposto, ainda sem confirmação explícita.
