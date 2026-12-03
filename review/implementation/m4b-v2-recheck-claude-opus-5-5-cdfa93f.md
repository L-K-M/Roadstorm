# M4B v2 pre-training gate recheck: Claude Opus 5.5 on cdfa93f

## Record

| Field | Value |
|---|---|
| Reviewer | Claude Opus 5.5, model ID `claude-opus-5-5`, provider Anthropic. Run as Claude Code workflow subagents: three review lenses, one adversarial verification pass per candidate finding, and this report writer. |
| Date | 2026-12-03 |
| Candidate | `cdfa93f0baa99d11cbf2ae07bf5b9aed31b7f74d` ("Repair the M4B v2 review findings"), tree `e127959f373a7b60d9df56baabdc71ded39fe3bb` |
| Scope | M4B v2 learning slice. Implementation `e872b53`, review repairs `cdfa93f`, diff base `b0aa78e`. Paths `src/learning/**`, `tools/learning_bridge_lab/**`, `tools/learning_eval_lab/**`, `tools/learning_holdout_lab/**`, `tools/learning_inference_lab/**`, `tools/learning_pilot/**`. |
| Contracts read | `docs/evidence/m4b-experiment-plan-v2-20261203.md` (preregistered iteration 3), `docs/OPPONENT_AI.md`, `docs/BENCHMARKS.md`, prior review `review/implementation/m4b-v2-stepfun-d1b1cc96.md`, repair evidence `docs/evidence/m4b-v2-review-repairs-{bridge,gates,orchestration}-20261203.md`. |
| Source state | Every check ran on a private `git archive cdfa93f` export under `work/agents/m4b-recheck-cdfa93f/opus-5-5/` (one per lens and one per verification), or on a private git repo (`exec-repro/gitsrc`, commit `f446ae6`) whose tree is byte-identical to cdfa93f. The shared checkout was only read. |
| Lenses | (1) prior-findings recheck; (2) gate false-PASS and incorrect-launch hunt; (3) executable reproduction and launch-procedure derivation. |
| Independence | No other reviewer's report for this candidate was read. Lens 3 saw an untracked report from another reviewer in the shared checkout and did not open it. |

## Verdict

**changes required**

cdfa93f is not ready to launch the preregistered iteration 3. Three verified
blockers make the launch fail or deviate deterministically:

- **B3**: the 512-decision probe can never pass with the real PPO policy, so the run stops before training.
- **B1**: every real intent-v2 validation matrix fails on a type mismatch, so each seed stops at 4,096 decisions with `validation_failure` whatever the policy does.
- **B2**: the no-progress reward is not the preregistered capped penalty, so a trained run would not be the preregistered `m4b3_conditioned.v1` experiment.

Four verified majors break the chain from validation to selection to holdout,
or the preregistered controls and budget (M1-M4). Most other defects fail
closed. The exceptions that can produce misleading evidence are M3 (a negative
control reports PASS because of truncation), B2 (negative control 4 passes for
the wrong behavior), M1/M2 (the documented selection path can freeze an actor
that never passed validation) and m7 (a narrow path to exit 0).

### Short answers to the brief

1. **Prior findings:** 6 fixed (3, 5, 6, 7, 9, 10), 5 partially fixed (1, 2, 4, 8, 11), 0 unfixed. The repairs for 1 and 2 introduced blockers B3 and B1. See the table below.
2. **New gate-invalidating defects:** B1, B2 (pre-existing at e872b53, in scope), B3, then M1-M4. Minor and optional items follow.
3. **Launch procedure:** no script or document gives it. It can be derived from the CLI (see "Launch procedure"), has output-path and binding hazards, and on cdfa93f the derived probe command always exits 76.

## Findings

### Blockers

#### B1. The real intent-v2 matrix can never pass: realized personality int compared with the personality name

- **Kind:** implementation defect, introduced by the finding-2 repair.
- **Location:** `tools/learning_eval_lab/validate_intent_matrix.gd:300-301`; runner overlay `tools/learning_eval_lab/run_intent_matrix.sh:77,87`; `src/race/race_simulation.gd:47,78`; `src/race/classic_planner.gd:98`.
- **Detail:** The overlay sets `bridge.simulation.personality` to the index of the scenario personality and records `"personality_realized": bridge.simulation.personality`, an int (`ClassicPlanner.Personality`). `_matrix_row` computes `personality_valid := str(personality_realized) == scenario.personality`, which is `"0" == "cautious"` and always false. Then:
  - `_style_failures` (about lines 413-418) adds `personality:<style>:<id>` for every learned row, so every real matrix returns `pass:false` with rc 1.
  - `ppo_pilot.run_intent_matrix` accepts rc 1 with `pass:false` as consistent (`ppo_pilot.py:407-435`).
  - `CurriculumCheckpointCallback` stops the seed at 4,096 (`ppo_pilot.py:495-500`), and `main()` records `stop_reason=validation_failure` (669-670) and exits 78.
  - Both seeds fail the same way. Iteration 3 is the final pilot iteration (plan line 42), and plan 9.2 stops a seed at a failed midpoint.
- **Why the tests miss it:** the 18-check self-test runs no episodes, and `_synthetic_row` (534-536) hardcodes `personality_valid: true` with no `personality_realized` key. The holdout validator does this comparison correctly with ints (`validate_holdout_lab.gd:436`).
- **Executed repro:**
  - Verify-0, `personality_probe.gd` on a stage built with the committed overlay, using an untrained random-init intent-v2 export: realized values 0/1/2 are `TYPE_INT` and match the expected index, yet `personality_valid=false` for cautious, balanced and assertive.
  - Lens 1, `matrix_row_probe.gd`, one `1808/slower_lead/rookie/cautious` row with the existing synthetic intent actor: same result.
  - Verify-30, a full real 27-row midpoint matrix with an intent-v2 export of the BC-transferred actor (sha256 `00dcf564...`, no optimization): rc 1 after 1:59; 688 checks, 56 failed. 54 failures are `personality:*` (27 rows x 2 styles). The other two, `repeated_recovery_gate:switch` and `route_bin_cluster:switch`, are outcomes of the untrained export, not this defect. Without the defect, Surge would have passed every midpoint gate: 27/27 valid finishes, mean recoveries 0.333, max 2, and no caps, refusals, environment errors or over-300 rows.
- **Fix:** compare ints with a type check, e.g. `int(personality_realized) == PERSONALITIES.find(scenario.personality)`. Add a self-test row that goes through `_matrix_row` with an int realized value. Before launch, run a no-optimization real midpoint matrix, as verify-30 did, so the first real `_run_matrix` execution is not inside seed 1811.
- **Merged into this finding:** lens 3's "real Python-to-Godot curriculum path and real matrix episodes never executed before launch" (missing evidence, rated major). Its verifier ran the dry run, found this defect and rated it a blocker. The transport half of that finding is covered by the probe, which fails closed before any optimization.

#### B2. The no-progress penalty charges the running window total on every decision, and the preregistered window cap is not implemented

- **Kind:** plan mismatch. Pre-existing: the same code is at e872b53 lines 552-558. It sits in the block the finding-6 repair edited.
- **Location:** `src/learning/race_training_bridge.gd:568-579` (charge at 573-574, else branch at 579), 597-600 (total is the sum of components), 631 (reward is the total). Test: `tools/learning_bridge_lab/validate_m4b_v2.gd:199-206`.
- **Plan:** section 7 (plan line 131) charges -0.02 per qualifying decision, caps the window total at -0.20, and says there is "no per-decision -0.2 cap". Negative control 4 (line 305): ten charged decisions reach -0.20 and an eleventh adds zero.
- **Code:**
  - Each stalled decision sets `components.no_progress = -0.02*min(n,10)`, and that value goes into the step reward. Consumers use it raw (`bridge_env.py:295`, `style_env.py:68-74`).
  - A stall costs -1.10 after 10 decisions and -2.10 after 15, with no bound.
  - The else branch (speed >= 2 m/s, progress < 0.5 m, which is not a qualifying decision) charges an uncapped `-0.02*n`.
  - Stuck recovery (`race_rules.gd:90-92`) fires only at <= 0.5 m/s for 3 s, so a 0.5-2 m/s crawl can stall until truncation.
- **False evidence:** the test asserts -0.2 on the call it labels "eleventh decision adds zero" (actually the 12th call), so control 4 passes for the wrong behavior. The bridge evidence (`m4b-v2-bridge-20261203.md:29`) describes a "-0.20 window cap".
- **Executed repro:** verify-1 `verify_no_progress_probe.gd` (v2 fixture bridge, `reset(83)`, zero velocity) and lens 1 `review_probe.gd`. Per-decision values are `[-0.02, -0.04, ..., -0.18, -0.2, -0.2, -0.2, -0.2, -0.2, -0.2]`: cumulative -2.1, counter 15, reward revision `roadstorm.reward.m4b3_conditioned.v1`. At window 15 with speed 5 m/s and no progress the else branch gives -0.3.
- **Why a blocker:** iteration 3 would train under the preregistered revision string with stall penalties about 10x or more above the preregistered amount, so it would not be the preregistered experiment.
- **Fix:** charge -0.02 per qualifying decision only while fewer than ten have been charged in the window. Per the verifier's reading of the plan, non-qualifying decisions should cost nothing and not reset the window. Make control 4 assert the per-decision delta.

#### B3. The initialization probe can never pass with the real PPO policy

- **Kind:** implementation defect in the repaired finding-1 path.
- **Location:** `tools/learning_pilot/ppo_pilot.py:244`; `PilotPolicy.forward` at 140-143; catch-all at 269-273; probe CLI at 585-597. Masking stubs: `test_training_orchestration.py:36-42`, `test_curriculum.py:276-277`.
- **Detail:**
  - `action, _ = model.policy.forward(obs, deterministic=True)` unpacks the 3-tuple `(actions, values, log_prob)` into two names, so the first decision of every episode raises `ValueError`.
  - The bare `except Exception` files it as a "schema" refusal, and all 8 episodes record 0 decisions.
  - The probe fails `probe_refusals` and `fewer_than_6_episodes_reaching_64`, writes `pass:false` and returns 76. The exit code is from code reading; the Godot-backed CLI was not run because that would be the real probe.
  - Plan lines 63-66 say a failed probe stops before training. The recorded evidence would blame the BC warm start or the schema for an implementation bug.
- **Executed repro:** lens 2 and verify-12 `probe_unpack.py`, and independently verify-19 `probe_keys2.py`:
  - The real `PilotPolicy`, and the real `PPO(PilotPolicy)` with the pinned BC transfer, both fail: decisions 0, `{'schema': 8}`, `env.steps 0`.
  - The same env with a 2-tuple stub passes with 512 decisions.
  - The 5 stubbed probe tests pass.
- **Correction to the original candidate:** the failed probe consumes 0 decisions, not "0-512".
- **Fix:** `action, _, _ = ...` or `model.policy._predict(...)`, and add a probe test that uses the real `PilotPolicy`.

### Major

#### M1. The validated 8,192 checkpoint actor is not the actor that is exported, parity-checked and reported

- **Kind:** implementation defect.
- **Location:** `tools/learning_pilot/training_callbacks.py:417-445`; `ppo_pilot.py:659, 680-694, 503-511, 764, 787, 817-822`; `training_callbacks.py:351-364`; `tools/learning_holdout_lab/holdout_lab.gd:160-190`; SB3 2.4.0 `on_policy_algorithm.py:220-224` and `322-336`.
- **Detail:**
  - SB3 calls `on_step` at `num_timesteps == 8192` inside `collect_rollouts`. The callback saves `checkpoint-8192.pt`, exports `intent-v2-8192.json` and runs the 81-row final matrix. Then `learn()` runs the 64th `train()`.
  - `actor.json`, exported after `learn()`, therefore has one more update than the validated actor. Only `actor.json` gets the 1e-4 parity check; checkpoint exports have none (`ppo_pilot.py:439-448`).
  - The `actor.json` hash is what `per_seed_output.actor_sha256`, `summary.actor_sha256` and `model_card.model_sha256` report, next to `validation.passed: true` and `optimized_decision_steps: 8192`. The validated actor has 8,064 optimized decisions.
  - `select_checkpoint` copies the supplied `actor_sha256` into `selected_actor_sha256` without comparing it to `validation.final.actor_sha256`, and `assert_frozen` checks only the actor file against the freeze record.
  - The orchestration repair evidence (`m4b-v2-review-repairs-orchestration-20261203.md:83-84`) says the per-seed final actor hash feeds the selection receipt. Following that freezes an actor that never ran the 81-row matrix for the one-shot holdout.
- **Executed repro** (no optimizer step; `train()` replaced by a recorder that nudges one parameter):
  - Verify-13 `actor_binding.py` with production boundaries, `n_steps=128`, total 8192: 64 `train()` calls; validations at 4096 after 31 updates and at 8192 after 63; events after the final validation are `[validate 8192, train 8192]`; `actor.json` sha `7e3596e7...` differs from the validated `4a644cc9...`.
  - Verify-25 `order_probe.py` and `binding_probe.py`: same ordering, and `select_checkpoint` accepted `'a'*64` against a validated `'f'*64`.
  - Lens 2 `ckpt_order.py`, lens 3 `sb3_order_probe.py` and verify-2 `final_update_order.py` agree.
  - That a real PPO update changes the actor is inferred from PPO semantics.
- **Severity reconciliation:** lenses 2 and 3 rated this a blocker; all three verifiers (verify-2, -13, -25) re-rated it major. The validated actor and its hash are preserved (`checkpoint_actor_sha256['8192']`, `validation.final.actor_path/actor_sha256`), no training rerun would be needed, and no CLI performs selection automatically.
- **Not defects by themselves:** the midpoint after 31 updates matches the plan's "at 4,096 decisions" under SB3 semantics. Missing parity on checkpoint exports cannot cause a false PASS, because the matrix evaluates the exported JSON directly.
- **Fix:** export `actor.json` from checkpoint-8192, or validate the post-learn policy. Parity-check the validated export. Make selection and freeze refuse when `actor_sha256 != validation.final.actor_sha256`.

#### M2. Selection and freeze are unbound: `select_checkpoint` accepts failed matrices, foreign seeds and arbitrary actor hashes, and nothing invokes it

- **Kind:** implementation defect plus missing tooling. This is the unfixed part of prior finding 2.
- **Location:** `training_callbacks.py:234-292` (`validation_hard_gates`) and 320-365 (`select_checkpoint`); `holdout_lab.gd:24-58` (`CODE_HASH_PATHS`) and 160-190 (`assert_frozen`, unchanged since e872b53); `tools/learning_holdout_lab/README.md:74-90`.
- **Detail:**
  - `validation_hard_gates` ignores the GDScript `pass` flag and the per-row `personality_valid`, `placement_valid`, `style_inputs` and material counters, all of which `validate_intent_matrix.gd:415-427` checks.
  - `select_checkpoint` checks only that seeds are unique. It does not restrict seeds to 1811/1812, check that midpoint and final come from the same run, or bind the actor.
  - It has only test callers. No CLI writes a selection receipt, and it needs the inner `summary.validation.document`, not `summary.validation`.
  - The freeze record is written by hand and has no selection-receipt field.
  - `CODE_HASH_PATHS` omits `training_callbacks.py`, `validate_intent_matrix.gd`, `run_intent_matrix.sh`, `m4b_validation_v2.json`, `bridge_env.py`, `style_env.py` and `bridge_transport.gd`. Plan 3.6 requires freezing the validation manifest. The per-seed summary does hash these at training time (`ppo_pilot.py:694-708`), and the validation manifest digest is pinned (`training_callbacks.py:31,169`).
- **Mitigations:** the per-seed path refuses `pass:false` (`ppo_pilot.py:496-499, 719-721`), the CLI restricts seeds, and `run_intent_matrix` checks the result's actor hash (425-434). The per-seed training gate is therefore not falsely passed.
- **Executed repro:** verify-16 and lens 2 `select_adversarial.py`:
  - Documents with `pass:false`, every row personality- and placement-invalid, `style_inputs` `[0,0]`, `material_proposals -1` and `corrections 999` get hard gates `[]`.
  - Seed 4242 is selected with `selected_actor_sha256 = bbbb...` while the validated actor is `aaaa...`.
  - A midpoint and a final from different documents are accepted.
- **Severity reconciliation:** verify-16 rated this major. Verify-6 rated the overlapping "no selection CLI, freeze unbound" minor because selection happens after training. Adopted major: combined with M1, the documented path freezes an unvalidated actor for the one-shot holdout, and fixing `training_callbacks.py` after launch changes a file hashed into every run summary.
- **Fix:**
  - Add a selection CLI that refuses unregistered seeds, `pass:false` documents and actor mismatches, and writes a receipt.
  - Add a freeze field that binds the receipt hash.
  - Extend `CODE_HASH_PATHS` to the files listed above.

#### M3. The constant-policy negative control rejects zero, brake and speed only because of a 120-decision truncation

- **Kind:** implementation defect in a preregistered control. This is the residual of prior finding 11.
- **Location:** `validate_holdout_lab.gd:268-311` (limit 120 at line 271) and 314-350 (gates at 345-349); `failure_probe.gd:96,116`. The real runner uses limit 0: `holdout_lab.gd:239-240, 334, 383/393`. Intent mapping: `classic_planner.gd:592-607`.
- **Detail:**
  - At limit 120, `zero_intent`, `full_brake` and `full_speed` fail only `finish_gate`. Every non-finish is a test-limit truncation of a station-140 row: 860 m to go needs 109-144 decisions.
  - Intents map to `FOLLOW_LINE` with pace inside the difficulty speed interval, so "full brake" means the minimum speed of that interval.
  - At full length all three pass the preregistered per-style holdout gates. Plan control 5 requires that they fail the finish/recovery gates and that real outcomes be reported. The evidence table (`m4b-v2-review-repairs-gates-20261203.md:105-117`) reports a PASS that is a truncation artifact.
- **Executed repro:** verify-3 `full_constant.gd` and lens 1 `constant_full_probe.gd`, on synthetic non-holdout seeds (42000 + 13i):

  | Policy | Limit 120: finishes (failure) | Limit 0: finishes | Mean / max recoveries | Limit 0 gates |
  |---|---|---|---|---|
  | zero_intent | 25/27 (finish_gate only) | 27/27 | 0.111 / 1 | pass |
  | full_brake | 24/27 (finish_gate only) | 27/27 | 0.148 / 1 | pass |
  | full_speed | 25/27 (finish_gate only) | 27/27 | 0.148 / 1 | pass |

  At limit 0 all three runs had zero caps, refusals and environment errors. At full length `fixed_left` (25/27, 2 caps, mean 13.2), `fixed_right` (24/27, 3 caps, mean 16.4) and `alternating` (25/27, 2 refusals, mean 2.85) still fail, so only half of the six controls are actually rejected.
- **Why major and not blocker:** the probe, training seeds, caps, leakage and parity are unaffected. The seed-selection gates (material corrections below 5%, zero emergency replacements, Classic pace 0.90-1.10; `training_callbacks.py:278-290`) protect independently. They were not measured for constant policies, but the verifier observed 611 safety interventions in 2,075 zero-intent decisions, which suggests the material gate would likely trip. Plan section 10 limits the holdout to "gross overfit/leakage only".
- **Fix:** run the controls at limit 0 and report their real outcomes. Before launch, either amend the plan or add a discriminating holdout gate, so the gate is not changed after results are seen.

#### M4. Evaluation exceeds the preregistered row budget, and the 30-minute evaluation cap is neither enforced nor recorded

- **Kind:** plan mismatch.
- **Location:** `validate_intent_matrix.gd:229-238` (Classic runs for every ID in both modes), 442-447 (midpoint branch never uses Classic), 466-469 (final pace gate); `holdout_lab.gd:367-400` (second pass at 388-399); `ppo_pilot.py:407-417` (per-call timeout 1800 + 60) and 642-654 (callback order); `run_intent_matrix.sh:8, 97-112`; `m4b_experiment_v2.json:66` (`all_evaluation_minutes: 30`, read by no code).
- **Row counts**, at the plan's 515 s per 243 rows:

  | Stage | Plan section 14 | Code |
  |---|---|---|
  | Re-baseline | 162 | 162 (no runner in this slice) |
  | Midpoint, 2 seeds | 108 | 162 (27 unused Classic rows per seed) |
  | Final, 2 seeds | 405 (one Classic matrix) | 486 (Classic per seed) |
  | Holdout | 81 | 162 (plan 13.7 repeat) |
  | Total | 756 (26.7 min) | 972 (34.3 min) |

  - Without the holdout repeat, the code runs 891 rows (31.5 min).
  - A plan-faithful run that includes the 13.7 repeat is 837 rows (29.6 min), so the 13.7-versus-section-14 gap is an inconsistency inside the plan.
  - The code-only excess is 135 Classic rows (about 4.8 min).
  - Fitting 972 rows into 30 minutes needs at most 1.852 s per row, against the historical 2.119 s. v2 throughput has not been measured.
- **Enforcement:**
  - Nothing measures cumulative evaluation time, and matrix summaries carry no wall time.
  - The plan-3.7 projection is specified on 756 rows, so it undercounts by about 29%.
  - The midpoint matrix runs inside the 1,200 s training deadline. Verify-32 `wallcap_order.py` showed the cap firing at step 4097 right after a validator call; that path fails closed with exit 78.
  - The final validation runs after the last deadline check, so it is bounded only by per-call timeouts, and `training_wall_seconds` includes both validations.
  - The README holdout command has no timeout.
- **Severity reconciliation:** verify-4 rated this major; verify-18 and verify-28 rated it minor, because no gate is computed wrongly, there is no false PASS, and the projection is the coordinator's job. Adopted major: the brief lists evaluation-cap enforcement explicitly, the implemented procedure exceeds a preregistered hard cap at the plan's own reference rate, and the run cannot show it complied. This does not change the verdict, which the blockers already decide.
- **Sub-claims rejected during verification:**
  - Iteration caps (500k decisions / 8 h) not enforced in code: not a defect. The enforced per-run caps bound the iteration far below both limits (16,896 decisions, about 2 h worst case).
  - Godot "orphaned": `timeout -k 5` still kills it at its deadline; only the stage directory leaks.
  - "2 x 1,800 s": on the training path each matrix call is bounded at about 1,860 s.
- **Fix:** skip Classic at midpoint, run Classic once at final, record evaluation wall time per call and cumulatively, and project on the actual row count.

### Minor

#### m1. The probe records no throughput, its 2-minute cap is not enforced, and training does not depend on a passing probe

- **Kind:** plan mismatch.
- **Location:** `ppo_pilot.py:213-318`, 582-602 (583-584 is the only use of the 600 s flag, an equality check), 594-600 (probe document), 811-834 (model card); `m4b_experiment_v2.json:67` (`probe_minutes: 2`).
- **Detail:** plan line 68 asks for a projection from measured v2 decisions/s, but no timing is recorded anywhere. No code reads `initialization_probe.json`. The model card has no probe hashes or metrics (plan line 65). Plan line 64 calls the 600 s value the per-episode safety cap and not a probe criterion, so what is unmet is the section-14 2-minute cap and the 3.7 measured-rate requirement.
- **Bounds:** a hard hang is bounded by the 20 s request timeout (`bridge_env.py:60,127`), about 8 x 20 s in the worst case. Timing the process externally includes the flock, staging and import (`bridge_env.py:420-441`), which makes the projection pessimistic: it can cause a false abort, not a false launch.
- **Executed:** verify-8 `probe_keys.py`, verify-19 `probe_keys2.py`, verify-27 `probe_timing_check.py`: no timing keys, and the only references to the probe file are writes.
- **Severity:** lenses 2 and 3 rated it major; all three verifiers rated it minor.

#### m2. Training and validation code are not bound to one frozen commit, and a non-git launch tree fails only at decision 4,096

- **Kind:** implementation defect.
- **Location:**
  - `bridge_env.py:39-55`: training tars the working tree, uncommitted files included.
  - `run_intent_matrix.sh:51-65`: validation archives HEAD and overlays 7 files plus the eval-lab directory. Lines 118-121 only echo the source SHA.
  - `ppo_pilot.py:407-436`: runner stdout is kept only on error. Line 453 is a manifest-only preflight. Lines 697-708 compute `source_sha256` over 15 files, omitting `race_simulation.gd`, `classic_planner.gd`, `roadstormer_{policy,inference,intent}.gd` and `learning_eval_lab.gd`.
  - `pilot.py:323-327`: records HEAD with no dirty flag.
- **Executed:**
  - The runner from a snapshot exits rc 2 (lens 2; lens 3 with `GIT_CEILING_DIRECTORIES`; verify-6, -17, -26).
  - `ppo_pilot.run_intent_matrix` raised `TrainingValidationError` ("produced no result").
  - A snapshot nested in the repo resolves to the shared repo's HEAD and archives 0 entries.
  - In training this ends the seed at 4,096 with exit 78; lens 3 said 77, which is corrected here. Holdout and eval `run_validation.sh` use the same pattern.
- **Severity:** lenses 2 and 3 rated it major; verifiers rated it minor. It fails closed, plan 3.1 makes the coordinator freeze the candidate, and main HEAD is currently cdfa93f.
- **Fix:** add a preflight before `learn()` that requires a clean git toplevel at the candidate SHA, and record the source SHA, archive hash and dirty state in each matrix result and summary.

#### m3. No documented launch procedure; the default output overwrites tracked artifacts, and the seeds collide

- **Kind:** plan mismatch / missing evidence.
- **Location:**
  - `ppo_pilot.py:516`: `--output` defaults to `tools/learning_pilot/artifacts/ppo`, which holds tracked `actor.json`, `model_card.json` and `summary.json`. The same default exists at `b0aa78e:151`.
  - Writes overwrite without checks: `pilot.py:191-192`, `training_callbacks.py:368-384`.
  - Output names are not seed-namespaced: `training_callbacks.py:426`, `ppo_pilot.py:458-459`.
- **Detail:**
  - Curriculum mode overwrites the tracked files. Probe mode writes only the untracked `initialization_probe.json`; this corrects lens 3, which said the probe overwrites them too.
  - No README documents `--mode probe/curriculum`. The only mention is `m4b-v2-transport-20261203.md:54-57`.
  - The holdout README (96-103) runs `--path .` in place, with no stage, lock or timeout.
  - Seed order and "do not auto-start 1812" are left to the operator.
  - Historical evidence always passed an explicit `--output` (`ppo-pilot-20261201.md:53-57`, `learning-styles-20261202.md:56-61`).
- **Severity:** all three lenses rated it major; all three verifiers (verify-6, -20, -29) rated it minor.

#### m4. Status and exit codes conflate gate failures, aborts and wall caps, and some failures leave no summary

- **Kind:** implementation defect.
- **Location:** `ppo_pilot.py:56-70, 195-197, 655-675, 728-741, 417, 859-862`.
- **Detail:**
  - `exit_code = (78 if partial_run else 79 if immediate_abort_reasons else 77) if run_refused else 0`. Midpoint failures, final failures (optimized steps adjusted to 8064), immediate aborts and online stops therefore all exit 78 with `curriculum_refused_partial_unoptimized`, the same as a benign wall cap.
  - An online stop keeps `stop_reason=decision_step_cap`.
  - Immediate-type flags recorded on episodes (`worker_failure`, `nonfinite_reward`) land in `online_stop_reasons` and exit 78, not 79.
  - `invalid bridge reward: {...}` is labelled `schema_revision_mismatch`, because the message embeds the response (`bridge_env.py:297`), which contains `observation_layout_revision` (`race_training_bridge.gd:458`).
  - `subprocess.TimeoutExpired` and `ValueError` are not caught: exit 1 with no `summary.json` or `model_card.json`.
  - Plans 9.1, 9.2 and 16 treat a wall-capped partial run as inconclusive and a gate failure as a confirmed seed failure. The exit code and status cannot tell them apart.
- **Executed:** verify-14 `exit_harness.py` through the real `main()` gave exit 78 for midpoint fail (4096/3968), final fail (8192/8064), manifest abort, mislabelled reward abort and online stop (`stop_reason decision_step_cap`). Verify-9 `harness.py`, verify-33 `trace_status.py` and `exc_hierarchy.py`, and lens 2 `classify.py` agree.
- **Why minor:** no false PASS. The cause can be recovered from `stop_reason`, `online_stop_reasons` and `validation.failures`, and no committed launcher reads these exit codes. Lens 2 rated it major; the verifiers rated it minor.

#### m5. The second selection key is still the zero-recovery row fraction (prior finding 4 residual)

- **Kind:** plan mismatch.
- **Location:** `validate_intent_matrix.gd:302-304, 314, 346, 364`; `training_callbacks.py:260-270, 302-317, 341-343`; `run_intent_matrix.sh:79, 85, 87`.
- **Detail:**
  - The producer's per-row `clean` flag is the same formula as the consumer's at e872b53. Once the hard gates pass, `clean_pass_success` equals the zero-recovery fraction.
  - The realized `clean_pass_reward_total` is emitted and then ignored.
  - The repair evidence claim (`m4b-v2-review-repairs-gates-20261203.md:25-26`) is therefore inaccurate. The test fixtures supply 0.5 (`test_training_callbacks.py:62`), a value the producer cannot emit.
  - The plan uses "clean pass" for overtakes (lines 128, 138, 275; `matched_window_lab.gd:401`), and line 208 sets the selection order.
- **Executed:**
  - Verify-5 `probe_clean_key.gd`: zero recoveries with no passes gives 1.0; zero recoveries with 2.5 passes per row gives 1.0; 8/81 recoveries spread across rows with passes gives 0.9012; concentrated without passes gives 0.9506.
  - Verify-5 `consumer_tie.py` selects seed 1811 and ignores passes.
  - Verify-15 `clean_probe.gd` gives 71/81 = 0.8765, the zero-recovery fraction, and `select_probe.py` selects 1812 on material rate alone.
  - The candidate's "never discriminates" is overstated for non-zero ties.
- **Why minor:** it only breaks ties between two seeds that both passed the gates, and the per-row data is kept so the key can be recomputed. Fix it, or pin the term in a recorded decision, before `select_checkpoint` runs. Lenses 1 and 2 rated it major; both verifiers rated it minor.

#### m6. An episode ending exactly on decision 8,192 aborts the seed as `worker_failure`

- **Kind:** implementation defect.
- **Location:** `style_env.py:114-116, 165`; SB3 `dummy_vec_env.py:67-70` and `on_policy_algorithm.py:218, 220, 224`; `ppo_pilot.py:56-70, 662-665, 741`.
- **Executed:**
  - Verify-31 ran the real `main()` with episode length 64: exit 78, `immediate_abort_reasons [worker_failure]`, 8,191 decisions completed, checkpoints `[2048, 4096, 6144]`, `validation_absent`. Length 100 completed 8,192.
  - Verify-7, verify-22 and all three lenses agree.
  - The exit code is 78, not 79 as two candidates claimed.
- **Impact:** probability is about 1 / mean episode length per seed, and a rerun reproduces it deterministically. It fails closed, but in the final iteration it can cost a seed spuriously.

#### m7. The online ">10 recoveries in any episode" stop sees only completed episodes

- **Kind:** implementation defect.
- **Location:** `ppo_pilot.py:167-186, 785`; `style_env.py:110-112, 171-177, 183-192`. Plan line 190 does not restrict the rule to completed episodes.
- **Executed:** verify-21 and lens 2 `inprogress_recoveries.py`: an in-progress episode with 25 recoveries; the callback allows training; `online_stop_reasons` is `[]`.
- **Impact:**
  - The abort is delayed.
  - There is a narrow path to exit 0: a looping episode still in progress at 8,192 while both matrices pass, leaving no trace in the summary. The selected actor is still held to the stricter 81-row gates.
- **Fix:** apply the recovery stop to the in-progress record and serialize that record.

#### m8. Training resets use the run seed 1811/1812 rather than 1101/1707/5505, and the v2 `episode_id` is not unique

- **Kind:** plan mismatch. Pre-existing at e872b53.
- **Location:** `curriculum.py:9` (`TRAINING_SEEDS` unused), 75-76, 99-103; `style_env.py:120,128`; `bridge_transport.gd:75, 99, 107-109` (`_apply_recipe` at 159-178 re-places every participant); `race_simulation.gd:76` (label only); `race_training_bridge.gd:175, 188-190`.
- **Detail:** the plan is internally ambiguous: line 164 says only 1101/1707/5505 are used, while line 197 names 1811/1812 as the preregistered training seeds. The manifests list both sets.
- **Executed:**
  - Verify-34 `seed_equiv.py`, 24 recipe/seed groups covering every family and difficulty: features, rewards and realized recipes are identical when the scenario seed is swapped; only the label differs.
  - Verify-23 `seed_raw.py`: the same result on 4 episodes.
  - Verify-10 `seed_check.py`: 3 distinct episode IDs per seed over 200 resets.
- **Impact:** no leakage (validation seeds 1808/1909/4404; holdout 9907-10869). The costs are provenance and per-episode traceability. Verify-10 and verify-34 rated it minor; verify-23 rated it optional. Adopted minor.

#### m9. Missing evidence: the plan prerequisite 2 re-baseline (162 rows) has no record at cdfa93f

- **Kind:** missing evidence.
- **Detail:**
  - Plan lines 60 and 317 require and budget the re-baseline, and the manifest has `rebaseline_minutes: 10`, but no evidence file or STATUS entry records a run.
  - The "162 rows" in `m4b-v2-review-repairs-gates-20261203.md:69,116` are the constant-policy controls.
  - `STATUS.md:848` records Switch 63/81 from before dde90a0, and `learning-prerequisites-20261203.md:117-120` says that result must be rerun.
  - `run_style_tactics.sh:18` could serve as the runner.
  - The plan ordered the re-baseline before the v2 correction, which was already built at e872b53.
- **Impact:** this is a required step before the probe, not a code defect. Found by search only (verify-37).

### Optional

- **o1. Residual hardening for findings 3 and 10, and a stale holdout README.**
  - `validate_holdout_lab.gd:412-475` never reads the `initial_placement` written at `holdout_lab.gd:363`. The placement self-check (161-211) and the code freeze cover it.
  - `matched_window_lab.gd:425` skips the Surge/Switch comparisons when a summary is missing. Executed `probe_style_gates.gd`: empty summaries, Surge only, and a bad Surge with Switch missing all return `pass=true`; a bad Surge with both present fails. The only production caller (546-552) passes `false, false`, so the result is "deferred".
  - Comparing totals instead of rates gives the same result, because windows are built in triplets.
  - `README.md:122-127` still describes "one synthetic scenario", calls the 27-row control "deferred", and uses minimum/maximum-speed names.
- **o2. Two Python tests cannot run from an archive snapshot:** `test_intent_decode.py:22-26`, `test_style_tactics.py:19-35`, `run_style_tactics.sh:46-49`. `README.md:15` says to run from the checkout. Both fail loudly.
- **o3. Mode flags are checked only after staging, import and bridge start:** `ppo_pilot.py:36` (`DEFAULT_WALL_CAP 300`), 566, 569, 583-584, 603-604, 848-851. Executed `order_check.py`: `SystemExit(2)` comes after `PreparedProject`, `RaceBridgeEnv` and `CurriculumTrainingEnv` are initialized; cleanup ran and the output directory stayed empty. A probe launched without `--wall-cap-seconds 600` always takes this path.

## Prior findings (StepFun d1b1cc96)

Lens columns: L1 prior-findings, L2 gate false-PASS, L3 exec-repro. "n/a" means the lens did not assess the finding.

| # | Area | L1 | L2 | L3 | Final | Evidence on cdfa93f |
|---|---|---|---|---|---|---|
| 1 | Probe gates and BC pin | fixed | partial | fixed | **partially fixed** | Gates are enforced (`ppo_pilot.py:288-317`; exit 76 at 591-598), and the BC SHA `131ecf06...` is pinned (83-85, 588-589, 629-630; mismatch exits 75). StepFun's fake env now fails 4 gates. L1 and L3 judged from code and stub tests; L2 found that the real probe cannot execute (B3), and verification confirmed it. Residual: m1. |
| 2 | Real validation supplier, stop rules, selection binding | partial | partial | partial | **partially fixed** | Real supplier (450-474), stop rules on completed records (167-197), 27/81 manifest rule (332-404; `validate_intent_matrix.gd:68-213`), refusal when validation is absent (705-741). Open: B1 (the matrix cannot pass), M1, M2 (freeze unbound; `holdout_lab.gd:160-190` unchanged), m7. |
| 3 | Holdout row integrity false-PASS paths | fixed | partial | fixed | **fixed** | `_row_integrity` (`validate_holdout_lab.gd:412-476`). 23 false-PASS control checks pass; the failure probe detects all 11 corruptions (exit 74). L2's remainder (placement, decode revision) was rejected as a gate defect (Appendix B) and kept as optional o1. |
| 4 | Selection metric and manifest identity | partial | partial | fixed | **partially fixed** | Identity binding is fixed (`training_callbacks.py:164-231`; duplicate IDs refused). The clean-pass key is still the zero-recovery fraction (m5); L3 assessed only the consumer. |
| 5 | Curriculum stage cycle index | fixed | fixed | fixed | **fixed** | `curriculum.py:84-114`. The first Stage B and Stage D episodes are at index 0; `test_curriculum` passes 12 tests. |
| 6 | No-progress during grace | fixed | n/a | n/a | **fixed** | `race_training_bridge.gd:568-574`. StepFun's repro (window 1, recovery 180, tick 191) gives 0.0 with the window kept. The window-cap defect B2 is separate and pre-existing. |
| 7 | Switch bonus pre-crossing lateral | fixed | n/a | n/a | **fixed** | `race_training_bridge.gd:953-972`. 0.8 m before the crossing gives false; 0.6 m after gives true. v2 suite 96/96. |
| 8 | State digest and matched-window replay | partial | n/a | n/a | **partially fixed** | The digest now covers traffic history and recovery state (621-626), confirmed by probe. `matched_window_lab.gd` still has only `SyntheticBridge` and `classic_prefix_probe` (50-180, 594-690), and its CLI (820-834) takes no actor, so the 50 learned windows per pair cannot be produced. L1 code read only; L3 saw `test_style_tactics` pass. |
| 9 | Recovery cluster counting | fixed | fixed | fixed | **fixed** | `training_callbacks.py:116-125`; ordinals [1, 2] count as 2. |
| 10 | Matched-window style gates | fixed | n/a | n/a | **fixed** | `matched_window_lab.gd:425-445`; 26/26 self-checks, including 6 style-gate false-PASS controls. Residual: optional o1. |
| 11 | Constant-policy negative controls | partial | n/a | n/a | **partially fixed** | Six policies now run on 27 synthetic rows (162 rows), but three are rejected only by truncation (M3). L3 saw the 504-check case pass without checking it against the plan's wording. |

## Launch procedure (brief question 3)

No README, evidence file or script sequences the run. The only mention is a
feature description in `m4b-v2-transport-20261203.md:54-57`. The procedure
derived from the CLI, run from the root of a clean git checkout at cdfa93f
(the matrix runner needs a git toplevel; see m2):

1. **Re-baseline (plan prerequisite 2):** no v2-era command or record (m9).
2. **Probe:** `work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py --mode probe --seed {1811|1812} --steps 512 --wall-cap-seconds 600 --output <DIR>`
   - Writes `<DIR>/initialization_probe.json`.
   - Exits 0 on pass, 76 on gate fail, 75 on transfer refusal, 2 on a flag error.
   - The plan names no probe seed, and the code accepts only 1811 or 1812.
   - **On cdfa93f this always exits 76 (B3).**
3. **Seeds:** `... --mode curriculum --seed 1811 --steps 8192 --wall-cap-seconds 1200 --output <DIR1811>`, then the same with 1812 and `<DIR1812>`.
   - Each run writes `checkpoint-{2048,4096,6144,8192}.pt`, `intent-v2-{4096,8192}.json`, `intent-matrix-{4096,8192}.json`, `actor.json`, `model_card.json` and `summary.json`.
   - The bridge stages to `work/ppo-bridge-project` and holds `work/agents/coordinator/godot-test.lock` for the whole run. Matrix stages go under `work/tmp`, and the runner is called with `--no-lock`.
   - Exits 0, 77, 78, 79, 75, or 1 on an uncaught exception (m4).
   - **On cdfa93f each seed stops at 4,096 with exit 78 (B1), and the reward differs from the preregistration (B2).**
4. **Selection:** there is no CLI. `select_checkpoint` must be called by hand with `summary.validation.document`. The actor to freeze must be `validation.final.actor_path`, not `actor.json` (M1, M2).
5. **Freeze and holdout:** the `roadstorm.learning_holdout.freeze.v1` record is written by hand and carries no selection binding. The README command `godot --headless --fixed-fps 60 --path . --script res://tools/learning_holdout_lab/holdout_lab.gd` runs in place on the shared checkout with no stage, lock or timeout.

Hazards: omitting `--output` overwrites tracked artifacts and makes seed 1812
overwrite seed 1811 (m3). Seed order and the conditional start of 1812 are
procedural only. Cumulative evaluation time is not tracked (M4).

## Lead not adversarially verified

- **`style_inputs` mismatch at curriculum reset.** While verifying m8, verify-23 reported that `scripts/curr_reset.py`, which builds a `CurriculumTrainingEnv` like `ppo_pilot.py:569-581`, fails at the first reset with `BridgeError: bridge observation.style_inputs mismatch`.
  - `pilot.py:85` requires `style_inputs` of `[1,0]` or `[0,1]` for `ai_shared_v2`, and the raw reset response showed `style_inputs: None`.
  - The same verifier's raw `BridgeProcess` reset and `step_intent` runs succeeded.
  - This was not put through adversarial verification, and the harness may differ from the real CLI. If it is real, the probe and both seeds would stop at the first reset (failing closed).
  - Check it before launch. It does not change the verdict.

## Commands actually run

Paths are relative to `work/agents/m4b-recheck-cdfa93f/opus-5-5/`. "Snapshot" means that directory's own `git archive cdfa93f` export.
All Python ran with `work/learning-venv/bin/python` (SB3 2.4.0), with
`PYTHONPATH` set to the snapshot's `tools/learning_pilot` and isolated
HOME, TMPDIR and XDG directories. All Godot runs used the pinned
`4.7.2.stable.official.ed1daf0bf` on a private stage.

### Lens 1: prior-findings (`prior-findings/`)

| Command | Source | Outcome |
|---|---|---|
| `git archive cdfa93f \| tar -x`; `git rev-parse cdfa93f` | cdfa93f | Snapshot extracted; HEAD and cdfa93f both `cdfa93f0baa9...`; HEAD unchanged at the end of the session. |
| `unittest -v` on test_training_orchestration, test_training_callbacks, test_curriculum, test_ppo, test_pilot, test_styles | snapshot | 63 tests OK, 1 skipped reported (13 + 17 + 12 + 6 + 8 + 7). test_intent_decode and test_style_tactics not run. |
| `tools/learning_bridge_lab/run_validation.sh --project <snapshot>` | snapshot, plain-tar stage | PASS: 12 cases / 684 checks; v2 96 checks; client 26 checks with a 10,000-decision benchmark (replay digest `4dff67f2...`); deliberate failure probe `pass:false`. |
| `tools/learning_holdout_lab/run_validation.sh --project <snapshot>` | snapshot | Exit 2: needs a git checkout root. Its Godot steps were run directly (next two rows). |
| `validate_holdout_lab.gd` | imported stage | PASS: 7 cases / 1,099 checks; false-PASS controls 23; constant-policy 504 checks / 162 rows. |
| `failure_probe.gd`; `holdout_lab.gd` with no freeze record | imported stage | Probe exit 74 `pass:true`, 11 corruptions detected. Runner exit 73 `actor_code_not_frozen`, 0 scenarios opened. |
| `scripts/py_checks.py` | snapshot | Findings 5, 9, 4 and 1 checks as tabled; new: terminal step at 8,192 raises `CurriculumError` (m6). |
| `scripts/review_probe.gd` | imported stage | Findings 6, 7, 8 confirmed fixed; no-progress per-decision values sum to -2.10 (B2). |
| Runner overlay applied by hand, then `scripts/matrix_row_probe.gd` | stage + committed overlay | One validation row: `personality_realized` is int 0, `personality_valid=false` (B1). |
| `validate_intent_matrix.gd -- --self-test` | overlay stage | 18 checks, 0 failures; 27 / 81 rows selected; zero episodes. |
| `validate_matched_window_lab.gd` | stage | `pass:true`, 26/26. |
| `scripts/constant_full_probe.gd` | stage, synthetic seeds | Zero, brake and speed reach 27/27 at full length (M3). |
| `git diff --check b0aa78e..cdfa93f`; `sh -n run_intent_matrix.sh` | repo object store | Clean. |

### Lens 2: gate false-PASS (`gate-falsepass/`)

| Command | Source | Outcome |
|---|---|---|
| `git archive`; `rev-parse` | cdfa93f | Snapshot exported; main HEAD equals cdfa93f. |
| `scripts/probe_unpack.py` | snapshot | Real policy FAIL with 0 decisions and `{schema: 8}`; 2-tuple stub PASS with 512 (B3). |
| `scripts/ckpt_order.py` (train stubbed) | snapshot + SB3 | 64 train() calls; `[validate 8192, train 8192]` (M1). |
| `scripts/boundary_reset.py` | snapshot | Length 128 gives `CurriculumError` (worker_failure); length 129 completes (m6). |
| `scripts/select_adversarial.py` | snapshot | `pass:false` documents pass the hard gates; seed 4242 selected with mismatched actor (M2). |
| `scripts/inprogress_recoveries.py` | snapshot | 25 in-progress recoveries, no stop (m7). |
| `scripts/classify.py` | snapshot | Reward error mislabelled `schema_revision_mismatch` (m4). |
| `unittest discover` | snapshot | 68 ran, 63 OK; 5 failures + 1 setUpClass error, all from git layout in intent_decode and style_tactics (o2). |
| `git -C <snapshot> archive`; `run_intent_matrix.sh --self-test --project <snapshot>` | snapshot | Archive has 0 entries; runner rc 2 (m2). |
| `git ls-tree` on artifacts and file modes; `status` | cdfa93f | Three tracked files in `artifacts/ppo`; runners are 100755; main learning paths clean. |

### Lens 3: exec-repro (`exec-repro/`)

| Command | Source | Outcome |
|---|---|---|
| `git archive`; key-file sha256 | cdfa93f | Tree `e127959f...`; key hashes match the orchestration repair table. |
| `run_py_suite.sh` (8 modules) | snapshot | pilot 8, ppo 6, styles 7 (0 skipped), curriculum 12, callbacks 17, orchestration 13 OK. intent_decode and style_tactics error: `work/tmp` missing, then pathspec and `src/src` staging failures. |
| Private repo `gitsrc` via `git init/add/commit` | tree identical to cdfa93f | HEAD `f446ae6`, tree `e127959f...`. |
| `learning_bridge_lab/run_validation.sh --steps 100` | snapshot | PASS in 14 s: 684 / 96 / 26 checks, 53.2 steps/s; deliberate probe rc 73. |
| `learning_holdout_lab/run_validation.sh` | gitsrc | PASS in 522 s: 7/7 cases, 1,099 checks, probe rc 74, refusal rc 73, zero real holdout races. |
| `run_intent_matrix.sh --self-test` | gitsrc | PASS in 16 s, 18 checks, zero episodes. |
| test_intent_decode, test_style_tactics | gitsrc | 6 + 5 OK. Total 63 + 11 = **74**, matching the coordinator. |
| `GIT_CEILING_DIRECTORIES=... run_intent_matrix.sh` | snapshot | rc 2, "not a git repository". |
| `scripts/sb3_order_probe.py`; `selection_binding_probe.py`; `terminal_at_cap_probe.py` | venv / snapshot | Seam sees 3 of 4 train() calls; `'a'*64` accepted against `'f'*64`; `CurriculumError` after 8,191 steps. |
| `rev-parse HEAD`; `status --short` | shared checkout, read-only | cdfa93f; one untracked report from another reviewer (not read). |

### Verification passes (`verify-N/`, each on its own snapshot)

| Dir | Command | Outcome |
|---|---|---|
| verify-0 | Committed overlay extracted and applied; stage import rc 0; untrained intent-v2 export; `personality_probe.gd` | B1 confirmed. |
| verify-1 | `verify_no_progress_probe.gd`; `git show e872b53` | B2 confirmed; same code at e872b53. |
| verify-2, -13, -25 | `final_update_order.py`, `actor_binding.py`, `order_probe.py`, `binding_probe.py` (train recorder) | M1 confirmed; hashes differ. |
| verify-3 | `full_constant.gd` at limit 120 and limit 0 | M3 table. |
| verify-4, -18, -28 | Venv `inspect` of callback order; cold import 12 s; row arithmetic | M4 figures. |
| verify-5, -15 | `probe_clean_key.gd`, `consumer_tie.py`, `clean_probe.gd`, `select_probe.py` | m5 figures. |
| verify-6, -17, -26 | Runner with stub engine or `GIT_CEILING`; `ppo_pilot.run_intent_matrix` | rc 2; `TrainingValidationError`. |
| verify-7, -22, -31 | `cap_terminal_repro.py`, `boundary_reset.py`, `cap_terminal_main_probe.py` through `main()` | m6; exit 78. |
| verify-8, -19, -27 | `probe_keys.py`, `probe_keys2.py`, `probe_timing_check.py` | m1: no timing keys. verify-19 also reproduced B3. |
| verify-9, -14, -33 | `harness.py`, `exit_harness.py` through `main()`; `trace_status.py`; `exc_hierarchy.py` | m4 table; `TimeoutExpired` gives exit 1 with no summary. |
| verify-10, -23, -34 | `seed_check.py`, `seed_raw.py`, `seed_equiv.py` (24 groups); `curr_reset.py` | m8: identical dynamics. Also the unverified `style_inputs` lead. |
| verify-11 | `probe_style_gates.gd` | o1. |
| verify-12 | `probe_unpack.py`; the 5 stubbed tests | B3: real policy FAIL; stubs OK. |
| verify-16 | `select_adversarial.py` | M2. |
| verify-20, -29 | `git ls-tree`, AST parse, reads | m3. |
| verify-21 | `inprogress_recoveries.py` | m7. |
| verify-30 | Python suites (12 / 13 / 17 OK); overlay stage; self-test 18/0; BC-transfer intent-v2 export; **real 27-row midpoint matrix**; `probe_enum.gd` | rc 1; 688 checks, 56 failed, 54 of them personality (B1). |
| verify-32 | `wallcap_order.py` | Training cap fires at step 4097 after a validator call. |
| verify-35 | Snapshot runs of intent_decode and tactics | o2. |
| verify-36 | `order_check.py` | o3. |
| verify-37 | Searches only | m9. |

## Files inspected

- **Plan and evidence:** `docs/evidence/m4b-experiment-plan-v2-20261203.md`; `m4b-experiment-plan-v2-decision-20261203.md`; `m4b-v2-review-repairs-{bridge,gates,orchestration}-20261203.md`; `m4b-v2-transport-20261203.md`; `m4b-v2-bridge-20261203.md`; `learning-prerequisites-20261203.md`; `ppo-pilot-20261201.md`; `learning-styles-20261202.md`.
- **Other docs and review:** `docs/BENCHMARKS.md`; `docs/OPPONENT_AI.md`; `docs/STATUS.md`; `review/implementation/m4b-v2-stepfun-d1b1cc96.md`.
- **tools/learning_pilot:** `ppo_pilot.py`, `training_callbacks.py`, `curriculum.py`, `style_env.py`, `bridge_env.py`, `bridge_transport.gd`, `pilot.py`, `m4b_experiment_v2.json`, `m4b_validation_v2.json`, `matched_window_lab.gd`, `validate_matched_window_lab.gd`, `failure_probe_ppo.py`, `run_style_tactics.sh`, `README.md`, and the tests (`test_training_orchestration.py`, `test_training_callbacks.py`, `test_curriculum.py`, `test_ppo.py`, `test_intent_decode.py`, `test_style_tactics.py`).
- **tools/learning_eval_lab:** `validate_intent_matrix.gd`, `run_intent_matrix.sh`, `learning_eval_lab.gd`.
- **tools/learning_holdout_lab:** `holdout_lab.gd`, `validate_holdout_lab.gd`, `failure_probe.gd`, `load_manifest.gd`, `m4b_holdout_v2.json`, `run_validation.sh`, `README.md`.
- **tools/learning_bridge_lab:** `validate_m4b_v2.gd`, `run_validation.sh`.
- **src:** `src/learning/race_training_bridge.gd`, `src/learning/roadstormer_intent.gd`, `src/race/race_simulation.gd`, `src/race/classic_planner.gd`, `src/race/race_rules.gd`, `src/race/race_replay.gd`.
- **SB3 2.4.0 in `work/learning-venv`:** `common/on_policy_algorithm.py`, `common/vec_env/dummy_vec_env.py`, `common/callbacks.py`.

## Capability limits

- **What was not run:** no PPO optimizer step (every SB3 run stubbed or recorded `train()`), no real probe through the Godot-backed CLI, no end-to-end curriculum CLI with a real bridge, no real 81-row final matrix, no holdout scenario (9907-10869), no Git mutation and no edits to tracked files.
- **Inferred rather than observed:**
  - That the final PPO update changes the actor (M1) follows from PPO semantics.
  - The probe's exit 76 (B3) and the 4,096-decision late failure of a non-git launch (m2) are from code and SB3 source.
  - The M4 timings are projections from the plan's v1 rate; v2 throughput is unmeasured.
- **Validation rows touched:** lens 1 ran one row with a synthetic actor. Verify-30 ran the full 27-row midpoint with an untrained BC-transfer export (no optimization, outside the training CLI). Lens 3 treated `--check-only` decisions as iteration consumption under plan 2.1 and did not run them. The coordinator should decide whether the review-side validation runs need a ledger note.
- **Private git repo:** the four git-dependent checks ran in a private repo whose tree is byte-identical to cdfa93f, under a different commit SHA (`f446ae6`).
- **Indicative timings:** host load average was about 9-15 from other agents.
- **Unresolved:** lens 1 reported 1 skipped test where lens 3 saw 0 skipped in `test_styles`.
- **Single-lens assessments:**
  - Prior findings 6, 7, 8, 10 and 11 were traced in code by lens 1 only. For finding 8, the matched-window learned-actor gap rests on a code read.
  - The `style_inputs` lead was not verified.

## Appendix A: severity reconciliation

| Final | Original lens rating(s) | Verifier rating(s) |
|---|---|---|
| B1 personality type | L1 blocker; L3 missing-evidence major | blocker (verify-0, -30) |
| B2 no-progress cap | L1 blocker | blocker (verify-1) |
| B3 probe 3-tuple | L2 blocker | blocker (verify-12) |
| M1 actor binding | L1 major; L2 blocker; L3 blocker | major (verify-2, -13, -25) |
| M2 selection/freeze | L2 major; L1 major (merged procedure item) | major (verify-16); minor (verify-6) |
| M3 constant control | L1 major | major (verify-3) |
| M4 evaluation budget | L1, L2, L3 major; L3 midpoint-in-training minor | major (verify-4); minor (verify-18, -28, -32) |
| m1 probe timing/cap | L1 minor; L2, L3 major | minor (verify-8, -19, -27) |
| m2 source binding | L2, L3 major | minor (verify-17, -26) |
| m3 launch docs/output | L1, L2, L3 major | minor (verify-6, -20, -29) |
| m4 exit codes | L1 minor; L2 major; L3 minor | minor (verify-9, -14, -33) |
| m5 clean-pass key | L1, L2 major | minor (verify-5, -15) |
| m6 terminal at 8,192 | L1, L2, L3 minor | minor (verify-7, -22, -31) |
| m7 in-progress recoveries | L2 minor | minor (verify-21) |
| m8 seed label | L1, L2, L3 minor | minor (verify-10, -34); optional (verify-23) |
| m9 re-baseline evidence | L3 minor | minor (verify-37) |
| o1, o2, o3 | optional | optional (verify-11, -35, -36) |

## Appendix B: rejected candidates and corrected sub-claims

**Rejected finding**

- **"Holdout row gate does not check initial placement or actor decode revision"** (L2, minor). Rejected as a gate defect:
  - The row's `action_decode_revision` and `style` are literals derived from the request (`holdout_lab.gd:348-349`). The real enforcement happens earlier: `run_matrix` refuses a non-v2 actor (376-377, 433-435), `_run_episode_impl` refuses a mismatched or invalid style (202-213), and `step_intent` refuses a wrong revision (`race_training_bridge.gd:223-226`). Error rows lack counters and fail `negative_counter`.
  - Placement comes from manifest values regardless of seed (`holdout_lab.gd:108-128`, `learning_eval_lab.gd:184-202`). It is code-frozen, checked on all 27 manifest geometries, and recorded per row.
  - Holding Classic to 27/27 matches plan section 10 and can only cause a false FAIL.
  - Kept only as optional hardening in o1.

**Sub-claims corrected during verification**

- **Exit codes:** the probe consumes 0 decisions, not 0-512 (B3). Several candidates claimed exit 77 or 79 where the real code gives 78 (m2, m6; B1 also exits 78).
- **Overstated scope:**
  - "Summary records only HEAD": `source_sha256` covers 15 files (m2).
  - "The probe overwrites tracked files": only curriculum mode does (m3).
  - "The training distribution differs" and "no per-episode diversity": refuted by verify-23 and verify-34; per-episode variety comes from the recipe digest (m8).
- **M4 sub-claims:** iteration caps are not a defect; Godot is not orphaned indefinitely; each training-path matrix call is bounded at about 1,860 s.
- **Not defects by themselves:** "never discriminates" holds only for ties at 0.0 recoveries (m5). The midpoint after 31 updates matches SB3 semantics, and missing parity on checkpoint exports cannot produce a false PASS (M1). StepFun finding 3's remainder is not a gate defect (above).
- **Line references:** the stale README text is at 122-127, not 116-123. The test's "eleventh" call is actually the 12th (B2).

Final verdict: **changes required**
