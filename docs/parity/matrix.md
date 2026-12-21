# Matriz de paridade — gnative × Mimestream 1.10.8

Versão **v0** (2026-10-10), gerada a partir do PLAN §7, das capturas do §15 e de `screenshots/menus-structure.txt`. A v1 (portão G0) acrescenta a evidência do baseline formal.

- **Status:** `não-iniciado` → `implementado` → `verificado-equivalente`. Os outros dois estados possíveis são `exceção-aprovada` e `incerto` (com o U-xx correspondente).
- Só o Opus promove uma linha para `verificado-equivalente`, depois de rodar a verificação.
- **Referência:** `[NN]` = `screenshots/NN-*.png`; `§N` = seção do PLAN; `B-xxx` = estado do catálogo do baseline (`tools/fidelity/scenarios/baseline/`).

## Janela e layout (JL)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| JL-01 | Janela principal em 3 colunas (`MainSplitView`: sidebar ~174 pt, lista ~300 pt, detalhe) | [01]; S1 | não-iniciado (spike S1 bate a geometria) | 1–2 |
| JL-02 | Toolbar: Compose na borda da sidebar; título + Filter na borda da lista; cápsula de ações; grupo Reply; busca à direita | [01]; S1 | não-iniciado (spike S1 bate a geometria) | 1–2 |
| JL-03 | Layout em 2 colunas (Hide Viewing Pane, ⌃⌘V) e toolbar compacta | [03] | não-iniciado | 2 |
| JL-04 | Customize Toolbar: itens permitidos, conjunto padrão, "Show: Icon Only" | [12] | não-iniciado | 2 |
| JL-05 | Janela de mensagem avulsa (640×480) com toolbar própria | [05] | não-iniciado | 2 |
| JL-06 | Barra de status de links ao passar o mouse | [05] | não-iniciado | 2 |
| JL-07 | Restauração do estado das janelas | §7 | não-iniciado | 2 |
| JL-08 | Várias janelas e abas do sistema (Merge All Windows etc.) | [27]; U-14 | incerto | 2 |
| JL-09 | Tela cheia | [24] | não-iniciado | 2 |
| JL-10 | Liquid Glass nos controles padrão (macOS 26+) | [01] | não-iniciado | 1–6 |

## Sidebar (SB)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| SB-01 | Favorites: Inbox, Starred, Drafts, Sent, All Mail, Spam, Trash (Snoozed com o Labs ligado) | [01] | não-iniciado | 2 |
| SB-02 | Seção da conta: Important; Categories ▸ Promotions, Social, Updates, Forums; rótulos aninhados | [04] | não-iniciado | 2 |
| SB-03 | Ícones coloridos por tipo de caixa | [01] | não-iniciado | 2 |
| SB-04 | Blocos de perfil (até 6, depois seletor; All/None) | §7; U-03 | incerto | 5 |
| SB-05 | Pastas unificadas por perfil | §7 | não-iniciado | 2 |
| SB-06 | Favoritos editáveis ("+", arrastar, Reset Favorites) | §7; [41] | não-iniciado | 3 |
| SB-07 | Badges: não lidas; totais de Starred e Drafts; Spam | [35] | não-iniciado | 2 |
| SB-08 | Menu de contexto da caixa (Mark All Messages as Read, Remove from Favorites, New Label…) | [08] | não-iniciado | 3 |
| SB-09 | Menu de contexto do rótulo (Rename, Delete, Color, Hide…) | §7 | não-iniciado | 5 |
| SB-10 | Cores de rótulo (paleta do Gmail) e aninhamento por arrastar | §7 | não-iniciado | 5 |
| SB-11 | Painel flutuante "Go to Folder…" (⇧⌘O) com busca aproximada | [11] | não-iniciado | 3 |

## Lista de mensagens (LS)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| LS-01 | Estilos Dense, Compact, Default, Expanded | [35]; B-010…B-013 | não-iniciado | 2 |
| LS-02 | Anatomia da linha: remetente em negrito, data, assunto, trecho, chip de rótulo | [01] | não-iniciado (S1 reproduz) | 2 |
| LS-03 | Linha selecionada em azul de destaque com cantos arredondados | [01] | não-iniciado (S1 reproduz) | 2 |
| LS-04 | Chips de anexo, badge de conta, marcador de importância, tag Draft | §7 | não-iniciado | 2 |
| LS-05 | Remetente desconhecido com o endereço completo | §7 | não-iniciado | 2 |
| LS-06 | Filtro (Unread/Starred/Important + In Inbox) e barra "Filtered by:" | [24]; §7 | não-iniciado | 3 |
| LS-07 | Next Selection (Row Below/Row Above/None) | [35] | não-iniciado | 3 |
| LS-08 | Swipes de borda, primário e secundário | [35] | não-iniciado | 3 |
| LS-09 | Menu de contexto da linha | [07] | não-iniciado | 3 |
| LS-10 | Arrastar para rótulo (⌥ adiciona em vez de mover) | §7 | não-iniciado | 3 |
| LS-11 | Ordenação só por data | §7 | não-iniciado | 2 |

## Conversa (CV)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| CV-01 | Cabeçalho com assunto grande e chips removíveis ("Inbox ×") | [01] | não-iniciado | 2 |
| CV-02 | Cabeçalho da mensagem: avatar com inicial colorida, remetente, To, data, ações (estrela, responder, ⋯) | [01] | não-iniciado | 2 |
| CV-03 | WebKit com um iframe por mensagem | [01] (AX) | não-iniciado | 2 |
| CV-04 | Ordem (Oldest to Newest), recolhimento, bolha de lidas, expandir tudo (⇧⌘E) | [36] | não-iniciado | 2 |
| CV-05 | Menu "(…)" por mensagem | §7 | incerto | 2 |
| CV-06 | Modo escuro: reformatação sem inversão; "Use dark backgrounds for messages" | [01] × [02]; [36] | não-iniciado | 2–6 |
| CV-07 | Show with Light/Dark Background (⌃⌘L) | [02] | não-iniciado | 2 |
| CV-08 | Imagens remotas ("Load Images") e proteção contra rastreamento | [36] | não-iniciado | 2 |
| CV-09 | Mark Messages Read (Immediately/After a delay/Manually) | [36] | não-iniciado | 2 |
| CV-10 | Anexos: Quick Look, Save All, Open With, Share, arrastar, "Open Attachments In" | [36]; §7 | não-iniciado | 2 |
| CV-11 | Banner de calendário (RSVP, agenda, conflitos, links de reunião) | §7 | não-iniciado | 5 |
| CV-12 | Find, zoom, corte de citação, Raw Source (⌥⌘U), Print/PDF | [24] | não-iniciado | 2 |
| CV-13 | Copy Link / Copy Gmail Link / Open in Gmail / Send Link to | [07]; [26] | não-iniciado | 5 |

## Busca (BU)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| BU-01 | Campo "Search for messages" na toolbar; ⌥⌘F | [01] | não-iniciado | 2 |
| BU-02 | Barra de escopo "Search: Inbox \| All Mail" | [01] | não-iniciado (S1 reproduz) | 2 |
| BU-03 | Título da lista "Search for “…”" | [01] | não-iniciado (S1 reproduz) | 2 |
| BU-04 | Tokens (endereço com Any/From/To/Cc/Bcc, assunto, rótulo, atributos, anexo) | §7 | não-iniciado | 2 |
| BU-05 | Operadores do Gmail; resultados locais mesclados | §7 | não-iniciado | 2 |

## Triagem (TR)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| TR-01 | Archive, Trash, Spam/Not Spam, Star, Unread, Important | [26] | não-iniciado | 3 |
| TR-02 | Popover "Assign labels to …" (⌘L) | [09] | não-iniciado | 3 |
| TR-03 | Popover "Move …" (⇧⌘M) com busca e Mailboxes | [10] | não-iniciado | 3 |
| TR-04 | Desfazer ações (⌘Z) | §7 | não-iniciado | 3 |
| TR-05 | Tecla Delete (Prompt/Archive…/Trash) | [30] | não-iniciado | 3 |
| TR-06 | Snooze local (Labs) | [41] | não-iniciado | 3 |
| TR-07 | Filter Messages Like These… | [07] | não-iniciado | 5 |
| TR-08 | Sons de ação ("Play sound effects for actions") | [30] | não-iniciado | 3 |

## Menus e atalhos (MN)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| MN-01 | Estrutura completa dos 9 menus | `menus-structure.txt`; [20–28] | não-iniciado | 1 |
| MN-02 | Conjunto de atalhos Default (observado) | `menus-structure.txt` | não-iniciado | 1–3 |
| MN-03 | Conjunto Apple Mail | §7 (ajuda) | não-iniciado | 3 |
| MN-04 | Conjunto Gmail (teclas simples, acordes g+) | §7 (ajuda) | não-iniciado | 3 |
| MN-05 | Itens do sistema (Services, Writing Tools, AutoFill, tiling, abas) | [20–28] | não-iniciado | 1 |
| MN-06 | Substitutions com itens próprios (Smart Lists, Markdown, Emoji Replacement, Mentions) | [22] | não-iniciado | 4 |

## Compositor (CP)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| CP-01 | Janela 800×584; toolbar Aa/emoji/anexo/Insert Image/Template/Send | [06] | não-iniciado | 4 |
| CP-02 | Campos To/Cc/Bcc/Subject; pop-up From (várias contas) | [06]; §7 | não-iniciado | 4 |
| CP-03 | Banner "Connect Google Contacts" | [06] | não-iniciado | 4 |
| CP-04 | Editor rico + atalhos de formatação (menu Format) | [23] | não-iniciado | 4 |
| CP-05 | Substituições e menções | [22]; §7 | não-iniciado | 4 |
| CP-06 | Autocompletar (fontes, ranking, blocklist, Show entire address) | [37] | não-iniciado | 4 |
| CP-07 | Anexos e imagens (Fotos, iPhone, Markup, redimensionar, limite de 25 MB) | §7 | não-iniciado | 4 |
| CP-08 | Assinaturas (Gmail + locais, por endereço, antes da citação) | [39] | não-iniciado | 4 |
| CP-09 | Templates com variáveis | [38] | não-iniciado | 4 |
| CP-10 | Desfazer envio (Disabled/5/10/20/30 s) + bandeja | [37] | não-iniciado | 4 |
| CP-11 | Send and Archive, Send Again, Forward as Attachment, Include Original Attachments | [26] | não-iniciado | 4 |
| CP-12 | Selection Quoting (Ask me…) | [37] | não-iniciado | 4 |
| CP-13 | Rascunhos sincronizados (com rótulo e estrela) | §7 | não-iniciado | 4 |
| CP-14 | Writing Tools, texto preditivo, ortografia | [22] | não-iniciado | 4 |
| CP-15 | `mailto:` e soltar arquivos no ícone do Dock | §7 | não-iniciado | 4 |

## Settings (ST)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| ST-01 | Janela com abas na toolbar; o título é o da aba; altura variável | [30–41] | não-iniciado | 5 |
| ST-02 | General | [30] | não-iniciado | 5 |
| ST-03 | Accounts: Account Information | [32a] | não-iniciado | 5 |
| ST-04 | Accounts: Inbox Categories | [32b] | não-iniciado | 5 |
| ST-05 | Accounts: Vacation | [32c] | não-iniciado | 5 |
| ST-06 | Notifications | [33] | não-iniciado | 5 |
| ST-07 | Profiles: Profile Information | [34a] | não-iniciado | 5 |
| ST-08 | Profiles: Notification Schedule | [34b] | não-iniciado | 5 |
| ST-09 | Sidebar & List | [35] | não-iniciado | 5 |
| ST-10 | Viewing | [36] | não-iniciado | 5 |
| ST-11 | Composing | [37] | não-iniciado | 5 |
| ST-12 | Templates | [38] | não-iniciado | 5 |
| ST-13 | Signatures | [39] | não-iniciado | 5 |
| ST-14 | Filters (editor do servidor) | [40] | não-iniciado | 5 |
| ST-15 | Advanced (Labs, Reset, Debug, Environment) | [41]; U-31 | não-iniciado | 5 |

## Sistema e integrações (SY)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| SY-01 | Notificações por conta + ação no banner | [33] | não-iniciado | 2 |
| SY-02 | Badge do Dock (respeita as agendas) | §7 | não-iniciado | 2 |
| SY-03 | Contador na barra de menus (até 50 não lidas) | [33] | não-iniciado | 2 |
| SY-04 | Focus Filters (perfis) | §7 | não-iniciado | 5 |
| SY-05 | Share extension | §2 | não-iniciado | 5 |
| SY-06 | Leitor de e-mail padrão (helper) | [30] | não-iniciado | 5 |
| SY-07 | AppleScript (Standard Suite + `selection`) | §2 | não-iniciado | 5 |
| SY-08 | Atualizações (Sparkle; canais Stable/Latest) | [30] | não-iniciado | 7 |
| SY-09 | Push equivalente ao Private Push + Test Push Notifications | [41]; §4.12 | não-iniciado (servidor pronto no P0-05) | 2–5 |
| SY-10 | Deep links (Copy Link universal) | §7 | não-iniciado | 5 |

## Efeitos no Gmail (GM)
| ID | Item | Referência | Status | Fase |
|---|---|---|---|---|
| GM-01 | Sync incremental via history; janela adaptativa | §4.8 | não-iniciado | 2 |
| GM-02 | Ações offline em diário | §4.8 | não-iniciado | 3 |
| GM-03 | MIME enviado equivalente (`gmail_quote`, `gmail_signature`) | §9 (S) | não-iniciado | 4 |
| GM-04 | Filtros do servidor (editar = criar + apagar) | §7 | não-iniciado | 5 |
| GM-05 | Resposta de férias via API de settings | [32c] | não-iniciado | 5 |
| GM-06 | Cores de rótulo da paleta do Gmail | §7 | não-iniciado | 5 |
| GM-07 | Categorias (`CATEGORY_*`), configuração manual | [32b] | não-iniciado | 5 |

## Exceções aprovadas (EX)
| ID | Item | Decisão | Status |
|---|---|---|---|
| EX-01 | Nome, ícone e marca próprios (`gnative`) | D-02 | exceção-aprovada |
| EX-02 | Aba Subscription substituída por About/License | D-12; [31] | exceção-aprovada |
| EX-08 | Contatos só leitura (`contacts.readonly`); o Mimestream pede escrita | D-25; J-005 | exceção-aprovada |
| EX-03 | Só inglês (o Mimestream tem 10 idiomas) | D-11 | exceção-aprovada |
| EX-04 | Infraestrutura própria (push na Cloudflare, deep links, appcast) | D-06; D-21 | exceção-aprovada |
| EX-05 | Sem banner "Trial ends…/Buy Now" | sem assinatura | exceção-aprovada |
| EX-06 | Cliente OAuth e tela de consentimento próprios | D-18 | exceção-aprovada |
| EX-07 | Só Apple Silicon (o Mimestream é universal) | requisito | exceção-aprovada |
