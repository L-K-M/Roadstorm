# J40 bounded snapshot recovery and profile lease

Date: 2026-12-03. Model/provider: StepFun 5 Preview through Pi, as requested by the job.

## Scope and revision

Implemented in a plain `git archive` of candidate
`2fa976b6aecd91d7f7f872b7d0d70d48eea49e7a`, with a private overlay. No branch,
clone, staging, commit or push was created. The shared checkout was not edited.

Owned delivery paths:

- `src/save/snapshot_recovery.gd`
- `src/save/profile_lock.gd`
- `tools/save_recovery_lab/`
- `docs/evidence/wave4-j40-recovery-20261203.md`

`ProfileStore`, menus and all other production files remain unchanged. This is a
callable component slice, not integrated startup/write behavior and not full
M6.4/J40 acceptance.

## Recovery contract

`SnapshotRecovery.recover(primary_path, expected_profile_id, lease, backup_path,
filesystem, injected_failure_stage)` reads `primary_path`, `primary_path + ".tmp"`
and the backup (default `primary_path + ".bak"`). Every readable slot goes through
`ProfileStore.FileSystem.read_file` and `ProfileStore.parse_profile`, preserving
the 65,536-byte bound, strict JSON parsing, schema validation and checksum rules.
Absent, invalid, unsupported, corrupt and oversized slots remain in place as
evidence. A valid slot with another profile ID produces `identity_mismatch`; no
snapshot is adopted.

Valid same-identity snapshots are grouped by generation. Payload identity uses
the canonical `ProfileStore.serialize_profile` bytes, so formatting differences
do not create conflicts. The highest generation wins. Identical payloads at that
generation prefer primary, then temp, then backup. A selected temp or backup is
published by copying it to a same-directory `primary.publish.tmp`, moving the
previous primary to `backup.publish.tmp` and renaming that to backup first, then
renaming the primary temp. The selected source is not consumed. Publication
reparses the copied bytes and requires their canonical payload to equal the
selected payload. Failure leaves the original slots available for retry.

Any conflicting valid generation makes the result read-only, including a lower
conflict below a higher valid generation. The selected read-only profile is the
highest nonconflicting generation, or no usable profile if none exists. Credits,
unlocks and transaction state are never merged, repaired or silently selected
from conflicting candidates.

Before returning read-only state, recovery writes
`primary_path + ".recovery-conflict.json"` with status `open`, profile identity,
conflict generations and per-slot canonical SHA-256 values. It then preserves
canonical copies at unique `.conflict-<digest>` evidence paths. Existing matching
evidence is reused. The marker is created before copies and is never implicitly
cleared or truncated on rerun. A missing, malformed, changed or unresolved marker
fails closed. Interruption during copying therefore cannot expose a conflicting
winner or clear read-only state.

`resolve_conflict(primary_path, expected_profile_id, generation, selected_slot,
lease, backup_path, filesystem)` is the only selection API. It requires the open
marker, exact generation, exact retained slot digests and a matching live lease.
It moves nonselected conflicting slots to unique evidence paths, publishes the
explicitly selected temp/backup when needed, and removes the marker last. A
wrong generation, changed evidence or lost lease refuses resolution. If a crash
occurs after some evidence moves but before marker removal, the marker remains
and the operation fails closed; an operator must inspect the retained evidence
rather than retrying blindly.

## Lease contract and later integration

`ProfileLock.acquire(primary_path, profile_id, session_id, verifier, pid_override)`
atomically creates `primary_path + ".lock"` with non-recursive
`DirAccess.make_dir`. It records version, random owner token, profile ID, session
ID and PID in `owner.json`. Recursive directory creation is deliberately not
used because it succeeds for an existing directory. A contested, malformed,
oversized, duplicate-key or wrong-identity record refuses the lease. Unknown,
reused, invalid and unverified owners keep their locks.

The optional verifier receives the owner record and returns `alive`, `dead`,
`unknown`, `reused` or `invalid`. Only `dead` permits reclamation. There is no
built-in platform death proof. The deterministic tests inject verdicts and also
exercise a real bounded `/bin/sh -c "sleep 3"` process with
`OS.is_process_running`; this is not a claim of portable native process/session
death detection.

Stale reclamation renames the lock to a unique tombstone, rechecks the moved
owner token and identity, creates the replacement lease, and only then removes
the verified stale record. If the moved token differs, the replacement is
restored when possible and reclamation refuses. Tests inject both an owner
release and a replacement acquisition between verification and rename.

Later `ProfileStore` callers must hold the same lease across detection,
promotion, profile mutation and `ProfileStore.save`, check `lease.is_valid()`
before writing, and release it in a `finally`-style path. A contested lease means
read-only/unavailable, never a fallback writer. `ProfileStore.save` currently
has no lease parameter; adding that integration is intentionally outside this
slice. Its existing `primary.tmp` writer must not run while recovery owns the
lease unless the coordinator adapts that API.

## Verification

Command run from the private archive:

```sh
tools/save_recovery_lab/run_validation.sh \
  --project /tmp/roadstorm-j40-recovery-501/base \
  --godot /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --job-dir /tmp/roadstorm-j40-recovery-501/godot-cache \
  --log /tmp/roadstorm-j40-recovery-501/validator.log
```

Pinned engine: `4.7.2.stable.official.ed1daf0bf`. The runner copies the project
into a fresh private stage and uses private HOME/XDG cache/config/data paths. No
GUI or shared `.godot` cache was used.

Final observed result: **12 cases, 131 checks, 0 failed, pass=true**. The
deliberate `failure_probe.gd` exited **3**, and the runner reported PASS. The
validator log contained no `SCRIPT ERROR` or engine `ERROR` lines.

Coverage includes:

- Eight exact generation/result table rows: primary newest, complete newer temp,
  newer backup, all-identical primary tie, temp/backup tie, invalid primary,
  absent primary and only valid backup.
- Exact selected generation, slot, promotion flag, result code and published
  canonical primary bytes.
- Invalid JSON, checksum-invalid identity evidence, malformed/oversized slots,
  absent slots, and byte-for-byte retention of invalid evidence.
- Two- and three-way same-generation conflicts, conflict with no older state,
  lower conflict below a newer state, rerun read-only persistence, bounded
  evidence reuse, wrong-generation refusal, and explicit primary/temp/backup
  selection without merging credits or unlocks.
- Missing/released/wrong-path leases, lock contention, cross-identity refusal,
  double release, malformed/oversized/duplicate owner records, non-directory lock
  paths, all conservative verifier verdicts, verified stale reclaim, a real
  bounded child process, and injected release/replacement races.
- Deliberate `primary_rename` publication failure with exact slot preservation,
  private-temp cleanup and successful retry.

## Native atomicity and durability gaps

- Godot `FileAccess.flush`, close and same-directory rename are exercised on
  macOS only. They are not proof of power-loss durability, directory-entry
  durability or crash atomicity on macOS, Windows or Linux.
- Publication has multiple filesystem operations. A crash can leave a newly
  replaced backup with the old primary, or a completed primary with an old temp.
  Startup generation selection is designed to recover those states, but actual
  power-loss testing and target-platform replacement verification remain open.
- Conflict-marker and evidence writes are flush/close operations without a
  portable fsync/directory-fsync protocol. The fail-closed marker ordering
  handles process interruption in the tested model, not every hardware failure.
- The per-profile directory lock is atomic on the tested local filesystem. Its
  network-filesystem semantics, clock/PID reuse handling and native session-death
  proof are not established. The injected verifier is an explicit trust boundary.
- Lock stale-reclaim races are tested at the verifier callback boundary. No claim
  is made that an arbitrary noncooperating process cannot modify files directly.
- No reward acknowledgement, event allocation, journal transaction, menu recovery
  screen, export flow, migration integration or whole M6.4 acceptance is claimed.

## Coordinator integration

The coordinator reproduced a double-writer window on the worker candidate.
Reclaiming acquired a nested lock path and left the original primary path
available to a third writer. The replacement now takes the original lock
and records the new process and session. A separate atomic directory
serializes stale reclaims, and the old owner token is rechecked before the
rename. A contender refuses an existing reclaim guard. If the reclaiming
process itself is interrupted, recovery of that guard needs verified
operator intervention.

On the `fdaf315` overlay, the isolated filesystem suite passed 135 checks
across 12 cases. The negative proof returned 3. The independent red/green
probe reproduced and then rejected the third writer. The resource scan
compiled 394 scripts and 16 scenes with zero warnings. Integrated hashes
for the corrected paths follow.

```text
2072aef8f2905bb973b64eb5dc35b21b876f6b2eea35ea1c5825e53809b64233  src/save/profile_lock.gd
63f2f9ecc4bbac062dfbee7edd31ed1c5aff1f17debac9029306d4111a00bad3  src/save/snapshot_recovery.gd
f181f3934de2fa8cd0dc77a2cc4d095340e2356a120827a46b379c39d30364a1  tools/save_recovery_lab/recovery_checks.gd
097ba72ed9f5bdd0c68ee2f8df22c7e9aa01205280ca06e01f9327b6782902fb  tools/save_recovery_lab/run_validation.sh
```
