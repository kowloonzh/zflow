#!/usr/bin/env bash
set -euo pipefail

# Offline smoke suite: zgpt-run-worker.sh injects --effort only when the caller
# asks for it (--effort or ZFLOW_WORKER_EFFORT). The launcher is stubbed to
# record its arguments and exit, so no pane or herdr session is needed.

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/zgpt-effort-smoke.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/scripts" "$tmp/bin"
for f in zgpt-run-worker.sh zgpt-common.sh zgpt-cli-adapter.sh; do
    ln -s "$scripts/$f" "$tmp/scripts/$f"
done
cat >"$tmp/scripts/zgpt-worker-pane.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s ' "$@" >"$ARGS_FILE"
exit 1
STUB
printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp/bin/herdr"
chmod +x "$tmp/scripts/zgpt-worker-pane.sh" "$tmp/bin/herdr"

failed=0
# check <label> <expected effort option or empty> <env value or empty> <args...>
check() {
    local label="$1" expected="$2" env_effort="$3" got; shift 3
    rm -f "$tmp/args"
    env -u ZFLOW_WORKER_EFFORT -u ZGPT_CLI_FAMILY -u ZFLOW_WORKER_DEPTH \
        ${env_effort:+ZFLOW_WORKER_EFFORT="$env_effort"} \
        ARGS_FILE="$tmp/args" PATH="$tmp/bin:$PATH" \
        bash "$tmp/scripts/zgpt-run-worker.sh" --name effort-smoke --cwd "$tmp" \
        --task noop "$@" >"$tmp/out" 2>&1 || true
    if [[ ! -f "$tmp/args" ]]; then
        printf 'FAIL: %s (launcher not reached)\n' "$label" >&2; cat "$tmp/out" >&2
        failed=1; return
    fi
    got="$(grep -oE -- '(--effort|--thinking|-c) --command-arg [^ ]+' "$tmp/args" | sed 's/ --command-arg / /' || true)"
    if [[ "$got" == "$expected" ]]; then
        printf 'PASS: %s\n' "$label"
    else
        printf 'FAIL: %s (got=%s expected=%s)\n' "$label" "$got" "$expected" >&2; failed=1
    fi
}

check 'claude: nothing injected by default' '' '' --command claude-worker
check 'agy: nothing injected by default' '' '' --command agy-worker
check 'claude: env is injected' '--effort low' low --command claude-worker
check 'codex: nothing injected by default' '' '' --command codex-worker
check 'agy: env is injected' '--effort low' low --command agy-worker
check 'dsh: env is injected' '--effort low' low --command dsh-worker
check 'codex: env uses config override' '-c model_reasoning_effort=low' low --command codex-worker
check 'pi: env uses --thinking' '--thinking low' low --command pi-worker
check 'opencode: env is skipped' '' low --command opencode-worker
check 'codex: explicit uses config override' '-c model_reasoning_effort=high' low --command codex-worker --effort high
check 'explicit --effort is injected' '--effort max' '' --command claude-worker --effort max
check 'explicit --effort beats env' '--effort max' low --command claude-worker --effort max
check '--no-effort-flag beats env' '' low --command claude-worker --no-effort-flag

exit "$failed"
