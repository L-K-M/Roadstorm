# Session review B: learning bridge, corpus, BC and PPO

- Reviewer: `stepfun/step-5-preview` through Pi
- Date: 2026-12-01 UTC
- Candidate: `02577a4dfc2f945ddfea937bdab406c2941a8eb6`
- Scope: `e0d0095` bridge road-ahead fix; `7357a9b` scaled corpus; `a65abd0` BC pilot; `a940b23` PPO pilot; candidate evidence/status updates
- Method: read-only review of the exact candidate through `git show` and a plain `git archive` snapshot at `/tmp/roadstorm-review-b-stepfun-1W2ESX`. No product source, Git state, branches, worktrees, clones, chats or agents were changed or created.
- Verdict: **changes required**

## Findings

### D1. High, implementation defect: the documented corpus runner fails from the clean candidate

`tools/demonstration_lab/run_validation.sh:60-72` hashes the corpus already present in the staged source and requires regeneration to match it. Candidate `02577a4` still tracks the old 3,240-row corpus at `tools/demonstration_lab/classic_demonstrations.jsonl` (11,266,329 bytes, SHA-256 `0d8454b8...ee0a3`), while the new generator deterministically produces the 32,400-row corpus (114,207,051 bytes, SHA-256 `c9356826...63dfc`). Thus the documented clean-checkout command necessarily reports `regenerated corpus differs from committed corpus` and exits 1.

I reproduced this on the immutable candidate snapshot. Generation itself succeeded, all eight validator cases passed with 161,966/161,966 checks, and the deliberate probe exited 73 as expected, but the runner returned 1 because of the old tracked corpus. The evidence document's claimed exit 0 is therefore not reproducible from this candidate without first removing or replacing the tracked artifact.

Action: separate the old pilot fixture from the scaled output, or compare only against the expected scaled-corpus digest/version. Add a clean-candidate runner regression. Do not make success depend on an undocumented manual deletion.

### D2. High, plan mismatch: the three splits are group-disjoint but share every seed

`tools/demonstration_lab/generate_corpus.gd:195-210` assigns a seed a split owner and then rotates its three families across all three splits. `tools/demonstration_lab/validate_corpus.gd:200-201` explicitly requires all 12 seeds in every split. The generated metadata confirms that train, validation and evaluation each contain the identical seed list.

The narrow claim that no `seed/family` group is divided is true and the exact partition check is valid. It is not a held-out seed/scenario split: seed controls initial station (`generate_corpus.gd:57`), traffic lateral setup (`:69-71`) and other scenario state, so related seed-derived situations occur in all partitions. This conflicts with `docs/OPPONENT_AI.md:94`, which requires training, validation and final evaluation seeds/scenarios to remain separate.

Action: assign whole seeds, or independently generated scenario instances with no shared seed-derived state, to one split only. Update the validator to assert seed-set disjointness. If family rotation is retained, label these as group-disjoint laboratory partitions and do not present the evaluation partition as a held-out evaluation set.

### D3. Medium, implementation defect: the v1 schema, shared contract and BC loader disagree

`tools/demonstration_lab/schema.json:7` requires `scenario_id` and `scenario_family`, but `tools/demonstration_lab/corpus_contract.gd:9-11,52-55` omits both from `FIELDS` and validates them only when present. `tools/learning_pilot/pilot.py:70-73` has the same omission. The lab validator calls this shared contract at `tools/demonstration_lab/validate_corpus.gd:107`; it does not enforce the JSON Schema's required list.

This is observable in the candidate: the tracked 3,240-row corpus has neither field, yet `pilot.validate_record()` accepted its first row and all six pilot tests passed. The README says the schema remains v1 for pilot compatibility (`tools/demonstration_lab/README.md:29-30`), but the candidate schema has been made incompatible with the tracked v1 corpus without a version change or dual-version loader.

Action: either require the new fields consistently and version/migrate the old corpus, or explicitly support both record revisions. Add omission mutants to the shared contract and BC loader tests.

### D4. Low, documentation defect: corpus comments still describe the fixed bridge overlap as present

The bridge fix at `src/learning/race_training_bridge.gd:229-236` correctly places the 20/50/100 m blocks at 12/17/22, ending at index 26. However:

- `tools/demonstration_lab/generate_corpus.gd:76-78` says the 100 m sample still overlaps neighbor slots.
- `tools/demonstration_lab/README.md:50-52` repeats that rationale.
- `docs/evidence/learning-corpus-20261201.md:92-95,143-145` says the overlap remains a product-code issue.

These statements are stale relative to candidate `e0d0095`. Keeping extra neighbors is harmless, but the stated reason and remaining-defect claim are inaccurate.

Action: update the comments/evidence to identify the overlap as fixed at `e0d0095`, retaining any scenario-design choice only as a deliberate coverage choice.

## Verified behavior and supported claims

### Bridge fix

The implementation matches `schemas/observation/observation_record.schema.json`: `road_ahead` is indices 12-26, with five-feature blocks based at 12, 17 and 22 for 20/50/100 m. Surface grip is written to 16/21/26 and no road feature can overwrite neighbor indices 27-50. The regression at `tools/learning_bridge_lab/validate_learning_bridge_lab.gd:175-188` checks both surface-grip positions and neighbor presence/mask agreement.

Independent result on the candidate snapshot with pinned Godot `4.7.2.stable.official.ed1daf0bf`: import succeeded; bridge lab passed 8/8 cases and 591/591 checks. No defect was found in this fix.

### Scaled corpus counts and mechanical validation

The source matrix is 12 seeds x 3 families x 3 difficulties x 3 personalities x 100 decisions = 32,400 transitions. My independent generation reproduced the documented 114,207,051-byte corpus and SHA-256 `c9356826a043b870a10cbbd5dd07e31ef3204027ec4b8cd448bea160afb63dfc`.

Verified counts:

- 3,600 transitions for each of the nine difficulty/personality pairs.
- 10,800 transitions, 12 whole groups, all nine pairs and all three families in each split.
- Split hashes exactly match the evidence document.
- Zero teacher refusals, rejected steps, contract failures or incomplete scenarios.
- Decisions: 31,791 follow-line, 213 recover, 168 follow-leader, 144 defend, 48 overtake-left, 36 overtake-right.
- All eight validator cases passed: 161,966 checks, zero failures.
- The deliberate probe returned the required exit 73 and `pass:false` result.

The numeric claims are believable and independently reproduced. The limitations in `docs/evidence/learning-corpus-20261201.md:136-148` are material: 144 scenario-level opportunity gaps, no terminal episodes, one 1,000 m slice, an external rather than integrated teacher, and no style separation. In particular, the generator's cautious/balanced/assertive Classic personalities are not Surge/Switch style labels, and bridge observations use `style: "none"` (`src/learning/race_training_bridge.gd:300`). Therefore this is a mechanically valid scaled corpus, not the complete balanced style-conditioned M4B training contract described by `docs/OPPONENT_AI.md:88`.

### BC and PPO pilots

The pilots perform real training rather than replaying a scripted result:

- BC constructs the original 64-32-32-4 actor, computes MSE, backpropagates and calls Adam (`tools/learning_pilot/pilot.py:262-276`).
- PPO constructs SB3 PPO, transfers only shape/checksum-checked BC actor tensors, initializes a separate critic/optimizer, and calls `model.learn` (`tools/learning_pilot/ppo_pilot.py:45-79,200-215`).
- Export parity is measured against the actual PyTorch policy, not asserted from metadata.

Independent checks on the candidate snapshot:

- `test_pilot.py`: 6/6 passed.
- `test_ppo.py`: 4/4 passed.
- A fresh one-epoch BC run completed 42 optimizer steps; train MSE 0.2297160774, validation MSE 0.2454901636, export parity 2.38e-7.
- PPO `--check-only` passed the Gymnasium checker and deterministic replay; replay digest matched the evidence document.
- A fresh 128-decision PPO run completed and reported 128 optimized decisions, reward 24.8071645582, export parity 1.13e-6.
- Committed actor hashes matched the evidence: BC `a8de297b...32ff7d`, PPO `f864364d...66b5ef`.

The evidence correctly disclaims tactical competence, GDScript parity, style behavior and M4B acceptance. I found no misleading claim that these pilots establish useful PPO learning. The short same-seed reward curve is explicitly described as insufficient evidence, which is accurate.

## Plan mismatches and missing evidence, not hidden defects

- The scaled corpus meets the transition-count and difficulty/personality-balance checks, but not style-conditioned coverage or seed-held-out evaluation. These gaps are partly disclosed and should remain explicit.
- No corpus scenario finishes or truncates, so terminal/truncation learning is untested.
- BC/PPO still use the old 3,240-transition corpus. Their evidence says so; they do not claim to use the scaled corpus.
- GDScript inference parity, held-out tactical evaluation, contact/pace/completion gates and two learned styles are absent and explicitly excluded.
- Jolt contact fidelity, full-race behavior and target-platform/runtime acceptance are outside this review and remain unverified.

## Commands actually run

All executable checks used the plain candidate snapshot, not the live shared checkout.

```sh
git rev-parse HEAD
git show -s --format='%H%n%ci%n%s' 02577a4dfc2f945ddfea937bdab406c2941a8eb6
git diff --stat 02577a4^..02577a4
git log --oneline -12 02577a4
git show --format=fuller --no-ext-diff e0d0095 -- src/learning/race_training_bridge.gd tools/learning_bridge_lab/validate_learning_bridge_lab.gd
git archive 02577a4dfc2f945ddfea937bdab406c2941a8eb6 | tar -x -C /tmp/roadstorm-review-b-stepfun-1W2ESX

godot --version
godot --headless --path /tmp/roadstorm-review-b-stepfun-1W2ESX --import
godot --headless --fixed-fps 60 --path /tmp/roadstorm-review-b-stepfun-1W2ESX \
  --script res://tools/learning_bridge_lab/validate_learning_bridge_lab.gd

ROADSTORM_STAGE_DIR=/tmp/roadstorm-review-b-stepfun-1W2ESX/work/review-b \
ROADSTORM_GODOT_LOCK=/tmp/roadstorm-review-b-stepfun-1W2ESX/work/review-b/godot.lock \
  tools/demonstration_lab/run_validation.sh --timeout 900 \
  --log /tmp/roadstorm-review-b-stepfun-1W2ESX/work/review-b/demonstration.log

work/learning-venv/bin/python tools/learning_pilot/test_pilot.py
work/learning-venv/bin/python tools/learning_pilot/test_ppo.py
work/learning-venv/bin/python tools/learning_pilot/pilot.py --epochs 1 --wall-cap-seconds 60 --output /tmp/roadstorm-review-b-stepfun-1W2ESX/work/review-b/bc-1
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py --check-only --work /tmp/roadstorm-review-b-stepfun-1W2ESX/work/review-b/ppo-check
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py --steps 128 --wall-cap-seconds 120 --output /tmp/roadstorm-review-b-stepfun-1W2ESX/work/review-b/ppo-128 --work /tmp/roadstorm-review-b-stepfun-1W2ESX/work/review-b/ppo-train
shasum -a 256 tools/learning_pilot/artifacts/actor.json tools/learning_pilot/artifacts/ppo/actor.json
```

Outcomes: engine pin confirmed; bridge 591/591; pilot tests 6/6; PPO tests 4/4; BC and PPO fresh runs completed; corpus generation/validation/probe results above. The corpus runner exited 1 solely because of D1. A second direct generator invocation was stopped by a 600-second timeout after the runner had already completed and preserved its full results; it did not change the candidate or repository.

## Capability limits

This was a text/source and local headless execution review. I did not perform visual, audible, gamepad, target-OS, Jolt-contact, full-race or learned-style evaluation. I did not rerun the documented 512-step PPO artifact run end to end; I verified its source/artifact hashes and tests, then independently ran the same training path for 128 decisions. No conclusion here implies M4B or release acceptance.
