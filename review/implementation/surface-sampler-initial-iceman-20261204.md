# Independent review: cosmetic static surface sampler (candidate runner-fix patch)

## Review metadata
- Reviewer: opencode (model opencode/iceman-free) in this workspace session
- Date: 2026-12-04 (local)
- Reviewed inputs (exact paths):
  - Base reference: commit `bd308798ae4d80c537dba2e40e259eddbebb2e54` (as stated in worker reports)
  - Prepatched source snapshot (review baseline copy): `work/agents/resume-surface-review-iceman/source` (contains added sampler/runner/test files per patch)
  - Candidate patch (under review): `work/agents/resume-debris-sampler-runner-fix/patches/cosmetic-surface-sampler-runner-fix.patch` (SHA-256 `2319bd38d7902691dd7665900cd81b56e2212f5ebb039d558678a3f03d38a7b0`)
  - Worker reports: `work/agents/resume-debris-sampler-clean/REPORT.md`, `work/agents/resume-debris-sampler-runner-fix/REPORT.md`
  - Design/docs consulted: `work/agents/resume-surface-review-iceman/source/docs/TECHNICAL_DESIGN.md`, `source/docs/GAME_DESIGN.md` (searched for “cosmetic_surface_sampler/debris/surface sampler”; relevant notes: visual debris/pool/caps/behavior in GAME_DESIGN; no direct “CosmeticSurfaceSampler” section in TECHNICAL_DESIGN excerpt inspected)
- Patch integrity (verified by me): `python3 hashlib.sha256` of the patch file equals `2319bd38d790...` (matches reported). I did **not** run `git apply`/patch mutations in shared source and did **not** start agents.

## What I verified myself (commands/logs)
- Ran runner safety suite (fake Godot, nonzero):
  `sh tools/cosmetic_surface_sampler_lab/test_runner_evidence_safety.sh --runner .../run_cosmetic_surface_sampler_lab.sh --project .../source --scratch-parent .../runs/scratch_safety` → `RUNNER_SAFETY_SUMMARY checks=16 failures=0 pass=true` (see stdout above). All checks passed: regular sentinel preserved, symlink leaf/target preserved, symlink parent refused, reported evidence path emitted, repeated runs produce distinct dirs and first dir unchanged.
- Ran real lab (isolated copy under review dir):
  `sh tools/cosmetic_surface_sampler_lab/run_cosmetic_surface_sampler_lab.sh --project .../source --evidence-dir .../runs/evidence_1 --timeout 120` → printed evidence dir `.../runs/evidence_1/cosmetic-surface-evidence.pKsEKV`, ended `[cosmetic-surface] PASS engine=4.7.2.stable.official.ed1daf0bf evidence=...`. `runner-summary.txt` shows: `normal_validator=PASS, validator_failure_control=PASS, engine_error_log_control=PASS, normal_error_lines=0, normal_warning_lines=0`. `validator.log` shows `COSMETIC_SURFACE_SUMMARY ... "pass":true, "checks":134, "checks_failed":0, "engine":"4.7.2-stable (official) ed1daf0bf001b61586d9930840f2f1394092c079", "backend":"Jolt Physics", "physics_ticks_per_second":60, "query_count":1, "ray_only":true, race/controller/release/perf/cross-platform claims false in summary as expected`.
- Grepped validator/related logs for `ERROR|WARNING`: none found in `validator.log` (and runner controls report clean). (I did not paste full log dumps here except key lines; evidence files remain in the listed paths.)

## Concrete findings (ordered by severity)

### Major
1. **“Static layer 1 and racer exclusion” is enforced only by a hard-coded mask==1 contract, not by layer semantics validation in code/tests beyond that value.**
   - `JoltCosmeticSurfaceSampler.configure()` rejects any `collision_mask != STATIC_WORLD_MASK` (1) and requires `require_physics_frame == true`. The query sets `collision_mask = _collision_mask`, `collide_with_areas=false`, `collide_with_bodies=true`, `hit_from_inside=false` (`src/presentation/jolt_cosmetic_surface_sampler.gd:75-81`).
   - The base/docs context in repo states “StaticBody3D … layer 1” in places (e.g. TECHNICAL_DESIGN mentions surfaces/collision ownership patterns), but this sampler does **not** verify layer assignments or exclude racers by layer IDs beyond the mask rule; it assumes “static world” is whatever is on mask 1. If racers/other dynamic bodies are placed on layer 1 and included in mask 1 in practice, they could be hit (the code does not filter by node type/name except via the physics query results it receives). The test builds only StaticBody3D/Aree in the test world and checks collider IDs/transforms/areas ignored behavior, but does **not** construct a dynamic/racer-like body on layer 1 to prove exclusion.
   - **Practical consequence:** contract is “mask must be 1” (refused otherwise), which is a strong guard, but “racer exclusion” is an operational assumption tied to project layer policy, not enforced by sampler logic. This is a documentation/assumption gap risk if future scenes put racers on layer 1.
   - **Suggested correction:** document explicitly in code/comments and REPORT that safety depends on project layer/mask policy (racers not on layer 1 / not included when mask==1); add an optional explicit note/test plan for integration (or a follow-up test that a DynamicBody/CharacterBody on layer 1 is hit only if mask allows — clarifying intent). Affected: sampler design docs/usage, M5 cosmetic integration.

2. **“Refusal of unsupported walls/ceilings” is implemented as normal.y thresholding with `normal.y <= 0.0 || normal.y < min_support_normal_y` ⇒ `unsupported_normal` (no hit), which is reasonable for “upward support”, but the semantics are narrower than “walls/ceilings” in all cases and can be surprising on steep-but-upward slopes depending on threshold.**
   - Code (`jolt_cosmetic_surface_sampler.gd:104-106`): any hit with normalized normal having `y <= 0` is rejected as unsupported; also requires `y >= _min_support_normal_y` (default 0.35). Tests cover vertical wall and ceiling underside (rejected) and a 30° bank gives expected normal (accepted) — matches intended “support-like upward faces”. This is coherent with “static support” intent for debris/sparks on road-like surfaces.
   - **Consequence:** steep ramps with `0 < y < 0.35` are treated as unsupported (refused/no valid support) by default; that may be intentional, but it is a policy choice that should be called out clearly in integration guidance (not a code bug). Also “walls” are rejected only when their hit normal points into a non-support direction relative to this rule — correct for the stated goal, but the reason string is `unsupported_normal` (generic). No defect found, but note the policy boundary.

3. **Runner/file clobber/symlink/output/cleanup safety (candidate fix): behavior matches reported intent and my safety test.**
   - `run_cosmetic_surface_sampler_lab.sh`: sets `set -u; set -C` (noclobber). Refuses if `EVIDENCE_PARENT` is a symlink; requires it to be a real dir after `mkdir -p`. Creates a unique child via `mktemp -d "$EVIDENCE_PARENT/cosmetic-surface-evidence.XXXXXX"`, verifies child is real dir and not symlink, prints `[cosmetic-surface] evidence=...`, refuses to overwrite existing log paths (`[ ! -e && ! -L ]` then `: >"$log"`). Uses a private staged project under `mktemp -d "$STAGE_DIR/..."` and traps cleanup of stage only (`trap 'rm -rf "$stage"' EXIT HUP INT TERM`) — evidence dir is **not** removed (correct, preserved). Private env vars set for Godot runs (TMPDIR/XDG_* under stage).
   - `test_runner_evidence_safety.sh` validates: regular sentinel not truncated, symlink target not truncated (and leaf preserved), symlink parent refused with target untouched, reported output location, two repeated runs give distinct dirs and first unchanged. My run confirms all 16 pass.
   - **Minor note:** `set -C` applies to the shell’s redirect clobber protection in general; the script also does explicit existence checks — defense-in-depth is fine. No evidence clobber/symlink traversal weakness observed in this design.

4. **`sh`/executable mode when extracting patch: handled operationally, but the patch records scripts as mode 755 in diff metadata in the combined patch view shown; source files in the reviewed snapshot are not executable on disk in my listing (`-rw-------`).**
   - I had to `chmod +x` the two `.sh` files in the review snapshot before running them (see commands). The runner report states “patch records the runner as executable … mode restored to match source archive before verification” in one place and later “Both scripts have mode 0700; the combined patch records them as executable 100755”. This is a process/note consistency point: **if someone applies the raw patch as-is on some systems, executable bit may be set per patch metadata; reviewers should verify mode after extraction**. I did not modify shared source, only adjusted permissions locally in the review copy to execute tests (allowed for verification). This is a minor operational caution, not a logic bug in the sampler.


### Minor
5. **Config validation is strict and appears atomic.** `_dictionary_error()` enforces exact key set and types/ranges; on refusal, `configure()` returns before assigning fields, so prior valid config remains (matches reported “failed reconfiguration preserves…” intent). Code path is consistent.
6. **Budget/frame accounting:** resets when `physics_frame != _query_frame`; budget checked after frame rollover and before incrementing. Pre-query validation (finite/length/space state checks) occurs before the budget increment in the shown flow — consistent with “budget refusals and malformed inputs perform no ray query.” Matches report.
7. **“Racer exclusion” not proven by a test with a dynamic/racer body on layer 1.** Tests prove areas ignored and layer-2 ignored vs layer-1 static hit, but no test places a `RigidBody3D`/`CharacterBody3D` on collision layer 1 to assert it is (or is not) hit under mask 1. Because mask is forced to 1, this is primarily a policy/dependency note: integration must ensure racers are not on layer 1 (or mask policy is adjusted), not a demonstrated sampler behavior.
8. **Result identity:** `Result.to_dict()` returns the documented fields (ok/hit/refused/reason/position/normal/collider_id/segment_length_m/query_performed/physics_frame). `make_hit/make_no_hit/make_refusal` set fields as described. No issues found.
9. **Runner executable mode note:** in the reviewed snapshot the `.sh` files were not executable by default on disk (`rw-------`) and I had to `chmod +x` locally to run them; patch metadata/worker notes mention executable bit — verify executable bit after applying patch in a fresh checkout.

### Claims checked against evidence (from my runs)
- 16/16 runner safety checks passed (fake Godot). Covers regular/symlink parent/symlink target cases and repeated distinct outputs, first output unchanged.
- Real lab run produced evidence under the requested parent with a unique child dir; `runner-summary.txt` reports all PASS and zero error/warning lines for normal/controls.
- Validator summary: 12 cases, 134 checks, 0 failures, pass true (from `validator.log`). I did not independently re-run the full validator script again except via the provided runner; the runner executed it and reported pass.
- I did **not** run `tools/ci/ci.sh --filter cosmetic_surface_sampler` myself in this review (not requested as a required action here except to review claims). Worker reports claim focused CI passed; I did not reproduce that CI command.

## Verdict
- **Verdict:** implementable after specific revisions (concrete findings above). Confidence: **medium-high** for the bounded sampler + runner safety changes as written; lower confidence for safe real-world integration until layer/mask policy and racer-exclusion expectations are explicitly documented/tested and executable-bit/patch-apply guidance is clear.
- **Key limits of this review:** I reviewed the snapshot under `work/agents/resume-surface-review-iceman/source` plus the candidate patch and worker reports; I ran the runner safety suite and one full lab run locally (evidence recorded above). I did not run the focused `tools/ci/ci.sh` command, did not apply the patch to a fresh `bd30879` tree here, and did not perform race/controller/performance/release validation (out of scope per instructions).

## Recommended next actions (concrete)
- Add a short note in sampler docs/comments (and/or REPORT) stating: collision mask is fixed to layer/mask policy expecting static support on layer 1 and **racers must not be on layer 1** (or document the chosen policy). Consider adding a follow-up test that a dynamic body on layer 1 is returned if it satisfies mask (to make behavior explicit) or explicitly assert it is excluded by policy.
- Clarify `min_support_normal_y` default/policy as “upward support only; steep slopes below threshold treated as unsupported” in integration notes.
- After applying patch, verify file modes for the two `.sh` files (and document expected mode) to avoid “not executable” surprises.

## Artifacts produced by me (this review)
- This file: `work/agents/resume-surface-review-iceman/REVIEW.md`
- Local verification runs (kept under this directory, not shared source): `work/agents/resume-surface-review-iceman/runs/scratch_safety/...`, `work/agents/resume-surface-review-iceman/runs/evidence_1/...`

## Notes on requested checklist items (mapped)
- Physics-frame safety: enforced (`Engine.is_in_physics_frame()` required; refused as `outside_physics_frame` with no query). Test timing refusal case present; runner/validator run in physics context as designed. Verified by code + reported test behavior + my lab run context.
- Bounded length/query budget: segment length bounds and query-per-frame budget enforced, pre-validation before increment; budget resets by physics frame. Covered in code and tested (per reports and test source).
- Static layer 1 and racer exclusion: mask forced to 1 and query uses that mask; no dynamic/racer-on-layer1 test present (gap note above). Operational dependency on scene layer policy.
- Refusal of unsupported walls/ceilings: normals with `y<=0` or below `min_support_normal_y` yield `unsupported_normal` (no hit). Tests for wall/ceiling/steep cases implied by suite description; code matches.
- Output identity: `Result` fields + `to_dict()` implemented as reviewed.
- Valid default and malformed configs: defaults in constants; strict config validation and atomic refusal on bad config (tested cases listed in test). My review of code matches.
- Banked/overpass/lower road fixtures and signal/refusal handling: test script includes bank, wall, ceiling, overpass lower/upper, layer cases, area cases, invalid settings/segments/budget/mutation checks (per test source). Reports claim 12 cases/134 checks all pass in fresh runs; my lab run shows the same summary pass. I did not manually enumerate each case output beyond summary/log presence, but evidence matches claims.
- Runner: clobber/symlink/output/cleanup/safety test/fresh output/failure gate: covered by my executed safety test (16/16) and by my lab run showing unique evidence dir creation and controls (validator-failure-control nonzero+reported failure, engine-error-control exit 0 with logged error). The `set -C`, symlink checks, mktemp child, and log-existence checks are present in script.
