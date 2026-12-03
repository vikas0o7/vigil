# AgentVigil

Native macOS menu bar power & checkpoint guard for Antigravity IDE, Antigravity 2.0, and the Antigravity CLI (`agy`).

## Features

- **Keep Screen & Mac Awake While Working:** Uses IOKit `IOPMAssertionCreateWithName` (`kIOPMAssertionTypePreventUserIdleDisplaySleep` or system-only) while an Antigravity agent turn is active, with a 10-minute heartbeat TTL so crashes never leave your Mac stuck awake.
- **Automatic Sleep Guards:**
  - **Battery:** `<= 15%` on battery power (configurable `5%–50%`; critical failsafe at `<= 10%`).
  - **5-Hour Quota:** `< 15%` remaining or automatic quota error detection (`429` / `RESOURCE_EXHAUSTED`).
  - **Weekly Quota:** `< 25%` remaining or automatic quota error detection.
- **Graceful Pause & `.agents/CHECKPOINT.md`:**
  - Injects a pause instruction on `PreInvocation` so the agent finishes its current atomic edit, writes `.agents/CHECKPOINT.md`, and stops cleanly.
  - Falls back to a zero-LLM checkpoint (`git status`, `git diff --stat`, and `transcript.jsonl` tail) if quota runs out mid-turn or battery hits critical level.
  - Automatically injects `.agents/CHECKPOINT.md` on the next `SessionStart` (archiving it to `.agents/checkpoints/`).
- **Manual Pause from Chat or CLI:** Includes a global `/pause` skill in `~/.gemini/config/skills/pause/SKILL.md` plus `agent-vigil-hook pause [--sleep]`.

## Build & Run

```bash
# Run unit tests
./scripts/test.sh

# Build signed app bundle (dist/AgentVigil.app)
./scripts/build-app.sh

# Launch menu bar app
open dist/AgentVigil.app
```

## CLI Usage (`agent-vigil-hook`)

```bash
# Install global Antigravity hooks & /pause skill
./dist/AgentVigil.app/Contents/Helpers/agent-vigil-hook install

# Inspect live status
./dist/AgentVigil.app/Contents/Helpers/agent-vigil-hook status

# Sync exact quota percentages (or configure a custom quota probe command in Settings)
./dist/AgentVigil.app/Contents/Helpers/agent-vigil-hook set-quota --five-hour 72 --weekly 68

# Request pause & sleep manually
./dist/AgentVigil.app/Contents/Helpers/agent-vigil-hook pause --sleep
```
