# SW-10 — GNStore: banco local em GRDB
- **Executor:** executor-swift-core · **Fase:** M1 · **Depende de:** SW-01 · **Bloqueia:** SW-20, SW-21, SW-33

## Objetivo
O banco local do app: contas, labels, threads, mensagens, corpos, anexos e blobs, rascunhos, outbox e journal de operações (desfazer), estado de sync, FTS, contatos, assinaturas, templates, filtros (cache), snoozes, pins, agendados e páginas por caixa. Tudo em GRDB, com esquema novo e observação para a UI.

## Contexto
- `docs/plans/swift-migration.md` §3: o esquema é novo e não há migração do app Rust.
- **Referência de comportamento:** `legacy/crates/gn-store` (migrações 0001–0013, `src/*.rs` e testes). Copie o que faz sentido e simplifique o que era só herança.
- O Vacation saiu da v1 (`docs/design/ui-decisions.md` item 11). A cor da conta fica nas preferências, não aqui.

## Arquivos sob responsabilidade
`Packages/GNativeKit/Sources/GNStore/**`, `Packages/GNativeKit/Tests/GNStoreTests/**` e, só para os tipos de domínio compartilhados, `Packages/GNativeKit/Sources/GNCore/Model/**` (com testes em `Tests/GNCoreTests/`). `Package.swift` só para declarar dependências entre esses módulos.

## Requisitos
1. **Abertura do banco:** `DatabasePool` em WAL, em `~/Library/Application Support/gnative/mail.sqlite`, com o caminho injetável para testes (banco temporário ou em memória). Migrações pelo `DatabaseMigrator`, a partir da v1.
2. **Modelos de domínio** em GNCore/Model, `Sendable` e independentes do GRDB: Account (id estável), Label, Thread, Message, Attachment, Draft, Operation, SyncState, Contact, Signature, Template, Snooze, Pin, ScheduledSend.
3. **Repositórios ou métodos tipados** para tudo o que o `legacy/crates/gn-store` oferece e a v1 usa:
   - upsert de threads e mensagens com labels;
   - listagem por caixa e conta, paginada e ordenada, e por caixa unificada (várias contas);
   - contadores de não lidas por conta e caixa;
   - corpos e blobs com limpeza;
   - outbox e journal com desfazer;
   - estado de sync por conta (historyId);
   - contatos com ranking de sugestão;
   - assinaturas, templates, snoozes, pins e agendados.
4. **Busca local:** FTS5 (assunto, remetentes, corpo em texto) mais tokens trigram para CJK, como no legado. A API devolve ids de thread por relevância e data; o parsing dos operadores fica no GNSearch.
5. **Observação:** `ValueObservation` ou `AsyncSequence` da lista de uma caixa (conta + caixa, ou unificada) e dos contadores, para a UI reagir. Uma mudança só na conta B **não** pode emitir alteração para uma lista que é só da conta A. Isso tem teste.
6. **Remover conta:** apaga todos os dados da conta em uma transação.
7. **Testes:** porte os cenários relevantes de `legacy/crates/gn-store/tests` e `src` para Swift Testing. Cubra paginação, unificada, contadores, FTS (inclusive CJK), outbox e desfazer, isolamento entre contas e remoção de conta.

## Critérios de aceite
`make test` verde com os testes do GNStore cobrindo os 7 requisitos, e `make lint` sem violações.

## Verificação
`make lint && make test`

## Riscos
Se algo no legado depender de uma particularidade do rusqlite sem equivalente direto no GRDB, documente a escolha no relatório.
