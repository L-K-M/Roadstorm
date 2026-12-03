# M4B v2 experiment-plan decision, 2026-12-03

## Decision

The third and final bounded M4B pilot plan in
[`m4b-experiment-plan-v2-20261203.md`](m4b-experiment-plan-v2-20261203.md) is
approved as a preregistered plan by two independent rechecks:

- GLM 5.3: approve in
  [`m4b-experiment-plan-v2-glm-recheck-c0f09626.md`](../review/implementation/m4b-experiment-plan-v2-glm-recheck-c0f09626.md).
- StepFun 5 Preview: approve in
  [`m4b-experiment-plan-v2-stepfun-recheck-967e6e0f.md`](../review/implementation/m4b-experiment-plan-v2-stepfun-recheck-967e6e0f.md).

Both rechecks report no remaining findings. The earlier revise verdicts and
all corrections remain preserved in the review record.

## Approved scope

- Pilot iteration 3 of 3, with two preregistered seeds 1811 and 1812.
- 16,384 optimized decisions plus a 512-decision short-run initialization
  probe, within the existing decision and wall caps.
- Narrow `ai_shared_v2`, training-side `step_intent` transport, real v2 actor
  export/evaluation, teleport-safe reward, curriculum, callbacks and metrics.
- A fresh 27-row holdout with all nine `off_line_recovery` rows starting 0.8 m
  beyond the legal corridor edge.
- Deterministic action-prefix replay for matched-window forks.
- Hard completion, recovery, cluster, intervention, pace and style gates, with
  incomplete evidence never reported as a pass.

## Authorization boundary

This decision approves the plan only. It does not authorize training, actor
generation, source implementation, Git changes or M4B acceptance. The plan's
own launch prerequisites remain mandatory: source freeze, evaluation-only v1
re-baseline, delta implementation and section 12 checks, initialization probe,
measured projection, coordinator ledger and separate authorization before any
training starts.

No training or v2 source implementation has been launched by this decision.
