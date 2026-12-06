# Independent review: J22 engine families

Scope: `work/agents/engine-audio/fix.diff`, patched tree `work/agents/engine-audio/source/`, pristine base `work/agents/engine-audio/pristine/`, evidence draft and supplied logs. Review was read-only: no Godot, builds, exports, network, agents, or `HOME` changes. Python `-I` checks only read files.

Verdict: **changes required**. Important findings remain.

## Important

1. **The 32-voice budget and headroom report are now false.** Each family engine creates an `AudioStreamPolyphonic` with `polyphony = 3` and starts all three loops (`src/audio/audio_mix_player.gd:129-130`, `src/audio/audio_mix_player.gd:305-307`). A full field therefore uses 24 engine layer streams plus 8 tire streams, before the race music player (`src/presentation/race_world.gd:782-787`). The director still reports 16 headroom (`src/audio/audio_director.gd:424-429`), and the lab asserts that misleading value (`tools/race_world_audio_lab/validate_race_world_audio.gd:49-50`, `tools/race_world_audio_lab/validate_race_world_audio.gd:120`). This contradicts the allocation and explicit “not three mandatory simultaneous loops” rule in `docs/TECHNICAL_DESIGN.md:143`. The new six-voice test counts director targets, not internal streams (`tests/audio/test_engine_families.gd:343-355`).

2. **Layered engines invalidate the limiter's single-source peak assumption.** `AudioDirector` sums one assumed unit peak per logical voice and derives its limiter from that sum (`src/audio/audio_director.gd:36`, `src/audio/audio_director.gd:662-671`). A family engine now sums three peak-normalized loops with `sqrt(weight)` gains (`src/audio/engine_family_bank.gd:190-206`); aligned peaks can exceed the unit assumption. The lab only checks the director's estimate, not mixed output (`tools/race_world_audio_lab/validate_race_world_audio.gd:121`). Peak safety/limiter evidence therefore no longer covers the new signal path.

3. **Malformed manifest validation can escape the promised fallback.** `_family_specs()` calls `int(manifest.get("schema_version", -1))` without a type guard (`src/audio/engine_family_bank.gd:248`). Object/array values can raise a conversion error during race audio setup, while fractional numeric values are truncated and may be accepted. `_loop_row()` also bounds `idle_hz` and `top_hz` independently but never requires `top_hz >= idle_hz` (`src/audio/engine_family_bank.gd:281-284`), so an inverted rev map is accepted. The fallback tests cover missing files, malformed map JSON and one missing loop, but not malformed manifest structure (`tests/audio/test_engine_families.gd:370-404`).

4. **Silent fallback can hide a broken exported release.** `RaceWorld` treats a bank fallback as successful audio setup (`src/presentation/race_world.gd:773-774`, `src/presentation/race_world.gd:796-802`) and only records it in the lab-facing ownership report (`src/presentation/race_world.gd:3239`). The new test runs from source, not from an exported package (`tests/audio/test_engine_families.gd:475-487`), and the package required-runtime floor does not include the map or loops (`tools/export_smoke/lib/pack_inventory.py:107-123`). A package missing them can therefore race on procedural engines without a production error. `release_inclusion: false` currently blocks release (`assets/manifest.json:2010`), but a positive exported-package family-mode/playback gate is still required before approval.

## Minor

- The “never logged” fallback claim is too broad. `ResourceLoader.exists()` proves existence, not import/decoding success, and `MusicLoop.from_wav()` then calls `load()` (`src/audio/engine_family_bank.gd:311-316`, `src/audio/music_loop.gd:7`). A present but corrupt or unimportable WAV can emit an engine error. The test only removes a path (`tests/audio/test_engine_families.gd:374-389`).
- Full-race audio evidence is weaker than the wording: the test checks one layered snapshot at tick 600 and only `audio_updates > 1000`, not playback/family mode on every tick (`tests/audio/test_engine_families.gd:481-487`, `tests/audio/test_engine_families.gd:526-527`).
- Different-family audio is compared for only Longshot/Prism (`tests/audio/test_engine_families.gd:159-180`). `_engine_signature()` includes the family ID, so its RaceWorld comparison can report “different audio” from the ID alone (`tests/audio/test_engine_families.gd:589-599`).
- The starter-recipe map is duplicated rather than shared with `_make_visual()` (`src/presentation/race_world.gd:807-811`, `src/presentation/race_world.gd:953-959`), so the two can drift.

## Verified / limits

- Read-only Python validation found 12 mapped cars, four families, all scales within `[0.85, 1.2]`, 12 manifest loops, and matching WAV SHA-256/metadata.
- I found no direct audio write to simulation state. Audio reads committed speed/throttle after the simulation step (`src/presentation/race_world.gd:1361`, `src/presentation/race_world.gd:1777-1787`). The supplied log reports matching 6,347-tick trace, telemetry and results digests with audio on and torn down.
- Admission start/stop, pause/resume, eviction/readmission and teardown paths appear coherent for 1-4 listeners; the supplied tests exercise these structurally.
- The supplied red log fails the untouched base with 25 J22 failures, and the intentional-failure log exits nonzero. The test therefore detects the old code, subject to the coverage limits above.
- No static GDScript 4.7 syntax defect was apparent. I did not execute Godot; runtime correctness is limited to the supplied logs. No human listening or hardware output was established, as the evidence draft correctly states.
