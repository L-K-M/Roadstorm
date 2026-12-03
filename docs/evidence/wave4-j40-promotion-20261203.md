# J40 promotion evidence-preservation repair

Date: 2026-12-03. Worker route: Pi, StepFun 5 Preview
(`stepfun/step-5-preview`), as requested by the job.

## Scope and candidate

Repaired the finding in
`review/implementation/checkpoint-61cdd1c-stepfun.md`, section **Finding**, on
exact base `89c2281586927ea85b4b35515fa12279028adddb`.

The implementation and executable checks used private plain archives under
`/tmp/roadstorm-j40-preserve-20261203/`. They were not clones or worktrees. The
shared checkout was not imported, committed, staged, pushed or otherwise
mutated through Git. Existing unrelated untracked work was left untouched.

Owned delivery paths only:

- `src/save/snapshot_recovery.gd`
- `tools/save_recovery_lab/recovery_checks.gd`
- `docs/evidence/wave4-j40-promotion-20261203.md`

No `ProfileStore`, menu, resolver, engine pin, claim limit or other production
file changed. No subagent, additional model call or desktop operation was used.

## Defect and repair

Previously, promoting a newer temp passed the current primary text to
`publish_recovered()` as the replacement backup. With corrupt primary bytes,
this put corrupt bytes into the active backup and destroyed the existing valid
backup. With a valid primary, it could replace a newer valid backup with an
older primary. Neither displaced slot had a retained evidence copy.

Promotion now follows this order:

1. Complete the existing bounded slot scan, identity check and conflict checks.
2. Before publication, preserve every present primary and backup at a unique
   non-active `.recovery-<raw-sha256-prefix>` path. Preservation reads and writes
   raw bytes, including invalid UTF-8 and NUL bytes, within the existing
   65,536-byte store bound. It does not decode or canonicalize retained evidence.
3. Write each evidence copy to `<destination>.tmp`, flush and close it, then
   rename it to the final evidence path. A matching final file is reused. A
   complete matching pending temp can finish an interrupted rename on retry.
   Different final files and partial temps are left untouched; the operation
   chooses the next bounded unique suffix instead.
4. Publish the selected newer snapshot using the same existing backup-then-primary
   replacement protocol. The active backup is the newest valid usable generation
   older than the selected snapshot, considering both prior primary and prior
   backup. It is never filled with invalid primary bytes.
5. Recheck the live lease before reporting the selection writable.

Thus corrupt primary plus valid backup plus newer temp leaves the valid prior
backup active and quarantines the corrupt primary byte-exactly. Valid older
primary plus newer valid backup plus newest temp keeps the newer prior backup
active. Both displaced generations still have retained copies. When the selected
slot is itself the backup, the valid primary is the prior backup candidate.

Absent slots need no copy. An unreadable or oversized displaced slot produces
`quarantine_failed` before publication rather than risking its loss. Existing
identity-mismatch and conflict refusals still return before promotion. Bounded
valid slots continue through the existing strict parser, schema and checksum
rules. The 1,024-candidate evidence-name bound fails closed if exhausted.

## Retry and observation contract

- Preservation failure returns `ok=false`, `code="quarantine_failed"` and leaves
  all active slots unchanged. `quarantined_paths` contains evidence completed
  earlier in the same call, if any.
- Publication failure returns `ok=false`, `code="promotion_failed"` and
  `promoted=false`. Active slots may include an already-replaced backup, but all
  displaced evidence was preserved first. The selected source temp is not
  consumed.
- Success returns `ok=true`, `code="ok"`, `promoted=true` for temp/backup
  selection, the exact selected generation/profile, and `quarantined_paths` for
  the evidence preserved by that call.
- `slots` remains the deterministic pre-operation primary/temp/backup observation.
  A no-op retry after completed promotion reports the primary selection and does
  not claim to have created new evidence.
- The existing `quarantine_temp_write`, `quarantine_rename` and `primary_rename`
  failure stages exercise preservation interruption, pending-evidence retry and
  publication retry on the real filesystem.

Flush, close and same-directory rename are not a portable fsync or power-loss
guarantee. This repair provides a safe retry sequence for the tested process and
injected-failure model, not proof of hardware crash atomicity.

## Reproduction and actual checks

Base archive command:

```sh
mkdir -p /tmp/roadstorm-j40-preserve-20261203/base
git archive 89c2281586927ea85b4b35515fa12279028adddb \
  | tar -x -C /tmp/roadstorm-j40-preserve-20261203/base
```

The unchanged base validator first passed **12 cases, 135 checks, 0 failed**;
its deliberate failure probe exited 3. This confirms the existing suite did not
cover the reviewed loss.

The final regression checks were then copied alone onto a fresh exact-base
archive at `/tmp/roadstorm-j40-preserve-20261203/red-final`. Red command:

```sh
sh tools/save_recovery_lab/run_validation.sh \
  --project /tmp/roadstorm-j40-preserve-20261203/red-final \
  --godot /opt/homebrew/bin/godot \
  --job-dir /tmp/roadstorm-j40-preserve-20261203/godot-red-final \
  --log /tmp/roadstorm-j40-preserve-20261203/red-final.log
```

Observed red result: exit 1, **14 cases, 174 checks, 24 failed**, with failures
in `generation_table`, `promotion_preserves_displaced_evidence` and
`promotion_preservation_failures`. The runner skipped its deliberate proof after
validator failure, as designed.

For green, only the two owned implementation/test files were copied onto the
private base archive. Final command:

```sh
sh tools/save_recovery_lab/run_validation.sh \
  --project /tmp/roadstorm-j40-preserve-20261203/base \
  --godot /opt/homebrew/bin/godot \
  --job-dir /tmp/roadstorm-j40-preserve-20261203/godot-final3 \
  --log /tmp/roadstorm-j40-preserve-20261203/final3.log
```

Observed green result: exit 0, **14 cases, 174 checks, 0 failed, pass=true**.
The deliberate `failure_probe.gd` exited **3**, and the runner reported PASS.
The engine was exactly `4.7.2.stable.official.ed1daf0bf`. The runner used a
fresh private stage and private XDG cache/config/data/tmp paths.

The final log contains two expected `Unicode parsing error` notices from the
intentional invalid UTF-8/NUL evidence fixture while `ProfileStore` decodes it.
There are no `ERROR`, `SCRIPT ERROR`, `FATAL` or `USER ERROR` lines. The raw-byte
retention assertion independently compares the retained `PackedByteArray`.

New and strengthened coverage includes:

- Raw non-UTF-8/NUL corrupt primary, newer temp and valid backup.
- Corrupt primary plus newer temp plus valid backup, including exact active
  backup retention and byte-exact quarantine of both displaced slots.
- Valid older primary plus newer temp plus older backup.
- Newer temp with a prior backup newer than the primary, proving the active
  backup does not regress.
- Completed promotion retry under the same live lease.
- `primary_rename` failure followed by successful promotion retry.
- `quarantine_temp_write` and `quarantine_rename` failures, exact result codes,
- unchanged active slots, complete pending bytes and successful retry.
- Oversized displaced primary and unreadable displaced backup refusals.
- Pre-existing different evidence and partial pending evidence left untouched
  while a new unique evidence path is created.
- Existing generation ties, bounded/invalid slots, identity mismatch, conflict
  marker/read-only behavior, explicit resolution and lease checks.

`git diff --check` passed. No debug output remains in the owned files.

## Hashes

SHA-256 of the delivered source files:

```text
f63de63f3da7c7d7bb6790af209368679c6593a7dfd151e6f2f0f8e01173231d  src/save/snapshot_recovery.gd
74193da4de99830a3e7e26f49221822ae8cc9be1e700ce04878931f810a7cb3c  tools/save_recovery_lab/recovery_checks.gd
```

SHA-256 of the private red/green validator logs:

```text
95167b73ab98428aa11c0eb05c15c4f87dd3a18163ed7903f45e5102370f5291  /tmp/roadstorm-j40-preserve-20261203/red-final.log
b9361f68a23f4973dd3202e25e00c8f7abfe67a08611e20cfb576998b6c6776b  /tmp/roadstorm-j40-preserve-20261203/final3.log
```

## Remaining constraints

- This is a focused J40 component repair, not full M6.4/J40 acceptance.
- No native power-loss, directory-fsync, Windows/Linux replacement or network
  filesystem test was performed. Those durability and platform claims remain open.
- The unreadable case uses the existing real-filesystem seam to return
  `read_failed`; it is not a claim that every OS permission/error mode was exercised.
- No `ProfileStore` integration, menu recovery UI or resolver behavior was changed
  or verified. The caller must still hold the same live lease through recovery,
  promotion and subsequent writes.
- Per the explicit job instruction, no Git mutation, commit, PR or review round
  was performed. The changes remain uncommitted in the shared checkout for the
  coordinator to inspect and integrate.

The coordinator reproduced all 174 checks and the deliberate exit-3 control
on the exact overlay before integrating it. The StepFun checkpoint finding
covers candidate `61cdd1c`. The other checkpoint review and the runtime
profile-service integration remain open.
