#!/usr/bin/env bash
# CLI-family capabilities shared by the worker launcher and runner.
# Keep this file Bash 3.2 compatible: it is sourced by macOS system Bash.

zgpt_cli_basename() {
    local cmd="${1:-}"
    basename "$cmd"
}

zgpt_cli_family() {
    local cmd="${1:-}" override="${2:-${ZGPT_CLI_FAMILY:-}}" base
    if [[ -n "$override" ]]; then
        case "$override" in
            claude|codex|pi|grok|agy|dsh|generic) printf '%s\n' "$override"; return 0 ;;
            antigravity|antigravity-cli) printf 'agy\n'; return 0 ;;
            *) printf 'generic\n'; return 0 ;;
        esac
    fi
    base="$(zgpt_cli_basename "$cmd" | tr '[:upper:]' '[:lower:]')"
    case "$base" in
        # Bridge/omni Claude wrappers first so startbridge-grok* stays Claude-family.
        startcccodex|claude|startclaude|*claude*|startomni-*|*startomni*|startspark*|startbridge|startbridge-*|startds|startdsf|gpt|glm)
            printf 'claude\n' ;;
        codex|startcodex|startcodex-*|*codex*)
            printf 'codex\n' ;;
        pi|startpi|startpi-*|pi-*)
            printf 'pi\n' ;;
        # Native Grok Build CLI and its startgrok* model wrappers (not startbridge-grok*).
        grok|startgrok|startgrok*)
            printf 'grok\n' ;;
        # Google Antigravity CLI (agy) and its wrappers.
        agy|agy-*|startagy|startagy-*|antigravity|antigravity-cli)
            printf 'agy\n' ;;
        # DeepSeek Harness TUI (dsh) and its wrappers (after startds/startdsf above).
        dsh|dsh-*|startdsh|startdsh-*|ndsh)
            printf 'dsh\n' ;;
        *)
            printf 'generic\n' ;;
    esac
}

zgpt_cli_ready_pattern() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        claude) printf '❯\n' ;;
        codex) printf '›\n' ;;
        pi) printf '›\n' ;;
        # Grok Build uses a Claude-like prompt prefix character.
        grok) printf '❯\n' ;;
        # Antigravity CLI shows "? for shortcuts" in its idle footer.
        agy) printf '? for shortcuts\n' ;;
        # DeepSeek Harness TUI draws a bordered ❯ composer (preferring Herdr agent
        # status idle/done via zgpt_cli_ready_via_herdr_agent when available).
        dsh) printf '❯\n' ;;
        *) printf '❯\n' ;;
    esac
}

zgpt_cli_ready_regex() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        # Pi's editor is a blank bordered input area, not a Codex-style glyph.
        # The trust dialog is bypassed by the managed --approve capability.
        pi) printf '^─{8,}[[:space:]]*$\n' ;;
        *) printf '\n' ;;
    esac
}

zgpt_cli_ready_blocker_regex() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        codex) printf 'Starting MCP servers\n' ;;
        *) printf '\n' ;;
    esac
}

zgpt_cli_ready_settle_secs() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        codex) printf '1\n' ;;
        *) printf '0\n' ;;
    esac
}

zgpt_cli_visible_output_blocked() {
    local cmd="${1:-}" override="${2:-}" screen="${3:-}" line current total
    [[ "$(zgpt_cli_family "$cmd" "$override")" == codex ]] || return 1
    while IFS= read -r line; do
        case "$line" in
            *"Starting MCP servers"*)
                if [[ "$line" =~ Starting[[:space:]]MCP[[:space:]]servers[[:space:]]\(([0-9]+)/([0-9]+)\) ]]; then
                    current="${BASH_REMATCH[1]}"
                    total="${BASH_REMATCH[2]}"
                    if (( current < total )); then
                        return 0
                    fi
                else
                    return 0
                fi
                ;;
        esac
    done <<EOF
$screen
EOF
    return 1
}

# Codex's composer is the last line that starts with `›`. Older builds show it
# bare as the final line; newer ones (0.16x) fill it with a dim placeholder
# ("› Ask Codex to do anything") and draw a status bar and "? for shortcuts"
# footer below it. Accept both, but only when at most a short footer follows
# the composer, and reject numbered selection menus ("› 1. Yes, continue" in
# trust/update dialogs) and a running turn ("esc to interrupt").
zgpt_cli_codex_visible_output_ready() {
    local screen="${1:-}" line composer="" after=0
    while IFS= read -r line; do
        [[ "$line" =~ [^[:space:]] ]] || continue
        if [[ "$line" =~ ^[[:space:]]*›([[:space:]]|$) ]]; then
            composer="$line"
            after=0
        elif [[ -n "$composer" ]]; then
            after=$((after + 1))
        fi
    done <<EOF
$screen
EOF
    [[ -n "$composer" ]] || return 1
    [[ "$composer" =~ ^[[:space:]]*›[[:space:]]*[0-9]+\. ]] && return 1
    [[ "$screen" == *"esc to interrupt"* ]] && return 1
    (( after <= 3 ))
}

# Antigravity CLI (agy) draws its idle footer as "? for shortcuts" below the
# prompt box. During an active turn or modal dialog (permission, question,
# trust, login), the footer switches to "esc to cancel" or a key-hint row
# ("tab Amend", "esc Skip", "enter Confirm") and omits "? for shortcuts".
# agy 1.5.30+ dropped that footer: the empty prompt box instead shows a mode
# placeholder ("> Auto mode: ... (shift+tab to cycle)"), which disappears
# while a turn is generating.
# agy 1.6.x shows neither: the idle prompt box is a bare ">" between two rule
# lines, so accept that exact shape as well.
zgpt_cli_agy_empty_composer_visible() {
    local screen="${1:-}" line prev2="" prev=""
    local rule='^[[:space:]]*(─){10,}[[:space:]]*$' prompt='^[[:space:]]*>[[:space:]]*$'
    while IFS= read -r line; do
        if [[ "$line" =~ $rule && "$prev" =~ $prompt && "$prev2" =~ $rule ]]; then
            return 0
        fi
        prev2="$prev"
        prev="$line"
    done <<EOF_SCREEN
$screen
EOF_SCREEN
    return 1
}

zgpt_cli_agy_visible_output_ready() {
    local screen="${1:-}"
    [[ "$screen" == *"? for shortcuts"* || "$screen" == *"(shift+tab to cycle)"* ]] \
        || zgpt_cli_agy_empty_composer_visible "$screen" || return 1
    [[ "$screen" == *"Generating..."* ]] && return 1
    [[ "$screen" == *"esc to cancel"* ]] && return 1
    [[ "$screen" == *"Do you trust the contents of this project?"* ]] && return 1
    [[ "$screen" == *"You are currently not signed in"* ]] && return 1
    [[ "$screen" == *"tab Amend"* ]] && return 1
    [[ "$screen" == *"esc Skip"* ]] && return 1
    [[ "$screen" == *"enter Confirm"* ]] && return 1
    return 0
}

# Claude Code's idle composer is a line starting with ❯ directly between two
# rule lines. A bare ❯ anywhere on screen proves nothing: common shell prompts
# end in ❯ (so it is visible before the CLI has even started, and text sent then
# is garbled), and startup dialogs use ❯ as their selection cursor.
zgpt_cli_claude_visible_output_ready() {
    local screen="${1:-}" line prev2="" prev=""
    local rule='^[[:space:]]*(─){10,}' composer='^[[:space:]]*❯'
    while IFS= read -r line; do
        if [[ "$line" =~ $rule && "$prev" =~ $composer && "$prev2" =~ $rule ]]; then
            return 0
        fi
        prev2="$prev"
        prev="$line"
    done <<EOF_SCREEN
$screen
EOF_SCREEN
    return 1
}

# Print why the CLI cannot become ready without a human decision, or return 1.
# Only for dialogs that a worker must never answer on the user's behalf.
zgpt_cli_startup_blocker() {
    local cmd="${1:-}" override="${2:-}" screen="${3:-}"
    [[ "$(zgpt_cli_family "$cmd" "$override")" == claude ]] || return 1
    [[ "$screen" == *"Bypass Permissions mode"* && "$screen" == *"Yes, I accept"* ]] || return 1
    printf '%s\n' 'Claude Code is waiting for the one-time Bypass Permissions confirmation; run `claude --dangerously-skip-permissions` in your own terminal, decide there, then relaunch'
}

# DeepSeek Harness TUI (dsh) draws its bordered ❯ composer immediately while
# still booting the Host / creating the Session ("Starting session..."), and
# uses ❯ for highlighted overlay items as well. Reject startup notices, active
# turns, and interactive overlays when checking visible screen text.
zgpt_cli_dsh_visible_output_ready() {
    local screen="${1:-}"
    [[ "$screen" == *"❯"* ]] || return 1
    [[ "$screen" == *"Starting session..."* ]] && return 1
    [[ "$screen" == *"esc to interrupt"* ]] && return 1
    [[ "$screen" == *"Esc to cancel"* ]] && return 1
    [[ "$screen" == *"Press Ctrl+C again to exit"* ]] && return 1
    return 0
}

# Return 0 when the CLI self-reports its lifecycle to Herdr via
# `herdr pane report-agent` and readiness should wait for Herdr agent_status
# idle/done rather than scraping the terminal screen (mirrors ndsh: dsh draws
# its composer before the Session exists, and only reports idle once ready).
zgpt_cli_ready_via_herdr_agent() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        dsh) return 0 ;;
        *) return 1 ;;
    esac
}

# Print how a CLI receives interactive prompt injection:
#   bracketed-paste -> bypass `herdr agent prompt` (Herdr 0.9.0 returns
#                      agent_not_ready for manually reported dsh agents) and
#                      send the prompt wrapped in bracketed paste sequences
#                      (\x1b[200~...\x1b[201~) followed by Enter.
#   default         -> prefer `herdr agent prompt` with plain pane fallback.
zgpt_cli_inject_style() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        dsh) printf 'bracketed-paste\n' ;;
        *) printf 'default\n' ;;
    esac
}

zgpt_cli_visible_output_ready() {
    local cmd="${1:-}" override="${2:-}" screen="${3:-}" ready_pattern="${4:-}" ready_regex="${5:-}"
    if zgpt_cli_visible_output_blocked "$cmd" "$override" "$screen"; then
        return 1
    fi
    if [[ -n "$ready_pattern" ]]; then
        if [[ "$(zgpt_cli_family "$cmd" "$override")" == codex && "$ready_pattern" == "›" ]]; then
            zgpt_cli_codex_visible_output_ready "$screen"
        elif [[ "$(zgpt_cli_family "$cmd" "$override")" == agy && "$ready_pattern" == "? for shortcuts" ]]; then
            zgpt_cli_agy_visible_output_ready "$screen"
        elif [[ "$(zgpt_cli_family "$cmd" "$override")" == claude && "$ready_pattern" == "❯" ]]; then
            zgpt_cli_claude_visible_output_ready "$screen"
        elif [[ "$(zgpt_cli_family "$cmd" "$override")" == dsh && "$ready_pattern" == "❯" ]]; then
            zgpt_cli_dsh_visible_output_ready "$screen"
        else
            printf '%s\n' "$screen" | grep -qF "$ready_pattern"
        fi
    elif [[ -n "$ready_regex" ]]; then
        printf '%s\n' "$screen" | grep -Eq -- "$ready_regex"
    else
        return 1
    fi
}

# These are deliberately separate capabilities. Callers can opt into explicit
# flags without coupling readiness or print-mode behavior to startup policy.
#
# --bare is a startup-speed optimization, but it also makes Anthropic auth
# "strictly ANTHROPIC_API_KEY or apiKeyHelper" -- OAuth and the keychain are
# never read. So on an OAuth login (a claude.ai Pro/Max subscription) with no
# API key in the environment, every --bare worker comes up unauthenticated and
# answers its first request with "Not logged in · Please run /login", while
# `claude auth status` still reports loggedIn:true. Verified directly:
#   claude -p "..."         -> ok
#   claude --bare -p "..."  -> Not logged in · Please run /login
#
# Only add it when the credential --bare can actually see is present. An
# explicit --bare still forces it, so an API-key user keeps the faster startup.
zgpt_cli_startup_bare() {
    [[ "$(zgpt_cli_family "${1:-}" "${2:-}")" == claude ]] || return 1
    [[ -n "${ANTHROPIC_API_KEY:-}" ]]
}

# Print how a CLI takes an effort level: "flag" (--effort X), "codex"
# (-c model_reasoning_effort=X) or "pi" (--thinking X). Returns 1 when the CLI
# has no known effort option.
zgpt_cli_effort_style() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        claude|grok|agy|dsh) printf 'flag\n' ;;
        codex) printf 'codex\n' ;;
        pi) printf 'pi\n' ;;
        *) return 1 ;;
    esac
}

# Codex starts app-provided MCP servers unless apps are disabled. Managed
# interactive workers disable apps by default to avoid slow/noisy app MCP
# startup; callers can append --enable apps later to override this default.
zgpt_cli_startup_disable_apps() {
    [[ "$(zgpt_cli_family "${1:-}" "${2:-}")" == codex ]]
}

zgpt_effort_valid() {
    case "${1:-}" in
        low|medium|high|xhigh|max) return 0 ;;
        *) return 1 ;;
    esac
}

# Return the managed auto-approve flag for a family, or empty when none applies.
# Callers should only append this when zgpt_cli_startup_approve returns success.
zgpt_cli_approve_flag() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        pi) printf '%s\n' '--approve' ;;
        grok) printf '%s\n' '--always-approve' ;;
        agy) printf '%s\n' '--dangerously-skip-permissions' ;;
        *) printf '\n' ;;
    esac
}

# Pi asks for project trust on first launch. Grok and Antigravity CLI (agy)
# default to permission prompts unless auto-approve is set. Managed workers
# auto-approve only when the caller did not supply an explicit approve/permission
# policy.
zgpt_cli_startup_approve() {
    local family arg
    family="$(zgpt_cli_family "${1:-}" "${2:-}")"
    case "$family" in
        pi)
            shift 2 || true
            for arg in "$@"; do
                case "$arg" in
                    --approve|-a|--no-approve|-na) return 1 ;;
                esac
            done
            return 0
            ;;
        grok)
            shift 2 || true
            for arg in "$@"; do
                case "$arg" in
                    --always-approve|--permission-mode|--permission-mode=*) return 1 ;;
                esac
            done
            return 0
            ;;
        agy)
            shift 2 || true
            for arg in "$@"; do
                case "$arg" in
                    --dangerously-skip-permissions|--dangerously-skip-permissions=*|--mode|--mode=*|--sandbox|--sandbox=*) return 1 ;;
                esac
            done
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

zgpt_cli_requires_visible_editor() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        claude|codex|pi|grok|agy|dsh) return 0 ;;
        *) return 1 ;;
    esac
}

zgpt_cli_print_style() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        claude) printf 'claude\n' ;;
        codex) printf 'codex\n' ;;
        pi) printf 'pi\n' ;;
        # Grok headless uses -p / --single (Claude-compatible form).
        grok) printf 'claude\n' ;;
        # Antigravity CLI print mode uses -p / --print (Claude-compatible form).
        agy) printf 'claude\n' ;;
        # DeepSeek Harness TUI one-shot mode uses -p / --prompt (Claude-compatible form).
        dsh) printf 'claude\n' ;;
        *) printf 'generic\n' ;;
    esac
}

zgpt_cli_exit_prompt() {
    case "$(zgpt_cli_family "${1:-}" "${2:-}")" in
        claude|codex|pi|grok|agy|dsh) printf '/exit\n' ;;
        *) printf 'exit\n' ;;
    esac
}

# Emit a command invocation suitable for a generated print-mode runner. The
# caller has already assigned worker_cmd, prompt, and worker_args as globals
# before sourcing/invoking this function (see zgpt-worker-pane.sh).
# shellcheck disable=SC2154 # worker_args/prompt: caller-scoped globals, not local to this file
zgpt_cli_run_print() {
    local family
    family="$(zgpt_cli_print_style "${worker_cmd:-}" "${worker_family:-}")"
    case "$family" in
        claude) "$worker_cmd" "${worker_args[@]+${worker_args[@]}}" -p "$prompt" ;;
        codex) "$worker_cmd" "${worker_args[@]+${worker_args[@]}}" exec "$prompt" ;;
        pi) "$worker_cmd" "${worker_args[@]+${worker_args[@]}}" --print "$prompt" ;;
        *) "$worker_cmd" "${worker_args[@]+${worker_args[@]}}" "$prompt" ;;
    esac
}
