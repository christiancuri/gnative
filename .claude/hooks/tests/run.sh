#!/usr/bin/env bash
# Suíte do hook guard-code-edits.sh (spec P0-02).
# Uso: bash .claude/hooks/tests/run.sh   (de qualquer diretório; exit 1 se algo falhar)
#
# Hermética: copia o script para uma árvore temporária
#   <sandbox>/.superconductor/{gnative,gnative-server}/.claude/hooks/
# e acessa tudo também pelo link simbólico .super.engineering -> .superconductor
# (como no Superconductor). No fim roda alguns testes com o script real do
# repositório, confere se a cópia do gnative-server é idêntica e mede o tempo.
# Roda no bash 3.2 do macOS.

set -u

HERE=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
HOOK=$(cd -P "$HERE/.." && pwd -P)/guard-code-edits.sh
REPO=$(cd -P "$HERE/../../.." && pwd -P)
SERVER_DIR=$(cd -P "$REPO/../gnative-server" 2>/dev/null && pwd -P || true)

command -v jq >/dev/null 2>&1 || { echo "jq não encontrado" >&2; exit 2; }
[ -f "$HOOK" ] || { echo "hook não encontrado: $HOOK" >&2; exit 2; }

SB=$(mktemp -d "${TMPDIR:-/tmp}/guard-hook-tests.XXXXXX") || { echo "mktemp falhou" >&2; exit 2; }
trap 'rm -rf "$SB"' EXIT
ERRF=$SB/stderr
NL=$'\n'

PASS=0
FAIL=0
ok() {
  PASS=$((PASS + 1))
  printf 'ok    %s\n' "$1"
}
bad() {
  FAIL=$((FAIL + 1))
  printf 'FAIL  %s\n      %s\n' "$1" "$2"
}
section() { printf '\n== %s\n' "$1"; }

# --- sandbox -----------------------------------------------------------------
REAL=$SB/.superconductor
ALIAS=$SB/.super.engineering
G=$REAL/gnative
S=$REAL/gnative-server
GA=$ALIAS/gnative
SA=$ALIAS/gnative-server
OUTSIDE=$SB/outside

mkdir -p "$G/.claude/hooks" "$G/.claude/agents" "$G/docs/specs" "$G/screenshots" \
  "$G/crates/gn-core/src" "$G/crates/gn core/src" "$G/tools" \
  "$S/.claude/hooks" "$S/src" "$S/docs" "$OUTSIDE" \
  "$SB/solo/gnative-server/.claude/hooks" "$SB/solo/other/.claude/hooks"
ln -s .superconductor "$ALIAS"
cp "$HOOK" "$G/.claude/hooks/"
cp "$HOOK" "$S/.claude/hooks/"
cp "$HOOK" "$SB/solo/gnative-server/.claude/hooks/"
cp "$HOOK" "$SB/solo/other/.claude/hooks/"
: >"$G/crates/gn-core/src/lib.rs"
: >"$G/docs/specs/P0-02.md"
ln -s ../crates "$G/docs/to-crates"                       # pasta de docs que aponta para código
ln -s ../crates/gn-core/src/lib.rs "$G/docs/lib-link.md"  # arquivo de doc que aponta para código
ln -s ../crates/gn-core/src/novo.rs "$G/docs/dangling.md" # link solto que aponta para código
ln -s loop-b "$G/docs/loop-a.md"                          # ciclo de links
ln -s loop-a.md "$G/docs/loop-b"
ln -s "$OUTSIDE" "$G/docs/out" # pasta de docs que aponta para fora das raízes

BASH_BIN=$(command -v bash)
mkdir -p "$SB/bin-nojq" "$SB/bin-brokenjq"
ln -s "$BASH_BIN" "$SB/bin-nojq/bash"
ln -s "$BASH_BIN" "$SB/bin-brokenjq/bash"
printf '#!/bin/sh\necho "jq quebrado" >&2\nexit 3\n' >"$SB/bin-brokenjq/jq"
chmod +x "$SB/bin-brokenjq/jq"

HG=$G/.claude/hooks/guard-code-edits.sh
HS=$S/.claude/hooks/guard-code-edits.sh
HGA=$GA/.claude/hooks/guard-code-edits.sh
HSOLO=$SB/solo/gnative-server/.claude/hooks/guard-code-edits.sh
HOTHER=$SB/solo/other/.claude/hooks/guard-code-edits.sh

# --- helpers -----------------------------------------------------------------
CALL_HOME=$HOME
CALL_PATH=$PATH
OUT=
RC=0

# call HOOK PAYLOAD: roda o hook; deixa a saída em OUT, o exit em RC e o stderr em ERRF.
call() {
  OUT=$(printf '%s' "$2" | HOME=$CALL_HOME PATH=$CALL_PATH "$1" 2>"$ERRF")
  RC=$?
}

# pl FERRAMENTA CHAVE CAMINHO [AGENT_TYPE]: payload do PreToolUse.
# Sem AGENT_TYPE é a thread principal (sem agent_id), como no Claude Code.
pl() {
  jq -nc --arg tool "$1" --arg key "$2" --arg path "$3" --arg agent "${4:-}" --arg cwd "$G" '
    {session_id: "s1", hook_event_name: "PreToolUse", cwd: $cwd, tool_name: $tool, tool_input: {($key): $path}}
    + (if $agent == "" then {} else {agent_id: "agent-1", agent_type: $agent} end)'
}
main_edit() { pl Edit file_path "$1"; }   # thread principal edita $1
by() { pl Edit file_path "$2" "$1"; }      # subagente $1 edita $2

# allow NOME HOOK PAYLOAD: espera "permitir" (sem saída, exit 0, sem stderr).
allow() {
  local name=$1
  call "$2" "$3"
  if [ "$RC" -ne 0 ]; then
    bad "$name" "esperava exit 0; obtido $RC"
  elif [ -n "$OUT" ]; then
    bad "$name" "esperava permitir (sem saída); obtido: $OUT"
  elif [ -s "$ERRF" ]; then
    bad "$name" "stderr não vazio: $(head -c 200 "$ERRF")"
  else
    ok "$name"
  fi
}

# deny NOME HOOK PAYLOAD [TRECHO_DO_MOTIVO]: espera o JSON de "deny" em uma linha, exit 0.
deny() {
  local name=$1 needle=${4:-} decision event reason
  call "$2" "$3"
  if [ "$RC" -ne 0 ]; then
    bad "$name" "esperava exit 0; obtido $RC"
    return
  fi
  if [ -s "$ERRF" ] && [ "${ALLOW_STDERR:-0}" != 1 ]; then
    bad "$name" "stderr não vazio: $(head -c 200 "$ERRF")"
    return
  fi
  case $OUT in
    '')
      bad "$name" "esperava deny; a saída veio vazia (permitiu)"
      return
      ;;
    *"$NL"*)
      bad "$name" "a saída tem mais de uma linha"
      return
      ;;
  esac
  decision=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecision // ""' 2>/dev/null)
  event=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.hookEventName // ""' 2>/dev/null)
  reason=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""' 2>/dev/null)
  if [ "$decision" != deny ] || [ "$event" != PreToolUse ] || [ -z "$reason" ]; then
    bad "$name" "JSON de decisão inesperado: $OUT"
    return
  fi
  if [ -n "$needle" ]; then
    case $reason in
      *"$needle"*) ;;
      *)
        bad "$name" "motivo sem '$needle': $reason"
        return
        ;;
    esac
  fi
  ok "$name"
}

REASON_BASE='Código só é editado por executores Sonnet 5.5 (executor-*).'
REASON_MAIN="$REASON_BASE Escreva uma spec e delegue."

# =============================================================================
section "Spec: permitir"
allow "doc editado pela thread principal" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")"
allow ".rs editado por executor-core" "$HG" "$(by executor-core "$G/crates/gn-core/src/lib.rs")"
allow "caminho em /tmp" "$HG" "$(main_edit /tmp/guard-hook-fora-das-raizes.rs)"
allow "payload sem caminho (Bash)" "$HG" '{"tool_name":"Bash","tool_input":{"command":"echo x > crates/a.rs"}}'

section "Spec: negar"
deny ".rs pela thread principal (motivo exato da spec)" "$HG" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
deny "Cargo.toml pela thread principal" "$HG" "$(main_edit "$G/Cargo.toml")" "$REASON_MAIN"
deny ".ts do servidor pela thread principal" "$HG" "$(main_edit "$S/src/server.ts")" "$REASON_MAIN"
deny "o próprio hook (gnative) pela thread principal" "$HG" "$(main_edit "$G/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
deny "o próprio hook (gnative-server) pela thread principal" "$HS" "$(main_edit "$S/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
deny ".rs editado por Explore" "$HG" "$(by Explore "$G/crates/gn-core/src/lib.rs")" "'Explore'"
deny ".rs editado por reviewer" "$HG" "$(by reviewer "$G/crates/gn-core/src/lib.rs")" "'reviewer'"
deny ".rs editado por general-purpose" "$HG" "$(by general-purpose "$G/crates/gn-core/src/lib.rs")" "'general-purpose'"
deny "motivo do subagente repete a regra" "$HG" "$(by Explore "$G/crates/gn-core/src/lib.rs")" "$REASON_BASE"
deny "NotebookEdit (.ipynb) pela thread principal" "$HG" "$(pl NotebookEdit notebook_path "$G/tools/analise.ipynb")" "$REASON_MAIN"
allow "NotebookEdit (.ipynb) por executor-tools" "$HG" "$(pl NotebookEdit notebook_path "$G/tools/analise.ipynb" executor-tools)"
deny "caminho com .. que sai de docs/ para código" "$HG" "$(main_edit "$G/docs/../crates/gn-core/src/lib.rs")" "$REASON_MAIN"

# =============================================================================
section "Doc × código dentro das raízes (thread principal)"
for rel in CLAUDE.md README.md crates/gn-core/README.md docs/adr/0001.md docs/dados.txt \
  screenshots/01.png .claude/agents/executor-core.md .claude/agents/notas.txt \
  .claude/settings.json .claude/settings.local.json .claude/hooks/README.md; do
  allow "doc: $rel" "$HG" "$(main_edit "$G/$rel")"
done
allow "doc no servidor: CLAUDE.md" "$HG" "$(main_edit "$S/CLAUDE.md")"
allow "doc no servidor: docs/api.md" "$HS" "$(main_edit "$S/docs/api.md")"
for rel in Cargo.toml Cargo.lock .gitignore .github/workflows/ci.yml xtask/src/main.rs shim/Package.swift \
  resources/Info.plist web/index.html web/app.js crates/gn-core/docs/modulo.rs \
  .claude/settings.json.bak .claude/hooks/guard-code-edits.sh .claude/hooks/tests/run.sh; do
  deny "código: $rel" "$HG" "$(main_edit "$G/$rel")" "$REASON_MAIN"
done
for rel in package.json pnpm-lock.yaml src/server.ts src/rotas/health.test.ts biome.json; do
  deny "código no servidor: $rel" "$HS" "$(main_edit "$S/$rel")" "$REASON_MAIN"
done
allow "doc: subagente não executor também pode (Explore em docs/)" "$HG" "$(by Explore "$G/docs/specs/P0-02.md")"

# =============================================================================
section "Agentes"
for agent in executor-core executor-appkit executor-web executor-platform executor-tools executor-server; do
  allow "$agent edita .rs" "$HG" "$(by "$agent" "$G/crates/gn-core/src/lib.rs")"
done
allow "executor-server edita .ts do servidor" "$HS" "$(by executor-server "$S/src/server.ts")"
allow "executor-platform edita o próprio hook" "$HG" "$(by executor-platform "$G/.claude/hooks/guard-code-edits.sh")"
for agent in Explore reviewer general-purpose Plan statusline-setup claude; do
  deny "$agent não edita .rs" "$HG" "$(by "$agent" "$G/Cargo.toml")" "'$agent'"
done
for agent in executor my-executor-core Executor-core executorcore; do
  deny "agent_type '$agent' não conta como executor" "$HG" "$(by "$agent" "$G/Cargo.toml")" "'$agent'"
done
deny "agent_id sem agent_type" "$HG" \
  "$(jq -nc --arg p "$G/Cargo.toml" '{agent_id: "a1", tool_name: "Edit", tool_input: {file_path: $p}}')" "sem agent_type"
deny "agent_type executor-* sem agent_id (thread principal com --agent): nega" "$HG" \
  "$(jq -nc --arg p "$G/Cargo.toml" '{agent_type: "executor-core", tool_name: "Edit", tool_input: {file_path: $p}}')" "$REASON_MAIN"

# =============================================================================
section "Ferramentas e formatos de payload"
deny "Write em Cargo.toml pela thread principal" "$HG" "$(pl Write file_path "$G/Cargo.toml")" "$REASON_MAIN"
allow "Write em Cargo.toml por executor-platform" "$HG" "$(pl Write file_path "$G/Cargo.toml" executor-platform)"
allow "tool_input ausente" "$HG" '{"tool_name":"Bash"}'
allow "tool_input vazio" "$HG" '{"tool_name":"Bash","tool_input":{}}'
allow "file_path vazio (com cwd dentro da raiz)" "$HG" \
  "$(jq -nc --arg cwd "$G/crates" '{cwd: $cwd, tool_name: "Edit", tool_input: {file_path: ""}}')"
allow "file_path que não é texto" "$HG" '{"tool_name":"Edit","tool_input":{"file_path":5}}'
deny "file_path (doc) + notebook_path (código): basta um de código" "$HG" \
  "$(jq -nc --arg a "$G/docs/x.md" --arg b "$G/tools/a.ipynb" '{tool_name: "NotebookEdit", tool_input: {file_path: $a, notebook_path: $b}}')" "$REASON_MAIN"

# =============================================================================
section "Normalização de caminhos"
allow ".. que sai de código para docs/" "$HG" "$(main_edit "$G/crates/../docs/specs/novo.md")"
deny ".. depois de componente que não existe (sai de docs/ para código)" "$HG" "$(main_edit "$G/docs/nao-existe/../../crates/gn-core/src/novo.rs")" "$REASON_MAIN"
allow ".. depois de componente que não existe (volta para docs/)" "$HG" "$(main_edit "$G/crates/nao-existe/../../docs/dados.txt")"
allow "componentes . em doc" "$HG" "$(main_edit "$G/docs/./specs/./novo.md")"
deny "componentes . em código" "$HG" "$(main_edit "$G/./crates/./novo.rs")" "$REASON_MAIN"
deny "barras duplas" "$HG" "$(main_edit "$G//crates//novo.rs")" "$REASON_MAIN"
deny ".. que sai do gnative para o gnative-server" "$HG" "$(main_edit "$G/docs/../../gnative-server/src/server.ts")" "$REASON_MAIN"
allow ".. que sai das raízes" "$HG" "$(main_edit "$G/../outside/novo.rs")"
allow "pasta vizinha com prefixo parecido (gnative-extra) não é raiz" "$HG" "$(main_edit "$REAL/gnative-extra/crates/novo.rs")"
allow ".. além da raiz do filesystem" "$HG" "$(main_edit /../../../tmp/guard-hook-fora-das-raizes.rs)"
allow "o próprio sandbox fora das raízes" "$HG" "$(main_edit "$OUTSIDE/novo.rs")"
deny "raiz acessada pelo link (.super.engineering): código" "$HG" "$(main_edit "$GA/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "raiz acessada pelo link: doc" "$HG" "$(main_edit "$GA/docs/specs/P0-02.md")"
allow "raiz acessada pelo link: executor edita código" "$HG" "$(by executor-core "$GA/crates/gn-core/src/lib.rs")"
deny "servidor acessado pelo link: código" "$HG" "$(main_edit "$SA/src/server.ts")" "$REASON_MAIN"
deny "hook executado pelo link: código pelo caminho real" "$HGA" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "hook executado pelo link: doc" "$HGA" "$(main_edit "$G/docs/specs/P0-02.md")"
deny "hook executado pelo link: o próprio hook pelo link" "$HGA" "$(main_edit "$GA/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
PHYS=$(cd -P "$G" && pwd -P)
deny "raiz escrita no caminho físico (/private/var e afins)" "$HG" "$(main_edit "$PHYS/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
deny "pasta de docs que é link para código" "$HG" "$(main_edit "$G/docs/to-crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "pasta de docs que é link para código: executor edita" "$HG" "$(by executor-core "$G/docs/to-crates/gn-core/src/lib.rs")"
deny "arquivo .md que é link para código" "$HG" "$(main_edit "$G/docs/lib-link.md")" "$REASON_MAIN"
deny "link solto (.md) que aponta para código" "$HG" "$(main_edit "$G/docs/dangling.md")" "$REASON_MAIN"
deny "ciclo de links simbólicos nega por segurança" "$HG" "$(main_edit "$G/docs/loop-a.md")" "ciclo de links"
allow "pasta de docs que é link para fora das raízes" "$HG" "$(main_edit "$G/docs/out/novo.rs")"
deny "diretórios novos (que ainda não existem): código" "$HG" "$(main_edit "$G/crates/gn-novo/src/fundo/lib.rs")" "$REASON_MAIN"
allow "diretórios novos: executor cria código" "$HG" "$(by executor-core "$G/crates/gn-novo/src/fundo/lib.rs")"
allow "diretórios novos: doc" "$HG" "$(main_edit "$G/docs/novo/fundo/nota.md")"
deny "caixa diferente na raiz não escapa (APFS é case-insensitive)" "$HG" "$(main_edit "$REAL/GNATIVE/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "caixa diferente na raiz não bloqueia doc" "$HG" "$(main_edit "$REAL/GNATIVE/docs/specs/P0-02.md")"
allow "espaços e acentos em doc" "$HG" "$(main_edit "$G/docs/relatório final.md")"
deny "espaços em código" "$HG" "$(main_edit "$G/crates/gn core/src/lib.rs")" "$REASON_MAIN"
allow "quebra de linha no nome (doc que não é .md)" "$HG" "$(main_edit "$G/docs/a${NL}b.rs")"
deny "quebra de linha no nome (código)" "$HG" "$(main_edit "$G/crates/a${NL}b.rs")" "$REASON_MAIN"
deny "caracteres de glob em código" "$HG" "$(main_edit "$G/crates/*.rs")" "$REASON_MAIN"
allow "caracteres de glob em doc" "$HG" "$(main_edit "$G/docs/[x]*.txt")"

TILDE='~' # ~ literal no payload: o hook o expande com $HOME
CALL_HOME=$SB
deny "~ expandido (código)" "$HG" "$(main_edit "$TILDE/.superconductor/gnative/crates/novo.rs")" "$REASON_MAIN"
allow "~ expandido (doc que não é .md)" "$HG" "$(main_edit "$TILDE/.superconductor/gnative/docs/dados.txt")"
allow "~ expandido (fora das raízes)" "$HG" "$(main_edit "$TILDE/outside/novo.rs")"
CALL_HOME=$HOME

deny "caminho relativo + cwd do payload (código)" "$HG" "$(main_edit "crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "caminho relativo + cwd do payload (doc)" "$HG" "$(main_edit "docs/specs/P0-02.md")"
deny "caminho relativo + cwd do payload (.. para código)" "$HG" "$(main_edit "docs/../crates/novo.rs")" "$REASON_MAIN"
cd "$G" || exit 2
deny "caminho relativo sem cwd no payload usa o cwd do processo" "$HG" \
  "$(jq -nc '{tool_name: "Edit", tool_input: {file_path: "Cargo.toml"}}')" "$REASON_MAIN"
cd "$HERE" || exit 2

section "Invocação do hook: caminho relativo (como no settings.json) e link simbólico"
cd "$G" || exit 2
deny "invocado por caminho relativo (.claude/hooks/...): código" ".claude/hooks/guard-code-edits.sh" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "invocado por caminho relativo (.claude/hooks/...): doc" ".claude/hooks/guard-code-edits.sh" "$(main_edit "$G/docs/specs/P0-02.md")"
deny "invocado por ./ : o próprio hook" "./.claude/hooks/guard-code-edits.sh" "$(main_edit "$G/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
cd "$G/docs/specs" || exit 2
deny "invocado de uma subpasta (../../.claude/hooks/...)" "../../.claude/hooks/guard-code-edits.sh" "$(main_edit "$G/Cargo.toml")" "$REASON_MAIN"
allow "invocado de uma subpasta: executor edita código" "../../.claude/hooks/guard-code-edits.sh" "$(by executor-core "$G/Cargo.toml")"
cd "$HERE" || exit 2
# Hook instalado por link simbólico: a raiz é onde o link está, não onde está o alvo.
mkdir -p "$SB/solo/linked/.claude/hooks"
ln -s "$HG" "$SB/solo/linked/.claude/hooks/guard-code-edits.sh"
HLINK=$SB/solo/linked/.claude/hooks/guard-code-edits.sh
deny "hook instalado por link: protege o repositório do link" "$HLINK" "$(main_edit "$SB/solo/linked/src/novo.rs")" "$REASON_MAIN"
allow "hook instalado por link: não protege o repositório do alvo" "$HLINK" "$(main_edit "$G/crates/gn-core/src/lib.rs")"

section "Raízes: o repositório do script e só os irmãos que existem"
deny "gnative: repositório do próprio script (vê o gnative-server ao lado)" "$HG" "$(main_edit "$S/src/server.ts")" "$REASON_MAIN"
deny "gnative-server: vê o gnative ao lado" "$HS" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
deny "sem o irmão gnative: o próprio repositório continua protegido" "$HSOLO" "$(main_edit "$SB/solo/gnative-server/src/server.ts")" "$REASON_MAIN"
allow "sem o irmão gnative: caminho do irmão que não existe fica fora" "$HSOLO" "$(main_edit "$SB/solo/gnative/crates/novo.rs")"
deny "repositório com outro nome: a raiz é onde o script está" "$HOTHER" "$(main_edit "$SB/solo/other/src/novo.rs")" "$REASON_MAIN"
allow "repositório com outro nome: doc" "$HOTHER" "$(main_edit "$SB/solo/other/docs/nota.md")"

# =============================================================================
section "Falha fechada"
deny "JSON inválido" "$HG" '{isto não é json' "payload inválido"
deny "stdin vazio" "$HG" '' "payload inválido"
deny "JSON que não é objeto (array)" "$HG" '[1,2,3]' "payload inválido"
deny "JSON que não é objeto (null)" "$HG" 'null' "payload inválido"
CALL_PATH=$SB/bin-nojq
deny "jq ausente (até um doc é negado)" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")" "jq indisponível"
CALL_PATH=$SB/bin-brokenjq
ALLOW_STDERR=1 deny "jq que falha (até um doc é negado)" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")" "jq indisponível"
CALL_PATH=$PATH

# Mutante: injeta uma variável não definida logo depois do trap. Com set -u o
# script morre sem decidir; a rede de segurança tem de negar mesmo assim.
MUT=$SB/mutante/.claude/hooks/guard-code-edits.sh
mkdir -p "$SB/mutante/.claude/hooks"
awk '{ print } /^trap /{ print ": \"${GUARD_TEST_UNSET}\"" }' "$HOOK" >"$MUT"
chmod +x "$MUT"
if grep -q GUARD_TEST_UNSET "$MUT"; then
  ALLOW_STDERR=1 deny "script que morre antes de decidir (set -u) nega" "$MUT" "$(main_edit "$G/docs/specs/P0-02.md")" "erro interno"
else
  bad "script que morre antes de decidir (set -u) nega" "âncora 'trap' não encontrada no hook; ajuste o mutante"
fi

# =============================================================================
section "Script real do repositório"
if [ -x "$HOOK" ]; then ok "guard-code-edits.sh tem permissão de execução"; else bad "guard-code-edits.sh tem permissão de execução" "chmod +x"; fi
if [ "$(head -n 1 "$HOOK")" = '#!/usr/bin/env bash' ]; then ok "shebang #!/usr/bin/env bash"; else bad "shebang" "$(head -n 1 "$HOOK")"; fi
if bash -n "$HOOK" 2>"$ERRF"; then ok "bash -n (sintaxe)"; else bad "bash -n (sintaxe)" "$(cat "$ERRF")"; fi
if /bin/bash -n "$HOOK" 2>"$ERRF"; then ok "/bin/bash -n (bash do sistema)"; else bad "/bin/bash -n (bash do sistema)" "$(cat "$ERRF")"; fi
deny "real: o próprio hook pela thread principal" "$HOOK" "$(main_edit "$REPO/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
deny "real: Cargo.toml pela thread principal" "$HOOK" "$(main_edit "$REPO/Cargo.toml")" "$REASON_MAIN"
allow "real: docs/PLAN.md pela thread principal" "$HOOK" "$(main_edit "$REPO/docs/PLAN.md")"
allow "real: CLAUDE.md pela thread principal" "$HOOK" "$(main_edit "$REPO/CLAUDE.md")"
allow "real: .claude/settings.json pela thread principal" "$HOOK" "$(main_edit "$REPO/.claude/settings.json")"
allow "real: xtask por executor-platform" "$HOOK" "$(by executor-platform "$REPO/xtask/src/main.rs")"
allow "real: caminho em /tmp" "$HOOK" "$(main_edit /tmp/guard-hook-fora-das-raizes.rs)"
if [ -n "$SERVER_DIR" ]; then
  deny "real: .ts do servidor pela thread principal" "$HOOK" "$(main_edit "$SERVER_DIR/src/server.ts")" "$REASON_MAIN"
  allow "real: CLAUDE.md do servidor pela thread principal" "$HOOK" "$(main_edit "$SERVER_DIR/CLAUDE.md")"
  SERVER_HOOK=$SERVER_DIR/.claude/hooks/guard-code-edits.sh
  if [ ! -f "$SERVER_HOOK" ]; then
    bad "cópia em gnative-server" "não existe: $SERVER_HOOK"
  else
    if cmp -s "$HOOK" "$SERVER_HOOK"; then ok "cópia em gnative-server é idêntica (cmp)"; else bad "cópia em gnative-server é idêntica (cmp)" "os arquivos diferem"; fi
    if [ -x "$SERVER_HOOK" ]; then ok "cópia em gnative-server tem permissão de execução"; else bad "cópia em gnative-server tem permissão de execução" "chmod +x"; fi
    deny "real (cópia do servidor): o próprio hook pela thread principal" "$SERVER_HOOK" "$(main_edit "$SERVER_DIR/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
    deny "real (cópia do servidor): código do gnative pela thread principal" "$SERVER_HOOK" "$(main_edit "$REPO/Cargo.toml")" "$REASON_MAIN"
    allow "real (cópia do servidor): doc do gnative pela thread principal" "$SERVER_HOOK" "$(main_edit "$REPO/docs/PLAN.md")"
  fi
else
  printf 'skip  gnative-server não existe ao lado deste repositório (cópia e testes do servidor)\n'
fi

# =============================================================================
section "Desempenho (< 100 ms por chamada, média de 20)"
# bench HOOK ARQUIVO_PAYLOAD N: imprime a média em ms (inteiro).
bench() {
  local hook=$1 pf=$2 n=$3 t
  TIMEFORMAT=%3R
  t=$({ time (
    i=0
    while [ "$i" -lt "$n" ]; do
      "$hook" <"$pf" >/dev/null 2>&1
      i=$((i + 1))
    done
  ); } 2>&1)
  t=${t//[.,]/}
  echo $((10#$t / n))
}
perf() { # perf NOME HOOK PAYLOAD
  local avg
  printf '%s' "$3" >"$SB/bench.json"
  avg=$(bench "$2" "$SB/bench.json" 20)
  if [ "$avg" -lt 100 ]; then ok "$1: ${avg} ms em média"; else bad "$1" "média de ${avg} ms (limite 100 ms)"; fi
}
perf "doc pela thread principal" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")"
perf "código negado" "$HG" "$(main_edit "$G/crates/gn-core/src/lib.rs")"
perf "executor edita código" "$HG" "$(by executor-core "$GA/crates/gn-core/src/lib.rs")"
BIG=$(head -c 262144 /dev/zero | tr '\0' 'x')
perf "Write de 256 KB por executor" "$HG" \
  "$(jq -nc --arg p "$G/crates/gn-core/src/lib.rs" --arg c "$BIG" '{agent_id: "a1", agent_type: "executor-core", tool_name: "Write", tool_input: {file_path: $p, content: $c}}')"

# =============================================================================
printf '\n%d ok, %d falhas\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
