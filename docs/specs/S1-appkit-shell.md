# S1 — Spike: a janela principal em AppKit via objc2
- **Executor:** executor-appkit (Claude Sonnet 5.5)
- **Fase / portão:** Fase 0 / G0
- **Depende de:** P0-01 · **Bloqueia:** validação técnica da ADR-0001

## Objetivo
Provar que conseguimos montar em Rust/objc2 a janela principal no layout do Mimestream, com fidelidade e desempenho, e medir quanto custa: split view de 3 colunas, toolbar com Liquid Glass, sidebar source list e lista virtualizada.

## Contexto e referências
- PLAN §4.3, §4.4 e §10.5; ADR-0001.
- Capturas `screenshots/01-main-window-search-dark.png`, `03-main-window-viewing-pane-hidden.png`, `12-customize-toolbar-sheet.png`; `screenshots/menus-structure.txt`.
- objc2 0.6.5 e crates `objc2-*` 0.3.2 (declaradas no `[workspace.dependencies]`). macOS mínimo 26; o host é o 27.
- `tools/fidelity` (`gn-fidelity capture`) serve para capturar a janela do spike.

## Arquivos sob responsabilidade
`spikes/s1-appkit-shell/**`: crate bin `s1-appkit-shell`, que já entra no workspace pelo glob `spikes/*`. O `Cargo.lock` é compartilhado: deixe o cargo atualizá-lo e nunca edite à mão.

## Fora de escopo
Os crates `gn-*`, `xtask`, `resources/`, dados reais e rede.

## Requisitos
1. **Aplicação:** NSApplication com AppDelegate (`define_class!`) e um menu mínimo montado em código: menu do app com Quit, File, Edit, View, Window.
2. **Janela:** 1800×1065 pt (o tamanho da captura [01]), com `FullSizeContentView` e toolbar unificada. Um `NSSplitViewController` com três itens:
   - **sidebar** (`sidebarWithViewController`): `NSOutlineView` source list com as seções "Favorites" (Inbox, Starred, Drafts, Sent, All Mail, Spam, Trash) e "Workspace" (Important, Categories). Ícones de SF Symbols coloridos, como em [01]; largura de ~176 pt.
   - **lista** (`contentListWithViewController`): `NSTableView` de uma coluna (~302 pt) com **100.000** linhas fictícias. Row view própria, com remetente em negrito, data à direita, assunto, trecho e o chip "Inbox" contornado. Seleção azul arredondada.
   - **detalhe:** um placeholder simples.
3. **Toolbar** (`NSToolbarDelegate`), na ordem de [01]:
   - Compose alinhado à sidebar (com tracking separator);
   - título da lista + botão Filter alinhado à lista;
   - grupo Archive/Trash/Unread/Move/Labels;
   - grupo Reply/Reply All/Forward;
   - espaço flexível;
   - `NSSearchToolbarItem` com o placeholder "Search for messages".
   A toolbar é personalizável.
4. **Dados:** fictícios e gerados localmente, sem rede.
5. **Medições:**
   - tempo até a janela aparecer;
   - tempo de quadro (média e p95) rolando as 100 mil linhas de forma programática e contínua, com `NSView.displayLink` (macOS 14+);
   - `footprint` depois da rolagem.
6. **Qualidade:** checklist objc2 do PLAN §10.5 aplicado (`// SAFETY:` em todo `unsafe`, delegates retidos, nada de `exec_sync`). Se faltar binding de alguma API do macOS 26 (ex.: acessórios de split view), declare à mão com `extern_class!`/`extern_methods!` e reporte.
7. **Evidência:** captura da janela em `spikes/s1-appkit-shell/evidence/` (só dados fictícios) e uma comparação lado a lado com [01] no relatório: o que bate e o que difere.

## Critérios de aceite
- `cargo run -p s1-appkit-shell --release` abre a janela com a estrutura descrita.
- O relatório traz as métricas: abertura (ms), tempo de quadro médio e p95, footprint.
- O relatório traz a produtividade: linhas de código, tempo aproximado, dores com o objc2 e recomendações para o `gn-ui-kit`.
- `cargo xtask ci` passa. Durante o trabalho, use `-p s1-appkit-shell`. Se o `ci` completo falhar por causa de outro crate em andamento, reporte em vez de mexer.

## Verificação (comandos)
- `cargo clippy -p s1-appkit-shell --all-targets -- -D warnings && cargo test -p s1-appkit-shell`
- `cargo run -p s1-appkit-shell --release` (com captura e métricas)
- `cargo xtask ci`

## Riscos e incertezas
APIs do macOS 26/27 podem faltar nas bindings 0.3.2. O carimbo de SDK 27 pode mudar a aparência (U-08); registre o `LC_BUILD_VERSION` do binário.
