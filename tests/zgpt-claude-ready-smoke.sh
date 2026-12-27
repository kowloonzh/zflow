#!/usr/bin/env bash
set -euo pipefail

# Offline smoke suite for zgpt-run-worker.sh with a Claude-family worker: the
# task must not be sent while the pane still shows a shell prompt ending in ❯,
# and the one-time Bypass Permissions dialog must end the run at once.
# Uses stubbed zgpt-worker-pane.sh and herdr; never creates a real pane.

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"
passed=0
failed=0
check() { local l="$1"; shift; if "$@" >/dev/null 2>&1; then printf 'PASS: %s\n' "$l"; passed=$((passed + 1)); else printf 'FAIL: %s\n' "$l" >&2; failed=$((failed + 1)); fi; }
refute() { ! "$@"; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/zgpt-claude-ready.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts" "$tmp/bin"
for f in zgpt-run-worker.sh zgpt-common.sh zgpt-cli-adapter.sh; do ln -s "$scripts/$f" "$tmp/scripts/$f"; done

cat >"$tmp/scripts/zgpt-worker-pane.sh" <<'STUB'
#!/usr/bin/env bash
printf 'pane_id=fake:p1\nfamily=claude\n'
STUB

# Visible reads: the first two show the shell prompt, later ones $FAKE_SCREEN.
cat >"$tmp/bin/herdr" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == --session ]]; then shift 2; fi
printf '%s\n' "$*" >>"$FAKE_DIR/calls.log"
case "${1:-} ${2:-}" in
  "agent prompt")
    [[ "${3:-}" == --help ]] && { printf 'usage: herdr agent prompt TARGET TEXT\n'; exit 0; }
    printf 'inject\n' >>"$FAKE_DIR/events.log"; printf '{"result":{"ok":true}}\n' ;;
  "pane send-text")
    [[ "${4:-}" == /exit ]] || printf 'inject\n' >>"$FAKE_DIR/events.log" ;;
  "pane read")
    if [[ " $* " != *" --source visible "* ]]; then printf 'WORKER_DONE:tok\n'; exit 0; fi
    n=$(( $(cat "$FAKE_DIR/reads" 2>/dev/null || echo 0) + 1 )); printf '%s\n' "$n" >"$FAKE_DIR/reads"
    if (( n <= 2 )); then printf 'shell\n' >>"$FAKE_DIR/events.log"; printf '~/w ❯ /tmp/zgpt-worker.abc\n'
    else printf 'claude\n' >>"$FAKE_DIR/events.log"; cat "$FAKE_DIR/screen"; fi ;;
esac
exit 0
STUB
chmod +x "$tmp/scripts/zgpt-worker-pane.sh" "$tmp/bin/herdr"

run_case() {
    export FAKE_DIR="$tmp/$1"; mkdir -p "$FAKE_DIR"; cat >"$FAKE_DIR/screen"; : >"$FAKE_DIR/events.log"
    rc=0
    PATH="$tmp/bin:$PATH" HERDR_SESSION=test-session ZFLOW_LEDGER=off ZFLOW_WORKER_DEPTH=0 \
        "$tmp/scripts/zgpt-run-worker.sh" --name t --command claude-worker --token tok \
        --ready-timeout 20 --timeout 10 --poll 1 --close --task 'do it' >"$FAKE_DIR/out" 2>&1 || rc=$?
}
rule='────────────────────'

run_case ready <<SCREEN
$rule
❯ Try "fix typecheck errors"
$rule
  ⏵⏵ bypass permissions on (shift+tab to cycle)
SCREEN
check 'claude worker completes' test "$rc" = 0
check 'claude worker reports status=ok' grep -qx 'status=ok' "$FAKE_DIR/out"
check 'task is sent only after the claude composer appears' test "$(head -4 "$FAKE_DIR/events.log" | tr '\n' ' ')" = 'shell shell claude inject '

start=$SECONDS
run_case dialog <<SCREEN
$rule
  WARNING: Claude Code running in Bypass Permissions mode

  ❯ No, exit
    Yes, I accept

  enter to confirm · esc to cancel
SCREEN
check 'bypass dialog fails the run' test "$rc" != 0
check 'bypass dialog reports status=startup_blocked' grep -qx 'status=startup_blocked' "$FAKE_DIR/out"
check 'bypass dialog explains what to do' grep -qF 'claude --dangerously-skip-permissions' "$FAKE_DIR/out"
check 'bypass dialog never receives the task' refute grep -qx inject "$FAKE_DIR/events.log"
check 'bypass dialog does not wait for the ready timeout' test $((SECONDS - start)) -lt 15

printf '\n%d passed, %d failed\n' "$passed" "$failed"
(( failed == 0 ))
