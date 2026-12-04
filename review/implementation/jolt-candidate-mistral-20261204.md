# Jolt candidate review

Reviewer route and model: Mistral Large 4 via Vibe (mistral-large-4-0-3)

Candidate patch SHA-256: 67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab. The current patch resolves the earlier lab packaging defect.

# Third independent review: `candidate-production.patch` vs `1265fc5`

## Artifact identity

- Patch: `work/agents/release-resume-jolt/patches/candidate-production.patch`, **SHA-256 `67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab`** (22,338 bytes, 494 lines; matches the agent's `patches/manifest.json`).
- Base: `git archive 1265fc598d7e331a67cd2f1abf19f71b678456f8` extracted to `work/agents/release-resume-jolt-third-review/source-plain` (2,677 files, verified against `git ls-tree`). No worktree, no git mutation: `git status` shows 0 tracked changes, no stashes; all my files live in the git-ignored `work/agents/release-resume-jolt-third-review/`.
- `git apply --check` passes forward and reverse on the plain archive. The patch touches 4 code files + 2 `.uid` files; **`src/race/race_motion_tick.gd` is byte-identical to 1265fc5 after applying**, and the restored original guard (`final_heading_rad == proposed_heading_rad and == start_heading_rad`, plus contact/correction conditions) is present at `race_motion_tick.gd:349-356`. My patched tree's per-file SHA-256s match the manifest's `clean_candidate_sha256` values exactly.
- Engine: `/opt/homebrew/bin/godot` = `4.7.2.stable.official.ed1daf0bf`, matching the pin.

## Exact commands

Full command log is in `work/agents/release-resume-jolt-third-review/COMMANDS.md`. In short: `git archive 1265fc5 | tar -x` into `source-plain`; `git apply --check` / `git apply` into `source-patched`; `source-baseline-lab` = plain + only the 5 lab files; `source-mutant` = patched with the `start_heading_rad` guard line deleted. All engine runs used `run_lab.sh` (isolated `HOME`/`TMPDIR`/`XDG_*`, `timeout -k 5 900 godot --headless --fixed-fps 60 --path <copy> --script <res://...>`), plus one `tools/ci/ci.sh --project source-patched --out <review dir> validate`.

## Findings per review area

**1. Drift proposal change (`race_jolt_backend.gd`) — correct, behavior-preserving.** The patch only removes the discarded default-argument `Motor.propose()` call when `drift_phase_revision != 0`. In both old and new code the surviving call is evaluated *after* `_propose_drift`, with identical arguments. `ArcadeMotor.propose` (`arcade_motor.gd:551-832`) is a pure static function: it validates inputs, works on `state_in.copy()`, and contains no mutation of `state_in`/`command`/`tuning`, no RNG, no time/global access. `_propose_drift` reads only runtime drift fields, `car`, and `command` — never `motor`/`motor_states`. Empirical: `tests/handling/race_drift_jolt.gd` (runs at `drift_phase_revision=1`, real Jolt) prints byte-identical `JOLT_DRIFT_*` lines on plain vs patched (rc=0, failures=0); the 1500-tick runtime lab passes 54/54 on both with all non-timing metrics identical (`human_distance_m`, `invalid_world_recoveries`, etc.).

**2. ClassicPlanner cache (`classic_planner.gd`) — correct; invalidation is sound.** The cache key is exactly the two inputs that determine the cached objects: `from_arrays` output depends only on `target_offset`/`target_speed` plus local constants and the `SEAM_PATH_VERSION` const; `Tuning.make()` takes defaults. `follow()` rejects non-finite key values before the cache, so a NAN key can never be stored (initial NAN only forces the first build). `decide()`, `interpolate_at()`, `validation_error()`, `Tuning.make()` are all read-only with respect to the cached path/tuning (fresh `PathPoint`/`Decision` per call), so reuse cannot pollute later calls. `reset()` clears all four fields and is called per participant (`race_simulation.gd:668`, `race_jolt_backend.gd:541`); each `CarRuntime` owns its planner (`race_simulation.gd:66`). No code serializes planner internals. Empirical: my own probe (`follow_probe.gd`, run on both copies) drives a 7-step sequence with key reuse, key change, return to an old key, and a post-`reset()` call, comparing the reused planner against a fresh-planner reference — **8/8 `match:true`, 0 mismatches**, and plain-vs-patched probe output is byte-identical; refusal paths (empty intent, NAN, negative speed, emergency) identical. Planner lab: 522/522 checks pass on both plain and patched.

**3. New `orientation_wall_refusal` lab scenario (`race_motion_tick_lab.gd`) — correct and has teeth.** Patched lab runs 11 cases / 445 checks, pass, rc=0 (plain: 10 / 442; the diff is exactly the one added case). Deliberate failure control `--fail-case=orientation_wall_refusal` exits rc=1 with `pass:false`.

**4. Production-only heading lab (`heading_reuse_lab.gd` + entry + uids) — correct, packaging defect stays fixed.** 38 cases / 410 checks, rc=0, `pass:true` on plain-1265fc5+patch; also 38/410 on baseline-with-lab-only, and all 38 `HEADING_REUSE_CASE` lines are **byte-identical** between the two runs. The lab references only public members that exist at 1265fc5 (`Result.probe_calls/probe_faults/prediction_commit_discrepancy_m/resolver_result.digest()`, `CarResult.resolver_outcome.contact_count`, `PairWitness`, `Plan`, `CommitResult`, etc. — verified by reading the production sources and by clean compile/run). No private-counter references remain (no `release_initial_plan_reuse_calls` anywhere in the patched tree). The two new uids collide with nothing in the tree. All export presets exclude `tools/*`, so the lab is dev-only and does not ship. Negative control reproduced independently: deleting the `start_heading_rad` guard line in a scratch mutant makes the lab exit 1 with exactly the documented counterexample (`start_overlap_tangent_yaw` flips to status 6 `FAILED_COMMIT`, "prediction/commit discrepancy 0.781154 m exceeds 0.001000 m").

**5. Measurements — internally consistent.** `heading-reuse-production-only-comparison.json`: 38 cases, 0 failing, tolerance 1e-9, both summaries 38 cases/410 checks pass. `heading-reuse-overlap-comparison.json` contains the counterexample exactly as F1_FOLLOWUP describes (status 5 vs 6, matching reason strings, `rolled_back` false vs true, reuse 0 vs 1). `timed-comparison.json` shows `budget_pass:false` on every run. My `ci.sh validate` on the independent patched copy: PASS, scan `files=2689 scripts=504 scenes=16 fails=0 warns=0` (the agent's claimed 2687/503/16 differs by exactly my added probe file + its generated `.uid`). Paired-contact lab 549/549 and eight-car lab 13,773/13,773 pass on the patched copy, matching F1's numbers.

## Important findings

**None.** The three retained changes (discarded-call removal, follow-path/tuning cache, lab additions) are correct, the cache invalidation covers all inputs and reset, and the tests are reproducible from a plain `git archive` of 1265fc5.

## Limitations

- Equivalence evidence is empirical (38-case heading lab, 445-check tick lab, 549 and 13,773-check Jolt contact labs, 54-check 1500-tick runtime witness, drift-jolt test), not a formal proof for every Jolt geometry — same limitation F1_FOLLOWUP states.
- My unsafe-reuse mutant failed 1 lab check vs their 3 because my mutation was narrower (only the `start_heading_rad` line); the counterexample detection itself reproduced exactly.
- One host (M4 Max), one engine build, Jolt only; no renderer, four-view, cross-platform, full `tests/` suite, or export-smoke runs. I did not read other reviews (`REPORT.md`, `review/` untouched).
- **Physics performance gate: not passed and not claimed.** All measured runs in `timed-comparison.json` have `budget_pass:false` (p99 > 4 ms), and my own runtime runs show `eight_car_tick_budget_pass:false` (p99 5.41 ms plain, 4.612 ms patched — one run each, no gate conclusion).

Evidence and logs are preserved under `work/agents/release-resume-jolt-third-review/` (`COMMANDS.md`, `runs/*/output.log`, `source-plain`/`source-patched`/`source-baseline-lab`/`source-mutant`).

## Committed-source recheck

# Scoped final recheck: committed 186ac92 vs b2b3156

Follow-up to the third independent review (`../output.log`), which reviewed
candidate patch SHA-256 `67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab`
against base `1265fc5`. This recheck verifies that the **committed** revision
`186ac92` ("Reduce repeated Jolt follower work") contains exactly the reviewed
candidate's production changes and lab files, using only plain `git archive`
copies under this `final/` directory. No git mutation, no worktree, no agents,
no shared files touched (`/work/` is git-ignored; `git status` clean, no
stashes, HEAD still `186ac92`).

Repo: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`
Godot: `/opt/homebrew/bin/godot` = `4.7.2.stable.official.ed1daf0bf` (matches pin).

## Commands and findings

### 1. Patch identity
- `sha256sum ../candidate-production.patch` =
  `67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab` (22338 bytes) — matches the reviewed SHA.
- `git diff --name-only b2b3156 186ac92` = 11 files: the 7 candidate files
  (`src/race/race_jolt_backend.gd`, `src/race/classic_planner.gd`,
  `tools/race_motion_tick_lab/race_motion_tick_lab.gd`,
  `heading_reuse_lab.gd` (+`.uid`), `heading_reuse_lab_entry.gd` (+`.uid`))
  plus 4 documentation-only files (`docs/STATUS.md`,
  `docs/evidence/jolt-heading-reuse-20261204.md`,
  `review/implementation/jolt-candidate-{glyph,mistral}-20261204.md`).
  No other production code changed.
- `git diff 1265fc5 b2b3156 -- <7 files>` is empty, so the review base and the
  commit parent are identical on all patched paths.

### 2. Per-file content equality (committed vs reviewed candidate)
- For each of the 7 files, `git show 186ac92:<path> | sha256sum` matches the
  candidate manifest's `clean_candidate_sha256` exactly (all 7 MATCH):
  `classic_planner.gd b7bd22c3…`, `race_jolt_backend.gd f1ac5eb3…`,
  `race_motion_tick_lab.gd 1dbf829f…`, `heading_reuse_lab.gd 384fb597…`,
  `heading_reuse_lab.gd.uid e0bedef6…`, `heading_reuse_lab_entry.gd a82ebb23…`,
  `heading_reuse_lab_entry.gd.uid 880f1f3a…`.
- `src/race/race_motion_tick.gd` is byte-identical across `1265fc5`, `b2b3156`,
  `186ac92` (`f271bed3…`) — the patch does not touch it.
- `git archive 1265fc5` + `git apply` of the candidate patch
  (`final/source-candidate-1265fc5`): all 7 resulting files are `cmp`-identical
  to `git archive 186ac92` (`final/source-committed-186ac92`).
- `git diff b2b3156 186ac92 -- <7 files>` (`final/committed-code-lab-186ac92.patch`)
  has numstat identical to the candidate patch per file (26/15, 3/1, 17/0,
  348/0, 1/0, 9/0, 1/0); hunk bodies are identical modulo `@@` header
  annotations and one context-line attribution in `race_motion_tick_lab.gd`
  (resulting files byte-identical). Applying it to a plain `b2b3156` archive
  (`git apply --directory=…` from the repo root) reproduces all 7 files of the
  `186ac92` archive byte-for-byte (`final/source-replayed2`).

### 3. Targeted engine checks on the isolated plain archive of 186ac92
All run with isolated `HOME`/`TMPDIR`/`XDG_*`, `timeout -k 5 900`,
`godot --headless --fixed-fps 60 --path final/source-committed-186ac92 …`
via `final/run_lab.sh` (logs in `final/runs/*/output.log`, driver log
`final/checks.log`):

| check | command (script) | result |
|---|---|---|
| import | `godot --headless --path … --editor --import --quit` | rc=0, 0 engine errors |
| heading reuse lab | `… --script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd` | rc=0, `HEADING_REUSE_SUMMARY cases=38 checks=410 failed=0 pass=true` |
| tick lab | `… --script res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd` | rc=0, `RACE_MOTION_TICK_SUMMARY cases=11 checks=445 failed=0 pass=true` |
| negative control | same + `-- --fail-case=orientation_wall_refusal` | rc=1, `pass=false failed=3` (lab has teeth) |
| drift jolt (real Jolt) | `… --script res://tests/handling/race_drift_jolt.gd` | rc=0 |
| 1500-tick runtime lab | `… --script res://tools/race_backend_runtime_lab/runtime_lab.gd` | rc=0, 54/54 `pass=true`, `eight_car_tick_budget_pass=false`, p99 5.23 ms vs 4.0 ms budget, `performance_claim=false` |

Comparison against the prior review's preserved runs (`../runs/`):
`HEADING_REUSE_CASE` lines (38) identical to `patched-heading`; tick-lab
summary and case lines identical to `patched-ticklab`; fail-case output
identical to `patched-ticklab-failcase`; `JOLT_DRIFT_*` lines identical to both
`patched-driftjolt` and `plain-driftjolt`; runtime summary identical to
`patched-runtime` except p99 (5.23 ms here vs 4.612 ms there — run-to-run
variation, both above the 4 ms budget).

### 4. Hygiene
- `git status`: no tracked changes; `git stash list` empty; HEAD `186ac92`.
- Everything created lives under the git-ignored
  `work/agents/release-resume-jolt-third-review/final/` (archives
  `source-base-b2b3156`, `source-base-1265fc5`, `source-candidate-1265fc5`,
  `source-committed-186ac92`, `source-replayed2`, patch copies, `runs/`,
  `checks.log`, this report). No shared `.godot/` cache touched (each run used
  its own isolated HOME/XDG dirs).

## Verdict

**Match confirmed.** The committed revision `186ac92` vs `b2b3156` carries
exactly the reviewed candidate patch (SHA-256
`67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab`) for all
production changes (`race_jolt_backend.gd`, `classic_planner.gd`) and lab files
(`race_motion_tick_lab.gd` + new `heading_reuse_lab*` + uids), proven by
per-file SHA-256 equality with the candidate manifest and by byte-identical
replay of the committed diff onto a plain `b2b3156` archive. The only extra
files in the commit are documentation (`docs/`, `review/`). Targeted checks on
an isolated plain archive of `186ac92` reproduce the prior review's results
exactly (heading lab 38/410 pass, tick lab 11/445 pass, fail-case rc=1,
drift-jolt identical to baseline, runtime 54/54 pass).

**The 4 ms gate remains open**: `eight_car_tick_budget_pass=false`
(p99 5.23 ms > 4.0 ms budget, `performance_claim=false`), consistent with the
prior review — no performance pass is claimed.
