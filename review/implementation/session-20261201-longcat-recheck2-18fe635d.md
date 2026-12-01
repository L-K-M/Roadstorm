# Scoped recheck A of the corrected candidate

- Model/provider: LongCat 2.5 via Pi (`longcat/LongCat-2.5`), session `01a2330a-048e-77cb-9089-6a4f51314e7c`
- Date: 2026-12-01 (UTC)
- Corrected candidate: `9be90a4a7bdf1a34bbf1583d91549e757a33d262` (short `9be90a4`, HEAD)
- Previously reviewed candidate: `02577a4dfc2f945ddfea937bdab406c2941a8eb6`
- Repository: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`
- Method: read-only recheck. Clean `git archive 9be90a4` extraction at
  `/tmp/roadstorm-recheck-A.Oc4F1Z/clean`; the documented runner was executed
  from that clean archive with a private stage and lock. No product source, Git
  state, branch, worktree, clone, chat or agent was changed or created. The only
  mutation performed was on a scratch stage copy of the generated corpus for the
  D6 negative control; the repository stayed clean (`git status --short` empty
  apart from another reviewer's untracked report).
- Verdict: **pass** (all six claimed fixes verified; residual non-blocking
  documentation/evidence items listed below)

## Files inspected

- `tools/demonstration_lab/run_validation.sh`, `generate_corpus.gd`,
  `validate_corpus.gd`, `corpus_contract.gd`, `schema.json`, `README.md`,
  `failure_probe.gd`
- `tools/demonstration_lab/classic_demonstrations.jsonl{,.meta.json,.train.jsonl,
  .validation.jsonl,.evaluation.jsonl}`
- `docs/evidence/learning-corpus-20261201.md`, `docs/STATUS.md`
- `tools/learning_pilot/pilot.py`, `test_pilot.py`, `README.md`,
  `artifacts/{actor.json,model_card.json,summary.json}`,
  `artifacts/ppo/{actor.json,model_card.json,summary.json}`
- `src/learning/race_training_bridge.gd` (action-name constant only)
- `review/implementation/session-20261201-longcat-54e1cfc7.md`,
  `review/implementation/session-20261201-stepfun-a0c06f8f.md` (prior findings)

## Commands run

- `git log/show/rev-parse/ls-files/diff` for `9be90a4`, `02577a4`, `7357a9b`,
  `e0d0095`; `git status --short`.
- `shasum -a 256`, `wc -l`, `stat`, and Python JSON inspection of the committed
  corpus, metadata and three split files.
- `git archive 9be90a4 | tar -x -C /tmp/roadstorm-recheck-A.Oc4F1Z/clean`.
- Clean-candidate runner (private stage/lock, 1800 s per engine call):

  ```sh
  KEEP_SCRATCH=1 ROADSTORM_STAGE_DIR=/tmp/roadstorm-recheck-A.Oc4F1Z/stage \
  ROADSTORM_GODOT_LOCK=/tmp/roadstorm-recheck-A.Oc4F1Z/godot.lock \
  tools/demonstration_lab/run_validation.sh \
    --project /tmp/roadstorm-recheck-A.Oc4F1Z/clean \
    --stage-dir /tmp/roadstorm-recheck-A.Oc4F1Z/stage \
    --timeout 1800 --log /tmp/roadstorm-recheck-A.Oc4F1Z/validation.log
  ```

  Outcome: exit 0, `[demonstration] PASS`, source archive SHA-256
  `4521bfb30eebe0e27d05964278fac29107aa7c46befed45a1423d0fbb54d14bc`,
  `DEMONSTRATION_VALIDATION_SUMMARY {"cases":8,"cases_passed":8,"checks":121564,
  "checks_failed":0,"pass":true,"transitions":24300}`, probe
  `{"actual_consumed_ticks":12,"bridge_decision_ticks":12,"expected_exit_code":73,
  "expected_incorrectly":11,"pass":false}`.
- Fresh-vs-committed identity: `shasum -a 256` of the freshly generated corpus and
  splits in the private stage, compared with the committed files and metadata.
- `work/learning-venv/bin/python tools/learning_pilot/test_pilot.py`: 8/8 OK.
- `work/learning-venv/bin/python tools/learning_pilot/test_ppo.py`: 4/4 OK.
- `work/learning-venv/bin/python tools/learning_pilot/pilot.py --validate-only`:
  `{"valid": true, "rows": 24300, "sha256": "2e11d99b…81497", "train": 18900,
  "validation": 5400}`.
- D6 negative control: removed `scenario_id` from record 1 of the scratch stage
  corpus, ran `godot --headless --fixed-fps 60 --path <stage>/src --script
  res://tools/demonstration_lab/validate_corpus.gd`; then restored the corpus.
- `awk -F '"' '/"corpus_sha256"/ {print $4; exit}' …meta.json` simulation.
- SHA-256 checksum verification of both committed actor tensors.

## Recheck of the six findings

### D1. Documented corpus runner from a clean checkout — verified

The runner no longer hashes the tracked JSONL. It generates in the private
stage and compares the fresh corpus digest with the fresh metadata `corpus_sha256`
(`run_validation.sh:60-72`). The `awk` pattern is quote-anchored, so it selects
`corpus_sha256` and not the alphabetically earlier `committed_corpus_sha256`
(simulated: returns `2e11d99b…81497`).

From the clean `git archive 9be90a4` extraction the runner passed end to end
(exit 0, 8/8 cases, 121,564 checks, 0 failed, probe rc 73). The fresh corpus and
all three fresh splits are byte-identical to the committed artifacts:

| Artifact | Fresh SHA-256 | Committed SHA-256 | Match |
| --- | --- | --- | --- |
| corpus | `2e11d99b17b0d26b05efa67d11f315304ebb5047385293e464bf3fea92381497` | same | yes |
| train | `1c32dff67e8def96f2426750ca3e82864f1b84877a1d4f505e9e894b441864e7` | same | yes |
| validation | `53afe462c4ad0d5e84befbe1d6388a159e72f3d2d0d8fde2effb9bb64eee1171` | same | yes |
| evaluation | `9b87baafff6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1` | same | yes |

The corpus is 85,876,778 bytes (85.88 MB), the largest tracked file; no tracked
file reaches 100,000,000 bytes. The candidate therefore satisfies GitHub's
100 MB per-file limit and the generator reproduces the committed bytes exactly.

Note (not a defect): because the runner compares fresh corpus to fresh metadata
rather than to the committed digest, the pass establishes generator/meta
self-consistency; byte-identity with the committed corpus was established here
by direct hashing, not by the runner.

### D2. Splits shared every seed — verified

`generate_corpus.gd:193-210` ranks whole seeds and assigns each seed to exactly
one split (`SPLIT_NAMES[rank % 3]`); families stay with their seed. The committed
metadata and split files confirm three disjoint seed sets:

- train: `1101, 1707, 5505`
- validation: `1808, 1909, 4404`
- evaluation: `2202, 3303, 6606`

Each split has 8,100 rows, 9 groups, 900 transitions per difficulty/personality
pair and 2,700 per family; all nine seeds appear exactly once. The validator now
asserts seed-set disjointness (`validate_corpus.gd:192-229`): per-split seed
count, per-seed family/group counts, `seed appears in only one split`, actual
versus manifest seed lists, and `manifest covers every seed exactly once`. The
manifest schema is `roadstorm.demonstrations.splits.v3`.

### D3. schema/contract/loader disagreed on scenario identity — verified

`schema.json` requires `scenario_id` and `scenario_family`; `corpus_contract.gd`
`FIELDS` now includes both and validates `scenario_id == seed/family`;
`pilot.py` `validate_record` requires both and checks the same identity and the
nine-seed enum. The committed corpus carries both fields on every record
(verified for all 24,300 rows). `test_pilot.py` adds
`test_omitted_scenario_identity_fields_are_refused` (8/8 pass) and the lab
validator adds missing-id/missing-family mutations to its negative probe (9/9
pass). The schema `scenario_seed` enum, `corpus_contract.SEEDS` and
`pilot.SCENARIO_SEEDS` name the same nine seeds.

### D4. Stale overlap prose — verified

`generate_corpus.gd:76-78`, `tools/demonstration_lab/README.md:50-52` and
`docs/evidence/learning-corpus-20261201.md:100-101,169-170` now state that the
100 m road-sample/neighbor overlap was fixed in `e0d0095` and is no longer a
product issue. The generated corpus has zero nonzero features in absent neighbor
slots (enforced by the contract and the 24,302-check record case). No stale
"overlap remains" prose was found in the tool or evidence files.

### D5. Exported action labels — verified with one residual

`pilot.py:28` defines `ACTION_NAMES = ["steer","throttle","brake","handbrake"]`,
matching `src/learning/race_training_bridge.gd:21`, and `export_actor` uses it.
The regenerated `artifacts/actor.json` and `model_card.json` report that order,
and `test_export_uses_bridge_action_names` passes. Residual: the historical
`artifacts/ppo/actor.json` / `model_card.json` (revision `21bfb98`, pre-fix,
deliberately not regenerated) still carry
`["lateral_target","pace","pass_commitment","drift_preference"]`. See
additional observation F.

### D6. Validator crash on missing scenario identity — verified

`validate_corpus.gd:157-166` now guards both `parts.size() < 2` and unknown
families before indexing `expected_by_family`. Reproduced the prior failure mode
on the scratch stage corpus with `scenario_id` removed from record 1: the
validator exited 1 with clean failures (`record 1: missing field scenario_id`,
`unknown scenario family: rookie`) and **0** `SCRIPT ERROR` lines. The crash is
gone.

## Additional observations (non-blocking)

- **A. Self-contradictory BC limitation (previously flagged, still present).**
  `tools/learning_pilot/pilot.py:320` hardcodes `"Corpus below 20,000
  transitions"` in `limitations`. The regenerated `artifacts/summary.json`
  reports `"below_20000_requirement": false` and `artifacts/model_card.json`
  reports `"corpus_transitions": 24300` while listing the same false exclusion.
  This is the hardcoded-limitation bullet from the prior LongCat review; it is
  outside the six scoped findings but remains a factual error in committed
  evidence.
- **B. `tools/learning_pilot/README.md:8-10`** says the committed historical
  actor artifacts came from the earlier 3,240-transition corpus and were not
  regenerated. The BC artifacts were regenerated (summary revision `387d4d0`,
  corpus 24,300, 88,800 optimizer steps); only the PPO artifacts remain
  historical. The sentence is inaccurate for BC.
- **C. `tools/learning_pilot/README.md:112-113`** quotes a committed validation
  maximum absolute error of `8.642673492431641e-07`; the regenerated summary's
  `export.numpy_max_abs_error_validation` is `1.9073486328125e-06`, matching the
  corpus evidence document.
- **D. `tools/demonstration_lab/README.md:66-67`** says each split has "1,000
  transitions per difficulty/personality pair and 900 per family". The measured
  and evidence values are 900 per pair and 2,700 per family.
- **E. `docs/STATUS.md:840`** still says the generated 108.92 MB JSONL "is not
  committed"; this candidate commits the 85,876,778-byte corpus. This is stale
  scale/commit prose, not overlap prose.
- **F. Historical PPO action labels.** `artifacts/ppo/actor.json` and its model
  card retain the pre-fix action order (revision `21bfb98`). The exporter is
  fixed and the BC artifact is correct, but a consumer of the PPO artifact can
  still misread its outputs; its revision field is the only signal that it is
  pre-fix.
- **G. Runner default timeout.** `run_validation.sh:8` defaults to 300 s per
  engine call. The measured generation time for 24,300 transitions was about
  9 m 55 s, so the README's bare `tools/demonstration_lab/run_validation.sh`
  command would time out; the documented `--timeout 900`/`1200` invocations
  pass.

## Capability limits

- The full runner was executed once from the clean archive with `--timeout
  1800`; the result above is that run. BC/PPO training was not rerun; the
  committed artifacts were checked by hash, summary fields and their test
  suites.
- The D2 seed-disjointness assertion was verified by code inspection and by the
  committed data; no separate negative mutant of the split files was run.
- The D6 negative control mutated a scratch stage copy, not the repository.
- No visual, audible, gamepad, target-OS, Jolt-contact or full-race evaluation
  was performed. Nothing here implies M4B or release acceptance.

## Verdict

**pass.** All six claimed fixes are verified on the clean `9be90a4` candidate:
the documented runner passes from `git archive 9be90a4` and reproduces the
committed corpus and splits byte-for-byte; the corpus is 85,876,778 bytes, under
GitHub's 100 MB limit; splits are seed-disjoint and the validator asserts it;
schema, contract and loader require `scenario_id`/`scenario_family` consistently;
the overlap prose is updated; the exporter and current BC artifact use the bridge
action order; and the missing-identity validator crash is guarded and reproduced
as a clean failure. The additional observations A-G are residual documentation
and evidence-artifact inaccuracies, not defects in the six fixes; A and F were
previously flagged and remain open.
