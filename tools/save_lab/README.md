# Profile save round-trip lab

Pinned-Godot real-file and injected-failure evidence for the J28 profile v2
store. It does not implement J40's multi-snapshot recovery/locking or J45's
reward transactions.

Run from the private archive/overlay stage:

```sh
tools/save_lab/run_validation.sh --project work/agents/continuation-20261203/j28/private/stage --lock work/agents/continuation-20261203/j28/private/save.lock --log work/agents/continuation-20261203/j28/private/save-validation.log
```

The runner copies source, scenes, assets and `content/progression` into a
private stage and isolated HOME/XDG directories, checks the pinned engine,
imports there, runs the validator, and requires a nonzero deliberate-failure
proof. It never uses the shared checkout's `.godot/` cache.

## Preserved API

`ProfileStore.load(primary, backup, filesystem)` and
`ProfileStore.save(profile, primary, backup, filesystem, accept_recovered_primary)`
keep their signatures. `Result` keeps `ok`, `code`, `message`, `profile` and
`recovered`, and adds `migrated` and `quarantined_paths`. Existing callers that
build six-field v1 fixtures can still call `serialize_profile()`; output is v2.
Direct `validate_profile()` and `parse_profile()` accept valid v1 and report
`migrated=true` after deterministic conversion. There is no silent fallback.

`FileSystem` keeps `read_file()` and `write_bundle()`. The new
`create_new_profile_after_quarantine(profile, primary, backup, filesystem)` is
an explicit last-resort operation. It rechecks that load returned
`RECOVERY_FAILED`, refuses any valid backup, renames corrupt bytes to
`<path>.corrupt-<digest>` without deleting them, publishes generation 1, and
rolls completed renames back if publication fails. Repeating it after success
refuses without touching the new profile.

## v2 contract

Writes use `roadstorm.profile.v2` / `schema_version: 2`, with exactly 17 fields:
the six historical fields plus credits, unlocked cars, upgrades, cups, records,
ghost index, applied transaction IDs, next event sequence, control presets,
slot preferences and checksum. Existing profile IDs, display names, generation,
settings and aggregate progress survive v1 migration unchanged. Migration adds
zero credits, only the three starter cars, stock 0/0/0 loadouts, no cups/records/
ghosts/applied IDs, next sequence 1, no control overrides and default slots.
It never invents purchases.

The checksum is SHA-256 of canonical UTF-8 JSON with `checksum` removed,
`JSON.stringify(..., "", true, true)` key sorting/full precision, and one
newline. Parsing and direct validation reject stale or modified checksums.
Serialization seals caller-mutated candidates. Strict duplicate-member,
nonfinite-number and 1,048,576-byte bounds remain active.

Bounds: credits/counters use nonnegative safe integers; at most 12 catalog cars;
three starter cars are mandatory; nonstarters require an earned completed cup;
every unlocked car has purchased/equipped Engine/Tires/Chassis levels 0..2 with
equipped <= purchased and paint index 0..3; at most four catalog cups with
prerequisite-consistent completion, six completed event IDs, eight roster rows
and points; at most 320 records and 32 ghosts; at most 128 ordered unique
`event-NNNNNNNNNNNN` recent applied IDs below `next_event_sequence`; at most eight
fingerprint-keyed BindingPreset-compatible presets with four codes per action;
exactly four J20 SlotSettings-shaped preferences.

The canonical fixture in `profile()` is 1,512 bytes with SHA-256
`5c0b2bc0fe564663138696ea9707d9e77367000a37134a116afd95b9fc15ae14`.
The maximally populated bounded fixture is 279,676 bytes with SHA-256
`add9cc3f023bfdbd1c335ec96f00cff1e28354dccba2c03e8635a1e721f9eead`,
below the 1 MiB bound. The validator saves and reloads it through the real
filesystem with all 320 records and 32 ghosts intact, and refuses a 321st
record. The record cap covers 216 Arcade Rush and 72 Time Attack stock
bindings plus 32 revision/headroom slots without eviction. A full 128-receipt
window does not block new accepted events: only its oldest actual receipt is
pruned. Pruned IDs fail closed as stale; no historical receipts are invented.
The validator asserts the fixture properties and prints its exact bytes/digest.

## Failure coverage

The lab covers v1 determinism, checksum corruption at top level and nested
settings, inconsistent progression, all historical atomic write stages,
corrupt primary with valid backup, corrupt-no-backup refusal, exact-byte
quarantine of one or both corrupt files, valid-backup/valid-primary refusal,
idempotent fallback refusal, ordinary save after quarantine, and restoration of
corrupt bytes after injected quarantine-publication failure.

Limits: same-directory rename replacement is verified on macOS only. Flush is
not fsync or power-loss durability. No cross-process lock, concurrent writer,
symlink adversary, Windows/Linux replace test, or full M6.4 acceptance is
claimed. J40 owns generation selection/conflict handling and per-profile locks;
J45 owns pre-GO event allocation, pending results, archival of transaction
history and atomic progression mutation. This bounded receipt window is not
archival history; an ID outside it is deliberately not replayable.
