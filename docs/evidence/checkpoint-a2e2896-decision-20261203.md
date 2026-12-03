# Checkpoint decision: a2e2896

The dual independent checkpoint opened on `f90c7f8` and closed on corrected
candidate `a2e2896e4ad7ed10481b81e6d16dfa408bd1ac41`.

## Reviews

- StepFun 5 Preview returned **changes required** on `f90c7f8`, identifying a
  generated-overlay false PASS and the font runner's checkout-HEAD coupling.
- GLM 5.4 replaced Mistral Large 4 after the latter timed out without a report.
  It independently returned **changes required**, confirming the font-runner
  defect and adding minor documentation/runner-hygiene suggestions.
- Both reviewers returned **pass** on `a2e2896`:
  [`stepfun-recheck-38ca335d`](../../review/implementation/checkpoint-a2e2896-stepfun-recheck-38ca335d.md)
  and
  [`glm-recheck-65fabaae`](../../review/implementation/checkpoint-a2e2896-glm-recheck-65fabaae.md).

The intended base was `96fe4910a1db731d9d905e9c58af60d3c5082b2f`. An early
task prompt supplied an incorrect full SHA; both final reviews used the actual
commit.

## Confirmed fixes

- Generated style overlays now require an explicit style, validate the PPO card
  schema, exact finite one-hot inputs and actor SHA-256 before inference, and
  refuse mismatches without falling back to unconditioned evaluation. The
  runner binds the requested style to the generated overlay. The BC control
  remains explicitly unconditioned. Six focused tests, seven malformed-card
  controls, a positive one-seed 12-case/8,859-check matrix and a failing
  `style:none` matrix reproduce the repair.
- Font verification now preserves the manifest's recorded source SHA as
  provenance instead of substituting mutable checkout HEAD. The full runner
  passes from later commits, U+00B0 is authored and required, and font mutation,
  wrong provenance, missing-glyph and wrong-count controls remain distinctive.
- The audio README now lists all ten cases, and the stale tactical-runner
  comment was corrected.

## Deferred minor

GLM's recheck reproduced a deliberately fabricated file containing only the two
overlay marker constants. The runner's marker grep accepts that file, although
the product policy without markers, missing/wrong markers, stale overlays and
all malformed cards fail closed. This requires deliberate marker fabrication
and is deferred as optional hardening. A future change can require byte equality
with a freshly regenerated overlay. It is not treated as a checkpoint blocker.

Other previously documented minors, including HEAD-bound lab runners, tactical
rows without termination metadata, scenario station variety and redundant
headroom accessors, remain documented and unreviewed by this scoped recheck.

## Scope limits

This closes the reviewed implementation/evidence checkpoint only. It does not
accept M4B, Switch, gameplay, hardware/controller/audio/visual quality, M5, any
other milestone, or release readiness. Save, music, menu and other later commits
are outside the `a2e2896` candidate. Car/audio/font changes were present in that
candidate but outside its narrow scoped recheck; the next checkpoint covers
those areas together with the later M5 work.
