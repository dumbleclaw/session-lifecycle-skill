---
name: session-lifecycle
description: "Conversation Session Lifecycle Management. Run at session close to flush internOS workstream state, journals, gbrain, version control, and backup before the context clears. Triggered by goodbye, end session, closing the day, wrap up, or direct request."
version: 1.0.0
author: Aibus Dumbleclaw
license: MIT
platforms: [claude-code, hermes, openclaw]
prerequisites:
  skills: [intern-os]
  optional_skills: [content-machine/journaling, gbrain-internos-setup, aibus-os-backup]
metadata:
  hermes:
    tags: [session-lifecycle, checkpoint, internos, gbrain, backup, journaling]
    related_skills: [intern-os, content-machine/journaling, gbrain-internos-setup, aibus-os-backup]
  repo: https://github.com/dumbleclaw/session-lifecycle-skill
  supersedes: session-lifecycle-checkpoint (productivity/session-lifecycle-checkpoint)
---

# Session Lifecycle — Close Ritual

**This skill runs DURING the session, while the agent still has full context.**
The post-session hook (`session-end.sh`) handles deterministic scripted tasks after the session ends.

---

## Trigger Phrases

Load and execute this skill when the user says any of:

> "goodbye" · "end session" · "let's wrap up" · "closing the day" · "call it a day" ·
> "let's close" · "session end" · "we're done for today" · "save and close" ·
> "time to stop" · "let's end this" · "close the session" · or similar intent.

Also self-trigger when:
- Context has been compressed 2+ times
- A major milestone was just reached
- The user asks for a backup/checkpoint before a risky operation

Do NOT trigger for quick one-off questions with no state change.

---

## Close Ritual — Ordered Steps

Execute in this sequence. Each step is a gate: if it fails, fix it before advancing.

### 1. Orient — what happened this session?

Before touching any file, build a grounded picture:

```bash
git -C ~/.hermes diff --name-only HEAD 2>/dev/null | head -30
git -C ~/.hermes status --short --branch
```

Identify:
- Which workstreams were touched (by file path)
- What changed that's meaningful (decisions, config, code, docs)
- What's uncommitted

Do not rely on memory. Read files.

---

### 2. internOS — update touched workstreams

For each workstream touched this session:

**STATUS.md** — update phase, current, next, blockers, last_updated
**MEMORY.md** — consolidate if >80 lines (summary, not log); add durable facts from this session
**DECISIONS.md** — add any decisions made with date, rationale, owner
**SESSIONS.md** — append one-line summary: `YYYY-MM-DD HH:MM · <session-id> · <what was done>`

Release or mark done any tick tasks completed this session:
```bash
tick done TASK-XXX @<agent> 2>/dev/null || true
```

Run sync-check to confirm healthy:
```bash
~/.claude/skills/intern-os/scripts/sync-check.sh ~/.hermes/workspaces/agencia 2>/dev/null | tail -3
```

---

### 3. Content journaling — flush signal from this session

For each workstream with `journals/` active:

Check `journals/changelog.md` — is the session's meaningful work logged?
If not, add a brief entry (type: change, approval: internal-only).

Convert any strong changelog entries into `journals/content-backlog.md` candidates if not already there.

Skip if: no journals/ in touched workstreams, or no meaningful content signal this session.

---

### 4. gbrain — synthesize and import

Only if there was substantive work (decisions, configs, new systems, patterns):

```bash
# Convert today's sessions to corpus
python3 ~/.hermes/scripts/sessions-to-corpus.py --date today 2>/dev/null || \
python3 ~/.hermes/scripts/sessions-to-corpus.py --date $(date +%Y-%m-%d)

# Check if corpus is substantive (>200 chars)
wc -c ~/.hermes/gbrain-notes/corpus/$(date +%Y-%m-%d).md 2>/dev/null
```

If substantive:
- Synthesize inline: read the corpus, identify brain-worthy decisions/patterns
- Write pages to `/tmp/gbrain-synth/` using slug rules from `gbrain-internos-setup`
- Import:
```bash
OPENAI_API_KEY=$(grep '^OPENAI_API_KEY=' ~/.hermes/.env | cut -d= -f2-) \
GBRAIN_DISABLE_DIRECT_POOL=1 \
~/.bun/bin/gbrain import /tmp/gbrain-synth/
```

Skip if: sparse session, routine ops, already synced recently.

---

### 5. Version control — commit

Stage and commit all touched workstream files:

```bash
git -C ~/.hermes add \
  workspaces/ \
  memories/ \
  skills/operations/ \
  skills/content-machine/ \
  cron/jobs.json

git -C ~/.hermes diff --cached --stat
```

Confirm no secrets or sensitive paths are staged:
```bash
git -C ~/.hermes diff --cached --name-only | grep -iE "\.env|auth\.json|\.key|secret" && echo "WARNING: sensitive file staged" || true
```

Commit:
```bash
git -C ~/.hermes commit -m "chore: session close — $(date +%Y-%m-%d)"
```

Do not push — the `session-end.sh` hook pushes after the session ends.

---

### 6. Backup — aibus-os

```bash
~/.hermes/scripts/aibus_os_backup.sh
```

Confirms: all workstream files, memories, skills, cron config are replicated to `github.com/dumbleclaw/aibus-os`.

---

### 7. Healthcheck — verify key systems

Quick sanity on anything that was active this session:

```bash
# gbrain
OPENAI_API_KEY=$(grep '^OPENAI_API_KEY=' ~/.hermes/.env | cut -d= -f2-) \
GBRAIN_DISABLE_DIRECT_POOL=1 \
~/.bun/bin/gbrain stats 2>/dev/null | grep -E "Pages:|Chunks:|Embedded:"

# Cron jobs
python3 -c "
import json; jobs=json.load(open('/home/dumbleclaw/.hermes/cron/jobs.json'))['jobs']
for j in jobs: print(f\"{j['name']}: {j['last_status'] or 'never run'} | next: {j.get('next_run_at','?')[:16]}\")
"

# MCP (Claude Code only)
# claude mcp list 2>/dev/null | grep -E "✓|✗" || true
```

Report any failures. Do not block close on non-critical health issues.

---

### 8. Close summary

Report to the user:

```
Session closed — YYYY-MM-DD

Workstreams updated: [list]
Journaling: [flushed / skipped]
gbrain: [N pages imported / skipped]
Commit: [SHA or "nothing to commit"]
Backup: [pushed SHA / "up to date"]
Health: [all ok / issues: ...]

Hook will run on session end: git push, session log, external pings.
```

---

## Runtime Notes

### Claude Code
- `session-end.sh` hook fires automatically after `/new` or session end
- Hook handles: git push, SESSIONS.md timestamp, external pings
- This skill handles: the reasoning-dependent steps above

### Hermes Agent
- Supersedes `session-lifecycle-checkpoint` — use this skill instead
- Deliver the close summary to the origin Slack thread

### OpenClaw / other runtimes
- Steps 1–7 apply unchanged
- Hook integration depends on runtime capabilities

---

## What NOT to do

- Do not push git manually — the hook does it
- Do not `/new` before completing steps 1–3 at minimum
- Do not write massive handoff notes — durable files are the handoff
- Do not skip step 5 (commit) if files changed — the hook's push needs something to push
- Do not run gbrain synthesis if the session was purely conversational with no operational changes

---

## Relationship to session-end.sh hook

| Responsibility | Skill (this) | Hook (session-end.sh) |
|---------------|--------------|----------------------|
| internOS updates | ✅ | ❌ (no context) |
| Content journaling | ✅ | ❌ |
| gbrain synthesis | ✅ | ❌ |
| Git commit | ✅ | ❌ |
| Backup | ✅ | ❌ |
| Healthcheck report | ✅ | partial (external pings) |
| Git push | ❌ | ✅ |
| SESSIONS.md timestamp | ❌ | ✅ |
| Session JSONL log | ❌ | ✅ |
| External service pings | ❌ | ✅ |
