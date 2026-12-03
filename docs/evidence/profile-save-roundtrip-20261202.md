# Bounded profile save round-trip evidence (2026-12-02)

## Scope

This is the M5.3 bounded persistence component owned by job
`aa2a0af8-4925-4be1-8339-4cb5739e260b`. It is not full M6.4 and makes no M5/M6
acceptance claim. No scenes, menus, rewards, gameplay, or Git state were changed
by this worker.

Implementation: `src/save/profile_store.gd`.
Lab: `tools/save_lab/README.md`, `profile_save_checks.gd`,
`validate_profile_save.gd`, `run_validation.sh`.

## Environment and exact command

Host: macOS 27.0.1, arm64. Engine:
`4.7.2.stable.official.ed1daf0bf`, from
`work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`.
Final verification timestamp: 2026-12-03T03:02:17Z (hardening rerun).

```sh
tools/save_lab/run_validation.sh \
  --godot /opt/homebrew/bin/godot \
  --lock work/agents/26d0b056-2aa7-4da9-954c-d10b976d79ab/save.lock \
  --log work/agents/26d0b056-2aa7-4da9-954c-d10b976d79ab/save-validator.log
```

The runner staged a private project/cache under
`work/agents/aa2a0af8-4925-4be1-8339-4cb5739e260b/`, used the hardening job's
private Godot lock, checked the engine version, imported headlessly, and removed
the stage after running the real-file validator and deliberate-failure
validator. Each engine call has a 120-second watchdog. Live `.godot/` was not
used.

Result: exit code **0**, `PROFILE_SAVE_SUMMARY` with `"pass":true`, **8 cases,
108 checks, 0 failed**. Case counts:

| Case | Checks | Failed |
| --- | ---: | ---: |
| round_trip_and_determinism | 15 | 0 |
| invalid_profiles | 21 | 0 |
| strict_json_and_versions | 9 | 0 |
| generation_and_corrupt_primary | 5 | 0 |
| backup_recovery | 11 | 0 |
| atomic_failure_preservation | 32 | 0 |
| filesystem_errors | 7 | 0 |
| bounded_reads | 8 | 0 |

The deliberate failure printed `"pass":false` and exited **1**, as required. The
runner treats exit 0 or a missing false summary as failure.

The real filesystem cases covered two successive generations, exact previous
primary backup bytes, deterministic bytes across different paths, strict schema
and JSON failures, unsupported versions, nonfinite input, duplicate nested and
top-level members, text-size bounds, generation equality/regression, explicit
corrupt-primary refusal, valid-backup recovery without load-time rewriting,
explicit recovery replacement, invalid-primary-plus-invalid-backup diagnostics,
absent-primary recovery, and no-file behavior. Scrambled valid key order produces
the same canonical bytes with sorted keys at every depth. Integer volumes 0 and
1 are accepted and normalized to float, while booleans, strings, out-of-range
values and nonfinite numbers are refused. Real files larger than 65536 bytes
return `file_too_large` before text decoding; an oversized primary still recovers
from a valid backup and refuses unaccepted replacement, while an oversized
backup cannot satisfy recovery.

Every injected write stage (`backup_temp_write`, `backup_flush`,
`backup_close`, `backup_rename`, `primary_temp_write`, `primary_flush`,
`primary_close`, `primary_rename`) returned `write_failed`, preserved the last
valid primary byte-for-byte, and cleaned temporary files. Backup failures also
preserved the previous backup. A subsequent non-injected save and load passed.
A memory seam separately proved read/write error reporting and old-primary
preservation on a failed write.

## Schema and byte identity

Schema ID: `roadstorm.profile.v1`; serialized `schema_version`: `1`.
Canonical generation-1 fixture (one trailing newline, 222 bytes):

```json
{"display_name":"Racer One","generation":1,"profile_id":"player_one","progress":{"best_lap_ms":41234,"races_completed":4,"wins":2},"schema_version":1,"settings":{"effects_volume":0.5,"music_volume":0.75,"units":"metric"}}
```

SHA-256:
`346dcb224e46b01faa93683b81f5608672a0dd8354db9592fefab70556bd7048`.

This hash and the 222-byte length are checked with `HashingContext` against a real
primary written by the lab, and independently with `shasum -a 256`. Serialization
uses sorted JSON object keys, full float
precision, compact separators, and one newline. Generation-1 input bytes were
also compared directly with the parsed profile and with a generation-1 save at
another path.

## Verified source SHA-256

These hashes identify the final implementation/lab bytes at the successful run:

```text
4cb7cac3cb5338aaa6b5b5b042f6f4f245ae4b6f44d92154c4e32e6569dcf4eb  src/save/profile_store.gd
2fccd9f29a0180678874f856dd6fb0ea587d23a8cd1f869f672458357fb47517  tools/save_lab/profile_save_checks.gd
a9eabe693dec90978ecb555401a55d1a504209b4d4f3e705320c85029296f870  tools/save_lab/validate_profile_save.gd
a0391435c792049431598ecae32d74a3f8a8ad443d752950ff7ab91020fc6a66  tools/save_lab/run_validation.sh
```

## Limits

- Atomic replacement was exercised on this macOS host only. Windows rename
  replacement semantics were not tested.
- Flush/close checks use Godot `FileAccess`; no `fsync` or power-loss durability
  claim is made.
- The caller must enforce one writer. Concurrent writers, process crashes,
  power loss, symlink adversaries, and multi-device behavior are not covered.
- Backup recovery is valid-backup-only and explicit. No automatic load-time
  repair or hidden fallback exists.
- The fixture covers one small settings/progress record, not the M6.4 economy or
  reward acknowledgement protocol.
- No gameplay, scene/menu integration, full CI/export, or milestone acceptance
  is claimed.
