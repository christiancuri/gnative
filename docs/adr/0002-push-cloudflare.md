# ADR-0002 — Push: Cloudflare Workers + Durable Objects, com Pub/Sub do GCP
- **Status:** aceito; a validar no S9
- **Data:** 2026-10-10
- **Decisores:** usuário (D-06, D-14 a D-17, D-21), Opus

## Contexto
O Mimestream entrega os avisos de e-mail novo por um relay próprio (Private Push). O Gmail só publica no Pub/Sub, e o tópico precisa estar no mesmo projeto GCP do cliente OAuth.

## Decisão
- **GCP:** só o obrigatório — projeto pessoal, cliente OAuth, tópico e assinatura push.
- **Relay:** Cloudflare Workers (TypeScript 7, Hono, jose, zod), com um Durable Object por conta (chave `sha256(email)`) usando a hibernação de WebSocket.
- **Endereço:** começa em `*.workers.dev`.

## Alternativas consideradas
Node + Fastify (padrão copera) em Cloud Run ou Fly; Rust (axum); Bun; Rust em Workers (workers-rs).

## Consequências
- Nenhum servidor para operar e nada de Redis; o plano Free deve bastar.
- Fastify fica de fora.
- As conexões caem a cada deploy, e o cliente reconecta.
- Dependência da API de Durable Objects.

## Validação
S9: latência ponta a ponta comparada à do Mimestream (até 22/10), teste de 24 h e custo observado.
