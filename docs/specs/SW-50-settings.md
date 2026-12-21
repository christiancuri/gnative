# SW-50 — Settings: casca com escopo por conta, os 9 painéis, a página da conta e Filters
- **Executor:** executor-swift-ui · **Fase:** M5 · **Depende de:** SW-30, SW-15, SW-33a · **Bloqueia:** —

## Objetivo
A janela de Settings no design novo:
- a barra de contas define o escopo: "todas" mostra os 9 painéis do app; uma conta mostra a página da conta e Filters;
- prévias ao lado dos controles;
- tudo ligado ao `PreferencesStore` (SW-15) e ao GNAppCore.

## Contexto
- `~/workspace/design/gnative/HANDOFF.md` §6 (mapa dos painéis); `HANDOFF-2.md` (Settings · Filters Nodo); `HANDOFF-3.md` §2.5 (Account Colour).
- Capturas `exports/10`–`19`, `21-settings-filters-nodo.png` e `63-settings-account-colour.png`, mais as claras.
- Decisões em `docs/design/ui-decisions.md`:
  - janela de 1160×800, mínimo 940×640;
  - página da conta sem Services e sem Vacation;
  - cache por conta em Advanced;
  - frase em Next Selection;
  - editor de filtro embutido;
  - Shortcuts segue a lista atual.
- Referências do legado: `legacy/crates/gn-app/src/settings/*`, `panes.rs` (Accounts, Signatures, Filters) e `legacy/crates/gn-ui/src/settings/*`.

## Arquivos sob responsabilidade
- `GNative/Settings/**`.
- `GNative/SettingsScene.swift`, uma cena nova num arquivo próprio. Em `GNative/GNativeApp.swift` adicione **só** a linha que registra a cena; outro executor (SW-40) também edita esse arquivo, então releia antes e faça uma edição mínima.

## Requisitos
1. **Casca:**
   - barra de contas (76, componentes do GNDesign), menu de 212 e conteúdo;
   - cartões de raio 12, linhas de no mínimo 44 px, switch de 36×22 e popup de 28 px;
   - no rodapé do menu, a versão e "free, no license" (substitui o About);
   - ⌘, abre a janela.
2. **Painéis do app**, com os controles e as prévias das capturas:
   - **General:** com a prévia do pop-up de código;
   - **Appearance:** com miniaturas de tema, Text Size e fundo escuro de mensagens;
   - **List & Swipes:** com a linha de exemplo e as 4 ações nas bordas, mais a frase de Next Selection;
   - **Reading & Privacy:** com a mensagem numerada;
   - **Writing:** composing, lista de templates e de assinaturas, com CRUD no GNStore;
   - **Notifications:** global, um switch por conta e o banner de prévia;
   - **AI:** provedor (GNAI: chave no Keychain, CLIs detectados), modelo, writing instructions e o diagrama "What leaves your Mac";
   - **Shortcuts:** conjunto, teclado de prévia e a lista;
   - **Advanced:** com o uso de cache por conta e as ações de manutenção.
3. **Página da conta:**
   - Description e Address;
   - **Thread colour**: 16 cores em mini carretéis, a 17ª personalizada com faixa de matiz, hex e "Use Colour", nome e valores escuro/claro, e "Where it shows" em 6 lugares;
   - "Notify me about" e som;
   - assinatura para nova mensagem e para resposta;
   - "Remove Account…" (alert do HANDOFF-2 com o carretel);
   - "Sign in again" quando o login expirou.
4. **Filters da conta:**
   - lista à esquerda (consulta em mono, ações numa linha), com + e −;
   - editor embutido à direita: From, To, Subject, Has the words, Doesn’t have e Has attachment; ações Skip the Inbox, Mark as read, Star it, Apply label, Forward to e Move to Trash;
   - frase-resumo no topo;
   - nota "Filters live in Gmail…".
   
   Gravação via `GmailClient.settings.filters` pelo GNAppCore. Se faltar API, acrescente-a no GNAppCore e reporte.
5. **Efeito imediato:** cada controle grava no `PreferencesStore` e tem efeito na hora (tema, tamanho de texto e cor da conta refletem na janela principal).
6. **Testes:** os view models dos painéis (gravação e leitura de preferências, montagem da frase-resumo do filtro, validação de hex) em testes do GNCore ou em um target de teste do app, se já existir.
7. **Capturas** em claro e escuro em `docs/evidence/SW-50/`: todos os painéis, a página da conta com a cor personalizada aberta e Filters.

## Critérios de aceite
`make lint && make test && make build` verde. As capturas devem bater com `10`–`19`, `21` e `63`.

## Verificação
`make lint && make test && make build`, mais as capturas.
