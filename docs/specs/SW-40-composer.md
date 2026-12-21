# SW-40 — Compositor: painel, janela própria e Draft with AI (UI)
- **Executor:** executor-swift-ui · **Fase:** M4 · **Depende de:** SW-30, SW-31, SW-32 · **Bloqueia:** SW-33b (ligação do envio)

## Objetivo
Escrever e-mail no design novo, de duas formas:
- no painel da direita, que é o padrão para nova mensagem e resposta completa;
- numa janela própria, aberta por "Pop Out" ou ⇧⌘N.

As duas usam o mesmo componente e falam com o domínio por intents tipados. Os dados reais chegam na SW-33b; por enquanto, fixtures.

## Contexto
- `~/workspace/design/gnative/HANDOFF.md` §3.4 e New Message (`03-new-message.png`); `HANDOFF-2.md` AI Home (`30-ai-home.png`, estados em `34-states.png`); `HANDOFF-3.md` §2.1 (toasts de envio) e §2.3 (`62-compose-window.png`).
- `docs/design/ui-decisions.md`, item 5 do primeiro handoff e item 2 do HANDOFF-2 (chip From no AI Home).
- Referências: `legacy/crates/gn-compose` (janela, controller, `ai_bar`, token field, autocompletar, assinatura, Other address, templates, agendamento, anexos, imagens inline) e `web/composer/*` (editor rico: `editor.js`, `serializer.js`).

## Arquivos sob responsabilidade
- `GNative/Composer/**` e `GNative/AIHome/**`.
- `web/composer/**`: pode adaptar o visual aos tokens, mantendo a ponte e as mensagens `ready`, `change`, `empty`, `state` e `images`.
- Em `Packages/GNativeKit/Sources/GNWeb/Composer/**`: o controller do WKWebView do editor, com testes em `Tests/GNWebTests/Composer/`.
- `GNative/MainWindow/ReaderColumn.swift` e `GNative/GNativeApp.swift`, só para encaixar o painel, a janela e os comandos.
- `GNative/Fixtures/**`: contatos, assinaturas e templates fictícios.

## Requisitos
1. **`ComposerModel`** (`@Observable`): conta remetente, From (alias e "Other address…"), To/Cc/Bcc em token field com autocompletar (protocolo de sugestão de contatos), assunto, corpo (HTML do editor), anexos, imagens inline, assinatura, template, agendamento, modo (nova, responder, responder a todos, encaminhar) e estado de rascunho ("Draft saved").
2. **Painel da direita:**
   - linha tracejada de rascunho, do carretel da conta até o nó de envio;
   - From com as contas lado a lado na cor de cada uma;
   - Send redondo na cor da conta remetente;
   - rascunho no topo da lista (só no modelo; a lista real vem na SW-33b);
   - botão Pop Out.
3. **Janela própria** (780×680, redimensionável):
   - barra de título com template, anexo, imagem, "Draft saved", agendar e Send;
   - cabeçalho com From (ponto da conta), Signature e Other address…, To com Cc e Bcc, e Subject;
   - barra de formato B I U S, listas, link, limpar estilo e "Draft with AI" à direita;
   - barra inline de IA, "What should the email say?", com Draft e ×.
   
   O Send e a borda da barra de IA usam a cor da conta.
4. **Editor:** WKWebView com `web/composer`, no tema claro e escuro com os tokens. Colar imagens, arrastar anexos, ⌘B/⌘I/⌘U, ⌘K para link e ⌘Z.
5. **Envio:**
   - **Seta do Send:** abre "Send Later", com presets e data e hora.
   - **⌘↵:** envia. O toast "Sending in N s" vem com Undo e um anel na cor da conta.
   - **Envio:** sai por intent tipado (`ComposerIntent.send(OutgoingDraft)`). A montagem MIME fica no domínio (GNMime/GNSync), na SW-33b.
   - **Offline:** a mensagem fica na fila (decisão 14).
6. **AI Home** (botão de faíscas da barra de contas):
   - ícone, "Let’s write an email.", campo grande com borda em degradê das cores das contas (ou só da conta selecionada) e brilho;
   - dicas ↵ e ⇧↵;
   - estados vazio (Send desabilitado), escrevendo (Send vira Stop) e IA não configurada ("Set up AI…");
   - chip "From <conta> · picked for <destinatário>", que dá para trocar.
   
   O resultado abre no painel do compositor. A IA chega pela interface `AIComposeService` (protocolo); a implementação real com GNAI fica na SW-33b. Por enquanto, um fake com streaming.
7. **Draft with AI** no compositor e na caixa de resposta: usa a mesma interface.
8. **Templates:** popover no estilo de overlays (HANDOFF-2 §4), que insere o template com variáveis.
9. **Testes:** lógica do `ComposerModel` (modos e destinatários de resposta, troca de conta muda assinatura e cor, validação de envio, agendamento) e ponte do editor (mensagens).
10. **Capturas** em claro e escuro em `docs/evidence/SW-40/`: nova mensagem no painel, janela própria, AI Home (vazio, escrevendo, não configurada), Send Later e toast de envio.

## Critérios de aceite
`make test && make build` verde, sem violações do swiftlint nos seus caminhos. As capturas devem bater com `03`, `30`, `34` e `62`.

## Verificação
`make lint && make test && make build`, mais as capturas.
