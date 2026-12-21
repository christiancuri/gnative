# SW-30 — GNDesign: tokens, cor por conta e componentes
- **Executor:** executor-swift-ui · **Fase:** M1 · **Depende de:** SW-01 · **Bloqueia:** SW-31, SW-32, SW-40, SW-50

## Objetivo
O design system do app em SwiftUI (com ponte para AppKit quando preciso): tokens claro e escuro, tipografia, paleta de cores por conta e os componentes-base. Inclui uma tela de catálogo que reproduz o frame `Kit · Tokens and States`.

## Contexto
- `~/workspace/design/gnative/HANDOFF.md` §3–§5 e §8, `HANDOFF-2.md` §4 (Overlays) e `HANDOFF-3.md` §2.4 e §2.5.
- Capturas: `~/workspace/design/gnative/exports/20-kit-tokens-states.png`, `65-rail-states.png` e `63-settings-account-colour.png`, mais os pares em `exports/light/`. Frames no `.pen`, pelo MCP do Pencil se disponível: `jfTLT`, `jvtlX` e `n3Lbm`.
- `docs/design/ui-decisions.md`, itens 7, 8 e 12: SF Pro e SF Mono no lugar de Geist; superfícies opacas com tokens; componentes nativos para menus, popovers, sheets e campos.

## Arquivos sob responsabilidade
`Packages/GNativeKit/Sources/GNDesign/**`, `Tests/GNDesignTests/**` e, no app, `GNative/Debug/KitCatalogView.swift` (aberto pelo menu Debug, só em build Debug).

## Requisitos
1. **Tokens:** os do HANDOFF §5, nas duas aparências, expostos como `Color` dinâmico (resolvido pela aparência) e `NSColor`. Também a escala de tipografia do §5 em SF Pro e SF Mono, raios, espaçamentos e as duas sombras de overlay.
2. **Paleta de contas:** as 16 cores do HANDOFF-3 §2.5 (nome, escuro, claro).
   - Teste de contraste: a variante clara sobre `bg-surface` claro e a escura sobre `bg-surface` escuro precisam de ≥ 3:1, e o texto `on-acc` sobre a cor, de ≥ 4.5:1. Ajuste os valores que falharem e liste os ajustes no relatório.
   - Cor personalizada: dada uma cor, gere o par claro e escuro (por exemplo, ajustando a luminância em OKLCH) e garanta os mesmos contrastes.
   - Atribuição: uma conta nova recebe a primeira cor livre da paleta. Se todas estiverem usadas, uma ao acaso.
   - `AccountColorStore`: guarda a cor por id de conta em `UserDefaults` (`gn.pref.account-colors`), observável.
3. **Componentes** (SwiftUI, cada um com `#Preview` claro e escuro):
   - **AccountSpool**, o carretel: disco com 2 ou 3 anéis concêntricos, mais a inicial. Variantes: "todas as contas" (três cores entrelaçadas), ativo (anel de 50 px mais a pílula à esquerda), contador (1–99, depois 99+), login expirado (45%, anel tracejado `danger`, "!"), sincronizando (arco girando), offline (60%) e adicionar (tracejado com "+").
   - **SenderAvatar** com anel de conta: não lida (disco de 34 px, avatar de 25), lida (anel de 1,5 px, avatar de 26), rascunho (tracejado), automático (ícone neutro) e marcada (check sobre a cor).
   - **Botões:** primário (`btn`), Send na cor da conta (redondo de 32 px e com rótulo), ícone de 28 px com hover e botão de pílula.
   - **Controles de Settings:** switch de 36×22 (ligado em `btn` ou na cor da conta), popup de 28 px, cartão de raio 12 com linhas de no mínimo 44 px.
   - **Chips** (22 px) e **Toast** (pílula de 320×44 com ponto da conta, texto, ação e anel de contagem regressiva), mais o estilo de menu e popover (`bg-raised`, raio 12, item de 28 px).
   - **ConversationLine:** linha vertical de 2 px na cor da conta, em segmento contínuo ou tracejado, para uso atrás dos avatares.
4. **Catálogo:** `KitCatalogView` mostra tudo isso e reproduz o `Kit · Tokens and States`. Capturas em claro e escuro salvas em `docs/evidence/SW-30/`.
5. **Ícones:** SF Symbols no lugar dos ícones Lucide do mock.

## Critérios de aceite
- `make lint && make test` verde, com os testes de contraste, geração de par e atribuição de cor.
- `make build` sem warnings.
- Capturas do catálogo (claro e escuro) comparáveis a `20-kit-tokens-states.png` e `65-rail-states.png`.

## Verificação
`make lint && make test && make build`, e as capturas em `docs/evidence/SW-30/`.

## Riscos
Se o MCP do Pencil não estiver disponível ao executor, use os PNGs e as medidas dos handoffs.
