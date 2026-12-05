# Recovery anchor planner review

- Reviewer: opencode, step-5
- Date: 2026-12-05
- Reviewed snapshot: files as present under `work/agents/resume-recovery-planner`; `REPORT.md:3` declares base `d8ca8109088fabb4f804bf235f9d2db4fa3f4257`, but the delivered planner and tests are additions in that ignored snapshot.
- Scope: pure selector, focused tests, `REPORT.md`, `test.log`, and `negative-occupied.log`.
- Verification limits: static inspection only. I did not execute scripts, Godot, tests, lint, or shell runners, and I did not set or override `HOME`. No live integration was reviewed or claimed.

## Verdict

Accept for the stated pure-selector scope, with two minor findings. I found no blocker or major defect in validation, deterministic selection, caps, HOLD behavior, atomic rejection, or public copy isolation.

## Findings

### 1. Minor: accepted integer distances can be rounded before comparison

`src/race/recovery_anchor_planner.gd:159` converts committed distance to `float`, and `src/race/recovery_anchor_planner.gd:281-282` converts candidate distances to `float`. The numeric validator accepts every `TYPE_INT` at `src/race/recovery_anchor_planner.gd:302-306` without an exact-representability bound. Selection then compares those rounded values at `src/race/recovery_anchor_planner.gd:213-229`.

For example, with committed distance `9007199254740992`, a candidate at `9007199254740993` is accepted as at the limit after rounding. Two distinct integer candidate distances above `2^53` can also collapse into a float tie and let id order choose the truly lower candidate. This is outside realistic race scales but violates the stated finite-nonnegative-number contract and exact progress/tie semantics.

Correction: either preserve exact integer ordering or reject integer scalars that are not exactly representable as the internal float. Add boundary tests around `2^53`; current numeric tests at `tools/recovery_anchor_planner_lab/recovery_anchor_planner_checks.gd:332-348` do not cover this.

### 2. Minor: report verification status is stale relative to the supplied logs

`REPORT.md:49` says no Godot test was executed and that executable verification remains pending. However, `test.log:1-11` records a Godot 4.7.2 run with 7 cases and 373 checks passing, and `negative-occupied.log:1-11` records a Godot run with three failures. The report may accurately describe the implementation agent's earlier actions, but as delivered it contradicts the evidence bundle.

Correction: label `REPORT.md:49` as the implementation-time status and add the later log provenance, or update it to describe the supplied runs without implying this review reran them.

## Required-behavior assessment

| Area | Assessment | Evidence |
| --- | --- | --- |
| Validation | Pass | Required fields and exact scalar/vector/bool types are checked at `recovery_anchor_planner.gd:236-287`; nonfinite and negative scalars are rejected at `:302-306`; duplicate exact ids are rejected at `:197-206`. |
| Deterministic ties | Pass | Highest eligible total distance wins, then exact id comparison at `recovery_anchor_planner.gd:219-229`. Four input orders are exercised at `recovery_anchor_planner_checks.gd:231-258`. |
| Progress and missed-gate caps | Pass | Effective limit is committed distance or the smaller supplied cap at `recovery_anchor_planner.gd:159-174`; boundary inclusion and rejection ahead of each limit are implemented at `:213-215` and tested at `recovery_anchor_planner_checks.gd:146-189`. |
| All-blocked HOLD | Pass | Static-blocked and occupied candidates are skipped at `recovery_anchor_planner.gd:216-217`; no eligible candidate returns HOLD without a candidate at `:231-232`. Tests are at `recovery_anchor_planner_checks.gd:124-143`. |
| Invalid-data atomicity | Pass | Validation completes before selection at `recovery_anchor_planner.gd:184-207`; every invalid return uses `Result.invalid` and carries no candidate. Malformed ahead and blocked records are tested at `recovery_anchor_planner_checks.gd:387-407`. |
| Immutability and copy isolation | Pass for the public API | Inputs are read into canonical dictionaries at `recovery_anchor_planner.gd:277-287`; results deep-copy candidate and diagnostic data at `:69-87`, and getters return copies at `:126-136`. Tests cover input order, exported candidate mutation, serialized candidate mutation, later input mutation, and invalid-input immutability at `recovery_anchor_planner_checks.gd:411-449`. |
| Bounded claims | Pass apart from finding 2 | `recovery_anchor_planner.gd:3-8` and `REPORT.md:33` explicitly require caller-provided lap expansion and static/occupancy evidence and disclaim real-world safety, movement, and live gameplay integration. |

## Evidence assessment

- `test.log:3-11` is internally consistent with the seven test cases and reports 373 checks, zero failures.
- `negative-occupied.log:4-11` is consistent with an occupied-filter regression: the all-blocked case selects an occupied candidate, and the mixed case selects `occupied` instead of `safe`. This is a useful negative control for `recovery_anchor_planner.gd:216-217`.
- Neither log records a source hash, command line, or, for the negative run, the exact mutation. I therefore treat both as supplied evidence, not independently authenticated execution of the reviewed snapshot.
