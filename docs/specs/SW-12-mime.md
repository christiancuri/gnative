# SW-12 — GNMime: parse e montagem de MIME
- **Executor:** executor-swift-core · **Fase:** M1 · **Depende de:** SW-01 · **Bloqueia:** SW-20, SW-40

## Objetivo
Ler as mensagens do Gmail (formato raw/full) e montar as mensagens de envio, com o mesmo comportamento do legado.

## Contexto
Referências: `legacy/crates/gn-mime` (parse e ICS) e a parte de montagem em `legacy/crates/gn-compose`, com os testes e as fixtures.

## Arquivos sob responsabilidade
`Packages/GNativeKit/Sources/GNMime/**` e `Tests/GNMimeTests/**` (fixtures em `Tests/GNMimeTests/Fixtures/`). Em `Package.swift`, só a linha do GNMime.

## Requisitos
1. **Parse:**
   - árvore multipart: mixed, alternative, related e signed;
   - transfer encodings base64, quoted-printable, 7bit e 8bit;
   - charsets, com fallback e detecção como no legado;
   - cabeçalhos RFC 2047, endereços RFC 5322 e grupos;
   - `text/html` e `text/plain` com a melhor escolha, mais inline `cid:` e anexos (nome RFC 2231);
   - `message/rfc822` aninhado;
   - ICS básico (convite: título, quando, organizador).
2. **Montagem:**
   - From, To, Cc, Bcc, Subject (codificado), Date, Message-ID, In-Reply-To e References para respostas;
   - multipart/alternative (texto e HTML), related (imagens inline) e mixed (anexos);
   - cabeçalhos próprios `X-Gnative-Send-Id` e `X-Gnative-Send-At`, como no legado;
   - HTML de resposta com `gmail_quote` e `gmail_attr`, igual ao legado;
   - saída em base64url para a API.
3. **Extração para a UI:** texto puro do corpo (para FTS e trecho), lista de anexos com metadados e detecção de códigos e links de login (porte do `login_code` de `legacy/crates/gn-core`).
4. **Testes:** porte todos os testes e fixtures de `gn-mime`, mais os de montagem do `gn-compose` e os do `login_code`. Inclua um teste de ida e volta (montar e depois ler).

## Critérios de aceite
`make test` verde com os testes portados (informe a contagem: legado × Swift) e `make lint` sem violações.

## Verificação
`make lint && make test`
