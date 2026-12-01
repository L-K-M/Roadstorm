# Independent checkpoint review B

## Verdict

**changes required**

The three committed laboratories pass at the candidate SHA, but focused runtime probes found two broken observation inputs, downward-wound shoulder collision geometry, and a seeded-run control that does not establish seed-dependent scenarios. These are concrete defects in the scoped implementation, not disagreements about unclaimed milestone acceptance.

## Review metadata

- Date: 2026-11-30 UTC
- Model/provider: `step-5-preview` / `stepfun` (`PI_MODEL`, `PI_PROVIDER`)
- Candidate SHA: `3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d`
- Repository: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`
- Review type: independent focused checkpoint; no product-source edits, agents, chats, branches, worktrees, clones, or Git mutations

## Scope and files inspected

Inspected the candidate versions with `git show 3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d:<path>`:

- `src/race/race_simulation.gd`
- `tools/seeded_race_lab/README.md`
- `tools/seeded_race_lab/failure_probe.gd`
- `tools/seeded_race_lab/run_validation.sh`
- `tools/seeded_race_lab/seeded_race_lab.gd`
- `tools/seeded_race_lab/validate_seeded_race_lab.gd`
- `src/learning/race_training_bridge.gd`
- `tools/learning_bridge_lab/README.md`
- `tools/learning_bridge_lab/bridge_server.gd`
- `tools/learning_bridge_lab/failure_probe.gd`
- `tools/learning_bridge_lab/learning_bridge_fixture.gd`
- `tools/learning_bridge_lab/protocol_client.js`
- `tools/learning_bridge_lab/run_validation.sh`
- `tools/learning_bridge_lab/validate_learning_bridge_lab.gd`
- `src/course/course_scene_baker.gd`
- `tools/course_scene_baker_lab/README.md`
- `tools/course_scene_baker_lab/course_scene_baker_checks.gd`
- `tools/course_scene_baker_lab/failure_probe.gd`
- `tools/course_scene_baker_lab/run_validation.sh`
- `tools/course_scene_baker_lab/validate_course_scene_baker_lab.gd`

Contract/plan references inspected:

- `PLAN.md` M2.1, M4.5, M4B.2 and M4 acceptance text
- `docs/OPPONENT_AI.md`, especially shared-schema timing/reset semantics and training-bridge semantics
- `schemas/observation/observation_record.schema.json`

## Commands and results actually run

Engine: Godot `4.7.2.stable.official.ed1daf0bf`; Node: `v24.22.2`.

1. Candidate/scope inspection:
   - `git rev-parse 3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d`
   - `git ls-tree -r --name-only 3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d -- <scoped paths> schemas`
   - `git show 3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d:<path>` for the files above
   - `rg` over `PLAN.md`, `docs/OPPONENT_AI.md`, the observation schema, and scoped lab code

2. Seeded race laboratory:
   - `sh tools/seeded_race_lab/run_validation.sh --seeds 10 --stage-root /tmp/roadstorm-review-f0a6aa4f-seeded --log /tmp/roadstorm-review-f0a6aa4f-seeded.log`
   - Result: exit 0; 7/7 cases, 40/40 checks; 10/10 races completed at each difficulty; 80/80 finishers per difficulty; deliberate probe exited 3 as expected.

3. Learning bridge laboratory:
   - `sh tools/learning_bridge_lab/run_validation.sh --steps 100 --timeout 300 --stage-dir /tmp/roadstorm-review-f0a6aa4f-learning --log /tmp/roadstorm-review-f0a6aa4f-learning.log`
   - Result: exit 0; direct suite 7/7 cases and 64/64 checks; protocol client reported 26 checks and 83.7119 decision steps/wall second for 100 steps; deliberate probe exited 73 as expected.

4. Course scene baker laboratory:
   - `sh tools/course_scene_baker_lab/run_validation.sh --project . --godot /opt/homebrew/bin/godot --lock work/agents/coordinator/godot-test.lock --source-sha 3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d --work-root work/tmp --lock-wait 600 --outer-timeout 600 --log /tmp/roadstorm-review-f0a6aa4f-baker.log --summary-out /tmp/roadstorm-review-f0a6aa4f-baker-summary.json --evidence-out /tmp/roadstorm-review-f0a6aa4f-baker-evidence.txt`
   - Result: exit 0; 4/4 cases, 1704/1704 checks; deliberate probe exited 3 with exactly one failed check.

5. Focused runtime probes against a plain `git archive` of the exact candidate in `/tmp`, imported with a private Godot cache:
   - Compared bridge delayed traffic with the telemetry tick named by `traffic_snapshot_tick`.
   - Compared curvature at an exact progress sample and 0.1 m/1 m away from it.
   - Compared race results and telemetry for seeds 42 and 43.
   - Computed the first shoulder triangle's geometric normal against the route up vector and read `backface_collision`.
   - Probe output:
     - `TRAFFIC_PROBE sampled=204 reported_target=192 history_size=180 delayed_equals_current=false expected_target_distance=33.5747151740361 returned_delayed_distance=0.14762539160438 current_distance=37.5891049273775 history_first_distance=0.14762539160438 history_last_distance=0.14762539160438`
     - `SEED_PROBE digest_differs=true results_equal=true telemetry_equal=true`
     - `CURVATURE_PROBE station=348.0 exact=-0.18849944463 plus_0p1=0.0 plus_1=0.0`
     - `SHOULDER_PROBE geometric_normal=(0.0, -1.0, 0.0) frame_up=(0.0, 1.0, 0.0) dot=-1.0 backface_collision=false`

6. `git status --short` after the laboratory runs: clean.

## Ranked actionable findings

### 1. High: delayed traffic history never advances and does not represent its declared tick

References:

- `src/learning/race_training_bridge.gd:392-408`
- `src/learning/race_training_bridge.gd:203-205,293`
- `tools/learning_bridge_lab/validate_learning_bridge_lab.gd:171`
- `tools/learning_bridge_lab/protocol_client.js:109`
- `schemas/observation/observation_record.schema.json:80,87-96`
- `docs/OPPONENT_AI.md:37,51`

`_record_traffic()` appends `_snapshot_at(tick)`. Once the history is nonempty, `_snapshot_at()` only returns an existing history entry; it never calls `_snapshot_now()` for a new committed tick. The initial entry is also created through `_snapshot_at(0)` after the first 12-tick step, so it is the post-step state rather than tick zero. Consequently every history entry retains the same early snapshot.

The runtime probe at sampled tick 204 reported target tick 192. The actual target telemetry distance was `33.5747151740361`; the returned delayed distance was `0.14762539160438`, while current distance was `37.5891049273775`. First and last history entries had the same frozen distance. Neighbor, occupancy, and traffic-derived history features therefore use stale data while the record claims a 12-tick age. This directly violates the shared schema and the documented prohibition on current/future traffic leakage.

The labs check only `sampled_tick - traffic_snapshot_tick == traffic_age_ticks`, not that the returned snapshot corresponds to that tick.

Action: store explicit tick-tagged snapshots, append the actual post-tick snapshot, seed true tick zero before the first step, and look up by tick with a defined ring-buffer offset. Add a regression that compares delayed distances/velocities against telemetry at the declared tick after the buffer rolls over.

### 2. High: curvature is zero at essentially every live vehicle station

References:

- `src/race/race_simulation.gd:383-403`
- `src/race/race_simulation.gd:306`
- `src/learning/race_training_bridge.gd:224-231,283`
- `schemas/observation/observation_record.schema.json:221-235`

`_curvature_at()` finds the preceding progress sample, then returns `0.0` unless the requested station exactly equals that sample within `1e-6`. Vehicle station advances continuously, and lookahead stations are offset by 20/50/100 m, so exact matches are effectively measure-zero. The preceding-sample search therefore discards the available curvature instead of interpolating or using the local neighboring samples.

Probe result at curved station `348.0`: exact curvature `-0.18849944463`; at `348.1` and `349.0`, curvature `0.0`. Classic planning and learned observations consequently receive zero curvature through nearly the whole route, despite the schema requiring current upcoming curvature.

Action: compute or interpolate local curvature from the neighboring progress samples for arbitrary stations. Add tests at exact samples, between samples, and at 20/50/100 m lookahead, including a known curved section with a nonzero expected value.

### 3. High: shoulder triangles face downward while collision is front-face-only

References:

- `src/course/course_scene_baker.gd:964-978`
- `src/course/course_scene_baker.gd:1694-1703`
- `tools/course_scene_baker_lab/course_scene_baker_checks.gd:319-400`

Both shoulder quads are emitted outer-to-inner along increasing route station. With the repository's right/up/forward frame, the resulting geometric normal points opposite `frame.up`. The supplied `outward` normal does not reverse Godot's triangle winding. `_shape_from_mesh()` preserves that winding and sets `backface_collision = false`.

The open-straight probe produced geometric normal `(0,-1,0)`, route up `(0,1,0)`, dot `-1`, with `backface_collision=false`. The shoulders are therefore downward-facing for rendering and do not provide the declared collision surface to a car approaching from above. The lab checks vertex positions and face count but never checks triangle winding or normal agreement.

Action: reverse each shoulder quad's winding so its geometric normal agrees with route up, retain front-face-only collision if desired, and add a triangle cross-product/dot-up assertion. A later physics integration test should confirm contact from above.

### 4. Medium: the seed changes the digest but not the simulated scenario

References:

- `src/race/race_simulation.gd:48,76,151`
- `tools/seeded_race_lab/validate_seeded_race_lab.gd:75-79`
- `tools/learning_bridge_lab/README.md:51-52`

`seed_value` is stored and serialized, but no scoped simulation code uses it to initialize randomness or vary participants, traffic, planning, or initial state. The different-seed lab control compares only the digest. Because the digest payload contains the initial seed, the control passes even when results and telemetry are identical.

The focused probe confirmed: seeds 42 and 43 produced different digests but exactly equal results and telemetry. The bridge README's statement that a different seed builds a new deterministic initial scenario is unsupported by the implementation.

Action: either use the seed for the intended deterministic scenario variation and test that variation explicitly, or stop describing different seeds as different scenarios and make the control compare the actual simulated outputs.

### 5. Medium: the seeded matrix can pass with no completed races or finishers

References:

- `tools/seeded_race_lab/seeded_race_lab.gd:88-112`
- `tools/seeded_race_lab/validate_seeded_race_lab.gd:104-114`
- `PLAN.md:117-120`

The matrix validator checks difficulty/seed counts, completion accounting, and that finish rate lies in `[0,1]`. It never requires zero deadlocks, any finishers, or the plan's 99% mechanical finish criterion. A run where every race hits the tick cap and every car DNFs would still satisfy every matrix assertion.

The actual 10-seed run was healthy, so this is not a claim that the current matrix failed. It is a vacuous-pass risk in the evidence gate. The README disclaims M4 acceptance, so the fix can either add the bounded mechanical thresholds or explicitly label the current `pass` as execution/accounting-only rather than race-quality evidence.

### 6. Medium: malformed command-override refusal is not atomic as documented

References:

- `src/race/race_simulation.gd:188-201,228-237`

The comment promises that a malformed override refuses atomically, but `run()` begins the countdown and commits ticks before it reaches a malformed override. An invalid override at a later tick returns failure after earlier countdown/race ticks, planner updates, telemetry, and race state have already mutated. The caller cannot rerun the same simulation because it is no longer in its initial phase.

Action: validate the complete override sequence before `begin_countdown()`, including override types, participant IDs, and finite command values, or remove the atomicity claim and define the partial-state behavior. Add a regression placing an invalid override after several valid ticks and asserting an unchanged initial digest if atomic refusal remains the contract.

## Capability limits

- This review executed the scoped headless laboratories and focused deterministic probes; it did not render the course, instantiate the scene description in a physics server, run Jolt vehicle/contact simulation, inspect footage, or measure gameplay feel.
- The shoulder finding is established from triangle winding and Godot's front-face collision setting, not from a physics raycast.
- The seeded laboratory was run at 10 seeds per difficulty, not the 100-seed acceptance size.
- The learning benchmark was run at 100 decision steps, not the documented 10,000-100,000 step spike measurement.
- No claim is made that M2.1, M4.5, or M4B.2 milestone acceptance is complete. The verdict is limited to correctness and evidence consistency within the requested scope.
