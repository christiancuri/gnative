# ADR-0004 — Conteúdo de Settings em ilhas SwiftUI
- **Status:** aceito (pelo usuário em 2026-10-10)
- **Data:** 2026-10-10
- **Decisores:** usuário / Opus

## Contexto
No Mimestream, o conteúdo das abas de Settings é SwiftUI (`AXHostingView`) dentro de uma janela AppKit com toolbar de abas. O ADR-0001 fixa AppKit via objc2 como base da UI e admite um shim Swift mínimo para APIs que só existem em Swift (PLAN §4.6, regra dos 20%). O spike S6 testou uma ilha SwiftUI (`Form` em `NSHostingController`) hospedada numa janela de Settings criada em Rust.

## Decisão
O conteúdo de cada aba de Settings é uma ilha SwiftUI do shim estático (`shim/swift`), exposta por uma função C `gn_shim_make_settings_<aba>(...) -> NSViewController*`. O estado fica no Rust e chega por callbacks C. A janela, a toolbar de abas e a `SettingsPaneFactory` continuam em AppKit/objc2 (P1-01).

## Alternativas consideradas
- **Tudo em AppKit/objc2:** sem custo de runtime Swift. Mas reproduzir as métricas do `Form` do SwiftUI (alinhamento de rótulos, separadores, espaçamentos) à mão em 12 abas custa caro e diverge a cada versão do macOS.
- **Settings inteiro em SwiftUI (`Settings` scene):** foge do ciclo de vida AppKit do app e da toolbar de abas já aceita no P1-01.

## Consequências
- Custo medido no S6 (release, M5):
  - binário +245 KiB (+129 KiB sem símbolos);
  - link +0,18 s;
  - +15 MB de footprint;
  - +83 ms até a janela aparecer.
  O runtime Swift do sistema basta (0 rpath).
- Os pop-ups do SwiftUI dimensionam pelo conteúdo. Para bater com [30], é preciso fixar a largura: no S6, Delete Key e Default Email Reader ficaram 58–60 pt mais estreitos que a referência. Há também +2 pt de deriva vertical acumulada a partir da linha do slider.
- O shim cresce, mas o código continua todo nele e dentro da regra dos 20%.

## Validação
- `spikes/s6-swift-shim/evidence/comparison-vs-30.txt`: dx = 0 em todos os elementos.
- Testes de vazamento em `spikes/s6-swift-shim/tests/main_thread.rs`.
- Pendente: medir a abertura de Settings no app real com 12 abas, criando cada ilha só quando sua aba é aberta.

## Emenda (2026-10-11)
No P2-08, as abas Sidebar & List e Viewing foram feitas em AppKit puro (`gn-ui/src/settings/form.rs`), sem ilha SwiftUI, porque os controles são simples e ficaram mais baratos de testar. Fica admitido: uma aba pode ser AppKit puro quando o lado a lado com a referência ([30]–[41]) bater dentro dos limiares visuais; a ilha SwiftUI continua sendo o caminho para abas com métricas de `Form` difíceis de reproduzir. **Status da emenda:** aceita em 2026-10-11, depois do ajuste (P2-08b): maior desvio de 1,2 pt contra [35]/[36] nas duas abas.
