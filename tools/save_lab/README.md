# Profile save round-trip lab

Bounded M5.3 component evidence for `src/save/profile_store.gd`. This lab does
not integrate menus, scenes, profiles slots, rewards, gameplay, or M6.4
acknowledgements. It proves a real headless filesystem save/load round trip and
refusal behavior, not M5 or M6 acceptance.

Run:

```sh
tools/save_lab/run_validation.sh \
  --log work/agents/aa2a0af8-4925-4be1-8339-4cb5739e260b/validator.log
```

The runner requires the repository-pinned Godot, stages a private project and
cache under `work/agents/aa2a0af8-4925-4be1-8339-4cb5739e260b/`, bounds each
engine call (120 seconds by default), checks engine errors, and requires both a
passing summary and a nonzero deliberate-failure proof. Its default lock is
private to this job. `--godot`, `--project`, `--timeout`, `--lock`, and `--log`
are explicit overrides. `KEEP_SCRATCH=1` retains the stage; otherwise it is
removed. The validator itself writes only under the staged job scratch path.

## Store contract

`ProfileStore.save(profile, primary, backup, filesystem, accept_recovered_primary)`
and `ProfileStore.load(primary, backup, filesystem)` return a `Result` with
`ok`, `code`, actionable `message`, `profile`, and `recovered`. The caller owns
one-writer serialization. There is no default path or process-global state.

The JSON object has exactly six top-level fields:

```json
{"schema_version":1,"profile_id":"player_one","display_name":"Racer One","generation":1,"settings":{"music_volume":0.75,"effects_volume":0.5,"units":"metric"},"progress":{"races_completed":4,"wins":2,"best_lap_ms":41234}}
```

Schema identity is `roadstorm.profile.v1`; `schema_version` is `1`. IDs match
`^[a-z][a-z0-9_]{0,31}$`. Display names are 1-32 printable characters without
surrounding whitespace. Volumes are finite numbers in `0..1`; units are
`metric` or `imperial`; progress counters are nonnegative safe integers and wins
cannot exceed races. Generations are integers in `1..9007199254740991` and must
strictly increase on save. The sample above plus one newline has SHA-256
`37aa419bae67363fdf4df0a0c446111a780fb7d7151d1476cefb3978f956e5c5`
(222 bytes including the newline).

The strict decoder rejects malformed JSON, duplicate members at any depth,
nonfinite/overflowing numbers, oversized text (65536 characters), unsupported
versions, and wrong or unknown fields. Serialization is Godot
`JSON.stringify(..., sort_keys=true, full_precision=true)` plus one newline.

Saving validates first, reads the previous generation, writes and flushes a
same-directory backup temporary file, closes it, and renames it to the one
backup. It then writes, flushes, closes and renames the primary temporary file.
Every injected failure before the final rename preserves the last valid primary.
A first save has no backup. When replacing a valid primary, the backup becomes
the exact previous primary bytes. During explicit recovery of a corrupt primary,
the prior valid backup is retained.

Load prefers a valid primary. An absent or invalid primary recovers only from a
valid backup and returns `recovered=true`; it never rewrites either file. If both
are invalid, the error includes both diagnostics. Save refuses a corrupt primary
unless the caller explicitly passes `accept_recovered_primary=true` after
observing recovery. The recovered backup generation still bounds the new save.

The filesystem seam is any `RefCounted` with `read_file(path) -> Dictionary`
(`code` and `text`) and
`write_bundle(primary, backup, new_text, old_text) -> Error`. `FileSystem` is the
real implementation. The lab's injected seam delegates to that real
implementation with an explicit stage: `backup_temp_write`, `backup_flush`,
`backup_close`, `backup_rename`, `primary_temp_write`, `primary_flush`,
`primary_close`, or `primary_rename`. A separate memory seam proves read/write
error reporting. Injection is test-only and there are no retries or fallbacks.

## Limits

- Atomic rename replacement is verified on this macOS host, not Windows.
- Flush means userspace stream flush, not an `fsync`/hardware-durability claim.
- No process-crash, power-loss, concurrent-writer, symlink-adversary or
  multi-device test is performed.
- The six-field fixture is deliberately small; no economy/reward schema is
  claimed.
- The lab does not assert milestone acceptance or scene/menu integration.
