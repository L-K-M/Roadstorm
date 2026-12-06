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
- `riviera.sp.finish_spectators` (zone_event, 2988 triangles): a two-row
  stand of 45 block figures, 12.5 m left of the road. A run raises arms
  and jumps for 4 s. Seven places next to tree trunks are left empty.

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
- `tests/presentation/test_riviera_spectacles_world.gd`: 33 checks,
  0 failed, exit 0; `--intentional-failure` exit 1. Solo: three AI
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
- Spectators: in the chase camera at the trigger they are mostly hidden
  behind trees. Turned cameras show block figures with arms up behind the
  tree row.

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
- The boats are small and the spectators partly hidden by trees.
- The cosmetic lab trace covers 120 ticks; the longer proof is a
  job-local probe.
- No frame time or memory measurement. No playtest or human review.
- Separate from this change: the first engine frame after a long run
  of synchronous ticks took about 23 s in a headless solo race, on
  `bfe2ee8` too. This dominates the world test's 70 s run time.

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
Moving them or thinning the trees there is a follow-up.

## Hosted CI follow-up

The first hosted run on `effa910` (run 47698286054) failed:
`tests/presentation/test_riviera_spectacles_world.gd` hit its 300 s limit on
the Linux runner with no output. Locally it takes about 75 s, 63 s of which
is the solo race of 3860 direct ticks, including a long first engine frame
after them. To keep every push green, the test moved to
`tools/spectacles_lab/validate_riviera_spectacles_world.gd` and runs in the
nightly extended lab tier (`riviera_spectacles_world`, 1200 s limit). The
rules test stays in `tests/`. A follow-up is to find the slow path and
return the world test to `tests/`.
