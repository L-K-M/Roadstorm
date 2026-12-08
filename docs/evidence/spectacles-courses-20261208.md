# Spectacles on the other five courses (J59 part 2)

PLAN M7.4 and M5.1. Base: main `f619a05`. Round 1 was done and first
fully checked on `b14c970`, then checked again on a fresh `5abeeb2`
archive (race lab pacing and documents, no file in common with this
change). Round 2 applies the two checkpoint reviews (see "Review round 2")
and was checked on fresh `f619a05` archives; `f619a05` differs from
`5abeeb2` only in `docs/STATUS.md` and
`docs/evidence/hosted-hang-20261207.md`. Each result below names the base
it ran on; results without a round-2 rerun are from round 1's code, and
the "Review round 2" section lists what changed since. While round 2's
checks ran, main gained `659240a` (control remapping, which also edits
`race_world.gd`). The diff applies to it with line offsets only; on that
tree the new test (100 checks, 0 failed), `test_riviera_spectacles_world`,
the four control tests that commit adds or changes, and the four seat
traces (identical to its base) were run; nothing else was repeated there.
Part 1 (`docs/evidence/spectacles-riviera-20261206.md`) added the
shared `CourseSpectacleState` and Riviera's renderers. This change renders
the remaining eleven subjects on Alpine, Canyon, Emerald, Metro and
Stormpeak from that same state, generalizes RaceWorld's hookup, removes
the cause of Godot's MultiMesh interpolation warning, and makes Riviera's
sailboats larger. No human has reviewed the captures or played the result;
every reading below is the implementing agent's own.

## Shared structure

- `src/course/course_spectacle_view.gd` (`CourseSpectacleView`, new): the
  base of every course's one per-world view. `bind(state)` resolves the
  subjects once; `present(offset)` poses every visual from the shared state
  only; `_drive(node)` takes over posing a node the landmark builder made;
  `_build_flow`/`_present_flow` slide foam streaks down any landmark that
  lists water sheets in its `water_sheets` meta. Shared helpers (`frame_at`,
  input and record checks, merged vertex-coloured meshes, `tree_obstacles`)
  moved here from `RivieraSpectacles`.
- `src/course/course_spectacle_views.gd` (`CourseSpectacleViews`, new): the
  one course-agnostic entry point. It picks the course's view class and
  names Riviera's tree clearings. A course without a view is refused, not
  left unanimated.
- `src/presentation/race_world.gd`: `_spectacle_view` is a
  `CourseSpectacleView`; setup calls `CourseSpectacleViews.tree_clearings`
  and `CourseSpectacleViews.build` for every course; no Riviera-specific
  type remains. The `paused` setter and `_scenic_animation_owner`, which
  only forwarded pause to the landmark clocks, are gone: scenic animation
  now follows the shared clock, which neither a paused nor a finished
  race advances (a behaviour change at the finish; see "Behaviour changes
  and open owner decisions"). The diff is 20 insertions and 32 deletions
  in seven hunks: the field block, `_initialize` and `_build_spectacles`;
  the per-tick and per-frame calls are unchanged.
- `CourseLandmarkBuilder.build` no longer takes the recipe spectacles (it
  only read their periods for the landmark clocks). Two consumers were
  updated (`tests/course/test_lod_visibility.gd`, the Alpine cable car lab).

All views are visual only: no collision, physics, audio, input or road
ownership, nothing reads a camera, and nothing flows back to the
simulation. Every split-screen camera renders the same nodes, posed once
per committed tick and once per rendered frame.

## Per-course renderers

Alpine Switchback (`AlpineSpectacles`):
- `waterfall_flow` (continuous, 6 s): 12 foam streaks and 3 splash puffs
  slide down the waterfall's water sheet, two cycles per period, in front
  of the existing sheet and foam strip. One MultiMesh, no shadow.
- `cable_cars` (continuous, 40 s): the existing landmark cabins.
  `AlpineCableCarAnimation` lost its `_process` clock, pause flag and
  `advance`/`reset`; the view poses it from the shared phase, one round
  trip per period, so it stops with the race clock.

Canyon Voltage (`CanyonSpectacles`):
- `turbines` (continuous, 5 s): the wind farm's ten three-blade rotors
  leave the batched static group and become one MultiMesh
  (`CanyonLandmarkGeometry.add_wind_farm_rotors`), turned about their hubs
  once per period. Same blades and hubs as before; the five columns now
  start at different angles so the bank never turns as one. The wind
  farm's landmark record and the landmark summary total still count the
  rotors' 360 triangles (round 2; round 1 dropped them from the record
  when the rotors left the batched group).
- `freight_train` (zone_event, 12 s): a locomotive and six container
  wagons cross the rail bridge, right shed to left shed, at constant speed
  over the run. The human's crossing of the trigger (809 to 969 m) starts
  it; the bridge is at 1382 m, so the run plays while the trigger car
  drives the straight that points at the bridge. The bridge geometry
  changed for it: three portal frames straddle an open track (they were
  three posts on the track centre), a freight shed with a closed outer
  end stands over each end of the track, and the three parked static
  freight cars that stood on the deck are removed. A car is drawn while
  it lies wholly on the bridge, sheds included, so cars appear and
  vanish behind the sheds' closed outer ends and pass under the shed
  roofs in view (the intended look; round 1's code did this, its comment
  and this document said "open deck only"). Track top: about 24.8 m over
  the road (clearance 24 m). The view refuses to build below the
  clearance, measured from the track itself where it crosses the road's
  left edge, centre and right edge (round 1 added the deck height to the
  bridge origin instead).

Emerald Rally (`EmeraldSpectacles`):
- `helicopter` (tracking): an original light helicopter (amber, about
  15 m long at its 1.4 scale) flies 100 m ahead of the tracked human along
  the road, at the authored 30 m clearance over the road, inside the
  range (440 to 848 m). It flies in over 2 s from above and to the left
  when the state engages, hovers where it was while the state holds, and
  climbs away over 3 s on release; hidden while idle. Its follow motion is
  stepped once per committed tick from the state's sample only (speed
  limit 90 m/s), so every camera sees the same flight.
- `cascade_flow` (continuous, 8 s): foam streaks down the cascade's three
  tiers (45 instances).

Metro Sunset (`MetroSpectacles`):
- `cargo_ship` (continuous, 120 s): a sister of the berthed ship. The
  berthed ship's parts moved into `MetroLandmarkGeometry.cargo_ship`
  (same boxes and positions), so both ships come from one builder; the
  sister is merged to one vertex-coloured surface. Its waterline is the
  harbour water, `HARBOUR_WATER_BELOW_DATUM_M` (2 m) under the docks
  road, and its hull bottom `SHIP_DRAUGHT_M` (1 m) under that. It sails
  a loop laid out in the docks landmark's frame, with a gentle roll and
  pitch, in the open bay on the far side of the quay from the road: an
  inner leg 40 m off the quay's water side (docks-local X -60; the
  water side is at -20) and parallel to it, from abreast of the docks'
  middle (Z 0) to 78 units past the end the road reaches last (Z -140;
  the docks span Z -62 to 60), an outer leg 100 m further out, and
  half-circle turns (`LEG_START`, `LEG_END`,
  `LANE_SPACING_M`). That is 594 units round in the docks frame; the
  docks group is scaled 0.968 along its length, so about 580 m in the
  world and 4.8 m/s over the 120 s period (the view's summary `loop_m`
  and `speed_m_s` give the docks-frame figures, 594 and 4.95). Round 1's
  loop (a diagonal inner leg from (-34, -27) to (-79, -197)) swung the
  bow up to 9 m into the quay on its last turn (checkpoint review
  finding). On the new loop the whole hull, raked bow included, keeps
  at least `DOCK_CLEARANCE_M` (15 m) from the bounding box of every
  docks mesh surface; the least is 18.64 m, at the bow on the last turn,
  abreast of the docks' middle. The recipe stages the ship 200 m left of
  the approach, but CourseHorizon's harbour sea does not reach there (it
  is dry land for most of the approach), so the loop follows the water
  instead. The test checks the whole loop: no land at all under the
  hull at any of 180 poses.

Stormpeak Finale (`StormpeakSpectacles`):
- `spillway` (continuous, 6 s): foam streaks down the dam's three
  spillway lanes, just in front of their gold strips (63 instances).
- `turbines` (continuous, 5 s): the existing three rotors.
  `StormpeakTurbineAnimation` lost its `_process` clock, `period_s`,
  `paused`, `advance` and `sample_at`; the view turns it one revolution
  per period from the shared phase.

Riviera Run: `RivieraSpectacles` now extends `CourseSpectacleView`
(no behaviour change besides the interpolation fix), and
`SAILBOAT_SCALE` is 3.0 (was 1.5): 21 m hulls with 34 m sails. The loop
and its 60 m water margin are unchanged. Round 1 said
`test_riviera_spectacles_world` checks that the enlarged boats stay in
the water; it does not (checkpoint review finding). Round 2 adds that
check to `test_course_spectacles_world`: at 72 phases round the regatta
loop, every boat's hull outline at its keel, at its 3.0 scale and heel,
is over CourseHorizon's sea with no land under it.

## The MultiMesh interpolation warning

Symptom: in a windowed race on Riviera, Godot printed `[Physics
interpolation] MultiMesh interpolation is being triggered from outside
physics process, this might lead to issues (possibly benign).`

Cause: the project enables physics interpolation, and Riviera's flag
`MultiMeshInstance3D` inherited it, so its MultiMesh was interpolated by
the engine. RaceWorld presents the view from `_process` with its own
interpolation offset, so `set_instance_transform` ran outside the physics
frame on an engine-interpolated MultiMesh, which is what the warning
reports. (The engine checks this only in editor/debug builds with a real
renderer, and rate-limits it: first report after about 15 s of engine
time, then every 15 s. The headless dummy renderer never reports it.)
Every other piece of the view was also engine-interpolated on top of the
view's own interpolation.

Fix: `CourseSpectacleView` sets `PHYSICS_INTERPOLATION_MODE_OFF` on the
view in `_init`, and `_drive` sets it on every landmark node the view
poses (cable cars, rotors), as the camera rigs already do for their
cameras, which also follow poses RaceWorld interpolates itself. The
view's own per-frame `present(offset)` remains the only interpolation.

Reproduction (windowed GL Compatibility, 1280 x 720, solo Practice, lab
driver, real pace, resumed when focus loss pauses it; job-local probe
`work/probe/warn_race.gd`):

| Tree | Course | Wall time | Interpolation warnings |
|---|---|---|---|
| base `b14c970` | Riviera | 40 s (47.6 s engine) | 3 |
| change on `b14c970` | Riviera | 40 s (47.8 s engine) | 0 |
| change on `b14c970` | Alpine, Canyon, Emerald, Metro, Stormpeak | 35 s each | 0 each |
| base `5abeeb2` | Riviera | 40 s (47.5 s engine) | 3 |
| change on `5abeeb2` | Riviera | 40 s (47.5 s engine) | 0 |

The other warning in these logs, 11 leaked audio playback objects at
exit, comes from the probe quitting with engine audio playing; it shows
on base Riviera too and is unrelated.

Regression test: `test_course_spectacles_world` fails on base with
"no posed geometry is engine-interpolated" listing the twelve Riviera
pieces (flags included) and passes on the change.

## Gameplay unchanged

The views only read the shared state; RaceWorld advances it from the same
place as before. Seat trace chains (Riviera, eight cars,
`seat_trace_probe.gd` at the tree root, headless, `--fixed-fps 60`) on
base plus the new test file and on the change, identical on `b14c970`, on
`5abeeb2` and, with round 2's code, on `f619a05` (24 runs):

| Run | Base | Change |
|---|---|---|
| `solo 5400` (kinematic) | `fe43ed06e2a7a4de...` | `fe43ed06e2a7a4de...` |
| `solo 3600 jolt` | `5942ca53ac5c66f0...` | `5942ca53ac5c66f0...` |
| `local 3600` (kinematic) | `abb5aa62883797a7...` | `abb5aa62883797a7...` |
| `local 1800 jolt` | `2f48b9cafa5731a2...` | `2f48b9cafa5731a2...` |

Full values: `fe43ed06e2a7a4dec059ebb14b2036391daf9266a56674ec3fcf25f62bc3c164`,
`5942ca53ac5c66f055401714a0cd1912256d1763afad645666bc4e93ec4adf2c`,
`abb5aa62883797a7571a7841ece1caaa6ee9cd9099bbf90c258949f1229465fd`,
`2f48b9cafa5731a2670da9cb149f3cc11409e91b37c36315ac5adcf562aeed13`; all
runs exit 0 with no engine error lines. The course-specific race
traces (`cosmetic_race_integration`, `jolt_full_race`, `jolt_eight_car`,
`race_world` and the mode labs) are compared below.

## Tests and labs, base and change

New quick test `tests/presentation/test_course_spectacles_world.gd`
(headless, real `race.tscn` Practice on all six courses, ticks committed
by the test; 46 to 48 s locally in both rounds, `ci-timeout: 300`). It
reaches views and methods by name, so it also runs on base:

- every course: RaceWorld declares `_spectacle_view` as
  `CourseSpectacleView`, holds one view of the course's class under the
  course root, one visual per subject, no collision, no engine-interpolated
  geometry in the view or the landmark nodes it drives, and a second
  `present` for another camera changes nothing;
- continuous subjects follow the shared clock: cable-car cabins at the
  state's phase and at the render offset between ticks, Stormpeak rotors
  at one turn per period, Canyon's ten rotors driven; a paused race
  freezes every posed node through committed steps and a rendered frame,
  and resuming advances the clock and moves the continuous visuals again;
- Metro (round 2): the ship sits on its loop at the shared phase and
  floats at CourseHorizon's harbour sea level. Its footprint is the convex
  outline of the ship's own mesh, raked bow included (reach at least 45 m
  from the origin is checked; the bow reaches 46.2 m). At 180 poses round
  the loop, the outline sampled every 4 m is over that sea with at least
  draught plus 0.3 m of water under it (no land under the hull at all),
  and the outline sampled every 1 m keeps at least
  `MetroSpectacles.DOCK_CLEARANCE_M` (15 m) from the bounding box of each
  of the docks group's seven material surfaces, which together hold every
  docks part (quay, berthed ship, cranes and their feet, and the rest; a
  box per material is larger than its parts, so the check errs safe),
  measured in docks-local space and converted to metres, with a docks box
  corner inside the hull counted as overlap; least 18.64 m. The view's
  `loop_pose` must equal the loop built from its constants, and the same
  docks check, run on round 1's loop constants, must find overlap (it
  finds -9.04 m, 9 m inside);
- Riviera (round 2): the enlarged sailboats, posed by the view itself at
  72 phases, have their whole hull outline at the keel over
  CourseHorizon's sea (within 0.01 m of its level) with no land within
  0.3 m under the keel (no land under the boats at all);
- Canyon: the human's trigger crossing starts the train on that tick,
  the locomotive stays on the bridge track, at least the 24 m clearance
  over the road (lowest 24.77 m), and is hidden after the run;
- Emerald: the human's entry engages the helicopter, which then stays
  ahead of the car (376 samples, none behind), over the road within 2 m of
  the simulation's centreline, inside the range, at least 30 m up (lowest
  32.45 m), holds when the car leaves, and a repeated `present` does not
  step its follow motion.

| Run | Result |
|---|---|
| change on `f619a05` (round 2) | rc 0, 100 checks, 0 failed; least docks clearance 18.64 m, round 1's loop measured at -9.04 m |
| control: change on `f619a05` with round 1's `LEG_START` and `LEG_END` put back in `MetroSpectacles` | rc 1, 100 checks, 1 failed: "metro: the hull keeps 15 m from every docks mesh all the way round (least -9.04 m at 168/180)" |
| base `f619a05` plus the test (round 2) | rc 1, 29 checks, 12 failed: the declared type on all six courses, Riviera's 12 engine-interpolated pieces, and no view on the five other courses (base's 1.5-scale sailboats pass the new water check) |
| round 1: change on `5abeeb2` and on `b14c970` | rc 0, 94 checks, 0 failed (each) |
| round 1: change `-- --intentional-failure` (`b14c970`) | rc 1, 95 checks, 1 failed (the probe) |
| round 1: base `5abeeb2` plus the test, and base `b14c970` plus the test | rc 1, 27 checks, 12 failed (each), the same 12 |

The control's water check passed: round 1's loop was in deep water
throughout; only the new docks check catches it.

Existing checks on the change on `b14c970` (headless, run directly; on
`5abeeb2` they run inside `ci.sh all` and the registry below):
`test_riviera_spectacles_world` 35/0, `test_course_spectacle_state`
144/0, `test_course_scenery_fit` 30/0, `test_lod_visibility` 1075/0,
`test_course_horizon` 95/0; labs `alpine_cable_car` 186/0 (base 184),
`stormpeak_turbine_animation` 28/0 (base 26), `canyon_landmarks` 33/0,
`metro_landmarks` 59/0, `emerald_landmarks` 33/0, `stormpeak_landmarks`
52/0, `alpine_landmarks` 26/0, `riviera_landmarks` 67/0. The first
`canyon_landmarks` run on the change failed one check: the new shed roofs
reached 0.5 m past the bridge's authored 130 m half footprint. The roofs
were shortened to end at the bridge ends and the lab passed; every result
in this document is after that fix.

The two labs that drove the old landmark clocks were ported to the
shared clock and keep their proofs: `alpine_cable_car` (quarter, half and
full cycle poses, phase equals clock over the 40 s period, pause freezes
the cabins through 300 refused ticks and a frame, swept road clearance
still 7.90 m) and `stormpeak_turbine_animation` (authored phases at zero,
72 degrees per second, quarter period 90 degrees, pause and resume through
RaceWorld ticks, swept bounds unchanged).

`ci.sh all` on the change: PASS on `f619a05` (round 2), `5abeeb2` and
`b14c970` (import, validate, 44 checks including the new test, exit-code
proofs). In the round 2 run `tests/handling/race_drift_jolt.gd` also
leaked 48 objects at exit (not in round 1's runs); run directly twice on
each tree it leaked 0 and 46 on base `f619a05` and 46 and 47 on the
change, so it is intermittent and on base too. Surfaced, not fatal:
`Detected another project.godot at res://tools/tick_probe`
(test_stability_assist_isolation) and ObjectDB leaks at exit in
`test_jolt_recovery_anchor_setback` (28) and
`test_race_world_seat_settings` (31), which leak the same counts on base.
In the `b14c970` run the new test also leaked 10 objects at exit (not in
the `5abeeb2` run); run directly in round 2 it leaked 10 on the change
and 7 on base plus the test. A `--verbose`
run shows only AudioStreamWAV and its playbacks, RaceWorld audio alive at
quit, the same kind that part 1's Riviera world test leaks (40 in a run
here); no spectacle object leaks.

`ci.sh labs --tier fast` on the change: PASS on `f619a05` (round 2),
`5abeeb2` and `b14c970`, 118 labs, runner proof passed. Engine warnings
were surfaced, not fatal, in 14 labs on `f619a05` (the same labs as on
`5abeeb2` less `race_entry`), 15 on `5abeeb2` and 13 on `b14c970`,
plus in each run the import's accepted notice: mostly ObjectDB leaks at
exit (calibration, car, save, menu, race entry, practice, UI
flow and audio labs), plus the tick_probe notice, a NaN in
`JSON.stringify`, a UI anchor notice and `ui_flow`'s "Explicit READY"
message. The fast tier was not run on base, so these are not compared
with base.

## Lab digests

`ci.sh labs --tier fast,extended --registry reg.list` ran the same 37 rows
from `tools/ci/labs.list` on base and on the change: in round 1 on
`5abeeb2` and on `b14c970`, in round 2 on `f619a05` (rows:
`course_reshape_rhythm`, `course_reshape_scenery`, the seven landmark
labs, `alpine_cable_car`, `stormpeak_turbine_animation`,
`course_clearance`, `course_look`, `course_pair_content`,
`course_scene_baker`, `course_scene_instance`, `riviera_style_race_world`,
`riviera_style_all_race_worlds`, `cosmetic_terrain_race_world`,
`race_world_negative_controls`, `cosmetic_race_integration`,
`four_view_rig_structure`, `jolt_eight_car`, `jolt_full_race`, the four
headless `race_world_budget_*` rows, the three `course_content_*` rows,
`course_practice`, `race_world`, `race_world_course_selection`,
`arcade_rush_race`, `time_attack_race`, `quick_race_progress`,
`local_exhibition`). All six runs: PASS, 37 labs, runner proof passed.

`compare_hashes.py` base against change: every lab identical, 0
different, no moved digest, on all three bases. Round 2 includes the wind
farm record change, so counting the rotors in the record moves no lab
digest. In `canyon_landmarks`' printed summary the wind farm record is
1680 triangles on base and on the change, the rail bridge 312 on base and
432 on the change, and the total 3000 against 3120 (the bridge's new
boxes; the lab's 6000 limit holds). 18 labs print digests (for
example `jolt_full_race` 16, `race_world_course_selection` 31,
`cosmetic_race_integration` 6 including its trace, state and telemetry
digests, `course_scene_instance` 6).

The lab digests do not cover landmark mesh content, so the changed
geometry is accounted for separately: a job-local probe built every
course's landmarks on base and change and compared
`landmark_geometry_checks.geometry_digest` per landmark group, in round 1
on `b14c970` and again in round 2 on fresh `f619a05` trees (output:
`work/agents/spectacles2/landmark-digests-f619a05.txt`, probe source
`work/agents/spectacles2/tools/landmark_digest.gd`, both git-ignored and
job-local). The two runs give the same digest for every group, base and
change: 21 of 23 groups are identical, including Metro's
`container_cranes` (the quay and the berthed ship's boxes, moved into
`cargo_ship` unchanged) and the Alpine, Emerald and Stormpeak groups
(they only gained water sheet meta). The two that
differ are the intended Canyon changes: `rail_bridge` (open track, portal
frames, sheds, parked cars removed) and `wind_farm` (rotor blades moved
out of the group into the separate rotor MultiMesh).

## Cost

Built content per spectacle (one copy per race world, shared by every
view): flows are one MultiMesh each of a 12-triangle box, no shadow:
Alpine 15 instances (180 triangles), Emerald 45 (540), Stormpeak 63
(756). Canyon rotors: one MultiMesh, 10 instances of 36 triangles
(replacing the same 360 triangles in the batched group). Canyon train:
locomotive plus a 6-instance wagon MultiMesh, 468 triangles, hidden
outside a run. Emerald helicopter: airframe and rotor, 296 triangles,
hidden while idle. Metro ship: one merged surface, 240 triangles.

Headless inventory (`race_world_budget_inventory_check --print`, four
players, at build), base against change, on `b14c970` (the registry's
`race_world_budget_inventory` row also passes on `5abeeb2`):

| Course | Triangles | Shadow-caster triangles | Draw units | Geometry instances |
|---|---|---|---|---|
| Riviera | 139529 (+0) | 112200 (+0) | 415 (+0) | 364 (+0) |
| Alpine | 136655 (+180) | 108935 (+0) | 431 (+1) | 394 (+1) |
| Canyon | 141994 (+588) | 112738 (+588) | 417 (+3) | 383 (+3) |
| Emerald | 127978 (+836) | 99598 (+296) | 427 (+3) | 390 (+3) |
| Metro | 133576 (+240) | 104784 (+240) | 403 (+1) | 357 (+1) |
| Stormpeak | 143798 (+756) | 113036 (+0) | 459 (+1) | 420 (+1) |

Canyon's +588 is the hidden train (468) plus 120 for the bridge's new
portal and shed boxes less the removed parked cars; Emerald's +836 is the
cascade flow (540) plus the hidden helicopter (296). No transparent or
alpha-clipped surface, no light. All within the frozen inventory's 5%
growth tolerance; the `race_world_budget_inventory` row passes on base
and change.

Windowed four-view lap sweep (`race_world_budget_entry.gd --courses=all
--layout=four_view` with the frozen ceilings, fullscreen, GL
Compatibility, every seat lapping): lap maxima of the per-view
counters, base / change (frozen ceiling). Round 2 on `f619a05` gave
exactly the same values as round 1 on `5abeeb2` for every cell below,
base and change:

| Course | Max view draws | Max view draws, shadows on | Max view triangles | Sum of four views' triangles |
|---|---|---|---|---|
| Riviera | 116 / 116 (131) | 223 / 223 (254) | 48993 / 48993 (53907) | 177998 / 177998 (195856) |
| Alpine | 134 / 138 (147) | 280 / 285 (308) | 47365 / 47545 (52102) | 172054 / 172774 (189260) |
| Canyon | 98 / 98 (108) | 175 / 175 (193) | 46922 / 47042 (51615) | 170210 / 170690 (187232) |
| Emerald | 120 / 121 (131) | 205 / 206 (227) | 41414 / 41414 (45556) | 148178 / 148178 (162996) |
| Metro | 97 / 98 (107) | 208 / 208 (230) | 43552 / 43552 (47419) | 156730 / 156730 (170450) |
| Stormpeak | 118 / 119 (130) | 251 / 251 (284) | 50422 / 51178 (55465) | 184210 / 187234 (202632) |

All six runs (base and change on each of `f619a05`, `5abeeb2` and
`b14c970`): ceiling check pass, 72 values checked, no violation, exit 0,
no engine error lines. Each base sweep printed the MultiMesh
interpolation warning twice; no change sweep printed it. The
`b14c970` runs gave the same maxima except three counters that moved by
one between runs: Alpine base max view draws 135 (sum 494 against 493)
and Canyon change summed draws with shadows 568 (567 here). During the
change's sweep the Canyon train started and replayed and the Emerald
helicopter engaged, targeted and held, so those visuals were drawn. The
largest per-view growth is 4 draws on Alpine (3 on `b14c970`), where the
flow adds one draw unit; the cabins now move on the race clock instead
of the process clock, so where they are in the maximum frame differs
from base (on base they follow wall time, which is also why base's own
count moved between runs). The rest was not decomposed further. The
largest triangle growth is 756 per view (Stormpeak, the spillway flow).
No ceiling was changed. Frame times from these runs are not reported:
they are not performance evidence on this shared host.

## Captures (agent's reading, not human review)

Taken on the `b14c970` tree (`5abeeb2` changes no rendering or course
code), except the round 2 Metro ship frames, taken on the `f619a05`
change tree. Windowed GL Compatibility (OpenGL 4.1 Metal), 1280 x 720, solo
Practice with the lab driver, chase camera, 4 ticks per rendered frame,
saved at listed route stations (job-local probes; PNGs in
`work/agents/spectacles2/captures/`, git-ignored, not in this change).
Read by the implementing agent only, from the full frames and crops; no
human has looked at them and still frames cannot show motion.

- Alpine waterfall (300, 380, 440 m): the tall ice-blue fall stands left
  of the road; the foam reads as a broken pale column down the edge of the
  water sheet facing the road. Subtle at this distance.
- Alpine cable cars (1460, 1520 m): the cable line crosses overhead with
  a red cabin hanging on each side of the road; under the line only the
  cable shadows show. These are the existing cabins, now on the shared
  clock.
- Canyon turbines (250, 330 m): a bank of cream turbines on the left with
  three-blade rotors at different angles, clearly readable.
- Canyon train (880 to 1330 m, run started at tick 1497 by the human):
  the rail bridge with sheds at both ends crosses ahead; at 1120 and
  1240 m a line of coloured containers is on the deck between the sheds;
  at 1330 m the bridge passes overhead. The train is readable as a train
  at 1240 m, small before that.
- Emerald helicopter (470 to 800 m, engaged at tick 1047): an amber
  helicopter flies ahead above the road at 560 and 680 m, small but
  recognisable; at 800 m it is at the top edge of the frame, partly cut
  off. At 470 m it is not yet in frame (flying in).
- Emerald cascade (2200, 2280 m): the cascade cliff on the left in the
  course haze, with pale streaks on its tiers; low contrast.
- Metro ship: not readable from the chase camera in these runs. A probe
  that saved frames while the ship's centre projected inside the view
  (1164 to 1844 m) and an x-ray copy of the same run (ship drawn without
  depth test) show why: at 516 m and more it is lost in the sunset haze,
  at 383 m (1652 m) it is directly behind the berthed ship's containers,
  and at 261 m (1844 m) it is behind a roadside tree with only a sliver
  of hull visible left of it. Overview cameras (not chase) show it in the
  harbour water.
- Metro ship, round 2 loop (`f619a05` change tree, same probes, same
  settings): its centre was in view from 1168 to 1852 m, 754 to 217 m
  away, a little closer than in round 1 at the same stations. At 1491 m
  (468 m) and 1656 m (334 m) the x-ray copy puts it behind the roadside
  trees and behind the berthed ship's containers; the normal frames show
  no part of it. At 1852 m (217 m) it is in clear view at the left edge of
  the frame, cut by the frame edge: dark hull and the coloured deck
  blocks match the x-ray silhouette, readable as a ship for a moment
  while the car passes. The probe's on-screen filter compared the
  viewport's 1920 x 1080 coordinates with 1280 x 720 bounds, so frames
  with the ship in the right or bottom third of the image were not saved;
  this was so in round 1 too. Sheet:
  `work/agents/spectacles2/captures/sheet_r2_ship.png` (normal against
  x-ray crops), full frames in `captures/r2/` and `captures/r2xray/`.
- Stormpeak spillway (420, 500 m): the dam face on the left shows pale
  streak blocks in its lanes; it reads as water texture more than as a
  flow in a still frame.
- Stormpeak turbines (2300 m): a white turbine on the left with its rotor.
- Riviera sailboats, base against change (2900 m): on base two small
  grey sails on the sea; on the change two clearly readable sails, cream
  and grey, well out on the water. At 3000 and 3100 m no boat is in frame
  on either.

## Review round 2

Two independent checkpoint reviews of round 1 (StepFun: changes
required; DeepSeek: pass with minor findings) and the coordinator's own
check. Applied:

- Metro ship in the quay (important). The coordinator's check
  (`work/agents/cv11/metro_quay_check.py`) found hull corners inside the
  quay from s 596 to 666 m and 0 to 4.6 m of round 1's 666 m loop, up to
  8.57 m deep at s 620.8. Cause: round 1 placed the loop by its water
  check alone, which sampled the centre and four corners of the hull box
  at 72 poses; it never measured distance to the docks, and the raked bow
  lies outside that box. Fixed by moving the loop
  (Metro Sunset, above); the test now checks the whole outline against
  every docks surface and shows the check rejects round 1's constants
  (-9.04 m by the test's own measure). A control run with round 1's
  constants put back in the view fails the test (Tests and labs).
- Riviera sailboats (StepFun): the evidence claimed a check that did not
  exist; the check was added (Riviera Run, above).
- Canyon clearance guard (DeepSeek): it now transforms the actual track
  points over the road instead of adding the deck height to the bridge
  origin.
- Canyon train comment (DeepSeek): the comment, the code and this
  document now agree; the intended look is cars drawn while wholly on the
  bridge, sheds included (the code was already doing this).
- Wind farm triangles (DeepSeek): the landmark record counts the ten
  rotors again; effect on lab digests under Lab digests.
- Landmark geometry digests (DeepSeek): the probe output is saved and
  was rerun on `f619a05` (Lab digests).
- Scenic animation stops at the finish (coordinator): disclosed below as
  a behaviour change and an open owner decision. The clock is unchanged.

Declined, with reasons:

- (StepFun) The pause check does not read MultiMesh instance transforms,
  which the headless dummy renderer does not return. Every pose is a pure
  function of the shared state, and a paused race does not advance the
  state, so the check rests on the state's tick not moving and on the
  node transforms it can read. Not changed; disclosed here.
- (StepFun and DeepSeek) Per-frame Dictionary and Array allocation in
  `loop_pose` and `car_centres`: a few bounded, reference-counted
  temporaries per rendered frame per world, not worth the churn. Not
  changed.

## Behaviour changes and open owner decisions

- Scenic animation now stops at the finish. The shared clock advances
  only on committed ticks, and `RaceWorld.advance_fixed_tick` returns
  once `simulation.state.is_finished` is set (and whenever the flow is
  not racing). So on the results screen the Alpine cable cars, the
  Stormpeak and Canyon rotors, the water flows, the Metro ship and the
  other spectacles hold their last pose. On base the Alpine cable cars
  and Stormpeak turbines ran on their own process clocks and kept
  turning after the finish (the Canyon rotors were static on base).
  Owner decision: keep it (one clock, everything stops together) or keep
  continuous scenery moving after the finish, which would need a
  presentation clock apart from the committed ticks.
- Inherited from part 1 and unchanged: the clock counts committed ticks
  from the start of the attempt, so continuous subjects move on the tick
  grid and stop while paused (`spectacles-riviera-20261206.md`).
- Metro ship readability from the chase camera (Captures, Limits).
- Riviera sailboats at twice the previous scale (aesthetic).
- Canyon rail bridge: parked freight cars removed, portal frames and
  sheds added (Limits).

## Limits

- Metro's ship floats in the harbour water as required and now keeps
  clear of the docks, but from the chase camera it shows only briefly:
  in round 2's probe, once at 217 m at the edge of the frame; further
  out it is in the haze or behind the berthed ship and roadside trees.
  The recipe's staging place, 200 m left of the approach, is dry land in
  CourseHorizon. Readability stays an owner decision: a fresh sight
  study for another loop, opening the view (trees, berth), or accepting
  it as distant set dressing.
- Canyon's rail bridge changed: the three parked freight cars on the
  deck are gone, the posts on the track centre became portal frames, and
  two sheds were added. The bridge stays inside its authored footprint
  and clearance.
- Riviera's boats are twice the previous scale (an aesthetic choice).
- Flows read as subtle texture in still frames; motion was checked by
  tests and the shared clock, not by a person watching.
- Captures are solo 1280 x 720 chase views; no four-player split-screen
  capture of the spectacles and no human review or playtest.
- The tracking helicopter is exercised by one human in a real race; more
  humans and target hand-over are covered by the state's unit tests.
- The warning reproduction used a lab-driver probe at real pace, not a
  human session. The test's interpolation check is headless (it inspects
  the interpolation mode); the warning itself only shows with a real
  renderer.
- The new world test and part 1's Riviera world test leak RaceWorld audio
  objects at exit (surfaced, not fatal).
- Run only on round 1's `b14c970` trees and not repeated with round 2's
  code: the captures other than the Metro ship, the five-course warning
  runs, the headless inventory print, the intentional-failure control and
  the direct landmark and test runs listed under "Tests and labs" (in
  round 2 those landmark labs passed in both registries and those five
  tests passed in `ci.sh all`). Round 2 changes no Alpine, Emerald, Stormpeak or Riviera
  code; the Canyon changes are the clearance guard, comments and the wind
  farm record's triangle count, and the Metro change moves the ship's
  loop.
- No Android build. No frame-time or memory claim.

## Coordinator verification and review

The coordinator checked round 1 (diff sha256 `190fa382...`) on a fresh
`git archive f619a05` (`work/agents/cv11/`) and round 2 (diff sha256
`47e2c4b9...`, built on `f619a05`) on a fresh `git archive 659240a`, main
after control remapping, where it applies with line offsets only in
`race_world.gd` (`work/agents/cv12/`). Both runs used private `TMPDIR`
and XDG paths, with base tests and traces in a second base tree holding
only the new test, so each base lab run's scratch copy is an unmodified
main.

Round 2 on `659240a`:

- `tests/presentation/test_course_spectacles_world.gd`: 29 checks with 12
  failed on base, 100 with 0 failed with the change. A third tree, the
  change with round 1's Metro loop constants restored, fails exactly one
  check: "the hull keeps 15 m from every docks mesh all the way round
  (least -9.04 m at 168/180)". `test_riviera_spectacles_world` (35),
  `test_course_spectacle_state` (144), `test_lod_visibility` and
  `test_course_scenery_fit` pass on base and change. No script or parse
  errors;
- the seat-assists trace probe, four runs on each tree: identical on base
  and change, kinematic (`fe43ed06...`, `abb5aa62...`) and Jolt
  (`5942ca53...`, `2f48b9ca...`);
- `tools/release_package/run_tests.sh`: PASS; `ci.sh all` on the
  change: PASS, tooling self-test 344 of 344 cases, 47 tests; `labs
  --tier fast` on the change: PASS, 118 labs;
- 37 fast and extended registry labs covering RaceWorld, the five
  courses' landmarks and content, four-view budgets, Jolt races and the
  race modes (`work/agents/cv12/reg.list`): PASS on base and change, and
  every compared output digest is identical (`digest-compare.txt`, 45
  entries, none different);
- the four-view budget lab on all six courses, with `--fullscreen`
  (`race_world_budget_entry.gd`, 72 ceiling checks): no violations on base
  or change;
- a 40 s `riviera_run` race counting Godot's MultiMesh interpolation
  warning (`work/agents/cv12/warn_race.gd`): 3 on base, none with the
  change.

Round 1 on `f619a05` gave the same test and trace results (27 checks with
12 failed on base, 94 with 0 with the change) and a passing 37-row base
registry; its change-side lab runs were stopped once round 2 was due.

The coordinator also measured the Metro loops in plan view
(`work/agents/cv11/metro_quay_check.py` and `metro_quay_check_r2.py`;
hull box and raked bow against the quay box X -20 to 6, Z -60 to 60 in
the docks frame): round 1's loop put hull or bow corners inside the quay
for about 70 m of its 666 m, up to 8.6 m deep on the last turn; round 2's
loop keeps every corner at least 19.1 m from the quay and berthed ship.

StepFun step-5 and DeepSeek v4 pro reviewed both rounds
(`review/implementation/spectacles-courses-step-20261208.md`,
`review/implementation/spectacles-courses-deepseek-20261208.md`).

- Round 1: DeepSeek passed with six minors; StepFun required changes.
  Applied (important, StepFun): the Metro ship cut through the docks quay
  and the test checked only water, not the docks (confirmed and measured
  by the coordinator as above). Applied (minor): the full hull outline in
  the test (StepFun); a sailboat check behind the evidence's claim
  (StepFun); the Canyon clearance guard on transformed track points, the
  Canyon visibility comment, the wind farm record's rotor triangles and
  the saved landmark digest probe output (DeepSeek); and, from the
  coordinator's own reading, the disclosure that scenic animation now
  stops at the finish, where on base the Alpine cable cars and Stormpeak
  turbines kept turning. Declined: the pause check cannot read MultiMesh
  instance transforms headlessly (the poses are pure functions of the
  state, which a paused race does not advance), and the per-frame
  Dictionary and Array temporaries in `loop_pose` and `car_centres`
  (bounded, reference-counted).
- Round 2: both passed with minors only, which ends the cycle. Declined
  and open: the Metro depth check treats a missing land triangle as deep
  water, and CourseHorizon culls land more than 0.5 m under the sea, so a
  shallow-water regression between 0.5 and 1.3 m would pass (StepFun; the
  current loop is far offshore); the moving ship is about 3% longer than
  its berthed sister, which the docks group scales along its length; the
  plan-view docks check misses an edge-only crossing with no corner
  inside, which the 15 m margin and 1 m sampling make harmless; and the
  Canyon guard compares the deck with the road-centre height across the
  road's width (DeepSeek; the test measures the real clearance, 24.77 m).
