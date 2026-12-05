Reviewer route: `stepfun/step-5` through Pi.

Final transport SHA-256 c953e9973d917dfbc36900a3d2c793fde214dc4cb1de13dce316387e7c19484f and validation script SHA-256 99d3d9b46cd871caf7ec1d74580873ce2f0401fbb206ca8040a7ec1f166df32c.

## Verdict

The two prior default/raw validation findings are **resolved in the revised source**. I found **no important correctness, safety, or lifecycle regression** in the changed paths. The optional physics query appears read-only and appropriately bounded.

### Prior findings

1. **Default raw reset rejection: resolved.**
   - `jolt_transport.gd:198-200` converts raw-mode JSON `null` style inputs to `[]`.
   - `jolt_transport.gd:205-213` validates raw style inputs, defaults an empty difficulty to `"racer"`, and permits an empty family in raw mode.
   - Intent mode still requires a known family/difficulty and matching one-hot style.
   - `validate_protocol.py:118-132` now exercises the Python client’s default-shaped raw reset, followed by a raw step.

2. **Raw `style_inputs` bypassing validation: resolved.**
   - `_raw_style_inputs_valid()` at `jolt_transport.gd:98-107` rejects nonempty inputs for `"none"`, requires exactly two values otherwise, and checks numeric type, finiteness, and `[-1, 1]`.
   - This runs before bridge/host mutation at `jolt_transport.gd:205-207`.
   - `validate_protocol.py:116-132` checks rejection of `style="none"` with `[0, 1]` and verifies the preceding episode digest remains unchanged.

### Optional physics query

No concrete correctness or safety problem found:

- `jolt_transport.gd:157-168` rejects queries before host readiness and requires `include_physics` to be an actual boolean.
- The inherited query result remains present; the snapshot is only added when requested.
- `JoltTrainingHost.snapshot()` (`src/learning/jolt_training_host.gd:239-253`) reads transforms into fresh arrays and returns a new dictionary. It does not reset, step, attach, or otherwise mutate simulation/host state.
- The payload is bounded by the eight-body host rather than an unbounded simulation history. Sorted body IDs make output ordering deterministic.
- Failed decisions still tear down the host on `environment_error` (`jolt_training_host.gd:217-235`), preserving the prior stale-generation protection.

One coverage limitation remains: reset and step responses do not themselves include the physical snapshot. Attribution therefore requires a separate `query` immediately after the decision, as the validator does. That is a protocol ergonomic limitation, not a demonstrated correctness defect.

### Regressions

None judged important. The new recipe restrictions at `jolt_transport.gd:109-141` are stricter than the generic client, particularly the documented no-wrap placement bound, but that is an explicit prototype restriction rather than an accidental regression. Validation occurs before host reconfiguration or reset.

## Evidence limitations

- Read-only static review. I did not change files or run commands, Godot, the validator, tests, or exports.
- The validator’s assertions were inspected, **not observed passing**. In particular, body movement and physical tick synchronization remain source-level expectations.
- The validator covers default raw reset and one malformed raw style case, but not every wrong-length, nonnumeric, nested, or nonfinite raw input combination. Those cases are handled by inspection of `_raw_style_inputs_valid()`.
- It also does not test repeated physics-query overhead, malformed/nonfinite physical transforms, long-run reset cleanup, or actual Jolt collision/placement parity.
- This is not runtime protocol verification or release approval.
