# Follow-up checkpoint decision: `54e31e2`

Date: 2026-12-03

Original candidate: `54e31e269fed22f7c490eedf2c3c03fa390e2cfb`
Corrected candidate: `cf550b5b18d261f0820179495a668621bfce77c2`
Base: `9b91df413332556f558e31564b31e1b3b0d060c5`

## Independent reviews

- Seaglass Alpha, route `opencode/seaglass-alpha-free`, job
  `5a389f5a-715a-4941-8f36-2b4c87b4eeda`: **changes required** on `54e31e2`.
  Report: `review/implementation/followup-54e31e2-seaglass-5a389f5a.md`.
- Mistral Large 4 through Vibe, job
  `d20f741f-3292-44ec-94d2-a21884783de4`: **changes required** on `54e31e2`.
  Report: `review/implementation/followup-54e31e2-mistral-d20f741f.md`.

Both reviewers independently reproduced the focused product labs. Their shared
blocking finding was inaccurate music `technical` hashes in the asset registry
and evidence. Seaglass also identified stale engine-registry prose, a stale
seven-entry registry result, and the replay runner's empty-archive behavior
when invoked from a nested ignored export.

## Fixes

- `7708a53` resolves the Git top-level before archiving, normalizes relative
  stage roots, writes and extracts a private archive, and refuses an empty
  stage. The replay lab passes from a nested export: 9/9 cases, 38 checks,
  failure probe rc 3.
- `4cbd6dd` removes the non-emitted music self-hash, records the actual nested
  content hash, corrects evidence prose and the 8-entry/34-path result, and
  extends the candidate checker to reject music source/content hash mismatches.
  Three in-memory mutations were detected.

## Scoped rechecks

- Seaglass Alpha, job `bb6c74a9-f13c-461d-be63-804bd4d92903`: **pass** on
  `cf550b5`. Report:
  `review/implementation/followup-54e31e2-seaglass-recheck-bb6c74a9.md`.
- Mistral Large 4, job `55de2e2f-f8b0-4080-9f95-e5ce2c212470`: **pass** on
  `cf550b5`. Report:
  `review/implementation/followup-54e31e2-mistral-recheck-55de2e2f.md`.

Both rechecks used independent immutable exports. The replay runner still
records the repository HEAD used for its archive; reviewers proved the staged
replay files matched `cf550b5` while the shared HEAD advanced. A standalone
non-Git export remains outside the runner's documented scope.

## Disposition

The checkpoint is closed. Optional cosmetic findings, including historical
review whitespace, unused refusal naming and showcase bounding-box diagonals,
are deferred. Listening, visual approval, native Windows execution, physical
controllers, release-rights clearance and package-level `release_inclusion`
enforcement remain open and are not waived.

The later `293d510` CI run passed all jobs. Earlier Linux runs for `cf550b5`
and `dde90a0` crashed inside pinned Godot during font reimport with signal 11
and `malloc(): unaligned tcache chunk detected`; the same source passed local
strict import and the later Linux CI run. Those earlier crashes remain recorded
as transient engine/runner failures, not as passes.
