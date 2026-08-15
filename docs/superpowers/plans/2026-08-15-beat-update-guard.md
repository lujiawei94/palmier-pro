# Beat Analysis and Managed Update Guard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deduplicate beat peaks, align downbeats, and require validated installation for locally patched Palmier updates.

**Architecture:** `BeatDetector` owns peak normalization for every consumer. A small update policy blocks Sparkle replacement in marked local builds, while a shell installer verifies and atomically swaps explicitly supplied candidates.

**Tech Stack:** Swift 6.2, Swift Testing, Core ML, Sparkle 2, macOS shell tooling.

## Global Constraints

- macOS 26, arm64, Palmier Pro only.
- Preserve projects and source media; do not export or mutate timelines.
- Never install an unverified candidate or delete the previous application.
- Use `apply_patch` for source edits.

---

### Task 1: Normalize beat and downbeat output

**Files:**
- Modify: `Sources/PalmierPro/Audio/Beats/BeatDetector.swift`
- Test: `Tests/PalmierProTests/Audio/BeatDetectorTests.swift`

**Interfaces:**
- Consumes: Core ML beat and downbeat logits at 50 frames per second.
- Produces: `BeatAnalysis` where adjacent beats are at least 0.1 seconds apart and every downbeat is an exact member of `beats`.

- [ ] Add a failing test with peaks at 0.20 and 0.24 seconds and assert only the stronger 0.24-second peak survives.
- [ ] Run `swift test --filter BeatDetectorTests.closeBeatPeaksCollapseToTheStrongerCandidate` and observe the duplicate-peak failure.
- [ ] Add 100 ms score-aware peak suppression and rerun the test to green.
- [ ] Add a failing test that requires a downbeat to replace a nearby ordinary beat and remain in the beat list.
- [ ] Reconcile beat/downbeat output, bump the analysis cache version, and rerun all `BeatDetectorTests`.

### Task 2: Block unvalidated Sparkle replacement

**Files:**
- Modify: `Sources/PalmierPro/App/Updater.swift`
- Modify: `Sources/PalmierPro/Resources/Info.plist`
- Create: `Tests/PalmierProTests/App/ManagedUpdatePolicyTests.swift`

**Interfaces:**
- Consumes: `PalmierRequiresManagedUpdates` from the running bundle.
- Produces: `ManagedUpdatePolicy.requiresValidatedInstall(infoDictionary:) -> Bool` and a Sparkle delegate refusal for marked builds.

- [ ] Add tests proving missing/false flags allow normal updates and a true flag requires validated installation.
- [ ] Run the focused policy test and observe the missing-policy failure.
- [ ] Add the policy and make `Updater.shouldProceedWithUpdate` throw a user-facing error for managed builds.
- [ ] Add `PalmierBeatAnalysisVersion=v3-cpu-peak-spacing` and `PalmierRequiresManagedUpdates=true` to the local build plist.
- [ ] Run the focused policy tests.

### Task 3: Add the validated installer

**Files:**
- Create: `scripts/install-validated-local-build.sh`

**Interfaces:**
- Consumes: `scripts/install-validated-local-build.sh [--check] /absolute/path/PalmierPro.app`.
- Produces: read-only validation in `--check` mode or a staged, backed-up, verified application replacement.

- [ ] Validate an absolute `.app` path, deep code signature, `io.palmier.pro`, capability version `v3-cpu-peak-spacing`, managed-update flag, and nondecreasing numeric build.
- [ ] Run `swift test --filter BeatDetectorTests` before installation.
- [ ] Implement normal quit, unique staging and backup paths, post-copy validation, recoverable swap, relaunch, and explicit backup reporting.
- [ ] Bundle the application and run the installer in `--check` mode.

### Task 4: Document director rhythm constraints

**Files:**
- Modify: `models/beat_this/README.md`
- Modify: `skills/palmier-video-editor/references/audio-rhythm.md` in the maintained Skill repository.

**Interfaces:**
- Consumes: normalized `detect_beats` output.
- Produces: downbeat-first planning rules with ordinary beats limited to faster accents and no mechanical all-beat cutting.

- [ ] Document the 100 ms detector invariant and cache version.
- [ ] Require Director Core rhythm strategies to prefer downbeats and record the minimum visual cut interval selected for the project.
- [ ] Run the maintained Skill validator.

### Task 5: Verify, commit, merge, push, and install

**Files:**
- Verify all files changed by Tasks 1-4.

**Interfaces:**
- Consumes: completed source and Skill changes.
- Produces: pushed Palmier `main`, pushed maintained Skill `main`, installed guarded build, and a real BGM-002 MCP audit.

- [ ] Run `swift build`, `swift test --filter BeatDetectorTests`, `git diff --check`, and scan for temporary debug markers.
- [ ] Run `scripts/validate_all.sh` in the maintained Skill repository and `git diff --check` there.
- [ ] Commit source changes, merge `codex/fix-beat-cpu` into the Palmier main checkout, and push `origin main`.
- [ ] Commit and push the maintained Skill change without touching unrelated root worktree changes.
- [ ] Bundle, validate, install, and relaunch the guarded Palmier build.
- [ ] Re-detect BGM-002 through MCP and verify minimum spacing/downbeat membership without changing the timeline.

