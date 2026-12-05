# Game-flow state laboratory

`src/presentation/game_flow.gd` is a pure deterministic single-player flow
controller for the bounded M5.3 slice. It is not UI wiring or full M5.3/M6
acceptance.

## Component behavior

- Explicit `State`, `Event`, `ReadyState`, `Mode`, `Outcome` and `Refusal` enums drive
  `MENU -> JOIN -> SELECT -> RACING -> RESULTS`.
- `JOIN` opens the flow. `SELECT_PROFILE` requires nonempty string `profile_id`
  and `car_id` values and sets readiness to `NOT_READY`.
- `SET_READY` accepts only `ReadyState.NOT_READY` or `READY`; booleans and
  `UNSET` are refused. A ready selection cannot be changed until readiness is
  revoked.
- `START_RACE` requires a selection and explicit `READY`, then allocates the
  first attempt identity, `1`.
- `SUBMIT_RESULT` requires the live `attempt_id`, `Outcome.COMPLETED` or
  `Outcome.DNF`, a nonnegative integer `elapsed_ms`, and a positive integer
  `finish_position`. DNF also requires a nonempty string `dnf_reason`;
  COMPLETED refuses a nonempty reason (`INVALID_DNF_REASON`). It atomically
  accepts an immutable result and enters `RESULTS`. Only COMPLETED sets
  `completion_awarded`; a DNF is a classified result, never a completion.
  Optional `mode` defaults to `Mode.QUICK_RACE`, preserving J03's RaceWorld
  payload. The accepted result adds `mode`, `mode_name` and derived
  `reward_eligible` and bound profile persistence. Only completed saved-profile
  Quick Race and Career results are eligible;
  Practice, Time Attack, Arcade Rush, Local Cup, exhibition and every DNF are
  not; memory-only profiles are also ineligible. A supplied `reward_eligible`
  must be a boolean matching that derivation.
  Eligibility is not an award transaction; J21 owns amounts and idempotency.
- `REMATCH` requires accepted results, increments the deterministic attempt
  identity, clears the previous active result, and retains profile/car.
- `CANCEL` is accepted only in `JOIN` or `SELECT`. `ABANDON` is accepted only
  in `RACING`. Both return to `MENU` with distinct outcomes and neither
  produces a completion or accepted result.
- `RETURN_TO_MENU` is accepted only from `RESULTS`.
- Every refusal returns `changed: false`, an actionable error and a snapshot.
  Invalid and out-of-order events do not mutate state.
- `accepted_result()`, `snapshot()` and decision snapshots return deep copies,
  so caller dictionary mutation cannot rewrite an accepted result.

The controller validates identity shape, not whether a profile/car exists in a
store. It performs no persistence, reward acknowledgement, UI, race simulation
or device work.

## Run

```sh
tools/game_flow_lab/run_validation.sh \
  --timeout 120 \
  --log work/agents/7846578c-754b-4a94-89eb-5f57f06ee06c/game-flow-validator.log
```

The runner checks the pinned engine `4.7.2.stable.official.ed1daf0bf`, stages a
minimal private project and cache, and runs 16 cases covering positive flow,
selection/readiness/result validation, mode/reward eligibility, result integrity, cancellation,
abandonment, rematch, DNF results with rematch, return to menu, out-of-order refusals, deterministic
replay, instance independence, and the unsupported event matrix. It then runs a
deliberate failing-check proof and requires a nonzero exit.

Exit codes: `0` for validator plus failure-proof success, `1` for a failed
validation/output gate, `2` for unsafe input or an unusable/mismatched engine.
Each engine call and lock wait is bounded by `--timeout`, capped at 120 seconds.

## Limits

This lab does not exercise scenes, rendering, physical input, race production,
profile storage, save recovery, reward acknowledgement, full M5.3 acceptance or
M6.4.
