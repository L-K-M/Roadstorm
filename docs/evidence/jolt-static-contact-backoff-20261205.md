# Static-contact endpoint backoff

Base: `52b711e`. On the pinned macOS Jolt race, some clear-start translations
returned a cast fraction whose endpoint still overlapped static geometry. The
backend refused those plans and recovered the affected car. One such event in
the 1,500-tick script occurred at race tick 1409 for `slidewinder.ai1`.

When translation retains exactly the starting basis, the candidate can back
off the final segment only if the racer has one enabled, untransformed shape
identical to the queried hull; earlier segment endpoints and the backed-off
endpoint are clear; a full nonmutating body sweep finds no obstruction; the
original endpoint overlaps exactly one collider shape; and a separate
`test_move` identifies an opposing wall witness on that collider and shape.
Insufficient space to retreat, changed orientation, an ambiguous witness or
any failed check retains the prior refusal and recovery. The search is bounded
and the body mask is restored after each witness or sweep.

An earlier, broader experiment avoided the first recovery but left the human
car stationary against the barrier for several seconds. It was rejected. The
retained control deliberately keeps the original recovery when less than
0.25 mm of retreat is available; in its 520-tick scripted scenario the human
then travels 13.27 m over the following 128 ticks. This is not a general wall-brush
handling acceptance.

The 27-check real-Jolt fixture covers normal clipping, full-body sweeps,
near-zero clearance, overlapping starts, body/query-hull mismatch, offset and
multiple shapes, missing or wrong witnesses, unchanged refusal state, and
mask/pose preservation. Its non-monotonic overlap oracle is synthetic; a real
Jolt wall supplies the sweep obstruction, and disabling the full-sweep guard
proves the negative control. It does not reproduce a historical non-monotonic
geometry interval. The 1,500-tick lab has a load-bearing check for the
`slidewinder.ai1` event, including the collider/shape witness and a clear
committed endpoint. The base failed the added no-recovery check; the candidate
passed 101 checks, preserved the baseline human distance of 337.55 m, and
reported three total invalid-world recoveries, including one deliberate
injection. Two spontaneous near-zero or unwitnessed cases remain open.

The fallback does not establish continuous rotational collision or a fixed
post-commit clearance. The commit path permits up to 1 mm prediction error;
the quarter-millimetre retreat is only a planning margin. Results are from the
pinned local Godot 4.7.2 on macOS ARM64, not cross-platform or release proof.

A StepFun Step 5 review found the non-monotonic path and attribution risks.
The implementation added full-body sweeps and single-shape matching, and the
reviewer's scoped rechecks found no remaining material defect after the
body/hull guard and additional tests. The separate Mistral and Z.ai reviews
timed out; the second independent candidate review is waived under the user's
explicit instruction, not counted as passed. Private logs and negative
controls are in ignored `work/agents/resume-static-contact/`.

The private diagnostic snapshot with this exact world-physics file also passed
410 heading, 445 coordinated-motion, 56,275 car-resolver, 132 impact-feed,
65 flat/67 banked open-track, 44 recovery-rollback and 19 recovery-hold checks.
The diagnostic snapshot adds logging to the backend and probe; those logging
changes are not part of the candidate. A fresh source archive with the candidate
passed strict-warning import and seven discovered engine checks with both
failure-exit controls. The archive's retained fixture passed 27 checks, and its
opt-in runtime witness passed 101 checks. The full tooling self-test was not
rerun. The runtime witness is opt-in because its contact tick is tied to the
scripted local environment, not a cross-platform determinism claim.

Four sequential 1,500-tick runs in baseline/candidate/candidate/baseline
order each passed 98 standard checks. Their p99 values were 6.206, 5.674,
6.407 and 5.679 ms on a shared host; the candidate recorded three invalid-world
recoveries versus the baseline's four, while human distance was identical.
The small, noisy sample shows no clear timing cost, but all values exceed the
4 ms target and are not release performance acceptance.
