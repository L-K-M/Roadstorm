# Session review A: bridge fix, scaled corpus, BC/PPO pilots

- Model/provider: LongCat 2.5 via Pi (`longcat/LongCat-2.5`)
- Date: 2026-12-01 (UTC)
- Candidate SHA: `02577a4dfc2f945ddfea937bdab406c2941a8eb6` (HEAD)
- Scope reviewed: `e0d0095` (road-ahead overlap fix), `7357a9b` (32,400-transition
  corpus generator/validator/evidence), `a65abd0`/`21bfb98`/`a940b23`/`317d03b`
  (BC and PPO pilots and their evidence).
- Verdict: **changes required**

## Files inspected

- `src/learning/race_training_bridge.gd`
- `tools/learning_bridge_lab/validate_learning_bridge_lab.gd`
- `schemas/observation/observation_record.schema.json`
- `tools/demonstration_lab/{generate_corpus.gd,validate_corpus.gd,corpus_contract.gd,schema.json,README.md,run_validation.sh}`
- `docs/evidence/learning-corpus-20261201.md`
- `tools/learning_pilot/{pilot.py,ppo_pilot.py,bridge_env.py,bridge_transport.gd,test_pilot.py,test_ppo.py,failure_probe_ppo.py,README.md}`
- `docs/evidence/{learning-pilot,ppo-pilot}-20261201.md`
- `tools/learning_pilot/artifacts/{summary.json,model_card.json,actor.json}` and `artifacts/ppo/{summary.json,model_card.json,actor.json}`
- `docs/STATUS.md`, `tools/demonstration_lab/classic_demonstrations.jsonl{,.meta.json}`
- Retained private stage `work/tmp/demonstration-lab-stage.GRhkS1/` (generated 32,400 corpus, splits, `source.tar`, logs)

## Commands run

- `git log/show/rev-parse/ls-files` for the candidate and the four commits above.
- `shasum -a 256`, `wc -l`, Python JSON inspection of the committed corpus and the
  retained generated corpus/splits.
- `tools/learning_bridge_lab/run_validation.sh --steps 100 --timeout 200`:
  `[learning-bridge] PASS`, `LEARNING_BRIDGE_SUMMARY {"pass":true,"cases":8,"checks":591,"failures":0}`,
  client 26 checks, probe rc 73.
- `work/learning-venv/bin/python tools/learning_pilot/pilot.py --validate-only`
  on the committed checkout: `rows: 3240`, SHA `0d8454…`, train 2,640, validation 600.
- `work/learning-venv/bin/python tools/learning_pilot/test_pilot.py`: 6/6 OK.
- `work/learning-venv/bin/python tools/learning_pilot/test_ppo.py`: 4/4 OK.
- `pilot.load_corpus` + `pilot.deterministic_split` on the retained generated corpus:
  32,400 rows, SHA `c93568…`, train 25,800, validation 6,600.
- Scratch copy of the committed checkout + `godot --headless --script
  res://tools/demonstration_lab/validate_corpus.gd`: `SCRIPT ERROR: Invalid access
  to property or key 'rookie' …`, nonzero exit.
- Inspected the retained stage: 32,400 rows, 3,600 per difficulty/personality,
  splits 10,800 each (12 groups, 12 seeds, 9 pairs, 3 families at 3,600), decision
  counts matching the evidence, 0 nonzero features in absent neighbor slots.

## Capability limits

- Did not run the full `tools/demonstration_lab/run_validation.sh` regeneration
  (the retained run took ~13 minutes). The `expected`/`actual` mismatch was
  established from the committed hashes and the generator constants, not a full rerun.
- Did not rerun BC or PPO training; the committed artifacts were checked against
  their evidence by hash/loss/reward, and their tests were run.
- The evidence's private source archive SHA `6a106ae4…` is not reproducible here;
  the retained stage's `source.tar` hashes to `cf89f82a…`.
- The Python observation-contract validator is a fixtures validator; no test runs
  it over live bridge observations, so bridge/schema normalization parity was
  checked by inspection only.

## Ranked actionable findings

### D1. High: stale committed corpus breaks the documented regeneration runner and contradicts the corpus evidence

- `tools/demonstration_lab/classic_demonstrations.jsonl` is tracked (added in
  `141e792`) and contains 3,240 rows / 11,266,329 bytes / SHA
  `0d8454b825482021f09856e53c51c1a06e48d5d416e75b9a36d2f17bb21ee0a3`
  (`git ls-files`, `wc -l`, `shasum`; `git show HEAD:…meta.json` agrees).
- `generate_corpus.gd:9-14` now generates 12 seeds x 3 families x 9 pairs x 100
  steps = 32,400 rows. The retained generated corpus is 114,207,051 bytes / SHA
  `c9356826a043b870a10cbbd5dd07e31ef3204027ec4b8cd448bea160afb63dfc`.
- `run_validation.sh:60-72` copies the checkout, computes `expected` from the
  copied corpus, regenerates, and fails with `regenerated corpus differs from
  committed corpus` on mismatch. On a fresh clone `expected=0d8454…` and
  `actual=c93568…`, so the documented `run_validation.sh` command fails. The
  evidence's exit-0 run is only reproducible when the working tree already holds a
  previously generated 32,400 corpus (the retained stage's `source.tar` contains
  one).
- `docs/evidence/learning-corpus-20261201.md:11-12,43-45` and
  `tools/demonstration_lab/README.md:56-58` claim 32,400 / `c93568…` at that path;
  `docs/STATUS.md` (last paragraph) says the corpus "is not committed", yet a
  corpus is committed there.
- Fix: remove the stale tracked corpus (the 32,400 file cannot be committed under
  the 100 MB limit) or make the runner skip/flag the known-stale comparison, and
  correct the README/STATUS wording.

### D2. Medium: corpus evidence/README/generator comment say the road-ahead overlap remains, contradicting the fix in the same candidate

- `docs/evidence/learning-corpus-20261201.md:92,143`, `tools/demonstration_lab/README.md:51`,
  `generate_corpus.gd:76-77` all describe the 100 m road sample as overlapping
  neighbor slots and "remaining a product-code issue".
- `src/learning/race_training_bridge.gd:229-236` now indexes the lookaheads
  explicitly (`base := 12 + lookahead_index * 5`), placing 100 m at 22-26. The
  retained generated corpus has 64,296 observations with an absent neighbor slot
  and 0 nonzero absent-slot features. The old committed corpus has 5,589 such
  observations, all with nonzero features, confirming the corruption the fix
  removes.
- Fix: update the three prose/comment sites to state that the candidate fixes the
  overlap and the corpus is generated with the corrected layout.

### D3. Medium: BC/PPO tests, artifacts and evidence are pinned to the old corpus and pre-fix bridge

- `tools/learning_pilot/test_pilot.py:28-29,40,88-90` hardcode 3,240 rows,
  `0d8454…`, 2,640/600 split, 12,600 optimizer steps and `below_20000_requirement`.
  On the generated corpus `pilot.load_corpus`/`deterministic_split` give 32,400 and
  25,800/6,600 (verified), so those assertions fail.
- `tools/learning_pilot/pilot.py:318` hardcodes `"Corpus below 20,000 transitions"`
  regardless of the computed `below_20000_requirement` (line 299); a rerun on
  32,400 would emit a false limitation.
- `docs/evidence/learning-pilot-20261201.md:3-4,17,70-71` and
  `docs/evidence/ppo-pilot-20261201.md:6,66` are scoped to `e62d9d6` / `21bfb98`
  and 3,240 transitions; `tools/learning_pilot/README.md:6,51-53,151` and
  `ppo_pilot.py:273` repeat the old counts. The PPO summary's revision is
  `21bfb98`, before the `e0d0095` bridge fix, so its 512 decisions ran on the
  overlapping layout.
- Fix: update the tests/README/limitations, or explicitly mark the pilot artifacts
  as pre-scaling/pre-fix; rerun BC and PPO on the fixed bridge and 32,400 corpus,
  or record the missing rerun as evidence.

### D4. Low/medium: exported action order does not match the bridge action contract

- `tools/learning_pilot/pilot.py:174` exports
  `order: ["lateral_target","pace","pass_commitment","drift_preference"]`.
  The actor clones the bridge action `["steer","throttle","brake","handbrake"]`
  (`src/learning/race_training_bridge.gd:21`), and `RaceBridgeEnv` consumes that
  four-value action. The four exported labels appear nowhere else in the repo.
- Fix: export the bridge action names (or an explicit mapping) so consumers do not
  misread the outputs.

### D5. Low: corpus validator crashes on a record without `scenario_family`

- `validate_corpus.gd:158-160` derives `family` from `scenario_id` and indexes
  `expected_by_family[family]`. A record lacking `scenario_id`/`scenario_family`
  yields `family="rookie"` from `"/rookie/cautious"`.split("/")[1] and raises
  `SCRIPT ERROR: Invalid access to property or key 'rookie'…` (reproduced on a
  scratch copy of the committed corpus). `corpus_contract.gd:9-11` does not require
  those fields, so invalid input reaches the crash instead of a clean failure.
- Fix: add `scenario_id`/`scenario_family` to `FIELDS`, or guard the lookup and
  report a contract failure.

## Plan mismatches and missing evidence

- M1. No BC or PPO result on the fixed bridge or the 32,400 corpus is recorded.
  The committed BC artifact revision is `e62d9d6` (pre-scaling) and the PPO
  artifact revision is `21bfb98` (pre-fix). The corpus evidence's validation claim
  is not reproducible from the committed checkout (D1), and the retained stage's
  archive hash does not match the evidence's `6a106ae4…`.
- M2. The corpus validator checks split ownership and counts but not the
  documented rank/round-robin assignment method; an arbitrary assignment with the
  same counts would pass. The per-split family count at `validate_corpus.gd:220`
  (`SEEDS.size() * DEFAULT_STEPS * 3` = 3,600) is correct only because
  12 seeds / 3 families = 4 and 4 x 9 pairs = 36 = 12 x 3; a named derivation would
  be safer.

## Verified correct in this candidate

- Bridge fix: `race_training_bridge.gd:229-236` places 20/50/100 m at 12/17/22,
  matching schema `road_ahead` 12-26 and surface grip at 16/21/26. The lab passes
  8 cases / 591 checks / 0 failures, client 26 checks, probe rc 73. The new
  regression (`validate_learning_bridge_lab.gd:175-188`) fails under the old offset
  by inspection (old 100 m base 32 leaves index 26 at 0.0).
- Corpus generator/validator agree on the generated output: 32,400 rows, 3,600 per
  pair, three 10,800-row disjoint whole-group splits, decision counts and split
  hashes matching `docs/evidence/learning-corpus-20261201.md`.
- Pilots genuinely train: `test_pilot.py` 6/6 and `test_ppo.py` 4/4 pass, and the
  committed artifact hashes/losses/rewards match their evidence.

## Verdict

**changes required.** The bridge fix itself is correct and verified, and the
corpus generator/validator are internally consistent for the generated corpus. The
blocking issues are the stale committed corpus that makes the documented
regeneration command fail and contradicts the corpus evidence, and the
overlap/scale claims that the same candidate's fix and scaled corpus supersede.
