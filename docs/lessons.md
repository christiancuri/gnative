# Lições

Regras aprendidas na prática, mantidas pelo Opus. Cada entrada traz a data, o contexto e a regra.

## 2026-10-10 — captura exploratória do Mimestream
1. **Busca:** foque o campo via AX (`AXFocused`) antes de digitar. Teclas enviadas sem foco caem na lista (type-select), e o Return abre a mensagem selecionada numa janela avulsa.
2. **Antes de abrir qualquer mensagem,** confirme pelo título da janela ou pelo valor do campo que o filtro foi aplicado, **sem** ler as linhas. Só depois leia o remetente das primeiras linhas.
3. **Menus:** os itens dinâmicos (abas, lista de janelas, estados) só aparecem com o menu aberto. Extraia sempre com o menu aberto.
4. **Menus de contexto:** `AXShowMenu` não funciona nas linhas de NSTableView do Mimestream; use clique direito sintetizado.
5. **Tarja:** além dos e-mails, tarje a barra de status de links (URLs de rastreamento com token) e as linhas "To:".
6. **Toggles com título dinâmico** ("Show with Light/Dark Background"): leia o título atual antes de reverter.
7. **objc2:** use ≥ 0.6.5. A 0.6.4 tem use-after-free em release (issue #861).
8. **Automação de GUI** só controla a sessão macOS ativa. Um usuário macOS separado não é controlável a partir desta sessão.
9. **Testes do servidor:** o `@cloudflare/vitest-pool-workers` foi deprecado e renomeado para `@cloudflare/vitest-plugin` (1.4.0, aceita Vitest `^4.1 || ^5`). Use o plugin; o pool antigo só sobe com `compatibility_date` ≤ 2026-08-22.
10. **Trava de segurança do Claude Code:** scripts que rodam `rm -rf` sobre variáveis (mesmo em `mktemp`) podem ser bloqueados quando o Opus os executa. Peça ao executor para rodar essas suítes e reportar, ou teste o componente diretamente.
11. **Executores nesta sessão:** agentes de `.claude/agents/` só carregam numa sessão nova. Numa sessão já aberta, use `general-purpose` com `model: sonnet` e o arquivo do agente como instrução.

## 2026-10-10 — Fase 0, segunda leva
12. **Janela ativa nas capturas:** um app lançado pelo terminal perde o foco para o app que o controla entre ~0,4 s e ~3,5 s depois de abrir. Uma janela inativa fica toda apagada e gera diffs falsos enormes (6,6% dos pixels). Antes de capturar, confirme que a janela está ativa (semáforo vermelho) e repita se não estiver.
13. **objc2, ivars:** alinhamento maior que 8 (ex.: `u128`) só quebra em tempo de execução ("unsupported alignment 16").
14. **objc2, features:** com `default-features = false`, os nomes de feature não seguem o nome do tipo. Exemplos: `NSAccessibility` está em `NSAccessibilityProtocols` e `NSFontWeight*` em `NSFontDescriptor`.
15. **NSTableView em código:** chame `sizeLastColumnToFit()`. No estilo `Inset`, o recuo da coluna é de 16 pt.
16. **Acessório de split view (macOS 26):** use `setAutomaticallyAppliesContentInsets(false)` para controlar a altura.
17. **Carimbo de SDK (U-08):** a mesma janela com SDK 26 e SDK 27 no `LC_BUILD_VERSION` ficou idêntica ao piso de ruído no macOS 27.
18. **Gmail `messages.insert`:** `SENT` não pode ir em `labelIds` (o Gmail aplica sozinho quando o `From` é a própria conta).
19. **Acessibilidade:** `AXPress` em `NSPopUpButton` só abre o menu com o app ativo. Painéis Abrir/Salvar de apps com sandbox rodam em outro processo e respondem mal ao AX.
21. **Custo (pedido do usuário, 2026-10-10):** a leva com 8 executores em paralelo gastou demais e foi interrompida. Alguns executores ainda lançaram subagentes próprios de revisão e testes de mutação. Regras:
    - no máximo 2–3 executores por vez;
    - executores não lançam subagentes nem testes de mutação, salvo pedido explícito na spec;
    - confirme com o usuário antes de qualquer leva grande.
22. **Execução interrompida:** o executor deixa trabalho parcial no disco, que pode até compilar. Ao retomar, relance o mesmo executor pedindo para continuar a partir do que existe e conferir os requisitos.
20. **Aparência do sistema:** gravar `AppleInterfaceStyle` em defaults não troca a aparência no macOS 27. O caminho que funciona é o System Events, que exige permissão de Automação.

## 2026-10-10 — retomada da leva 3
23. **Trabalho interrompido costuma estar pronto:** das 7 tarefas relançadas, 6 já cobriam a spec e o executor só leu e verificou (2 a 3 min cada). Antes de relançar, o Opus pode rodar os testes do crate e conferir a spec; relance só o que estiver de fato incompleto. O S3, interrompido no início, precisou de implementação completa.
24. **Relatórios de executor:** um executor que "não achou" um tipo pode estar enganado (o `Contact` existia). Confira com `grep` antes de abrir pendência.
25. **Permissões do harness (2026-10-10):** o super.engineering tem runtime endurecido sem `NSAppleEventsUsageDescription`, e o macOS nega a Automação na hora, sem mostrar aviso. O harness passou a rodar numa sessão do Claude Code dentro do **iTerm**, que já tem Acessibilidade, Gravação de Tela e Automação (System Events). Confira com `gn-fidelity doctor`, que mostra o app dono das permissões. Para abrir os painéis direto no macOS 27: `open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"` (ou `Privacy_ScreenCapture`).

## 2026-10-10 — prioridade do usuário
26. **Produto antes de processo:** o usuário cortou a rodada formal do baseline ("só foca no nosso app… sem perder tempo"). Infraestrutura de verificação (harness, rodadas, portões) só entra quando destrava o produto ou o usuário pede. O padrão é construir o app e olhar o Mimestream ao vivo quando a tela pedir.
27. **Nome dos executores:** o hook de guarda lê o `agent_type`, que para agentes lançados com `name` vem com o nome da instância. Sempre lance executores com nome começando por `executor-` (ex.: `executor-core-p2-01`), senão o Edit/Write é barrado. Edição por Bash não passa pelo hook; executores devem usar Edit/Write.
28. **Teclas sintéticas e diálogos do sistema:** um executor mandou teclas pelo System Events (⌥⌘F, "from:dana") enquanto um diálogo de senha do Keychain estava na frente; as teclas caíram no campo de senha. Regra: antes de enviar eventos de teclado, conferir que o app-alvo está ativo e que não há SecurityAgent/diálogo do sistema na frente; nunca digitar com um diálogo de senha aberto. E builds/testes de exemplos usam `CARGO_TARGET_DIR` próprio para não invalidar aprovações do Keychain pendentes.
29. **Probes e eventos sintéticos não convivem (2026-10-11):** com três executores, um probe do Keychain abriu um diálogo enquanto outro executor fazia `activate` + clique sintético na mesma chamada; o clique caiu na área do diálogo. Regras: (1) probes reais que pedem Keychain só com aviso prévio ao Opus, que pausa o trabalho de GUI dos outros; (2) o cheque de diálogo e o evento sintético nunca na mesma chamada; (3) `activate` que falha aborta a sequência. A solução de fundo é a identidade `gnative-dev`, que acaba com os diálogos. (4) "Diálogo do sistema" inclui qualquer janela de `com.apple.UserNotificationCenter` (permissões como rede local, relatórios de crash), `SecurityAgent` e `CoreServicesUIAgent`; checar todos, não só o SecurityAgent.
30. **Teste instável no spike S6:** `s6-swift-shim` `core_changes_reach_the_ui_only_after_reload_and_do_not_echo` compara pixels e falhou uma vez enquanto outro executor trocava a aparência do sistema (`env apply --appearance light`); passou ao repetir. Testes por pixel não devem rodar enquanto alguém mexe em aparência/tela.
31. **Cores medidas em capturas:** o `screencapture` grava em Display P3; medir pixels sem converter para sRGB desloca ~10 níveis (o "gap" de cor do token no P4-01 era isso). Converta com `sips --matchTo '/System/Library/ColorSync/Profiles/sRGB Profile.icc'` (ou o caminho do `capture.rs` do demo do gn-compose) antes de medir.
32. **Edição de arquivo por script:** um executor zerou `crates/gn-web/Cargo.toml` com `open(p,'w').write(open(p).read())` (o `open('w')` trunca antes da leitura) e recuperou pelo próprio histórico. Executores editam com Edit/Write (lição 27); scripts de edição só leem para variável antes de abrir para escrita. Também: impressão de `WKWebView` com `runOperation` síncrono gera PDF infinito (encheu ~3 GB); usar `runOperationModalForWindow` e limitar tamanho em exemplos.
33. **Primeiro uso nunca testado:** o DMG de 2026-10-13 foi para o usuário sem onboarding, sem pedido de notificação e com o Add Account sem como recomeçar. Todos os testes partiam de uma conta já logada. Regra: antes de entregar um DMG, rode o caminho de instalação limpa (container vazio, sem contas) com um roteiro: abrir, onboarding, Add Account, cancelar e repetir, notificações. Também meça o tempo até a primeira ação chegar ao Gmail.
34. **Sync por dias foi rejeitado:** a janela inicial de 30 dias (PLAN §4.8) não serve, porque o volume por dia varia de 10 a 10 mil e-mails. Regra do usuário: paginar por **quantidade** (50 conversas por página e por caixa) e buscar mais sob demanda, como o Gmail faz. Também: abrir uma caixa não seleciona nem abre o primeiro e-mail; a lista e a conversa têm estados vazios.
