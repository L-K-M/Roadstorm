# M4.5 full closed-loop Riviera matrix: J18 candidate evidence

Date: 2026-12-03. Implementer route: Pi, StepFun 5 Preview (`step-5-preview`).
This is harness and small-smoke evidence, not the coordinator's 100-seed
acceptance result and not milestone closure.

## Candidate and isolation

- Frozen base: `a191371` (full SHA supplied by the runner).
- Only simulation dependency: the exact J10 final overlay
  `work/agents/continuation-20261203/j10-final/project/src/race/race_simulation.gd`.
  No mutable J10 path was read or copied.
- Runner: `tools/seeded_race_lab/run_validation.sh --route full`, dispatching
  to `tools/seeded_race_lab/run_full_loop.sh`.
- Engine: `/Applications/Godot.app/Contents/MacOS/Godot`, verified
  `4.7.2.stable.official.ed1daf0bf`.
- Each invocation made a private plain `git archive` of the named base, removed
  any archived `.godot`, overlaid the named simulation and this lab, and used
  private HOME/TMP/XDG/cache directories. Every engine stage was bounded by
  `timeout -k 5` and `/usr/bin/lockf`. No Git mutation, clone, worktree,
  desktop action or model spawning was performed.

The full route uses RoadSource, 8 m RoadSampler, closed RoadFrames and
CourseProgress just as RaceWorld does. Measured route identity: closed,
3600.02704338919 m, 452 samples, 46 gates including the seam. Gates follow
RaceWorld's 80 m authored stations and final seam policy. The existing
1000 m slice fixture remains the default of the original validator.

## Reproducible smoke command

From the repository root:

```sh
tools/seeded_race_lab/run_validation.sh --route full \
  --source-sha a191371 \
  --simulation work/agents/continuation-20261203/j10-final/project/src/race/race_simulation.gd \
  --seeds 1 --seed-start 1000 --mode both --timeout 600 \
  --output "$PWD/work/agents/continuation-20261203/j18/run1/matrix-deliverable.json" \
  --log "$PWD/work/agents/continuation-20261203/j18/run1/matrix-deliverable.log" \
  --keep-scratch
```

This runs six real races: one seed x three difficulties x mechanical and
standard-deadline fields. Each field has eight AI entries. Personalities
rotate `(seat + seed) % 3` across cautious, balanced and assertive before the
candidate's seeded grid permutation. The repeat used the identical command
with `matrix-repeat.json`; the independent range used `--seed-start 1001` and
`matrix-seed1001.json`.

Private raw outputs for this worker are under
`work/agents/continuation-20261203/j18/run1/` (ignored). They include
`matrix-deliverable.json`, `matrix-final.json`, `matrix-repeat.json`,
`matrix-seed1001.json`, the four
per-seed logs, runner receipts and preserved stage directories. The JSON
contains complete per-seed records, entries, grid/personality assignments,
per-race digests, gate histograms, resets per car and proximity counts.

## Input hashes

```text
4193703cb9a6de3f33bba09426e0c405d92d7ae38e12a1cdf127b51211e6e7a1  race_simulation.gd (exact J10 overlay)
4882e7d958dc2957c28d7b70b0932b802a703991bade91336fc699ca875f94e3  seeded_race_lab.gd
c00eb7b02ed3598a048e7753ef272e11c179db2623e39b04774306cb87b0b1f0  full_loop_lab.gd
de3f2acc208b7274e513d09e5d83898d39291b7d1895075c56dd3e985a238c02  full_failure_probe.gd
036f23bf8ba8665fd812f7ecdcbc336a5c2206b0088f466c4abc3e7971cc89c3  content/courses/riviera_run.json
a41edc143a5468a1e27509e1cae15a2b785ba9bd1442f054f42040ee4fd29d60  content/cars/starter/sparrow.json
cd7460f7dd961d6ad5c580508054e828f81e3eaeb6f56773e8c8073b39fc2423  content/cars/starter/comet.json
3178c71dd8d0caa7549d9ea1bf1d221d3cfc454879339741cac0257da4c1121b  content/cars/starter/slidewinder.json
```

The archive/course/recipe hashes are also recorded in each matrix JSON and the
runner receipt. Lab source hashes above are from the final measured scripts;
subsequent edits were limited to shell dispatch, README and runner tests.

## Gate definitions

The mechanical pass disables standard deadlines (`finish_policy=none`). Its
full acceptance gate requires at least 100 seeds in `both` mode and, for each
difficulty:

- zero bounded non-completions (reported as deadlocks for the gate);
- at least one finisher and at least 99% of entries finished;
- mean resets per car strictly below 0.1;
- no gate above 2% of entries in the recovery histogram.

Recovery attribution uses pre-commit RaceRules progress, because the final
state's next-gate index has already advanced. The 2% hotspot limit and the
strict 0.1 reset target are explicit lab thresholds. They were not relaxed
when the candidate failed.

The standard pass sets `finish_policy=standard` and 45 seconds. RaceState
starts this deadline at the first finisher, not at GO. Its separate safety cap
is `max(600, 3 x reference)` seconds, where reference is the fastest full-loop
lab-driver winner across that seed's three difficulties. `cap_pass` requires
no safety-cap DNF and no bounded non-completion. `standard_pass` additionally
requires zero standard-deadline DNFs. Overall `acceptance_pass` requires the
mechanical and cap gates; standard deadline DNFs remain a separate reported
pass, as PLAN M4 requires. A sub-100-seed run can never claim acceptance.

## Measured outcomes

| Run | Engine matrix time | Runner wall time | Result |
| --- | ---: | ---: | --- |
| Seed 1000 deliverable | 39.805 s | 40 s | operational completion; design gate FAIL |
| Seed 1000 earlier final | 38.185 s | 38 s | operational completion; design gate FAIL |
| Seed 1000 repeat | 44.353 s | 45 s | identical records and aggregates; design gate FAIL |
| Seed 1001 | 38.867 s | 39 s | operational completion; design gate FAIL |

All three runner invocations returned 1 because the design gate failed. Each
had `run_ok=true`, `matrix_rc=1`, `probe_rc=3`, and no Godot script/parse
errors in the final logs. The repeat's complete per-seed records and both aggregates compare exactly
equal to the deliverable seed-1000 run; elapsed time and input-hash metadata
are naturally outside that comparison. The deliverable rerun changed only the
summary semantics so cap and standard metric passes are not suppressed merely
because a shard has fewer than 100 seeds; its records are exactly equal to the
earlier run. Acceptance still requires 100 seeds and both passes.

Mechanical seed 1000:

| Difficulty | Completed | Finishers | Finish rate | Resets | Mean resets/car | Hotspot gate | Hotspot rate |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| rookie | 1 | 8/8 | 100% | 15 | 1.875 | 10 | 50% |
| racer | 1 | 8/8 | 100% | 15 | 1.875 | 36 | 37.5% |
| expert | 1 | 8/8 | 100% | 19 | 2.375 | 9 | 25% |

Mechanical seed 1001:

| Difficulty | Completed | Finishers | Finish rate | Resets | Mean resets/car | Hotspot gate | Hotspot rate |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| rookie | 1 | 8/8 | 100% | 20 | 2.500 | 10 | 50% |
| racer | 1 | 8/8 | 100% | 16 | 2.000 | 36 | 37.5% |
| expert | 1 | 8/8 | 100% | 19 | 2.375 | 9 | 50% |

Both seeds therefore fail the reset and hotspot portions of the mechanical
gate despite 100% finishes and zero deadlocks. This is a candidate failure,
not a reason to weaken the gate. The coordinator should run the full matrix
only with the expectation that these metrics remain visible and may fail.

Seed 1000 proximity pair-ticks were 13,249 rookie, 10,243 racer and 17,616
expert in each pass; seed 1001 values are retained in its JSON. Wrong-way
counts were zero. These are telemetry counts, not contact quality evidence.

Separate standard-deadline pass:

- Seed 1000 reference: 80.983333 s; safety cap: 600 s. All 24 entries finished;
  zero standard-deadline DNFs, zero safety-cap DNFs, zero deadlocks.
- Seed 1001 reference: 84.550000 s; safety cap: 600 s. All 24 entries finished;
  zero standard-deadline DNFs, zero safety-cap DNFs, zero deadlocks.

The zero deadline DNFs produce distinct `cap_pass=true` and
`standard_pass=true` metric results, but are not an overall gate pass: the
mechanical reset and hotspot failures still make `acceptance_pass=false`. Also, the 45-second
window begins after the first finisher; it is not a 45-second whole-race
limit. Cap and standard-deadline status remain distinct fields in the JSON.

## Failed assertions and repairs

1. The first six-race smoke aborted with `Invalid access to property or key
   'completed'` in `_run_seed`. Pass-level deadline flags incorrectly read
   fields that exist only on difficulty rows. Fixed by aggregating those rows.
   The first probe also failed to parse because it called non-static helpers
   on the script class. Fixed by making the helpers static. Neither fix
   changed a threshold.
2. The corrected run emitted a complete matrix but returned 2 because the
   runner checked an unset `run_ok` key. Added the explicit run-validity field
   and exit-code reporting. This was an operational assertion failure, not a
   design pass.
3. Post-race recovery scanning initially attributed all resets to gate 0 by
   reading the already-advanced state index. The histogram was corrected to
   use pre-commit rules progress. The corrected, nonzero histograms above are
   the measured result; the all-zero histogram was discarded as invalid.
4. Runner unit tests initially showed that `--route full` delegation only
   worked when it was the first option. Delegation now detects the pair in
   any position while preserving the slice default. Final runner tests: 6/6
   pass. `sh -n` passes for both shell runners.

The final full-loop deliberate probe checks the closed 3600 m route,
personality rotation, missing-difficulty aggregate refusal, safety-cap DNF
refusal and the ban on labelling a one-seed smoke as acceptance. Its Riviera
closed-length assertion deliberately fails; it exits 3 with
`CHECKS_FAILED=1` and `pass=false`. The runner requires that result.

## Validation commands and outcomes

```sh
python3 tools/seeded_race_lab/test_runner.py -q
# 6 tests, OK (4.936 s)

sh -n tools/seeded_race_lab/run_validation.sh tools/seeded_race_lab/run_full_loop.sh
# exit 0

tools/seeded_race_lab/run_validation.sh --route full --help
# full runner usage, exit 0
```

The existing slice runner's four original fake-engine tests remain in this
suite. No real 100-seed run, slice rerun, visual review, contact test or full
M4 acceptance is claimed here.

## Coordinator acceptance command

Use the integrated revision and its exact simulation file:

```sh
tools/seeded_race_lab/run_validation.sh --route full \
  --source-sha INTEGRATED_SHA --simulation src/race/race_simulation.gd \
  --seeds 100 --seed-start 1000 --mode both --timeout 7200 \
  --output work/agents/j18-full/matrix.json \
  --log work/agents/j18-full/matrix.log
```

This is 100 seeds x 3 difficulties x 2 passes = 600 races / 4800 entries.
Independent shards must use adjacent nonoverlapping ranges, for example
`--seeds 25` with starts `1000`, `1025`, `1050` and `1075`. Preserve each shard's JSON
and combine their per-difficulty totals without duplicating seeds.

## Limitations

The simulation is route-local and kinematic. Proximity pairs are reported
only; there are no collision impulses, Jolt contacts, paired-vehicle physical
fidelity or contact-severity approval. Recovery telemetry can expose stuck or
shortcut behavior but does not establish fair driving, contact quality or an
enjoyable race. PLAN M4 also requires dedicated blocking, narrow-pass, jump
and collision scenarios plus close-racing footage review. Those remain open.
The measured smoke's failed reset/hotspot gate remains an unresolved candidate
issue. No milestone acceptance or release readiness is claimed.

## Coordinator full-baseline run

The coordinator launched the two-pass matrix on `b90d546` with starts
1000, 1034 and 1067 and counts 34, 33 and 33. The staged simulation
SHA-256 matches the smoke's J10 simulation. The captured runner predates
the final separation of smoke metrics from acceptance booleans. Per-seed
measurements use the same code, so the coordinator will combine the raw
records and apply the recorded full-sample gates once across 100 seeds.

## Coordinator result for all 100 seeds

The coordinator ran seeds 1000–1099 in three disjoint shards against frozen
`b90d546` using the route-local kinematic simulator. Each seed ran all three
difficulties with standard deadlines disabled and with the 45-second standard
deadline enabled. Each race had eight Classic entries. The 600 races took
about 22.5 minutes of elapsed engine time across the three parallel shards.

| Pass | Difficulty | Races | Finishers / entries | Recoveries / entry | Hotspot gate | Hotspot / entry | DNF deadline / cap | Deadlocks |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| mechanical | rookie | 100 | 800/800 | 1.336 | 10 | 16.1% | 0/0 | 0 |
| mechanical | racer | 100 | 800/800 | 1.802 | 10 | 24.6% | 0/0 | 0 |
| mechanical | expert | 100 | 800/800 | 2.041 | 10 | 23.6% | 0/0 | 0 |
| deadline | rookie | 100 | 800/800 | 1.336 | 10 | 16.1% | 0/0 | 0 |
| deadline | racer | 100 | 800/800 | 1.802 | 10 | 24.6% | 0/0 | 0 |
| deadline | expert | 100 | 800/800 | 2.041 | 10 | 23.6% | 0/0 | 0 |

All 4,800 entries finished. The aggregate passes the finish and deadline
criteria. It fails the mechanical recovery criteria at every difficulty.
The mean must be below 0.1 recoveries per entry and the hotspot rate must be
at most 2%. Gate 10 had the highest recovery count in all three fields.

A reporting-only rerun of seed 1000 reproduced all six race digests and
the exact seed record. RaceRules classified all 49 mechanical recoveries in
that seed as `off_corridor_reentry`. Seven of those events fell on the
approach to gate 10, between 751.01 and 792.82 m. The log captures the reentry
condition. Steering, speed and the initial departure need investigation
in the production backend.

All three shard summaries reported `run_ok=true`. Their individual
acceptance flags include the minimum sample size, so the table above
recomputes the gates from the 100 distinct seed records. The measured
simulation SHA-256 is
`4193703cb9a6de3f33bba09426e0c405d92d7ae38e12a1cdf127b51211e6e7a1`.
The shard lab SHA-256 is
`242e2e6f7db8bd455c8d79356d7616bdde30998b08d389c71d3e0ea3395712d1`.
The final harness recorded the same per-seed data in the seed-1000 repeat
and exposed sample-independent deadline metrics.

The three raw matrices, receipts, engine logs and independent aggregation
script are in `work/agents/continuation-20261203/j18-full/`. The Jolt candidate
must rerun the same matrix. The remaining five courses and human reference
paces are separate release checks.
