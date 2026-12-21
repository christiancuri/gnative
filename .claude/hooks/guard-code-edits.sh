#!/usr/bin/env bash
# guard-code-edits.sh: Claude Code PreToolUse hook (Edit|Write|NotebookEdit).
#
# Project rule (CLAUDE.md): code is edited only by Sonnet 5.5 executors
# (executor-* agents). The main thread (Opus) edits docs only.
#
# Input:   PreToolUse JSON on stdin. agent_id and agent_type only exist in
#          calls made by subagents.
# Output:  allow = exits 0 and prints nothing;
#          deny  = prints the "deny" decision JSON on stdout and exits 0.
# Failure: any error (jq missing, unreadable payload, a bug in the script)
#          DENIES the edit, with or without "onFailure": "block" in settings.json.
#
# Code roots: the root of the repository where this script lives (two levels
# above it) and the sibling ../gnative and ../gnative-server directories that
# exist. A path outside them is allowed. Inside them:
#   doc  (anyone may edit): *.md, docs/**, screenshots/**, .claude/agents/**,
#        .claude/settings.json and .claude/settings.local.json;
#   code (executor-* only): everything else, including .claude/hooks/**.
#
# This file exists in two identical copies (gnative and gnative-server).
# Changed one? Copy it to the other and check with cmp.
# Runs on macOS bash 3.2: no associative arrays, no mapfile, no ${var^^}.

set -u

START_PWD=$PWD
DECIDED=0
AGENT_ID=
AGENT_TYPE=
CWD=
REPLY=
ROOTS=()
FIELDS=()

MSG_BASE='Code is edited only by Sonnet 5.5 executors (executor-*).'

# emit_deny REASON: prints the "deny" decision (one-line JSON).
emit_deny() {
  local json
  if json=$(jq -nc --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}' 2>/dev/null) && [ -n "$json" ]; then
    printf '%s\n' "$json"
  else
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"guard-code-edits: jq is unavailable or broken; the edit cannot be evaluated. Edit blocked."}}'
  fi
}

# deny REASON: denies and exits.
deny() {
  emit_deny "$1"
  DECIDED=1
  exit 0
}

# Safety net: if the script dies before deciding (set -u, a bug, etc.),
# the edit is denied instead of passing silently.
trap '[ "$DECIDED" = 1 ] || { emit_deny "guard-code-edits: internal hook error. Edit blocked for safety."; exit 0; }' EXIT

# lexnorm ABSOLUTE_PATH: collapses "//", "." and ".." in the text only, before
# following symlinks. Result in REPLY.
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

# physdir NORMALIZED_PATH: resolves the symlinks of the longest prefix that
# already exists as a directory; the rest (not yet existing) is appended as is.
# Result in REPLY.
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

# canon ABSOLUTE_PATH: canonical path in REPLY. Normalizes the text, resolves
# the symlinks of the directories and of the last component (where the write
# actually lands). Returns 1 if there is a symlink cycle.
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

# is_doc PATH_RELATIVE_TO_ROOT: succeeds if it is a doc (the main thread may edit it).
is_doc() {
  case $1 in
    *.md | docs/* | screenshots/* | .claude/agents/*) return 0 ;;
    .claude/settings.json | .claude/settings.local.json) return 0 ;;
  esac
  return 1
}

# check_path PATH: exits with deny if the path is code and the author is not
# an executor-*. Returns 0 otherwise.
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
  canon "$p" || deny "guard-code-edits: symlink cycle in '$1'. Edit blocked."
  p=$REPLY

  # APFS is usually case-insensitive: the root is compared ignoring case, so
  # that .../GNative/crates/x.rs does not escape as "outside the roots".
  # The doc vs code classification below stays exact (it only errs towards denying).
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
  [ "$inside" = 1 ] || return 0 # outside the code roots

  is_doc "$rel" && return 0

  if [ -z "$AGENT_ID" ]; then
    deny "$MSG_BASE Write a spec and delegate."
  fi
  case $AGENT_TYPE in
    executor-*) return 0 ;;
  esac
  deny "$MSG_BASE The subagent '${AGENT_TYPE:-no agent_type}' is not an executor; delegate to an executor-*."
}

# --- code roots --------------------------------------------------------------
SELF=${BASH_SOURCE[0]}
case $SELF in
  /*) ;;
  *) SELF=$START_PWD/$SELF ;;
esac
# Only the script's directory is canonicalized (the file's own link is not
# followed): the root is where the hook is installed.
lexnorm "$SELF"
physdir "$REPLY"
REPO=${REPLY%/*} # .../.claude/hooks
REPO=${REPO%/*}  # .../.claude
REPO=${REPO%/*}  # repository root
[ -n "$REPO" ] || deny "guard-code-edits: the hook is not in <repo>/.claude/hooks/. Edit blocked."
ROOTS=("$REPO")
for sibling in "$REPO/../gnative" "$REPO/../gnative-server"; do
  if [ -d "$sibling" ] && canon "$sibling"; then
    ROOTS+=("$REPLY")
  fi
done

# --- payload -----------------------------------------------------------------
# A single jq returns, NUL-separated (paths may even contain a newline):
# agent_id, agent_type, cwd and then each file_path/notebook_path.
while IFS= read -r -d '' field; do
  FIELDS+=("$field")
done < <(
  jq -j '
    def str: if type == "string" then . else "" end;
    if type != "object" then error("payload is not an object") else . end
    | [ (.agent_id, .agent_type, .cwd | str),
        (.tool_input | objects | (.file_path, .notebook_path) | strings | select(length > 0)) ]
    | .[] | . + "\u0000"
  ' 2>/dev/null
)
[ "${#FIELDS[@]}" -ge 3 ] || deny "guard-code-edits: invalid payload (unreadable JSON or jq unavailable). Edit blocked."

AGENT_ID=${FIELDS[0]}
AGENT_TYPE=${FIELDS[1]}
CWD=${FIELDS[2]}

# Without file_path/notebook_path (other tools) the loop does not run: allow.
i=3
while [ "$i" -lt "${#FIELDS[@]}" ]; do
  check_path "${FIELDS[$i]}"
  i=$((i + 1))
done

DECIDED=1
exit 0
