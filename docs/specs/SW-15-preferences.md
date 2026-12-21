# SW-15 — Preferências do app e por conta (modelo)
- **Executor:** executor-swift-core · **Fase:** M5 · **Depende de:** SW-33a · **Bloqueia:** SW-50, SW-51

## Objetivo
O modelo tipado de todas as preferências que os painéis de Settings vão editar, com valores padrão, persistência em `UserDefaults` (`gn.pref.*`, JSON tolerante) e observação. A UI de Settings (SW-50) só lê e grava este modelo.

## Contexto
- Referências: `legacy/crates/gn-core/src/preferences*` e `legacy/crates/gn-app/src/prefs.rs` e `settings/*` (chaves e padrões).
- O que cada painel novo mostra: `~/workspace/design/gnative/HANDOFF.md` §6 (mapa dos 16 painéis para 9 + Account + Filters) e as capturas `exports/10`–`19` e `21` e `63`.
- Decisões: `docs/design/ui-decisions.md` (sem Vacation; cache por conta em Advanced; frase em Next Selection; ⌃1…⌃9).

## Arquivos sob responsabilidade
- `Packages/GNativeKit/Sources/GNCore/Preferences/**` e `Tests/GNCoreTests/Preferences/**`.
- Em GNAppCore, só a adaptação de `Preferences.swift` para usar o modelo novo.
- Em `Packages/GNativeKit/Sources/GNStore/`: um método novo para o uso de cache por conta (bytes de blobs e do banco por conta).

## Requisitos
1. **`AppPreferences`** (app inteiro): uma struct por painel, `Codable` e `Sendable`, com padrões. Os painéis são:
   - **General:** leitor padrão, Dock e menu bar, códigos/HUD, Compose From automático e afins;
   - **Appearance:** tema, Text Size, "Use dark backgrounds for messages", densidade da lista;
   - **List & Swipes:** os 4 swipes, Next Selection, contadores Starred/Drafts, prévia;
   - **Reading & Privacy:** Conversation Order, Open Attachments In, imagens remotas, rastreadores, política de leitura;
   - **Writing:** undo send (5/10/20/30), citação, formato, templates e assinaturas (as listas ficam no store);
   - **Notifications:** global, um switch por conta, som, agenda;
   - **AI:** provedor, modelo, writing instructions;
   - **Shortcuts:** conjunto gnative, Apple Mail ou Gmail;
   - **Advanced:** logs, recriar cache e afins.
2. **`AccountPreferences`** (por `AccountID`):
   - Description (nome exibido);
   - cor (integração com o `AccountColorStore`, sem duplicar);
   - "Notify me about" (todas, só Inbox, só importantes, nenhuma) e som;
   - assinatura padrão para nova mensagem e para resposta.
3. **`PreferencesStore`** (`@Observable`, `@MainActor`):
   - lê e grava em `UserDefaults` injetável;
   - decodifica com padrão quando faltam campos ou o JSON está corrompido;
   - publica as mudanças para o domínio (por exemplo, undo send no GNSync e notificação no GNAppCore).
4. **Atalhos:** a tabela de atalhos dos 3 conjuntos, portada do legado, mais ⌃1…⌃9/⌃0 para contas. Um teste garante que não há colisões dentro de cada conjunto.
5. **Uso de cache por conta:** API no GNStore e exposição para o painel Advanced.
6. **Testes:** padrões, ida e volta, JSON corrompido, chaves antigas ausentes, colisões de atalho e uso de cache.

## Critérios de aceite
`make lint && make test` verde.

## Verificação
`make lint && make test`
