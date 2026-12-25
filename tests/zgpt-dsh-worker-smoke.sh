#!/usr/bin/env bash
set -euo pipefail

# Offline smoke suite for zgpt-run-worker.sh with dsh-worker (ndsh-style
# readiness via Herdr agent_status idle/done + bracketed-paste injection +
# /exit close). Uses stubbed zgpt-worker-pane.sh and herdr; never creates a
# real pane.

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"
passed=0
failed=0
pass() { printf 'PASS: %s\n' "$1"; passed=$((passed + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; failed=$((failed + 1)); }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/zgpt-dsh-smoke.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

stub_dir="$tmp/scripts"
mkdir -p "$stub_dir" "$tmp/bin"
ln -s "$scripts/zgpt-run-worker.sh" "$stub_dir/zgpt-run-worker.sh"
ln -s "$scripts/zgpt-common.sh" "$stub_dir/zgpt-common.sh"
ln -s "$scripts/zgpt-cli-adapter.sh" "$stub_dir/zgpt-cli-adapter.sh"
run_worker="$stub_dir/zgpt-run-worker.sh"

cat >"$stub_dir/zgpt-worker-pane.sh" <<'STUB'
#!/usr/bin/env bash
printf 'pane_id=fake:p1\n'
printf 'family=dsh\n'
STUB
chmod +x "$stub_dir/zgpt-worker-pane.sh"

cat >"$tmp/bin/herdr" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == --session ]]; then shift 2; fi
cmd="${1:-} ${2:-}"
printf '%s\n' "$*" >>"$ZGPT_CALL_LOG"
case "$cmd" in
  "agent get")
    n="$(cat "$ZGPT_AGENT_GET_COUNT" 2>/dev/null || echo 0)"
    n=$((n + 1))
    printf '%s\n' "$n" >"$ZGPT_AGENT_GET_COUNT"
    if [[ "${ZGPT_AGENT_NEVER_READY:-0}" == "1" ]]; then
      exit 1
    fi
    if (( n < 2 )); then
      # Simulates dsh tui still starting its Host/Session.
      exit 1
    fi
    printf '{"result":{"agent":{"agent":"dsh","agent_status":"%s","pane_id":"fake:p1"}}}\n' "${ZGPT_AGENT_READY_STATUS:-idle}"
    exit 0
    ;;
  "agent prompt")
    if [[ "${3:-}" == "--help" ]]; then
      printf 'usage: herdr agent prompt TARGET TEXT\n'
      exit 0
    fi
    printf 'error: agent_not_ready\n' >&2
    exit 1
    ;;
  "pane send-text")
    printf '%s\n---\n' "${4:-}" >>"$ZGPT_SEND_TEXT_LOG"
    exit 0
    ;;
  "pane read")
    source_name=""
    for ((i=3; i<=$#; i++)); do
      if [[ "${!i:-}" == "--source" ]]; then
        j=$((i + 1)); source_name="${!j:-}"; break
      fi
    done
    if [[ "$source_name" == "visible" ]]; then
      printf 'Starting session...\n╭────╮\n│ ❯  │\n╰────╯\n'
    else
      printf 'WORKER_DONE:dshtok\n'
    fi
    exit 0
    ;;
  "pane wait-output")
    exit 1
    ;;
  "pane get"|"pane send-keys"|"pane close"|"agent wait")
    exit 0
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$tmp/bin/herdr"

run_dsh() {
    : >"$tmp/calls.log"
    : >"$tmp/send-text.log"
    printf '0\n' >"$tmp/agent-get.count"
    PATH="$tmp/bin:$PATH" HERDR_SESSION=test-session ZFLOW_LEDGER=off \
        ZGPT_CALL_LOG="$tmp/calls.log" \
        ZGPT_SEND_TEXT_LOG="$tmp/send-text.log" \
        ZGPT_AGENT_GET_COUNT="$tmp/agent-get.count" \
        "$run_worker" --name dsh-test --command dsh-worker --token dshtok \
        --ready-timeout 5 --timeout 10 --poll 1 --close \
        --task $'line one\nline two' "$@"
}

out="$tmp/ok.out"
set +e
run_dsh >"$out" 2>&1
rc=$?
set -e
if [[ "$rc" == 0 ]] && grep -q '^status=ok$' "$out"; then
    pass 'dsh-worker reaches status=ok via Herdr agent readiness'
else
    fail "dsh-worker run failed (rc=$rc): $(cat "$out")"
fi

if grep -q '^agent prompt fake:p1 ' "$tmp/calls.log"; then
    fail 'dsh-worker must not call herdr agent prompt'
else
    pass 'dsh-worker bypasses herdr agent prompt'
fi

if grep -q '^pane wait-output fake:p1 --source visible ' "$tmp/calls.log"; then
    fail 'dsh-worker default readiness must not scrape visible screen'
else
    pass 'dsh-worker default readiness uses Herdr agent status rather than screen scraping'
fi

if grep -qF $'\x1b[200~' "$tmp/send-text.log" && grep -qF $'\x1b[201~' "$tmp/send-text.log"; then
    pass 'dsh-worker injects prompt with bracketed paste framing'
else
    fail "missing bracketed paste framing in send-text log: $(cat "$tmp/send-text.log")"
fi

if grep -q '^/exit$' "$tmp/send-text.log"; then
    pass 'dsh-worker --close sends /exit'
else
    fail "dsh-worker --close did not send /exit: $(cat "$tmp/send-text.log")"
fi

out="$tmp/done.out"
set +e
ZGPT_AGENT_READY_STATUS=done run_dsh >"$out" 2>&1
rc=$?
set -e
if [[ "$rc" == 0 ]] && grep -q '^status=ok$' "$out"; then
    pass 'dsh-worker also accepts Herdr agent_status=done as ready'
else
    fail "dsh-worker done-state readiness failed (rc=$rc): $(cat "$out")"
fi

out="$tmp/timeout.out"
set +e
ZGPT_AGENT_NEVER_READY=1 run_dsh --ready-timeout 2 >"$out" 2>&1
rc=$?
set -e
if [[ "$rc" != 0 ]] && grep -q '^status=ready_timeout$' "$out" && ! grep -qF $'\x1b[200~' "$tmp/send-text.log"; then
    pass 'dsh-worker fails safe with ready_timeout and no injection when agent never reports'
else
    fail "dsh-worker ready_timeout failed (rc=$rc): $(cat "$out")"
fi

printf '\n== Summary ==\n%d passed, %d failed\n' "$passed" "$failed"
(( failed == 0 ))
