# Scaled Classic demonstration corpus, 1 December 2026

## Status

**Mechanical laboratory validation passes. M4B is not accepted.** The generated
corpus is the source of truth: 32,400 legal transitions, balanced across all
nine difficulty/personality pairs, with three exact whole-group splits. The
private-source runner regenerates the same bytes, passes all eight validator
cases, and observes the deliberate probe's required failure.

The generated JSONL corpus (108.92 MB) exceeds GitHub's 100 MB file limit, so
it is not committed. Regenerate it deterministically with
`tools/demonstration_lab/run_validation.sh --timeout 1200 --log <log>`; the
runner reproduces the corpus, the three split files and the metadata with the
hashes below. The committed source of truth is the generator, contract,
schema, validator and this evidence record.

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
- Matrix: 12 deterministic seeds (`1101, 2202, 3303, 4404, 5505, 6606, 1707,
  1808, 1909, 2010, 2111, 2212`), three scenario families, nine
  difficulty/personality pairs, 100 decisions per scenario: 36 groups and 324
  scenarios. Families are `slower_lead`, `faster_pursuer`, `off_line_recovery`.
- Generation failures: zero teacher refusals, zero rejected steps, zero contract
  failures and zero incomplete scenarios. No scenario reaches a terminal outcome.
- No network, generation service, creative asset pack, paid helper, Git mutation
  or product-code edit was used for this validation.

## Corpus identity

| Property | Value |
| --- | --- |
| File | `tools/demonstration_lab/classic_demonstrations.jsonl` |
| Transitions | 32,400 |
| Bytes | 114,207,051 |
| SHA-256 | `c9356826a043b870a10cbbd5dd07e31ef3204027ec4b8cd448bea160afb63dfc` |
| Difficulty/personality balance | 3,600 transitions per pair |
| Scenario balance | 100 transitions per scenario |

Decision counts are 31,791 `follow_line`, 213 `recover`, 168 `follow_leader`,
144 `defend`, 48 `overtake_left` and 36 `overtake_right`.

## Split identity

All splits contain 10,800 transitions, 12 whole groups, 3,600 transitions per
difficulty/personality pair and 3,600 transitions per family. No scenario group
appears in more than one split. The method ranks whole seeds by SHA-256, assigns
them round-robin, and rotates families across splits. All 12 seeds occur in
each split because their three families are assigned to different splits.

| Split | Bytes | SHA-256 |
| --- | ---: | --- |
| train | 38,114,350 | `c05a5710a521c13a9697c6086700abe0acfc534d3d3636be49848e668884e047` |
| validation | 38,057,066 | `fac08fe614948647e3eb4a750902a6031e4a900847bd209e2436e1269aae7290` |
| evaluation | 38,035,635 | `994a0e5acc1bd528240f8de492951cd354780b02f6696e5064e0b228e75ad2e1` |

Files use the suffix `.train.jsonl`, `.validation.jsonl` and `.evaluation.jsonl`
on the corpus filename. Exact assignments, ranks, counts and hashes are in
`classic_demonstrations.jsonl.meta.json`.

## Replay diagnosis

The replay case now invokes `Collector.scenario()` with the complete argument
list `(seed, difficulty, personality, family, steps)` and compares parsed replay
records with the committed prefix structurally. The former record-by-record JSON
comparison conflated Godot runtime numeric types and values parsed from JSON;
it could report differences after serialization round trips rather than actual
simulation divergence.

The comparison uses a tight `1e-12` relative tolerance for numeric round-trip
representation only, while requiring identical structure, strings, integer
counts and record membership. This is not the determinism oracle: the runner
regenerates all 32,400 transitions in a fresh private process and requires the
complete corpus SHA-256 to remain exactly
`c9356826a043b870a10cbbd5dd07e31ef3204027ec4b8cd448bea160afb63dfc`. Thus the
final check establishes byte-identical same-seed generation, not merely replay
within tolerance.

The generator's tick-zero handling was also corrected before this run: traffic
is arranged after `reset()`, the tick-zero snapshot is refreshed with
`_record_traffic()`, and the first observation is read afresh rather than taken
from reset's stale cache. At least two neighbors remain in range. The known
bridge overlap between the 100 m road sample and absent-neighbor features is
avoided by scenario setup, not by relaxing the contract or editing observations.

## Validation

Command:

```sh
tools/demonstration_lab/run_validation.sh --timeout 900 \
  --log /tmp/e4d0acd7-validation.log
```

Result: exit 0, `[demonstration] PASS`, 8/8 cases and 161,966/161,966 checks.
The validated private source archive SHA-256 is
`6a106ae45f8a58f297183ff8fa21966060fd279410a3cacb77f9ec4695810ae3`.

| Case | Checks | Failed |
| --- | ---: | ---: |
| manifest_and_engine | 10 | 0 |
| record_contract | 32,402 | 0 |
| minimum_and_balanced_coverage | 370 | 0 |
| temporal_links | 96,552 | 0 |
| scenario_family_opportunities | 13 | 0 |
| disjoint_split_manifests | 32,511 | 0 |
| first_scenario_replay | 101 | 0 |
| negative_contract_probe | 7 | 0 |

The deliberate probe exits 73 and reports `pass:false`,
`actual_consumed_ticks:12`, `bridge_decision_ticks:12` and
`expected_incorrectly:11`. The runner requires exactly this distinctive result.

The unchanged learning pilot also accepts the corpus:

```sh
work/learning-venv/bin/python tools/learning_pilot/pilot.py --validate-only
```

Result: exit 0, `valid:true`, 32,400 rows, corpus SHA-256
`c9356826a043b870a10cbbd5dd07e31ef3204027ec4b8cd448bea160afb63dfc`, train
25,800 and validation 6,600. The pilot's two-way validation split is separate
from the lab's three-way train/validation/evaluation manifest.

## Remaining coverage gaps

- The manifest explicitly records 144 scenario-level opportunity gaps. The
  teacher mostly follows the line; overtaking and defense are rare, and some
  scenarios never emit their family's target decision.
- All scenarios are capped at 100 decisions. There are no finished or truncated
  episodes, so terminal prediction and long-horizon behavior are untested.
- Coverage is one committed 1,000 m Riviera slice with seven opponents. It does
  not establish other tracks, surfaces, weather, traffic densities or car setups.
- The bridge's 100 m road-sample/neighbor overlap remains a product-code issue.
  This corpus avoids absent-slot exposure through setup; it does not fix or
  certify the bridge feature layout.
- The external Classic teacher is not the integrated M4.3 demonstration path.
- No learned style separation, BC/PPO quality, Jolt contact fidelity, gameplay
  readiness or release readiness is established. **M4B is not accepted.**
