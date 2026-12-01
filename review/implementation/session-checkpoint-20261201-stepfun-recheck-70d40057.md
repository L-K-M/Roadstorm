# Scoped recheck B (Step 5 Preview) of corrected candidate `50e792b`

## Verdict

**pass**

All six previously reported defects are resolved or the shoulder collision
conclusion is refuted as requested. The three scoped laboratories pass, and
focused probes independently reproduce the corrected traffic, curvature, seed,
atomic-refusal and shoulder-contact behavior. Two comments remain inaccurate
about curvature/shoulder geometric normals; these are documentation-only and do
not change the verified behavior or block this scoped gate.

## Review metadata

- Date: 2026-12-01 UTC
- Actual model/provider: `step-5-preview` / `stepfun`, from `PI_MODEL` and
  `PI_PROVIDER`
- Corrected candidate: `50e792b53e0a71f719f5bf1d784de634e44c1ccb`
- Original candidate: `3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d`
- Repository: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`
- Engine: Godot `4.7.2.stable.official.ed1daf0bf`
- Restrictions observed: no product-source edits, agents, chats, branches,
  worktrees, clones or Git mutations. Temporary plain archives and probe files
  were created under `/tmp`; exactly one tracked report was written.

## Source identity and files inspected

Inspected candidate files with `git show 50e792b:<path>` and line-numbered
variants, including:

- `src/learning/race_training_bridge.gd`
- `src/race/race_simulation.gd`
- `src/course/course_scene_baker.gd`
- `tools/learning_bridge_lab/validate_learning_bridge_lab.gd`
- `tools/learning_bridge_lab/README.md`
- `tools/learning_bridge_lab/learning_bridge_fixture.gd`
- `tools/seeded_race_lab/seeded_race_lab.gd`
- `tools/seeded_race_lab/validate_seeded_race_lab.gd`
- `tools/seeded_race_lab/README.md`
- `tools/seeded_race_lab/run_validation.sh`
- `tools/course_scene_baker_lab/course_scene_baker_checks.gd`
- `tools/course_scene_baker_lab/validate_course_scene_baker_lab.gd`
- `tools/course_scene_baker_lab/README.md`
- Prior report `review/implementation/session-checkpoint-20261201-stepfun-f0a6aa4f.md`
- Applicable sections of `plan/IMPLEMENTATION.md`

The seeded and learning runners archive repository `HEAD` (`6dac43b`) and
overlay their live owned lab/simulation paths. Before relying on those runs, I
checked `git diff --stat 50e792b HEAD` for every scoped product and laboratory
path; it was empty. Thus their executed product/lab inputs are identical to
`50e792b`. The baker runner was additionally pinned explicitly with
`--source-sha 50e792b` and recorded the full candidate SHA.

## Commands actually run and results

### Scoped laboratories

1. Seeded race laboratory:

   ```sh
   sh tools/seeded_race_lab/run_validation.sh --seeds 10 \
     --stage-root /tmp/roadstorm-recheck-70d40057-seeded \
     --log /tmp/roadstorm-recheck-70d40057-seeded.log
   ```

   Exit 0. 11/11 cases, 86/86 checks. Each difficulty completed 10/10 races,
   had zero deadlocks, 80/80 finishers and a 1.0 finish rate; all rows passed the
   mechanical gate. Deliberate failure probe exited 3 as expected. Runner
   reported source SHA `6dac43b37980e2388058823155b6ea1187422f78`; scoped files
   were verified identical to `50e792b`.

2. Learning bridge laboratory:

   ```sh
   sh tools/learning_bridge_lab/run_validation.sh --steps 100 --timeout 300 \
     --stage-dir /tmp/roadstorm-recheck-70d40057-learning \
     --log /tmp/roadstorm-recheck-70d40057-learning.log
   ```

   Exit 0. Direct suite 8/8 cases, 589/589 checks. Node client 26/26 checks,
   100 decision steps, 75.77295 steps/wall second. Deliberate probe returned the
   expected failure (`actual_ticks: 12`, expected full budget false) and the
   runner passed. The delayed-history regression covered sampled tick 204,
   target tick 192, and the 180-entry ring after rollover.

3. Course scene baker laboratory:

   ```sh
   sh tools/course_scene_baker_lab/run_validation.sh --project . \
     --godot /opt/homebrew/bin/godot \
     --lock work/agents/coordinator/godot-test.lock --source-sha 50e792b \
     --work-root work/tmp --lock-wait 600 --outer-timeout 600 \
     --log /tmp/roadstorm-recheck-70d40057-baker.log \
     --summary-out /tmp/roadstorm-recheck-70d40057-baker-summary.json \
     --evidence-out /tmp/roadstorm-recheck-70d40057-baker-evidence.txt
   ```

   Exit 0. 4/4 cases, 1716/1716 checks. Riviera: 1450 checks and 7204
   winding-checked shoulder triangles. Open straight: 231 checks and 80
   winding-checked shoulder triangles. Negative controls: 24 checks.
   Determinism/copy safety: 11 checks. Deliberate failure probe exited 3 with
   exactly one failed check. Evidence names frozen archive SHA
   `50e792b53e0a71f719f5bf1d784de634e44c1ccb`.

### Independent focused probes

Created a plain `git archive 50e792b` at
`/tmp/roadstorm-recheck-70d40057-src`, imported it with a private `.godot`
cache, and ran a temporary `recheck_probe.gd` through the pinned engine. The
probe used the committed fixture/baker APIs but calculated its comparisons
independently rather than calling the lab's new regression case.

Output (`/tmp/roadstorm-recheck-70d40057-probe.log`) established:

- Traffic at sampled tick 204/target tick 192: history seed tick 0, first tick
  25, last tick 204, size 180, ring offset entry tick 192. Expected telemetry
  distance and returned delayed distance both `33.5747151740361`; current
  distance `37.5891049273778`; distance match true.
- Curvature at 348.0, 348.1, 349.0 and 398.0 was respectively `0.0`,
  `-0.381755765411073`, `-0.424567650770769`, `-0.774514651857316`.
  Arbitrary off-sample and 50 m-ahead stations are nonzero on the curved route.
  The zero at exact 348.0 is explained by the straight preceding segment, not
  by exact-sample filtering.
- Seeds 42 and 43 produced different grid assignments, different race results,
  different telemetry and different digests.
- An invalid nonfinite override at logical tick 50, after a valid override at
  tick 10, returned `ok:false` with phase still GRID (0), logical ticks 180
  (the initial countdown), zero telemetry and an unchanged initial-state
  capture. Atomic refusal is reproduced.
- Corrected shoulder: first triangle cross dot route up was
  `-4.00000095367432`, `backface_collision:false`. A radius-0.25 Jolt sphere
  query centered 0.5 m above the first shoulder triangle returned one hit;
  queries at +1 m and below the surface returned zero.

Created a separate plain archive of original candidate
`3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d` at
`/tmp/roadstorm-recheck-70d40057-original`, imported it privately, and ran an
equivalent shoulder-only probe. Its output was identical for the disputed
properties: cross dot up `-4.00000095367432`, backface collision false, sphere
hits `[0,0,1,0,0]` at offsets `[+1,+0.5,0,-0.5,-1]` m. This directly supports
the coordinator's rejection of the original downward-winding collision finding.

Probe development also surfaced two incorrect native API guesses before the
final successful run (`space_intersect_shape` and `body_get_direct_state`).
The successful probe used `space_get_direct_state().intersect_shape()`; those
earlier parse errors are not product failures.

## Disposition of the six findings

1. **Delayed traffic history: fixed.** Tick-tagged snapshots are seeded at tick
   zero, recorded after each committed tick, indexed using the oldest ring tick,
   and checked after rollover (`race_training_bridge.gd:392-416`). Independent
   distance comparison and ring-offset probe agree with telemetry at the
   declared target tick.

2. **Curvature zero off exact samples: fixed.** `_curvature_at()` now computes
   neighboring segment curvature for arbitrary stations and uses +50 m for the
   observation (`race_simulation.gd:342,423-453`). Off-sample and lookahead probes
   are nonzero. The implementation's exact-sample branch uses the preceding
   segment, not the centered estimate claimed by its comment; this is a comment
   inaccuracy, not a remaining zero-curvature defect.

3. **Shoulder winding: original collision conclusion refuted.** Godot's clockwise
   front-face convention makes the negative geometric cross product the upward
   front face. The original and corrected one-sided Jolt shapes both collide
   with a sphere approaching from above. The original winding was appropriately
   retained. The added winding assertion follows repository convention. The
   removal of the redundant explicit `backface_collision = false` assignment
   leaves the property false. One comment at
   `course_scene_baker.gd:924-925` still calls the cross product the geometric
   normal, contradicting the accurate policy comment at lines 144-149 and the
   implementation comment at lines 981-985. Documentation-only.

4. **Seed only changed digest: fixed for the scoped laboratory.** The lab's
   Fisher-Yates grid permutation (`seeded_race_lab.gd:81-95`) creates different
   initial scenarios, and the validator compares real results and telemetry.
   Independent seeds 42/43 differ in grids, results and telemetry. This is a
   laboratory scenario seed, not a claim that production `RaceSimulation`
   consumes randomness.

5. **Vacuous matrix gate: fixed.** `mechanical_pass()` requires positive seed
   count, completed equal to seeds, zero deadlocks, at least one finisher and
   finish rate at least 0.99 (`seeded_race_lab.gd:98-106`). The batch combines all
   difficulty rows. The 10-seed run and the lab's synthetic negative controls
   pass.

6. **Override refusal atomicity: fixed.** `run()` validates the entire override
   structure and finite commands before `begin_countdown()`
   (`race_simulation.gd:192-241`). The independent late-invalid-override probe
   leaves phase, initial state and telemetry untouched.

## Ranked findings

No remaining implementation defects or scoped evidence blockers were found.
Two nonblocking comment inaccuracies are noted above: centered exact-sample
curvature (`src/race/race_simulation.gd:420-422`) and shoulder geometric normal
wording (`src/course/course_scene_baker.gd:924-925`). Neither warrants changes
required for this scoped recheck.

## Capability limits

- Seeded coverage was 10 seeds per difficulty, not the 100-seed M4 acceptance
  matrix. The learning benchmark was 100 decision steps, not the larger spike.
- The shoulder verification was a headless Jolt direct-space sphere/shape query,
  not a vehicle/contact or rendered-drivability test.
- No rendered course, gamepad, audio, gameplay-feel or platform approval is
  claimed.
- This verdict covers only the six requested findings and the three scoped labs;
  it does not assert M2.1, M4.5, M4B.2 or milestone acceptance.
- `git status --short` was clean after verification. Temporary probe sources and
  logs are outside the checkout and were not committed.
