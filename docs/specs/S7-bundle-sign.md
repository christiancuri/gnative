# S7 — Spike: empacotamento, ícone e assinatura (`cargo xtask bundle`)
- **Executor:** executor-platform (Claude Sonnet 5.5)
- **Fase / portão:** Fase 0 / G0
- **Depende de:** P0-01, P0-03 · **Bloqueia:** Fase 1

## Objetivo
Gerar `dist/gnative.app` a partir de um binário do workspace, com Info.plist, ícone, entitlements e assinatura ad-hoc com hardened runtime. Deixar pronto o caminho para Developer ID + notarização, para quando os certificados existirem (P0-10), e medir o efeito do carimbo de SDK (U-08).

## Contexto e referências
- PLAN §4.10, §5, §6; capturas do Info.plist e dos entitlements do Mimestream no PLAN §2 (só como referência de chaves; nada é copiado).
- Ícone: `resources/icon/AppIcon.icns` e `AppIcon-1024.png` (P0-03).
- Não há certificados de assinatura nesta máquina; use assinatura ad-hoc (`-s -`).
- Bundle id `dev.christiancuri.gnative`, nome `gnative`, macOS mínimo 26.0.

## Arquivos sob responsabilidade
`xtask/**`, `resources/Info.plist.in`, `resources/gnative.entitlements` e, se usar o `actool`, `resources/Assets.xcassets/**`. A pasta `dist/` é ignorada pelo git.

## Fora de escopo
Os crates `gn-*`, os spikes, notarização de verdade (sem certificado), Sparkle.

## Requisitos
1. `cargo xtask bundle [--release] [--bin <nome>]` monta `dist/gnative.app` com:
   - `Contents/MacOS/<bin>`;
   - `Contents/Info.plist` gerado do template: `CFBundleIdentifier`, `CFBundleName`, `CFBundleDisplayName`, `CFBundleShortVersionString` (do workspace), `CFBundleVersion` monotônico, `LSMinimumSystemVersion` 26.0, `NSPrincipalClass` NSApplication, `LSApplicationCategoryType` productivity, `CFBundleIconFile`/`CFBundleIconName`, `NSHighResolutionCapable`;
   - o ícone em `Contents/Resources` (`.icns`, ou `Assets.car` via `actool` se for viável sem projeto Xcode).
2. Entitlements mínimos de sandbox: `app-sandbox`, `network.client`, `files.user-selected.read-write`, `print`. Os demais entram quando forem usados.
3. Assinatura ad-hoc com `--options runtime` e os entitlements. `codesign --verify --strict --verbose=2` precisa passar. Rode `spctl --assess` e documente a falha esperada sem Developer ID.
4. `cargo xtask run` = bundle + `open`.
5. Opção `--bin s1-appkit-shell` para empacotar o spike S1, se ele já existir no momento do teste (não é obrigatório).
6. **U-08:** deixe pronto um comando que gera uma variante com `vtool -set-build-version macos 26.0 26.0 -replace` e reassina. Se o S1 existir, compare as duas variantes visualmente; senão, deixe só o procedimento.
7. Documente no relatório o fluxo com Developer ID: `codesign` de dentro para fora, `notarytool submit --keychain-profile gnative-notary --wait`, `stapler staple`.

## Critérios de aceite
- `cargo xtask bundle` gera o `.app`.
- `plutil -lint` passa; `codesign -dv --verbose=4` mostra runtime e entitlements.
- `cargo xtask ci` passa. Se ele falhar por causa de outro crate em andamento, reporte em vez de mexer.

## Verificação (comandos)
- `cargo xtask bundle && plutil -lint dist/gnative.app/Contents/Info.plist && codesign --verify --strict --verbose=2 dist/gnative.app && codesign -d --entitlements - dist/gnative.app`
- `cargo xtask ci`

## Riscos e incertezas
`actool` sem `.xcodeproj` e o formato `.icon` (U-36). Se não fechar, use o `.icns` e reporte.
