# Plano — ideias do GotEmail no gnative

- **Data:** 2026-10-14
- **Status:** aprovado pelo usuário em 2026-10-14 (fases A, B e C agora; Outlook depois do DMG de teste; rastreamento fora)
- **Specs:** P8-01 a P8-05 em `docs/specs/`
- **Pedido:** trazer para o gnative as funcionalidades do GotEmail para Mac, sem o app de iPhone, e incluir contas Outlook/Microsoft 365 para o e-mail do trabalho.

## 1. Fontes
- **Site:** https://gotemail.net/
- **Changelog completo, 0.1.0 a 0.5.3:** https://gotemail.net/whatsnew/
- **Perfil do autor no X:** https://x.com/uaghazadae. Os posts de lançamento, de 08/10 a 14/10/2026, estão listados na §8.
- **Capturas de referência**, só para uso interno e nunca no produto, em `screenshots/gotemail/`:
  - `01-hero.jpg`;
  - `02-main-window.jpg`: janela principal com sidebar escura, lista e quick reply;
  - `03-signin-codes.jpg`: os três lugares onde os códigos aparecem;
  - `04-ai-draft-summary.jpg`.

### Regra de sala limpa
Copiamos **ideias e comportamentos**, nunca código, textos, ícones nem assets. O visual continua sendo o do gnative, com o Mimestream como baseline (D-26 e D-28). Nenhuma captura do GotEmail vai para o produto ou para o site.

## 2. O que o gnative já tem (não refazer)
- **Caixas e contas:** caixas unificadas (All Inboxes, Starred, Sent, Drafts, Spam, Trash) e sidebar multi-conta (P2-13, P2-17, P2-18); "Also send as" pelos sendAs do Gmail (P5-01).
- **Organização:** rótulos do Gmail (P5-01); arrastar para o rótulo e Mark All as Read (P5-04); ⌘Z e ⇧⌘Z nas ações (P3-01).
- **Escrita e envio:** desfazer envio com atraso configurável (P4-02, P7-01); editor rico, anexos, assinaturas e templates (P4-*).
- **Leitura:**
  - push em tempo real (P2-19), o equivalente ao IMAP IDLE dele;
  - bloqueio de imagens remotas e de rastreadores (P2-10);
  - abrir em janela separada, imprimir, zoom e mensagem original (P2-15, P2-16).
- **Mac:** notificações com ações, contador no Dock e na barra de menus (P2-11, P7-01); onboarding (P7-01).
- **Snooze:** local, atrás do Labs (P3-04 a P3-07).

## 3. Inventário: o que trazer

A coluna "Ver." é a versão do GotEmail em que a funcionalidade apareceu. A coluna **F** é a fase da §4.

| # | Funcionalidade (GotEmail) | Ver. | gnative hoje | F |
|---|---|---|---|---|
| 1 | **Códigos de login e magic links:** pílula ao lado do assunto. Um clique copia o código ou abre o link | 0.3.0 | não tem | A |
| 2 | Códigos: **HUD flutuante** com Copy quando o código chega com o app em segundo plano, por cima de qualquer app | 0.3.0 | não tem | A |
| 3 | Códigos: **menu da barra de menus** com os códigos dos últimos 15 min | 0.3.0 | contador existe, lista não | A |
| 4 | **Unsubscribe em um clique** acima de mail de lista (List-Unsubscribe one-click RFC 8058, senão mailto, senão link do rodapé) | 0.5.0 | não tem | A |
| 5 | Aviso "esta mensagem trazia N rastreadores". Os rastreadores continuam bloqueados mesmo com as imagens carregadas | 0.5.0 | bloqueia, mas não conta | A |
| 6 | **Pin to Top:** conversas fixadas no topo da lista, com alfinete antes da data | 0.4.0 | não tem | A |
| 7 | **Quick reply** embaixo da mensagem, com ⌘↩ e atraso com Undo | 0.1/0.5.3 | não tem (só o compositor) | A |
| 8 | Responder a qualquer mensagem da conversa, pelo hover ou pelo menu de contexto | 0.4.3 | verificar | A |
| 9 | **Quando conta como lida:** ao selecionar, depois de 3 s, só ao abrir em janela, ou nunca | 0.5.0 | só o atraso | A |
| 10 | **Show Unread:** filtra as não lidas. A lida só sai ao trocar de mensagem, e a escolha fica salva entre execuções | 0.4.10 | verificar | A |
| 11 | **Atalhos:** os ⌘ do app, as teclas únicas do Gmail (C, R, E, #, J, K) ou personalizados | 0.3.0 | adiado no P7-01 | A |
| 12 | Organizar por conversa: liga ou desliga | 0.4.4 | adiado no P7-01 | A |
| 13 | ↑ e ↓ trocam de mensagem durante a leitura, não só na lista | 0.5.2 | verificar | A |
| 14 | Clicar num endereço (pílula, To, Cc) copia | 0.4.0 | não tem | A |
| 15 | Menu de contexto da imagem na mensagem: Open Image e Save Image… | 0.4.4 | verificar | A |
| 16 | Ocultar o ícone do Dock e viver na barra de menus. O menu tem escrever, buscar e-mail, abrir a janela e Settings | 0.4.0/0.3.0 | só o contador | A |
| 17 | **App de e-mail padrão** (mailto:), em Settings e no fim do onboarding | 0.1.8 | adiado (SY-06) | A |
| 18 | Aparência clara, escura ou automática, com a opção de sidebar sempre escura | 0.3.0 | segue o sistema | A |
| 19 | Reordenar as contas na sidebar (arrastar, ou Move Up e Move Down) | 0.4.0 | verificar | A |
| 20 | Barra azul fina de progresso sob o título durante o sync; as linhas acendem no hover | 0.5.0 | spinner do refresh | A |
| 21 | Ajustes de leitura: newsletter larga demais reduzida para caber; mail sem cores legível no escuro; endereços em texto viram links; fonte do sistema no lugar de Times | 0.4.x | verificar no gn-web | A |
| 22 | A notificação some quando o e-mail é lido, arquivado ou apagado em outro lugar | 0.5.0 | verificar | A |
| 23 | Em All Inboxes, a mesma mensagem recebida por duas contas é tratada nas duas | 0.5.3 | não tem | A |
| 24 | Contas agrupadas por provedor na sidebar, em seções recolhíveis | 0.4.10 | seções por conta | E |
| 25 | **Send Later:** agendar no compositor (mais tarde hoje, amanhã cedo, semana que vem ou uma data) | 0.5.0 | não tem | B |
| 26 | **Snooze no servidor:** a conversa fica numa pasta ou rótulo Snoozed e volta não lida | 0.5.0 | snooze local (Labs) | B |
| 27 | **Draft with AI:** descrever o e-mail em qualquer língua; o texto chega em streaming; dá para pedir ajustes; o To é preenchido se o pedido citar o endereço | 0.1.0/0.4.2 | não tem | C |
| 28 | **Resumo** de mensagem ou conversa em 2 ou 3 frases, com datas, prazos e valores destacados | 0.1.0 | não tem | C |
| 29 | **Respostas sugeridas** acima do quick reply, só quando o usuário clica | 0.5.0/0.5.2 | não tem | C |
| 30 | Faísca no quick reply que transforma a linha num pedido à IA | 0.4.0 | não tem | C |
| 31 | **Writing instructions:** como você escreve, a língua dos resumos e a despedida | 0.4.2 | não tem | C |
| 32 | **Chave própria:** Anthropic, OpenAI ou servidor compatível (OpenRouter, Groq, Ollama, LM Studio), com Test Connection | 0.1.4/0.1.6 | não tem | C |
| 33 | A IA só escreve e-mail: um pedido fora disso vira e-mail ou recusa | 0.4.3 | — | C |
| 34 | **Rastreamento do que você envia**, desligado por padrão: aberturas, cliques e confirmação de leitura | 0.5.0 | não tem | D |
| 35 | **Sino de Activity** com contador vermelho; reaberturas agrupadas ("aberto 4×") | 0.5.1/0.5.3 | não tem | D |
| 36 | **Outlook.com, Hotmail, Live e Microsoft 365** com login da Microsoft, via Microsoft Graph | 0.2.0/0.5.0 | não tem | E |
| 37 | **IMAP/SMTP genérico** (iCloud, Yahoo, AOL, Fastmail, Zoho) com senha de app e servidores pré-preenchidos | 0.1.x | não tem | F |
| 38 | Rótulos locais em contas sem rótulos nativos | 0.3.0/0.4.7 | o Gmail tem rótulos nativos | E/F |
| 39 | Erros em linguagem simples (porta bloqueada, VPN, rede de hotel); reconexão imediata ao trocar de rede ou acordar o Mac | 0.1.7/0.3.2/0.5.0 | parcial | A |
| 40 | Logo do remetente no lugar das iniciais | 0.1.x | avatar por inicial | A (opcional) |

**Fora do plano**, por pedido do usuário ou por não fazer sentido para uso pessoal:
- iPhone, TestFlight e "Move Accounts to iPhone";
- licença e compra;
- Send Feedback;
- auto-update com Sparkle, que precisa de Developer ID (P0-10). Fica para quando houver certificado.

## 4. Fases

As fases A e B usam só a API do Gmail que já temos. C e D dependem de serviços externos. E e F são o trabalho grande de provedores.

### Fase A — Ganhos rápidos (itens 1–23, 39, 40)
Três frentes em paralelo, dentro do limite de executores.

**A1. Códigos de login (itens 1–3).** O executor-core faz o detector e o executor-appkit faz a UI.
- **Detector puro**, em `gn-core` ou `gn-mime`:
  - procura códigos de 4 a 8 caracteres perto de palavras-chave em várias línguas ("code", "código", "verification", "OTP", "sign in", "login", "Anmeldecode"…);
  - procura links de login (`magic`, `signin`, `login`, `verify`, `auth` com token) no assunto e no texto;
  - testes com uma tabela de exemplos anonimizados (Notion, GitHub, Stripe, Google, Microsoft, bancos);
  - nada sai da máquina.
- **Superfícies:**
  - pílula na lista e na conversa;
  - HUD: um NSPanel que não ativa o app, visível em todos os Spaces, no canto inferior, que aparece quando o app não está em primeiro plano;
  - notificação com a ação "Copy Code";
  - menu da barra de menus abrindo com "Codes from the last 15 minutes".
- **Segurança:** o código só vai para a área de transferência com um clique. Uma opção limpa a área de transferência depois de 90 s.

**A2. Lista e leitura (itens 4–10, 13–15, 20–23).** Executor-appkit, com o executor-web nos itens 4, 5 e 21.
- **Unsubscribe:** usa os cabeçalhos `List-Unsubscribe` e `List-Unsubscribe-Post`:
  - one-click: faz o POST direto;
  - mailto: envia pela conta;
  - link: abre o navegador.

  Mostra uma faixa acima da mensagem e pede confirmação.
- **Contador de rastreadores** no `gn-web`: as regras do P2-10 já bloqueiam; falta contar por mensagem e mostrar a faixa.
- **Pin to Top:** o Gmail não tem pin, então é um metadado local por conversa no store, com migração aditiva. A lista ordena por ele e a linha mostra o alfinete.
- **Quick reply:**
  - envia pelo caminho de envio atual, com o atraso de desfazer;
  - o Undo devolve o texto à linha;
  - ⌘↩ envia, também no compositor.
- **Leitura e lista:**
  - política de leitura em Settings → Reading;
  - Show Unread;
  - ↑ e ↓ durante a leitura;
  - copiar endereço com um clique;
  - menu de contexto da imagem;
  - barra de progresso do sync.
- **Notificações e contas:**
  - notificação retirada quando o e-mail é lido em outro lugar;
  - mensagem duplicada entre contas tratada nas duas.

**A3. App e Settings (itens 11, 12, 16–19, 39, 40).** Executor-appkit e executor-platform.
- **Atalhos:** uma tabela de ações para teclas, com três conjuntos (gnative, Gmail e personalizado) e um editor em Settings → Shortcuts. As teclas únicas do Gmail só valem com a lista ou a conversa em foco, nunca num campo de texto (lição da tecla Delete do P7-01).
- **Organizar por conversa:** liga ou desliga.
- **Ocultar o Dock:** troca dinâmica da política de ativação com `NSApp.setActivationPolicy`, mais o menu completo na barra de menus.
- **App de e-mail padrão:**
  - registrar `mailto` no Info.plist (executor-platform);
  - definir o padrão com `LSSetDefaultHandlerForURLScheme`;
  - oferecer o passo no fim do onboarding.
- **Aparência e contas:**
  - aparência própria do app, com a opção de sidebar sempre escura;
  - reordenar as contas.
- **Rede:** erros em linguagem simples e reconexão quando a rede muda (`NWPathMonitor`) ou o Mac acorda.
- **Logos de remetente**, opcional e desligado por padrão: BIMI via DNS e favicon, com cache local. Buscar o logo revela ao servidor que você abriu a mensagem, por isso fica desligado.

**Aceite:**
- `cargo xtask ci` verde;
- teste por item;
- roteiro de primeiro uso (lição 33);
- um DMG para o uso diário.

### Fase B — Send Later e Snooze no servidor (itens 25, 26)
O executor-core faz o motor e o executor-appkit faz a UI.

**Send Later.** A API do Gmail não agenda envio, então o app faz isso sozinho:
- **Armazenamento:** o rascunho fica no Gmail (`drafts.create`). O horário fica no store local e também num cabeçalho `X-Gnative-Send-At`, para outro Mac recuperar.
- **Agendador** no `gn-sync`:
  - envia por timer, e também confere ao abrir o app e ao acordar o Mac;
  - se o horário passou com o Mac desligado, envia ao abrir e avisa ("sent late").
- **Caixa Scheduled**, local e unificada, com Send Now, Edit e Delete.
- **Botão Send** com um menu: as opções do GotEmail mais um seletor de data. O seletor reaproveita o parser de texto livre do P3-07.
- Envio ambíguo conferido pelo `X-Gnative-Send-Id` (U-23).

**Snooze no servidor.**
- **Adiar:** a conversa recebe o rótulo `gnative/Snoozed` e sai da INBOX. O horário fica no metadado local e num rótulo `gnative/Snoozed/<epoch>`, para sobreviver a uma reinstalação.
- **Vencer:** a conversa volta para a INBOX como não lida.
- **Labs:** o snooze sai do Labs e passa a ser o padrão, com migração do snooze local que já existe.

**Risco:** com o Mac desligado, nada sai nem volta na hora certa. O GotEmail aceita a mesma limitação. Um Worker na Cloudflare resolveria, mas exigiria guardar o refresh token no servidor, o que fica fora por padrão (D-16).

### Fase C — IA com chave própria (itens 27–33)
Executor-core (novo crate `gn-ai`), executor-appkit e executor-web.
- **Sem IA embutida paga.** É um app pessoal, e a chave do usuário fica no Keychain.
- **Provedores:**
  - **Anthropic** como padrão: `claude-sonnet-5-5`, e `claude-haiku-5-5` para respostas sugeridas e resumos curtos;
  - **OpenAI**;
  - **compatível com OpenAI** (OpenRouter, Groq, Ollama, LM Studio).

  Settings → AI tem Test Connection, que mostra qual modelo respondeu.
- **Funções:**
  - Draft with AI: numa tela própria, no compositor (o texto entra acima da assinatura e da citação, e o assunto é preenchido se estiver vazio) e pela faísca do quick reply;
  - resumo de mensagem ou conversa, com datas e valores destacados;
  - respostas sugeridas, só ao clicar;
  - writing instructions;
  - To preenchido a partir do pedido.
- **Comportamento:**
  - resposta em streaming, cancelável;
  - prompt de sistema restrito a e-mail;
  - nada é enviado sem o clique do usuário;
  - o conteúdo só sai da máquina quando o usuário pede, com um aviso na primeira vez.
- **Visual:** um brilho suave durante a escrita, que respeita Reduce Motion, no nosso estilo.

### Fase C2 — IA pelo agent SDK do usuário (complemento da C)
Além do BYOK, o app pode usar o que já está logado na máquina:
- **Claude:** o CLI `claude`, pelo Claude Agent SDK, usando a assinatura do usuário, sem chave.
- **Codex:** o CLI `codex`, da mesma forma.

O app detecta se cada CLI está instalado e autenticado, e o usuário escolhe em Settings → AI. A chamada roda num processo filho sem ferramentas, com um prompt de sistema restrito a e-mail e saída em streaming.

### Fora do plano: rastreamento de aberturas
Os itens 34 e 35 foram cortados por decisão do usuário em 2026-10-14. O bloqueio de rastreadores **recebidos** (item 5) continua.

### Observação para depois: Outlook e Microsoft 365 via Graph (itens 24, 36, 38)
O usuário decidiu fazer isto **depois** de testar o DMG das fases A, B e C. Não entra nas specs atuais.
- **Contas:** uma de trabalho num tenant M365 de outra empresa e uma pessoal (Hotmail).
- **Registro do app:** num tenant Entra **pessoal** do usuário, do tipo multi-tenant com contas pessoais, redirect `http://localhost`, permissões delegadas `Mail.ReadWrite`, `Mail.Send`, `offline_access` e `User.Read`.
  - Ninguém da empresa é avisado.
  - O consentimento no tenant de trabalho fica registrado em Enterprise apps e nos logs.
  - Se o tenant bloquear, aparece "Need admin approval"; não clicar em Request.
  - Nunca usar o client ID de terceiros.
- **E0:** trait `MailProvider` no `gn-sync`, com o Gmail como primeiro implementador e o CI verde antes de começar a E1.
- **E1:** Graph com OAuth PKCE, delta queries, `sendMail`, pastas, categorias, e subscriptions com webhook em `/v1/graph` no Worker; sem isso, polling de 60 s. Sidebar agrupada por provedor.
- **IMAP genérico (fase F):** cortado. O usuário só tem Gmail e Outlook.

## 5. Ondas de execução (no máximo 3 executores por vez)

| Onda | Spec | Executor | Conteúdo |
|---|---|---|---|
| 1 | P8-01 | executor-core | motor: detector de códigos, List-Unsubscribe, pin, Send Later, snooze no servidor, duplicata entre contas, reconexão por rede, retirada de notificações |
| 1 | P8-02 | executor-web | conversa: faixas de unsubscribe e rastreadores, quick reply, responder qualquer mensagem, pílula de código, ajustes de leitura, menu de imagem, ↑↓, copiar endereço |
| 1 | P8-03 | executor-appkit | janela principal: pílula na lista, pin, Show Unread, política de leitura, Send Later (botão e Scheduled), snooze no servidor, progresso, reordenar contas, organizar por conversa, atalhos |
| 2 | P8-04 | executor-appkit | app: HUD de código, menu da barra de menus, ocultar o Dock, aparência, app de e-mail padrão (com o executor-platform no Info.plist), erros claros, Settings → Reading, Shortcuts e AI |
| 2 | P8-05 | executor-core | `gn-ai`: BYOK (Anthropic, OpenAI, compatível) e agent SDK (claude, codex), streaming, prompts restritos |
| 3 | — | Opus | CI, roteiro de primeiro uso (lição 33), DMG |

## 6. Decisões do usuário (2026-10-14)
1. **Outlook:** sim, via Microsoft Graph, mas depois do DMG de teste.
2. **IMAP genérico:** não.
3. **Rastreamento de aberturas:** fora.
4. **IA:** BYOK e agent SDK (Claude e Codex), escolhidos em Settings → AI.
5. **Escopo:** tudo o resto, sem ordem de preferência.

## 7. Riscos
- **Google:** os escopos restritos do Gmail exigem a verificação CASA acima de 100 usuários. O autor do GotEmail citou um custo de até US$ 75 mil por ano e por isso usa IMAP no Gmail. Para uso pessoal, com 2 de 100 usuários, isso não afeta.
- **Microsoft:** numa conta de trabalho, o admin pode bloquear apps não aprovados.
- **Agenda:** Send Later e Snooze dependem do Mac ligado (fase B).
- **Rastreamento:** pode cair em filtros de spam e envolve a privacidade de terceiros.
- **Ritmo do GotEmail:** ele publica várias versões por dia. Este plano é uma foto da versão 0.5.3, de 15/10/2026.

## 8. Posts de referência (@uaghazadae)

| Data | Assunto | Link |
|---|---|---|
| 07/10 | Pergunta de design de app desktop (imagem) | https://x.com/uaghazadae/status/2107897661000974370 |
| 08/10 | Resumo de e-mails (vídeo) | https://x.com/uaghazadae/status/2108249746544500953 |
| 08/10 | **Lançamento do GotEmail** (vídeo) | https://x.com/uaghazadae/status/2108287670547849241 |
| 09/10 | 0.1.5: BYO AI, undo send, send-as, Mark All as Read (vídeo) | https://x.com/uaghazadae/status/2108575292612579377 |
| 10/10 | **0.3:** Outlook, OTP e magic links, atalhos do Gmail, rótulos, modo escuro, barra de menus (vídeo) | https://x.com/uaghazadae/status/2109008608717656194 |
| 11/10 | POV: códigos OTP na tela (vídeo) | https://x.com/uaghazadae/status/2109071665418445046 |
| 11/10 | 0.4.0: Pin to Top, assinaturas, ocultar o Dock (imagem) | https://x.com/uaghazadae/status/2109375167684030687 |
| 12/10 | 0.4.5: mais rápido, cache local (imagens) | https://x.com/uaghazadae/status/2109692109527650604 |
| 12/10 | Responder com IA (vídeo) | https://x.com/uaghazadae/status/2109716949194121360 |
| 12/10 | Gmail OAuth "pago até US$ 75k/ano" | https://x.com/uaghazadae/status/2109715508719145151 |
| 13/10 | 0.4.9: janela própria, undo/redo, ⌘↩, caixas "All" (imagens) | https://x.com/uaghazadae/status/2110101398314783168 |
| 14/10 | **v0.5:** 40× mais rápido, Send Later, Snooze, rastreamento, rastreadores bloqueados (vídeo) | https://x.com/uaghazadae/status/2110460410180579588 |
