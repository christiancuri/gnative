# SW-60 — Release 0.2.0: Sparkle, DMG notarizado e appcast
- **Executor:** executor-platform · **Fase:** M7 · **Depende de:** todas as SW anteriores · **Bloqueia:** —

## Objetivo
Gerar a primeira versão utilizável do app Swift: DMG assinado com Developer ID, notarizado e grampeado, com o `appcast.xml` do Sparkle assinado com EdDSA. Fica tudo pronto para publicar em `christiancuri/gnative`, mas **nada é publicado sem o usuário mandar**.

## Contexto
- Padrão do UltraShot: `~/workspace/personal/screenshot/scripts/release.sh`, `publish.sh` e `sparkle-tools.sh` (`generate_appcast`, `sign_update`).
- Os scripts do gnative já foram adaptados na SW-01.
- Chave EdDSA no login keychain, conta `gnative`.

## Arquivos sob responsabilidade
`scripts/**`, `Makefile`, `project.yml` (versão e chaves do Sparkle, e o que for necessário para App Intents) e `CHANGELOG.md`.

## Requisitos
1. **Versão:** `MARKETING_VERSION` 0.2.0. O CHANGELOG ganha a seção 0.2.0, resumindo o app Swift: contas com cor, barra de contas, conversa, compositor, IA, Settings por conta, menu bar e HUD.
2. **`make release VERSION=0.2.0 BUILD=2`:** gera `gnative-0.2.0.dmg`, o zip e `checksums.txt`, notarizados e grampeados. O app tem que passar no `spctl` com `Notarized Developer ID`.
3. **Appcast:**
   - `make publish VERSION=0.2.0 DRY_RUN=1` monta o `appcast.xml` assinado com a chave `gnative`, com a URL de download em `https://github.com/christiancuri/gnative/releases/download/v0.2.0/...` e as notas tiradas do CHANGELOG;
   - imprime o plano (tag, release, assets) **sem** fazer push nem criar a release.
4. **Prova do update:** uma build local 0.1.0 aponta para um appcast servido de `file://` ou de um servidor local temporário e encontra a 0.2.0, que valida a assinatura EdDSA. Documente os passos no relatório. Se o Sparkle exigir https, use `python3 -m http.server` com uma substituição temporária do `SUFeedURL` por variável só em Debug, e reverta depois.
5. **Focus Filter:** confirme se o App Intents exige `NSAppIntentsPackage`/metadados no build de Release. O `appintentsmetadataprocessor` reclamava de "no AppIntents.framework dependency". Ajuste o que precisar no `project.yml` e reporte.

## Critérios de aceite
- DMG 0.2.0 notarizado, com `spctl` accepted.
- `appcast.xml` assinado.
- `publish` em dry-run mostrando o plano.
- Prova do update documentada.

## Verificação
`make lint && make test && make release VERSION=0.2.0 BUILD=2 && make publish VERSION=0.2.0 DRY_RUN=1`

## Riscos
Push, tag e criação da release no GitHub só acontecem com ordem explícita do usuário. O repositório ainda não tem commits.
