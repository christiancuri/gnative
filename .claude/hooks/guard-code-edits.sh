#!/usr/bin/env bash
# guard-code-edits.sh: hook PreToolUse (Edit|Write|NotebookEdit) do Claude Code.
#
# Regra do projeto (CLAUDE.md, PLAN §10): código só é editado por executores
# Sonnet 5.5 (agentes executor-*). A thread principal (Opus) edita só docs.
#
# Entrada: JSON do PreToolUse no stdin. agent_id e agent_type só existem em
#          chamadas feitas por subagentes.
# Saída:   permitir = sai com 0 sem imprimir nada;
#          negar    = imprime o JSON de decisão "deny" no stdout e sai com 0.
# Falhas:  qualquer erro (jq ausente, payload ilegível, bug no script) NEGA a
#          edição, com ou sem "onFailure": "block" no settings.json.
#
# Raízes de código: a raiz do repositório onde este script está (dois níveis
# acima dele) e os irmãos ../gnative e ../gnative-server que existirem. Caminho
# fora delas é permitido. Dentro delas:
#   doc    (qualquer um edita): *.md, docs/**, screenshots/**, .claude/agents/**,
#          .claude/settings.json e .claude/settings.local.json;
#   código (só executor-*):     todo o resto, inclusive .claude/hooks/**.
#
# Este arquivo existe em duas cópias idênticas (gnative e gnative-server).
# Alterou uma? Copie para a outra e confira com cmp.
# Roda no bash 3.2 do macOS: sem arrays associativos, mapfile nem ${var^^}.

set -u

START_PWD=$PWD
DECIDED=0
AGENT_ID=
AGENT_TYPE=
CWD=
REPLY=
ROOTS=()
FIELDS=()

MSG_BASE='Código só é editado por executores Sonnet 5.5 (executor-*).'

# emit_deny MOTIVO: imprime a decisão "deny" (JSON em uma linha).
emit_deny() {
  local json
  if json=$(jq -nc --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}' 2>/dev/null) && [ -n "$json" ]; then
    printf '%s\n' "$json"
  else
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"guard-code-edits: jq indisponível ou com defeito; não dá para avaliar a edição. Edição bloqueada."}}'
  fi
}

# deny MOTIVO: nega e encerra.
deny() {
  emit_deny "$1"
  DECIDED=1
  exit 0
}

# Rede de segurança: se o script morrer antes de decidir (set -u, bug, etc.),
# a edição é negada em vez de passar em silêncio.
trap '[ "$DECIDED" = 1 ] || { emit_deny "guard-code-edits: erro interno no hook. Edição bloqueada por segurança."; exit 0; }' EXIT

# lexnorm CAMINHO_ABSOLUTO: colapsa "//", "." e ".." só no texto, antes de
# seguir links simbólicos. Resultado em REPLY.
lexnorm() {
  local rest=$1 part out=
  while [ -n "$rest" ]; do
    part=${rest%%/*}
    case $rest in
      */*) rest=${rest#*/} ;;
      *) rest= ;;
    esac
    case $part in
      '' | .) ;;
      ..) out=${out%/*} ;;
      *) out=$out/$part ;;
    esac
  done
  REPLY=${out:-/}
}

# physdir CAMINHO_NORMALIZADO: resolve os links simbólicos do maior prefixo que
# já existe como diretório; o resto (ainda inexistente) é anexado como está.
# Resultado em REPLY.
physdir() {
  local p=$1 tail=
  while :; do
    if [ -d "$p" ] && cd -P -- "$p" 2>/dev/null; then
      REPLY=${PWD%/}$tail
      [ -n "$REPLY" ] || REPLY=/
      return 0
    fi
    [ "$p" = / ] && break
    tail=/${p##*/}$tail
    p=${p%/*}
    [ -n "$p" ] || p=/
  done
  REPLY=$1
}

# canon CAMINHO_ABSOLUTO: caminho canônico em REPLY. Normaliza o texto, resolve
# os links simbólicos dos diretórios e do último componente (onde a escrita
# de fato cai). Retorna 1 se houver ciclo de links.
canon() {
  local p=$1 hops=0 target
  while :; do
    lexnorm "$p"
    physdir "$REPLY"
    p=$REPLY
    [ -L "$p" ] || break
    hops=$((hops + 1))
    [ "$hops" -le 40 ] || return 1
    target=$(readlink -- "$p") || return 1
    case $target in
      /*) p=$target ;;
      *) p=${p%/*}/$target ;;
    esac
  done
  REPLY=$p
}

# is_doc CAMINHO_RELATIVO_À_RAIZ: sucesso se for doc (a thread principal edita).
is_doc() {
  case $1 in
    *.md | docs/* | screenshots/* | .claude/agents/*) return 0 ;;
    .claude/settings.json | .claude/settings.local.json) return 0 ;;
  esac
  return 1
}

# check_path CAMINHO: encerra com deny se o caminho for código e o autor não for
# um executor-*. Retorna 0 caso contrário.
check_path() {
  local p=$1 root rel='' inside=0 n
  case $p in
    \~) p=${HOME:-} ;;
    \~/*) p=${HOME:-}/${p:2} ;;
  esac
  case $p in
    /*) ;;
    *) p=${CWD:-$START_PWD}/$p ;;
  esac
  canon "$p" || deny "guard-code-edits: ciclo de links simbólicos em '$1'. Edição bloqueada."
  p=$REPLY

  # O APFS costuma ser case-insensitive: a raiz é comparada sem distinguir
  # caixa, para que .../GNative/crates/x.rs não escape como "fora das raízes".
  # A classificação doc × código abaixo continua exata (só erra para negar).
  shopt -s nocasematch
  for root in "${ROOTS[@]}"; do
    case $p in
      "$root")
        inside=1
        break
        ;;
      "$root"/*)
        inside=1
        n=$((${#root} + 1))
        rel=${p:n}
        break
        ;;
    esac
  done
  shopt -u nocasematch
  [ "$inside" = 1 ] || return 0 # fora das raízes de código

  is_doc "$rel" && return 0

  if [ -z "$AGENT_ID" ]; then
    deny "$MSG_BASE Escreva uma spec e delegue."
  fi
  case $AGENT_TYPE in
    executor-*) return 0 ;;
  esac
  deny "$MSG_BASE O subagente '${AGENT_TYPE:-sem agent_type}' não é um executor; delegue a um executor-*."
}

# --- raízes de código --------------------------------------------------------
SELF=${BASH_SOURCE[0]}
case $SELF in
  /*) ;;
  *) SELF=$START_PWD/$SELF ;;
esac
# Só o diretório do script é canonicalizado (o link do próprio arquivo não é
# seguido): a raiz é onde o hook está instalado.
lexnorm "$SELF"
physdir "$REPLY"
REPO=${REPLY%/*} # .../.claude/hooks
REPO=${REPO%/*}  # .../.claude
REPO=${REPO%/*}  # raiz do repositório
[ -n "$REPO" ] || deny "guard-code-edits: o hook não está em <repo>/.claude/hooks/. Edição bloqueada."
ROOTS=("$REPO")
for sibling in "$REPO/../gnative" "$REPO/../gnative-server"; do
  if [ -d "$sibling" ] && canon "$sibling"; then
    ROOTS+=("$REPLY")
  fi
done

# --- payload -----------------------------------------------------------------
# Um único jq devolve, separados por NUL (caminhos podem ter até quebra de
# linha): agent_id, agent_type, cwd e depois cada file_path/notebook_path.
while IFS= read -r -d '' field; do
  FIELDS+=("$field")
done < <(
  jq -j '
    def str: if type == "string" then . else "" end;
    if type != "object" then error("payload não é um objeto") else . end
    | [ (.agent_id, .agent_type, .cwd | str),
        (.tool_input | objects | (.file_path, .notebook_path) | strings | select(length > 0)) ]
    | .[] | . + "\u0000"
  ' 2>/dev/null
)
[ "${#FIELDS[@]}" -ge 3 ] || deny "guard-code-edits: payload inválido (JSON ilegível ou jq indisponível). Edição bloqueada."

AGENT_ID=${FIELDS[0]}
AGENT_TYPE=${FIELDS[1]}
CWD=${FIELDS[2]}

# Sem file_path/notebook_path (outras ferramentas) o laço não roda: permitir.
i=3
while [ "$i" -lt "${#FIELDS[@]}" ]; do
  check_path "${FIELDS[$i]}"
  i=$((i + 1))
done

DECIDED=1
exit 0
