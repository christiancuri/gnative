# Checklist — ações suas na Fase 0

A ordem segue o prazo do baseline: o trial do Mimestream expira em **23/10/2026** e não vamos assinar (D-13). Não cole segredos no chat (client secret, tokens, senhas); guarde onde cada item indicar.

## 1. Google Cloud — projeto pessoal (P0-07) · hoje ou amanhã
1. Em console.cloud.google.com, crie o projeto `gnative-dev` na sua conta pessoal, fora da organização Pasito. Vincule uma conta de faturamento: o Pub/Sub exige, e o custo esperado é perto de zero.
2. Ative as APIs: Gmail API, Google People API, Google Calendar API e Cloud Pub/Sub API.
3. Configure a tela de consentimento OAuth (seção "Google Auth Platform"):
   - tipo de usuário **External**, nome do app `gnative` e o seu e-mail de suporte;
   - escopos: `gmail.modify`, `gmail.settings.basic`, `gmail.labels`, `contacts.readonly`, `contacts.other.readonly`, `directory.readonly`, `calendar.events`, `openid`, `email` e `https://mail.google.com/` (os dois últimos de Gmail são usados pelo seed nas contas de teste);
   - **feito (D-24):** In production, sem verificação e sem logo. No login, use "Advanced → Go to gnative (unsafe)". Não envie para verificação.
4. Crie o cliente OAuth do tipo **App para computador (Desktop)**, com o nome `gnative macOS`. Baixe o JSON e guarde fora do repositório:
   ```sh
   mkdir -p ~/.config/gnative && chmod 700 ~/.config/gnative
   mv ~/Downloads/client_secret_*.json ~/.config/gnative/oauth-client.json
   chmod 600 ~/.config/gnative/oauth-client.json
   ```
5. Pub/Sub (pode adiantar agora; a assinatura push fica para o S9, quando o Worker tiver URL):
   - crie o tópico `gmail-push` e dê o papel **Pub/Sub Publisher** a `gmail-api-push@system.gserviceaccount.com`;
   - crie a service account `pubsub-push`, sem chaves; ela assina o JWT OIDC da assinatura push.
6. Me passe o ID do projeto. Ele não é segredo.

## 2. Contas de teste (P0-08) · hoje ou amanhã
1. Crie 2 ou 3 contas Gmail gratuitas só para teste, com nomes fictícios.
2. Crie 1 usuário de teste no Workspace, para cobrir os recursos de Workspace como Directory. Pode ser no pasito.ai, se você for admin, ou em outro domínio que você controle.
3. Liste os endereços na allowlist que impede o seed de tocar em qualquer outra conta. O arquivo é `~/.config/gnative/test-accounts.toml`, com permissão 0600:
   ```toml
   accounts = ["conta.teste.a@gmail.com", "conta.teste.b@gmail.com", "usuario-teste@seu-dominio"]
   ```

## 3. Janela de captura do baseline (P0-12) · até 22/10
A automação de interface só controla a sessão ativa do macOS, então o baseline roda no seu usuário:
1. **Feito (2026-10-10):** a conta real foi removida do Mimestream, e as 2 contas de teste foram adicionadas. Ao fim do baseline, você pode adicionar a sua conta de volta.
2. Não instale atualizações do Mimestream: a 1.10.8 é o baseline.
3. Durante as rodadas (combinamos os horários), não use o Mac. O harness troca a aparência entre clara e escura, move janelas e envia teclas.
4. **Feito (2026-10-10):** o harness roda a partir do **iTerm**, que tem Acessibilidade, Gravação de Tela e Automação (`gn-fidelity doctor` ok). Mantenha as permissões até o baseline terminar.
5. **Permissão de Automação** (para o harness trocar entre aparência clara e escura): feito pelo iTerm. Para repetir, rode no iTerm e aceite o aviso do macOS:
   ```sh
   ./tools/fidelity/.build/release/gn-fidelity env prompt-automation
   ```
6. **Dispensado (2026-10-10):** a conta real foi **removida** do Mimestream, que agora só tem as 2 contas de teste. Não há nome real para tarjar. Se a conta real voltar antes do fim do baseline, crie `~/.config/gnative/redact-patterns.txt` antes da rodada.
7. **Popular as contas de teste:** depois dos itens 1 e 2, rode para cada conta `cargo run -p seed-mailbox -- auth --account <conta>` (abre o navegador) e me avise. O `apply` eu acompanho com você.

## 4. Cloudflare (P0-09) · antes do S9
1. Crie uma conta gratuita, se ainda não tiver, e escolha o subdomínio `*.workers.dev`.
2. Quando eu avisar que o scaffold está pronto, rode `pnpm dlx wrangler login` dentro de `../gnative-server`. Ele abre o navegador.

## 5. Apple Developer (P0-10) · antes do S7
Esta máquina não tem certificados de assinatura instalados: `security find-identity` mostrou 0.
1. No Xcode, abra Settings → Accounts, adicione o Apple ID do seu time e, em Manage Certificates, crie **Developer ID Application** e **Apple Development**.
2. Para a notarização, gere uma senha de app em appleid.apple.com e rode o comando abaixo. A senha fica no Keychain.
   ```sh
   xcrun notarytool store-credentials gnative-notary --apple-id <seu Apple ID> --team-id <TEAM ID>
   ```

## 6. Workspace pasito.ai (U-35) · no primeiro login
Se o login com a conta @pasito.ai for bloqueado por política de apps não verificados, vá ao Admin console → Segurança → Controles de API → Gerenciar acesso de apps de terceiros e marque o client ID do `gnative` como **Confiável**.

## Certificado de assinatura de desenvolvimento (2026-10-10)
Sem ele, o macOS pede a senha do Keychain a cada build do gnative (assinatura ad-hoc muda o designated requirement).
1. Keychain Access → menu Keychain Access → Certificate Assistant → Create a Certificate…
2. Name: `gnative-dev` · Identity Type: Self Signed Root · Certificate Type: Code Signing → Create.
3. O `cargo xtask bundle` passa a usar `gnative-dev` sozinho. No primeiro lançamento do app assinado, digite a senha e clique em **Always Allow**; depois disso, sem prompts nos builds seguintes.
