# Corrected tactical pass and pressure metrics (2026-12-02)

This note records the focused instrumentation repair and its held-out re-run. It
does not tune a policy, rank style quality, or establish M4B acceptance.

## Definitions

Pass and pressure metrics use the committed per-participant telemetry emitted by
`RaceSimulation._tick_car_telemetry()`. The signed gap is **ego distance minus
opponent distance**. An opponent ahead therefore has a nonpositive gap.

- `realized_passes`: committed per-tick ego-minus-opponent signed distance gap
  crossing from `<=0` to `>0`. A transition is excluded when either participant's
  recovery count changes, either distance is nonfinite, or either participant's
  distance step is outside `[0,25]` m. The latter excludes backward lap/finish
  wraps and discontinuous teleports. Recovery also drops the saved snapshot, so
  the following tick cannot manufacture a crossing.
- `pressure_seconds`: committed ticks with an opponent 0-25 m ahead, regardless
  of closing speed. The existing metric name and forward-only meaning are
  retained.
- `defensive_pressure_seconds`: committed ticks with an opponent 0-25 m behind,
  regardless of closing speed. In the signed-gap convention this is `(0,25]` m.
- `pass_attempts`: decision with nearest opponent 0-25 m ahead and absolute
  lateral separation at most 2.5 m and absolute steering toward that opponent of
  at least 0.15.
- `commit_decisions`: decision with `|steer| >= 0.35` and `throttle >= 0.7`.
- `commit_runs`: maximal runs of at least three consecutive commit decisions.
- `cutback_commands`: steering-sign reversal with nearest opponent within 25 m.
- `safety_interventions`: non-null Classic emergency-stop commands executed by
  the policy loop. A null Classic command remains a refusal; a non-null command
  with a non-`none` planner label is counted and executed, not rejected.
- Style actors are loaded through an evaluation-only `StyledPolicy` wrapper. It
  validates the model card's style, exact one-hot inputs and actor-file SHA-256,
  runs the inherited product observation validator, then duplicates the
  observation and sets features 60/61 before unmodified product inference.
- Contacts remain `route_local_proximity_ticks`, not a Jolt collision count.

The attempt, commit, run and cutback definitions are unchanged. The runner's
previously unused `--seeds` option is now passed to the evaluator.

## Focused checks and refusal probe

`tools/learning_pilot/test_style_tactics.py` runs the real GDScript
`TacticalMetrics` helper through the pinned, isolated runner. The self-test has
twenty-one checks: a genuine per-tick pass, recovery-teleport exclusion,
lap/finish-wrap exclusion, separate forward and behind pressure, discontinuity
and nonfinite exclusions, Classic emergency-command acceptance/counting versus
null-command refusal, both style actors' one-hot inputs reaching real inference,
missing/mismatched card refusals, and counter-invariant refusals. The deliberate failure
probe sets each of nine emitted counters negative and requires all nine to be
refused.
The probe exits 74, matching the learning-eval lab convention, and the runner
requires both the exit code and `"pass":true`.

Every episode also refuses nonfinite, negative or nonintegral counters;
pressure counts above telemetry samples; passes above the number of per-tick
opponent transitions; commit runs above one per three commit decisions; and
attempt, commit or cutback counts above decisions. An unfiltered run must emit
exactly 243 rows.

Exact command:

```sh
ROADSTORM_TACTICS_TEST_WORK=$PWD/work/agents/c9855d26-ea4d-4357-9bbf-d4f76975a45c/scratch \
python3 tools/learning_pilot/test_style_tactics.py
```

Result: 5/5 Python tests passed, 21/21 GDScript checks passed, and the deliberate
probe refused 9/9 negative counters with rc 74. Engine:
`4.7.2.stable.official.ed1daf0bf` at `/opt/homebrew/bin/godot`.

## Invalid baseline

The previous 243-row artifact is retained at
`tools/learning_pilot/artifacts/style-eval/all-summary.json` with SHA-256
`46f7b142d6478aeea068a73f99090c020743918b5a27aed0952e40f349a5160f`.
Its decision-boundary pass predicate had the opposite sign from its prose and
counted first-step traffic recovery teleports. Every slower-lead and off-line row
contained seven fake passes.

| Policy | Old passes total | Old attempts | Old commit decisions | Old commit runs | Old cutbacks | Old forward pressure (s) | Old proximity ticks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic | 378 | 0 | 4500 | 15 | 0 | 0 | 0 |
| Surge | 378 | 0 | 4845 | 30 | 0 | 0 | 0 |
| Switch | 378 | 18 | 11562 | 591 | 0 | 0 | 0 |

Those values are failed-baseline evidence, not tactical results. They are invalid
for two independent reasons: the fixture/recovery corruption diagnosed earlier,
and the supplemental runner's failure to apply Surge `[1,0]` and Switch `[0,1]`.
Both actors previously received Classic's `[0,0]` style features. All supplemental
style metrics from that runner are discarded.

## Corrected held-out re-run

The independent repair worker completed its final report before this run. Its
full lab passed 11/11 cases and 10,142 checks with zero failures. The tactical
runner archived source commit
`35d7f17a92ab8566b8f8aee67a7b85eaf82a0dc6` (archive SHA-256
`6aef3c602ec0286f9de295b9ac65f57eae7159577c0e6c263255eb6cbe7aab77`) and
used these stable overlay hashes:

| Input | SHA-256 |
| --- | --- |
| `src/race/race_simulation.gd` | `8153f9e8a46e3a9ec437d0b37c8c1f14a830c728362782f9041f7fa2a18376e2` |
| `tools/learning_eval_lab/learning_eval_lab.gd` | `964f1a878f399ecc3f9a39f07f214da232a62e0e8ad5033a27a77bbebcc6025e` |
| `tools/learning_pilot/style_tactics.gd` | `329f8d15903da1914f07af5b545f67e198d16d4209f6cbdb6876db78f2ca4e7a` |
| Surge actor / card | `9c0c31af1edd1a4fca51c846f761e6688e402dbfe49ee4ebb5ce6ee134fc8f96` / `afb34905a2d4885553933ca62fedca1fd13f8e9ea5afdc6463f51d763fefb734` |
| Switch actor / card | `a33b9b00317c9a918fd0560d48958cc35fe7269af443e738d83e06dbf52f21dc` / `0f7702ae0ade492ce49b381a4beb76b097699fc8945b5c592e951f04f6317578` |

Exact command:

```sh
ROADSTORM_STAGE_DIR=$PWD/work/agents/c9855d26-ea4d-4357-9bbf-d4f76975a45c/scratch \
ROADSTORM_STYLE_NAME=all \
ROADSTORM_STYLE_RESULTS=$PWD/work/agents/c9855d26-ea4d-4357-9bbf-d4f76975a45c/results \
tools/learning_pilot/run_style_tactics.sh --timeout 1200 \
  --log work/agents/c9855d26-ea4d-4357-9bbf-d4f76975a45c/tactics-full.log
```

Result: runner PASS, 243/243 rows, zero row errors/refusals, 21/21 self-checks,
9/9 negative-counter refusals and probe rc 74. Evaluation wall time was 376
seconds. Summary SHA-256:
`ab6be48227adae9013a3d8206b0f2f0649f12737d8c4eb07e37dea9267928e55`, stored at
`tools/learning_pilot/artifacts/style-eval/corrected-all-summary.json`.

There were 225 participant finishes. Classic and Surge each finished 81/81;
Switch finished 63/81. The subsequent main-lab run identified all 18 non-finishes
as `standard_deadline` DNFs: the evaluator had left production deadlines enabled
despite M4B's deadline-disabled completion gate. This is a misconfigured baseline
pending the deadline repair, not a final Switch completion result. PASS means the
instrumentation and row-execution checks passed, not that every policy finished
or that a style was good.
The main-lab deadline-enabled baseline is stored at
`tools/learning_pilot/artifacts/style-eval/switch-deadline-baseline-summary.json`
with SHA-256
`f845fcfcb4daba6a5fe30c7f76e3c736ad2aa14fa64902fef4c1420cfe0a281b`.

The subsequent deadline-disabled main-lab rerun still finishes Switch 63/81.
Its remaining 18 episodes terminate at the 600-second safety cap, with zero
refusals/errors and mean recovery count 25.33. Surge finishes 81/81. The current
Switch actor is therefore a failed bounded pilot, not an acceptable M4B result.

### Exact old/new aggregates

Values are totals over each policy's 81 rows. The comparison combines the
product repair, corrected pass metric and, for Surge/Switch, the newly applied
one-hot style inputs. It is not a controlled estimate of any one change.

| Policy | Metric | Old invalid | New | Change |
| --- | --- | ---: | ---: | ---: |
| Classic | Realized passes | 378 | 263 | -115 |
| Classic | Pass attempts | 0 | 1037 | +1037 |
| Classic | Commit decisions | 4500 | 4557 | +57 |
| Classic | Commit runs | 15 | 252 | +237 |
| Classic | Cutback commands | 0 | 4012 | +4012 |
| Classic | Forward pressure seconds | 0 | 1097.016667 | +1097.016667 |
| Classic | Defensive pressure seconds | n/a | 604.866667 | new |
| Classic | Proximity ticks | 0 | 18561 | +18561 |
| Classic | Safety interventions | n/a | 22 | new |
| Classic | Participant finishes | 81 | 81 | 0 |
| Surge | Realized passes | 378 | 351 | -27 |
| Surge | Pass attempts | 0 | 462 | +462 |
| Surge | Commit decisions | 4845 | 6729 | +1884 |
| Surge | Commit runs | 30 | 657 | +627 |
| Surge | Cutback commands | 0 | 2526 | +2526 |
| Surge | Forward pressure seconds | 0 | 636.400000 | +636.400000 |
| Surge | Defensive pressure seconds | n/a | 397.150000 | new |
| Surge | Proximity ticks | 0 | 9771 | +9771 |
| Surge | Participant finishes | 81 | 81 | 0 |
| Switch | Realized passes | 378 | 147 | -231 |
| Switch | Pass attempts | 18 | 147 | +129 |
| Switch | Commit decisions | 11562 | 17697 | +6135 |
| Switch | Commit runs | 591 | 981 | +390 |
| Switch | Cutback commands | 0 | 1572 | +1572 |
| Switch | Forward pressure seconds | 0 | 320.650000 | +320.650000 |
| Switch | Defensive pressure seconds | n/a | 86.550000 | new |
| Switch | Proximity ticks | 0 | 120 | +120 |
| Switch | Participant finishes | 81 | 63 | -18 |

Forward pressure totals are exactly 65,821, 38,184 and 19,239 ticks for Classic,
Surge and Switch. Defensive pressure totals are exactly 36,292, 23,829 and 5,193
ticks. Seconds above are those tick counts divided by 60 and rounded to six
places.

### New per-family pass and pressure totals

Each cell is `passes / forward ticks / defensive ticks` over 27 rows.

| Policy | slower_lead | faster_pursuer | off_line_recovery |
| --- | --- | --- | --- |
| Classic | 97 / 24303 / 2091 | 70 / 20203 / 33004 | 96 / 21315 / 1197 |
| Surge | 162 / 13194 / 3882 | 72 / 15306 / 19605 | 117 / 9684 / 342 |
| Switch | 54 / 8262 / 24 | 75 / 5586 / 5160 | 18 / 5391 / 9 |

These measurements do not establish useful style behavior. No policy was tuned
to this held-out run.

## Final deadline-disabled tactical re-run

After the evaluator's production deadline was disabled, the same 243-row
instrumentation was rerun for 515 seconds. It again passed 243/243 rows, 21/21
self-checks, 9/9 negative-counter refusals and probe rc 74. The final summary is
stored at
`tools/learning_pilot/artifacts/style-eval/corrected-deadline-disabled-all-summary.json`
with SHA-256
`5a8d9e772ee988146a90fbfb30655979f08be2bc1c3e8a4a582ab296a9df4e85`.

| Policy | Finishes | Passes | Attempts | Commit decisions | Commit runs | Cutbacks | Forward pressure (s) | Defensive pressure (s) | Proximity ticks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic | 81/81 | 263 | 1037 | 4557 | 252 | 4012 | 1097.016667 | 604.866667 | 18561 |
| Surge | 81/81 | 351 | 462 | 6729 | 657 | 2526 | 636.400000 | 397.150000 | 9771 |
| Switch | 63/81 | 147 | 147 | 42552 | 2421 | 2631 | 503.600000 | 86.550000 | 120 |

Classic and Surge totals are unchanged because their episodes finished before
the old deadline. Switch's much larger commit totals reflect its longer,
non-finishing episodes. The main lab identifies those 18 episodes as safety-cap
terminations. These final metrics supersede the deadline-enabled tactical table
above and still do not establish acceptable Switch behavior or M4B acceptance.
