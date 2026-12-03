# Scoped recheck review: J24 optional Jolt race backend at 7159a492

- Reviewer / actual model: Mistral Large 4 running in Mistral Vibe (session
  notice in this directory's `stderr.log`: "Model 'mistral-large-4' is not
  available — running 'Mistral Large 4'"). No other model metadata assumed.
- Date: 2026-12-03 (UTC).
- Reviewed commit (exact): `7159a492a0a54fc9ed1fae3bfb765be8a7c0e231`
  (tree `972245d117089c20f9e4d4867d4c83b1f693fd0a`), "Clear Jolt hulls over
  the baked road".
- Prior checkpoint: `e6a609f6b601a19b52fb663b31b5f1381f0bc2bc`
  (tree `891d7a6de902a7c34979f626f06f975b4ab046b0`), "Attach the optional
  Jolt race runtime".
- Scope: the optional Jolt backend only (`src/race/race_jolt_backend.gd`, its
  runtime lab `tools/race_backend_runtime_lab/`, the committed evidence and
  prior-review docs). No production acceptance is claimed or reviewed.
- Working rules followed: only private plain archives under this assigned
  ignored directory (`work/agents/continuation-20261203/recheck-j24-mistral`,
  covered by the repo's `/work/` ignore). No shared writes, no git integration
  (no commits, branches, PRs, clones or worktrees), no GUI, no optimizer. All
  repo access was read-only (`git archive`, `rev-parse`, `show`, `diff`); the
  shared checkout's `git status` was unchanged by me. The parallel recheck's
  notes (`recheck-j24-glm54`) were not read.
- Engine: `/opt/homebrew/bin/godot` reports `4.7.2.stable.official.ed1daf0bf`;
  the lab runner itself refuses any other version.

## Commands actually run

All artifacts and logs live under this directory only.

1. Private plain archive of the exact SHA, extraction, byte-verification:
   ```sh
   git -C <repo> archive --format=tar 7159a492a0a54fc9ed1fae3bfb765be8a7c0e231 \
     > work/agents/continuation-20261203/recheck-j24-mistral/archive/roadstorm-7159a492a0a54fc9ed1fae3bfb765be8a7c0e231.tar
   sha256sum .../roadstorm-7159a492...tar
   # a09f7997cfadf3d00cadd5c97a1777ac50ca2998362e099827a43545bde6b854
   tar -xf .../roadstorm-7159a492....tar -C .../recheck-j24-mistral/src   # 2368 files
   git -C <repo> show 7159a492...:<changed file> | diff - .../src/<changed file>  # all byte-match
   ```
2. Coordinator validation on the private snapshot (runner's own pin check,
   import, lab, deliberate failure control, project scan):
   ```sh
   cd .../recheck-j24-mistral/src && \
   J24_PRIVATE_DIR=.../recheck-j24-mistral/run GODOT_BIN=/opt/homebrew/bin/godot \
     bash tools/race_backend_runtime_lab/run_validation.sh --private-source
   # exit 0; logs in run/roadstorm-j24-runtime.r1wvCp/{import,lab,failure-control,scan}.log
   ```
3. Focused independent witness: second identical extraction
   (`witness-src/`) plus my own script `witness-src/recheck_j24_witness.gd`
   (61 assertions written for this recheck, not reusing the coordinator's
   lab checks), run with private HOME/XDG/TMP:
   ```sh
   godot --headless --path .../witness-src --import
   godot --headless --fixed-fps 60 --path .../witness-src --script res://recheck_j24_witness.gd
   # logs/witness2.log: RECHECK_WITNESS_SUMMARY ... "pass":true, WITNESS_RC=0
   ```
4. Baseline reproduction at the prior checkpoint (third private archive of
   `e6a609f`, sha256 `0ce9eced2d8e2067da0669c1aa9744bddb407218c681c480b3db13bb3961d470`):
   ```sh
   cd .../recheck-j24-mistral/baseline-src && \
   J24_PRIVATE_DIR=.../baseline-run GODOT_BIN=/opt/homebrew/bin/godot \
     bash tools/race_backend_runtime_lab/run_validation.sh --private-source
   # exit 0; logs/baseline-validation-console.log
   ```
5. Source comparison: `git -C <repo> diff e6a609f 7159a492a0a54fc9ed1fae3bfb765be8a7c0e231 -- src tools docs review`
   and `git show` of individual files at both SHAs.

## Verification results per requested item

| Item | What I verified | Result |
|---|---|---|
| Changed lateral basis | Diff: `_route_transform` right vector changed from `Vector3(f.y, 0, -f.x)` (mirrored, at e6a609f) to `Vector3(f.y, 0, f.x)`. Witness: at stations 50/260/511/777/950 and laterals 1.5/-2.25/7.0, `(placed-center).dot(route right) == lateral` within 1e-3 and zero forward component | VERIFIED |
| Widened but branch-local route projection | Shared `RaceRouteMotion.Config.max_projection_distance_m` default still 4.0 (witness check); only the Jolt backend constructs a `RouteMotion` with a custom config (`race_jolt_backend.gd:90`), bound = `Vector2(widest/2 + runoff 2.0, max_height 2.5).length()` = 10.3078 m for widest road sample 16.0 m; 7 m lateral projects ok, 60 m refused; kinematic path (`race_simulation.gd`) untouched | VERIFIED |
| Flat-hull support clearance | Diff: `GROUND_CLEARANCE_M` 0.03→0.05, new `MAX_FOOTPRINT_RISE_M` 0.36, `max_support_distance_m` 0.75→0.95, `footprint_inset_fraction` 0.15→0.0 (backend-local; probe defaults unchanged), new `_planar_footprint_rise` used in placement and grounded clearance. Witness: flat/down normal → 0, tilted/steep → positive and capped; lab `grounded_ticks` 1500/1500 | VERIFIED |
| AI override | Diff: overrides now apply to any participant (`if p_overrides.has(id)`), non-Dictionary refused, `executed_command` recorded in both paths. Witness: rival override `{throttle:0.25, steer:0.1}` accepted and recorded; human override still applies; `{rival: 42}` refused. Lab rematch-case check passed | VERIFIED |
| Real rematch | Lab `_rematch_case` plus witness section G: `SUBMIT_RESULT` + `world.rematch()`; old backend `setup_error == "superseded"`, first hull freed, `attempt_id == 2`, fresh backend attached, first fixed tick accepted with no step error | VERIFIED |
| Earlier 399 m stall cleared | Lab check `minimum_rival_distance > 450` passed at 549.5186 m / 1500 ticks; witness run 468.31 m (different scripted human); both far past 399 m. Cause confirmed gone: e6a609f had the 4.0 m projection default and mirrored lateral | VERIFIED |
| Coordinator 42 checks plus fail-control | My rerun on the exact archive: `J24_RUNTIME_SUMMARY {"checks":42,"failed":0,"pass":true}`; `--fail-case=deliberate` → rc=1 with `"pass":false, checks:1`; import log clean; `[ci-scan] RESULT: PASS (0 warnings), fails=0` | VERIFIED |
| Slowest rival 549.52 m at 1500 ticks | Measured `minimum_rival_distance_m = 549.518648532045`, `sequential_ticks = 1500` | MATCHES claim |
| 8 invalid recoveries down from 202 | 7159a49 run: `invalid_world_recoveries = 8` (witness also 8). Baseline e6a609f rerun by me: `invalid_world_recoveries = 202`, 30/30 checks, p99 5.01 ms | MATCHES claim |
| 5.793 ms p99 fails unchanged 4 ms gate | Budget constant unchanged at 4.0 ms (`P99_BUDGET_MS`), `eight_car_tick_budget_pass: false`, `performance_claim: false`. My measured p99: 5.132 ms (coordinator rerun), 4.811 ms (witness), 5.01 ms (baseline); the evidence doc claims 5.793 ms. The gate verdict (fails 4.0 ms) reproduces in every run; the exact ms is run-dependent | VERIFIED (verdict); exact 5.793 not reproduced |

Other coordinator metrics in my 7159a49 run: `max_tick_forward_gain_m` 0.436
(≤ 4 m envelope), `max_recovery_gain_m` 0.0 (recoveries earn no forward
gain), `wall_seen`/`correction_seen` true, `physics_objects` 27, 8 racers
active, telemetry backend id correct.

Production wiring (scope guard): `RaceWorld.backend_mode` defaults to
`KINEMATIC` (race_world.gd:86), only the runtime lab sets `JOLT`, Time Attack
refuses non-kinematic (race_world.gd:192), and the replay writer refuses Jolt
captures (lab check). The optional backend stays opt-in.

## Remaining actionable issues (optional-backend scope only)

1. Eight-car Jolt tick still misses the committed p99 ≤ 4 ms budget
   (measured 5.132 ms in the coordinator rerun; budget_pass false). Needs
   per-tick performance work or an explicit budget decision before any wider
   opt-in; the 4 ms gate itself is unchanged.
2. 8 residual invalid-world recoveries per 1500 ticks (down from 202);
   recovery frequency remains open per the committed evidence doc.
3. Full-course pacing on Jolt unproven: slowest rival reached 549.52 m in
   1500 ticks (25 s); no full-distance Jolt race evidence exists.
4. Teardown leaked ObjectDB instances (20) are pre-existing and identical in
   baseline and candidate (prior review F6); still open.
5. The GLM prior review's smaller telemetry/presentation differences remain
   follow-ups (per the committed evidence doc).

Out of scope, not reviewed: this commit also adds
`tools/local_exhibition_lab/run_validation.sh` and documentation files; those
are not part of the optional backend.

## Verdict

PASS for this scoped recheck. At exact `7159a492a0a54fc9ed1fae3bfb765be8a7c0e231`
the repaired optional Jolt backend does what the checkpoint claims: corrected
lateral basis, widened but branch-local projection bound sized to the authored
road, flat-hull support clearance above the measured footprint relief, command
overrides applied to any participant, a real exercised rematch, and all rivals
clearing the earlier ~399 m stall (549.52 m slowest rival at 1500 ticks, 8
invalid-world recoveries down from a reproduced 202 at e6a609f). The
coordinator suite reproduces at 42/42 with a working deliberate failure
control (rc=1, pass:false), and the p99 still fails the unchanged 4.0 ms gate
as reported. This is not production acceptance: the backend remains opt-in
only, the p99 budget is still missed, residual recoveries, full-course pacing
and the teardown leak remain open.

## Limitations

- p99 timings are machine- and run-dependent: I measured 5.132 ms (lab rerun)
  and 4.811 ms (witness), not the claimed 5.793 ms; the fail-vs-4.0-ms-gate
  verdict is what reproduces. Rival distances also vary with the scripted
  human car (549.52 m coordinator scenario vs 468.31 m in my witness); both
  clear the 399 m stall and the lab's 450 m check.
- Evidence covers one staged Riviera eight-car grid, 1500 sequential ticks,
  headless, `--fixed-fps 60`; no seed matrix, no rendered-frame timing, no
  full-course run.
- I did not run the full `tools/ci/ci.sh` suite; that is outside this scoped
  recheck. The lab runner's own engine-pin check, import, project scan
  (fails=0, warns=0) and failure control all passed on my exact archive.
- Source exactness: the tested trees are `git archive` extractions of the
  named commits (tar sha256 recorded above; 2368 files at 7159a49, changed
  files byte-compared against `git show`). The witness used a second identical
  extraction plus one added driver script (private to this directory); the
  script only calls into the archived source.
- The baseline 399 m stall number comes from the prior GLM review (the e6a609f
  lab had no rival-distance metric); I reproduced the baseline's 202
  recoveries and p99 5.01 ms myself and confirmed the causal code (4.0 m bound,
  mirrored lateral) at e6a609f, and verified the repair dynamically at
  7159a492.
- Conclusions are from my own runs plus the committed source at the exact SHA;
  the parallel recheck's notes were not read and no claim here depends on them.
