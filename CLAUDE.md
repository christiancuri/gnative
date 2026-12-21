# gnative — regras do projeto

Cliente Gmail nativo para macOS 26+ em Apple Silicon, **em Swift** (Swift 6, SwiftUI + AppKit). Nome `gnative`, bundle id `dev.christiancuri.gnative`.
- **Decisão de 2026-12-20:** reescrita 100% do app Rust para Swift, sem ponte nem convivência. O plano está em `docs/plans/swift-migration.md`.
- **Direção de UI:** o handoff de design em `~/workspace/design/gnative/HANDOFF.md` (barra de contas, anel de conta, linha da conversa, Settings por conta).
- O app Rust fica congelado em `legacy/` como referência de comportamento: só leitura, ninguém edita nem compila lá.

## Papéis (inegociável)
- **Orquestrador:** a sessão principal é o **Claude Opus 5.5** (`claude-opus-5-5`). Inicie com `claude --model claude-opus-5-5 --add-dir ../gnative-server`.
- **O que o Opus faz:** planeja; escreve specs, ADRs e docs; distribui tarefas; revisa diffs; roda a verificação. **O Opus nunca escreve nem edita código.**
- **Quem escreve código:** executores **Claude Sonnet 5.5** (`claude-sonnet-5-5`), os agentes `executor-*` de `.claude/agents/`. Isso cobre Swift, JS/CSS, o TypeScript do servidor, scripts, `project.yml`, `Package.swift`, `Makefile`, testes, CI e hooks.
- **Com o Opus:** docs e configuração declarativa (`docs/**`, `*.md`, `.claude/agents/*.md`, `.claude/settings.json`).
- **Custo:** no máximo 2–3 executores por vez. Levas maiores só com confirmação do usuário.

## Ciclo de trabalho
1. O Opus escreve a spec em `docs/specs/<ID>.md` (modelo `_template.md`), com a lista de arquivos sob responsabilidade e critérios de aceite mensuráveis.
2. Executores rodam em paralelo na mesma worktree, cada um só nos seus arquivos. Não use `isolation: worktree`, salvo em spike autorizado.
3. O executor roda a verificação da spec e entrega o relatório no formato fixo.
4. O Opus lê o diff, roda a verificação de novo e aceita ou devolve ao **mesmo** agente (`SendMessage`).
5. O Opus atualiza a matriz de paridade (`docs/parity/swift-matrix.md`), o quadro do plano de migração e `docs/lessons.md`.

## Projeto (mesmo padrão do UltraShot, `~/workspace/personal/screenshot`)
- **XcodeGen:** `project.yml` é a fonte única de identificadores, assinatura, entitlements e Info.plist. O `.xcodeproj` gerado fica fora do git (`make gen`).
- **Lógica:** toda a lógica e os testes ficam em pacotes SwiftPM locais em `Packages/`. O alvo do app só tem a interface e a composição.
- **Makefile:** `make gen | build | run | test | lint | release VERSION=x.y.z | publish VERSION=x.y.z`.
- **Assinatura:** Debug assinado com Apple Development. O Release sai por `scripts/release.sh`: archive com `-allowProvisioningUpdates`, export Developer ID (assinatura gerenciada pelo Xcode, sem certificado local), notarização, staple e DMG.
- **Team id:** no `.team-id` (no gitignore) ou em `$TEAM_ID`. Nunca é impresso nem commitado.
- **Notarização:** perfil `apple-notary` do notarytool, o mesmo dos outros apps.
- **Atualização:** Sparkle 2 via GitHub Releases, com `appcast.xml` em `releases/latest/download`.
  - A chave EdDSA fica no login keychain, conta `gnative` (`make sparkle-key`).
  - Só a chave pública vai no `project.yml` (`SUPublicEDKey`).
- **Distribuição:** sem App Sandbox (D-30) e com hardened runtime.

## Convenções Swift
- **Linguagem e plataforma:** Swift 6 com `SWIFT_STRICT_CONCURRENCY: complete` e `ExistentialAny`. Só arm64, macOS mínimo 26.0.
- **UI:** estado em `@Observable` isolado na `@MainActor`; AppKit só na main thread. SwiftUI por padrão; AppKit (`NSTableView`, `NSOutlineView`, toolbar, token field) quando a performance ou o comportamento pedir.
- **Sync:** sincronização e rede em `actor`s, um por conta, que não tocam na UI.
- **Seleção estável:** seleção, notificações e navegação sempre por id estável (`accountId` + caixa + thread). Um evento de uma conta nunca muda a seleção de outra.
- **Logs e erros:** `os.Logger` para logs, sem `print` em código de produto. Erros tipados nos pacotes.
- **Testes e estilo:** Swift Testing nos testes; `swiftlint lint --strict` sem violações.
- **Dependências:** só o necessário, com versão exata no `project.yml` (GRDB, Sparkle).

## Contratos com o app antigo (não mudar)
- **Keychain:** serviços `dev.christiancuri.gnative` (tokens) e `dev.christiancuri.gnative.ai` (chaves de IA).
- **Dados:** `~/Library/Application Support/gnative/mail.sqlite`, a partir do esquema `user_version` 13.
- **Preferências:** `gn.pref.*` no NSUserDefaults.
- **Push:** o protocolo v1 do `../gnative-server`.
- **Web:** a ponte JS `gn` e o scheme `x-gn://app` dos assets em `web/`.
- Os detalhes estão em `docs/plans/swift-migration.md` §3.

## Verificação mínima
- App: `make lint && make test`, depois `make build` sem warnings.
- Servidor: `pnpm lint && pnpm type-check && pnpm test` em `../gnative-server`.
- UI: capturas com contas de teste, nos temas claro e escuro, comparadas com o handoff de design quando a spec pedir.

## Commits
- Só quando o usuário mandar, com `git commit -m "$(ccm)"`.
- Nunca `--no-verify`. Nunca push, rebase ou troca de branch sem pedido.

## Sala limpa e privacidade
- **Mimestream:** só observação de caixa-preta. É proibido descompilar, interceptar TLS ou abrir/copiar recursos do pacote.
- **Pasta de design:** shaders, scripts e imagens `generated*.png` são só do mock e não entram no repositório. Ícones do mock (Lucide) são trocados pelos do app.
- **Dados pessoais:** nenhum dado pessoal real em capturas, logs, fixtures ou commits; só contas de teste. Ferramentas que escrevem no Gmail checam a allowlist `~/.config/gnative/test-accounts.toml`.
- **Segredos:** client secret OAuth, tokens e chaves Sparkle ficam só no Keychain ou em arquivos 0600 fora do repositório. Nunca no chat, em logs ou no git.

## Onde fica cada coisa
- **Ao retomar uma sessão:** leia `docs/HANDOFF.md` primeiro.
- Plano de migração: `docs/plans/swift-migration.md` · Specs: `docs/specs/` · ADRs: `docs/adr/` · Lições: `docs/lessons.md`.
- Design: `~/workspace/design/gnative/` (handoff, `exports/` e `gnative-mail.pen` pelo MCP do Pencil).
- Referência de comportamento: `legacy/` (Rust) e `docs/specs/P*` (specs do app Rust, só como histórico).
