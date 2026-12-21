# SW-11 — GNAuth e GNGmail: login Google e API Gmail
- **Executor:** executor-swift-core · **Fase:** M1 · **Depende de:** SW-01 · **Bloqueia:** SW-20

## Objetivo
Login OAuth (PKCE com loopback) de várias contas Google, tokens no Keychain e um cliente tipado das APIs Gmail e People, com batch, controle de cota e retry.

## Contexto
- **Referência:** `legacy/crates/gn-auth` e `legacy/crates/gn-gmail`, com os testes.
- **Contratos** (`docs/plans/swift-migration.md` §3):
  - serviço do Keychain `dev.christiancuri.gnative`, com conta = e-mail normalizado e valor JSON `{version:1, refresh_token, scopes}`;
  - escopos `gmail.modify`, `gmail.settings.basic`, `contacts.readonly`, `openid` e `email`.
- **Cliente OAuth:** lido em runtime de `~/.config/gnative/oauth-client.json` (0600) ou das variáveis `GNATIVE_OAUTH_CLIENT_ID`/`_SECRET`. Em build de Release, é embutido por um passo de build que lê o arquivo local, fora do git.

## Arquivos sob responsabilidade
`Packages/GNativeKit/Sources/GNAuth/**`, `Sources/GNGmail/**`, `Tests/GNAuthTests/**`, `Tests/GNGmailTests/**`. `Package.swift` só para essas dependências. Se precisar de modelos de domínio, use os de `GNCore/Model`; se faltar algum, crie em `Sources/GNGmail/DTO` e reporte. Não edite GNCore.

## Requisitos
1. **PKCE:** `code_verifier` S256 e `state`, servidor loopback em `127.0.0.1:<porta livre>` (Network.framework) e abertura do navegador. Deve haver uma forma de cancelar.
2. **Tokens:** a troca do código pelo token e o refresh ficam num actor por conta, com uma única renovação em andamento por vez. O access token só fica em memória. O refresh token vai para o Keychain com o formato acima. Também é preciso remover a conta do Keychain.
3. **ID token:** disponível para o push, que manda o `Bearer` ao relay.
4. **GNGmail:**
   - endpoints `users.getProfile`, `threads.list/get`, `messages.get/modify/batchModify/send/insert/trash/untrash`, `drafts.*`, `history.list`, `labels.*`, `settings.filters.*`, `settings.sendAs.list`, `watch`, `stop` e `attachments.get`;
   - People API: `connections.list` e `otherContacts`;
   - batch HTTP (multipart/mixed).
5. **Cota e erros:**
   - controle de 6.000 unidades por minuto por conta, com os custos por método do legado;
   - retry com backoff e jitter em 429, 5xx e rede;
   - 401 renova o token uma vez;
   - 404 em `history` vira um erro tipado "resync".
6. **Testes:** usam um `URLProtocol` fake (sem Google real) e cobrem PKCE, refresh concorrente, Keychain (com um store injetável, sem tocar no Keychain real), parsing das respostas, batch, governor, retry e o 404 do `history`.

## Critérios de aceite
`make test` verde com os 6 requisitos cobertos, e `make lint` sem violações.

## Verificação
`make lint && make test`

## Riscos
Nenhum teste automatizado chama o Google real. A prova real é feita depois, no SW-20, com contas de teste.
