# SW-31 — Janela principal: barra de contas, sidebar, cabeçalho e lista
- **Executor:** executor-swift-ui · **Fase:** M3 · **Depende de:** SW-30 · **Bloqueia:** SW-33

## Objetivo
A janela principal no design novo, funcionando com **dados fictícios** a partir de um protocolo de fonte de dados. A ligação com o GNStore e o GNSync fica para a SW-33.

## Contexto
- `~/workspace/design/gnative/HANDOFF.md` §3, §4 e §7; `HANDOFF-2.md` §4 (Search Results, Empty Inbox/States e Overlays: Thread Row Menu, Sidebar Label Menu, Account Menu); `HANDOFF-3.md` §2.1, §2.2, §2.4 e §2.8.
- Capturas: `exports/01-unified-inbox.png`, `02-nodo-inbox.png`, `31-search-results.png`, `32-empty-inbox.png`, `34-states.png`, `50-overlays.png`, `60-long-conversation.png` (toast), `61-offline.png`, `64-rows-and-messages.png` e `65-rail-states.png`, mais as claras.
- `docs/design/ui-decisions.md`: itens 1, 3, 5, 6, 7, 8, 11 e 13 do HANDOFF-2/3, e itens 1 e 3 do primeiro handoff.
- Referência de comportamento: `legacy/crates/gn-ui/src/main_window/` e `legacy/crates/gn-app/src/` (sidebar, lista, estados vazios, status).

## Arquivos sob responsabilidade
`GNative/MainWindow/**` (alvo do app) e `Packages/GNativeKit/Sources/GNCore/UI/**` (protocolos da fonte de dados e modelos de apresentação `Sendable`), com testes em `Tests/GNCoreTests/UI/`. Também `GNative/Fixtures/**` (dados fictícios: Lia Duarte, Nodo, Atelier, endereços `.example`). Não edite GNDesign: se faltar componente, reporte.

## Requisitos
1. **Colunas:** barra de contas de 76, sidebar de 216, lista de 440 (redimensionável, com mínimo) e leitor no resto. Cabeçalhos de 52 px. As superfícies usam os tokens.
2. **Barra de contas:**
   - "todas as contas" (só com mais de uma conta), as contas, o `+` no fim da área que rola, e Draft with AI e Settings presos no pé;
   - esmaecido de 28 px nos cortes, contador, login expirado, sincronizando e offline (componentes do GNDesign);
   - cartão de hover depois de 400 ms, arrastar para reordenar e menu de contexto da conta;
   - atalhos ⌃1…⌃9 e ⌃0.
3. **Sidebar:**
   - Compose (36 px) no topo;
   - caixas do sistema, com contagem por conta na cor de cada uma em Inbox e Drafts no modo "todas";
   - labels da conta (aninhadas e coloridas) e favoritos;
   - menu de contexto das labels;
   - status no pé (sincronizado, "Syncing N of M" com barra, "Offline, last synced HH:MM" e erro com Retry).
4. **Cabeçalho da lista:** título com contagem, marcar tudo como lido, filtro (Unread, Starred, Important) e refresh, que vira spinner. Busca de 34 px; ao buscar, o escopo `Search: Inbox | All Mail`, "Narrow it down", o título `Search for “termo”` e o termo destacado.
5. **Lista em `NSTableView`** (via representable, por performance), com linha de 60 px e os 10 estados do HANDOFF-3 §2.2:
   - anel de conta no avatar;
   - seleção com cartão `bg-raised` e banho de 16% da cor da conta;
   - hover com as 4 ações rápidas (a primeira segue o Right Edge Swipe);
   - check no lugar do avatar na seleção múltipla (⌘-clique, ⇧-clique);
   - pino, estrela e pílula de código;
   - adiada, agendada e rascunho;
   - títulos de grupo de 28 px;
   - menu de contexto da linha;
   - swipes.
6. **Estados:** lista vazia (com os botões), sem resultados, carregando (esqueleto), "No Message Selected" no leitor, cartão de offline e de login expirado no topo da lista.
7. **Toast host:** um toast por vez no pé da coluna da lista, com as variantes do HANDOFF-3 §2.1. A API recebe ação, texto, conta e desfazer.
8. **Modelo de seleção** (`@Observable`, na `@MainActor`): escopo (todas ou uma conta), caixa e threads selecionadas, tudo por id estável. Uma atualização da fonte de dados que só traz mudanças de outra conta não altera a seleção nem a lista visível. Isso tem teste unitário no GNCore/UI.
9. **Leitor:** placeholder (a SW-32 entrega a conversa). Só o estado vazio e a toolbar do design (Archive, Snooze, Move, Label, Trash, Star, `⋯`, anterior/próxima), com os itens do `⋯` de `ui-decisions.md` item 2. A toolbar é nativa do macOS 26.
10. **Popovers** de Label, Move e Snooze e o sheet Snooze Until, no estilo de overlays, ligados à toolbar com dados fictícios.
11. **Capturas** de Unified, Nodo, Search, Empty, Offline e rail com muitas contas, em claro e escuro, em `docs/evidence/SW-31/`.

## Critérios de aceite
- `make lint && make test && make build` verde.
- As capturas batem visualmente com os PNGs de referência (medidas do §4 do HANDOFF).
- O teste de isolamento de seleção passa.

## Verificação
`make lint && make test && make build`, e as capturas em `docs/evidence/SW-31/`.
