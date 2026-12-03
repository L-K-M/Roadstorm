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

The user's standing instruction, "Continue until done. Do not stop.", is treated
as the separate authorization for bounded M4B implementation and the local
initialization probe/training pilot within this plan's preregistered caps and
stop rules. The plan's launch prerequisites remain mandatory: source freeze,
evaluation-only v1 re-baseline, delta implementation and section 12 checks,
initialization probe, measured projection and coordinator ledger before any
optimization starts.

No training or v2 source implementation had been launched when this decision was
first committed. Implementation may now proceed in bounded, independently
verified slices; training remains blocked until every prerequisite passes.
