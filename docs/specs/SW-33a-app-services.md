# SW-33a — Serviços do app: fonte de dados real, contas, notificações e navegação
- **Executor:** executor-swift-core · **Fase:** M3 · **Depende de:** SW-10, SW-11, SW-20, SW-31 (protocolos em GNCore/UI) · **Bloqueia:** SW-33b (ligação na UI)

## Objetivo
A camada que liga o domínio à interface sem depender de SwiftUI:
- abrir o store;
- gerenciar as contas (adicionar pelo login Google, remover, reordenar);
- subir o `SyncCoordinator`;
- implementar o `MainWindowDataSource` com dados reais;
- postar notificações com o id da conta e rotear o clique.

**Esta spec é a correção, por desenho, do bug das duas contas.**

## Contexto
- Protocolos e modelos em `Packages/GNativeKit/Sources/GNCore/UI/` (SW-31): `MainWindowDataSource`, `DataSourceUpdate`, `ThreadRow`, `ThreadKey`, `AccountScope` e `MailSelectionModel`.
- Referências do legado: `legacy/crates/gn-app` (`services.rs`, `system.rs` `announce_new_mail_in` e `open_thread`, `account_order.rs`, `notifications`, badge) e `docs/specs/P10-01-notify-other-account.md`, que descreve o bug original.

## Arquivos sob responsabilidade
- Novo módulo `Packages/GNativeKit/Sources/GNAppCore/**` e `Tests/GNAppCoreTests/**`.
- Novo executável de desenvolvimento `Sources/gnative-probe/**`.
- `Package.swift`: só essas linhas.
- Mudanças pequenas de API em GNSync ou GNStore são permitidas; liste-as no relatório.

## Requisitos
1. **`AppServices`** (actor ou `@MainActor` fino sobre actors):
   - abre o `MailStore` (caminho padrão ou injetado);
   - carrega as contas e as credenciais do Keychain;
   - sobe e encerra o `SyncCoordinator`;
   - expõe o estado global.
2. **Contas:**
   - `addAccount()` roda o `GoogleSignIn`, cria a conta, atribui a cor (`AccountPalette`: ao acaso entre as livres, guardada no `AccountColorStore`) e inicia o sync;
   - `removeAccount` faz `stopWatch`, apaga os dados e remove do Keychain;
   - ordem das contas em `gn.pref.account-order`;
   - login expirado: o estado é exposto e `reauthenticate(account)` refaz o login.
3. **`LiveMainWindowDataSource`:** implementa o protocolo da SW-31 sobre a observação do GNStore.
   - Lista por escopo, caixa e filtro, com paginação (`loadMore`), contadores por conta, labels, favoritos e status de sync.
   - **Uma alteração só na conta B nunca gera update para uma lista que é só da conta A.**
   - A caixa unificada recebe as duas contas.
4. **Ações:** archive, trash, star, read e unread, labels, move, snooze, pin e spam. Todas passam pelo journal do GNSync, devolvem um token de desfazer para o toast e são feitas por `ThreadKey`.
5. **Notificações** (`UNUserNotificationCenter`, atrás de um protocolo para teste):
   - uma mensagem nova notifica com `userInfo` = {`accountId`, `mailbox`, `threadId`};
   - ações Archive, Trash e Copy Code;
   - a notificação é retirada quando a mensagem é lida em outro lugar;
   - respeita a preferência de notificação por conta.
6. **Roteamento do clique:** `NotificationRouter` gera um `NavigationIntent(account, mailbox, thread)`. **Nunca** gera "abrir a unificada" quando a notificação é de uma conta específica.
7. **Badge do Dock** e contagem para o menu bar: total de não lidas e por conta.
8. **`gnative-probe`** (só para desenvolvimento): faz login de **uma conta de teste**, recusando qualquer conta fora da allowlist `~/.config/gnative/test-accounts.toml`. Depois roda o sync inicial e imprime **só contagens** (threads por caixa, labels, tempo). Também aceita `--watch`, que mantém o push e imprime os eventos (tipo, conta, quantidade).
   - Nunca imprime assuntos, endereços nem conteúdo.
9. **Testes:**
   - **Cenário principal (P10-01):** contas A e B, escopo A/Inbox selecionado. Chegam threads novas de B pelo sync e:
     - o data source não emite update para a lista A;
     - a notificação sai com o `accountId` B;
     - o clique gera `NavigationIntent` para B, Inbox e aquela thread;
     - aplicado ao `MailSelectionModel`, o intent troca o escopo para B e seleciona a thread.
   - Também: adicionar e remover conta (com store e Keychain fakes), atribuição de cor, ações com desfazer, badge e preferência por conta.

## Critérios de aceite
- `make lint && make test` verde.
- `swift build --product gnative-probe` compila.
- **A prova real com as contas de teste** é feita pelo Opus com o usuário, porque depende do login no navegador. Reporte o comando exato.

## Verificação
`make lint && make test && (cd Packages/GNativeKit && swift build --product gnative-probe)`
