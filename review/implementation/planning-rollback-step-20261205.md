# Planning rollback review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Initial code review; private diff SHA-256 `8290718bf80cf2a0105d727b8c2ea446207a039723fe077047f4e72744a6bf4f`.

Reviewed the exact candidate diff. SHA-256 matches `8290718bf80cf2a0105d727b8c2ea446207a039723fe077047f4e72744a6bf4f`; base is `0b1acb5`.

No production correctness defect found in the requested pre-motion-commit scope. All current `PlannerState` fields are copied, `will_plan` is behaviorally equivalent for the current call path, follower/support objects are replaced rather than mutated, identities are restored, and recovery rollback precedes planning rollback correctly.

Concrete regression-coverage gaps:

1. **Recovery-journal interaction is untested.**
   `rollback-regression-v5.gd:199-301` exercises ordinary planning/follower refusal, while the existing recovery case at `:64-116` recovers cars before ordinary planning. Nothing covers an ordinarily planned car subsequently entering `_prepare_invalid_world_recovery`, then failing motion. That is the important ordering path for `race_jolt_backend.gd:318` and `:818-836`; reversing the two restore passes could escape these tests.

2. **PlannerState coverage checks only two fields.**
   `rollback-regression-v5.gd:227-240` seeds and verifies `last_decision_tick` and `executed_label`. The other nine fields copied by `candidate-planner.gd:500-511`, including `pass_opportunity_decisions`, reset fields, commitment fields, and interruption fields, could be omitted without failing the suite.

3. **Support configuration/cache rollback is only partially covered.**
   `rollback-regression-v5.gd:224-245` sets `cached_support = null` and does not seed or assert `support_config.max_support_distance_m`, `cached_support_distance_m`, or `body.collision_mask`. Removing the corresponding save/restore operations at `planning-candidate-backend.gd:810-814` or `:832-835` would likely remain undetected.

4. **Intent and telemetry identity are not protected.**
   `rollback-regression-v5.gd:242-244` checks empty telemetry and dictionary equality for intent; `:298` again checks intent equality only. The implementation restores references, but the tests would also accept replacement dictionaries, so they do not enforce the requested identity guarantee.

No tests or edits were performed.
