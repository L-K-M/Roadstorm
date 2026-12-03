# Wave 4 J40 live profile runtime evidence (2026-12-03)

## Scope and source identity

Implementation was performed in the private plain source archive
`/tmp/roadstorm-j40-runtime-20261203`, created with:

```sh
mkdir -m 700 /tmp/roadstorm-j40-runtime-20261203
git archive 89c2281 | tar -x -C /tmp/roadstorm-j40-runtime-20261203
cp /tmp/roadstorm-j40-preserve-20261203/base/src/save/snapshot_recovery.gd \
  /tmp/roadstorm-j40-runtime-20261203/src/save/snapshot_recovery.gd
cp /tmp/roadstorm-j40-preserve-20261203/base/src/save/profile_lock.gd \
  /tmp/roadstorm-j40-runtime-20261203/src/save/profile_lock.gd
```

No Git mutation, branch, worktree, clone, model call or desktop operation was
used. The shared checkout was not edited. The verified promotion overlay hash
was checked before copying and again in the archive:

`f63de63f3da7c7d7bb6790af209368679c6593a7dfd151e6f2f0f8e01173231d`

Final SHA-256 values:

| File | SHA-256 |
| --- | --- |
| `src/save/snapshot_recovery.gd` | `f63de63f3da7c7d7bb6790af209368679c6593a7dfd151e6f2f0f8e01173231d` |
| `src/save/profile_store.gd` | `96fbd3e3eb214a76f4e9417062e7f6fe000fec6a7702c857726e3bd8ced052db` |
| `src/save/profile_lock.gd` | `2072aef8f2905bb973b64eb5dc35b21b876f6b2eea35ea1c5825e53809b64233` |
| `src/save/profile_schema_v2.gd` | `404c5f4077f699396434ae0b0905d00025ff736675c3a7f51a33757c68895b67` |
| `src/save/profile_session.gd` | `861ed8eb5026a81e746931145678b66baf74c1c3de3113824b8311012cb9cc8b` |
| `src/boot/main_menu.gd` | `29b0519cebbb9a57470053c9011a97f43113bf201d63036d6e56ea36db94ea05` |
| `tools/menu_save_lab/README.md` | `6570b303c84d01b6567a4d9446feeaede6416ac550a73d148f89e15349691f40` |
| `tools/menu_save_lab/menu_profile_checks.gd` | `550107c469d86726841bcc9310a84ee71ae7c1d0e62e14b8aab2e39c47a35ecb` |
| `tools/menu_save_lab/profile_runtime_checks.gd` | `dfec049dd3d96cef33ade3db5afb4f76d3987bfacd2de0880e51188df5cacd37` |
| `tools/menu_save_lab/run_validation.sh` | `43c880dfa855bc5d0491f380f8c3dc3bd98a1ea9722e118cde9434f81b629db4` |

`ProfileStore`, `ProfileLock` and `SnapshotRecovery` were left byte-identical to
the preserved verified sources. The owned files are the new session service,
menu integration, focused `tools/menu_save_lab/**` tests/docs and this evidence
file.

## Runtime behavior

`ProfileSession` is the single application-owned lifecycle API. Each load,
save, quarantine and conflict-resolution operation acquires a fresh atomic
per-profile `ProfileLock` lease, invokes `SnapshotRecovery` with the same
primary/backup paths and expected profile identity, performs any publication,
and releases the lease before returning. A failed release is reported and is
not treated as success.

Recovery selects the highest valid generation and prefers an identical primary,
then temp, then backup. A complete newer temp is promoted before menu
progression is published or an optimistic save is attempted. Displaced valid or
invalid primary/backup bytes are preserved by the verified recovery component.
Partial or invalid temps remain evidence and are not consumed.

The loaded generation and canonical profile text form an optimistic baseline.
A newer generation returns `stale_writer`; changed bytes at the same generation
return `conflict`; live, unknown or unverified lock owners return `contested`.
These states disable saves and publish no valid progression snapshot. The menu
offers `Reload latest` for stale writers and a generation/slot choice plus
`Use selected snapshot` for typed same-generation conflicts. Selection calls
the existing `SnapshotRecovery.resolve_conflict`; it never merges or repairs
progression. Lobby and Practice/Join refuse while read-only.

The existing defaults, generation increments, v1-to-v2 migration, legacy atomic
write failure result and explicit two-press corrupt-no-backup quarantine flow
remain. When corrupt-primary recovery finds an older backup than the loaded
baseline, the menu refuses generation regression and requires explicit reload.
Startup recovery itself can promote the backup and preserve the corrupt primary.

## Verification

Engine for every run:
`4.7.2.stable.official.ed1daf0bf` from `/opt/homebrew/bin/godot`.
All runs were on macOS, headless, using private source stages, import caches,
HOME/XDG/TMP directories and real filesystem profile data.

### Focused runtime and menu lab

```sh
cd /tmp/roadstorm-j40-runtime-20261203
tools/menu_save_lab/run_validation.sh \
  --project "$PWD" \
  --godot /opt/homebrew/bin/godot \
  --lock "$PWD/private/menu.lock" \
  --log "$PWD/private/menu-validation.log"
```

Result: exit 0, `PASS`.

```text
J40_RUNTIME_SUMMARY {"checks":55,"failed":0,"failures":[],"pass":true}
MENU_PROFILE_SUMMARY {"checks":44,"checks_failed":0,"failures":[],"pass":true}
[menu-save-lab] J40 deliberate failure rc=1 (nonzero expected)
[menu-save-lab] deliberate failure rc=1 (nonzero expected)
[menu-save-lab] PASS
```

The 55 runtime checks cover fresh service load/save/reload and zero-progression
defaults; v1 migration and v2 publication; complete newer temp selection;
byte-preserved invalid primary and backup; canonical promotion and subsequent
backup; two interleaved sessions; stale generation refusal; same-generation
payload change refusal; live lock contention; a real second Godot process;
normal process lease release; observed-PID/token death and reclamation;
same-generation read-only conflict and invalid slot refusal; explicit service
selection; actual menu conflict controls and blocked save/lobby/Practice; and
explicit corrupt quarantine plus legacy `primary_flush` failure injection.
Both deliberate-failure controls exited 1 as required.

The 44 menu checks cover actual scene defaults/layout, first save, zero credits
and starter-only unlocks, settings reload, invalid names, injected atomic write
failure and retry generation, corrupt-primary recovery/promotion, stale
generation refusal with explicit reload controls, and the existing explicit
quarantine/new-profile flow with exact corrupt-byte retention.

### Menu, Practice and lobby regressions

```sh
cd /tmp/roadstorm-j40-runtime-20261203
tools/practice_flow_lab/run_practice_flow_lab.sh \
  --project "$PWD" --godot /opt/homebrew/bin/godot \
  --lock "$PWD/private/regression.lock" \
  --log "$PWD/private/practice-validation.log"
```

Result: exit 0, `PASS`; 53 checks, two boot/menu/Practice cycles, deliberate
failure and root-HUD mutation control detected.

```sh
cd /tmp/roadstorm-j40-runtime-20261203
tools/local_lobby_lab/run_validation.sh \
  --project "$PWD" --godot /opt/homebrew/bin/godot \
  --lock "$PWD/private/regression.lock" \
  > private/lobby-validation.log 2>&1
```

Result: exit 0; `LOCAL_LOBBY_RESULT checks=107 failures=0`.

```sh
cd /tmp/roadstorm-j40-runtime-20261203
tools/ui_flow_lab/run.sh \
  --project "$PWD" --godot /opt/homebrew/bin/godot \
  --lock "$PWD/private/regression.lock" \
  --log "$PWD/private/ui-flow-validation.log"
```

Result: exit 0, `PASS`; 118 checks, deliberate failure control detected.

## Limitations and scope gaps

- macOS only. Windows/Linux atomic directory and rename behavior was not run.
- No power-loss, crash-consistency or filesystem-fsync durability claim.
- Headless layout and navigation are not physical display, rendered-GUI,
  readability, gamepad or audio-quality approval.
- Process death reclamation was tested only after observing the exact
  test-owned owner PID/token, terminating it and observing exit. PID reuse was
  not tested. Production still requires a trusted verifier and remains
  fail-closed for unknown/reused/invalid owners.
- Conflict selection UI was implemented because the actual menu is feasible.
  There is no separate non-UI conflict-selection command in this scope.
- No full CI, export/package launch, release or reward-transaction validation
  was performed. No gameplay or release-readiness claim follows from these
  checks.
- This is a private-archive result. No PR, CI or coordinator integration was
  performed because the task prohibited Git mutations and out-of-scope edits.

## Coordinator integration

The profile menu now uses the final conflict-retry implementation. A crash
after explicit publication and before marker removal reopened the actual menu
with the originally selected snapshot as its only retry option. Writes stayed
disabled until the retry cleared the marker. The legacy refusal code for a
slot outside an open conflict remains available.

The initial runtime candidate erased the malformed temp when saving over a
valid primary. It also refused a fresh start when the incomplete temp was the
only file. The regression reproduced three failures. The final session moves
incomplete temp bytes to an unused evidence path under the same lease before
publication. A temp-only crash can now recover through explicit new-profile
creation. The tests use invalid UTF-8 and check the saved bytes exactly.

On the combined candidate, pinned Godot passed 68 runtime and 44 menu checks.
Both failure controls exited 1 as required. The runtime checks include two
real local processes contending for the same profile lease. Automatic
stale-lock reclamation still requires verified process/session evidence.
