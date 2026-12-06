# Spectacle review — work/agents/spectacles/fix.diff vs bfe2ee8

Reviewed: fix.diff (landmark_builder, new CourseSpectacleState + RivieraSpectacles,
RaceWorld wiring, two test suites, evidence doc) against the patched tree at
work/agents/sp-integrate/source/ on dd29a99. Read-only; no Godot run. Checked
against docs/GAME_DESIGN.md:150 and :152 (read verbatim), the diff, the tree,
probes/ and logs/, and captures/final/ PNGs. The source tree differs from the
base archive in exactly the diff's files (verified with diff -rq).

## Design rules — checked against code

- Scenery, never a hazard: the view builds meshes only; the world test asserts
  no CollisionObject3D/CollisionShape3D under it ("own no collision" check).
- Valid route progress: entry = human, racing, no recovery-generation change,
  (lap, progress) crossing trigger_from_s forward — course_spectacle_state.gd:348
  (_collect_requests), :372 (_crossed). AI and non-racing cars excluded; a reset
  is never an entry; car memory starts empty so the first tick after build or
  reset cannot phantom-cross.
- Cooldown, no per-camera flicker/restart: runs keyed to committed ticks
  (:386, :410; ready = completed AND start+cooldown). Build refuses
  cooldown < the 2 s coalesce window.
- Simulation owns state, cameras render: RaceWorld advances it once per
  committed tick (race_world.gd:1388 in advance_fixed_tick, :1875), reads only;
  _process presents once per frame for the whole world (race_world.gd:1477),
  never per camera; the four-view test asserts shared world_3d, one aircraft.
- Once per lap: _accept_request (:379) keys on (subject, participant, lap).
  Lap wrap, re-cross after reset, and reset onto a zone at the line are tested.
- Coalesce/queue: within exactly 2 s inclusive (:400); later requests queue one
  replay (queue/merge :403-405); replay starts when ready (:392-394). Window
  boundary, queue-then-merge and replay-at-completion (cooldown < duration)
  tested.
- Tracking follows the leading human: furthest racing human by (lap, progress,
  ID) in range (:420-464); hold for cooldown, retarget on return, release
  after; trailing humans take over; a lap-ahead human leads. Tested. No
  tracking renderer yet (evidence says so).
- Never player-1-tied: requests sorted by participant ID; the world test has
  player 2 start the aircraft while player 1 waits.
- All cameras see the same event: the state takes no camera input; 0/1/4
  readers give identical snapshots and timeline SHA.

Edge cases probed: same-tick order independence; refused ticks leave state
untouched (:204-213 validates before `_tick += 1`); restart resets state
(race_world.gd:1322-1325); pause stops committed ticks and the clock; finish or
withdraw sets racing=false; 4 humans over 18,000 ticks. Negative progress
cannot occur — RaceState itself requires non-negative progress_m
(race_state.gd:2180) — so the defensive "stop spectacles on refused tick"
path (race_world.gd:1890-1896) never fires in practice and the race continues.

## Determinism and rendering

Pure state: no nodes, wall clock or RNG; events chained into a SHA-256 over
sorted-key JSON (:472). Sample order cannot affect results. Render
interpolation is view-side only: present(offset) with offset in (-FIXED_DT, 0]
(race_world.gd:1902); run_elapsed_s and phase_at clamp to >= 0 so nothing
flickers at run start; a paused or finished race presents offset 0. Committing
is untouched — see probes.

## Simulation, replay, ghosts, results

Nothing in the diff writes to the simulation. Evidence verified from logs:
cosmetic race lab trace SHA 7b75e0fd...f3392 identical on base and patched
(logs/cosmetic-*.log); 5,400-tick probe chains identical kinematic
fe43ed06...c3c164 and Jolt d0cb0fc2...a969ac (logs/trace-*.log; probes/
trace_probe.gd digests state, telemetry, runtimes and Jolt body transforms),
with the spectacle start/complete events logged alongside and no digest change.

## Geometry

No colliders; aircraft underside exactly clearance_m (60.0) above the crossing
road (logs/summary-final.log) — far above any car or jump. Flags at 14.0 m and
spectators at 12.5 m left, outside the widest road (10 m half-width); stand
front edge at the authored offset; boats 160 m offshore, clamped inside the sea
vista's water. Captures (plane_5s, fans_side, boats_end) match the evidence.

## course_landmark_builder.gd

Only attaches three keys (resolution, frame_table, recipe_spectacles) to the
build result. Only RaceWorld consumes them (race_world.gd:436-438); the other
caller (tests/course/test_lod_visibility.gd) reads existing fields. No digest
covers this dict (the scene digest comes from CourseInstance).

## Tests can fail

Both suites count checks, have a MIN_CHECKS floor and a --intentional-failure
probe that must flip exit 1; logs confirm 144/0 plus a 145/1 failed-control
run, 33/0, and a failed control on unpatched bfe2ee8 (logs/unit-*.log,
world-*.log). Coverage matches the claimed rule list.

## Minor

1. riviera_spectacles.gd:448-451 — the regatta containment check tests only the
   four corner points; each turn bulges up to 50 m past the leg ends along the
   leg direction. The endpoint z-clamp (:435) budgets exactly radius+margin, so
   z stays at the margin, but a leg with an x-component can push a turn past
   the checked x bound. Current geometry passes and captures show boats in
   water; the evidence's "60 m margin" claim is slightly stronger than the
   check guarantees.
2. riviera_spectacles.gd:596-618 — _sea_level_for couples to the landmark
   builder's internal pose convention via a comment only; a builder change
   would silently misplace the waterline rather than refuse.
3. race_world.gd:1850-1873 — a spectacle build failure (scenery data) aborts
   the whole race setup, like landmark failures; if only the Riviera view build
   fails, _spectacle_state stays set and keeps advancing with no view.
4. race_world.gd:1902 — _spectacle_render_offset calls flow.snapshot() every
   rendered frame; small per-frame allocation in a hot path.
5. State test _test_camera_count_independence exercises only pure getters, so
   it can fail only if a read mutates state — nearly tautological, though it
   pins the contract.
Verdict: PASS — no important findings; five minor notes above.
