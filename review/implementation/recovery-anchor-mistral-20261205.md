# Independent review: pure recovery anchor selector

Reviewer: resume-recovery-review-mistral. Read-only review; no scripts were
executed and HOME was not set or overridden. Logs were treated as provided
evidence, not re-run.

Reviewed:

- `work/agents/resume-recovery-planner/src/race/recovery_anchor_planner.gd` (311 lines, cited as `planner.gd`)
- `work/agents/resume-recovery-planner/tools/recovery_anchor_planner_lab/recovery_anchor_planner_checks.gd` (499 lines, cited as `checks.gd`) and `validate_recovery_anchor_planner.gd`
- `precision-red.log`, `precision-green-fixed.log`, `negative-occupied.log`
- `planner-original.gd` (diff baseline), `REPORT.md`

## Verdict per dimension

All seven requested dimensions pass on the current code. No important
findings.

### Invalid input — pass

- `planner.gd:149-158` rejects non-numeric, NaN/Inf, negative, and
  bool/string/null committed distances with `BAD_COMMITTED_TOTAL_DISTANCE`.
- `planner.gd:162-175` validates a non-null cap the same way
  (`BAD_MISSED_GATE_TOTAL_CAP`); null means no cap.
- `planner.gd:177-183` requires `candidates` to be an Array (`BAD_CANDIDATES`).
- `planner.gd:237-288` (`_validate_candidate`) requires a Dictionary with all
  six keys (242-244), non-empty String id (246-251), finite nonnegative
  `total_distance_m`/`station_m` (253-264), finite Vector3 position
  (266-271), and strict bools for `static_clear`/`occupied` (273-276) —
  no truthiness coercion of `1`/`"true"`.
- `planner.gd:200-206` rejects duplicate ids (`DUPLICATE_CANDIDATE_ID`) with
  the offending index in the diagnostic.
- Validation is atomic and runs before any filtering, so a malformed
  ahead-of-cap or blocked candidate still fails the request; covered by
  `checks.gd:395-418` (`malformed_ahead_not_ignored`,
  `malformed_blocked_not_ignored`). INVALID results carry refusal, error,
  diagnostic, and no candidate (`planner.gd:192-197, 201-206`;
  `checks.gd:463-481`).

### Integer precision — pass

- `planner.gd:10, 306-309` refuses `TYPE_INT` values above 2^53
  (9007199254740992) before `float()` conversion, so int-to-float rounding
  cannot reorder a value against the progress cap. Ints at or below 2^53 are
  exactly representable as doubles; huge negative ints are rejected by the
  `>= 0.0` check at line 311 regardless of rounding.
- Evidence: `precision-red.log:8,10` shows exactly the four pre-fix failures
  ("inexact committed/cap/candidate/station integer is refused",
  `checks.gd:263-273`); `precision-green-fixed.log:8,10` shows 378/378 pass.
  `diff planner-original.gd` confirms the guard at 306-309 is the only
  planner change relative to the original.

### Progress cap — pass

- `planner.gd:160-161` sets the limit to committed distance;
  `planner.gd:173-175` narrows it to `min(committed, cap)` when a cap is
  supplied, so a loose cap never loosens the committed limit.
- Eligibility at `planner.gd:215-216` skips only `total_distance_m > limit`,
  so the boundary is inclusive ("at or behind"). `checks.gd:146-190`
  verifies boundary acceptance at both committed and cap, HOLD when the cap
  is below every candidate, and zero-distance/zero-cap validity.

### Occupied/static filtering — pass

- `planner.gd:217-218` selects only candidates with `static_clear == true`
  and `occupied == false`; both fields are type-checked as bool first
  (273-276). `negative-occupied.log:4,10` shows the pre-filter red run (3
  failures in `all_blocked_hold`, including "got occupied expected safe");
  the current code plus `precision-green-fixed.log:4,10` passes
  `all_blocked_hold` 4/4 (`checks.gd:124-143`).

### Ties — pass

- `planner.gd:220-227`: strictly greater distance wins; exact equality
  selects the lexicographically smallest id (`candidate_id < best_id`,
  line 225), independent of input order. The `best_candidate.is_empty()`
  sentinel (line 221) is safe because validated candidates always contain
  all six keys. Policy is declared at line 33. `checks.gd:231-259` runs four
  input permutations of a 3-way tie plus a lower candidate; all select "a".

### Purity — pass

- Every entry point is static (`planner.gd:144, 237, 291, 303`); the class
  holds only constants, no member state, no RNG/time/singletons, so `select`
  is deterministic.
- Validation builds fresh canonical dictionaries (`planner.gd:278-288`)
  without mutating inputs; results deep-duplicate on construction
  (73, 87) and on every accessor (127-137); `to_dictionary` (109-119) copies.
  `checks.gd:422-460` verifies input immutability, getter/serialization copy
  isolation, and that later input mutation cannot change a returned result.

### Scope — pass

- The docstring (`planner.gd:3-8`) states the component is pure selection
  from caller-supplied evidence, that `static_clear`/`occupied` are caller
  facts (5-6), and that it does not establish real-world safety, move a car,
  or integrate with live gameplay (6-7). `REPORT.md` repeats the contract.
- Grep across the export finds no callers outside the lab tools
  (`recovery_anchor_planner_checks.gd`, `validate_recovery_anchor_planner.gd`),
  so no live recovery is wired or claimed; the three logs are lab runs of
  the checks only.

## Minor observations (not defects)

- Extra candidate keys (e.g. a `metadata` key, `checks.gd:428`) are dropped
  from the canonical result; only the six keys are copied at
  `planner.gd:280-287`. This matches the REPORT contract.
- Tie-breaking and cap comparison use exact float equality/order
  (`planner.gd:215, 222-225`); "equal" means bit-equal floats. Deterministic
  and consistent with the declared policy, but fractional float distances
  that merely round together are not treated as ties.
- An INVALID result for a bad committed distance reports
  `limit_total_distance_m = 0.0` (`planner.gd:157`) since no valid limit
  exists; the diagnostic names the rejected field.

## Evidence consistency

All three logs carry the Godot 4.7.2 banner and the same 7-case summary
schema (`roadstorm.recovery_anchor_planner_lab.summary.v1`). The two red
logs fail exactly the checks the current code addresses (integer guard:
4 failures; occupied filtering: 3 failures), and `precision-green-fixed.log`
reports 7/7 cases, 378 checks, 0 failures. Check totals differ between
`negative-occupied.log` (373) and the precision logs (378), consistent with
the lab check-set evolving between runs; this does not affect the findings.
I did not re-execute the lab, per the review constraints.
