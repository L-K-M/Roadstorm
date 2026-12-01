# Scoped recheck B: corrected learning-corpus candidate

- Actual model/provider: StepFun 5 Preview, Pi provider `stepfun`, model `step-5-preview` (`PI_PROVIDER=stepfun`, `PI_MODEL=step-5-preview`).
- Date: 2026-12-01 UTC.
- Corrected candidate: `9be90a4a7bdf1a34bbf1583d91549e757a33d262`.
- Previously reviewed candidate: `02577a4dfc2f945ddfea937bdab406c2941a8eb6`.
- Scope: D1-D6 from the prior learning bridge/corpus/BC review.
- Method: read-only candidate inspection plus executable checks in a disposable plain `git archive` snapshot at `/tmp/roadstorm-recheck2-f11af6a4.urlD0Y/src`. No product source, Git state, branch, worktree, clone, chat or agent was created or changed.
- Verdict: **pass** for the scoped D1-D6 recheck. One new nonblocking documentation arithmetic error is recorded below.

## Results

| Finding | Recheck result | Evidence |
| --- | --- | --- |
| D1 clean-checkout runner | **Fixed** | The documented runner completed from the clean `git archive 9be90a4` snapshot with exit 0. It regenerated 24,300 transitions in its private stage, printed corpus SHA-256 `2e11d99b17b0d26b05efa67d11f315304ebb5047385293e464bf3fea92381497`, and matched that value to the fresh metadata digest. All 8 validator cases passed with 121,564/121,564 checks. The deliberate probe returned the required exit 73 and `pass:false`. |
| D2 shared seeds | **Fixed** | Independent parsing found pairwise-disjoint seed sets: train `{1101,1707,5505}`, validation `{1808,1909,4404}`, evaluation `{2202,3303,6606}`. Each split has 8,100 rows, nine groups, three seeds, 900 rows per difficulty/personality pair and 2,700 rows per family. A controlled mutant moving the `1101/slower_lead` family group into validation made the validator exit 1 with `seed appears in only one split: 1101`, confirming the assertion is active. |
| D3 identity contract disagreement | **Fixed** | `schema.json`, `corpus_contract.gd` and `pilot.py` all require and validate `scenario_id` and `scenario_family`. All 24,300 committed rows contain both and satisfy `scenario_id == scenario_seed/scenario_family`. The pilot omission tests passed, and `pilot.py --validate-only` accepted 24,300 rows. |
| D4 stale overlap prose | **Fixed** | The generator comment, lab README and corpus evidence now identify the 100 m road-sample/neighbor overlap as fixed by `e0d0095`. No remaining prose claiming it is a current product issue was found in the scoped files. |
| D5 exported action labels | **Fixed** | The bridge declares `["steer","throttle","brake","handbrake"]`; `pilot.export_actor()` uses the same order, the committed `actor.json` records it, and the regression test passed. |
| D6 missing-identity validator crash | **Fixed** | Full-validator mutants removing `scenario_id` or `scenario_family` from the first corpus row both exited 1 with structured contract failures and zero `SCRIPT ERROR`, invalid-access or parse errors. The missing-ID mutant also produced the guarded `unknown scenario family: rookie` failure rather than crashing. |

## Corpus size and identity

- Tracked corpus: `tools/demonstration_lab/classic_demonstrations.jsonl`.
- Size: **85,876,778 bytes**, below GitHub's 100 MB per-file limit and the validator's 100,000,000-byte ceiling.
- SHA-256: `2e11d99b17b0d26b05efa67d11f315304ebb5047385293e464bf3fea92381497`.
- Rows: 24,300.
- Regenerated clean-stage size and SHA-256 matched the committed artifact exactly.
- Split SHA-256 values matched the evidence record:
  - train `1c32dff67e8def96f2426750ca3e82864f1b84877a1d4f505e9e894b441864e7`
  - validation `53afe462c4ad0d5e84befbe1d6388a159e72f3d2d0d8fde2effb9bb64eee1171`
  - evaluation `9b87baaffb6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1`

## New nonblocking finding

### N1. Low: README split balance numbers are incorrect

`tools/demonstration_lab/README.md:66-67` says each split has 1,000 transitions per difficulty/personality pair and 900 per family. The committed corpus, fresh metadata, validator and `docs/evidence/learning-corpus-20261201.md:60-62` establish the reverse balance: **900 per difficulty/personality pair and 2,700 per family**. This is a documentation-only arithmetic error; it does not affect generation, validation, split disjointness or the corpus bytes.

Disposition: nonblocking for this scoped recheck. Correct the two README numbers in a later documentation edit.

## Files inspected

- `tools/demonstration_lab/README.md`
- `tools/demonstration_lab/run_validation.sh`
- `tools/demonstration_lab/generate_corpus.gd`
- `tools/demonstration_lab/validate_corpus.gd`
- `tools/demonstration_lab/corpus_contract.gd`
- `tools/demonstration_lab/schema.json`
- `tools/demonstration_lab/classic_demonstrations.jsonl` and its metadata/train/validation/evaluation files
- `tools/learning_pilot/pilot.py`
- `tools/learning_pilot/test_pilot.py`
- `tools/learning_pilot/artifacts/actor.json`
- `src/learning/race_training_bridge.gd`
- `docs/evidence/learning-corpus-20261201.md`
- `docs/OPPONENT_AI.md`
- Prior reports `review/implementation/session-20261201-stepfun-a0c06f8f.md` and `review/implementation/session-20261201-longcat-54e1cfc7.md`

## Commands actually run

Core commands, all against the immutable archive snapshot unless noted:

```sh
git rev-parse HEAD
git status --short
git show -s --format='%H%n%ci%n%s' 9be90a4
git show -s --format='%H%n%ci%n%s' 02577a4dfc2f945ddfea937bdab406c2941a8eb6
git diff --stat 02577a4dfc2f945ddfea937bdab406c2941a8eb6..9be90a4
git diff 02577a4dfc2f945ddfea937bdab406c2941a8eb6..9be90a4 -- \
  tools/demonstration_lab tools/learning_pilot docs/evidence/learning-corpus-20261201.md
git ls-tree -r -l 9be90a4 -- tools/demonstration_lab tools/learning_pilot
git archive 9be90a4a7bdf1a34bbf1583d91549e757a33d262 | tar -x -C "$review_dir/src"
godot --version

ROADSTORM_GODOT_LOCK="$review_dir/godot.lock" KEEP_SCRATCH=1 \
  tools/demonstration_lab/run_validation.sh \
  --project "$review_dir/src" --stage-dir "$review_dir/stage" \
  --timeout 1200 --log "$review_dir/demonstration-validation.log"

work/learning-venv/bin/python tools/learning_pilot/test_pilot.py
work/learning-venv/bin/python tools/learning_pilot/pilot.py --validate-only
shasum -a 256 tools/demonstration_lab/classic_demonstrations.jsonl \
  tools/demonstration_lab/classic_demonstrations.jsonl.*.jsonl
```

I also ran standard-library Python checks over every corpus/split row for required identity fields, identity consistency, pair/family counts and pairwise seed-set disjointness. In the disposable generated stage I ran three full-validator mutants: missing `scenario_id`, missing `scenario_family`, and a seed-family group moved across splits. Each mutant exited 1 without a script error; the split mutant emitted the explicit seed-overlap failure. Original stage files were restored and their hashes rechecked afterward.

The clean runner's preserved outputs are under `/tmp/roadstorm-recheck2-f11af6a4.urlD0Y/`, including `runner.stdout`, `runner.stderr`, `runner.exit`, `demonstration-validation.log`, the retained stage and `mutants/`. These are review scratch artifacts, not repository deliverables.

## Limits

This was a text/source and local headless execution review. I did not rerun BC or PPO training, inspect visuals or audio, test controllers or target operating systems, evaluate Jolt contact fidelity, or assess learned-style quality. The pass applies only to D1-D6 and the corrected candidate's mechanical corpus evidence. It does not close M4B or establish gameplay/release readiness.
