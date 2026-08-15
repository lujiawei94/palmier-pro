# Beat Analysis and Managed Update Guard Design

## Goal

Keep Palmier beat detection usable for editing and prevent an unverified official update from silently replacing the local fix.

## Beat analysis

`BeatDetector` remains the single source of truth for UI, cache, and MCP beat data. Peak picking applies a 100 ms minimum interval and keeps the stronger local maximum. Downbeats replace ordinary beats inside the same interval so every returned downbeat is also an exact beat. The cache version changes whenever this contract changes.

Director planning treats downbeats as the default cut anchors. Ordinary beats are only eligible for intentionally faster accents after enforcing the same minimum interval; the planner must not turn every detected beat into a cut.

## Managed updates

Patched builds carry `PalmierBeatAnalysisVersion=v3-cpu-peak-spacing` and `PalmierRequiresManagedUpdates=true` in `Info.plist`. When the managed flag is present, Sparkle may check for updates but must refuse to download or install them directly.

`scripts/install-validated-local-build.sh` is the installation boundary. It accepts a built `.app`, verifies its signature, bundle identity, capability marker, and build number, runs the focused beat regression suite, then stages the candidate in `/Applications`. It quits Palmier normally, moves the current app to a timestamped backup, installs the staged candidate, verifies it again, and launches it. A failed replacement restores the backup.

Official source updates are integrated in source first. If upstream contains the fix, the local patch can shrink to the capability marker and guard. Otherwise the beat commit is rebased or cherry-picked onto the new upstream revision. Direct Finder replacement remains outside Palmier's control and is explicitly unsupported by this guard.

## Verification

- Focused tests cover CPU inference, cache invalidation, minimum peak spacing, and downbeat alignment.
- `swift build`, focused tests, and the full relevant suite pass before bundling.
- A bundled candidate passes the installer check-only mode.
- BGM-002 is re-detected through Palmier MCP after installation; results must have no beat intervals below 100 ms and every downbeat must appear in beats.

