# M4B v2 review repairs: validation, holdout and metric gates

Date: 2026-12-03 UTC. Base checkout: `ee27a3913956ec10c00852d79ebcb8da9e89d847`.
Review addressed: `review/implementation/m4b-v2-stepfun-d1b1cc96.md`, findings 3, 4, 9, 10 and 11.

No training, optimization, actor generation, selection of a real checkpoint, real
holdout execution, or Git mutation was performed. All racing used synthetic
seeds 42000-42338. The real 9907-10869 holdout remains deferred.

## Changes

### Validation-only selection (finding 4)

`tools/learning_pilot/training_callbacks.py` now verifies the committed
`m4b_validation_v2.json` canonical SHA-256
`3834fec9790c7eaa8989367306c37c032309c9c6d76ccceaacc54ac11009f9f0`
(file SHA-256 `592d05d92be03a71e60d9740e59b1ef6bfe7ba5c21fc736ce9a8e40a802324f4`).
The midpoint must match the exact 27 committed scenario identities, including
scenario ID, base scenario ID, seed, family, difficulty and personality. The
final matrix must match the exact 81 derived committed validation identities,
not three copies of the 27-row subset. Missing, duplicate, substituted and
fabricated identities refuse selection. Every result carries the canonical
manifest hash.

The second ranking key is the supplied per-style `clean_pass_success`, averaged
across the two equal-sized styles. Zero-recovery row fraction is not used.
Results are preserved in canonical seed order. When supplied, `actor_sha256`
and `checkpoint_sha256` are validated and copied to the documented receipt
fields `selected_actor_sha256` and `selected_checkpoint_sha256`; the latter
also accepts the orchestrator's checkpoint-to-digest map. The receipt includes
`validation_manifest_sha256` and `validation_sha256`.

### Recovery clusters (finding 9)

Each preserved recovery event row now increments its
`(course_revision, difficulty, route_bin)` cluster by one. The one-based
`recovery_count` ordinal is not summed. A two-row `[1,2]` fixture produces a
count of two and does not trigger the three-event midpoint refusal.

### Holdout semantics (finding 3)

`validate_holdout_lab.gd` requires a finished row to have
`termination_reason=participant_finished`, no bridge truncation, no decision
or test-limit guard, no safety cap, no refusal and no environment error.
Realized opponent personality must equal the requested personality. Decisions,
consumed ticks, recovery/pass/intervention counters and event counters,
refusals and environment errors must be finite, integral and nonnegative on
every row before aggregation.

Distinctive false-PASS controls cover contradictory finish reason, bridge
truncation, decision guard, test decision limit, wrong realized personality,
and a cancelling `[-1,+1]` refusal pair. Existing finish, recovery, pass,
intervention and cluster corruption controls remain.

`holdout_lab.gd` already emitted the required finish, truncation, guard,
personality and counter fields, so no runner change was needed.

### Matched-window style gates (finding 10)

Surge recovery and off-road totals may not exceed Switch's. Switch commits,
lane reversals and recoveries may not exceed Surge's. Separate Surge and
Switch Classic pace ratios must each be within 0.90-1.10. The gate report
preserves both ratios. Six synthetic false-PASS controls cover Surge recovery,
Surge off-road, Switch commits, Switch reversals, Surge pace and Switch pace.

### Constant/unsafe policies (finding 11)

The validator and failure probe now execute all six constant policies on all
27 synthetic non-holdout scenarios through the real episode runner, 162 rows
per script. `validate_policy_matrix` applies the 27-row identity, finish and
recovery gates to actual outcomes. Every policy matrix must be rejected by a
finish or recovery gate; finish and recovery failure codes are reported
separately. Repeated digest validation is not applied to these single-pass
negative controls. Refusals are reported as actual outcomes, not assumed or
forbidden. The per-policy probe limit is 120 decisions and cannot affect the
real holdout runner.

## Verification

Engine: Godot `4.7.2.stable.official.ed1daf0bf`, headless, fixed 60 Hz, isolated
archive/scratch copies.

Python, from `tools/learning_pilot` with `work/learning-venv/bin/python3`:

```sh
python3 -m unittest test_training_callbacks test_curriculum test_ppo test_pilot test_styles
```

Result: 50 tests, OK, 1 skipped, 0 failures. The callback suite contains 17
tests, including manifest identity/count refusals, supplied clean-pass ranking,
digest preservation, event-row clustering and checkpoint digest maps.

Pinned holdout driver:

```sh
tools/learning_holdout_lab/run_validation.sh --godot /opt/homebrew/bin/godot
```

Result: PASS, 7/7 cases, 1,099 checks, 0 failures. Failure probe exit 74;
unfrozen real-runner exit 73; zero real holdout races. Case counts:
committed manifest 15, synthetic loader 4, loader refusals 31, explicit
placement 518, freeze refusal 4, validator false-PASS controls 23, constant
policies 504.

Actual synthetic constant-policy outcomes (27 rows each):

| Policy | Decisions | Finishes | Recoveries | Mean | Max | Refusals | Failed gates |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| zero intent | 2,055 | 25 | 3 | 0.111111 | 1 | 0 | finish |
| full brake | 2,151 | 24 | 4 | 0.148148 | 1 | 0 | finish |
| full speed | 2,016 | 25 | 4 | 0.148148 | 1 | 0 | finish |
| fixed left | 2,655 | 8 | 76 | 2.814815 | 6 | 0 | finish, recovery, episode recovery |
| fixed right | 2,717 | 8 | 73 | 2.703704 | 6 | 0 | finish, recovery, episode recovery |
| alternating | 2,358 | 10 | 51 | 1.888889 | 4 | 2 | finish, refusal, recovery, episode recovery |

Total: 162 actual rows and 13,952 decisions per script. Zero environment errors.
The first three policies finish many short synthetic rows but fail the 27/27
finish gate; they are not claimed to fail recovery. Fixed and alternating
policies fail both finish and recovery gates.

Pinned matched-window validator in an isolated archive with current owned
overlays: PASS, 26/26 self-checks, private Classic prefix replay at seed 31337
accepted. This includes all six style-gate false-PASS controls. No learned
matched-window matrix was produced.

`git diff --check` on owned modified paths produced no output. Git was not
mutated.

## Final owned-file SHA-256

- `training_callbacks.py`: `efa833fca502f1f5548c1bd4ee59fc9f688c717268516297a55bd700b00a9992`
- `test_training_callbacks.py`: `dcd914eb709562cb5769459160923a809bd8f41056ea30f9ad09b980567993f1`
- `matched_window_lab.gd`: `c568bd90496b2c61e7f8c47145f1b8f812b080d9f034aa545ac5f794087a86b2`
- `validate_matched_window_lab.gd`: `2cb9e61c116b1224e2c85b8a103cdbe7af08643c872a948b4ae3958e17ded014`
- `holdout_lab.gd`: `20b9373c1609bbdc7ecc124a6a46528b72411c6fc8ec8218eb6bb82a789431ec`
- `validate_holdout_lab.gd`: `de6c5c212d1db09845604689b16b76661225de54bb1f1fd06369cb64fd80c1e8`
- `failure_probe.gd`: `0dec81bc738a3c353c877be89a46e3fb4c10a621a6722d6b265bde7b84026bc8`

## Limits

- No real 27/81 validation matrix, real checkpoint selection, real 81-row
  holdout matrix, 50-window learned matched matrix or blinded review was run.
- The constant-policy matrix proves the negative-control path on synthetic
  rows only. It does not establish the required real holdout outcomes.
- A LongCat review helper was attempted but its provider returned a usage-limit
  error. No independent helper review result is claimed.
- Other workers' active changes were present in the shared checkout and were
  not modified. The pinned drivers used isolated source snapshots.
