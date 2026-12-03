# Independent review: e6a609f vs base 2e735f4 ("Attach the optional Jolt race runtime")

## Reviewer identity and revision

- Model: Mistral Large 4 via Vibe (session notice in `stderr.log`: "Model
  'mistral-large-4' is not available — running 'Mistral Large 4'").
- Candidate revision: `e6a609f6b601a19b52fb663b31b5f1381f0bc2bc`
- Base revision: `2e735f4503f82b7657d2bd3d9a3e4f95bc4d3d70`
- Review date: 2026-12-03. Reviewer agent dir:
  `work/agents/continuation-20261203/review-j24-mistral/` (the only directory
  written; no repo files edited, no shared git writes, no clones/worktrees,
  no GUI, no training; repo `git status` confirmed unchanged on `main`).
- Private plain archive of the exact SHA: `archive/` (via
  `git archive e6a609f | tar -x`), plus a run copy `run/source/` used for the
  focused check. No other reviewer material was read.

## Scope and method

Diff surface (9 files, +1054/-24): `src/race/race_jolt_backend.gd` (new, 523
lines), `src/race/race_simulation.gd`, `src/race/race_motion_tick.gd`,
`src/race/race_replay.gd`, `src/presentation/race_world.gd`,
`tools/race_backend_runtime_lab/{README.md,run_validation.sh,runtime_lab.gd}`,
`docs/evidence/j24-runtime-backend-20261203.md`. All read in full at the exact
SHA via `git show e6a609f:<path>`; base compared via `git show 2e735f4:<path>`.

Commands used:

```sh
git rev-parse e6a609f 2e735f4
git diff --stat 2e735f4 e6a609f
git show e6a609f -- <path>            # per-file diffs
git show e6a609f:<path> > <file>      # full candidate files into this dir
git archive e6a609f | tar -x -C .../archive
godot --version                       # 4.7.2.stable.official.ed1daf0bf (pin match)
# focused real check (isolated caches under this dir):
env HOME=.../iso/home TMPDIR=.../iso/tmp XDG_CACHE_HOME=.../iso/cache \
    XDG_CONFIG_HOME=.../iso/config XDG_DATA_HOME=.../iso/data \
  godot --headless --path run/source --import
godot --headless --fixed-fps 60 --path run/source \
  --script res://tools/review_j24_check.gd    # private check script, run/source copy only
```

Coordinator-reported runtime facts (taken as given, not re-run here): exact
runtime 30 assertions passed plus deliberate failure control (rc=1,
`pass:false`); 1500 sequential eight-car ticks p99 5.091 ms > 4.0 ms budget;
202 invalid-world recoveries; kinematic shutdown warning present in baseline
and candidate. The lab script itself was verified to contain the 30-check pass
run plus the `--fail-case=deliberate` control, and `run_validation.sh` gates on
functional pass, failure control, and the project scan — not on the p99 budget
(`"performance_claim": false` in the summary).

## Focused real check performed (pinned engine, exact SHA, isolated caches)

`run/source/tools/review_j24_check.gd` (added only to the private run copy)
built a kinematic `RaceSimulation` from the committed Riviera slice
(`SeededRaceLab.load_course()`) and a second one for the Jolt route. Log:
`run/check2.log` (rc=1 only because of the two intentional findings below).

Passed (16 checks):

- kinematic build, `jolt_backend == null` by default, `run()` ok (840 race
  ticks), `RaceReplay.capture` accepted on the kinematic route;
- `attach_jolt_backend(null)` refuses `BAD_OPTIONS`; attach to the real root
  `World3D` succeeds (project pin `physics/3d/physics_engine="Jolt Physics"`,
  `project.godot:31`); one body per participant (8); duplicate attach refuses;
- `RaceReplay.capture` on an attached Jolt sim refuses with `BAD_SCHEMA`
  (`src/race/race_replay.gd:102-103`);
- `_step_tick` delegates to `jolt_backend.step` and the countdown advances 60
  ticks to RUNNING with no refusal (`race_simulation.gd:378`,
  `race_jolt_backend.gd:194,416`);
- step after `shutdown()` refuses (`setup_error = "superseded"`,
  `race_jolt_backend.gd:64-72`);
- `CharacterBody3D.free()` on an in-tree node is accepted by the pinned
  4.7.2 engine (no script error, instance invalidated) — the rematch path at
  `race_world.gd:675` is safe on this build.

Failed (2 checks, detailed as findings F1 and a test-tolerance artifact):

- `_route_transform` lateral direction vs `_frame_at_station` right vector:
  dot = 1.0000 at stations 50/137/260, -0.7870 at 511, -0.0476 at 777,
  **-1.0000 at 950** (finding F1).
- `_body_heading(Transform3D(basis_from_heading(0.7)))` returned 0.700000;
  my 1e-9 tolerance was stricter than float32 `atan2` rounding (~1e-7), which
  passes the `is_equal_approx` validation used by the motion tick. Not a
  defect.

## Ranked verified findings

### F1 — Implementation defect (medium): mirrored lateral in Jolt body placement

`src/race/race_jolt_backend.gd:510`:

```gdscript
var right := Vector3(pose["forward"].y, 0.0, -pose["forward"].x)
```

vs the canonical right used everywhere else in the same file and in the
committed frame contract: `race_jolt_backend.gd:520`
(`Vector3(-forward.z, 0.0, forward.x)` with `forward =
(pose.forward.x, 0, -pose.forward.y)`), `MotorBody.nose_right_world`
(`src/simulation/motor_body_adapter.gd:899-900`), and `RoadTransportFrame`
(`right = (-tz, 0, tx)`, `src/course/road_transport_frame.gd:18-22`).
`_route_transform` should read `Vector3(pose["forward"].y, 0.0,
pose["forward"].x)`. Verified numerically on the pinned engine with the real
methods: lateral placement direction dots to -1.0 against the canonical right
where the tangent has a +X component (station 950), +1 where the tangent is
along Z — exactly the z-sign flip. Consumers are `setup()` grid placement and
`place_on_route()` (`race_jolt_backend.gd:103,136-148`): racer hulls are placed
at mirrored lateral, so grid slots swap sides at start and rules-recovery
anchors with non-zero lateral place mirrored while `runtime.lateral_m` keeps
the committed sign for that tick (`_world_record` then reports body position
with a sign-flipped `lateral_offset_m`). It partially self-heals because the
next tick's `route.project` (canonical `sample.right`) rewrites
`runtime.lateral_m` from the actual body pose, and contacts are computed from
actual body poses — which is why the lab's functional checks still passed —
but placement and committed lateral genuinely disagree, and F1 can contribute
to off-anchor placements feeding the invalid-world recovery path. Fix the sign
at line 510.

### F2 — Semantic divergence (low): command overrides apply to humans only on the Jolt route

Kinematic `_step_tick` applies `p_overrides` for any participant id
(`src/race/race_simulation.gd`, `if p_overrides.has(id):` with per-field
fallback to the current command). The Jolt backend applies overrides only when
`participant.is_human` and forces `follower.command` for AI
(`race_jolt_backend.gd:254-260`), with per-field fallback to the follower
command rather than the current command. An AI-participant override entry is
silently ignored under an attached backend. Practical exposure is low:
`race_world.gd` only ever sends `{HUMAN_ID: ...}` (`advance_fixed_tick`,
`race_world.gd:700,712,720`) and replay capture refuses Jolt runs, but
`RaceSimulation.run(overrides)` with AI keys under an attached backend would
not be replay-faithful. Align the semantics or document the restriction.

### F3 — Evidence/coverage gap (low): "rematch" is claimed but not exercised by the lab

`docs/evidence/j24-runtime-backend-20261203.md` says the 30 lab checks include
"rematch", but `tools/race_backend_runtime_lab/runtime_lab.gd` never calls
`rematch()` or a second `_begin_attempt()` (grep: no match). The JOLT rematch
path (`race_world.gd:667-677`: free old backend bodies in-tree, `shutdown()`
the old backend, `install_bodies(_course)` on the new simulation from
`restore_initial`) is therefore lab-uncovered. My focused check verified the
two riskiest pieces individually: in-tree `free()` is accepted by the pinned
engine, and `restore_initial` builds a fresh `RaceSimulation`, so old/new
backend teardown ordering is correct; a pending deferred `_place_all` on a
superseded backend is neutralized because `shutdown()` sets
`setup_error = "superseded"` (`race_jolt_backend.gd:64-72,124-131`). Correct
the evidence wording or add a real rematch check.

### F4 — Accepted experimental limit (not a defect): p99 5.091 ms > 4.0 ms budget

Coordinator runtime: 1500 eight-car ticks p99 5.091 ms against the 4.0 ms
budget (evidence doc: 5.076 ms final local run, 4.535 ms in a preceding run).
The lab reports the budget separately and does not gate on it
(`"performance_claim": false`; `run_validation.sh` requires only the
functional summary, failure control, and scan). The evidence doc explicitly
leaves the eight-car performance budget open. Accepted limit of an opt-in
experiment, not an implementation defect.

### F5 — Accepted experimental limit / open question (not a correctness defect): 202 invalid-world recoveries

202 recoveries over 1500 ticks are bounded per tick
(`MAX_INVALID_WORLD_RECOVERIES_PER_TICK := 8`, `race_jolt_backend.gd:26,295-316`)
and the lab asserts a recovery earns no forward progress (<= 0.01 m) and the
scene keeps advancing. The recovery mechanism works as designed; the
*frequency* is listed as an open experimental question in the evidence doc.
F1 may contribute to off-anchor placements; after fixing F1 the count should
be re-measured.

### F6 — Pre-existing, unchanged (not introduced by this commit): teardown warning / leaked ObjectDB

The kinematic shutdown warning and the 20 leaked ObjectDB instances at
RaceWorld teardown appear identically in baseline and candidate (coordinator
observation and evidence doc). `_exit_tree` now additionally shuts down an
attached Jolt backend (`race_world.gd:1025-1027`). Not a regression.

## What the commit preserves (verified)

- Default kinematic route: `jolt_backend` defaults to null
  (`race_simulation.gd:93`); `_step_tick` delegates only when attached
  (`:378`); `race_world.gd` defaults `BackendMode.KINEMATIC` (`:80-81`) and
  still strips course `StaticBody3D` colliders in kinematic mode (`:238-243`);
  JOLT mode instead pins them to layer/mask 1 (`:235-240`). My check: default
  build has `jolt_backend == null`, `run()` completes (840 ticks), replay
  capture accepted.
- Replay: `race_replay.gd` change is a 2-line explicit refusal only when a
  Jolt backend is attached (`:102-103`); kinematic capture/verify untouched.
- Input/tick semantics: `advance_fixed_tick(p_command_override = null)` is
  backward compatible for all existing callers (`:700`); the override is
  sampled only in RUNNING phase and passed as `{HUMAN_ID: record}` (`:712,720`),
  same single-sampling of keyboard/controller as base; fixed 60 Hz via
  `_physics_process` (`:741`); the backend countdown path advances the same
  common `RaceState` clock (verified: 60 countdown ticks to RUNNING).
- Rematch/teardown: `rematch()` -> `_begin_attempt()` returns
  `last_step_error.is_empty()` (`:1089-1093`) with the new success clear
  (`:679`) and the new `_ready` failure check (`:139-144`); old-backend cleanup
  and `_exit_tree` shutdown as analyzed in F3.
- Motion-tick fast path (`race_motion_tick.gd:347-362`): guarded by exact
  equality (no contact, no clamp, no correction, accepted displacement ==
  initial plan, headings unchanged); it skips only the re-plan of the identical
  endpoint and a degenerate zero-length correction leg, and the caller still
  commits through `session.commit_plans` and re-reads the body pose
  (`:259-289`). Equivalence-preserving; the 442 motion-tick checks passing on
  this code corroborate.
- The `race_simulation.gd` `_frame_at`/`_curvature_at`/`_route_pose_at` refactor
  to `progress_sample_count`/`progress_sample(i)` is behavior-neutral:
  `course_progress.gd` is unchanged by this commit and both the
  `progress_samples` getter and the indexed accessor exist at base
  (`course_progress.gd:911,917,1044` at 2e735f4).

## Not verified by me

- The full 1500-tick runtime lab, failure control, and project scan were run
  by the coordinator, not re-run here (bounded by time); I verified the lab
  script contents and the coordinator's reported outcomes are consistent with
  the script's checks. Full-course, seed-matrix, and rendered-frame timings
  remain unmeasured per the lab README. The JOLT rematch path end-to-end in a
  real scene is lab-uncovered (F3).

## Verdict

**Changes required before merge if the Jolt route is kept:** fix F1
(`race_jolt_backend.gd:510` z-sign) — a verified implementation defect in the
new opt-in route. F2 (align or document override semantics) and F3 (correct
the evidence's rematch claim or add the check) are worthwhile low-risk fixes.
**Default kinematic/replay path: pass** — preserved and verified by execution.
F4 (p99 over budget), F5 (recovery frequency), and F6 (baseline-equal teardown
warning) are accepted experimental limits / pre-existing behavior, not
implementation defects and not merge blockers for an explicitly opt-in
experiment.
