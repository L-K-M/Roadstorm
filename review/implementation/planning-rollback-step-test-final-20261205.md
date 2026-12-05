# Planning rollback review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Final test-only recheck; production code was unchanged.

No consequential defects found in this scoped static comparison.

- `rollback-regression-v7.gd` seeds all four formerly default planner fields in `_planning_failure_case()`: `reset_generation = 3`, `history_valid = false`, `post_reset_defaults_applied = true`, and `commit_started_tick = 17`. Their assertions are paired with explicit pre-tick values, so omission from rollback would be detected.
- The values are mutually plausible: a prior committed/reset history can coexist with the explicitly seeded `executed_label = "commit_pass"`, `last_decision_tick = 42`, and interrupted state. They do not prevent the forced planning path or invalidate the fixture.
- The strengthened planning/recovery case now checks command and telemetry identity with `is_same()`, preserves intent identity, and verifies support cache, distance configuration, and collision mask after recovery and refusal.
- Ordinary planning and follower cases also now enforce intent identity rather than dictionary equality.
- The combined recovery case itself does not newly seed those four planner fields; that coverage is provided by the strengthened ordinary planning case. This is a scope distinction, not a consequential defect.

The prior review’s relevant coverage limitations are therefore addressed. No files were edited or executed, and `work/agents/resume-ci-watchdog/source` was not inspected.
