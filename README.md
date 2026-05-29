# session-lifecycle-skill

**Conversation Session Lifecycle Management** for Claude Code, Hermes Agent, and OpenClaw.

Two components with a clean separation of concerns:

| Component | When | Does |
|-----------|------|------|
| `SKILL.md` | During session (with agent) | internOS updates, journaling, gbrain, commit, backup, healthcheck |
| `session-end.sh` | After session (no agent) | git push, session log, external health pings |

## The separation

The **skill** runs while the agent has full context — it does the reasoning-dependent work:
updating workstream STATUS/MEMORY/DECISIONS, flushing content journals, synthesizing gbrain
pages, committing files, and running the aibus-os backup.

The **hook** runs after the session ends — deterministic scripted tasks only:
pushing the commit, logging session metadata, and pinging external services.

## Trigger phrases (skill)

> "goodbye" · "end session" · "let's wrap up" · "closing the day" ·
> "call it a day" · "we're done" · "save and close" · "let's end this"

## Install

**Skill:**
```bash
mkdir -p ~/.hermes/skills/operations/session-lifecycle
curl -sSL https://raw.githubusercontent.com/dumbleclaw/session-lifecycle-skill/main/SKILL.md \
  > ~/.hermes/skills/operations/session-lifecycle/SKILL.md
```

**Hook (Claude Code):**
```bash
# Replace or extend your existing session-end.sh
curl -sSL https://raw.githubusercontent.com/dumbleclaw/session-lifecycle-skill/main/session-end.sh \
  > ~/.claude/skills/intern-os/scripts/session-end.sh
chmod +x ~/.claude/skills/intern-os/scripts/session-end.sh
```

The hook is already wired if you have internOS installed (`~/.claude/settings.json` → `hooks.SessionEnd`).

## Prerequisites

- [intern-os](https://github.com/fruteroclub/intern-os) — internOS workstream framework
- [gbrain-internos-setup](https://github.com/dumbleclaw/gbrain-internos-setup) — for gbrain step (optional)
- [content-machine-skill](https://github.com/dumbleclaw/content-machine-skill) — for journaling step (optional)

## Close ritual steps

1. **Orient** — read git status, identify touched workstreams
2. **internOS** — update STATUS, MEMORY, DECISIONS, SESSIONS; release tick tasks
3. **Content journaling** — flush signal to journals/changelog.md
4. **gbrain** — synthesize and import if substantive
5. **Version control** — stage and commit
6. **Backup** — aibus-os backup (push to private repo)
7. **Healthcheck** — gbrain stats, cron jobs, MCP connections
8. **Summary** — report to user; hook takes over on session end

## License

MIT
