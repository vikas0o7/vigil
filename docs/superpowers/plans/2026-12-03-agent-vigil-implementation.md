# AgentVigil Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build **AgentVigil**, a native macOS menu bar app (`AgentVigil.app`), compiled Antigravity lifecycle hook binary (`agent-vigil-hook`), and `/pause` skill that keeps the Mac awake while agents work, gracefully checkpoints and sleeps when battery `<= 15%`, 5h quota `< 15%`, or 1w quota `< 25%`, and resumes from `.agents/CHECKPOINT.md`.

**Architecture:** Shared Swift library `VigilCore` powers both the compiled `agent-vigil-hook` CLI (invoked synchronously by Antigravity `hooks.json` events) and the `AgentVigil` LSUIElement menu bar app (which holds `IOPMAssertion` wake locks, polls battery/quota probe, renders a `design-taste-frontend` popover UI, and triggers cancellable `pmset sleepnow` countdowns).

**Tech Stack:** Swift 6.3 toolchain (Swift 5 language mode, macOS 15+), AppKit, SwiftUI, IOKit (`pwr_mgt` + `ps`), Foundation, XCTest. Zero third-party dependencies.

## Global Constraints

- Platform floor: macOS 15.0 (`arm64`), `swift-tools-version: 6.0`, `swiftLanguageModes: [.v5]`.
- Zero third-party Swift package dependencies.
- Never run real `pmset sleepnow` in tests, snapshots, or verification runs (`SleepExecuting` protocol + `AGENT_VIGIL_DRY_RUN_SLEEP=1`).
- Honor `AGENT_VIGIL_HOME` override for isolated storage in tests and CLI verification.
- UI follows `design-taste-frontend` rules: no violet/lavender, sharp radii (`4/6/8`), `Sheet and Biro` light + `x.ai` dark palettes, max 2 box levels, tabular mono numbers, one primary button per view, plain copy.
- Store UI snapshots permanently in `/Users/vikashsingh/Documents/agent-vigil-snaps/<run-name>/`.

---

### Task 1: Repository Scaffold & Specs Commit

**Files:**
- Create: `/Users/vikashsingh/Documents/projects/agent-vigil/Package.swift`
- Create: `/Users/vikashsingh/Documents/projects/agent-vigil/.gitignore`
- Create: `/Users/vikashsingh/Documents/projects/agent-vigil/docs/superpowers/specs/2026-12-03-agent-vigil-design.md`
- Create: `/Users/vikashsingh/Documents/projects/agent-vigil/docs/superpowers/plans/2026-12-03-agent-vigil-implementation.md`

- [x] **Step 1:** Initialize git repository and scaffold `Package.swift`, `.gitignore`, spec, and plan.
- [ ] **Step 2:** Commit initial scaffold to git.

---

### Task 2: Models & Atomic File Storage (`VigilCore`)

**Files:**
- Create: `Sources/VigilCore/Models.swift`
- Create: `Sources/VigilCore/Storage.swift`
- Create: `Sources/VigilCore/SleepExecutor.swift`

- [ ] **Step 1:** Define `VigilConfig`, `RuntimeState`, `AgentSession`, `BatteryStatus`, `QuotaState`, `QuotaSource`, `PendingSleep`, `CheckpointSummary`, `CheckpointMode`, `PauseReason`, and hook JSON payloads (`HookInput`, `HookOutput`, etc.).
- [ ] **Step 2:** Implement `VigilStorage` with `AGENT_VIGIL_HOME` override, advisory `flock` lock file, ISO-8601 date coding, and atomic JSON writes + `DistributedNotificationCenter` emitter (`com.agentvigil.stateChanged`).
- [ ] **Step 3:** Implement `SleepExecuting` protocol and `SystemSleepExecutor` respecting `AGENT_VIGIL_DRY_RUN_SLEEP=1`.

---

### Task 3: BatteryReader & Parser Tests (TDD)

**Files:**
- Create: `Tests/VigilCoreTests/BatteryParserTests.swift`
- Create: `Sources/VigilCore/BatteryReader.swift`

- [ ] **Step 1:** Write failing `BatteryParserTests` covering battery discharging (15%, 16%), AC charging, AC charged, and desktop Mac without battery.
- [ ] **Step 2:** Run `swift test --filter BatteryParserTests` and confirm failure.
- [ ] **Step 3:** Implement `BatteryReading` protocol, `BatteryReader.parsePmsetOutput(_:)`, and `SystemBatteryReader` (IOKit `IOPSCopyPowerSourcesInfo` + `pmset -g batt` fallback).
- [ ] **Step 4:** Re-run `swift test --filter BatteryParserTests` and verify PASS.
- [ ] **Step 5:** Commit `feat: add BatteryReader with IOKit and pmset parser`.

---

### Task 4: QuotaManager & Tests (TDD)

**Files:**
- Create: `Tests/VigilCoreTests/QuotaManagerTests.swift`
- Create: `Sources/VigilCore/QuotaManager.swift`

- [ ] **Step 1:** Write failing `QuotaManagerTests` covering quota error regex detection (`429`, `RESOURCE_EXHAUSTED`, `5-hour`, `weekly`), window auto-reset on expired `resetAt`, and probe JSON parsing.
- [ ] **Step 2:** Run `swift test --filter QuotaManagerTests` and confirm failure.
- [ ] **Step 3:** Implement `QuotaManager`.
- [ ] **Step 4:** Re-run `swift test --filter QuotaManagerTests` and verify PASS.
- [ ] **Step 5:** Commit `feat: add QuotaManager with error detection, reset windows, and probe runner`.

---

### Task 5: PolicyEngine & Boundary Tests (TDD)

**Files:**
- Create: `Tests/VigilCoreTests/PolicyEngineTests.swift`
- Create: `Sources/VigilCore/PolicyEngine.swift`

- [ ] **Step 1:** Write failing `PolicyEngineTests` covering every boundary (`<= 15%` battery vs `16%`, plugged-in ignore, critical `<= 10%` failsafe, `< 15%` 5h quota vs `15.0%`, `< 25%` 1w quota vs `25.0%`, manual pause, grace invocation countdown, checkpoint-ready early termination).
- [ ] **Step 2:** Run `swift test --filter PolicyEngineTests` and confirm failure.
- [ ] **Step 3:** Implement `PolicyEngine`.
- [ ] **Step 4:** Re-run `swift test --filter PolicyEngineTests` and verify PASS.
- [ ] **Step 5:** Commit `feat: add deterministic PolicyEngine with boundary tests`.

---

### Task 6: CheckpointManager & Tests (TDD)

**Files:**
- Create: `Tests/VigilCoreTests/CheckpointManagerTests.swift`
- Create: `Sources/VigilCore/CheckpointManager.swift`

- [ ] **Step 1:** Write failing `CheckpointManagerTests` covering `.agents/CHECKPOINT.md` fallback creation in a git repo + `transcript.jsonl`, non-git directory handling, modification timestamp check, and archive-on-resume.
- [ ] **Step 2:** Run `swift test --filter CheckpointManagerTests` and confirm failure.
- [ ] **Step 3:** Implement `CheckpointManager`.
- [ ] **Step 4:** Re-run `swift test --filter CheckpointManagerTests` and verify PASS.
- [ ] **Step 5:** Commit `feat: add CheckpointManager for graceful and fallback resume checkpoints`.

---

### Task 7: HookProcessor & Lifecycle Tests (TDD)

**Files:**
- Create: `Tests/VigilCoreTests/HookProcessorTests.swift`
- Create: `Sources/VigilCore/HookProcessor.swift`

- [ ] **Step 1:** Write failing `HookProcessorTests` piping `SessionStart`, `PreInvocation`, `PostToolUse`, and `Stop` JSON payloads through normal run, low-battery graceful pause -> `Stop` sleep scheduling, quota error fallback checkpointing, and next-session checkpoint injection.
- [ ] **Step 2:** Run `swift test --filter HookProcessorTests` and confirm failure.
- [ ] **Step 3:** Implement `HookProcessor`.
- [ ] **Step 4:** Re-run `swift test --filter HookProcessorTests` and verify PASS.
- [ ] **Step 5:** Commit `feat: add Antigravity HookProcessor lifecycle handler`.

---

### Task 8: Installer & Tests (TDD)

**Files:**
- Create: `Tests/VigilCoreTests/InstallerTests.swift`
- Create: `Sources/VigilCore/Installer.swift`

- [ ] **Step 1:** Write failing `InstallerTests` verifying `hooks.json` creation, non-destructive merge preserving existing hooks + backup creation, `/pause` `SKILL.md` installation, status checking, and clean uninstall.
- [ ] **Step 2:** Run `swift test --filter InstallerTests` and confirm failure.
- [ ] **Step 3:** Implement `Installer`.
- [ ] **Step 4:** Re-run `swift test --filter InstallerTests` and verify PASS.
- [ ] **Step 5:** Commit `feat: add non-destructive Antigravity hooks and /pause skill installer`.

---

### Task 9: `AgentVigilHook` CLI Binary

**Files:**
- Create: `Sources/AgentVigilHook/main.swift`

- [ ] **Step 1:** Implement `session-start`, `pre-invocation`, `post-tool-use`, `stop`, `status`, `pause`, `resume`, `set-quota`, `install`, `uninstall` subcommands.
- [ ] **Step 2:** Build and test CLI smoke commands with isolated `AGENT_VIGIL_HOME`.
- [ ] **Step 3:** Commit `feat: implement agent-vigil-hook CLI binary`.

---

### Task 10: `AgentVigil` Native macOS Menu Bar App

**Files:**
- Create: `Sources/AgentVigil/SleepAssertionManager.swift`
- Create: `Sources/AgentVigil/AppViewModel.swift`
- Create: `Sources/AgentVigil/DesignSystem.swift`
- Create: `Sources/AgentVigil/PopoverRootView.swift`
- Create: `Sources/AgentVigil/MonitorView.swift`
- Create: `Sources/AgentVigil/SettingsView.swift`
- Create: `Sources/AgentVigil/DemoSnapshots.swift`
- Create: `Sources/AgentVigil/AppDelegate.swift`
- Create: `Sources/AgentVigil/main.swift`

- [ ] **Step 1:** Implement `SleepAssertionManager` (IOKit `IOPMAssertionCreateWithName` with display vs system sleep mode + 10-minute heartbeat TTL release).
- [ ] **Step 2:** Implement `AppViewModel` bridging storage, battery/probe polling, notifications, countdown timer, and actions.
- [ ] **Step 3:** Implement `DesignSystem.swift` + SwiftUI views (`PopoverRootView`, `MonitorView`, `SettingsView`) strictly adhering to `design-taste-frontend` visual craft.
- [ ] **Step 4:** Implement `DemoSnapshots.swift` rendering 7 Light/Dark verification states to `AGENT_VIGIL_SNAPSHOT_DIR`.
- [ ] **Step 5:** Implement `AppDelegate.swift` and `main.swift` (`NSStatusItem` + `NSPopover`).
- [ ] **Step 6:** Build `AgentVigil` and commit `feat: implement AgentVigil menu bar app and design-taste-frontend UI`.

---

### Task 11: Bundle Packaging, Visual Snapshot Audit, Global Install & Verification

**Files:**
- Create: `scripts/build-app.sh`
- Create: `README.md`

- [ ] **Step 1:** Write `scripts/build-app.sh` and `README.md`.
- [ ] **Step 2:** Run `swift test` (verify 100% pass).
- [ ] **Step 3:** Run `./scripts/build-app.sh` and `codesign --verify --deep dist/AgentVigil.app`.
- [ ] **Step 4:** Run `DemoSnapshots` with `AGENT_VIGIL_DRY_RUN_SLEEP=1`, copy PNGs to `/Users/vikashsingh/Documents/agent-vigil-snaps/m1-initial/`, and inspect every image visually via `read_file`. Fix any layout/contrast/alignment issues and re-snapshot if needed.
- [ ] **Step 5:** Run end-to-end hook/CLI smoke suite with `AGENT_VIGIL_HOME` + `AGENT_VIGIL_DRY_RUN_SLEEP=1`.
- [ ] **Step 6:** Install global hooks and `/pause` skill into `/Users/vikashsingh/.gemini/config/`, verify valid JSON and live `agent-vigil-hook status`.
- [ ] **Step 7:** Commit final packaging & docs, verify clean `git status`.
