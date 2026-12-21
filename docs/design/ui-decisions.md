# Decisões de UI — handoff de design de 2026-12-20

- **Fonte:** `~/workspace/design/gnative/HANDOFF.md`, com as capturas em `exports/` e o arquivo `gnative-mail.pen`.
- **Como usar o mock:** ele é a base e o design system. O Opus ajusta a UX onde o mock não cobre.
- **Rejeitado, não reintroduzir:** faixas contínuas por conta descendo a lista e qualquer linha ligando a lista ao leitor.

## Respostas do usuário ao §7 do handoff, e a UX escolhida
1. **Rodapé da sidebar:** segue o design.
   - Compose fica no topo da sidebar.
   - Draft with AI e Settings ficam no pé da barra de contas.
   - Add Account é o `+` da barra.
   - O estado de sincronização fica no rodapé da sidebar.
2. **Toolbar da conversa:** a visível é a do design (Archive, Snooze, Move, Label, Trash, Star, `⋯`, anterior/próxima). A toolbar é fixa, sem Customize Toolbar.
   - **`⋯` da conversa:** Mark as Unread, Mark as Important, Report Spam, Summarize, Print, Show in Gmail.
   - **Desfazer:** cada ação mostra um toast "Arquivada · Desfazer" no rodapé do leitor. Também por ⌘Z e pelo menu Edit.
   - **Cada mensagem:** no hover do cartão, Reply, Reply All e Forward; e um `⋯` por mensagem com Mark Unread from Here, Show Original, Print Message, Download Attachments e Trash Message. As mensagens recolhidas têm o mesmo menu pelo clique secundário.
3. **Cabeçalho da lista:** marcar tudo como lido, filtro e **refresh**, que vira spinner durante a sincronização.
4. **Conversa:** como no design. "N messages" vira texto, as sugestões ficam soltas com "More ideas" e a caixa de resposta tem From, Draft with AI, anexo e Send.
5. **Compositor:** o painel da direita é o padrão para nova mensagem e para resposta.
   - Um botão "pop out" (⇧⌘N para abrir direto) leva o rascunho para uma janela própria, com o mesmo componente e o mesmo design.
   - Nas duas formas: Cc/Bcc por toggle, assinatura e "Other address…" no seletor From, e agendar pela seta do botão Send.
6. **Janela de Settings:** abre em 1160×800, é redimensionável e tem mínimo de 940×640.
7. **Fonte e materiais:** (atualizado na SW-31: a janela principal não tem barra de título nem NSToolbar visíveis; o conteúdo ocupa a janela inteira e a toolbar do leitor fica no cabeçalho do leitor, com Liquid Glass via `glassEffect`)
   - **Fonte:** SF Pro do sistema, com os tamanhos e pesos do mock, e SF Mono no lugar de Geist Mono.
   - **Superfícies:** as que o mock desenha (barra de contas, sidebar, lista, leitor, cartões, conteúdo de Settings) são opacas, com os tokens do §5 em claro e escuro.
   - **Componentes nativos do macOS 26:** toolbar e barra de título (Liquid Glass), menus, popovers, sheets, alerts e campos de texto.
8. **Cor por conta:**
   - Paleta de 16 cores, cada uma com variante para o tema escuro e para o claro.
   - Uma conta nova recebe ao acaso uma cor que nenhuma outra conta usa.
   - O usuário troca a cor na página da conta, pela paleta ou pela cor personalizada (NSColorPanel). Da cor personalizada sai a variante do outro tema.
   - A cor fica guardada nas preferências (`gn.pref.account-colors`, por id de conta), sem migração de esquema.
9. **Uso de cache por conta em Advanced:** entra.
10. **Frase de ajuda em "Next Selection":** entra.
11. **Página da conta:** tem Description, Address, cor, notificações e assinatura. Não tem "Services" nem Vacation Responder; o Vacation sai da v1.
12. **Shortcuts:** segue a lista atual do app.
13. **Telas não desenhadas:** o designer está desenhando agora. A lista de pendências fica abaixo.
14. **Banco:** GRDB.
15. **Repositório GitHub:** `christiancuri/gnative`, a criar, com README no padrão dos apps Ultra.

## Handoffs 2 e 3: decisões (o usuário aprovou todas as recomendações em 2026-12-20)
- **Handoffs:** `HANDOFF-2.md` e `HANDOFF-3.md` na mesma pasta.
- **Páginas do `.pen`:** `Dark` (`page`) e `Light` (`p4zsQ`).

### HANDOFF-2 §5
1. **Editor de filtro:** embutido no painel (lista à esquerda, editor à direita), sem sheet.
2. **Chip `From` no Draft with AI:** entra; mostra a conta escolhida e deixa trocar.
3. **Menu de contexto da conta na barra:** entra, com Mark All as Read, Sync Now, Account Settings…, Thread Colour, Sign in again (só com login expirado) e Remove Account….
4. **"Narrow it down" na busca:** entra.
5. **Botões dentro dos estados vazios:** entram.
6. **Busca:** o chip da caixa substitui o trecho; a linha continua com 60 px.

### HANDOFF-3 §3
7. **Ações rápidas no hover:** arquivar, lixeira, adiar e marcar como não lida. A primeira segue o "Right Edge Swipe".
8. **Seleção múltipla:** check no lugar do avatar, com ⌘-clique e ⇧-clique.
9. **Conversa longa:** com mais de 5 mensagens, mostra a primeira, "Show N earlier messages", as duas últimas recolhidas e a mais recente aberta.
10. **Menu da barra de menus:** mostra as não lidas por conta, com o ponto da cor de cada conta.
11. **Atalhos de conta:** ⌃1…⌃9 trocam de conta e ⌃0 mostra todas. Conferir conflitos na spec de atalhos.
12. **Paleta:** os 16 nomes e valores do HANDOFF-3 §2.5, mais a cor personalizada. Contraste das variantes claras medido e ajustado na spec do design system (meta WCAG AA 3:1 para objetos gráficos, 4.5:1 para texto `on-acc`).
13. **Toasts:** "Archived “assunto”" e afins. Duram 6 s para ação e 3 s para "Message sent". O toast de envio dura o tempo do undo send.
14. **Resposta escrita offline:** vai para a outbox e sai ao reconectar.
- **Sem Customize Toolbar:** a toolbar é fixa; nem a folha nem o item de menu entram.
- **Telas não desenhadas** (popover de templates, menus da barra, About, bloqueio de sugestões): seguem o estilo comum de overlays do HANDOFF-2 §4.

## Definições pendentes (pedidas ao designer)
Todas foram cobertas pelos HANDOFF-2 e HANDOFF-3.

- Tela inicial do Draft with AI; janela de mensagem avulsa; onboarding e Add Account.
- Sheets e popovers de label, mover e snooze; estados vazios, de carregamento e de erro (conta com login expirado, offline).
- Resultados de busca.
- Painel de Filters.
- Tema claro das demais telas.
- Toast de desfazer.
- Hover e `⋯` por mensagem.
- Compositor em janela própria (pop out), com Cc/Bcc, assinatura e agendamento.
- Barra de contas com muitas contas (rolagem), com erro de login e com contador.
- Seletor de cor na página da conta (16 cores + personalizada).
- Menu bar extra e HUD de código.
- Conversa longa ("mostrar N anteriores").
