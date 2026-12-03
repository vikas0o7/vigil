# AgentVigil Design Specification

**Date:** 2026-12-03
**Location:** `/Users/vikashsingh/Documents/projects/agent-vigil`
**Targets:** `AgentVigil.app` (macOS menu bar app), `agent-vigil-hook` (Antigravity lifecycle hook & CLI binary), `VigilCore` (shared Swift library), global `~/.gemini/config/hooks.json` integration + `/pause` skill.

---

## 1. Problem Statement & Goals

Long-running Antigravity IDE / CLI / 2.0 agent tasks on macOS need two opposing power guarantees:
1. **Stay awake while working:** Keep the display and system awake while any Antigravity agent turn is actively running, without leaving an infinite wake lock if the IDE crashes.
2. **Pause cleanly and sleep when limits hit:** When battery drops too low, 5-hour or weekly quota crosses a threshold or exhausts, or the user requests a pause from chat/CLI/menu bar, ask the agent to write a structured resume checkpoint (`.agents/CHECKPOINT.md`), stop cleanly, release the wake lock, and put the Mac to sleep after an optional cancellable countdown. Next session start automatically injects that checkpoint so work resumes seamlessly.

### Default Thresholds
- **Battery:** `<= 15%` on battery power (configurable `5%–50%`; optionally ignore when plugged into AC power, default `batteryOnlyWhenUnplugged = true`).
- **5-Hour Quota:** `< 15%` remaining OR quota exhaustion detected (configurable `0%–50%`).
- **1-Week Quota:** `< 25%` remaining OR quota exhaustion detected (configurable `0%–50%`).

---

## 2. Architecture & Data Flow

```text
Antigravity (IDE / App / CLI)
   │
   ├─ Lifecycle Hooks (stdin/stdout JSON) ──► agent-vigil-hook
   │    ├─ SessionStart                        ├─ Reads/writes ~/Library/Application Support/AgentVigil/
   │    ├─ PreInvocation                       │    (config.json, state.json, lock)
   │    ├─ PostToolUse                         ├─ Evaluates PolicyEngine (Battery + 5h + 1w + Manual Pause)
   │    └─ Stop                                ├─ Manages .agents/CHECKPOINT.md (resume inject + fallback)
   │                                           └─ Posts DistributedNotification: com.agentvigil.stateChanged
   │
   └─ Chat / CLI (/pause skill, `agent-vigil-hook`)
                                               ▲
                                               │ watches notifications + polls battery/probe
                                               ▼
                                        AgentVigil.app (NSStatusItem + NSPopover)
                                           ├─ IOKit IOPMAssertion (10-min heartbeat TTL)
                                           ├─ Live Monitor & Settings UI
                                           └─ Pre-sleep countdown ─► pmset sleepnow
```

### Shared Storage (`VigilStorage`)
- Default root: `~/Library/Application Support/AgentVigil/` (overridable via `AGENT_VIGIL_HOME` for tests and smoke runs).
- Files:
  - `config.json` (`VigilConfig`)
  - `state.json` (`RuntimeState`)
  - `.lock` (advisory `flock` lock coordinating concurrent hook invocations and menu bar app reads/writes)
- All writes are atomic (`Data.write(to:options:.atomic)`).

---

## 3. Antigravity Lifecycle Hook Contracts

Based on Antigravity's `hooks.json` specification (camelCase JSON over stdin/stdout):

1. **`SessionStart`** (`agent-vigil-hook session-start`)
   - Registers `conversationId` in `state.activeSessions` with `startedAt`, `lastHeartbeat`, `cwd`, `modelName`, `transcriptPath`.
   - If `config.autoInjectCheckpointOnResume` is `true` and `<workspace>/.agents/CHECKPOINT.md` exists, reads it, archives it to `<workspace>/.agents/checkpoints/CHECKPOINT-<timestamp>.md`, and returns:
     `{"injectSteps": [{"systemMessage": {"systemMessage": "<checkpoint context>"}}]}`.
   - Otherwise returns `{}`.

2. **`PreInvocation`** (`agent-vigil-hook pre-invocation`)
   - Refreshes `lastHeartbeat` and increments `invocationCount`.
   - Reads current `BatteryStatus` and `QuotaState` (applying any expired 5h/7d window resets and optional `quotaProbeCommand`).
   - Evaluates `PolicyEngine.evaluate(...)`:
     - `.allow`: returns `{}`.
     - `.requestGracefulCheckpoint(reason)`: marks `checkpointRequestedAt = now`, sets `graceInvocationsRemaining = config.maxGraceInvocations` (default `3`), and returns `injectSteps` containing a `systemMessage` instructing the agent to finish its current atomic step, write `.agents/CHECKPOINT.md` (goal, completed work, modified files, test status, exact next steps), and end its turn cleanly.
     - `.allowGraceStep(reason, remaining)`: decrements `graceInvocationsRemaining` and returns `{}` so the agent can complete writing `.agents/CHECKPOINT.md`.
     - `.terminateCheckpointReady(reason)`: `.agents/CHECKPOINT.md` was updated after `checkpointRequestedAt`; returns `{"terminationBehavior": "terminate"}`.
     - `.terminateHardFailsafe(reason)`: grace budget exhausted or critical battery (`<= max(5, batteryThresholdPct - 5)`); writes fallback `.agents/CHECKPOINT.md` immediately and returns `{"terminationBehavior": "terminate", "injectSteps": [{"errorMessage": {"userMessage": "..."}}]}`.

3. **`PostToolUse`** (`agent-vigil-hook post-tool-use`)
   - Refreshes `lastHeartbeat` for `conversationId` and returns `{}`.

4. **`Stop`** (`agent-vigil-hook stop`)
   - Removes `conversationId` from `state.activeSessions`.
   - If `terminationReason == "ERROR"` and `QuotaManager.isQuotaError(error)` matches, records quota exhaustion (`exhausted`, `0%` for the matched window or active error) and writes a zero-LLM fallback `.agents/CHECKPOINT.md`.
   - If the session had `pauseReason != nil` and no updated `.agents/CHECKPOINT.md` exists yet, writes the fallback `.agents/CHECKPOINT.md`.
   - Updates `state.lastCheckpoint` when a checkpoint was produced.
   - If `state.activeSessions.isEmpty` and (`config.autoSleepOnPause && (pauseTriggered || quotaExhausted || state.manualPauseSleepAfter)`), schedules `state.pendingSleep` (`scheduledFor = now + sleepCountdownSeconds`).
   - Clears `manualPauseRequested` / `manualPauseSleepAfter` once all active sessions finish.
   - Posts `com.agentvigil.stateChanged` and outputs `{"decision": "stop"}`.

---

## 4. Quota Tracking Model (Honest & Deterministic)

Antigravity does not currently expose a public local API for exact 5-hour or weekly remaining quota percentages. AgentVigil therefore combines three transparent mechanisms and never fabricates numbers:
1. **Always-on Exhaustion Detection:** Inspects `Stop` hook `error` text for rate-limit / quota markers (`quota`, `rate limit`, `429`, `RESOURCE_EXHAUSTED`, `5-hour`, `5hr`, `weekly`, `usage limit`).
2. **Exact Synced Values:** Set via the inline popover editor, CLI (`agent-vigil-hook set-quota --five-hour <n> --weekly <n>`), or `state.json`. Unsynced windows clearly show `Auto` (`Error detect`).
3. **Optional Probe Command:** Users with a custom script can configure `quotaProbeCommand` returning JSON `{"fiveHourRemainingPct": ..., "weeklyRemainingPct": ..., "fiveHourResetAt": "...", "weeklyResetAt": "..."}` (ISO-8601 optional).

---

## 5. Graceful & Zero-LLM Fallback Checkpointing

Checkpoint location: `<workspace>/.agents/CHECKPOINT.md`
- **Agent-generated (soft pause / `/pause`):** Written by the agent before ending its turn.
- **Zero-LLM fallback (`CheckpointManager.writeFallbackCheckpoint`):** Written directly by `agent-vigil-hook` on quota errors or hard battery failsafe:
  - Captures UTC + local timestamp, pause reason, `conversationId`, `git rev-parse --abbrev-ref HEAD`, `git status --short`, `git diff --stat` (safely degrades for non-git directories).
  - Extracts the last 8 user/assistant entries from `transcriptPath` (`transcript.jsonl`) when present, truncating each safely.
- **Auto-resume:** On next `SessionStart`, `CheckpointManager.consumeCheckpointForResume` reads `.agents/CHECKPOINT.md`, archives it under `.agents/checkpoints/CHECKPOINT-<timestamp>.md` so it isn't re-injected repeatedly, and injects it as startup context.

---

## 6. macOS Power & Sleep Control

- **Wake Assertion (`SleepAssertionManager`):**
  - Uses `IOKit.pwr_mgt` (`IOPMAssertionCreateWithName` / `IOPMAssertionRelease`).
  - `kIOPMAssertionTypePreventUserIdleDisplaySleep` when `keepDisplayAwake == true`, or `kIOPMAssertionTypePreventUserIdleSystemSleep` when `keepDisplayAwake == false`.
  - Active only while `activeSessions` has at least one session whose `lastHeartbeat` is within `heartbeatTTLSeconds` (default `600s` = 10 minutes), guaranteeing crash safety.
- **Sleep Trigger (`SleepExecutor`):**
  - Releases active `IOPMAssertion` before invoking `/usr/bin/pmset sleepnow`.
  - All tests, snapshot runs, and dry-run CLI invocations set `AGENT_VIGIL_DRY_RUN_SLEEP=1` or inject a mock `SleepExecuting` so `pmset sleepnow` is never called during verification.

---

## 7. UI Design Specification (`design-taste-frontend`)

- **Surface:** `368pt` wide native `NSPopover` (LSUIElement menu bar app, no Dock icon).
- **Palette (Zero violet/lavender):**
  - **Light ("Sheet & Biro"):** window `#FFFFFF`, surface `#F4F4F4`, ink `#111111`, muted `#6B6B6B`, hairline `rgba(17,17,17,0.12)`, accent `#1A4BE0` (biro blue), semantic warning `#B45309`, semantic danger `#C81E1E`, semantic ok `#0F7D45`.
  - **Dark ("x.ai dark"):** window `#070708`, surface `#151517`, elevated `#1C1D20`, ink `#F2F2F0`, muted `#8E8E93`, hairline `rgba(255,255,255,0.10)`, top highlight `rgba(255,255,255,0.06)`, accent `#3B76F6` (cobalt blue).
- **Geometry & Hierarchy:**
  - Sharp developer-tool radii: `8pt` cards, `6pt` inner rows/controls, `4pt` buttons & badges.
  - Strict two-level hierarchy: window ground -> flat 1px-bordered card (`12–14pt` padding), never nested boxes inside cards.
  - Tabular monospace (`SF Mono` / `.monospacedDigit()`) for percentages, threshold badges, timers, and countdowns.
  - One primary filled action button per view (`Pause & checkpoint` or `Cancel pause`); secondary actions use 1px bordered secondary style (`Sleep Mac`).
  - Micro-interactions: `120ms` ease-out hover highlight and `0.985` click press scale; zero tilt, bouncing, or decorative blur.
- **Views:**
  - **Header:** Custom `VigilMark` geometric icon + `AgentVigil` + live status pill (`Awake` with single indicator dot, `Idle`, or `Paused`) + `Monitor | Settings` segmented switch.
  - **Contextual Banner:** Appears only when actionable (`Install Antigravity hooks`, `Sleeping in Xs` countdown with `Cancel sleep`, or `Checkpoint requested`).
  - **Monitor Tab:** Active Session card, Guards card (Battery `<= 15%`, 5h Quota `< 15%`, Weekly Quota `< 25%` with flat 4pt track + 1pt threshold notch + inline quota sync editor), Latest Checkpoint card (`Open` button), Bottom Action Row.
  - **Settings Tab:** Threshold steppers (Battery, 5h, 1w), Behavior toggles, Pre-sleep countdown selector (`0s / 15s / 30s`), Appearance selector (`System / Light / Dark`), Antigravity Hooks & `/pause` Skill status + installer, Optional Quota Probe command + `Test probe`, Quit button.

---

## 8. Testing & Verification Strategy

1. **Unit Tests (`swift test`):**
   - `BatteryParserTests`: parses discharging, charging, charged, AC power, and desktop no-battery `pmset` strings.
   - `QuotaManagerTests`: quota error pattern matching, 5h/7d reset expiry, probe JSON parsing & invalid output resilience.
   - `PolicyEngineTests`: exact boundaries (`15` vs `16` battery, `15.0` vs `14.9` 5h, `25.0` vs `24.9` weekly, AC vs battery, critical failsafe, grace countdown, checkpoint-ready early exit, manual pause).
   - `CheckpointManagerTests`: fallback checkpoint generation in git & non-git directories, `transcript.jsonl` parsing, modified-after detection, archive-on-resume behavior.
   - `HookProcessorTests`: end-to-end stdin/stdout JSON through `SessionStart` -> `PreInvocation` -> `PostToolUse` -> `Stop` under normal, low battery, low quota, and quota error exhaustion states.
   - `InstallerTests`: merges `"agent-vigil"` into empty and existing `hooks.json` without clobbering unrelated keys, creates backups, installs `/pause` skill, cleanly uninstalls.
2. **Release Build & Code Signing:** `./scripts/build-app.sh` produces signed `dist/AgentVigil.app` embedding `Helpers/agent-vigil-hook`.
3. **Visual Snapshot Audit:** `DemoSnapshots` renders 7 PNGs across Light & Dark modes (`monitor-awake`, `monitor-countdown`, `monitor-quota-sync`, `monitor-idle-setup`, `settings`), saved permanently in `/Users/vikashsingh/Documents/agent-vigil-snaps/<run-name>/` and visually inspected.
4. **Live Global Integration:** Install hooks to `/Users/vikashsingh/.gemini/config/hooks.json` and `/pause` skill to `/Users/vikashsingh/.gemini/config/skills/pause/SKILL.md` and validate JSON + CLI status.
