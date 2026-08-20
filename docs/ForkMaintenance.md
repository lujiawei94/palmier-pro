# Fork maintenance

This repository is the maintained `lujiawei94/palmier-pro` fork used by the
`wood-vedio` editing workspace. Palmier's official repository remains the
upstream source; this fork owns only the runtime changes required by the local
Palmier Skill contract and the guarded local release path.

## Repository roles

| Remote | Role |
| --- | --- |
| `origin` | `https://github.com/lujiawei94/palmier-pro.git`; maintained fork and push target |
| `upstream` | `https://github.com/palmier-io/palmier-pro.git`; official source, fetch only |

Never push fork commits to `upstream`. Reconcile upstream changes on a branch,
run the complete validation set, then merge normally into the fork's `main`.
Do not force-push over either history.

## Skill compatibility contract

The consuming Skill is maintained separately at
`https://github.com/lujiawei94/palmier-video-editor.git`. A releasable App and
Skill pair must agree on these explicit capabilities:

- `numeric-keyframe-rows-v1`
- `normalized-beat-grid-v1`
- `footage-title-handoff-v1`

The release evidence records the exact App source SHA, Skill SHA, normalized
authoring capability fingerprint, executable hash, CDHash, version, build, and
rollback bundle hash. A matching tool name or visually acceptable preview is
not a substitute for this contract.

## Build and verification

Run source verification from this repository:

```bash
swift test
scripts/bundle.sh release
```

Changes to MCP schema or any capability above also require an isolated live MCP
test against the built App and the consuming Skill's `scripts/validate_all.sh`.
Beat changes require a real-media `detect_beats` check of ordering, 0.10-second
minimum spacing, and downbeat membership in the beat list.

## Installation and rollback

Fork builds use bundle identity `wood-video`, a fork-specific version/build,
and managed updates. Sparkle must not install them. Install only with:

```bash
scripts/install-validated-local-build.sh \
  --manifest /absolute/path/release-evidence.json \
  --rollback /absolute/path/PalmierPro.app \
  --rollback-sha256 <verified-bundle-sha256> \
  /absolute/path/PalmierPro.app
```

The manifest is owned by the `wood-vedio` root repository. The rollback App
must be an independently downloaded, signature- and notarization-verified
official release whose bundle hash matches the manifest. Do not treat an older
fork build or timestamped patched backup as the official rollback artifact.

After installation, recheck bundle identity, version/build, executable hash,
CDHash, live capabilities, normalized capability fingerprint, and the affected
MCP scenarios. Keep the installer-created timestamped backup until the release
has passed postflight validation.
