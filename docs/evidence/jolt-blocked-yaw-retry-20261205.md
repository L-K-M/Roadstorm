# Bounded retry for blocked race-car yaw

Base `7a6fc5a`. In a 1,500-tick eight-car scripted Riviera race, one
intentionally displaced human and six other events used invalid-world recovery.
Diagnostic reruns showed three refusals where the starting hull and its
translated endpoint were clear in the starting orientation but the proposed
endpoint orientation overlapped static geometry. Three other refusals involved
translation or resolver-probe overlaps; they are not addressed by this slice.

For an initial static plan rejected specifically for endpoint overlap, the
Jolt backend now tries that car once at its starting heading. It recomputes its
motor proposal with neutral steering, retaining the sampled throttle, brake,
handbrake, and original drift state and support witness. It recomputes the
world-space velocity and displacement and reruns the complete coordinated
motion and collision checks. An unsuccessful retry still uses the existing
safe-anchor recovery. The loop permits at most one yaw retry per car and keeps
the previous limit of eight actual invalid-world recovery attempts. This does
not provide continuous rotation collision detection or change the collision
solver's fail-closed checks.

A deterministic first-500-tick real-Jolt test failed on the base because
`comet.ai1` was recovered during the reproduced wall contact. The candidate's
optional private lab observer witnessed the retry; the expanded test compared
its motor proposal with a neutral-steering oracle, checked the committed
heading and body/safe-pose agreement, verified no recovery on the retry tick,
and independently rechecked static clearance. Deliberately retaining the
rejected steering velocity failed the velocity assertion five times without
script errors. The intentionally displaced human was specifically checked to
recover on the injection tick.

The candidate passed the full 1,500-tick race with 98 checks, the 410-check
heading lab, 445-check coordinated motion lab, and 132-check impact feed lab.
Its 120-tick closed-course trace matched the previous trace byte for byte
(SHA-256 `9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`).
A fresh source archive passed strict-warning import and the seven discovered
engine checks, including failure-exit proofs. The full tooling self-test was
not rerun for this candidate. Local logs and the negative-control source are in
ignored `work/agents/resume-yaw-contact/`.

The tested race observed four invalid-world recoveries, including the injected
one. Its trajectory differs from the base, so that count is not evidence of a
general reduction. The observer-enabled sample's 5.718 ms p99 exceeds the
4 ms target and is not a performance acceptance measurement. Several
translation and resolver-probe refusal modes remain open. Retry exhaustion and
simultaneous multi-car failures have not been directly exercised. Existing
backend recovery mutations are not rolled back if a later operation refuses;
this inherited multi-car failure-path gap remains open and is not fixed here.

StepFun Step 5 independently reviewed the initial candidate and three scoped
revisions; the original heading/velocity inconsistency and witness weaknesses
were corrected. Its final review found no new production defect and recorded
remaining failure-path coverage gaps. [Initial review](../../review/implementation/yaw-retry-step-initial-20261205.md),
[second](../../review/implementation/yaw-retry-step-recheck-2-20261205.md),
[third](../../review/implementation/yaw-retry-step-recheck-3-20261205.md), and
[final](../../review/implementation/yaw-retry-step-recheck-4-20261205.md).
A Mistral route and an alternate Z.ai coding-plan route timed out, and a Vibe
GLM attempt returned no verdict. Under the user's explicit instruction, the
second independent review is waived, not counted as passed.

A separate two-car fault injection reproduced the inherited rollback defect:
when the second recovery was made to fail, the tick was refused while the
first car's body, safe anchor, route state and recovery count had changed.
The diagnostic is under ignored `work/agents/resume-recovery-rollback/`; its
repair remains open.
