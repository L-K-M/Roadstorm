Coordinator attribution: OpenCode `zai-coding-plan/glm-5.3-flash`, confirmed
from session `ses_dbd1167c7ffegyObcKaZCLdiho` model metadata.

# Independent review: private static surface sampler candidate

Reviewer: resume-surface-review-glm (GLM 5.3 Flash, opencode). Date: 2026-12-04.
Status: preparatory review only. No race, controller, gameplay, release, audio,
rendering-integration, or performance claims are made anywhere in this document.

## Verdict

**Scoped pass** for the candidate patch
`work/agents/resume-debris-sampler-runner-fix/patches/cosmetic-surface-sampler-runner-fix.patch`
(SHA-256 `2319bd38d7902691dd7665900cd81b56e2212f5ebb039d558678a3f03d38a7b0`)
on base `bd308798ae4d80c537dba2e40e259eddbebb2e54`, as a private preparatory
sampler and lab runner. Every claim I list as verified below was reproduced by
my own runs in my own directory. Findings F1 and F2 are follow-up worthy but
not blockers; F3 through F8 are observations.

## Inputs and integrity

- Candidate patch SHA-256: `2319bd38...d38a7b0` (matches task and worker `.sha256` sidecar).
- Frozen original patch (`runner-fix/frozen/original.patch`) SHA-256:
  `59e0756e...3a5ce01`, identical to `resume-debris-sampler-clean/patches/cosmetic-surface-sampler.patch`.
  The combined patch minus the appended safety-test section differs from the
  frozen original only in the runner hunks (verified by byte diff). The five
  non-runner files are byte-identical between both patches; the original work
  was not altered.
- Base archive `eb89f43a...9a2040d05` in both task dirs is byte-identical to
  `git archive bd30879` output from the shared repo.
- Snapshot `work/agents/resume-surface-review-glm/source` equals a fresh base
  extraction with the candidate patch applied (whole-tree `diff -r` clean). It
  contains all seven candidate files at mode 0600.
- The patch adds exactly seven new files (`--- /dev/null`) and modifies no
  existing file. All seven of my applied-tree file SHA-256s match
  `runner-fix/verify/source-sha256.txt` exactly.

## Executable mode on extraction (F2, minor)

The patch headers record the two shell scripts as `new file mode 100755`, but
macOS `patch` ignores git mode headers: my extraction produced both scripts at
0600. I restored mode 700 with chmod before running. Anyone integrating via
POSIX `patch` must chmod deliberately; `git apply` would honor the header. The
safety test invokes the runner through `sh`, so the 16 checks do not depend on
the exec bit. Worker's REPORT documents the same chmod step.

## Independent verification performed

All under `work/agents/resume-surface-review-glm/review/`, private output
paths, inherited HOME, private TMPDIR, no system temp directory, no git
mutations, no subagents, engine `/Applications/Godot.app/Contents/MacOS/Godot`.

1. Fresh base extraction + candidate patch applied (`patch --dry-run` then
   apply): both clean. `sh -n` passes on both scripts. Whole-tree diff against
   the snapshot is empty.
2. Failure-before control: 16-check safety test against the frozen-original
   runner, absolute scratch parent: exit 1, 16 checks, 9 failures, exactly the
   nine check names the worker REPORT lists (regular sentinel truncation,
   symlink-target truncation, both missing output-location reports, symlink
   parent accepted and written into, both fresh-directory checks, distinct-paths
   check). Log: `log-safety-before-abs.txt`.
3. Fix-after control: same test against the candidate runner: exit 0,
   16 checks, 0 failures. Log: `log-safety-after-abs.txt`. A second run with a
   relative scratch parent (which creates dangling symlinks) also passes
   16/0: the fixed runner refuses on the `-L` leaf/parent checks regardless of
   link-target validity. Log: `log-safety-after-rel.txt`.
4. Real Jolt lab, run 1: exit 0; evidence child
   `lab/evidence/cosmetic-surface-evidence.LsrNv4/`. Engine pin
   `4.7.2.stable.official.ed1daf0bf` matched; import log 0 errors 0 warnings;
   validator `12` cases, `134` checks, `0` failures, `pass:true`, backend
   `Jolt Physics`, 60 Hz, and the summary's `sources_sha256` equal my applied
   candidate file hashes (the engine provably executed the candidate bytes);
   validator failure control: 135 checks, 1 failure, `pass:false`, exit
   nonzero, clean engine log; engine-error control: exit 0 with
   `INTENTIONAL_FAILURE_CONTROL` present (proving exit status alone is not
   trusted); normal logs contain 0 error and 0 warning lines.
5. Real Jolt lab, run 2: exit 0; new distinct child
   `cosmetic-surface-evidence.KaP937`; the first child's six files are
   byte-identical before and after the second run (`run1-before.sha256` vs
   `run1-after.sha256`, empty diff); both children are real directories, not
   symlinks.
6. Focused repository CI against my private applied tree:
   `tools/ci/ci.sh --project <tree> --out <my dir> ... test --filter
   cosmetic_surface_sampler`: exit 0, 1 discovered check passed, both exit-code
   proofs passed (rc 3 and rc 1 probes). Only the pre-existing
   `res://tools/tick_probe` import warning appears, unrelated to this change.
   Log: `log-ci-focused.txt`.
7. Shared repo untouched: `git status --short` shows only the pre-existing
   untracked entries seen before my work; all my writes are under ignored
   `/work/`.

## Sampler review (all seven files read line by line)

- Physics-frame safety: `sample_segment` refuses with `outside_physics_frame`
  before any query unless `Engine.is_in_physics_frame()`; `require_physics_frame`
  is forced true (false is refused as `physics_frame_required`), so timing
  cannot be disabled by configuration. Verified live: the timing case refuses
  at `_initialize` with `query_count == 0`, and physics-frame queries succeed
  inside the run.
- Bounded length: endpoints and motion hint must be finite; length must exceed
  `0.0001` m and not exceed the configured limit, itself capped at 8.0 m
  (default 2.0). `non_finite_segment`, `degenerate_segment`,
  `segment_too_long` refusals perform no query (counters unchanged, proven in
  run).
- Query budget: per-physics-frame counter keyed on `Engine.get_physics_frames()`;
  default 24, hard max 64; pre-query validation completes before any counter
  increments; budget refusals perform no query. The lab's one-query budget case
  refuses the second query and resets on the next physics frame.
- Layer 1 and racer exclusion: mask is forced to exactly `1`
  (`collision_mask_must_be_1` otherwise); queries set
  `collide_with_areas = false`, `collide_with_bodies = true`,
  `hit_from_inside = false`. The project race backend uses `STATIC_MASK = 1`,
  `RACER_LAYER = 2` (src/race/race_jolt_backend.gd:24-25) and
  race_motion_tick.gd:328 already validates racers are not on the static mask,
  so racers are invisible to the sampler by construction. The lab proves the
  mechanism on real geometry: the closer layer-2 plate is ignored in favor of
  the layer-1 floor, and areas are ignored both with and without a static
  floor behind them.
- Refusal of unsupported surfaces: hit normal must be finite, length
  `> 1e-4`, is normalized, and must have `y > 0` and meet the configured
  minimum (default 0.35). Walls (y=0), ceiling undersides, and the overpass
  underside return `unsupported_normal` no-hits; the overpass lower query hits
  only the lower floor and does not snap to the deck above. All confirmed on
  real Jolt fixtures.
- Output identity: `collider_id` equals `get_instance_id()` of the struck body
  in every hit fixture; `rid` is captured on the Result. Banked fixture checks
  the expected rotated normal and position within 0.02 m.
- Config handling: exact key set (size, missing, unknown), strict types
  (`is int` / `is float` / `is bool`), finiteness and range validation, all
  before any state assignment, so reconfiguration is atomic. The lab proves a
  failed reconfigure preserves the previous world, mask, and segment limit,
  and a 15-variant malformed battery (wrong mask, float mask, string/INF/0/9 m
  lengths, zero/1.1/NaN normal, 0/65/1.5 budgets, disabled timing) is refused.
  Note strictness consequence: JSON-decoded configs (floats where ints are
  required) would be refused by design.
- State isolation: no nodes, bodies, shapes, areas, or RNG use. Seed-paired
  global RNG equality, body/layer/mask snapshots, node counts, and area
  validity are all unchanged after sampling.
- Known honest limits restated by the code: point-ray only, `motion_hint` is
  validated but unused, and only existing static collision owners are visible.

## Runner review

- Clobber/symlink safety: `set -C`; evidence parent symlink refused before any
  write; parent must be a real directory after optional creation; unique child
  allocated with `mktemp -d`; child re-verified real and non-symlink; output
  path printed before engine work and recorded in `runner-summary.txt`; each
  fixed log name checked for existing file or symlink before creation inside
  the fresh child. The safety test proves sentinel files, symlink leaves, and
  symlink targets are untouched, and the failure-before control demonstrates
  the original runner truncated them.
- Cleanup: stage copy is a fresh `mktemp -d` removed by an EXIT/HUP/INT/TERM
  trap; evidence children are intentionally retained for forensics; repeated
  calls never reuse a child (proven twice with hash comparison).
- Gates: pinned version equality against `tools/toolchain/pin/engine.txt`
  `version_string`; import and validator must be rc 0 with zero error and
  warning lines plus `pass:true` and `CHECKS_FAILED=0`; the validator failure
  control must be nonzero with `pass:false`, at least one failed check, and a
  clean engine log; the engine-error control must exit 0 while the runner
  detects the error line, proving exit status alone is insufficient.
- Safety test: 16 checks enumerated (3 regular, 4 symlink, 3 parent-symlink,
  6 repeated-allocation), matching the REPORT.

## Findings

- F1 (minor, test harness): `test_runner_evidence_safety.sh` does not
  absolutize `--scratch-parent`. With a relative path, its `ln -s` calls build
  symlinks whose targets are interpreted relative to the link's directory, so
  they dangle, and the before-control yields a different failure mix (7 vs 9)
  while the after-control still passes. Not a candidate defect and the fixed
  runner is safe under dangling links, but the test should require or
  absolutize absolute scratch paths so its failure gate is operator-stable.
- F2 (minor, packaging): executable mode is not applied by POSIX `patch`
  despite 100755 headers; integration must chmod or use `git apply` (details
  above).
- F3 (note): `Result.to_dict()` omits `collider_rid`; dict consumers get
  identity only via `collider_id`.
- F4 (note): `motion_hint` is validated for finiteness but unused; the query is
  a pure ray with no sweep. Consistent with `ray_only: true`, but integration
  must not expect hint-shaped behavior yet.
- F5 (note): runner defaults for stage and evidence live under
  `$PROJECT/work/...`; a bare invocation writes inside the project tree
  (ignored in this repo, but callers should pass explicit dirs, as the workers
  and I did).
- F6 (note): `hit_back_faces` is left at the engine default (true). Irrelevant
  for these convex fixtures; when concave road/trimesh collision is queried at
  integration, revisit back-face behavior. The normal classification gates
  support either way.
- F7 (note): `configure()` resets in-frame counters, so reconfiguring between
  queries resets the per-frame budget. Acceptable for trusted internal
  callers; noted for integration review.
- F8 (cosmetic): in `_dictionary_error`, a lone missing key hits the size check
  first and reports `malformed_config`; `missing_config_key:<key>` is only
  reachable when an unknown key compensates the size. Refusal behavior is
  correct either way.

## Corroboration vs worker reports

Worker numbers (before 9/16, after 16/0, 12 cases / 134 checks / 0 failures,
135/1 failure control, engine-error control, hash lists) match my independent
runs exactly, including the nine failing check names. Their REPORTs are
consistent with the artifacts they left in their task directories.

## Not proven, not run, or not claimed

- Full project `validate`, the complete test suite, export prep, release
  checks, and platform package launch were not run by this review (targeted
  scope). Green focused CI is not whole-project validation.
- No racer-body, debris, gate, or AI-sensor fixture exists in the lab; their
  exclusion rests on project layer conventions, not a direct fixture.
- No pause/teardown, four-view, pool, audio, determinism, or performance
  measurement; no FPS or frame-time numbers anywhere; no race or gameplay
  readiness claim.
- The timing blocker for `CosmeticDamageController._process` integration
  stands as the clean worker stated: the sampler refuses every non-physics
  frame caller by design.
- Engine runs prove behavior on this host with the pinned editor binary only;
  this is not cross-platform determinism or export verification.
- F1 was observed in my own first control run and is reproducible; it does not
  affect the candidate verdict.

## Foreign artifact in this task directory

`relative-control/runner-safety.OyDFTR/` appeared in this directory at
2026-12-04 22:25 local while this review ran. It is not a product of any of my
invocations (mine printed `review/scratch/after-rel/runner-safety.HRS9lW`).
It is a completed safety-control run against the fixed runner with a relative
scratch parent: sentinel and symlink leaf preserved, fresh evidence children
inside each parent, consistent with 16/0 behavior, and no writer process
remains. Per cleanup rules I did not delete it. Its existence independently
corroborates F1's relative-path sensitivity and the fixed runner's dangling
link behavior, but it is not part of my evidence chain.

## Evidence index (all under `work/agents/resume-surface-review-glm/`)

- `review/trees/candidate/` fresh base extraction plus candidate patch (exec
  modes restored); `review/trees/before/` frozen-original tree.
- `review/logs-hash-candidate.txt` candidate file hashes.
- `review/log-safety-before-abs.txt` (rc 1, 16 checks, 9 failures),
  `review/log-safety-after-abs.txt` (rc 0, 16/0),
  `review/log-safety-after-rel.txt` (rc 0, 16/0, dangling symlinks),
  `review/log-safety-before.txt` (first, relative-path run: 16 checks,
  7 failures, pass=false).
- `review/log-lab-run1.txt`, `review/log-lab-run2.txt`; evidence children
  `review/lab/evidence/cosmetic-surface-evidence.LsrNv4/` and
  `...KaP937/`; immutability hashes `review/lab/run1-{before,after}.sha256`.
- `review/log-ci-focused.txt` and `review/ci-focused/` (CI copy, logs,
  reports).
