# SW-33b — Ligar a interface aos dados reais
- **Executor:** executor-swift-ui · **Fase:** M3/M4 · **Depende de:** SW-31, SW-32, SW-33a, SW-40, SW-14, SW-15 · **Bloqueia:** SW-60

## Objetivo
O app deixa de usar fixtures por padrão e passa a usar o `AppServices` (GNAppCore). Isso inclui:
- contas reais, lista e contadores, conversa com corpo real e avatares;
- ações com toast de desfazer;
- compositor e resposta enviando de verdade (undo send, agendado, fila offline);
- IA real (GNAI);
- notificações que abrem a conta, a caixa e a conversa certas.

As fixtures continuam disponíveis só para previews e capturas (`GN_FIXTURES=1`).

## Contexto
- `GNAppCore` (`AppServices`, `LiveMainWindowDataSource`, `NotificationRouter`, `NavigationIntent`, preferências), `GNSync` (eventos), `GNWeb` (`ConversationViewModel` e `ComposerModel`), `GNAI` (`AIAssistant`, `AIProviderFactory`) e `GNAvatar`.
- Specs anteriores: SW-31, SW-32, SW-33a e SW-40, com os relatórios e as pendências.

## Arquivos sob responsabilidade
- `GNative/**`, menos `GNative/Settings/**` e `GNative/SettingsScene.swift`, que são do executor da SW-50 (em paralelo).
- Adaptadores novos podem ir em `Packages/GNativeKit/Sources/GNAppCore/Adapters/**`. Liste-os no relatório.

## Requisitos
1. **Inicialização:**
   - o `AppServices` sobe ao abrir o app;
   - sem contas, abre a casca do onboarding (tela simples "No Accounts · Add Account" por ora; o onboarding completo é a SW-53);
   - `addAccount` pelo `+` da barra.
2. **Janela principal:** usa o `LiveMainWindowDataSource`:
   - escopo, caixa, filtros, ordenação, paginação na rolagem, contadores por conta, labels, favoritos e status de sync;
   - estados offline e de login expirado ("Sign in again" chama `reauthenticate`).
3. **Conversa:** um adaptador monta o `ConversationViewModel` a partir do store:
   - corpo HTML ou texto via GNMime;
   - anexos por `attachments.get` com cache de blobs;
   - texto citado recolhido (Quote);
   - unsubscribe;
   - pílula de código;
   - avatares pelo GNAvatar;
   - "remote images" por remetente.
   
   Os intents da conversa viram ações no `AppServices`.
4. **Ações:** toolbar, `⋯`, hover, swipes e atalhos chamam o `AppServices` por `ThreadKey`. O toast mostra "Archived “assunto”" com Undo e ⌘Z. Com erro, toast de falha e Retry.
5. **Compositor e resposta:** `ComposerIntent.send` monta o MIME (GNMime) e entra na outbox (GNSync), com:
   - undo send pelo atraso da preferência;
   - agendado;
   - fila offline;
   - rascunho sincronizado.
   
   Também: autocompletar pelos contatos do store, assinaturas e templates do store e From pelos `sendAs`. **Feche a pendência da SW-40:** desfazer o envio reabre o rascunho, e isso tem teste.
6. **IA real:** o `AIComposeService` sobre o GNAI, cobrindo Draft with AI, AI Home com a escolha automática da conta, sugestões e "More ideas" na conversa, e resumo no `⋯`. Sem provedor, mostra o estado "Set up AI…", que abre Settings › AI.
7. **Notificações:** o `AppServices` posta. O clique entrega um `NavigationIntent`, que a janela aplica: troca o escopo para a conta da notificação, seleciona a caixa e a thread e traz a janela para frente. **Nada muda quando chega e-mail de outra conta**; só a notificação e os contadores. Badge do Dock ligado.
8. **Preferências com efeito imediato:** tema, Text Size, fundo escuro de mensagens, swipes, Next Selection, undo send, conjunto de atalhos e cor da conta.
9. **Teste do bug original, na UI:** um teste do app (ou de um view model, se não houver target de teste de app) com duas contas fakes. Ele cobre:
   - um evento da conta B não altera a seleção nem a lista visível da conta A;
   - a notificação aplicada leva à conta B.
10. **Prova manual:** o Opus roda com o usuário. Deixe `make run` pronto para logar as contas de teste e documente no relatório os passos para provar o bug corrigido com duas contas.

## Critérios de aceite
- `make lint && make test && make build` verde.
- O app abre sem fixtures, com a tela "No Accounts".
- Com `GN_FIXTURES=1`, mostra as fixtures como antes.

## Verificação
`make lint && make test && make build`, mais capturas da tela sem contas e das fixtures (claro e escuro) em `docs/evidence/SW-33b/`.
