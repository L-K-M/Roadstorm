# Review: fix-r2.diff (Riviera spectacles round 2)

Independent read-only review of `work/agents/spectacles/fix-r2.diff` (base `0d73387`,
applied on main `6cdd07a` at `work/agents/sp2-verify/source/`). Reviewed the diff,
the Round 2 evidence section, the probe/log/capture outputs, and the relevant source
(no Godot runs; image viewing unsupported, see note).

## (1) Stall diagnosis and the "real races unaffected" claim

Supported. Probe numbers match the evidence exactly: `r3-stall-2000-plain` frames
[9534, 8901, 0] ms ("9.5 s / 8.9 s"), `r3-stall-3700-plain` [30254, 27435, 0] ms;
`noaudio` [79, 65, 0] ms; `nointerp` [28127, 26354] ms still stalls; `yield` (frame
every 60 ticks) worst 11 ms. `r3-volume-*` show 20k `volume_db` writes -> 752/709 ms,
40k -> 2918/2908 ms, while 40k `pitch_scale`/`none` cost ~nothing. The quadratic
scaling (1.85x ticks -> 3.19x frame time) is consistent. Frame markers in
`r3-stall-*-plain` cluster all 8 physics steps + `_process` in one millisecond, so the
cost is the audio settle, not physics/script. Confirms `race_world.gd:1452`
(`_update_audio_from_simulation` per tick -> `_audio_mix.apply()` writing 16
`volume_db` at `audio_mix_player.gd:256`) plus `_sync_audio_state` at
`race_world.gd:976`.

"Real races unaffected" is justified. Ticks come only from `_physics_process`
(`race_world.gd:1370`) capped at `Engine.max_physics_steps_per_frame` (8; project.godot
sets only `physics_ticks_per_second=60`). `r3-hitch.log`: warmup worst 13 ms / 1 tick,
after a 3 s hitch worst 17 ms / 8 ticks, after 3 s pause/resume worst 14 ms / 1 tick.
Focus loss pauses via `_notification` (`race_world.gd:2832-2838`). The 16-voice count
is fixed (`MAX_CARS=8`, `AUDIO_VOICE_BUDGET=16`), so four players / eight cars do not
multiply the per-tick volume writes; at most ~8 * 16-33 writes per frame (~264) is
negligible against the 20k-write/0.75 s probe baseline. The "write only on change"
follow-up is genuinely optional, not a real-race cost worth fixing now. No important
finding.

## (2) World test

`test_riviera_spectacles_world.gd` still asserts what it claims: solo AI crossings
start nothing, human entry starts on the crossing tick (start tick 3205), reset/relap
request nothing, four-view parity (local start 1509, `local.p2`), once-per-tick state
advance, plus the two new checks (no place left out; all heads in sight at the trigger,
`_check_spectators_in_sight`). Identical results to the slow version (same poses, same
timeline SHA `36874d1a...` in `r3-world-2.log`). Intentional-failure path works:
`r3-world-fail.log` = 36 checks / 1 failed / exit 1; `MIN_CHECKS=35` guards against a
shallow pass.

The `_step` frame pump (`test...gd:954-958`) only settles audio: the race has
`set_physics_process(false)`/`set_process(false)`, so the pumped frames never advance
the race, and results are bit-identical. It hides nothing about real races: the hitch
probe covers the production path separately. Two minor notes: (a) the new sight-line
checks cannot be demonstrated to fail on `0d73387` — the test does not parse there
(`r3-world-on-base.log`: "Cannot infer the type of 'bases'/'trees'"), so the before
state (2/45) rests on the sight probe, not a test failure; the failure mechanism
itself is proven by `--intentional-failure`. (b) `MIN_CHECKS=35` does not verify any
tree actually exists (removing all trees would still pass), though the pinned scene
digest makes that academic.

## (3) race_world.gd reordering (landmarks before bake)

Ordering is correct. `landmarks` is now resolved at `race_world.gd:424-436` before
`CourseBaker.bake`, and `RivieraSpectacles.tree_clearings(landmarks["resolution"])`
(`riviera_spectacles.gd:644`) feeds `bake_options[OPTION_TREE]` only when
`course_id == RivieraSpectacles.COURSE_ID`. Every failure path after landmarks is built
calls `_free_landmarks` (`race_world.gd:433-436,439,443,449,456`), freeing
`landmarks["root"]` exactly once; the success path transfers ownership via `add_child`
(`race_world.gd:465`) and does not free. `_free_landmarks` uses `.get("root")`, so a
null/absent root (empty profile, `course_landmark_builder.gd:84`) is safe. The horizon
build (`race_world.gd:475`) still runs after landmark attach and is not in the scene
digest (`race_world.gd:493`), unchanged from `0d73387`. `landmark_error`/`early_error`
split means a landmark-resolution failure now aborts before the bake (fail-fast), same
`setup_error` semantics. No leak, no dangling-ref regression introduced.

## (4) tree_clearings

Determinism holds: `_in_clearing` (`course_tree_generator.gd:771`) runs before the
per-tree hash (`_hash01(station_index, side, salt)`), so cleared trees are skipped and
all others keep exact placement (`course_tree_generator.gd:358-364`); `_read_clearings`
validates spans, finite/ordered stations and the `SIDES` choice; side mapping (left =
negative sign, `_side_signs` -> `[-1.0]`/`[1.0]`) matches. Scope is Riviera-only (only
`course_id == RivieraSpectacles.COURSE_ID` sets the option) and recipes cannot set it:
`OVERRIDE_SELECTION_KEYS` now contains `OPTION_TREE_CLEARINGS`, which `_parse_overrides`
excludes from `allowed` (`course_scenery_source.gd:975-979`), keeping the parity check
consistent (`validate_course_scenery_source_lab.gd:306`).

No gameplay/collision change: the tree generator emits no collision, and the trace
probes are identical — kinematic `fe43ed06...c3c164`, Jolt `d0cb0fc2...a969ac`
(`r3-trace-*`), cosmetic trace `7b75e0fd...` (156/18). No consumer disagrees: no
test/lab pins the digest value (checks are length-64/self-consistency only,
`validate_course_selection.gd:105-106`); the scene baker and four-view budget labs bake
"plain" and keep the 11 trees, and nothing asserts equality with RaceWorld. Digest
change is confined to Riviera (`r3-scene-digest-*`: only `riviera_run` moves
`11d55365...` -> `fe28c440...`; other five identical). Source probe shows TREES 591,
consistent with 602-11.

## (5) Evidence accuracy

Sight-line counts verified: `r3-sight-base.log` 45 figures, 2/45 at 3439.75, 1/45 at
3340; `r3-sight-source.log` 52 figures, 52/52 at 3439.75, 48/52 at 3340. Two trivial
drifts: the probe `_visible` uses a hardcoded trunk radius 0.3 while the test and
generator use `DEFAULT_TREE_TRUNK_RADIUS_M` (0.28), so the "probe and test" counts are
not computed by identical models (both still 52/52); and the evidence rounds the pose
to `-381.393` (log `-381.3927`) and calls station 3340 "100 m before" (99.75 m).

## Notes and limitations

- Could not view the PNG captures (this model has no image input); the visibility claim
  rests on the sight-line counts and geometric checks rather than the images.
- The stall/volume probes crash with signal 11 at quit (`r3-stall-*`, headless
  shutdown in the MoltenVK/dummy-renderer path). Their STALL_PROBE/VOLUME_PROBE lines
  print before the crash, so the numbers stand; the shipped world test exits 0 cleanly.
- Older evidence docs still cite Riviera's previous digest `11d55365...`
  (`race-world-course-selection-20261203.md:55`, `riviera-horizon-20261206.md:82`,
  `landmarks-remaining-20261206.md`, `review/implementation/*`). These are historical
  records and no live check pins the value, but they are now stale w.r.t. Riviera.

No important findings remain. The four minor items above (test parse-on-base,
0.3 vs 0.28, probe quit crash, stale digest citations in older docs) do not affect
correctness of the change or its evidence.

## Verdict

No important findings; the change is sound as specified and the evidence supports it.

## Note

GLM (zai-glm-5-3-flash) was asked first. Both attempts stopped before writing findings; the partial notes of the second attempt are kept in work/agents/sp2-review-glm/. DeepSeek replaced it as the second reviewer.
