# SW-21 — GNSearch: busca local e remota
- **Executor:** executor-swift-core · **Fase:** M2 · **Depende de:** SW-10, SW-11 · **Bloqueia:** SW-33

## Objetivo
Interpretar a consulta do usuário com a sintaxe do Gmail, buscar no FTS local e na API (`threads.list?q=`), juntar os resultados por conta e devolvê-los à UI.

## Contexto
- Referência: `legacy/crates/gn-search`, com os testes.
- Usa `MailStore+Search` (GNStore) e `GmailClient` (GNGmail).
- UI: escopo `Inbox | All Mail` e "Narrow it down" (`docs/design/ui-decisions.md`, HANDOFF-2 item 4).

## Arquivos sob responsabilidade
`Packages/GNativeKit/Sources/GNSearch/**` e `Tests/GNSearchTests/**`. Em `Package.swift`, só a linha do GNSearch.

## Requisitos
1. **Parser:** tokens e operadores do Gmail, como no legado (`from:`, `to:`, `cc:`, `subject:`, `label:`, `has:attachment`, `is:unread/starred/important`, `in:`, `before:/after:/older_than:/newer_than:`, `filename:`, aspas, `-` negação, `OR`, parênteses). Gera uma consulta local (FTS + filtros SQL) e a string `q` remota.
2. **Escopo:** Inbox ou All Mail, numa conta ou em todas (a busca unificada roda em todas as contas).
3. **Junção:** resultados locais primeiro, depois os remotos que ainda não estão no cache, que são hidratados por `threads.get` e gravados no store. Ordem final: **mais recente primeiro**, como no Gmail. Remove duplicados por (conta, thread).
4. **Sugestões "Narrow it down":** a partir da consulta, propõe até 3 operadores relevantes, por exemplo `from:<remetente mais frequente nos resultados>`, `has:attachment` e `label:`.
5. **Destaque:** devolve os termos positivos para a UI destacar no assunto.
6. **Cancelamento:** uma nova consulta cancela a anterior (Task) e aplica debounce de 200 ms na digitação.
7. **Testes:** porte os do `gn-search` e acrescente junção local+remota com o `URLProtocol` fake, escopo unificado e cancelamento.

## Critérios de aceite
`make lint && make test` verde, com a contagem de testes legado × Swift.

## Verificação
`make lint && make test`
