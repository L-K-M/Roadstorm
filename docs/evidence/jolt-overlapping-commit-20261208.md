# Recovery after a Jolt commit from a static overlap

The `b00afd0` grazing fix changes the path history of the scripted Emerald
Rally run. `34f72db` completed 1,500 ticks. On `b00afd0`, Sparrow AI 1 starts
a segment at `(140.7169, 0.73613, -679.2232)` overlapping a barrier on tick
1407. The actual and planned starts match. `cast_motion` returns `[1, 1]`
while the body motion test and commit both travel zero. The measured
0.162222 m discrepancy exceeds the unchanged 0.001 m limit.

The world commit classifies the first over-limit segment when the engine
reports a collision and the actual start hull overlaps static geometry.
The motion coordinator restores every car before passing that typed
refusal to the existing per-car safe-anchor retry. Other commit refusals
keep their existing status. The retry retains its count limit and
recovery checks.

## Verification

- The inside-start lab fails the new status assertion on `b00afd0` and
  passes 14 checks after the repair. It checks the refusal, scene pose
  rollback and restored collision mask.
- The response-operation lab passes 273 checks and retains the stale-pose
  `FAILED_COMMIT` status of 6. The two-backend recovery test passes 21.
- The Riviera grazing lab passes all 31 checks with zero recoveries in its
  521 ticks. The profiled Emerald run completes 1,500 ticks and records
  one new typed recovery and two other invalid-world recoveries.
- On `e67f29f` plus the repair, six 1,500-tick course runs complete. Five
  trace hashes match `b00afd0`. The Emerald hash changes after the recovery.
  Whole-tick p99 ranges from 4.894 to 12.222 ms on the shared development
  Mac. Release-budget verification remains open.

The focused StepFun and Mistral Large 4 reviews passed. StepFun suggested
additional synthetic cases for a non-overlapping discrepancy and for a
later segment that overlaps after an earlier mismatch. The existing
stale-pose negative and the first-discrepancy guard were accepted for this
change. Raw diagnostics and run summaries are in
`work/agents/jolt-emerald-discrepancy/`.
