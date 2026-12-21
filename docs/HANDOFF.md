# Handoff — gnative (Swift), atualizado em 2026-12-20

## Estado
- **Reescrita:** o app foi reescrito 100% em Swift (decisão de 2026-12-20). O Rust fica congelado em `legacy/`, só como referência, e será apagado depois da paridade.
- **Padrão do projeto:** o do UltraShot (XcodeGen, `Packages/GNativeKit`, `scripts/release.sh`, Sparkle via GitHub). O repositório `christiancuri/gnative` é público, mas está **sem commits**; commit só com ordem do usuário.
- **Design:** `~/workspace/design/gnative/HANDOFF*.md`. As decisões estão em `docs/design/ui-decisions.md` e o plano em `docs/plans/swift-migration.md`.

## Specs aceitas
SW-01, SW-10, SW-11, SW-12, SW-14, SW-15, SW-20, SW-21, SW-30, SW-31, SW-32, SW-33a, SW-33b, SW-40, SW-50 e SW-53.
- `make lint && make test && make build` verdes.
- As capturas de cada spec estão em `docs/evidence/SW-*`.

## Em andamento ou pendente
- **Pendências da SW-53:** resolvidas, junto com um lote de paridade (labels, Raw Source, PDF/Print, Forward as Attachment, Format completo).
- **SW-60 aceita:** os artefatos estão em `build/release/dist/` (DMG notarizado e grampeado, app com spctl "Notarized Developer ID", appcast EdDSA). O publish só rodou em dry-run. Falta commit, tag e release, com ordem do usuário.
- **Prova real com o usuário** (`make run`): logar as 2 contas de teste e mandar e-mail para a conta 2 com a conta 1 selecionada. Esperado: só notificação e contador; o clique leva à conta 2.
- **Matriz de paridade:** `docs/parity/swift-matrix.md` ainda não foi escrita.

## Lembretes
- Neste Mac não há Rust instalado; não é preciso.
- `gnative-probe` (`Packages/GNativeKit`): faz login de uma conta de teste da allowlist e imprime só contagens.
- Em 2026-12-20, um `--help` iniciou o login por engano e uma conta fora da allowlist foi recusada, sem nada gravado. O probe foi corrigido.
