# SW-20 — GNSync e GNPush: sincronização por conta e push
- **Executor:** executor-swift-core · **Fase:** M2 · **Depende de:** SW-10, SW-11, SW-12 (GNMime; se ainda estiver em andamento, use a API pública que já existir e reporte) · **Bloqueia:** SW-33, SW-40

## Objetivo
Um actor por conta mantém o store em dia com o Gmail. Ele faz o sync inicial por quantidade, o incremental por `history` e recebe push do relay. Também aplica as ações locais (journal) e envia a outbox. Só depois ele avisa a UI, com o id da conta em cada evento.

## Contexto
- **Referências:** `legacy/crates/gn-sync` (`actor`, `session`, `event`, `actions`, `sending`, `scheduled`, snooze, contatos) e `legacy/crates/gn-push`, com os testes.
- **Protocolo de push:** `../gnative-server/docs/protocol.md` (v1).
- **Host do relay:** `wss://gnative.copera.ai`.
- **APIs disponíveis:** GNStore (`upsertThread`, `modifyLabels`, journal `pendingOperations/markInFlight/markApplied/markFailed`, outbox), GNGmail, GNAuth (`AccountAuthenticator`, `idToken()`), GNMime e `GNSearch/GmailThreadMapper` (para mapear thread → Message, reaproveite ou mova para um lugar comum e reporte).

## Arquivos sob responsabilidade
`Packages/GNativeKit/Sources/GNSync/**`, `Sources/GNPush/**`, `Tests/GNSyncTests/**`, `Tests/GNPushTests/**`. Em `Package.swift`, só essas linhas. Pequenas adições de API no GNStore são permitidas se forem necessárias; liste-as no relatório.

## Requisitos
1. **`AccountSync` (actor, um por conta):**
   - **Sync inicial por quantidade:** 50 conversas por página e por caixa, mais a próxima página sob demanda (`loadMore(mailbox:)`).
   - **Labels e contatos** (People), na mesma rodada.
   - **Incremental por `history.list`:** a partir do `historyId` salvo. Um 404 (`historyExpired`) dispara o resync das caixas visíveis.
   - **Polling de fallback** (intervalo do legado) quando o push estiver fora.
2. **Ações locais:** o journal aplica na hora no store, para a UI otimista, e despacha à API em lote. Falha definitiva reverte e emite um evento de erro com a conta. O desfazer gera a operação inversa.
3. **Envio:**
   - outbox com desfazer envio (atraso configurável) e `X-Gnative-Send-Id` para resolver ambiguidade;
   - agendados (`X-Gnative-Send-At`);
   - offline: a mensagem espera na fila e sai ao reconectar (decisão 14).
4. **Rascunhos:** sincronização com `drafts.*`.
5. **Snooze:** local, como no legado, com o despertar no horário.
6. **Push** (`GNPush`):
   - WebSocket `/v1/push?account=<sha256 hex do e-mail em minúsculas>&device=<UUID estável por instalação>`, com `Authorization: Bearer <ID token>`;
   - `ready`, seguido de um sync de recuperação;
   - `gmail.changed` dispara o incremental;
   - reconexão com backoff e jitter; tratamento dos códigos 4001, 4401 (novo token) e 429 com `Retry-After`;
   - `users.watch` diário, mais `stop` ao remover a conta;
   - reconexão ao trocar de rede ou acordar o Mac (`NWPathMonitor` e `NSWorkspace`).
7. **Eventos para a UI:** `AsyncStream<SyncEvent>`, em que **todo evento carrega `AccountID`**:
   - threads alteradas (ids), mensagens novas (para notificação) e progresso ("Syncing N of M");
   - estado (sincronizado, offline com o último sync, login expirado, erro com retry);
   - resultado de envio.
   
   Cuidado: nada aqui decide seleção de UI.
8. **`SyncCoordinator`:** cria e encerra os actors por conta (adicionar e remover conta), agrega os streams e expõe o estado global (offline, sincronizando).
9. **Testes:** porte os cenários do `gn-sync` e do `gn-push` com `URLProtocol` fake e um servidor WebSocket fake (ou um transporte injetável). Cubra:
   - sync inicial e paginação;
   - incremental, inclusive o 404;
   - ação otimista e reversão;
   - undo send, agendado e offline na fila;
   - push: ready, changed, 4401 e reconexão;
   - **duas contas**: um evento da conta B só gera eventos com `AccountID` B e não toca nas linhas da conta A no store.

## Critérios de aceite
`make lint && make test` verde. Informe a contagem de testes do legado e do Swift.

## Verificação
`make lint && make test`

## Riscos
- **Prova real adiada:** a prova contra o Google real e o relay fica para a SW-33. As contas de teste precisam de login neste Mac novo, e isso depende do usuário.
- **Testes automatizados:** nenhum toca no Gmail real.
