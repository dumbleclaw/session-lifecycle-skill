#!/usr/bin/env bash
#
# session-end.sh — internOS + Session Lifecycle post-session hook
#
# Fires automatically at Claude Code session end (SessionEnd hook in settings.json).
# Runs WITHOUT agent context — deterministic scripted tasks only.
#
# Responsibilities (the agent-reasoning steps are handled by the session-lifecycle skill):
#   1. Stamp BRIEF.md with last_updated
#   2. Append timestamp + session ID to SESSIONS.md
#   3. Log session JSONL metadata to ~/.hermes/logs/sessions.log
#   4. Push any unpushed commits in ~/.hermes to origin
#   5. Run sync-check and write .internos-warnings for next session
#   6. External health pings — gbrain, cron job state (best-effort, non-blocking)
#
# Exit: 0 (always). Never blocks or errors visibly — hook failures are logged, not surfaced.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
LOG_FILE="$HERMES_HOME/logs/sessions.log"
TIMESTAMP="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
TODAY="$(date -u '+%Y-%m-%d')"

# ---------------------------------------------------------------------------
# 1. Resolve workstream (may be empty — hook runs regardless)
# ---------------------------------------------------------------------------
workstream_dir=""
if [[ -f "$SCRIPT_DIR/resolve-thread.sh" ]]; then
    workstream_dir="$("$SCRIPT_DIR/resolve-thread.sh" 2>/dev/null || true)"
    # Strip any error text — resolve-thread outputs the path on stdout only on exit 0
    exit_code=$?
    if [[ $exit_code -ne 0 ]]; then
        workstream_dir=""
    fi
fi

# ---------------------------------------------------------------------------
# 2. Stamp BRIEF.md with last_updated (workstream-scoped)
# ---------------------------------------------------------------------------
if [[ -n "$workstream_dir" && -f "$workstream_dir/BRIEF.md" ]]; then
    brief_file="$workstream_dir/BRIEF.md"
    if grep -q "^last_updated:" "$brief_file" 2>/dev/null; then
        sed -i.bak "s/^last_updated:.*/last_updated: $TODAY/" "$brief_file" && rm -f "$brief_file.bak"
    else
        if grep -q "^thread_id:\|^created:" "$brief_file" 2>/dev/null; then
            sed -i.bak "/^\(thread_id\|created\):/a\\
last_updated: $TODAY" "$brief_file" && rm -f "$brief_file.bak"
        fi
    fi
fi

# ---------------------------------------------------------------------------
# 3. Append to SESSIONS.md (workstream-scoped)
# ---------------------------------------------------------------------------
if [[ -n "$workstream_dir" ]]; then
    sessions_file="$workstream_dir/SESSIONS.md"
    # Session ID: use CLAUDE_SESSION_ID env if available, else derive from timestamp
    session_id="${CLAUDE_SESSION_ID:-$(echo "$TIMESTAMP" | md5sum | cut -c1-8)}"
    echo "$TIMESTAMP · $session_id" >> "$sessions_file"
fi

# ---------------------------------------------------------------------------
# 4. Log session metadata to ~/.hermes/logs/sessions.log
# ---------------------------------------------------------------------------
mkdir -p "$(dirname "$LOG_FILE")"
{
    echo "---"
    echo "timestamp: $TIMESTAMP"
    echo "session_id: ${CLAUDE_SESSION_ID:-unknown}"
    echo "workstream: ${workstream_dir:-none}"
    echo "cwd: ${PWD:-unknown}"
} >> "$LOG_FILE" 2>/dev/null || true

# ---------------------------------------------------------------------------
# 5. Push unpushed commits in ~/.hermes to origin (best-effort)
# ---------------------------------------------------------------------------
push_hermes() {
    local hermes="$HERMES_HOME"
    if ! git -C "$hermes" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        return 0
    fi
    # Check if there are commits ahead of origin/main
    local ahead
    ahead=$(git -C "$hermes" rev-list --count "origin/main..HEAD" 2>/dev/null || echo "0")
    if [[ "$ahead" -gt 0 ]]; then
        git -C "$hermes" push origin main --quiet 2>/dev/null && \
            echo "session-end: pushed $ahead commit(s) to origin/main" >> "$LOG_FILE" || \
            echo "session-end: push failed (will retry next session)" >> "$LOG_FILE"
    fi
}
push_hermes || true

# ---------------------------------------------------------------------------
# 6. Run sync-check and write .internos-warnings (workstream-scoped)
# ---------------------------------------------------------------------------
if [[ -n "$workstream_dir" ]]; then
    warnings_file="$workstream_dir/.internos-warnings"
    sync_script=""
    for candidate in \
        "$SCRIPT_DIR/sync-check.sh" \
        "$HOME/.claude/skills/intern-os/scripts/sync-check.sh" \
        "$HERMES_HOME/skills/intern-os/scripts/sync-check.sh"; do
        if [[ -f "$candidate" ]]; then
            sync_script="$candidate"
            break
        fi
    done
    if [[ -n "$sync_script" ]]; then
        sync_output=$(bash "$sync_script" --workstream "$workstream_dir" 2>&1 || true)
        if [[ -n "$sync_output" ]]; then
            echo "$sync_output" > "$warnings_file"
        fi
    fi
fi

# ---------------------------------------------------------------------------
# 7. External health pings (best-effort, non-blocking, 5s timeout each)
# ---------------------------------------------------------------------------
ping_gbrain() {
    local api_key
    api_key=$(grep '^OPENAI_API_KEY=' "$HERMES_HOME/.env" 2>/dev/null | cut -d= -f2- | tr -d '\n')
    if [[ -z "$api_key" ]]; then return 0; fi
    local gbrain="$HOME/.bun/bin/gbrain"
    if [[ ! -f "$gbrain" ]]; then return 0; fi
    local result
    result=$(timeout 10 env \
        OPENAI_API_KEY="$api_key" \
        GBRAIN_DISABLE_DIRECT_POOL=1 \
        "$gbrain" stats 2>/dev/null | grep "^Pages:" || echo "gbrain: unreachable")
    echo "session-end: gbrain health: $result" >> "$LOG_FILE" 2>/dev/null || true
}

ping_cron() {
    local jobs_file="$HERMES_HOME/cron/jobs.json"
    if [[ ! -f "$jobs_file" ]]; then return 0; fi
    python3 -c "
import json, sys
try:
    jobs = json.load(open('$jobs_file'))['jobs']
    for j in jobs:
        status = j.get('last_status') or 'never'
        name = j.get('name', '?')
        print(f'  {name}: {status}')
except Exception as e:
    print(f'  cron check failed: {e}')
" >> "$LOG_FILE" 2>/dev/null || true
}

{
    echo "session-end: health pings @ $TIMESTAMP" >> "$LOG_FILE"
    ping_gbrain
    echo "session-end: cron jobs:" >> "$LOG_FILE"
    ping_cron
} || true

exit 0
