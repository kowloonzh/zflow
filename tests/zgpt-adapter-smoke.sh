#!/usr/bin/env bash
set -euo pipefail

# Offline smoke suite for zgpt-cli-adapter.sh: CLI-family classification and
# per-family capability selection. Pure function calls only -- no herdr
# session, no pane, runs in well under a second.

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"
# shellcheck source=/dev/null
source "$scripts/zgpt-cli-adapter.sh"

passed=0
failed=0
pass() { printf 'PASS: %s\n' "$1"; passed=$((passed + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; failed=$((failed + 1)); }
assert_eq() { if [[ "$1" == "$2" ]]; then pass "$3"; else fail "$3 (got=$1 expected=$2)"; fi; }
assert_ok() { local label="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$label"; else fail "$label (expected success)"; fi; }
assert_fail() { local label="$1"; shift; if ! "$@" >/dev/null 2>&1; then pass "$label"; else fail "$label (expected failure)"; fi; }

family() { zgpt_cli_family "$1" "${2:-}"; }

printf '\n== Family classification: bare names per family ==\n'
assert_eq "$(family claude)" claude 'claude family: bare "claude"'
assert_eq "$(family codex)" codex 'codex family: bare "codex"'
assert_eq "$(family pi)" pi 'pi family: bare "pi"'
assert_eq "$(family grok)" grok 'grok family: bare "grok"'
assert_eq "$(family agy)" agy 'agy family: bare "agy"'
assert_eq "$(family antigravity)" agy 'agy family: bare "antigravity"'
assert_eq "$(family antigravity-cli)" agy 'agy family: bare "antigravity-cli"'
assert_eq "$(family dsh)" dsh 'dsh family: bare "dsh"'
assert_eq "$(family dsh-worker)" dsh 'dsh family: "dsh-worker"'
assert_eq "$(family startdsh)" dsh 'dsh family: "startdsh"'
assert_eq "$(family startdsh-fast)" dsh 'dsh family: "startdsh-fast"'
assert_eq "$(family ndsh)" dsh 'dsh family: "ndsh"'
assert_eq "$(family bash)" generic 'generic family: bare "bash"'
assert_eq "$(family strategy)" generic 'generic family: "strategy" does not match agy'
assert_eq "$(family some-unrecognized-tool)" generic 'generic family: unrecognized name'

printf '\n== Family classification: deliberate special cases ==\n'
assert_eq "$(family startcccodex)" claude 'startcccodex is Claude family despite containing "codex"'
assert_eq "$(family startbridge)" claude 'startbridge is Claude family'
assert_eq "$(family startds)" claude 'startds is Claude family'
assert_eq "$(family startdsf)" claude 'startdsf is Claude family'
assert_eq "$(family startbridge-grok)" claude 'startbridge-grok is Claude family despite containing "grok"'
assert_eq "$(family startbridge-grok-mini)" claude 'startbridge-grok-mini is Claude family (wildcard still Claude)'
assert_eq "$(family grok)" grok 'native grok is Grok family'
assert_eq "$(family startgrok)" grok 'startgrok is Grok family'
assert_eq "$(family startgrok-build)" grok 'startgrok-build is Grok family (wildcard)'

printf '\n== Family classification: other startX conventions ==\n'
assert_eq "$(family startclaude)" claude 'startclaude is Claude family'
assert_eq "$(family startcodex)" codex 'startcodex is Codex family'
assert_eq "$(family startcodex-mini)" codex 'startcodex-mini is Codex family (wildcard)'
assert_eq "$(family startpi)" pi 'startpi is Pi family'
assert_eq "$(family startpi-fast)" pi 'startpi-fast is Pi family (wildcard)'
assert_eq "$(family agy-pro)" agy 'agy-pro is Agy family (wildcard)'
assert_eq "$(family startagy)" agy 'startagy is Agy family'
assert_eq "$(family startagy-fast)" agy 'startagy-fast is Agy family (wildcard)'
assert_eq "$(family startomni-spark)" claude 'startomni-spark is Claude family'
assert_eq "$(family startspark)" claude 'startspark is Claude family'
assert_eq "$(family gpt)" claude 'gpt is Claude family (wire-compatible wrapper)'
assert_eq "$(family glm)" claude 'glm is Claude family (wire-compatible wrapper)'

printf '\n== Absolute paths and wrapper basenames classify the same as bare names ==\n'
assert_eq "$(family /usr/local/bin/startclaude)" claude 'absolute path to startclaude is Claude family'
assert_eq "$(family /opt/tools/startcccodex)" claude 'absolute path to startcccodex keeps the special case'
assert_eq "$(family /usr/local/bin/codex)" codex 'absolute path to codex is Codex family'
assert_eq "$(family /usr/local/bin/startgrok-build)" grok 'absolute path to startgrok-build is Grok family'
assert_eq "$(family /Users/me/.local/bin/agy)" agy 'absolute path to agy is Agy family'
assert_eq "$(family /Users/me/.local/bin/dsh-worker)" dsh 'absolute path to dsh-worker is Dsh family'
assert_eq "$(family ./startbridge-grok)" claude 'relative path to startbridge-grok is Claude family'

printf '\n== --family / override wins over name-based classification ==\n'
assert_eq "$(family codex claude)" claude 'explicit override claude wins over codex-looking name'
assert_eq "$(family claude grok)" grok 'explicit override grok wins over claude-looking name'
assert_eq "$(family claude agy)" agy 'explicit override agy wins over claude-looking name'
assert_eq "$(family claude dsh)" dsh 'explicit override dsh wins over claude-looking name'
assert_eq "$(family claude antigravity)" agy 'explicit override antigravity normalizes to agy'
assert_eq "$(family claude antigravity-cli)" agy 'explicit override antigravity-cli normalizes to agy'
assert_eq "$(family startcccodex codex)" codex 'explicit override codex wins over the startcccodex special case'
assert_eq "$(family claude bogus-family)" generic 'unrecognized override value falls back to generic'
assert_eq "$(ZGPT_CLI_FAMILY=grok family claude)" grok 'ZGPT_CLI_FAMILY env var overrides name-based classification'
assert_eq "$(ZGPT_CLI_FAMILY=agy family claude)" agy 'ZGPT_CLI_FAMILY=agy overrides name-based classification'
assert_eq "$(ZGPT_CLI_FAMILY=grok zgpt_cli_family claude pi)" pi 'explicit override arg wins over ZGPT_CLI_FAMILY env var'

printf '\n== Readiness pattern/regex selection per family ==\n'
assert_eq "$(zgpt_cli_ready_pattern claude)" '❯' 'claude ready pattern is ❯'
assert_eq "$(zgpt_cli_ready_pattern grok)" '❯' 'grok ready pattern is ❯ (Claude-like prompt)'
assert_eq "$(zgpt_cli_ready_pattern codex)" '›' 'codex ready pattern is ›'
assert_eq "$(zgpt_cli_ready_pattern agy)" '? for shortcuts' 'agy ready pattern is ? for shortcuts'
assert_eq "$(zgpt_cli_ready_pattern dsh)" '❯' 'dsh ready pattern is ❯'
assert_eq "$(zgpt_cli_ready_regex pi)" '^─{8,}[[:space:]]*$' 'pi has its own bordered-editor ready regex'
assert_eq "$(zgpt_cli_ready_regex claude)" '' 'claude has no ready regex (uses ready pattern instead)'
assert_eq "$(zgpt_cli_ready_regex codex)" '' 'codex has no ready regex (uses ready pattern instead)'
assert_eq "$(zgpt_cli_ready_regex agy)" '' 'agy has no ready regex (uses ready pattern instead)'
border_line="$(printf '\xe2\x94\x80%.0s' $(seq 1 10))"
if printf '%s\n' "$border_line" | grep -Eq -- "$(zgpt_cli_ready_regex pi)"; then
    pass 'pi ready regex matches a real bordered editor line'
else
    fail 'pi ready regex matches a real bordered editor line'
fi
if printf 'not a border\n' | grep -Eq -- "$(zgpt_cli_ready_regex pi)"; then
    fail 'pi ready regex does not match plain text'
else
    pass 'pi ready regex does not match plain text'
fi

printf '\n== Codex composer readiness ==\n'
codex_ready() { zgpt_cli_visible_output_ready codex '' "$1" '›' ''; }
# Codex 0.163 idle screen: placeholder composer, then status bar and footer.
codex_idle_new=$'  >_ OpenAI Codex\n\n› Ask Codex to do anything\n\n  DeepSeek V4 Flash · fab max · ~/w · Context 0% used\n  ? for shortcuts                       ⚠ 2 warnings · f2 to view'
assert_ok 'codex 0.16x placeholder composer with footer is ready' codex_ready "$codex_idle_new"
assert_ok 'codex bare composer as last line is ready' codex_ready $'  >_ OpenAI Codex\n\n›'
assert_fail 'codex trust menu is not ready' codex_ready $'Do you trust this folder?\n\n› 1. Yes, continue\n  2. No, quit\n\n  Press enter to continue'
assert_fail 'codex running turn is not ready' codex_ready $'• Working (3s • esc to interrupt)\n\n› Ask Codex to do anything\n\n  ? for shortcuts'
assert_fail 'codex still starting MCP servers is not ready' codex_ready $'• Starting MCP servers (1/3)\n\n› Ask Codex to do anything\n\n  ? for shortcuts'
assert_fail 'codex screen without composer is not ready' codex_ready $'  >_ OpenAI Codex\n  loading...'
assert_fail 'codex composer buried above a long transcript is not ready' codex_ready $'› old prompt\na\nb\nc\nd\ne'

printf '\n== Claude composer readiness ==\n'
claude_ready() { zgpt_cli_visible_output_ready claude '' "$1" '❯' ''; }
claude_rule='────────────────────'
claude_bypass_dialog="$claude_rule"$'\n  WARNING: Claude Code running in Bypass Permissions mode\n\n  ❯ No, exit\n    Yes, I accept\n\n  enter to confirm · esc to cancel'
assert_ok 'claude idle composer with placeholder and footer is ready' claude_ready "~/w ❯ /tmp/zgpt-worker.x"$'\n'"$claude_rule"$'\n❯\xc2\xa0Try "fix typecheck errors"\n'"$claude_rule"$'\n  ⏵⏵ bypass permissions on (shift+tab to cycle)'
assert_ok 'claude empty composer is ready' claude_ready "$claude_rule"$'\n❯\n'"$claude_rule"
assert_fail 'shell prompt ending in ❯ is not ready' claude_ready '~/w ❯ /tmp/zgpt-worker.x'
assert_fail 'shell prompt starting with ❯ is not ready' claude_ready $'~/w\n❯ /tmp/zgpt-worker.x\n[zgpt] worker=x'
assert_fail 'claude bypass confirmation is not ready' claude_ready "$claude_bypass_dialog"
assert_fail 'claude numbered dialog is not ready' claude_ready "$claude_rule"$'\n  Trust this folder?\n\n  ❯ 1. Yes\n    2. No\n'"$claude_rule"
assert_ok 'claude bypass confirmation is a startup blocker' zgpt_cli_startup_blocker claude '' "$claude_bypass_dialog"
assert_fail 'claude idle footer is not a startup blocker' zgpt_cli_startup_blocker claude '' '⏵⏵ bypass permissions on (shift+tab to cycle)'
assert_fail 'startup blocker is claude-only' zgpt_cli_startup_blocker codex '' "$claude_bypass_dialog"

printf '\n== Antigravity (agy) readiness ==\n'
agy_ready() { zgpt_cli_visible_output_ready agy '' "$1" '? for shortcuts' ''; }
assert_ok 'agy idle screen with ? for shortcuts footer is ready' agy_ready $'────────────────────\n> \n────────────────────\n  ? for shortcuts'
assert_ok 'agy idle screen with background task count is ready' agy_ready $'────────────────────\n> \n────────────────────\n  ? for shortcuts · 1 task'
assert_fail 'agy loading screen without footer is not ready' agy_ready $'Antigravity CLI\nStarting...'
assert_fail 'agy login screen is not ready' agy_ready $'Welcome to the Antigravity CLI. You are currently not signed in.\nSelect login method:\n> 1. Google OAuth\n↑/↓ Navigate · enter Select'
assert_fail 'agy trust dialog is not ready' agy_ready $'Do you trust the contents of this project?\n> Yes, I trust this folder\n  No, exit\n↑/↓ Navigate · enter Confirm'
assert_fail 'agy active working turn is not ready' agy_ready $'⠋ Thinking...\n─── esc to cancel\n  ? for shortcuts'
assert_fail 'agy permission prompt is not ready' agy_ready $'Allow command?\n↑/↓ Navigate · tab Amend · ctrl+g edit/expand command\n  ? for shortcuts'
assert_fail 'agy question prompt is not ready' agy_ready $'Choose one:\n↑/↓ Navigate · enter Select · esc Skip\n  ? for shortcuts'
assert_ok 'agy 1.5.30 idle prompt with mode placeholder is ready' agy_ready $'────────────────────\n> Auto mode: edits & safe commands auto-approved (shift+tab to cycle)\n────────────────────\nuser@host:dir Gemini 4 Neon (High) ctx 0%'
assert_ok 'agy 1.5.30 idle prompt under the dismissable banner is ready' agy_ready $' ┃ Auto is now the default agent mode\n ┃ esc to dismiss\n────────────────────\n> Auto mode: edits & safe commands auto-approved (shift+tab to cycle)\n────────────────────'
assert_fail 'agy 1.5.30 generating turn is not ready' agy_ready $'⣾  Generating...\n────────────────────\n> \n────────────────────\nuser@host:dir Gemini 4 Neon (High)'
assert_ok 'agy 1.6 bare prompt box under the dismissable banner is ready' agy_ready $' ┃ Introducing a model\n ┃ esc to dismiss\n────────────────────\n>\n────────────────────\n/tmp/x (main) | Gemini Neon (High) | ctx: 0%'
assert_fail 'agy 1.6 prompt box with typed text is not ready' agy_ready $'────────────────────\n> some text\n────────────────────\n/tmp/x (main)'
assert_fail 'agy 1.6 bare > outside a prompt box is not ready' agy_ready $'quoted\n>\ntext'
assert_fail 'agy 1.6 bare prompt box while signing in is not ready' agy_ready $'You are currently not signed in.\n────────────────────\n>\n────────────────────'

printf '\n== DeepSeek Harness (dsh) readiness & injection capabilities ==\n'
assert_ok 'dsh uses Herdr agent readiness by default' zgpt_cli_ready_via_herdr_agent dsh
assert_ok 'dsh-worker uses Herdr agent readiness by default' zgpt_cli_ready_via_herdr_agent dsh-worker
assert_fail 'claude does not use Herdr agent readiness' zgpt_cli_ready_via_herdr_agent claude
assert_fail 'agy does not use Herdr agent readiness' zgpt_cli_ready_via_herdr_agent agy
assert_eq "$(zgpt_cli_inject_style dsh)" 'bracketed-paste' 'dsh uses bracketed-paste injection'
assert_eq "$(zgpt_cli_inject_style dsh-worker)" 'bracketed-paste' 'dsh-worker uses bracketed-paste injection'
assert_eq "$(zgpt_cli_inject_style claude)" 'default' 'claude uses default injection'
assert_eq "$(zgpt_cli_inject_style agy)" 'default' 'agy uses default injection'
dsh_ready() { zgpt_cli_visible_output_ready dsh '' "$1" '❯' ''; }
assert_ok 'dsh idle composer screen is ready' dsh_ready $'╭──────────╮\n│ ❯        │\n╰──────────╯'
assert_fail 'dsh starting session screen is not ready' dsh_ready $'Starting session...\n╭──────────╮\n│ ❯        │\n╰──────────╯'
assert_fail 'dsh running turn screen is not ready' dsh_ready $'• Working (3s • esc to interrupt)\n╭──────────╮\n│ ❯        │\n╰──────────╯'
assert_fail 'dsh question overlay is not ready' dsh_ready $'❯ Option 1\nEnter to select · Esc to cancel'
assert_fail 'dsh exit confirmation hint is not ready' dsh_ready $'Press Ctrl+C again to exit\n│ ❯ │'

printf '\n== Exit prompt and print style per family ==\n'
assert_eq "$(zgpt_cli_exit_prompt claude)" '/exit' 'claude exit prompt is /exit'
assert_eq "$(zgpt_cli_exit_prompt codex)" '/exit' 'codex exit prompt is /exit'
assert_eq "$(zgpt_cli_exit_prompt pi)" '/exit' 'pi exit prompt is /exit'
assert_eq "$(zgpt_cli_exit_prompt grok)" '/exit' 'grok exit prompt is /exit'
assert_eq "$(zgpt_cli_exit_prompt agy)" '/exit' 'agy exit prompt is /exit'
assert_eq "$(zgpt_cli_exit_prompt dsh)" '/exit' 'dsh exit prompt is /exit'
assert_eq "$(zgpt_cli_exit_prompt dsh-worker)" '/exit' 'dsh-worker exit prompt is /exit'
assert_eq "$(zgpt_cli_exit_prompt bash)" 'exit' 'generic exit prompt is exit'
assert_eq "$(zgpt_cli_print_style agy)" 'claude' 'agy uses claude-compatible -p print style'
assert_eq "$(zgpt_cli_print_style dsh)" 'claude' 'dsh uses claude-compatible -p print style'
assert_ok 'agy requires visible editor readiness' zgpt_cli_requires_visible_editor agy
assert_ok 'dsh requires editor/agent readiness' zgpt_cli_requires_visible_editor dsh

printf '\n== Startup capability differences per family ==\n'
export ANTHROPIC_API_KEY=sk-test-key
assert_ok 'claude gets --bare when ANTHROPIC_API_KEY is set' zgpt_cli_startup_bare claude
assert_fail 'codex never gets --bare, even with ANTHROPIC_API_KEY set' zgpt_cli_startup_bare codex
assert_fail 'agy never gets --bare, even with ANTHROPIC_API_KEY set' zgpt_cli_startup_bare agy
assert_fail 'dsh never gets --bare, even with ANTHROPIC_API_KEY set' zgpt_cli_startup_bare dsh
unset ANTHROPIC_API_KEY
assert_fail 'claude does not get --bare without ANTHROPIC_API_KEY' zgpt_cli_startup_bare claude
assert_fail 'codex never gets --bare' zgpt_cli_startup_bare codex
assert_fail 'pi never gets --bare' zgpt_cli_startup_bare pi
assert_fail 'grok never gets --bare' zgpt_cli_startup_bare grok
assert_fail 'agy never gets --bare' zgpt_cli_startup_bare agy

assert_eq "$(zgpt_cli_approve_flag pi)" '--approve' 'pi gets --approve'
assert_eq "$(zgpt_cli_approve_flag grok)" '--always-approve' 'grok gets --always-approve'
assert_eq "$(zgpt_cli_approve_flag agy)" '--dangerously-skip-permissions' 'agy gets --dangerously-skip-permissions'
assert_eq "$(zgpt_cli_approve_flag claude)" '' 'claude has no approve flag'
assert_eq "$(zgpt_cli_approve_flag codex)" '' 'codex has no approve flag'
assert_eq "$(zgpt_cli_approve_flag dsh)" '' 'dsh has no approve flag'

assert_ok 'agy auto-approves by default' zgpt_cli_startup_approve agy ''
assert_ok 'agy auto-approves with unrelated args' zgpt_cli_startup_approve agy '' --model gemini
assert_fail 'agy skips auto-approve when --dangerously-skip-permissions is explicit' zgpt_cli_startup_approve agy '' --dangerously-skip-permissions
assert_fail 'agy skips auto-approve when --dangerously-skip-permissions=false is explicit' zgpt_cli_startup_approve agy '' --dangerously-skip-permissions=false
assert_fail 'agy skips auto-approve when --mode is explicit' zgpt_cli_startup_approve agy '' --mode plan
assert_fail 'agy skips auto-approve when --mode=auto is explicit' zgpt_cli_startup_approve agy '' --mode=auto
assert_fail 'agy skips auto-approve when --sandbox is explicit' zgpt_cli_startup_approve agy '' --sandbox

assert_ok 'codex disables apps by default' zgpt_cli_startup_disable_apps codex
assert_fail 'claude does not disable apps' zgpt_cli_startup_disable_apps claude
assert_fail 'pi does not disable apps' zgpt_cli_startup_disable_apps pi
assert_fail 'grok does not disable apps' zgpt_cli_startup_disable_apps grok
assert_fail 'agy does not disable apps' zgpt_cli_startup_disable_apps agy
assert_fail 'dsh does not disable apps' zgpt_cli_startup_disable_apps dsh

assert_ok 'claude effort style is flag' test "$(zgpt_cli_effort_style claude)" = flag
assert_ok 'grok effort style is flag' test "$(zgpt_cli_effort_style grok)" = flag
assert_ok 'agy effort style is flag' test "$(zgpt_cli_effort_style agy)" = flag
assert_ok 'dsh effort style is flag' test "$(zgpt_cli_effort_style dsh)" = flag
assert_ok 'dsh-worker effort style is flag' test "$(zgpt_cli_effort_style dsh-worker)" = flag
assert_ok 'codex effort style is codex' test "$(zgpt_cli_effort_style codex)" = codex
assert_ok 'pi effort style is pi' test "$(zgpt_cli_effort_style pi)" = pi
assert_fail 'generic has no effort style' zgpt_cli_effort_style bash
assert_fail 'opencode has no effort style' zgpt_cli_effort_style opencode-worker

printf '\n== Summary ==\n'
printf '%d passed, %d failed\n' "$passed" "$failed"
((failed == 0))
