# S3 — Spike: compositor (WKWebView contenteditable + campos de endereço)
- **Executor:** executor-web (Claude Sonnet 5.5)
- **Fase / portão:** Fase 0 / G0
- **Depende de:** P0-01 · **Bloqueia:** Fase 4

## Objetivo
Provar o compositor do PLAN §4.5 numa janela de 800×584 pt, como em [06]. Ele tem:
- editor rico em WKWebView com saída HTML no formato do Gmail;
- campos To/Cc/Bcc com tokens e autocompletar;
- Writing Tools e ortografia do sistema;
- toolbar do compositor.

## Contexto e referências
- PLAN §4.5 e §7 (Compositor); capturas [06] e [22]–[23] (menus Edit e Format).
- O Mimestream hospeda o corpo numa ilha SwiftUI (U-02); aqui o editor é WKWebView direto no AppKit.
- **Sala limpa:** nunca abra `ComposeBodyController.js` nem o bundle `HTMLEditor` do Mimestream. Um editor de licença permissiva (ex.: Squire, MIT) pode ser vendorizado com a licença.

## Arquivos sob responsabilidade
`spikes/s3-composer/**` e `web/composer/**`.

## Fora de escopo
Envio de verdade (o botão Send fica desabilitado), Gmail API, `gn-web` (pertence ao S2).

## Requisitos
1. **Janela:** 800×584 com a toolbar de [06] (Format, Emoji, Attach, Insert Image, Template, Send) e os campos To/Subject com os botões Cc/Bcc. O banner de contatos é opcional.
2. **Campos de endereço:** `NSTokenField` (ou controle próprio, se o token field não chegar ao visual de [06]), com autocompletar a partir de uma lista fictícia de contatos.
3. **Editor:**
   - WKWebView `contenteditable` com o JS próprio (ou o vendorizado) num mundo isolado;
   - comandos de formatação ligados ao menu Format: negrito, itálico, sublinhado, listas, citação, código, alinhamento, tamanho e link (⌘K);
   - substituições Markdown e de listas inteligentes, com ⌘Z desfazendo cada substituição.
4. **Serializador** para o HTML do Gmail: `gmail_signature`, estilos inline e citação no formato de resposta. Testes unitários comparam com saídas esperadas.
5. **Sistema:** `writingToolsBehavior = complete` via `msg_send!`; correção ortográfica e texto preditivo do sistema ligados.
6. **Evidência:** capturas em `spikes/s3-composer/evidence/` comparadas com [06], e uma lista do que bate e do que difere.

## Critérios de aceite
- `cargo run -p s3-composer --release` abre o compositor funcional.
- Os testes do serializador e das substituições passam.
- O relatório traz as dores e uma recomendação de arquitetura para a Fase 4.
- `cargo xtask ci` passa (se falhar por causa de outro crate em andamento, reporte).

## Verificação (comandos)
- `cargo clippy -p s3-composer --all-targets -- -D warnings && cargo test -p s3-composer`
- `cargo run -p s3-composer --release` (com capturas)
- `cargo xtask ci`

## Riscos e incertezas
Writing Tools em WKWebView (U-25) e o visual do `NSTokenField` sob Liquid Glass.
