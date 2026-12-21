# S6 — Spike: shim Swift (ilhas SwiftUI e App Intents) + ajustes de raiz
- **Executor:** executor-platform (Claude Sonnet 5.5)
- **Fase / portão:** Fase 0 / G0
- **Depende de:** P0-01, S7 · **Bloqueia:** conteúdo das abas de Settings (Fase 5)

## Objetivo
1. Provar o shim Swift estático do PLAN §4.6, com uma ilha SwiftUI hospedada numa janela AppKit criada em Rust. A ilha é a aba **General** dos Settings, que no Mimestream é SwiftUI (AXHostingView). Comparar o resultado com [30].
2. Provar que um Focus Filter de App Intents compila e é registrado.
3. Fazer dois ajustes de raiz: D-23 e `.gitignore`.

## Contexto e referências
- PLAN §4.6; ADR-0001; captura [30] (General) e as demais de Settings [30]–[41].
- Ferramentas: Swift 6.4 e Xcode 27 (inclui `appintentsmetadataprocessor`).

## Arquivos sob responsabilidade
`shim/swift/**`, `spikes/s6-swift-shim/**`, o `Cargo.toml` raiz (só para acrescentar `objc2-core-foundation = { version = "0.3.2", default-features = false }` em `[workspace.dependencies]`, D-23) e o `.gitignore` raiz (acrescentar `.pending-teardown`).

## Fora de escopo
Os crates `gn-*`, `xtask` (salvo se o build do shim precisar de um passo no bundle; nesse caso, reporte antes), conteúdo real de Settings além da aba General.

## Requisitos
1. **Biblioteca estática** `shim/swift` compilada por `build.rs` (do crate do spike) com `swiftc -emit-library -static` e header C gerado. Ela expõe:
   - `gn_shim_make_settings_general(...) -> NSViewController*`: SwiftUI `Form` em `NSHostingController`, reproduzindo o layout de [30] com estado ligado a callbacks C;
   - uma função de versão para o teste de link.
2. **Spike Rust** (`spikes/s6-swift-shim`): abre uma janela de Settings no estilo toolbar (AppKit via objc2) com a aba General vinda do shim. Captura em `spikes/s6-swift-shim/evidence/` e comparação com [30] por medidas: posições de rótulos, controles e espaçamentos.
3. **App Intents:** um `SetFocusFilterIntent` mínimo ("Filter Profiles") compilado e processado pelo `appintentsmetadataprocessor`, com o metadata indo para o bundle do spike. Documente os flags exatos (U-25 do plano de shim).
4. **Medidas:** tamanho do binário com e sem o shim; tempo de link; se o runtime Swift do sistema basta (sem rpath).
5. **Ajustes de raiz:** D-23 e `.gitignore`, como na lista de arquivos.

## Critérios de aceite
- `cargo run -p s6-swift-shim --release` mostra a aba General em SwiftUI dentro da janela AppKit.
- O relatório traz a comparação com [30], os flags do App Intents e a recomendação (ilhas SwiftUI para Settings: sim/não).
- `cargo xtask ci` passa (se falhar por causa de outro crate em andamento, reporte).

## Verificação (comandos)
- `cargo clippy -p s6-swift-shim --all-targets -- -D warnings && cargo test -p s6-swift-shim`
- `cargo run -p s6-swift-shim --release` (com captura)
- `cargo xtask ci`

## Riscos e incertezas
Linkar SwiftUI estaticamente a partir do cargo (`-force_load`, caminhos do runtime) e registrar o App Intents fora do Xcode (U-25). Reporte o que não fechar.
