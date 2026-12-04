Reviewer route: Mistral Vibe `zai-glm-5-3-flash`.

# Scoped recheck of the coordinator correction (witness patch 132e91a)

Date: 2026-12-04. Scope: exact-source comparison of the corrected witness
integration against the original reviewed patch and HEAD, failure-before/fix
evidence, named status uses and telemetry serialization. Read-only recheck:
no shared files, git state or HOME modified; no agents started.

## Conclusion

The correction is exactly as described and nothing else deviates. The shared
checkout's witness sources equal the corrected, tested integration snapshot
byte-for-byte, and that snapshot equals `b452836` + reviewed patch `132e91a`
with exactly two deliberate edits: the removed unused enum member and the new
rollback assertion. The prior recheck's claim that the resolver was unchanged
relative to HEAD was wrong; the current state is correct — the resolver does
carry the reviewed patch.

## Patch identity

- Reviewed patch:
  `work/agents/release-resume-contact-witness/ordered-response-witness-capture-optimization.patch`
- SHA-256 recomputed: `132e91a4698e2d99516a896d5d4eadc46310e7fbd23448eed55b8dc91445f3a1`
  (matches both review records; `wc -l` = 1092).
- Touches 8 files: `src/simulation/car_car_resolver.gd`,
  `src/race/race_motion_tick.gd`, and 6 files under
  `tools/contact_witness_lab/`.

## Exact-source comparison (method and results)

Method: no git state was written. HEAD file contents were extracted with
`git show` into a temp dir; the patch was applied there with
`git apply --include`; the pre-correction state was reconstructed from the
`release-resume-contact-witness/snapshot` tree by reverse-applying the patch
(`git apply -R --check` clean), then re-applying it (byte-identical
round-trip for all 8 files). The snapshot is therefore exactly the reviewed
patch applied to its base.

1. `src/simulation/car_car_resolver.gd` — `HEAD` + patch is byte-identical to
   the shared checkout. The resolver contains the reviewed witness capture
   code and no correction touched it.
2. `src/race/race_motion_tick.gd` — `HEAD` + patch differs from the shared
   checkout by exactly one line: the patch's `\tREFUSED_RESPONSE_WITNESS,`
   (inserted before `FAILED_COMMIT`) is absent in the shared checkout. No
   other difference.
3. `tools/contact_witness_lab/response_operation_probe.gd` — reviewed-patch
   state plus exactly one added line at 267 in `commit_rollback`:
   `check(int(RaceMotionTick.Status.FAILED_COMMIT) == 6, "failed commit telemetry status remains 6")`.
   No other difference.
4. The other 5 lab files — byte-identical to the reviewed-patch state
   (snapshot round-trip MATCH for all).
5. All 8 patch-touched files in the shared checkout byte-match
   `work/agents/release-resume-witness-integration/source` (the corrected,
   lab-tested integration source at `b452836`).
6. Broader sweep: `diff -rq` of the whole `src/` tree against the integration
   source shows no content differences; the only extra files there are 118
   Godot-generated `.uid` sidecars from its import runs.

## Enum values and telemetry serialization

- Shared `src/race/race_motion_tick.gd` `Status` enum:
  `COMMITTED=0, REFUSED_INVALID_INPUT=1, REFUSED_STATIC_PLAN=2,
  REFUSED_RESOLVER=3, REFUSED_PROBE=4, REFUSED_FINAL_PLAN=5,
  FAILED_COMMIT=6`. `REFUSED_RESPONSE_WITNESS` is absent.
- The Jolt backend serializes the raw enum integer into telemetry:
  `src/race/race_jolt_backend.gd:486` (`_commit_record`) writes
  `"status": last_result.status` into `_append_telemetry`. Inserting an enum
  member before `FAILED_COMMIT` would therefore have changed recorded
  telemetry from 6 to 7, which is what the coordinator found.
- `REFUSED_RESPONSE_WITNESS` has zero references anywhere in `src/`, `tools/`,
  `tests/`, `fixtures/` or `docs/` (outside `work/`).
- All other MotionTick status uses in `src/` and `tools/` are named members
  (`Status.COMMITTED`, `Status.FAILED_COMMIT`,
  `Status.REFUSED_STATIC_PLAN/FINAL_PLAN/PROBE`); the only numeric use is the
  new probe assertion. `_invalid_world_refusal()` in the Jolt backend
  compares named members, so refusal classification is unaffected.
- `src/race/race_world_physics.gd` has its own separate `Status` enum where
  `FAILED_COMMIT` is 7; the patch never touched it and it is unchanged.
- Historical evidence (`docs/evidence/jolt-heading-reuse-20261204.md`, via the
  ci scratch copy) already pins status 6 = `FAILED_COMMIT` in recorded
  telemetry; the correction preserves that.

## Failure-before / fix-after evidence

`work/agents/release-resume-witness-integration/status-negative.log`
(uncorrected enum): the new assertion fails —
`RACE_MOTION_TICK_FAIL [commit_rollback] failed commit telemetry status remains 6`;
summary `"cases":8,"checks":273,"failed":1,"pass":false` with observation
`commit_rollback: {"rolled_back":true,"status":7,"witnesses":0}` — direct
proof the unused member shifted the serialized value to 7.

`status-fixed.log` (corrected source): same 8 cases and 273 checks,
`"failed":0,"pass":true`, observation `commit_rollback: {"rolled_back":true,
"status":6,"witnesses":0}`. All witness digests, legacy digests and other case
observations are identical between the two runs; only the status value
changed. This matches the evidence doc's "8 cases and 273 checks, with the
original status value 6".

## Adjacent observations (no action taken)

- `docs/STATUS.md` in the shared checkout differs from the integration source:
  it adds the "2026-12-04 ordered response witnesses" section and rewords the
  impact-feed runner-review sentence. Docs-only coordinator update, not part
  of the reviewed patch; noted for awareness.
- The combined impact/motion/heading and race-trace lab reruns on the
  corrected source are attested in
  `docs/evidence/ordered-response-witness-20261204.md` but were not rerun in
  this recheck; this recheck covers source identity, enum/telemetry values and
  the focused-lab logs only.
