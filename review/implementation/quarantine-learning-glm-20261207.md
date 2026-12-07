# Independent review: quarantine-learning fix.diff (vs 0d73387, applied at work/agents/ql-verify/src/)

## Verification performed

- `dde90a0` diff: bridge gains delayed-snapshot neighbour features, exact 0.2/0.6 s
  executed-steer history, `participant_finished` termination — matches the cited
  corpus-breaking change. `e15763a` (intent seam) and `e9729b2` (starter recipe
  recalibration, all three `content/cars/starter/*.json` content_hash values changed)
  confirmed as deliberate observation/fixture changes.
- `tools/learning_holdout_lab/` is byte-identical between `fa380d3` and `0d73387`
  (`git diff` empty), so "the gates were not changed" is literally true.
- Logs agree with every quoted number: demo `121564/100` all in
  `first_scenario_replay` (demo-0d73387.log); fixed lab `CHECKS_TOTAL=1265
  CHECKS_FAILED=1` (holdout-src-run1.log); unmodified lab `97/33` with 11 script
  errors (holdout-base-0d73387.log); guard-only `75/23` (holdout-guard-only.log);
  `fa380d3` baseline `1279/0` (holdout-fa380d3.log); `fixed_left` probe 131
  recoveries at `fa380d3` vs 0 at `e9729b2` (fixed_left_probe-*.log).
- The one remaining failure in the fixed lab is exactly `committed_manifest_contract`:
  "committed manifest loads: car_recipe SHA-256 mismatch: content/cars/starter/sparrow.json"
  (holdout-src-run1.log line 3) — the strict committed-manifest load, working as intended.

## Question-by-question

1. **Root cause.** Correct. Both labs fail from stale committed data pinned against
   pre-`e9729b2` fixture identity; the committed manifest's `car_recipes` pins
   (m4b_holdout_v2.json:48-63) no longer match the recalibrated recipes. The cascade
   account (synthetic manifest copied from the committed one, placement emptied,
   false-pass controls indexing an empty matrix) explains all 33 failures plus the 11
   out-of-bounds errors, and the guard-only run (75/23, no script error) reproduces it.
2. **Weakened checks?** No check or negative control was removed. The synthetic
   manifest re-pins to current files by design; fixture drift still fails loudly via
   the strict committed-manifest load (`committed_manifest_contract`) and via
   `strict_loader_refusals`' `fixture_digest` corruption control, which still runs.
   The synthetic document is lab-private and never used as a preregistered identity.
3. **Can the new guard hide a real failure?** No. The guard in
   `_run_validator_case` (validate_holdout_lab.gd:340-344 in the verify tree) only
   short-circuits the false-pass controls when synthetic scenarios are absent, and it
   *adds* a failing check in that case. When scenarios load, all 23 control checks run.
4. **labs.list rows.** Accurate: the new comments match the verified causes. The
   900 s timeout is justified — the fixed lab now genuinely runs 162 constant-policy
   rows (~202 s locally per the run summary; hosted slowdown up to ~2.6x puts the
   old 600 s limit at risk), and the row is expected to FAIL (exit 1) until the
   coordinator re-pins, which the comment states.
5. **Constant-policy observation.** Honest and correctly scoped: recorded, not
   asserted, with `plan_13_5_expectation_met:false`. The 131-to-0 recovery drop
   across the recipe boundary is real (probe logs), so the widened six-policy
   non-discrimination is a consequence of the calibration change, not of the fix.
   Implication for M4B validity — that the finish/recovery gates no longer separate
   constant policies from a learned one — is flagged for the coordinator, which is
   the right authority; it does not invalidate the lab's own checks.

## Findings

- No important findings. The root-cause analysis is right, the guard cannot mask a
  real failure, no check or negative control was removed or weakened, and the
  labs.list rows and timeout change are accurate and justified.
- Minor: the 900 s timeout is generous headroom (210 s local, worst hosted estimate
  ~546 s) rather than a measured necessity; harmless, and the comment explains the
  full 162-row reason.
- Minor: evidence cites runtimes ("19 s", "20 s") that vary run to run; the quoted
  check counts are the stable, verified quantities.

## Verdict

Root causes confirmed against the cited commits and logs; the fix removes no check
or negative control, keeps both labs correctly quarantined, and leaves exactly the
intended single committed-manifest failure. No important findings remain; the change
is sound and ready for a coordinator re-pin decision.
