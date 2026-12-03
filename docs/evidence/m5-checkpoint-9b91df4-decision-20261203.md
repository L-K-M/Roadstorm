# M5 checkpoint decision: 9b91df4

The M5/M3 checkpoint opened on `9b91df413332556f558e31564b31e1b3b0d060c5`
against base `f90c7f86b117cd50af199b987f052217a2a65388`.

## Independent reviews

- DeepSeek V4.1 Flash through `opencode/deepseek-v4.1-flash-free` returned
  **pass**: [`m5-checkpoint-9b91df4-deepseek-eb250f44`](../../review/implementation/m5-checkpoint-9b91df4-deepseek-eb250f44.md).
- Seaglass Alpha through `opencode/seaglass-alpha-free` returned **pass**:
  [`m5-checkpoint-9b91df4-seaglass-8e797bee`](../../review/implementation/m5-checkpoint-9b91df4-seaglass-8e797bee.md).
  The report declined to state its own model identity; the actual invocation
  route is recorded here and in the coordinator job log.

Both reviewers ran the focused labs from independent archives of the exact
candidate. Neither review is gameplay, hardware, audible or release approval.

## Dispositions

- Music `bits_per_sample` metadata now reports 16, the nested manifest and
  registry hashes are refreshed, and the isolated Godot import/loop result is
  acknowledged without claiming listening or in-game mix approval.
- The car generator now preserves its passing 369-check technical-review status
  during regeneration.
- Populated-registry tests now validate the real checkout, stage referenced
  files for guard controls and retain explicit empty-registry coverage. The
  local suite passes 212 tests with 14 expected Windows-only skips.
- Registry-hashed JSON, OBJ and MTL files use explicit `eol=lf` attributes so
  Windows checkouts preserve the recorded bytes.
- `ProfileStore` now serializes sorted canonical JSON, normalizes numeric
  volumes, rejects oversized files before decoding and avoids overstating
  durability. The save lab passes 8 cases/108 checks and the menu lab 34 checks.

## Open release gate

All registry entries remain `release_inclusion: false` and `review.status:
pending`. Export packaging does not yet enforce that flag. Font, car, music,
engine-loop and model candidates must not ship until rights, notices and the
required perceptual reviews are resolved.

## Later work outside this candidate

Engine-family loops, their registry entry, the deterministic game-flow
controller and subsequent fixes landed after `9b91df4`. They have focused local
evidence but are not covered by this checkpoint pair and require future review.
Whole M5/M6 acceptance, full UI flow, tutorial, controller/audio/visual/hardware
verification, M4B and all M0-M9 gates remain open.
