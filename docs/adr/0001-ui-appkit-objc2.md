# ADR-0001 — UI em AppKit via objc2, com shim Swift mínimo
- **Status:** aceito
- **Data:** 2026-10-10
- **Decisores:** usuário (D-04), Opus

## Contexto
O objetivo é paridade visual e comportamental com o Mimestream, que é AppKit com ilhas SwiftUI e WebKit (PLAN §2; capturas no §15). Controles nativos trazem de graça o Liquid Glass, a acessibilidade, o IME, os Serviços e o Writing Tools.

## Decisão
- A UI é AppKit, chamada de Rust via objc2: objc2 ≥ 0.6.5, crates `objc2-*` 0.3.2 e bindings manuais para as APIs do macOS 26.1+/27.
- Um shim Swift estático cobre só o que não existe em Objective-C: SwiftUI quando a paridade exigir, App Intents, FoundationModels e a Share extension.

## Alternativas consideradas
- GPUI, Slint, iced, egui e Tauri/Dioxus: não usam controles nativos.
- Híbrido Swift + núcleo Rust (UniFFI): fica como plano B.

## Consequências
- Mais `unsafe` e mais verbosidade, compensados pelo checklist objc2 (PLAN §10.5).
- Regra dos 20% para o shim Swift.
- Migração futura para objc2 0.7 / crates 0.4.

## Validação
Spike S1: interface vazia comparada ao baseline, rolagem a 120 fps e custo por tela.
