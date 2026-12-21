#!/usr/bin/env bash
# Test suite for the guard-code-edits.sh hook (spec P0-02).
# Usage: bash .claude/hooks/tests/run.sh   (from any directory; exits 1 if anything fails)
#
# Hermetic: copies the script into a temporary tree
#   <sandbox>/.superconductor/{gnative,gnative-server}/.claude/hooks/
# and also reaches everything through the .super.engineering -> .superconductor
# symlink (as in Superconductor). At the end it runs a few tests with the
# repository's real script, checks that the gnative-server copy is identical
# and measures the time. Runs on macOS bash 3.2.

set -u

HERE=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
HOOK=$(cd -P "$HERE/.." && pwd -P)/guard-code-edits.sh
REPO=$(cd -P "$HERE/../../.." && pwd -P)
SERVER_DIR=$(cd -P "$REPO/../gnative-server" 2>/dev/null && pwd -P || true)

command -v jq >/dev/null 2>&1 || { echo "jq not found" >&2; exit 2; }
[ -f "$HOOK" ] || { echo "hook not found: $HOOK" >&2; exit 2; }

SB=$(mktemp -d "${TMPDIR:-/tmp}/guard-hook-tests.XXXXXX") || { echo "mktemp failed" >&2; exit 2; }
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
ln -s ../crates "$G/docs/to-crates"                       # docs folder that points to code
ln -s ../crates/gn-core/src/lib.rs "$G/docs/lib-link.md"  # doc file that points to code
ln -s ../crates/gn-core/src/novo.rs "$G/docs/dangling.md" # dangling link that points to code
ln -s loop-b "$G/docs/loop-a.md"                          # symlink cycle
ln -s loop-a.md "$G/docs/loop-b"
ln -s "$OUTSIDE" "$G/docs/out" # docs folder that points outside the roots

BASH_BIN=$(command -v bash)
mkdir -p "$SB/bin-nojq" "$SB/bin-brokenjq"
ln -s "$BASH_BIN" "$SB/bin-nojq/bash"
ln -s "$BASH_BIN" "$SB/bin-brokenjq/bash"
printf '#!/bin/sh\necho "broken jq" >&2\nexit 3\n' >"$SB/bin-brokenjq/jq"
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

# call HOOK PAYLOAD: runs the hook; leaves the output in OUT, the exit code in RC and stderr in ERRF.
call() {
  OUT=$(printf '%s' "$2" | HOME=$CALL_HOME PATH=$CALL_PATH "$1" 2>"$ERRF")
  RC=$?
}

# pl TOOL KEY PATH [AGENT_TYPE]: PreToolUse payload.
# Without AGENT_TYPE it is the main thread (no agent_id), as in Claude Code.
pl() {
  jq -nc --arg tool "$1" --arg key "$2" --arg path "$3" --arg agent "${4:-}" --arg cwd "$G" '
    {session_id: "s1", hook_event_name: "PreToolUse", cwd: $cwd, tool_name: $tool, tool_input: {($key): $path}}
    + (if $agent == "" then {} else {agent_id: "agent-1", agent_type: $agent} end)'
}
main_edit() { pl Edit file_path "$1"; }   # main thread edits $1
by() { pl Edit file_path "$2" "$1"; }      # subagent $1 edits $2

# allow NAME HOOK PAYLOAD: expects "allow" (no output, exit 0, no stderr).
allow() {
  local name=$1
  call "$2" "$3"
  if [ "$RC" -ne 0 ]; then
    bad "$name" "expected exit 0; got $RC"
  elif [ -n "$OUT" ]; then
    bad "$name" "expected allow (no output); got: $OUT"
  elif [ -s "$ERRF" ]; then
    bad "$name" "stderr not empty: $(head -c 200 "$ERRF")"
  else
    ok "$name"
  fi
}

# deny NAME HOOK PAYLOAD [REASON_SNIPPET]: expects the one-line "deny" JSON, exit 0.
deny() {
  local name=$1 needle=${4:-} decision event reason
  call "$2" "$3"
  if [ "$RC" -ne 0 ]; then
    bad "$name" "expected exit 0; got $RC"
    return
  fi
  if [ -s "$ERRF" ] && [ "${ALLOW_STDERR:-0}" != 1 ]; then
    bad "$name" "stderr not empty: $(head -c 200 "$ERRF")"
    return
  fi
  case $OUT in
    '')
      bad "$name" "expected deny; the output was empty (allowed)"
      return
      ;;
    *"$NL"*)
      bad "$name" "the output has more than one line"
      return
      ;;
  esac
  decision=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecision // ""' 2>/dev/null)
  event=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.hookEventName // ""' 2>/dev/null)
  reason=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""' 2>/dev/null)
  if [ "$decision" != deny ] || [ "$event" != PreToolUse ] || [ -z "$reason" ]; then
    bad "$name" "unexpected decision JSON: $OUT"
    return
  fi
  if [ -n "$needle" ]; then
    case $reason in
      *"$needle"*) ;;
      *)
        bad "$name" "reason without '$needle': $reason"
        return
        ;;
    esac
  fi
  ok "$name"
}

REASON_BASE='Code is edited only by Sonnet 5.5 executors (executor-*).'
REASON_MAIN="$REASON_BASE Write a spec and delegate."

# =============================================================================
section "Spec: allow"
allow "doc edited by the main thread" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")"
allow ".rs edited by executor-core" "$HG" "$(by executor-core "$G/crates/gn-core/src/lib.rs")"
allow "path in /tmp" "$HG" "$(main_edit /tmp/guard-hook-fora-das-raizes.rs)"
allow "payload without a path (Bash)" "$HG" '{"tool_name":"Bash","tool_input":{"command":"echo x > crates/a.rs"}}'

section "Spec: deny"
deny ".rs by the main thread (exact reason from the spec)" "$HG" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
deny "Cargo.toml by the main thread" "$HG" "$(main_edit "$G/Cargo.toml")" "$REASON_MAIN"
deny "server .ts by the main thread" "$HG" "$(main_edit "$S/src/server.ts")" "$REASON_MAIN"
deny "the hook itself (gnative) by the main thread" "$HG" "$(main_edit "$G/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
deny "the hook itself (gnative-server) by the main thread" "$HS" "$(main_edit "$S/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
deny ".rs edited by Explore" "$HG" "$(by Explore "$G/crates/gn-core/src/lib.rs")" "'Explore'"
deny ".rs edited by reviewer" "$HG" "$(by reviewer "$G/crates/gn-core/src/lib.rs")" "'reviewer'"
deny ".rs edited by general-purpose" "$HG" "$(by general-purpose "$G/crates/gn-core/src/lib.rs")" "'general-purpose'"
deny "the subagent reason repeats the rule" "$HG" "$(by Explore "$G/crates/gn-core/src/lib.rs")" "$REASON_BASE"
deny "NotebookEdit (.ipynb) by the main thread" "$HG" "$(pl NotebookEdit notebook_path "$G/tools/analise.ipynb")" "$REASON_MAIN"
allow "NotebookEdit (.ipynb) by executor-tools" "$HG" "$(pl NotebookEdit notebook_path "$G/tools/analise.ipynb" executor-tools)"
deny "path with .. that leaves docs/ for code" "$HG" "$(main_edit "$G/docs/../crates/gn-core/src/lib.rs")" "$REASON_MAIN"

# =============================================================================
section "Doc vs code inside the roots (main thread)"
for rel in CLAUDE.md README.md crates/gn-core/README.md docs/adr/0001.md docs/dados.txt \
  screenshots/01.png .claude/agents/executor-core.md .claude/agents/notas.txt \
  .claude/settings.json .claude/settings.local.json .claude/hooks/README.md; do
  allow "doc: $rel" "$HG" "$(main_edit "$G/$rel")"
done
allow "doc in the server: CLAUDE.md" "$HG" "$(main_edit "$S/CLAUDE.md")"
allow "doc in the server: docs/api.md" "$HS" "$(main_edit "$S/docs/api.md")"
for rel in Cargo.toml Cargo.lock .gitignore .github/workflows/ci.yml xtask/src/main.rs shim/Package.swift \
  resources/Info.plist web/index.html web/app.js crates/gn-core/docs/modulo.rs \
  .claude/settings.json.bak .claude/hooks/guard-code-edits.sh .claude/hooks/tests/run.sh; do
  deny "code: $rel" "$HG" "$(main_edit "$G/$rel")" "$REASON_MAIN"
done
for rel in package.json pnpm-lock.yaml src/server.ts src/rotas/health.test.ts biome.json; do
  deny "code in the server: $rel" "$HS" "$(main_edit "$S/$rel")" "$REASON_MAIN"
done
allow "doc: a non-executor subagent may also edit (Explore in docs/)" "$HG" "$(by Explore "$G/docs/specs/P0-02.md")"

# =============================================================================
section "Agents"
for agent in executor-core executor-appkit executor-web executor-platform executor-tools executor-server; do
  allow "$agent edits .rs" "$HG" "$(by "$agent" "$G/crates/gn-core/src/lib.rs")"
done
allow "executor-server edits the server .ts" "$HS" "$(by executor-server "$S/src/server.ts")"
allow "executor-platform edits the hook itself" "$HG" "$(by executor-platform "$G/.claude/hooks/guard-code-edits.sh")"
for agent in Explore reviewer general-purpose Plan statusline-setup claude; do
  deny "$agent does not edit .rs" "$HG" "$(by "$agent" "$G/Cargo.toml")" "'$agent'"
done
for agent in executor my-executor-core Executor-core executorcore; do
  deny "agent_type '$agent' does not count as an executor" "$HG" "$(by "$agent" "$G/Cargo.toml")" "'$agent'"
done
deny "agent_id without agent_type" "$HG" \
  "$(jq -nc --arg p "$G/Cargo.toml" '{agent_id: "a1", tool_name: "Edit", tool_input: {file_path: $p}}')" "no agent_type"
deny "agent_type executor-* without agent_id (main thread with --agent): denies" "$HG" \
  "$(jq -nc --arg p "$G/Cargo.toml" '{agent_type: "executor-core", tool_name: "Edit", tool_input: {file_path: $p}}')" "$REASON_MAIN"

# =============================================================================
section "Tools and payload formats"
deny "Write to Cargo.toml by the main thread" "$HG" "$(pl Write file_path "$G/Cargo.toml")" "$REASON_MAIN"
allow "Write to Cargo.toml by executor-platform" "$HG" "$(pl Write file_path "$G/Cargo.toml" executor-platform)"
allow "tool_input missing" "$HG" '{"tool_name":"Bash"}'
allow "tool_input empty" "$HG" '{"tool_name":"Bash","tool_input":{}}'
allow "empty file_path (with cwd inside the root)" "$HG" \
  "$(jq -nc --arg cwd "$G/crates" '{cwd: $cwd, tool_name: "Edit", tool_input: {file_path: ""}}')"
allow "file_path that is not text" "$HG" '{"tool_name":"Edit","tool_input":{"file_path":5}}'
deny "file_path (doc) + notebook_path (code): one code path is enough" "$HG" \
  "$(jq -nc --arg a "$G/docs/x.md" --arg b "$G/tools/a.ipynb" '{tool_name: "NotebookEdit", tool_input: {file_path: $a, notebook_path: $b}}')" "$REASON_MAIN"

# =============================================================================
section "Path normalization"
allow ".. that leaves code for docs/" "$HG" "$(main_edit "$G/crates/../docs/specs/novo.md")"
deny ".. after a component that does not exist (leaves docs/ for code)" "$HG" "$(main_edit "$G/docs/nao-existe/../../crates/gn-core/src/novo.rs")" "$REASON_MAIN"
allow ".. after a component that does not exist (returns to docs/)" "$HG" "$(main_edit "$G/crates/nao-existe/../../docs/dados.txt")"
allow ". components in a doc" "$HG" "$(main_edit "$G/docs/./specs/./novo.md")"
deny ". components in code" "$HG" "$(main_edit "$G/./crates/./novo.rs")" "$REASON_MAIN"
deny "double slashes" "$HG" "$(main_edit "$G//crates//novo.rs")" "$REASON_MAIN"
deny ".. that leaves gnative for gnative-server" "$HG" "$(main_edit "$G/docs/../../gnative-server/src/server.ts")" "$REASON_MAIN"
allow ".. that leaves the roots" "$HG" "$(main_edit "$G/../outside/novo.rs")"
allow "neighbouring folder with a similar prefix (gnative-extra) is not a root" "$HG" "$(main_edit "$REAL/gnative-extra/crates/novo.rs")"
allow ".. beyond the filesystem root" "$HG" "$(main_edit /../../../tmp/guard-hook-fora-das-raizes.rs)"
allow "the sandbox itself outside the roots" "$HG" "$(main_edit "$OUTSIDE/novo.rs")"
deny "root reached through the link (.super.engineering): code" "$HG" "$(main_edit "$GA/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "root reached through the link: doc" "$HG" "$(main_edit "$GA/docs/specs/P0-02.md")"
allow "root reached through the link: executor edits code" "$HG" "$(by executor-core "$GA/crates/gn-core/src/lib.rs")"
deny "server reached through the link: code" "$HG" "$(main_edit "$SA/src/server.ts")" "$REASON_MAIN"
deny "hook run through the link: code by the real path" "$HGA" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "hook run through the link: doc" "$HGA" "$(main_edit "$G/docs/specs/P0-02.md")"
deny "hook run through the link: the hook itself through the link" "$HGA" "$(main_edit "$GA/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
PHYS=$(cd -P "$G" && pwd -P)
deny "root written as the physical path (/private/var and the like)" "$HG" "$(main_edit "$PHYS/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
deny "docs folder that is a link to code" "$HG" "$(main_edit "$G/docs/to-crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "docs folder that is a link to code: executor edits" "$HG" "$(by executor-core "$G/docs/to-crates/gn-core/src/lib.rs")"
deny ".md file that is a link to code" "$HG" "$(main_edit "$G/docs/lib-link.md")" "$REASON_MAIN"
deny "dangling link (.md) that points to code" "$HG" "$(main_edit "$G/docs/dangling.md")" "$REASON_MAIN"
deny "symlink cycle denies for safety" "$HG" "$(main_edit "$G/docs/loop-a.md")" "symlink cycle"
allow "docs folder that is a link outside the roots" "$HG" "$(main_edit "$G/docs/out/novo.rs")"
deny "new directories (not existing yet): code" "$HG" "$(main_edit "$G/crates/gn-novo/src/fundo/lib.rs")" "$REASON_MAIN"
allow "new directories: executor creates code" "$HG" "$(by executor-core "$G/crates/gn-novo/src/fundo/lib.rs")"
allow "new directories: doc" "$HG" "$(main_edit "$G/docs/novo/fundo/nota.md")"
deny "different case in the root does not escape (APFS is case-insensitive)" "$HG" "$(main_edit "$REAL/GNATIVE/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "different case in the root does not block a doc" "$HG" "$(main_edit "$REAL/GNATIVE/docs/specs/P0-02.md")"
allow "spaces and accents in a doc" "$HG" "$(main_edit "$G/docs/relatório final.md")"
deny "spaces in code" "$HG" "$(main_edit "$G/crates/gn core/src/lib.rs")" "$REASON_MAIN"
allow "newline in the name (doc that is not .md)" "$HG" "$(main_edit "$G/docs/a${NL}b.rs")"
deny "newline in the name (code)" "$HG" "$(main_edit "$G/crates/a${NL}b.rs")" "$REASON_MAIN"
deny "glob characters in code" "$HG" "$(main_edit "$G/crates/*.rs")" "$REASON_MAIN"
allow "glob characters in a doc" "$HG" "$(main_edit "$G/docs/[x]*.txt")"

TILDE='~' # literal ~ in the payload: the hook expands it with $HOME
CALL_HOME=$SB
deny "~ expanded (code)" "$HG" "$(main_edit "$TILDE/.superconductor/gnative/crates/novo.rs")" "$REASON_MAIN"
allow "~ expanded (doc that is not .md)" "$HG" "$(main_edit "$TILDE/.superconductor/gnative/docs/dados.txt")"
allow "~ expanded (outside the roots)" "$HG" "$(main_edit "$TILDE/outside/novo.rs")"
CALL_HOME=$HOME

deny "relative path + payload cwd (code)" "$HG" "$(main_edit "crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "relative path + payload cwd (doc)" "$HG" "$(main_edit "docs/specs/P0-02.md")"
deny "relative path + payload cwd (.. to code)" "$HG" "$(main_edit "docs/../crates/novo.rs")" "$REASON_MAIN"
cd "$G" || exit 2
deny "relative path without a payload cwd uses the process cwd" "$HG" \
  "$(jq -nc '{tool_name: "Edit", tool_input: {file_path: "Cargo.toml"}}')" "$REASON_MAIN"
cd "$HERE" || exit 2

section "Hook invocation: relative path (as in settings.json) and symlink"
cd "$G" || exit 2
deny "invoked by a relative path (.claude/hooks/...): code" ".claude/hooks/guard-code-edits.sh" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
allow "invoked by a relative path (.claude/hooks/...): doc" ".claude/hooks/guard-code-edits.sh" "$(main_edit "$G/docs/specs/P0-02.md")"
deny "invoked by ./ : the hook itself" "./.claude/hooks/guard-code-edits.sh" "$(main_edit "$G/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
cd "$G/docs/specs" || exit 2
deny "invoked from a subfolder (../../.claude/hooks/...)" "../../.claude/hooks/guard-code-edits.sh" "$(main_edit "$G/Cargo.toml")" "$REASON_MAIN"
allow "invoked from a subfolder: executor edits code" "../../.claude/hooks/guard-code-edits.sh" "$(by executor-core "$G/Cargo.toml")"
cd "$HERE" || exit 2
# Hook installed through a symlink: the root is where the link is, not where the target is.
mkdir -p "$SB/solo/linked/.claude/hooks"
ln -s "$HG" "$SB/solo/linked/.claude/hooks/guard-code-edits.sh"
HLINK=$SB/solo/linked/.claude/hooks/guard-code-edits.sh
deny "hook installed through a link: protects the link's repository" "$HLINK" "$(main_edit "$SB/solo/linked/src/novo.rs")" "$REASON_MAIN"
allow "hook installed through a link: does not protect the target's repository" "$HLINK" "$(main_edit "$G/crates/gn-core/src/lib.rs")"

section "Roots: the script's repository and only the siblings that exist"
deny "gnative: the script's own repository (sees the gnative-server next to it)" "$HG" "$(main_edit "$S/src/server.ts")" "$REASON_MAIN"
deny "gnative-server: sees the gnative next to it" "$HS" "$(main_edit "$G/crates/gn-core/src/lib.rs")" "$REASON_MAIN"
deny "without the gnative sibling: the repository itself stays protected" "$HSOLO" "$(main_edit "$SB/solo/gnative-server/src/server.ts")" "$REASON_MAIN"
allow "without the gnative sibling: a path in the missing sibling is outside" "$HSOLO" "$(main_edit "$SB/solo/gnative/crates/novo.rs")"
deny "repository with another name: the root is where the script is" "$HOTHER" "$(main_edit "$SB/solo/other/src/novo.rs")" "$REASON_MAIN"
allow "repository with another name: doc" "$HOTHER" "$(main_edit "$SB/solo/other/docs/nota.md")"

# =============================================================================
section "Fail closed"
deny "invalid JSON" "$HG" '{this is not json' "invalid payload"
deny "empty stdin" "$HG" '' "invalid payload"
deny "JSON that is not an object (array)" "$HG" '[1,2,3]' "invalid payload"
deny "JSON that is not an object (null)" "$HG" 'null' "invalid payload"
CALL_PATH=$SB/bin-nojq
deny "jq missing (even a doc is denied)" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")" "jq is unavailable"
CALL_PATH=$SB/bin-brokenjq
ALLOW_STDERR=1 deny "jq that fails (even a doc is denied)" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")" "jq is unavailable"
CALL_PATH=$PATH

# Mutant: injects an undefined variable right after the trap. With set -u the
# script dies without deciding; the safety net must deny anyway.
MUT=$SB/mutante/.claude/hooks/guard-code-edits.sh
mkdir -p "$SB/mutante/.claude/hooks"
awk '{ print } /^trap /{ print ": \"${GUARD_TEST_UNSET}\"" }' "$HOOK" >"$MUT"
chmod +x "$MUT"
if grep -q GUARD_TEST_UNSET "$MUT"; then
  ALLOW_STDERR=1 deny "script that dies before deciding (set -u) denies" "$MUT" "$(main_edit "$G/docs/specs/P0-02.md")" "internal hook error"
else
  bad "script that dies before deciding (set -u) denies" "'trap' anchor not found in the hook; adjust the mutant"
fi

# =============================================================================
section "The repository's real script"
if [ -x "$HOOK" ]; then ok "guard-code-edits.sh is executable"; else bad "guard-code-edits.sh is executable" "chmod +x"; fi
if [ "$(head -n 1 "$HOOK")" = '#!/usr/bin/env bash' ]; then ok "shebang #!/usr/bin/env bash"; else bad "shebang" "$(head -n 1 "$HOOK")"; fi
if bash -n "$HOOK" 2>"$ERRF"; then ok "bash -n (syntax)"; else bad "bash -n (syntax)" "$(cat "$ERRF")"; fi
if /bin/bash -n "$HOOK" 2>"$ERRF"; then ok "/bin/bash -n (system bash)"; else bad "/bin/bash -n (system bash)" "$(cat "$ERRF")"; fi
deny "real: the hook itself by the main thread" "$HOOK" "$(main_edit "$REPO/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
deny "real: Cargo.toml by the main thread" "$HOOK" "$(main_edit "$REPO/Cargo.toml")" "$REASON_MAIN"
allow "real: docs/PLAN.md by the main thread" "$HOOK" "$(main_edit "$REPO/docs/PLAN.md")"
allow "real: CLAUDE.md by the main thread" "$HOOK" "$(main_edit "$REPO/CLAUDE.md")"
allow "real: .claude/settings.json by the main thread" "$HOOK" "$(main_edit "$REPO/.claude/settings.json")"
allow "real: xtask by executor-platform" "$HOOK" "$(by executor-platform "$REPO/xtask/src/main.rs")"
allow "real: path in /tmp" "$HOOK" "$(main_edit /tmp/guard-hook-fora-das-raizes.rs)"
if [ -n "$SERVER_DIR" ]; then
  deny "real: server .ts by the main thread" "$HOOK" "$(main_edit "$SERVER_DIR/src/server.ts")" "$REASON_MAIN"
  allow "real: the server's CLAUDE.md by the main thread" "$HOOK" "$(main_edit "$SERVER_DIR/CLAUDE.md")"
  SERVER_HOOK=$SERVER_DIR/.claude/hooks/guard-code-edits.sh
  if [ ! -f "$SERVER_HOOK" ]; then
    bad "copy in gnative-server" "does not exist: $SERVER_HOOK"
  else
    if cmp -s "$HOOK" "$SERVER_HOOK"; then ok "copy in gnative-server is identical (cmp)"; else bad "copy in gnative-server is identical (cmp)" "the files differ"; fi
    if [ -x "$SERVER_HOOK" ]; then ok "copy in gnative-server is executable"; else bad "copy in gnative-server is executable" "chmod +x"; fi
    deny "real (server copy): the hook itself by the main thread" "$SERVER_HOOK" "$(main_edit "$SERVER_DIR/.claude/hooks/guard-code-edits.sh")" "$REASON_MAIN"
    deny "real (server copy): gnative code by the main thread" "$SERVER_HOOK" "$(main_edit "$REPO/Cargo.toml")" "$REASON_MAIN"
    allow "real (server copy): gnative doc by the main thread" "$SERVER_HOOK" "$(main_edit "$REPO/docs/PLAN.md")"
  fi
else
  printf 'skip  gnative-server does not exist next to this repository (server copy and tests)\n'
fi

# =============================================================================
section "Performance (< 100 ms per call, average of 20)"
# bench HOOK PAYLOAD_FILE N: prints the average in ms (integer).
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
  if [ "$avg" -lt 100 ]; then ok "$1: ${avg} ms on average"; else bad "$1" "average of ${avg} ms (limit 100 ms)"; fi
}
perf "doc by the main thread" "$HG" "$(main_edit "$G/docs/specs/P0-02.md")"
perf "denied code" "$HG" "$(main_edit "$G/crates/gn-core/src/lib.rs")"
perf "executor edits code" "$HG" "$(by executor-core "$GA/crates/gn-core/src/lib.rs")"
BIG=$(head -c 262144 /dev/zero | tr '\0' 'x')
perf "256 KB Write by an executor" "$HG" \
  "$(jq -nc --arg p "$G/crates/gn-core/src/lib.rs" --arg c "$BIG" '{agent_id: "a1", agent_type: "executor-core", tool_name: "Write", tool_input: {file_path: $p, content: $c}}')"

# =============================================================================
printf '\n%d ok, %d failures\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
