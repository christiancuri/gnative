# SW-01 — Mover o Rust para legacy/ e criar o projeto Swift
- **Executor:** executor-platform (Claude Sonnet 5.5)
- **Fase:** M0 · **Depende de:** — · **Bloqueia:** todas as outras SW-*

## Objetivo
O repositório passa a ser um app Swift no padrão do UltraShot. `make build` gera um `gnative.app` assinado que abre uma janela vazia e tem o Sparkle ligado. `make release` gera um DMG notarizado. O app Rust fica intacto em `legacy/`, só como referência.

## Contexto
- `CLAUDE.md` (seções Projeto e Convenções Swift); `docs/plans/swift-migration.md` §2, §4 e §9.
- Modelo: `~/workspace/personal/screenshot` (`project.yml`, `Makefile`, `scripts/*.sh`, `.gitignore`, `.swiftlint.yml`, `Packages/UltraShotKit/Package.swift`). Só leitura.

## Arquivos sob responsabilidade
- **Mover para `legacy/`, sem editar o conteúdo:** `Cargo.toml`, `Cargo.lock`, `.cargo/`, `crates/`, `xtask/`, `shim/`, `spikes/`, `tools/`, `resources/`, `rust-toolchain.toml`, `rustfmt.toml`, `deny.toml`, `dist/` e `screenshots/`.
- **Apagar:** `target/` (build do Rust, regenerável).
- **Fica na raiz:** `web/`, `docs/`, `CLAUDE.md` e `.claude/`.
- **Criar:**
  - `project.yml`, `Makefile`, `.gitignore` (substitui o atual), `.swiftlint.yml`, `CHANGELOG.md` (seção 0.1.0);
  - `scripts/release.sh`, `scripts/publish.sh`, `scripts/sparkle-tools.sh`;
  - `GNative/`: alvo do app, com `GNativeApp.swift`, `Info.plist`, `GNative.entitlements` e o ícone;
  - `Packages/GNativeKit/`: `Package.swift`, um `Sources/<Módulo>/` e um `Tests/<Módulo>Tests/` por módulo;
  - `Branding/`: o ícone de origem, copiado de `legacy/resources/icon/AppIcon-1024.png`.
- **Copiar:** `.team-id` de `~/workspace/personal/screenshot/.team-id` (`cp`, sem imprimir o conteúdo; fica no gitignore).

## Fora de escopo
Qualquer funcionalidade de e-mail, o design system e o README (fica com o Opus).

## Requisitos
1. **Identificação:** produto `gnative`, bundle id `dev.christiancuri.gnative`, `MARKETING_VERSION` 0.1.0, macOS 26.0, só arm64, Swift 6 com `SWIFT_STRICT_CONCURRENCY: complete`, hardened runtime e **sem** App Sandbox (entitlements vazios).
2. **Assinatura**, como no UltraShot: Debug com Apple Development e `DEVELOPMENT_TEAM` vindo de `.team-id` ou `$TEAM_ID`, mascarado nos logs. Release por `scripts/release.sh`: archive com `-allowProvisioningUpdates`, export Developer ID, notarytool com o perfil `apple-notary`, staple, DMG, zip e `checksums.txt` em `build/release/dist`. Sem certificado local.
3. **Módulos de `Packages/GNativeKit`** (swift-tools 6.2, `.macOS(.v26)`, `ExistentialAny`): GNCore, GNDesign, GNStore, GNGmail, GNAuth, GNMime, GNSync, GNSearch, GNPush, GNAI, GNAvatar, GNWeb.
   - Cada um com um arquivo mínimo e um teste trivial em Swift Testing.
   - GNStore depende de GRDB, com a versão estável mais recente e exata. Os demais, só do necessário.
4. **Sparkle 2**, na versão exata usada pelo UltraShot (2.10.0):
   - `SPUStandardUpdaterController`, com o item "Check for Updates…" no menu do app;
   - `SUFeedURL` = `https://github.com/christiancuri/gnative/releases/latest/download/appcast.xml`;
   - `SUPublicEDKey` vindo de `make sparkle-key`, que cria a chave no login keychain com a conta `gnative` e imprime só a pública;
   - checagem automática a cada hora, como no UltraShot.
5. **Info.plist:** `CFBundleURLTypes` com `mailto`, `LSApplicationCategoryType` `public.app-category.productivity` e `NSUserNotificationsUsageDescription` (se aplicável).
6. **Janela inicial:** uma janela SwiftUI de 1440×900, mínimo 1100×640, com o texto "gnative". A barra de título é unificada com a toolbar.
7. **Makefile:** `gen`, `build`, `run`, `test` (`swift test` no pacote), `lint` (`swiftlint lint --strict`), `release VERSION= [BUILD=] [SKIP_NOTARIZE=1]`, `publish VERSION= [YES=1] [DRY_RUN=1]`, `sparkle-key` e `clean`, todos como no UltraShot.
   - O `publish.sh` publica em `christiancuri/gnative`. Ele **não** é executado nesta spec.
8. **Número do build:** o `release.sh` aceita `--build N`; o repositório ainda não tem commits.
9. **`.gitignore`:** o do UltraShot, adaptado (`gnative.xcodeproj`, `build/`, `.team-id`, chaves), mais `legacy/target/` e `legacy/dist/`.

## Critérios de aceite
- `legacy/` contém todo o app Rust, e a raiz não tem mais nenhum arquivo Rust.
- `make gen && make lint && make test && make build` passa sem warnings do nosso código.
- `make run` abre a janela. O "Check for Updates…" existe; pode falhar por falta de appcast, e isso é esperado.
- `make release VERSION=0.1.0 BUILD=1` gera um DMG notarizado e grampeado. `spctl --assess` dá `accepted` (Notarized Developer ID) no app e no DMG.
- Nenhum team id, Apple ID ou chave privada em arquivo versionável. Confira com `git status` e `rg` pelo valor do `.team-id`, sem imprimir o valor.

## Verificação (comandos)
```sh
make gen && make lint && make test && make build
make release VERSION=0.1.0 BUILD=1
spctl --assess --type execute -vv build/release/export/gnative.app   # ajuste ao caminho real
```

## Riscos e incertezas
- Se o export Developer ID automático falhar (conta ou certificado na nuvem), pare e reporte o erro mascarado. Não contorne com ad-hoc.
- Se a notarização recusar, reporte o `notarytool log` mascarado.
