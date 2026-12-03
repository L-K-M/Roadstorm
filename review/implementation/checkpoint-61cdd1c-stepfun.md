# Independent checkpoint review: 61cdd1c

Date: 2026-12-03. Route: Pi, StepFun 5 Preview. Independent read-only review of the supplied candidate; I did not implement it and had no findings from the timed-out Mistral attempt.

## Candidate and scope

- Exact reviewed SHA: `61cdd1c32dd9bcdc6a64c607fd13ef8699ce420b` (`Recover profile snapshots under an exclusive lock`).
- Scoped review: integrated J10/J27/J18/J24a motion, J28/J40 recovery and lock semantics, J37 real menu/lobby authority, and J36 audio target boundary.
- Deepest inspection: `src/save/profile_lock.gd`, `src/save/snapshot_recovery.gd`, and `src/race/race_world_physics.gd`; then J37 and J36 code and regressions.
- Read specifications/evidence in `docs/TECHNICAL_DESIGN.md` lines 65-89 and 135-168, `docs/STATUS.md`, `docs/evidence/state-review-20261203.md`, `wave4-j40-recovery`, `wave3-j24-motion`, `wave4-j37`, and `wave3-j36`.
- Did not search or use the ignored shared `work/` tree. No Git mutation, branch, worktree, clone, additional model/agent, GUI, or repository source edit was made. The only repository write is this report.

## Decision

**Changes required.** One important data-loss defect is reproduced in J40 snapshot promotion. The focused save-recovery validator passes, but its generation-table cases do not check retention of invalid evidence that promotion replaces.

This is a scoped checkpoint decision, not full milestone or release approval.

## Finding: successful promotion destroys replaced invalid/older evidence

**Important. `src/save/snapshot_recovery.gd:210-211`, with `src/save/snapshot_recovery.gd:40-80`.**

`recover()` passes the current primary bytes into `publish_recovered()` as `old_text`. Publication replaces the backup with those bytes, then replaces the primary with the selected newer snapshot. When the primary is corrupt, its bytes are merely copied into the backup slot and then the next save can overwrite that slot. No quarantine/evidence path is created. The same path destroys a superseded valid backup when the primary is valid. This applies to ordinary writable success, not just conflict handling.

The evidence contract says recovery must preserve evidence and the J40 record specifically says invalid slots remain in place as evidence. Here recovery reports `ok` and `writable` while the original corrupt primary and valid older backup have both been eliminated from the active recovery set, with no retained copy under a corruption/evidence name.

### Reproducible control

I created a standalone probe outside the repository at `/tmp/roadstorm-review-61cdd1c-evidence-control.gd`, using the candidate's real `ProfileLock`, `SnapshotRecovery`, `ProfileStore`, and schema. It created:

- primary: invalid bytes `PRIMARY-CORRUPT-EVIDENCE`;
- temp: valid generation 2;
- backup: valid generation 1;
- a valid lease.

It called `recover()`, inspected primary/backup afterward, and listed retained corruption/evidence/conflict files. Command:

```sh
XDG_CACHE_HOME=/tmp/roadstorm-review-61cdd1c-engine/cache \
XDG_CONFIG_HOME=/tmp/roadstorm-review-61cdd1c-engine/config \
XDG_DATA_HOME=/tmp/roadstorm-review-61cdd1c-engine/data \
TMPDIR=/tmp/roadstorm-review-61cdd1c-engine/tmp \
HOME=/tmp/roadstorm-review-61cdd1c-engine/home \
timeout 60 /opt/homebrew/bin/godot --headless \
  --path /tmp/roadstorm-review-61cdd1c \
  --script /tmp/roadstorm-review-61cdd1c-evidence-control.gd
```

Observed output, exit 0:

```json
{"backup_replaced_with_bad_primary":true,"code":"ok","generation":2,"ok":true,"primary_replaced_with_newer":true,"retained_evidence_files":[]}
```

Verified impact: promotion succeeds and correctly selects generation 2, but destroys both pieces of pre-recovery evidence without preserving them elsewhere. This is silent evidence loss and can remove the only copy of corrupt bytes useful for diagnosis, as well as the last good generation-1 fallback. A subsequent `ProfileStore.save()` would replace the backup with generation 2's predecessor, eliminating even the temporary corrupt copy.

Required change: preserve replaced evidence at unique non-active paths before publication, and add regression assertions for those paths and bytes. At minimum, cover corrupt-primary/newer-temp/valid-backup and valid-primary/newer-temp/older-backup, including publication failure and retry. The existing `invalid_primary_older_backup` row in `tools/save_recovery_lab/recovery_checks.gd:82` checks only generation/slot/code/primary publication, so it cannot detect this defect.

## Other scoped observations

- `ProfileLock` correctly uses non-recursive atomic directory creation, fails closed on malformed/contested owners, requires an explicit `dead` verifier verdict, serializes reclaims with a guard, rechecks the moved token, and retains the original lock path for the replacement owner. I found no additional confirmed important defect in this component.
- `SnapshotRecovery` canonicalizes same-generation comparisons, refuses identity mismatches, detects conflicts below the highest generation, writes the fail-closed marker before evidence copies, and requires explicit resolution. Interrupted resolution can intentionally require operator inspection, as documented.
- `RaceWorldPhysics` uses explicit transforms, static-only masks, bounded segments, nonmutating planning, one commit per accepted segment, stale-plan checks, and discrepancy rollback. Its documented lack of continuous intermediate yaw sweeping remains a limitation, not a newly claimed regression.
- J37's lobby and model retain host-only course/transfer authority and per-slot ready/car/leave actions. It deliberately emits a validated configuration rather than starting the one-human `RaceWorld`; that is consistent with the stated J47 handoff.
- J36 remains a target calculator, not a live four-listener audio backend. Single-listener live-race integration and audible/playback quality remain outside what this candidate establishes.

## Executable verification

All executable checks used a private plain archive:

```sh
mkdir -p /tmp/roadstorm-review-61cdd1c
git archive 61cdd1c | tar -x -C /tmp/roadstorm-review-61cdd1c
```

Engine: `/opt/homebrew/bin/godot`, `4.7.2.stable.official.ed1daf0bf` (both `/opt/homebrew/bin/godot` and `godot` reported this exact version). Private project/cache/config/data/tmp/HOME paths were used. The save runner staged another private copy and supplied the pinned binary explicitly.

### Focused save-recovery validator

```sh
sh tools/save_recovery_lab/run_validation.sh \
  --project /tmp/roadstorm-review-61cdd1c \
  --godot /opt/homebrew/bin/godot \
  --job-dir /tmp/roadstorm-review-61cdd1c-private-godot \
  --log /tmp/roadstorm-review-61cdd1c-validator.log
```

Result: exit 0, **12 cases, 135 checks, 0 failed, pass=true**. Deliberate failure probe exited **3** as required; runner reported PASS. The independent evidence-retention control above still exposes the important finding.

### J24 motion regression and resource scan

```sh
cd /tmp/roadstorm-review-61cdd1c
GODOT_BIN=/opt/homebrew/bin/godot tools/race_backend_lab/run_validation.sh
```

Result: exit 0, **7 cases, 58 checks, 0 failed, pass=true**. Resource scan: **394 scripts, 16 scenes, 0 failures, 0 warnings**, PASS. The scan emitted Unicode/NUL parsing notices while reporting success; this run did not establish that those notices are harmless.

### J37 local lobby regression

```sh
cd /tmp/roadstorm-review-61cdd1c
ROADSTORM_GODOT=/opt/homebrew/bin/godot \
ROADSTORM_LOCAL_LOBBY_LOCK=/tmp/roadstorm-review-61cdd1c-lobby.lock \
  tools/local_lobby_lab/run_validation.sh
```

Result: exit 0, `LOCAL_LOBBY_RESULT checks=107 failures=0`. The evidence record describes 109 integrated checks; I report the 107 observed on this exact archive rather than treating the prior count as reproduced.

### J36 audio target regression

```sh
cd /tmp/roadstorm-review-61cdd1c
tools/audio_mix_lab/run_validation.sh \
  --project /tmp/roadstorm-review-61cdd1c \
  --godot /opt/homebrew/bin/godot \
  --log /tmp/roadstorm-review-61cdd1c-audio.log
```

Result: exit 0, **16 cases, 917 checks, 0 failed**. Deliberate failure proof reported 4 checks/3 failures and the runner reported PASS as designed.

## Limits and unverified items

- No full milestone/release approval. No physical controller, split-screen race, graphical playback, human listening, or hardware/power-loss verification.
- macOS local-filesystem behavior only. Network-filesystem locking, PID/session reuse proof, portable fsync/directory durability, and native Windows/Linux replacement behavior are unverified.
- No new broad J10/J18/J27 suite was run in this review; the exact J24 motion suite and resource scan above are the motion regression evidence. Existing evidence records were read, not independently re-executed in full.
- The evidence-loss finding is reproduced with real candidate filesystem code. A fix and its regression suite were not implemented in this read-only review.
