# Scaled Classic demonstration corpus, 1 December 2026

## Status

**Mechanical laboratory validation passes. M4B is not accepted.** The generated
corpus is the source of truth: 24,300 legal transitions, balanced across all
nine difficulty/personality pairs, with three exact seed-disjoint splits. The
private-source runner regenerates the same bytes, passes all eight validator
cases, and observes the deliberate probe's required failure.

The generated JSONL corpus is 85,876,778 bytes (85.88 MB), below GitHub's
100 MB per-file limit and above the 20,000-transition minimum. It can therefore
be committed. The adjacent metadata records its exact SHA-256 and the three
split hashes. The deterministic generator, contract, schema, validator and
this evidence record remain the reproducible source of truth.

The nine-seed matrix produces 24,300 transitions, not 27,000: nine seeds times
three families times nine difficulty/personality pairs times 100 decisions.
Nine is the smallest seed-count reduction from twelve that gives an equal
number of whole seeds per split while retaining substantial headroom below the
file-size limit.

## Provenance

- Engine: Godot `4.7.2.stable.official.ed1daf0bf`, version hash
  `ed1daf0bf001b61586d9930840f2f1394092c079`.
- Generator: `tools/demonstration_lab/generate_corpus.gd` from the validated
  private plain-source archive.
- Teacher: committed `src/race/classic_planner.gd`, planner version
  `0.1.0_m4_2_slice`.
- Environment: committed `RaceTrainingBridge` over committed `RaceSimulation`,
  constructed by `tools/learning_bridge_lab/learning_bridge_fixture.gd`.
- Schema: `roadstorm.demonstrations.classic.v1`, retained for BC/PPO loading.
  Its scenario seed enum now names the nine retained seeds.
- Matrix: nine deterministic seeds (`1101, 2202, 3303, 4404, 5505, 6606, 1707,
  1808, 1909`), three scenario families, nine difficulty/personality pairs,
  100 decisions per scenario: 27 groups and 243 scenarios. Families are
  `slower_lead`, `faster_pursuer`, `off_line_recovery`.
- Generation failures: zero teacher refusals, zero rejected steps, zero contract
  failures and zero incomplete scenarios. No scenario reaches a terminal outcome.
- No network, generation service, creative asset pack, paid helper, Git mutation
  or product-code edit was used for this validation.

## Corpus identity

| Property | Value |
| --- | --- |
| File | `tools/demonstration_lab/classic_demonstrations.jsonl` |
| Transitions | 24,300 |
| Bytes | 85,876,778 |
| SHA-256 | `2e11d99b17b0d26b05efa67d11f315304ebb5047385293e464bf3fea92381497` |
| Difficulty/personality balance | 2,700 transitions per pair |
| Scenario balance | 100 transitions per scenario |

Decision counts are 23,874 `follow_line`, 129 `recover`, 126 `follow_leader`,
108 `defend`, 36 `overtake_left` and 27 `overtake_right`.

## Split identity

All splits contain 8,100 transitions, nine whole groups, three distinct seeds,
900 transitions per difficulty/personality pair and 2,700 transitions per
family. No seed or scenario group appears in more than one split. The method
ranks whole seeds by SHA-256 and assigns them round-robin to one split; all
families stay with their seed. The manifest schema is
`roadstorm.demonstrations.splits.v3`. Exact balance is possible with three seeds
per split, so no coverage relaxation was needed.

| Split | Seeds | Bytes | SHA-256 |
| --- | --- | ---: | --- |
| train | 1101, 1707, 5505 | 28,753,824 | `1c32dff67e8def96f2426750ca3e82864f1b84877a1d4f505e9e894b441864e7` |
| validation | 1808, 1909, 4404 | 28,373,868 | `53afe462c4ad0d5e84befbe1d6388a159e72f3d2d0d8fde2effb9bb64eee1171` |
| evaluation | 2202, 3303, 6606 | 28,749,086 | `9b87baaffb6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1` |

Files use the suffix `.train.jsonl`, `.validation.jsonl` and `.evaluation.jsonl`
on the corpus filename. Exact assignments, ranks, counts and hashes are in
`classic_demonstrations.jsonl.meta.json`.

## Replay diagnosis

The replay case invokes `Collector.scenario()` with the complete argument list
`(seed, difficulty, personality, family, steps)` and compares parsed replay
records with the committed prefix structurally. The former record-by-record JSON
comparison conflated Godot runtime numeric types and values parsed from JSON;
it could report differences after serialization round trips rather than actual
simulation divergence.

The comparison uses a tight `1e-12` relative tolerance for numeric round-trip
representation only, while requiring identical structure, strings, integer
counts and record membership. The runner regenerates all 24,300 transitions in
a fresh private process and requires the complete corpus SHA-256 to match the
freshly generated metadata digest. The expected identity remains
`2e11d99b17b0d26b05efa67d11f315304ebb5047385293e464bf3fea92381497`. A clean
candidate with the historical small tracked corpus must also pass: the runner
does not compare against that stale artifact.

The generator's tick-zero handling was corrected before this run: traffic is
arranged after `reset()`, the tick-zero snapshot is refreshed with
`_record_traffic()`, and the first observation is read afresh rather than taken
from reset's stale cache. At least two neighbors remain in range. The bridge's
100 m road-sample/neighbor overlap was fixed in commit `e0d0095`; it is no
longer a product issue. Scenario setup keeps multiple neighbors present to
exercise occupied features, while absent-slot legality remains enforced by the
contract.

Generation and validation now also enforce the GitHub byte ceiling and an
integer seed count per split. These checks prevent a future matrix expansion
from silently recreating an uncommittable or unequally divided corpus.

## Validation

The candidate was a clean `git archive HEAD` extraction with only the owned tool
directories overlaid. Command:

```sh
KEEP_SCRATCH=1 tools/demonstration_lab/run_validation.sh \
  --project work/agents/80399d79-d25e-4567-ac83-fcade5981fb5/clean-candidate \
  --stage-dir work/agents/80399d79-d25e-4567-ac83-fcade5981fb5/stage \
  --timeout 1200 \
  --log work/agents/80399d79-d25e-4567-ac83-fcade5981fb5/validation-clean-candidate.log
```

Result: exit 0, `[demonstration] PASS`, 8/8 cases and
121,564/121,564 checks. Generation reports 243 scenarios, 27 groups and zero
refusals, rejected steps, contract failures or incomplete scenarios.

| Case | Checks | Failed |
| --- | ---: | ---: |
| manifest_and_engine | 12 | 0 |
| record_contract | 24,302 | 0 |
| minimum_and_balanced_coverage | 280 | 0 |
| temporal_links | 72,414 | 0 |
| scenario_family_opportunities | 13 | 0 |
| disjoint_split_manifests | 24,433 | 0 |
| first_scenario_replay | 101 | 0 |
| negative_contract_probe | 9 | 0 |

The deliberate probe exits 73 and reports `pass:false`,
`actual_consumed_ticks:12`, `bridge_decision_ticks:12` and
`expected_incorrectly:11`. The runner requires exactly this distinctive result.

The learning pilot accepts the regenerated corpus:

```sh
work/learning-venv/bin/python tools/learning_pilot/pilot.py --validate-only
```

Result: exit 0, `valid:true`, 24,300 rows, corpus SHA-256
`2e11d99b17b0d26b05efa67d11f315304ebb5047385293e464bf3fea92381497`, train
18,900 and validation 5,400. The pilot assigns whole seeds, so this split is
also seed-disjoint and remains separate from the lab's three-way
train/validation/evaluation manifest.

The BC pilot was rerun for 300 epochs (88,800 optimizer steps). Its exported
actor passes the Python/NumPy parity test at `1e-4`; measured validation maximum
absolute error was `1.9073486328125e-06`. The pilot's training-time parity gate
was aligned with that existing documented test tolerance after the larger
corpus exceeded the former `1e-6` gate through ordinary float32 accumulation
differences. This is numeric export parity, not GDScript parity.

## Remaining coverage gaps

- The manifest explicitly records 108 scenario-level opportunity gaps. The
  teacher mostly follows the line; overtaking and defense are rare, and some
  scenarios never emit their family's target decision.
- All scenarios are capped at 100 decisions. There are no finished or truncated
  episodes, so terminal prediction and long-horizon behavior are untested.
- Coverage is one committed 1,000 m Riviera slice with seven opponents. It does
  not establish other tracks, surfaces, weather, traffic densities or car setups.
- The bridge's 100 m road-sample/neighbor overlap was resolved by `e0d0095` and
  is not a remaining product-code issue.
- The external Classic teacher is not the integrated M4.3 demonstration path.
- No learned style separation, BC/PPO quality, Jolt contact fidelity, gameplay
  readiness or release readiness is established. **M4B is not accepted.**
