# ADR-0003 — Ferramentas de fidelidade em Swift
- **Status:** aceito
- **Data:** 2026-10-10
- **Decisores:** Opus

## Contexto
O baseline precisa ficar pronto até 22/10, porque o trial do Mimestream expira em 23/10. As APIs envolvidas (Acessibilidade, ScreenCaptureKit, Vision/OCR, CGEvent) são nativas da Apple, e as ferramentas provisórias já funcionam em Swift.

## Decisão
`tools/fidelity` é um pacote SwiftPM (`gn-fidelity`). Não é código do produto e não entra no app.

## Alternativas consideradas
Rust com `objc2-application-services` e `objc2-screen-capture-kit`: chegaria ao mesmo resultado mais devagar.

## Consequências
Duas linguagens no repositório. A regra "só o Sonnet escreve código" vale igual.

## Validação
P0-04 e o uso no baseline.
