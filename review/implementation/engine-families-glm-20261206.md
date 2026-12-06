# J22 engine families — independent review (base 13aba98, tree work/agents/engine-audio/source)

Read-only review of fix.diff, the patched tree, the evidence draft and logs. No
files modified, nothing executed beyond read-only inspection. No important
findings remain: fallback handling, validation, voice lifecycle, race_world
containment and the test's claims all check out; logs corroborate the evidence
tables. Items below are minor; M1 is the one worth a follow-up.

## Q1 — Can audio affect simulation, determinism or race results?

No. `race_world.gd` only reads committed values into `CarMixRecord` (speed at
:869, `executed_command.throttle` after it) and never writes back; grep finds no
gameplay read of `_audio_mix`/`_audio_director` state. `engine_family_bank.gd`
loads files at setup only and is pure afterward; `compute_layers` and
`smooth_throttle` are static and stateless (bank :182, :211); no RNG in the new
path. The test proves it end to end: identical tick count, per-tick SHA-256
trace, telemetry digest and results digest with audio on vs torn down, plus a
negative control (1e-9 perturbation changes the digest). The same trace prefix
`54aa9d38af3f83b8` appears in the base-tree red run too (families-red.log).

## Q2 — Fallback correctness, validation, silent-fallback risk

Validation is thorough (`engine_family_bank.gd`): schema string (:141), cars
array (:149), per-entry type/empty checks and duplicate ids (:225-235), bounds
via `_bounded` (:338) with NaN rejection, manifest schema_version and loops
array (:245), per-loop field validation (:275-287), per-family three-layer
completeness and consistent fundamental maps (:290-312), `ResourceLoader.exists`
before every `load()` to avoid engine-error logs (:305), and `JSON.parse()`
instead of `parse_string()` (:326). Map JSON spot-checked: 12 unique cars, all
pitch/rev scales within [0.85, 1.2], four families with 3+3+3+3 variants and
matching paths.

- **M1 (minor, but act on it): silent fallback can hide a broken release.**
  Fallback never fails, never logs, and surfaces only in
  `ownership_report()["audio"]["engine_voices"]`, which labs and tests read; no
  check runs against an *exported* build. Today `export_presets.cfg` does not
  exclude `assets/audio/engines/` or `content/`, so the loops ship — but they
  are still `release_inclusion: false` pending provenance. A future packaging
  change that drops those files would leave all twelve cars silently on the
  procedural engine with CI green. Cheap guard: an exported-build smoke check
  (or `ci.sh export --check` rule) that the manifest and one loop resolve, or a
  once-per-boot fallback count outside headless runs.

## Q3 — Voice budget and lifecycle

Budget unchanged: 16 players, one admitted director voice per car engine; layers
are internal `AudioStreamPolyphonic` streams (player pitch forced to 1.0,
mix_player :222). Retire-first commit order keeps the reservation intact
(:214-218); layers start exactly on `play()` (:227-229), are released on eviction
and teardown (:332-338), and re-prime smoothing on readmission. Pause/mute use
`stream_paused`; resume correctly re-`play()`s and restarts layers. The
four-listener path is exercised with a six-voice budget, and a helper asserts
playback state equals admission state for every car. `RaceWorld._exit_tree` calls
`_teardown_audio()` (:2672-2680). Both director voice-reset paths clear the new
`speed_m_s`/`throttle` (director :504, :576); the shared admission commit fills
them for engines only (:640-641).

## Q4 — race_world.gd containment

Changes are exactly audio wiring (const, `engine_family_map_path` :205,
`_audio_car_ids` :208/:529, the `setup()` call :773, the report entry :3239) plus
`_engine_family_voices()`/`_audio_catalog_car` (:796, :807). The helper's mapping
is outcome-identical to `_make_visual` in all three modes: quick-race and career
AI rows carry `car: {}` (:711), and Local Cup rows carry the loaded car whose id
equals the recipe — no visual/audio car mismatch. The starter map is still a
**third copy** of the same three-entry mapping (see M2).

## Q5 — Does the test prove its claims and fail on the old code?

Yes, with corroboration. families-red.log: 42 checks, 25 failures on untouched
13aba98 (bank, layered API, per-car families, in-race idle/load/coast all
detected); families-green.log: 429 checks, 0 failed; intentional-failure run:
430 checks, 1 failed. `MIN_CHECKS = 250` prevents silent section loss; the test
reaches J22 through `load()`/`has_method()` so it counts failures rather than
crashing on the old tree, and the determinism section includes a negative
control, the strongest part. Caveats: `layered_seen` is sampled once at tick 600
and the on/off digest comparison is in-process, though the base-tree prefix match
covers cross-tree drift; the constant anchors (96000 frames, 48 kHz, exact
paths) will need updating when loops regenerate.

## Q6 — GDScript 4.7 correctness

No errors found. The polyphonic API calls and `INVALID_ID` are used within their
documented contracts; `get_stream_playback()` immediately after `play()` is
synchronous in Godot 4 (the green run proves it under the dummy driver). Typed
arrays, typed iteration, inner-class constants and `_bounded`'s Variant handling
are all valid 4.x. `token / Director.VOICES_PER_CAR` integer division (mix_player
:218) matches the pre-existing style at :184 and only warns. `_apply_layers`
ignoring `compute_layers()`'s bool is defensive only — it cannot be false there.

## Minor findings

- **M2** Starter-recipe→catalog map exists in `_make_visual` (race_world :958),
  `_audio_catalog_car` (:807) and the test's `STARTER_CARS`; share one constant.
- **M3** `SPEED_FULL_M_S := 65.0` (bank :52) duplicates `AudioDirector.SPEED_FULL_M_S`
  (:40) — silent drift risk; assert equality or reference the director constant.
- **M4** The pause/mute *transition* bumps the revision (director :487, :547),
  so one 1/60 s smoothing step can occur while paused; the header claim "pause,
  mute and focus re-applies do not move it" holds for re-applies only.
  Negligible; doc nit.
- **M5** `ENGINE_SMOOTHING_STEP_S` hardcodes 60 Hz (mix_player :44) while tick
  rate is a setup parameter (60.0 today); fine until it changes.
- **M6** `Bank.resolve` for unknown cars appends `problems[0]` (bank :127),
  which may quote an unrelated problem; cosmetic. **M7** Unmute/resume `play()`
  restarts all layers at phase 0 — the restart semantics the procedural voices
  already had; potential audible seam only.
- **M8** A full field runs up to 24 always-playing polyphonic streams at -80 dB
  (documented phase-continuity choice); CPU cost unmeasured, as the evidence
  itself flags. The evidence is otherwise honest about its limits (no listening,
  dummy audio, QOA seams unmeasured).

## Evidence accuracy

Spot-checked and consistent: the frequency table's derived values match the
manifest (Sparrow 92·1.08 = 99.4 Hz idle, 430·1.08·1.34 = 622.3 Hz top; Meridian
64.8/391.7; Longshot 36.0/153.6; "top rev reached" = 65/rev_scale in all rows);
pristine-vs-source diff shows only generated `.import`/`.uid` files added under
assets/, confirming "no assets/ change"; logs match the table (rwaudio 134/0 vs
base 133/0, mix 917/0, mixplay 654/0, car-selection 222/1 both trees).
