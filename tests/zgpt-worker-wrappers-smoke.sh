#!/usr/bin/env bash
set -euo pipefail

# Offline smoke suite for examples/workers/*.
# Uses a throwaway HOME and stub CLIs; never touches real config.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" ZFLOW_STATE_ROOT="$tmp/state"
unset CLAUDE_CONFIG_DIR
mkdir -p "$HOME" "$tmp/stub" "$tmp/work a" "$ZFLOW_STATE_ROOT/live"
for c in claude agy dsh; do
    printf '#!/bin/sh\necho "%s $*"\n' "$c" > "$tmp/stub/$c"; chmod +x "$tmp/stub/$c"
done
export PATH="$tmp/stub:$PATH"

passed=0; failed=0
check() { local l="$1"; shift; if "$@" >/dev/null 2>&1; then printf 'PASS: %s\n' "$l"; passed=$((passed+1)); else printf 'FAIL: %s\n' "$l" >&2; failed=$((failed+1)); fi; }
eq() { check "$3" test "$1" = "$2"; }
json() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2],{"d":d,"a":sys.argv[3:]}) else 1)' "$@"; }
run() { (cd "$1" && shift && "$@" 2>/dev/null); }
mode() { python3 -I -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }

agy_cfg="$HOME/.gemini/antigravity-cli/settings.json"
cl_cfg="$HOME/.claude.json"

eq "$(run "$tmp/work a" "$root/examples/workers/claude-worker" -p 'x y')" 'claude --dangerously-skip-permissions -p x y' 'claude-worker passes args through'
check 'claude-worker leaves a never-used claude alone' test ! -e "$cl_cfg"
printf '{"keep":"中","projects":{"/other":{"n":1}}}' > "$cl_cfg"; chmod 600 "$cl_cfg"
run "$tmp/work a" "$root/examples/workers/claude-worker" >/dev/null
check 'claude-worker trusts cwd and keeps other settings' json "$cl_cfg" 'd["keep"]=="中" and d["projects"]["/other"]=={"n":1} and d["projects"][a[0]]["hasTrustDialogAccepted"] is True' "$tmp/work a"
eq "$(mode "$cl_cfg")" 0o600 'claude-worker keeps the config mode'
# cwd is already trusted here, so this also covers a run whose only change is the pruning.
printf '{"projects":{"/gone":{"n":1},"%s/gone":{"n":2},"%s/live":{"n":3},"%s":{"hasTrustDialogAccepted":true,"n":4}}}' "$ZFLOW_STATE_ROOT" "$ZFLOW_STATE_ROOT" "$tmp/work a" > "$cl_cfg"
run "$tmp/work a" "$root/examples/workers/claude-worker" >/dev/null
check 'claude-worker prunes only stale zflow entries' json "$cl_cfg" 'd["projects"]=={"/gone":{"n":1},a[0]:{"n":3},a[1]:{"hasTrustDialogAccepted":True,"n":4}}' "$ZFLOW_STATE_ROOT/live" "$tmp/work a"

eq "$(run "$tmp/work a" "$root/examples/workers/agy-worker" --effort high)" 'agy --dangerously-skip-permissions --effort high' 'agy-worker passes args through'
check 'agy-worker creates a missing settings file' json "$agy_cfg" 'd["trustedWorkspaces"]==a' "$tmp/work a"
printf '{"model":"m","trustedWorkspaces":["/gone","%s/gone","%s/live"]}' "$ZFLOW_STATE_ROOT" "$ZFLOW_STATE_ROOT" > "$agy_cfg"; chmod 600 "$agy_cfg"
run "$tmp/work a" "$root/examples/workers/agy-worker" >/dev/null
run "$tmp/work a" "$root/examples/workers/agy-worker" >/dev/null
check 'agy-worker trusts cwd once, prunes only stale zflow entries' json "$agy_cfg" 'd["model"]=="m" and d["trustedWorkspaces"]==["/gone"]+a' "$ZFLOW_STATE_ROOT/live" "$tmp/work a"
eq "$(mode "$agy_cfg")" 0o600 'agy-worker keeps the settings mode'

pids=()
for i in 1 2 3 4 5 6; do
    mkdir "$tmp/p$i"
    run "$tmp/p$i" "$root/examples/workers/agy-worker" >/dev/null & pids+=("$!")
    run "$tmp/p$i" "$root/examples/workers/claude-worker" >/dev/null & pids+=("$!")
done
wait "${pids[@]}"
check 'parallel agy workers keep every entry' json "$agy_cfg" 'all(f"{a[0]}/p{i}" in d["trustedWorkspaces"] for i in range(1,7))' "$tmp"
check 'parallel claude workers keep every entry' json "$cl_cfg" 'all(f"{a[0]}/p{i}" in d["projects"] for i in range(1,7))' "$tmp"

printf 'not json' > "$agy_cfg"; printf 'not json' > "$cl_cfg"
eq "$(run "$tmp" "$root/examples/workers/agy-worker")" 'agy --dangerously-skip-permissions' 'agy still starts on a malformed settings file'
eq "$(run "$tmp" "$root/examples/workers/claude-worker")" 'claude --dangerously-skip-permissions' 'claude still starts on a malformed config'
eq "$(cat "$agy_cfg")$(cat "$cl_cfg")" 'not jsonnot json' 'malformed files are left untouched'

eq "$(run "$tmp/work a" "$root/examples/workers/dsh-worker" --effort high)" 'dsh tui --effort high' 'dsh-worker falls back to dsh tui without dsh-host'
mkdir -p "$tmp/host-bin"
printf '#!/bin/sh\necho "dsh-host $*"\n' > "$tmp/host-bin/dsh-host"; chmod +x "$tmp/host-bin/dsh-host"
eq "$(PATH="$tmp/host-bin:$PATH" run "$tmp/work a" "$root/examples/workers/dsh-worker" --effort high)" 'dsh-host tui --effort high' 'dsh-worker prefers dsh-host tui when available'

printf '\n== Summary ==\n%d passed, %d failed\n' "$passed" "$failed"
(( failed == 0 ))
