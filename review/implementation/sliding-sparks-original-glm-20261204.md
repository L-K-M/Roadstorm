Coordinator-recorded invocation: OpenCode `zai-coding-plan/glm-5.3-flash`.

# Independent review: bounded cosmetic sliding sparks

Reviewer: independent reconstruction and review, performed in the main thread
of opencode on model `zai-coding-plan/glm-5.3-flash` (GLM-5.3-Flash, Z.ai
coding plan). No subagents, no helper CLI jobs, no delegation. All work
confined to `work/agents/resume-sliding-sparks-review-glm/`. No `/tmp` use, no
`HOME` overrides, no shared-checkout edits, no Git mutations, no commits.

- Date: 2026-12-04
- Frozen patch: `work/agents/resume-sliding-sparks/resume-sliding-sparks.patch`
- SHA256 (recomputed this session):
  `be3df393184101c45deca54fa08ebab200e72922e6a97b3b94b199f28337f52e`
  Matches `resume-sliding-sparks.patch.sha256` sidecar (`shasum -a 256 -c`: OK).
- Patch base: `516ff65` (`Use collision endpoint for wall impacts`)
- Current shared main at review time: `3e5f971`
  (`Map committed impacts to nearby parts`, child of the base commit)

## Verdict

**PASS** for the bounded claim made (presentational spark pool + controller
integration, caps, isolation, lifecycle). No changes required for the slice as
scoped. Minor findings below are quality improvements, not blockers.
Several items remain open and are explicitly not verified (last section).
This review does not claim milestone acceptance, visual approval, release
readiness, or live impact-to-spark proof on RaceWorld.

## What was reviewed

Full patch read line by line (1770 lines):

- `src/presentation/sliding_spark_pool.gd` (new, 390 lines)
- `src/presentation/cosmetic_damage_controller.gd` (integration)
- `tools/cosmetic_damage_visual_lab/run_validation.sh` (staging cp line)
- `tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd`
  (new `_spark_pause_case`, 6 checks)
- `tools/sliding_sparks_lab/` (new focused lab: runner, checks, validator,
  failure probe, project, README)

Design references read: `docs/GAME_DESIGN.md:53-63` ("Cosmetic impact damage":
cap global sparks at 128, prioritize at most four visible sliding sources,
reduced sparks + cosmetic-effects toggle, debris never affects rules) and
`docs/BENCHMARKS.md:46` (T17: planned evidence, explicitly not completed).
Implementing agent's `REPORT.md` and `COORDINATOR_NOTES.md` in the task
directory were read for claims to check against.

## Independent reconstruction

Private archives from read-only `git archive` (no Git mutation of the shared
repo):

- `base/` = archive of `516ff65` + patch applied
- `candidate_main/` = archive of current main `3e5f971` + patch applied

Patch application:

- `git apply --check` passes on both archives.
- Applied with `patch -p1 --no-backup-if-mismatch` inside each tree
  (`base_rc=0`, `main_rc=0`). BSD `patch` does not set the executable bit from
  the git `new file mode 100755` header; `chmod +x` on
  `tools/sliding_sparks_lab/run_validation.sh` was needed to run the lab
  (`git apply` would have set it). The patch itself carries the correct mode.
- Every patch-touched file in the applied base tree byte-matches the
  implementing agent's tested snapshot
  (`work/agents/resume-sliding-sparks/source/`), 10/10 files `cmp`-equal, so
  the reconstruction is faithful to what was actually tested.
- Main drift between base and main touches only pre-existing files
  (`cosmetic_damage_state.gd`, race-lab wall-mapping case, impact feed lab,
  docs/evidence); the patch hunks land cleanly on both. The patch therefore
  applies correctly to current main `3e5f971`, verified by actual
  application, not just `--check`.

Reconstruction hazard found during this review (documentation value, not a
patch defect): plain `git apply` executed from a subdirectory of a repository
silently ignores patch paths outside that subdirectory and exits 0, an
apparent success that changes nothing. Both of this reviewer's first attempts
from inside the private archives were such silent no-ops (shared repo stayed
clean; caught because the new files were absent afterward). Correct methods
are `patch -p1` from within the target tree or `git apply --directory=...`.
Reproduce instructions in the agent report use the correct forms.

## Commands and results (this session, isolated scratch/TMPDIR)

All runs used private `TMPDIR`/`XDG_CACHE_HOME`/`XDG_CONFIG_HOME`/
`XDG_DATA_HOME` under the review directory, no `HOME` override, guarded
`timeout`, pinned Godot `4.7.2.stable.official.ed1daf0bf`
(`/opt/homebrew/bin/godot`, version string verified by the lab runner and
in-engine hash check). Logs in `work/agents/resume-sliding-sparks-review-glm/logs/`.

| # | Command (abbreviated) | Tree | Result |
|---|-----------------------|------|--------|
| 1 | `shasum -a 256` patch | task dir | matches frozen hash exactly |
| 2 | `git apply --check` | base and main archives | clean on both |
| 3 | `patch -p1 --no-backup-if-mismatch` | both | applied, rc=0 |
| 4 | `cmp` of 10 patch-touched files vs agent's tested `source/` | base | 10/10 identical |
| 5 | `tools/sliding_sparks_lab/run_validation.sh --godot ...` with `ROADSTORM_PROJECT=candidate_main` | main+patch | `SLIDING_SPARKS_ACCEPTANCE_PASS`, `validator_rc=0`, 14 cases, `CHECKS_TOTAL=131 CHECKS_FAILED=0`, engine-errors file empty |
| 6 | same lab | base+patch | `SLIDING_SPARKS_ACCEPTANCE_PASS`, `validator_rc=0` |
| 7 | `tools/cosmetic_race_integration_lab/run_validation.sh` (`GODOT_BIN` pinned) | main+patch | `COSMETIC_RACE_INTEGRATION_VALIDATION_PASS`; enabled run 18/18 cases, 156 checks, 0 failed, includes `pause_freezes_synthetic_spark_and_resumes` (6/6); `COSMETIC_RACE_TRACE_IDENTICAL fd9a91bfb5063b855c9d944ffd2b973d4709c293ddeab39d060744b03729844e`; failure-control rc=1 as designed; `stage_cleanup=pass`; main cache unchanged |
| 8 | `tools/ci/ci.sh --project candidate_main validate` | main+patch | `validate: PASS` |
| 9 | `tools/ci/ci.sh --project candidate_main test` | main+patch | `test: PASS (6 check(s))`, exit-proof passed |
| 10 | `tools/cosmetic_damage_visual_lab/run_validation.sh --godot ...` | main+patch | `COSMETIC_VISUAL_ACCEPTANCE_PASS` |
| 11 | `git status --porcelain` shared repo, rechecked after all runs | shared | no `src/`/`tools/` modifications; only pre-existing untracked music files |

The failure-control run in (7) intentionally shows 4 failing checks (rc=1);
that is the designed negative control, verified nonzero.

## Criteria assessment

### Real global particle cap <= 128: verified

`SlidingSparkPool.MAX_SPARKS_GLOBAL := 128`. Sparks are only created in
`_spawn_spark`, which returns false at capacity and never evicts; removal
happens only on expiry or invalid node. The count therefore structurally
cannot exceed 128. Test `caps_global_sparks_128` saturates to exactly 128,
asserts spawn-at-capacity skip with additional sources, and drain on expiry.
My lab runs reproduce this on both base+patch and main+patch. The cap is a
hard invariant, not a soft target.

### Max four valid visible sliding sources across cameras: verified, one nuance

Pool `_validated_sources` deduplicates by serial, sorts ascending, truncates
to `MAX_SLIDING_SOURCES := 4`; the controller's `_sliding_spark_sources()`
pre-filters candidates so every candidate is grounded, horizontally sliding at
>= 0.5 m/s, finite, not near expiry, effects-on, unpaused, and has a fresh
frame with `visibility_input == "valid"` and `visible_in_any_view`. So the
considered set is at most four valid, visible-in-at-least-one-camera sources
shared across all views; one global pool; camera count is never an input;
`visibility_no_duplicate_per_camera` compares 1 vs 4 cameras. Nuance (minor):
"prioritize" is implemented as lowest four serials (oldest debris), not e.g.
nearest-to-camera; `docs/GAME_DESIGN.md` does not define the priority order,
and deterministic serial order is a defensible reading. Note for future T17
review in case proximity-based prioritization is later desired.

### Lifecycle, teardown, reconfigure, pause: verified

- Exactly one pool: created in `_ready`/`_ensure_spark_pool` (idempotent),
  retained across `teardown` (cleared, not orphaned),
  `repeated_teardown_reconfigure_single_pool` asserts one `SlidingSparkPool`
  child across three teardown rounds plus reconfigure; `_exit_tree` clears.
- `clear_debris` clears sparks; `_remove_debris` forgets the source while
  in-flight sparks keep their own clock; `reset_car`/`reset_all` preserve the
  existing debris lifecycle (parts restored, earlier debris kept), unchanged.
- Settings re-sync: `_sync_spark_pool_settings()` runs at teardown (after the
  reducer is replaced with fresh defaults) and inside
  `_update_sliding_sparks` before any early return, so a retained pool can
  never diverge from controller/reducer state. The agent's reported
  failing-before evidence is honest and correctly classified: on the faithful
  pre-fix revert the observable defect is a transient `spark_snapshot()`
  disagreement immediately after teardown, not an emission defect. No
  reproduced emission regression is claimed; this is state-consistency
  hardening.
- Pause: controller `set_paused` freezes `advance_visuals` (no aging, motion,
  spawning, freshness consumption), `_process` skips the advance, pool
  `feed_sources`/`advance`/`_spawn_spark` all no-op, resume continues. Real
  RaceWorld: `_advance_cosmetic_damage` returns early when `world.paused`
  (verified in `race_world.gd:1612-1614` in the applied candidate), so sparks
  freeze with the rest of cosmetic visuals. Race-lab pause cases pass on real
  RaceWorld.

### Reduced sparks and effects toggle: verified

Reduced scales emission rate by 0.5, stays within caps, still emits
(`reduced < normal` asserted with measured counts). Effects disabled clears
the pool, suppresses spawning, leaves debris and part condition identical
(`settings_effects_disabled`), re-enable works. The controller's existing
`snapshot()` gained no spark keys (verified structurally), preserving
existing byte-equality checks; the race lab's enabled/disabled runs produce
hash-identical traces (`COSMETIC_RACE_TRACE_IDENTICAL`), which is the
strongest replay-parity evidence available at this scope. Design requirement
"the car and race follow identical rules in every setting" holds at this
level.

### Fresh/stale visibility: implementation verified; test assertions weak (minor)

Implementation is fail-safe in the right direction: sparks require the frame
freshness flag plus `visibility_input == "valid"` plus any-view visibility;
an advance without an update marks everything stale; an invalid batch
atomically marks all records invalid; stale/invalid frames therefore cannot
spawn. Sparks are strictly more conservative than debris rendering (which
treats invalid/stale as conservatively visible) - sparks may briefly not
spawn where debris stays visible, which is safe. In production,
`RaceWorld._advance_cosmetic_damage` updates visibility immediately before
`advance_visuals` on every unpaused frame, so the gate does not suppress
sparks during normal play. Minor finding (see ranked findings): the lab's
stale/invalid cases assert only cap-style inequalities that are always true
rather than asserting that `spark_serial_total` stays frozen; the structural
guarantee comes from the code, and `visibility_error`/freshness assertions
are present, so this is test-strength only.

### Cleanup: verified

`clear()`, `clear_debris`, `clear_sparks`, `teardown`, `_exit_tree` all
remove and `queue_free` spark nodes (with `remove_child` first),
`is_instance_valid` guards throughout, no orphan or leak findings in the
engine-error scans of any run this session, and the race-lab teardown case
confirms no `VisualSparks`/debris nodes remain.

### Collision, RNG, simulation isolation: verified

- No collision: `MeshInstance3D` only, no `PhysicsBody3D`/`CollisionShape3D`/
  `RigidBody3D` (runtime `find_children` assertions plus a source token scan
  of `sliding_spark_pool.gd`); sparks cannot appear in car/gate/AI queries.
- No RNG: grep of pool and controller for `randf|randi|rand_range|
  RandomNumberGenerator|seed(|randomize` is clean; per-spark variation is a
  `String.hash()` of stable serials; two identical pools produce byte-equal
  spark snapshots in the determinism test.
- No simulation mutation: sparks are not in `debris_global_bounds()` or
  `snapshot()`; the reducer is untouched except the pre-existing effects
  flag; debris motion code is unchanged except the additive `grounded` flag
  derived from the existing flat-ground clamp; no impulse is added.

### Replay parity: verified at lab level only

`COSMETIC_RACE_TRACE_IDENTICAL` on real RaceWorld + Jolt (120 ticks, 8
participants, identical input/RNG) with effects on vs off, reproduced this
session on the main-applied candidate. Full-game bit-level parity beyond this
lab is not claimed by the agent and is not claimed by this review.

### Performance traps: no measurement (open), structural observations

No GPU profile, frame timing, or rendered four-view evidence exists for
sparks (open item; see below). Structural notes: at the cap this is 128
`MeshInstance3D` nodes each with its own `StandardMaterial3D` (per-spark
alpha fade needs distinct materials; a shared material with per-instance
alpha would be cheaper), drawing up to 128 nodes per active view (up to 4
views). Steady state is roughly 4 sources x 48/s x 0.35 s lifetime (about 67
nodes), so typical load is well under the cap. `feed_sources`+`advance` run
per advance even with no sliding debris; the cost is an empty-array pass,
negligible. Nothing structurally unbounded was found.

### Test runner safety and genuine failure controls: verified

The sliding-sparks lab runner: pinned-version gate (shell grep plus in-engine
`Engine.get_version_info()` hash check), private scratch staging copies under
`$project/work/sliding_sparks_lab` (shared sources only ever read, never
edited), private `TMPDIR`/`XDG_*` with no `HOME`/`CODEX_HOME` override,
`timeout -k` bounds on every Godot invocation, actual process exit checked,
engine-error and leak scans on all logs, `CHECKS_FAILED=0` gate, summary JSON
gate (`pass is true`, `checks_failed == 0`, cases >= 8), and a deliberate
failure probe that must exit nonzero (verified rc!=0 in my runs; probe exits
3). The race lab adds its own required-to-fail control (rc must be 1,
verified), stage cleanup and main-cache-unchanged gates. A validator that
crashes, hangs, silently skips, or has a vacuous summary cannot pass these
gates. One reconstruction-time hazard is documented above (`git apply` from a
repo subdirectory silently no-ops); it affects humans reconstructing the
patch, not the runtime tests.

### RaceWorld pause test provenance

As instructed: `pause_freezes_synthetic_spark_and_resumes` injects a manually
constructed synthetic `SparkRecord` into `pool._sparks` (the test name and an
in-code NOTE both state this). It proves pause/resume/teardown lifecycle for
a live spark record on real RaceWorld. It does **not** prove that a real
committed impact produces sparks in a live RaceWorld capture. Real
committed-impact-to-sparks is proven at controller level
(`controller_integration_sparks_on_sliding_debris` drives real
`ImpactEvent.Builder` committed events through `consume_committed_event` to
sliding detached debris to sparks, 6/6 checks passing in my run). No live
impact-to-spark proof is claimed here.

## Ranked findings

No important (correctness, security, data-loss, broken-build) findings.

1. Minor - weak stale/invalid visibility assertions in
   `tools/sliding_sparks_lab/sliding_sparks_lab_checks.gd`
   (`visibility_conservative_invalid_stale`): "safe under stale" asserts
   `spark_count() <= before + MAX_SPARKS_GLOBAL`, which is always true given
   the cap, and the invalid-batch step asserts only `<= MAX_SPARKS_GLOBAL`.
   These checks cannot fail. A stronger assertion would freeze
   `spark_serial_total` across the stale and invalid advances (spawn
   suppression). Implementation itself is sound: stale/invalid frames cannot
   pass `_spark_source_eligible`, and the case does assert
   `stale_visibility_frame` and the freshness flag. Worth strengthening when
   the lab is next touched; not blocking.
2. Minor - tautological disjunct in `settings_effects_disabled`:
   `debris_count() == before or == before - 1 or >= 0`; the last clause is
   always true, so the combined check cannot fail. The meaningful sibling
   checks (sparks cleared, part condition unchanged) are fine.
3. Minor - "prioritize at most four visible sliding sources" is implemented
   as lowest-four-serials among eligible sources. Deterministic and within
   the caps, but if gameplay later wants proximity-to-camera prioritization,
   this is the place to change. Design text does not mandate an order.
4. Minor - one `StandardMaterial3D` per spark node (up to 128). Needed for
   per-spark alpha today; at the cap this is 128 materials and up to ~128
   draw calls per view. If four-view performance work begins here, a shared
   material with per-instance alpha (or vertex-color fade) is the obvious
   optimization. No measurement exists either way (open item).
5. Note - reconstruction hazard: `git apply` run from a subdirectory of a
   repository silently ignores out-of-cwd patch paths and exits 0. Anyone
   reconstructing this patch should use `patch -p1` inside the target tree or
   `git apply --directory=`; both documented reproduce paths are correct.
6. Note - `patch -p1` (BSD/macOS) does not apply the patch's
   `new file mode 100755` for `tools/sliding_sparks_lab/run_validation.sh`;
   `git apply` does. After `patch -p1`, chmod +x once. The patch metadata
   itself is correct.

## Explicitly not verified / remains open

Per the review scope and honestly disclosed by the implementing agent, the
following remain open and no claim is made about them:

- Release assets: no release asset, distribution archive, or
  release-inclusion work is included or verified (`release_inclusion` meta is
  explicitly false; M9 notices/provenance unaffected and untouched).
- Road/terrain: sliding sparks use the controller's visual-only flat-ground
  approximation; no bank, tunnel, overpass, or jump-landing terrain
  interaction. T17 sliding-fragment terrain checks are not completed.
- Four-view: no rendered four-view capture of sparks at the cap; camera-count
  independence is verified logically and via headless checks only, not
  visually.
- Sound/performance: no synthesized scrape or any audio (existing effects
  budgets otherwise untouched), and no performance measurement (no frame
  timing, GPU profile, or memory evidence) exists for sparks.
- Live RaceWorld organic impact-to-spark proof (pause case is synthetic
  injection by design; real-impact proof is controller-level only).
- Full T17 milestone evidence (four divergent views at cap, enabled/disabled
  trajectory parity beyond the race lab's trace-identical check, pool
  saturation with repeated resets, 32-voice audio total with sparks) remains
  planned, not completed, exactly as `docs/BENCHMARKS.md:46` states.
- Visual approval, readability, comfort/accessibility review: not performed.
- Full-game bit-level replay parity beyond the race lab.

## Evidence locations

All artifacts from this review are under
`work/agents/resume-sliding-sparks-review-glm/`: `base/` and
`candidate_main/` (applied reconstruction trees), `resume-sliding-sparks.patch`
(copy, hash-matched), `logs/` (patch logs, lab logs, ci logs), and the lab
run directories under each tree's `work/` folder (validator logs, engine
error scans, enabled/disabled JSON summaries with the trace hash). The shared
checkout was not modified at any point (re-verified after all runs).
