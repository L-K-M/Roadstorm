# Planning rollback review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Scoped test recheck; private diff SHA-256 `1362cfd11d769fe512237a7491824415f01c900042fd6aa5c2d4299218cb3c22`.

## Verdict

No new important production correctness issue found in the scoped v6 diff.

The four prior coverage findings are substantially addressed:

- **Planning followed by recovery:** `_planned_recovery_failure_case()` forces the first motion call to refuse for a planned car, enters invalid-world recovery, then fails the second motion call. It verifies restoration of pre-planning car, planner state, intent, clock, body and anchor. This exercises the recovery-before-planning restore ordering.
- **All planner fields:** `PlannerState.assign_from()` copies all 11 current fields, and the test asserts all 11 after rollback.
- **Support state:** the test now covers non-null cached support produced during probing, cached support distance, support-transform restoration, support-distance configuration, collision mask, support normal and air velocity.
- **Identity:** car-object identity, planner-state identity, intent identity and planner-telemetry identity are explicitly protected in the ordinary planning case. The implementation restores references rather than equivalent replacements.

## Remaining limitations

These are coverage limitations, not identified runtime defects:

1. **Four planner fields are asserted only at default values.**
   `reset_generation`, `history_valid`, `post_reset_defaults_applied` and `commit_started_tick` are not seeded with adversarial non-default values. Omitting their assignments from `assign_from()` could therefore escape this particular fixture.

2. **Command identity is not enforced.**
   `runtime.command` and `runtime.executed_command` are compared with `==`, not `is_same()`. Replacement commands with equal values would pass.

3. **Follower intent identity is not enforced.**
   `_follower_failure_case()` checks dictionary equality, not reference identity. Ordinary planning intent identity is covered, but follower-path intent identity is not.

4. **The combined planning/recovery test has narrower rollback assertions.**
   It does not reassert commands, telemetry identity, support cache/configuration or collision mask after the recovery interaction. Those are covered separately in ordinary planning.

5. **Static review only.**
   I did not execute the strengthened test or independently recompute the diff SHA-256. The runtime conclusion relies on inspection of the supplied candidate and current production sources.
