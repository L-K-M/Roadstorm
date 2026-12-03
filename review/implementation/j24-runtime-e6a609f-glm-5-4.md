# Independent checkpoint review: e6a609f "Attach the optional Jolt race runtime"

- Candidate: `e6a609f6b601a19b52fb663b31b5f1381f0bc2bc` (tree `891d7a6de902a7c34979f626f06f975b4ab046b0`), one commit on base `2e735f4503f82b7657d2bd3d9a3e4f95bc4d3d70`.
- Scope: only the optional Jolt runtime paths added by e6a609f (`src/race/race_jolt_backend.gd`, the Jolt branches of `src/presentation/race_world.gd` and `src/race/race_simulation.gd`, the `RaceMotionTick` fast path, the `RaceReplay` refusal, `tools/race_backend_runtime_lab/`, `docs/evidence/j24-runtime-backend-20261203.md`).
- Reviewer route (actual): Pi coding agent 1.7.0, `PI_MODEL=glm-5.4`, `PI_PROVIDER=zai`, `PI_REASONING_LEVEL=high`, session `01a23dac-b1c1-75df-a667-99b6e2468bd3`. Model id `glm-5.4` ("GLM-5.4") through Pi's built-in `zai` provider, OpenAI-compatible completions API at `https://api.z.ai/api/coding/paas/v4` (Z.ai Coding Plan, API-key auth). Not through OpenCode, Mistral Vibe or OpenRouter.
- Method: read every candidate file via `git show e6a609f:<path>`; extracted `git archive e6a609f` into `./source/` under this directory (no checkout, no clone, no worktree). Nothing in the shared checkout was edited, staged or committed. All Godot runs used the private archive, private `HOME`/`TMPDIR`/XDG dirs and a private lock. No GUI, no optimizer, no production or hardware claims.
- Engine: `/Applications/Godot.app/Contents/MacOS/Godot`, `4.7.2.stable.official.ed1daf0bf`, sha256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf` (matches `tools/toolchain/pin/checksums.txt:15`). Host load during runs 3.0-6.5 on 14 cores; timing numbers below are host-local.
- Note: the shared checkout's HEAD moved from e6a609f to `6ad623e` during this review and carries an unrelated modified tracked file from other work. e6a609f remains in main's history; everything below is pinned to the exact SHA through the private archive.

## Verdict: changes required

The opt-in backend is correctly fenced off from the default kinematic game, the committed lab passes 30/30 plus its negative control, and the "no forward progress from a recovery" invariant holds for all eight cars. Three defects remain inside the candidate's own 1500-tick lab window, none declared as a gate:

1. The invalid-world recovery has no bound across ticks. In the committed scripted run every AI car reaches about 399 m on Riviera and then loops refuse/recover/hold for the rest of the run without progress, without DNF and without an error. The lab's only liveness check is participant status ACTIVE, so it reports nothing. The evidence file describes this as "202 invalid-world recoveries" and lists "recovery frequency" as open; that understates a liveness failure.
2. Root cause of 1: the hull's 0.03 m ground clearance and the exact (`margin = 0`) endpoint overlap refusal are incompatible with the baked road mesh, whose relief under the flat 1.8 x 3.8 m hull reaches 0.035-0.039 m from station ~400 m (bank ramping toward 6 degrees plus tessellation sawtooth). Normal driving on a straight, flat, 16 m wide section is refused as "accepted endpoint hull overlaps static geometry".
3. The route projection bound stays at its 4.0 m default while Riviera is 16 m wide: a car placed on the road 5 m or 7 m from the centreline (grounded, legal for `_road_lateral` ±7.1 m) is recovered as invalid-world on the next tick and teleported to the centreline. Half of the road surface is unusable in Jolt mode.

One evidence gap: the README and evidence file say the lab covers rematch; `runtime_lab.gd` contains no rematch call. I ran the Jolt rematch path privately (two consecutive rematches in one world) and it worked, so this is a coverage and documentation defect, not an observed code failure.

Minimum to pass: disclose the AI stall and add a liveness check to the lab (for example, no car recovers more than K times at one station, or every ACTIVE car advances over the last N ticks); add a committed Jolt rematch case or drop the claim; fix or explicitly declare the clearance-versus-mesh and 4 m-versus-16 m limits as experimental gates. Nothing here blesses the backend for production; M4B stays blocked as the evidence file says.

## Findings, ranked

### F1 (important, defect, undeclared): AI field stalls in a non-terminating recovery loop at ~399 m

Anchors: `src/race/race_jolt_backend.gd:484-502` (`_recover_invalid_world`, 12-tick hold at `:499`), `:136-162` (`place_on_route`, fallback to `last_safe_transform` at `:156-161`), `:219-229` (pre-tick projection recovery), `:295-327` (per-tick recovery loop, bound only by `MAX_INVALID_WORLD_RECOVERIES_PER_TICK` at `:26`), `tools/race_backend_runtime_lab/runtime_lab.gd:195` (status-only liveness check), `docs/evidence/j24-runtime-backend-20261203.md:14-15,21`.

Observed (same scripted input as the committed lab, no injected displacement; `review-refusals.log`, `review-projection.log`, `review-allcars.log`):

- 202 invalid-world recoveries = 160 pre-tick route-projection recoveries + 42 inside 194 refused `RaceMotionTick` transactions (141 `REFUSED_STATIC_PLAN`, 53 `REFUSED_FINAL_PLAN`; reasons: 193 "accepted endpoint hull overlaps static geometry", 1 "final correction differs from resolver"). Zero probe faults.
- 181 of 202 recoveries repeat within 0.5 m of the same car's previous recovery. Distinct recovery stations per car: comet.ai1 1 (43 recoveries), slidewinder.ai2 1 (42), sparrow.ai2 1 (31), slidewinder.ai1 2 (40), comet.ai2 3 (9), comet.ai3 3 (13), sparrow.ai1 5 (17), human 7 (7, the scripted full-steer excursions).
- After 1500 ticks all seven AI cars sit at 398.3-399.4 m; the human (scripted, slower) is at 235.8 m and never reaches the stall. Recoveries occur on 182 of 1500 ticks, first at tick 187, last at 1499.
- Mechanism: after the hold, the next proposal is refused at the same station; `_recover_invalid_world` re-anchors at `runtime.station_m` lateral 0; when that anchor is not static-safe `place_on_route` falls back to `last_safe_transform`, which is also at the stall. Nothing searches backward, retires the car or raises an error. The lab's "eight racers remain active" passes because status stays ACTIVE.

Classification: the evidence file declares "recovery frequency" open. A non-terminating loop with zero progress is a liveness defect, not a frequency or pacing matter, and it is visible inside the committed 1500-tick window. Reproduce: `./run_review_lab.sh refusals`, `./run_review_lab.sh projection`.

### F2 (important, defect, root cause of F1): 0.03 m hull clearance versus baked road-mesh relief

Anchors: `src/race/race_jolt_backend.gd:25` (`GROUND_CLEARANCE_M := 0.03`), `:285` (yaw-only hull basis), `:155` (placement 0.5*hull + clearance above the road hit); `src/race/race_world_physics.gd:232-235` (endpoint overlap refusal), `:386-393` (`_hull_overlaps`, `margin = 0.0`).

Observed (`review-obstacle.log`, hulls placed on the road from the route pose):

- Centreline hulls overlap `Chunk_001/Collision_road` (ConcavePolygonShape3D) at stations 398-403 and 406-420 (scan 380-420); none at 380-397. Hulls at ±3 m overlap from ~396 m, at ±6 m from ~393 m.
- Road hit heights: ±0.015 m sawtooth at the centreline (about 8 m period), ±0.06 m at ±3 m, ±0.12 m at ±6 m (the section banks from 0 toward 6 degrees at knot 2, 534 m).
- Relief under the hull footprint (corner hit minus centre hit): 0.015-0.031 m at stations 384-398 (sampled every 2 m); 0.022-0.039 m at 400-412, above the 0.03 m clearance at 400, 402, 406, 408 and 410. Where relief exceeds clearance the endpoint test refuses normal driving; the blocked centreline stations match.

The flat collision body is a documented design constraint (`docs/TECHNICAL_DESIGN.md:85`); the incompatibility is between that constraint plus the 3 cm clearance plus an exact overlap test, and the baked mesh fidelity. The kinematic graybox never sees it because colliders are removed (`src/presentation/race_world.gd:244`). Reproduce: `./run_review_lab.sh obstacle`.

### F3 (important, defect): 4 m projection bound on a 16 m road

Anchors: `src/race/race_route_motion.gd:36` (`max_projection_distance_m := 4.0` default), `:225-227` (bound applied); `src/race/race_jolt_backend.gd:79-82` (`setup` sets runoff and heights, not the bound); `content/courses/riviera_run.json` knots 0-1 `width_m` 16.0; `src/race/race_rules.gd:103` (corridor runoff 0, so the rules treat ±8 m as on-corridor).

Observed (`review-projection.log`): human hull placed on the road at lateral 3.0 m: grounded, projectable, keeps its lane. At 5.0 m and 7.0 m (both returned unchanged by `_road_lateral`, grounded on the static road): `route.project` fails, the next `advance_fixed_tick` recovers the car as invalid-world and `lateral_m` becomes 0.0. In the scripted run 8 of 202 recoveries are this case (|lateral| 3.90-4.09 m on the tick before), all on the scripted human. The kinematic path allows ±7.1 m. Reproduce: `./run_review_lab.sh projection`.

### F4 (important, evidence gap; path verified working privately): rematch claim without a committed check

Anchors: `tools/race_backend_runtime_lab/README.md:23`, `docs/evidence/j24-runtime-backend-20261203.md:11`, `src/presentation/race_world.gd:667-677` (Jolt rematch branch: free old bodies, `shutdown`, `install_bodies`).

`grep -n rematch tools/race_backend_runtime_lab/*.gd` finds nothing; the only rematch cases are kinematic (`tools/race_world_lab/validate_race_world_lab.gd`). Private Case B (`review-rematch.log`): two consecutive Jolt rematches in one world, 119/119 checks: old eight bodies freed, exactly eight `JoltRacer_*` under the course, new backend attached and placed at the grid anchors after the deferred call, visual poses equal the new bodies, common clock advances once per running call (the countdown-to-running call starts the clock at zero), human moves 14.01 m in 120 ticks identically before and after each rematch, 0 invalid recoveries. No code defect observed; the documentation overstates coverage.

### F5 (minor): AI command overrides silently ignored under Jolt

Anchors: `src/race/race_jolt_backend.gd:254-260` (overrides applied only when `participant.is_human`), `src/race/race_simulation.gd:377-379`. `_validate_overrides` still accepts AI ids and the kinematic path applies them to any participant. Case C (`review-aioverride.log`): coast override on `comet.ai1` for 30 ticks gives 0.065 m under kinematic (applied) and 1.04 m under Jolt (ignored, follower command used). Replay refuses Jolt captures, so no replay impact; API-contract divergence only.

### F6 (minor): 60 Hz hard-coded in the backend

`src/race/race_jolt_backend.gd:276-277` integrates gravity with `/60.0` while the simulation carries `tick_rate_hz`. Harmless for RaceWorld (60 Hz), latent if the rate changes.

### F7 (minor): telemetry and assertion differences

`_commit_record` (`src/race/race_jolt_backend.gd:426-438`) labels the countdown-to-running tick "running" where kinematic records "countdown"; the Jolt path lacks the kinematic post-commit assertion (`src/race/race_simulation.gd:453`). No functional effect observed: `progress_m` equalled `_lap_progress(distance_m)` for all eight cars on all 1500 ticks.

### F8 (minor, cosmetic): first-frame pose and recovery interpolation

`_begin_attempt` snapshots poses (`src/presentation/race_world.gd:684-685`) before the deferred `_place_all` (`src/race/race_jolt_backend.gd:124`), so car visuals show the centreline height for the first one or two frames of the countdown; a recovery teleport interpolates for one frame because `snap_presentation` is not called on recovery.

### Declared experimental gates, confirmed open (not defects)

- Eight-car tick budget: p99 4.952 ms here (coordinator 5.091, evidence 5.076) against 4.0 ms; `eight_car_tick_budget_pass:false` is reported as a metric, not a failing check (`runtime_lab.gd:202`).
- Recovery frequency and full-course pacing: open as declared, but see F1 (the AI field never completes the course).
- Renderer timing, production backend decision: not measured, not blessed.

## Verified within scope

- Coordinator's exact runner on the private archive: 30/30 checks, failure control rc=1 with `"pass":false`, scan PASS (2273 files, 417 scripts, 0 fails). Metrics: 202 recoveries, `recoveries` 7, `max_recovery_gain_m` 0.0, `max_tick_forward_gain_m` 0.429, `physics_objects` 27, human 237.96 m.
- Contact/recovery no progress, all eight cars (Case A, 1500 ticks): 202 recoveries, maximum distance gain on any recovery tick 0.0 m, no gate or lap advance on a recovery tick; 30 gate advances all on `TRAVEL` segments of non-recovered cars. Maximum backward move without a reset 0.49 m in a tick (contact response), maximum forward 0.80 m.
- Fixed tick: `race_ticks` advanced by exactly one per running `advance_fixed_tick` call (1500 calls in Case A, 2 x 120 after each rematch in Case B; the countdown-to-running call starts the clock at zero by design). Per-tick digest over eight cars (distance, lateral, heading, body y, recoveries, gate) identical across two separate processes: `73656e69617259ff07e3e9c40ea5d6729460704465bcbde1f7a41d24a696c058`. Same host and build only; no cross-host claim.
- Authoritative frame/path: `visual_pose_for(id) == body.global_transform` every tick; published `final_transform` equals the body; segment chains start at the previous commit and stay contiguous; cars flagged `projection_valid` re-project at `distance_m`.
- Rematch and teardown: see F4; `_exit_tree` shutdown (`src/presentation/race_world.gd:1024-1028`); a single Jolt world lifecycle (481 ticks, shutdown, two frames) exits with no ObjectDB leak warning (`review-leak_jolt.log`); the "20 ObjectDB instances were leaked at exit" warning reproduces in the kinematic RaceWorld validator and its negative controls, so it is baseline, not the backend.
- Default kinematic and replay: default scene instantiates as `KINEMATIC` with `jolt_backend == null`, 0 `StaticBody3D`, 0 physics objects, 781 lab-driver ticks without error; `RaceReplay.capture` refuses an attached Jolt backend with `BAD_SCHEMA` (`src/race/race_replay.gd:102-103`, covered by lab check 3). Kinematic suites on the private archive: motion tick 442/442, replay 51/51, RaceWorld 204/204 over 11 cases (including both kinematic rematch cases), negative controls rc=0. The `_frame_at`/`_curvature_at` rewrite to `progress_sample()` accessors is semantically equivalent (accessors exist at base).
- Jolt guard: `setup` refuses a non-Jolt engine (`src/race/race_jolt_backend.gd:77-78`); `_ready` now fails closed when `_begin_attempt` fails (`src/presentation/race_world.gd:139-144`), a hardening that only changes the failure case for the kinematic path.

## Not verified

Rendered frames, physics interpolation on screen, audio, GUI and input devices; other courses, seeds and grids; cross-host or cross-build determinism; wall-contact and car-car response fidelity; the three later commits on main (`6ad623e` and parents); any production, release or hardware claim.

## Commands and outcomes

All paths relative to this directory. `source/` is `git archive e6a609f6b601a19b52fb663b31b5f1381f0bc2bc | tar -x` (SHA in `source-sha.txt`). `run_review_lab.sh` and `run_suite.sh` mirror the isolation of `tools/race_backend_runtime_lab/run_validation.sh` (private `HOME`, `TMPDIR`, XDG dirs, `/usr/bin/lockf`, `timeout`, engine version check) and refuse to report success on a script-load failure or a missing summary.

| Command | Outcome | Log |
| --- | --- | --- |
| `git show --stat e6a609f`, `git show e6a609f -- <paths>`, `git show e6a609f:<file>` | 9 files, +1054/-24; read in full | n/a |
| `git archive e6a609f... \| tar -xf - -C source` | extracted; shared checkout untouched | `source-sha.txt` |
| `shasum -a 256 /Applications/Godot.app/Contents/MacOS/Godot` | `c7cccbf8...` matches `tools/toolchain/pin/checksums.txt:15` | in every log header |
| `ROADSTORM_GODOT=... J24_PRIVATE_DIR=$PWD/j24-private bash source/tools/race_backend_runtime_lab/run_validation.sh --private-source` | rc=0; `J24_RUNTIME_SUMMARY {"checks":30,"failed":0,...,"eight_car_tick_p99_ms":4.952,"eight_car_tick_budget_pass":false,"invalid_world_recoveries":202,...}`; `J24_RUNTIME_FAILURE_CONTROL rc=1`; scan PASS | `coordinator-lab.log`, `j24-private/*/lab.log` |
| `./run_suite.sh motion_tick res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd` | `RACE_MOTION_TICK_SUMMARY {"cases":10,"checks":442,"failed":0,"pass":true}` | `suite-motion_tick.log` |
| `./run_suite.sh replay res://tools/race_replay_lab/validate_race_replay_lab.gd` | `RACE_REPLAY_LAB_SUMMARY {"checks":51,"checks_failed":0,"pass":true}` | `suite-replay.log` |
| `./run_suite.sh race_world res://tools/race_world_lab/validate_race_world_lab.gd -- --summary-out=...` | 11 cases, 204 checks, 0 failed, pass; `WARNING: 20 ObjectDB instances were leaked at exit` | `suite-race_world.log` |
| `./run_suite.sh race_world_negative res://tools/race_world_lab/negative_controls.gd` | rc=0; same 20-instance warning | `suite-race_world_negative.log` |
| `./run_review_lab.sh kinematic` | 7/7; default scene kinematic, 0 statics, 0 physics objects, 781 ticks no error | `review-kinematic.log` |
| `./run_review_lab.sh allcars` (run twice) | 31/31, 0 violations; digest `73656e69...` both runs | `review-allcars.log`, `runs-1/review-allcars.run1.log` |
| `./run_review_lab.sh rematch` | 119/119 after correcting my own transition-tick false positive | `review-rematch.log` (first run with the false positive in `runs-1/`) |
| `./run_review_lab.sh aioverride` | 12/12; Jolt ignores the AI override (1.04 m) vs kinematic applies it (0.065 m) | `review-aioverride.log` |
| `./run_review_lab.sh refusals` | 4/4; 194 refused transactions classified; 160 pre-tick + 42 in-transaction = 202 | `review-refusals.log` |
| `./run_review_lab.sh projection` | 14/14; lateral 3.0 m kept, 5.0 m and 7.0 m recovered to 0.0; 181/202 repeat recoveries, all AI cars end at 398.3-399.4 m | `review-projection.log` (first run with a lab teardown-order artifact in `runs-3/`) |
| `./run_review_lab.sh obstacle` | centreline hulls blocked at stations 398-403 and 406-420 by `Chunk_001/Collision_road`; footprint relief 0.015-0.031 m at 384-398 and 0.022-0.039 m at 400-412 vs 0.03 m clearance | `review-obstacle.log` |
| `./run_review_lab.sh leak_jolt` / `leak_kin` | 1/1 each; no ObjectDB leak line in either | `review-leak_jolt.log`, `review-leak_kin.log` |

Lab artifacts, not candidate findings: my first rematch run flagged the countdown-to-running call because `race_ticks` legitimately stays 0 on that call (corrected); `_update_presentation` raised a Nil access only when my lab kept two `RaceWorld` instances alive and nulled `simulation` externally before `queue_free`, a sequence production never performs. `runs-2-failed/` holds runs rejected by my runner for a parse error in my own script.
