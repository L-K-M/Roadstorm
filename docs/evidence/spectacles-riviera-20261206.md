# Shared spectacle state and Riviera spectacles (J59 part 1)

PLAN M7.4 and M5.1. Base: main `bfe2ee8`. This change adds a shared,
simulation-owned spectacle state for every course and renders Riviera
Run's four authored spectacles from it. Other courses keep their current
scenery. No human has reviewed the captures or played the result.

## Shared state

`src/course/course_spectacle_state.gd` (`CourseSpectacleState`) is a
pure `RefCounted` rules object built from the resolved J35 spectacle
records. It has no nodes, files, wall clock, RNG or physics. RaceWorld
advances it once per committed simulation tick, right after recovered
poses are snapped, with one sample per participant: human or AI, racing,
committed lap, valid in-lap progress and recovery count. A refused tick
leaves the state unchanged; RaceWorld then reports the error, drops the
state and hides the view, and the race continues.

How each GAME_DESIGN rule (Courses, spectacles) is enforced:

- Scenery, never a hazard: the Riviera view owns no collision objects,
  and every piece sits outside the driving space (see below).
- Trigger from valid route progress: an entry is a human, racing car
  whose (lap, progress) moves forward across `trigger_from_s` on a tick
  with no recovery. AI cars never enter. A reset is never an entry, even
  when it lands inside the zone.
- Cooldown, no flicker or restart per camera: runs are keyed to the
  simulation tick, start once, and replay only after completion and
  cooldown. Cameras never touch the state.
- Simulation owns the state: one instance per race world, created in
  RaceWorld setup and reset with each attempt.
- Three modes: continuous (phase from the race clock), zone_event and
  tracking, read from the resolved records and checked on build.
- Once per lap per human: each human may request a zone_event once per
  lap.
- Coalesce within 2 s, at most one queued replay: a request joins a run
  that is still playing and started at most 2 s earlier; otherwise it
  becomes the one queued replay or merges into it. The queued replay
  starts when the run has completed and the cooldown has passed, so a
  trailing human's request is always served by one run and never
  dropped.
- Tracking follows the leading human in its zone: the target is the
  furthest racing human (lap, then progress, then participant ID) inside
  the subject's range. With nobody in range it holds the last target for
  the cooldown, retargets if a human returns, then releases.
- Not tied to player 1: requests are ordered by participant ID only, and
  any human may start, queue or be tracked.
- All cameras see the same event: the view is one node tree per world,
  updated by the world after each tick and frame, never per camera.
  Split-screen panels share that world.

Labelled choices where the design is silent (owner-reversible):
cooldown counts from a run's start; coalescing only joins a run that is
still playing; a tracking subject's zone is its range and its trigger
only engages it; the clock counts committed ticks from the start of the
attempt, so continuous subjects move on the grid and stop while paused.

Determinism: the state only reads committed simulation values and writes
nothing back. Each event is also chained into a timeline SHA-256.

## Riviera renderers

`src/course/riviera_spectacles.gd` builds original procedural low-poly
meshes from the same resolution and frame table as the landmarks. It
has no text, markings or brands. Build refuses unknown Riviera IDs and
a kind, mode or side mismatch.

- `riviera.sp.aircraft_crossing` (zone_event, 340 triangles): a small
  high-wing aircraft with a spinning propeller. It crosses the
  acceleration straight on a 351.7 m path, with its underside 60 m
  above the crossing road. It is hidden when idle and lasts 7 s.
- `riviera.sp.marina_flags` (continuous, 972 triangles): 9 cream poles
  and 27 flag segments, 14 m left of the road, waving on the race clock.
  Poles shift up to 5 m, or are skipped, to clear roadside trees (none
  needed on the current tree layout).
- `riviera.sp.offshore_sailboats` (continuous, 336 triangles): 4 boats
  on an 864 m loop, about 9.6 m/s. The loop is inside the sea vista's
  water, with a 60 m margin, beside the cliffside and sea-view sections.
- `riviera.sp.finish_spectators` (zone_event, 3408 triangles): a two-row
  stand of 52 block figures, 12.5 m left of the road. A run raises arms
  and jumps for 4 s. RaceWorld clears the roadside trees in front of the
  stand (round 2, below); before that, 7 places next to tree trunks were
  left empty and 45 figures remained.

`course_landmark_builder.gd` now also returns the resolution, frame table
and recipe spectacles. Riviera's landmark geometry, terrain generators
and `riviera_run.json` are unchanged.

## Checks (local, M4 Max, Godot 4.7.2 pinned)

- `tests/course/test_course_spectacle_state.gd`: 144 checks, 0 failed,
  exit 0; `--intentional-failure` exit 1. It covers build from all six
  courses, refusals, AI and non-racing cars, once per lap, reset is not
  an entry, coalesce/queue/merge, four trailing humans over 18,000
  ticks, same-tick order, tracking leader/hold/release, continuous
  phase, 0/1/4 readers and the real Riviera aircraft.
- `tests/presentation/test_riviera_spectacles_world.gd`: 33 checks in
  round 1, 35 since round 2, 0 failed, exit 0; `--intentional-failure`
  exit 1. Solo: three AI
  crossings start nothing. The human's crossing starts the aircraft on
  that tick. A real reset into the zone, and a reset back followed by a
  second crossing in the same lap, request nothing. Four-view local
  race: one aircraft node in the world all four viewports share. Player
  2 starts it while player 1 waits. Its pose 90 ticks in equals the solo
  pose, (812.329, 62.61, -381.393).
- On unmodified `bfe2ee8` with only the two tests added, `ci.sh test`
  fails both (engine errors: `CourseSpectacleState` not found). The
  other 23 of the 25 selected checks pass. Exit 1.
- Riviera landmarks lab 53/0, Alpine cable car lab 184/0, Stormpeak
  turbine animation 26/0, recovery pose snap 5/0: each exit 0, no
  engine error lines.

Trace unchanged:

- Cosmetic race integration lab on Riviera (the default event, Jolt,
  8 cars, 120 ticks): trace SHA-256 `7b75e0fd...f3392` on both base and
  patched, 156/18 checks, failure control exit 1.
- A job-local 5,400-tick Riviera probe digests race state, telemetry,
  car runtime and Jolt bodies every 600 ticks. Base and patched chains
  are identical: kinematic `fe43ed06...c3c164` (aircraft and spectators
  both ran) and Jolt `d0cb0fc2...a969ac` (aircraft ran).

## Captures

Windowed GL Compatibility (OpenGL 4.1 Metal), 1280 x 720, solo Practice
with the lab driver. 13 PNGs in `work/agents/spectacles/captures/final/`
(git-ignored, not in this change). Read by the implementing agent only:

- Aircraft at 1, 3 and 5 s in the chase camera: a small light plane
  crosses ahead from right to left. It is a speck at 1 s and recognisable
  with wing and fin colours at 5 s.
- Flags: a row of coloured flags on cream poles along the marina,
  between the roadside trees, from the chase and a left-turned camera.
- Sailboats: from left-turned cameras only, one or two small boats far
  out on the sea vista, with greyish sails. They are hard to see at
  racing speed.
- Spectators: in the chase camera at the trigger they were mostly hidden
  behind trees. Turned cameras showed block figures with arms up behind
  the tree row. Round 2 clears those trees; see its before and after
  captures.

## Other courses (follow-up)

The shared state already builds subjects for every course and all three
modes, but only Riviera renders from it:

- Alpine waterfall flow and cable cars (continuous). The cable cars keep
  their own `_process` clock.
- Canyon turbines (continuous) and freight train (zone_event).
- Emerald helicopter (tracking) and cascade flow (continuous).
- Metro cargo ship (continuous).
- Stormpeak spillway and turbines (continuous). The turbines keep their
  own clock.

## Limits

- No renderer for the helicopter, train, ship, water or cable car
  subjects yet. Tracking is unit-tested but not seen in a race.
- Recovery only moves a car back, so a reset carrying a car forward
  across a trigger is covered by the rules test only.
- The boats are small.
- The cosmetic lab trace covers 120 ticks; the longer proof is a
  job-local probe.
- No frame time or memory measurement in round 1 (round 2 adds frame-time probes; see below). No playtest or human review.
- The long first engine frames after many direct ticks are explained in
  round 2: a test-harness effect, not a production one.

## Integration and reviews

Coordinator integration check: a fresh `git archive dd29a99` with the diff
applied and its own `config/name`. The rules test passed 144/0 and its
`--intentional-failure` run exited 1 (145 checks, 1 failed). The world test
passed 33/0 and its failure control exited 1. The Riviera landmarks lab, the
cable car and turbine animation labs and `test_recovery_pose_snap.gd`
passed. The cosmetic race lab passed 156/0 (on) and 18/0 (off) with race
trace SHA-256 `7b75e0fd...f3392`, the same as before the change. `ci.sh all`
passed with 25 test checks, and the fast lab tier passed 111/111. The
RaceWorld course lab failed its known `missing_selection` negative control
(1 of 272), as on main.

StepFun (`review/implementation/spectacles-riviera-step-20261206.md`) and GLM
(`review/implementation/spectacles-riviera-glm-20261206.md`) found no
important issues. Recorded minors, not changed:
- `snapshot()` omits per-car crossing memory and the tracking target's lap
  and progress, so its hash cannot detect divergence there; the rules are
  deterministic by inspection and by the timeline tests.
- The regatta containment check tests the four corner points, not the arc
  extrema, so the 60 m water margin is not strictly guaranteed for legs with
  an x component. Current boats sit well inside the water.
- `_sea_level_for` relies on the landmark builder's pose convention by
  comment only.
- If only the Riviera view build failed, the state would keep advancing
  without a view; a view build failure today aborts race setup like a
  landmark failure.
- `_spectacle_render_offset` takes a flow snapshot every rendered frame.
- No direct tests for pause, finish, withdrawal, rematch, or the flag, boat
  and spectator views; the camera-count test checks pure getters.

The finish spectators are mostly hidden by the roadside trees from the chase
camera at the trigger, so they do not yet meet "visible at racing speed".
Moving them or thinning the trees there is a follow-up. (Addressed in round
2 below.)

## Hosted CI follow-up

The first hosted run on `effa910` (run 47698286054) failed:
`tests/presentation/test_riviera_spectacles_world.gd` hit its 300 s limit on
the Linux runner with no output. Locally it takes about 75 s, 63 s of which
is the solo race of 3860 direct ticks, including a long first engine frame
after them. To keep every push green, the test moved to
`tools/spectacles_lab/validate_riviera_spectacles_world.gd` and runs in the
nightly extended lab tier (`riviera_spectacles_world`, 1200 s limit). The
rules test stays in `tests/`. A follow-up is to find the slow path and
return the world test to `tests/`. (Addressed in round 2 below.)

## Round 2 (base `0d73387`)

### Why the frame after many direct ticks stalls

Job-local probes on `0d73387` (the same on `9240960`), headless solo
Riviera race, ticks committed by script with race physics and process
callbacks off:

- 2,000 ticks without an engine frame: the next two frames take 9.5 s
  and 8.9 s. 3,700 ticks: 30.3 s and 27.4 s. The cost grows roughly
  with the square of the tick count, and the third frame is normal.
- The time is not physics or script processing. Frame markers (on
  `9240960`, 2,000 ticks) show every
  `_process` call of that frame, then nothing until the next frame's
  first physics step; all eight physics steps then finish within the
  same millisecond.
- With the race's audio torn down first, the two frames take 79 ms and
  65 ms. With one engine frame every 60 ticks, at most 11 ms. Turning
  physics interpolation off does not help.
- Without any game code: one playing `AudioStreamPlayer` with
  `volume_db` set 20,000 or 40,000 times within one frame makes the next
  two frames take 0.75 s and 0.71 s, or 2.9 s and 2.9 s. 40,000
  `pitch_scale` writes cost nothing.

So Godot settles `volume_db` writes over the following two frames, at a
cost that grows with the square of their number. The engine source was
not read. The race's audio sets player volumes on every committed tick
(`AudioMixPlayer` commits its 16 voices; `_sync_audio_state` sets the
music volume).

This does not reach real races. Ticks come only from
`RaceWorld._physics_process`: at most `Engine.max_physics_steps_per_frame`
per frame (8; the project does not change it), and the writes are
settled every frame. In a probe on that path with the lab driver:
- 4 s of racing: worst frame 13 ms, at most 1 tick per frame.
- After a 3 s main-thread hitch: 8 ticks in the next frame, worst frame
  17 ms.
- After a 3 s pause and resume: worst frame 14 ms.

Focus loss pauses RaceWorld, so no ticks pile up. No production change
was made. A possible follow-up is to write a player's volume only when
it changes.

The horizon's one-time build is part of setup, before any frame is
timed. The probes ran on `0d73387`, so its draws and triangles are
included.

### World test back in `tests/`

The world test is `tests/presentation/test_riviera_spectacles_world.gd`
again. Its `labs.list` row and `tools/spectacles_lab/` are gone. Every
tick goes through `_step`, which lets one engine frame pass after at
most `Engine.max_physics_steps_per_frame` ticks, the real-race bound.
Race physics and process callbacks stay off, so these frames never
advance the race. Phase lines show where a run stops if it hits its time
limit.

Its results match the slow version exactly:
- solo start tick 3205;
- both poses (812.329, 62.61, -381.393);
- local start tick 1509, started by `local.p2`;
- solo timeline SHA-256 `36874d1a...`.

Wall time is 26.2 s on `0d73387` (M4 Max), down from about 75 s.

### Finish spectators visible from the chase camera

RaceWorld now builds the course landmarks before the bake. On Riviera it
passes a new `CourseTreeGenerator` option, `tree_clearings`: inclusive
station spans per side with no trees. The span is the spectators' side
from 40 m before the stand to its end, 3468.4 m to 3600.0 m. That
removes the 11 left-side trees from 3480 m to 3600 m (602 trees become
591). All 52 stand places are now used.

Trees outside a clearing keep their exact placement, because the
per-tree hash depends only on the station index. The default is no
clearings. Recipe overrides cannot set the option: it joins the
section-selection keys, so the scenery schema parity check still holds.

What the clearing changes, and what it does not:
- Gameplay: trees own no collision, so nothing changes. A 5,400-tick
  Riviera trace probe gives identical chains on base and source:
  kinematic `fe43ed06...c3c164` and Jolt `d0cb0fc2...a969ac`, the same as
  at `bfe2ee8`. The cosmetic race lab trace SHA-256 is `7b75e0fd...f3392`
  on both, with 156/18 checks.
- Scene digest: RaceWorld's course scene digest changes for Riviera only,
  from `11d55365...4fc7b53` to `fe28c440...6ebeb1c`. The other five
  courses are identical.
- Lab bakes: plain bakes in the course look, scene baker and four-view
  budget labs are unchanged. The budget lab's Riviera keeps those 11
  trees and, as before, has no spectacle view.

Sight from a chase-height eye, 6 m behind and 2.5 m above the route
centre: the count of heads (1.6 m above each stand place) not hidden by
any baked trunk or canopy, measured with a job-local probe and in the
world test.

| Eye station | Before (heads in sight) | After (heads in sight) |
|---|---|---|
| Trigger, 3439.75 m | 2 of 45 | 52 of 52 |
| 100 m before the trigger | 1 of 45 | 48 of 52 |

Captures: windowed GL Compatibility (OpenGL 4.1 Metal), 1280 x 720, real
chase camera, lab driver, at 3340, 3420, 3445, 3470, 3495 and 3520 m.
They are in `work/agents/spectacles/captures/r3-before/` and
`r3-after/` (`fans_a` to `fans_f`, not in this change). Read by the
implementing agent only:
- Before: at 3445 m and 3470 m no figure is visible; at 3495 m a few
  appear between trunks at the left edge.
- After: at 3445 m a distant band of figures sits near the vanishing
  point, and at 3470 m it is a clear coloured row. At 3495 m and 3520 m
  the cheering crowd, arms raised, lines the left side. The left tree row
  visibly ends before the stand.

The world test gains two checks: no stand place is left out for a tree,
and every head is in sight from the eye at the trigger. On unmodified
`0d73387` the updated test does not parse, because the new
`spectator_bases()` and `trees()` accessors are absent; the probe
numbers above are the before state. `spectator_bases()` exists because
the MultiMesh readers return identity transforms under the headless
dummy renderer.

### Round 2 checks on `0d73387` (local, M4 Max)

- World test: 35 checks, 0 failed, exit 0, 26.2 s; with
  `--intentional-failure`, exit 1 (36 checks, 1 failed).
- Rules test: 144 checks, 0 failed, exit 0; with
  `--intentional-failure`, exit 1.
- Course generators scenery lab, with the new clearing and refusal
  checks: 2143 checks, 0 failed.
- Course generators lab: 1575 checks, 0 failed.
- Course scenery source lab, including the override key parity check:
  341 checks, 0 failed.
- Course scene baker lab: 1721 checks, 0 failed.
- Riviera landmarks lab (with horizon checks): 67 checks, 0 failed.
- Alpine cable car lab 184/0, Stormpeak turbine animation 26/0,
  recovery pose snap 5/0.
- All exit 0, with no engine error lines.
- `ci.sh all`: pass, 26 test checks, including both spectacle tests. The
  fast lab tier: pass, 111 of 111 labs, runner proof passed. Both ran on
  this tree before the last edit to this document.

## Round 2 integration and reviews

Integrated by the coordinator on main `e7804db` (the worker's base was
`0d73387`; the intervening commits add the owner decision record and the
learning lab fix, with no overlap).

Coordinator checks on a fresh `git archive 6cdd07a` tree with the round 2
diff applied:
- `ci.sh all`: PASS, 26 test checks, both spectacle tests included.
- `ci.sh labs --tier fast`: 110 of 111 on the first run. The failure was
  `support_ground_adapter` on a Jolt "job system exceeded the maximum
  number of jobs" engine warning while the host ran about eight other
  Godot jobs; this change does not touch it, and two reruns passed.
- Extended rows `riviera_landmarks`, `course_scene_baker`,
  `course_scene_instance`, `cosmetic_race_integration` and
  `riviera_style_race_world`: all pass.
- `race_world_course_selection` (then quarantined): 272 checks, only the
  known `missing_selection` failure.
- World test with `--intentional-failure`: exit 1, 36 checks, 1 failed.

Reviews (`review/implementation/spectacles-r2-{step,deepseek}-20261207.md`):
- StepFun: no important findings. Minors: the race applies the audio mix
  twice per committed tick (deferred, together with writing a volume only
  when it changes); `captures/r3-before/fans_a.png` and `fans_b.png` are
  byte-identical countdown frames although the capture log labels them as
  different stations, so the visibility conclusion rests on `fans_c` to
  `fans_f`; the stale round 1 limits wording (corrected above); the
  four-view budget lab's comment that it builds Riviera as RaceWorld does
  is no longer true (left to the four-view budget job, which owns that
  lab).
- GLM: two attempts stopped before writing any finding, a reviewer
  integration failure. Its partial notes asked whether the tree clearing
  replaces a course's own tree options in the bake; it does not, because
  RaceWorld passed no tree options before this change. DeepSeek
  (`deepseek-v4-pro`) took the second review instead.
- DeepSeek: no important findings. Minors: the new sight checks cannot be
  shown failing on `0d73387` because the test does not parse there (the
  before state rests on the sight probe); the minimum check count does not
  prove trees exist (declined: the scene digest pins the tree set); the
  sight probe uses a 0.3 m trunk radius where the test and generator use
  0.28 m; older evidence documents cite Riviera's previous scene digest
  `11d55365...` as historical values. It could not view the PNG captures.
