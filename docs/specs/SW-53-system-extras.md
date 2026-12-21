# SW-53 — Onboarding, menus, menu bar, HUD de código, mailto e Focus Filter
- **Executor:** executor-swift-ui · **Fase:** M5 · **Depende de:** SW-33a, SW-15, SW-30 · **Bloqueia:** SW-60

## Objetivo
O que falta da integração com o sistema e da primeira execução:
- onboarding de 6 passos;
- barra de menus do app completa, com os atalhos dos 3 conjuntos;
- item na barra de menus do macOS com o menu;
- HUD de código;
- leitor de e-mail padrão (mailto);
- Focus Filter.

## Contexto
- Design:
  - `~/workspace/design/gnative/HANDOFF-2.md`: Onboarding (`40`–`45`) e Overlays (Account Menu, Go to Folder, Remove Account);
  - `HANDOFF-3.md` §2.6: Menu bar e HUD (`67-menu-bar-hud.png`).
- Decisões em `docs/design/ui-decisions.md`: não lidas por conta no menu da barra; ⌃1…⌃9; sem Customize Toolbar.
- Referências do legado:
  - `legacy/crates/gn-ui/src/menu/spec.rs` (os 9 menus) e `legacy/crates/gn-app/src/settings/menubar.rs`;
  - `extras.rs` (HUD, "Sent late"), `onboarding.rs` e a parte de mailto e "Make default";
  - `legacy/shim/swift/.../FocusFilter.swift`.
- `ShortcutTable` (SW-15, `GNCore/Preferences/Shortcuts.swift`).

## Arquivos sob responsabilidade
- `GNative/Onboarding/**`, `GNative/Menus/**`, `GNative/MenuBarExtra/**`, `GNative/CodeHUD/**`, `GNative/System/**` (mailto, leitor padrão, Focus Filter).
- **No `GNative/GNativeApp.swift`:** só as linhas que registram as cenas e os comandos. Outro executor (SW-33b) edita esse arquivo, então releia antes de cada edição.
- Em `project.yml`, só o que o Focus Filter (App Intents) exigir. Reporte.

## Requisitos
1. **Onboarding** (680×460, com a lista de passos à esquerda):
   - os passos são Welcome, Google account (com o estado "Waiting for browser…"), Notifications (pede permissão), Default mail app ("Make gnative Default") e Ready;
   - aparece na primeira execução e quando não há contas;
   - textos do app e carretel em destaque, como no design;
   - **a primeira conta recebe uma cor ao acaso** (decisão do usuário, que prevalece sobre "primeira cor" do HANDOFF-2).
2. **Barra de menus do app:** os 9 menus do legado (gnative, File, Edit, Format, View, Go, Message, Window, Help), já sem Customize Toolbar.
   - Os itens e atalhos vêm do `ShortcutTable` do conjunto escolhido, e trocar o conjunto atualiza os menus.
   - Também: ⌃1…⌃9 e ⌃0 trocam a conta; "Go to Folder…" com o painel do HANDOFF-2.
3. **Atalhos de tecla única do conjunto Gmail** (`c r a f e # j k s u /`) e acordes `g`+…: funcionam na lista e no leitor quando o foco não está num campo de texto.
4. **Item na barra de menus do macOS:**
   - marca e contagem; aparece com "Hide Dock icon" ou "Show unread count in menu bar";
   - o menu tem: total de não lidas, não lidas por conta (ponto colorido), códigos dos últimos 15 minutos (clicar copia), New Message, Check for Mail, Open gnative, Settings… e Quit;
   - textos do app.
5. **HUD de código:** cartão de 360 px no canto superior direito, raio 14.
   - Mostra o anel da conta com o logo do remetente, "Sender, to Conta", o código em mono 22 e Copy Code. Variantes: link (Open Link) e "Sent late".
   - Aparece sobre outros apps, sem roubar o foco, e some sozinho.
   - Limpa o clipboard depois, se a preferência estiver ligada.
6. **mailto e leitor padrão:**
   - `mailto:` abre o compositor já preenchido;
   - "Make gnative Default" via `NSWorkspace.setDefaultApplication` (ou API atual do macOS 26), com o estado atual exibido em Settings › General e no onboarding.
7. **Focus Filter:** porte do `FocusFilter.swift` (App Intents), que filtra as contas visíveis e as notificações por modo de foco.
8. **Dock:** ocultar o ícone (`LSUIElement` dinâmico via ativação), como no legado.
9. **Testes:**
   - a ordem dos passos do onboarding (view model);
   - o mapeamento do `ShortcutTable` para os menus, sem colisão;
   - o parse de mailto (to, cc, subject, body);
   - o texto do menu da barra (tetos "50+").
10. **Capturas** em claro e escuro em `docs/evidence/SW-53/`: os 6 passos do onboarding, o menu da barra de menus e o HUD.

## Critérios de aceite
- `make lint && make test && make build` verde.
- As capturas devem bater com `40`–`45` e `67`.

## Verificação
`make lint && make test && make build`, mais as capturas.
