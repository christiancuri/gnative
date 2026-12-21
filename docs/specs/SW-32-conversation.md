# SW-32 — Conversa: GNWeb e web/thread no visual novo
- **Executor:** executor-swift-ui (com a camada web) · **Fase:** M3 · **Depende de:** SW-30, SW-31 · **Bloqueia:** SW-33, SW-40

## Objetivo
O leitor de conversas da janela principal (e da janela avulsa) no design novo:
- assunto e chips;
- linha da conta passando pelos avatares;
- mensagens recolhidas, com a última aberta em cartão;
- conversa longa;
- sugestões e caixa de resposta;
- `⋯` e hover por mensagem.

O corpo HTML é renderizado com segurança, via WKWebView.

## Contexto
- `~/workspace/design/gnative/HANDOFF.md` §3.3, §3.4 e §4 (Leitor); `HANDOFF-2.md` (Message Window, faixa de adiada, "No Message Selected"/"No Thread Selected"); `HANDOFF-3.md` §2.2 (mensagens), §2.7 (conversa longa) e §2.8 (conversa que não carregou, resposta que falhou).
- Capturas: `exports/01-unified-inbox.png`, `02-nodo-inbox.png`, `33-message-window.png`, `60-long-conversation.png`, `64-rows-and-messages.png` e `66-toasts-errors.png`, mais as claras.
- Decisões: `docs/design/ui-decisions.md`, primeiro handoff itens 2 e 4, e HANDOFF-3 itens 9 e 14.
- **Referências do legado:** `legacy/crates/gn-web` (scheme handler `x-gn://app`, CSP, política de navegação, bloqueio de rastreadores, `cid:`, imagens remotas, modo escuro), `web/thread/*` (ponte `gn`, `thread.js`, quick reply) e `legacy/crates/gn-app` (unsubscribe, banner de rastreadores, pílula de código).

## Arquivos sob responsabilidade
- `Packages/GNativeKit/Sources/GNWeb/**` e `Tests/GNWebTests/**`.
- `web/thread/**`: pode reescrever o HTML, CSS e JS para o visual novo, mantendo a ponte `gn` e o scheme `x-gn`.
- `GNative/Reader/**`.
- `GNative/MainWindow/ReaderColumn.swift`, para encaixar o leitor.
- `GNative/Fixtures/**`, só para acrescentar conversas fictícias com HTML (inclusive uma longa, com 24 mensagens, e uma com imagens e anexos).
- Em `Package.swift`, só a linha do GNWeb.

## Decisão de arquitetura
- **Estrutura nativa em SwiftUI:** assunto, chips, linha da conversa, cabeçalhos recolhidos e do cartão, anexos, sugestões e caixa de resposta.
- **Corpo de cada mensagem aberta:** um WKWebView isolado (o template `message.html`), com altura ajustada ao conteúdo e CSP estrita.
- **Se preferir manter a conversa inteira num só WKWebView** (como o legado `thread.html`), justifique no relatório e mantenha o visual e as medidas.

## Requisitos
1. **Cabeçalho:**
   - assunto 22/600;
   - chips (conta, caixa, labels) e "N messages since …" em texto;
   - faixa "Snoozed until … · Unsnooze" quando houver adiamento.
2. **Linha da conversa:** 2 px na cor da conta, passando pelos avatares de 32 px (com contorno na cor do fundo).
   - Tracejada do último cartão até a caixa de resposta.
   - Contínua quando há resposta em andamento.
   - Toda tracejada em rascunho novo.
3. **Mensagens:**
   - recolhidas com 40 px (avatar, nome, trecho, data);
   - a mais recente aberta em cartão (raio 12, padding 14/18/18/18), com remetente, endereço, "to me ⌄" com detalhes e data;
   - hover: estrela, responder, responder a todos e encaminhar;
   - `⋯` por mensagem: Mark Unread from Here, Show Original, Print Message, Download Attachments e Trash Message;
   - clicar numa recolhida expande.
4. **Conversa longa:** com mais de 5 mensagens mostra a primeira, a linha "Show N earlier messages" (participantes e intervalo de datas) e as duas últimas recolhidas, com a mais recente aberta. Clicar expande no lugar.
5. **Anexos:**
   - miniaturas de 112 px (raio 8) para imagens;
   - linha com ícone, nome e tamanho para os demais;
   - "N files, X MB · Save all";
   - Quick Look ao clicar.
6. **Corpo HTML:**
   - scheme handler `x-gn://app` e `cid:` inline;
   - imagens remotas bloqueadas por padrão, com o banner "Load images" e a lista de rastreadores bloqueados (regras de conteúdo, como no legado);
   - links abrem no navegador;
   - modo escuro com fundo escuro opcional (preferência "Use dark backgrounds for messages");
   - texto 14/1,5;
   - Find (⌘F) e zoom.
7. **Sugestões:** chips de resposta rápida mais "More ideas" (os dados vêm do GNAI depois; agora, fixture).
8. **Caixa de resposta:** campo "Reply to …", seletor `From` com o ponto da conta, Draft with AI, anexo e Send redondo na cor da conta (⌘↵).
   - Estados de erro: borda `danger`, "Couldn’t send the reply." e Retry.
   - Offline: "sends when you’re back online".
   - A caixa expande para o compositor completo (SW-40) via "pop out".
9. **Estados:** "No Message Selected" (três contas vazadas); erro "Couldn’t read this conversation." com Try Again; carregando.
10. **Janela avulsa** (`Message Window`, 760×860): o mesmo leitor; toolbar Archive, Snooze, Move, Label, Trash · Star, `⋯` · Reply, Reply All, Forward. Abre com duplo clique na linha ou ⌘O.
11. **Interface para a SW-33:** o leitor recebe um modelo de apresentação (`ConversationViewModel`), sem saber de GNStore. As ações (responder, estrela, `⋯`) saem como intents tipados com `ThreadKey` e o id da mensagem.
12. **Testes:**
    - GNWeb: política de navegação, CSP, resolução `x-gn` e `cid`, regras de bloqueio;
    - lógica da conversa longa (o que fica visível) e da linha (contínua ou tracejada) em testes unitários.
13. **Capturas** em claro e escuro em `docs/evidence/SW-32/`: unified com conversa aberta, nodo com resposta em andamento, conversa longa, janela avulsa, erro e imagens bloqueadas.

## Critérios de aceite
`make test && make build` verde, sem violações do swiftlint nos seus caminhos. As capturas devem bater com `01`, `02`, `33` e `60`.

## Verificação
`make lint && make test && make build`, mais as capturas.
