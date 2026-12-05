Coordinator correction: actual route was Mistral Vibe `zai-glm-5-3-flash`, not the model named by the reviewer. Its finding about other ignored files entering the freeze was reproduced and fixed; this report reviews the pre-fix runner.

# Independent review: bounded Jolt scenario diagnostic (candidate `tools/jolt_scenario_probe`)

- Reviewer model (actual): Mistral Large 4, running as Mistral Vibe agent `resume-jolt-scenario-review-glm`.
- Scope: bounded diagnostic review only, not milestone acceptance.
- Reviewed source: isolated snapshot `/Volumes/.../Roadstorm/work/agents/resume-jolt-scenario-review-glm/source`
  (git `4ccfa0051e080eb14e423bf4557a100219238687`, verified equal to `origin/main`) plus untracked candidate `tools/jolt_scenario_probe/`.
- Constraint compliance: no `/tmp` use, no HOME override, no Git/source mutation, no agents started, no training; all scratch under the
  reviewer's own agent directory.

## 1. Hash verification

All five expected files verified with `shasum -a 256` (re-verified after all runs; unchanged):

| File | Result |
| --- | --- |
| `tools/jolt_scenario_probe/README.md` | `138c1fc6…8deec0` — match |
| `tools/jolt_scenario_probe/jolt_scenario_probe.gd` | `7ae21f44…1c1f4dec3f4` — match |
| `tools/jolt_scenario_probe/run_validation.sh` | `398f15ae…415bbc6d9f02` — match |
| `tools/jolt_scenario_probe/test_runner.sh` | `648cb649…880f95fc8d` — match |
| `tools/jolt_scenario_probe/validate_jolt_scenario_probe.gd` | `2488a913…78c1c77` — match |

Snapshot base: `git rev-parse HEAD` = `origin/main` = `4ccfa0051e080eb14e423bf4557a100219238687`. The candidate directory lives in the
gitignored `work/` area of the shared repo; `git status` shows it untracked/ignored, as described.

## 2. Commands run and results (reviewer's own environment)

1. `shasum -a 256` over the five candidate files: all match (above).
2. `test_runner.sh` (fake engines, private scratch): **11/11 gate tests pass, exit 0**:
   `expected-negative-success`(0), `positive-rejected`(1), `negative-malfunction-rejected`(1, validator rc 7 rejected),
   `negative-wrong-assertions-rejected`(1), `negative-pass-rc1-rejected`(1), `version-whitespace-rejected`(1),
   `version-multiline-rejected`(1), `version-wrong-rejected`(1), `overwrite-rejected`(2), `unsafe-stage-rejected`(`/tmp` stage, 2),
   `source-output-rejected`(2). This suite exercises the real tar staging path; the fake `--import` inspects the staged copy for
   `.git`/`.godot`/`work`/`tools/ci/out` markers (exit 33 if present) — the coordinator's freeze-exclusion regression test reproduced here
   and passed.
3. Real-engine positive run (pinned `/opt/homebrew/bin/godot`, itself verified `4.7.2.stable.official.ed1daf0bf`):
   **exit 0, 107 checks, 0 failures**, 4 cases, all eight bodies moving 3.70-4.49 m over 12 ticks, `backend_last_tick` 11, empty
   diagnostic. Independent confirmation of the coordinator's 107-check claim.
4. Real-engine negative control (`--control trust-logical-only`): validator exits exactly 1, `pass:false`, `failed:4`, and the failure
   set is **exactly** the four intended strings (pose-mismatch + hull-bound for `off_line_after_body_setup` and `off_line_repeat`);
   runner prints `EXPECTED CONTROL FAILURE` and exits 0. Runner gate semantics verified end to end.
5. Evidence artifacts inspected for both real runs (`environment.txt`, `source-sha256.txt`, `run.log`, `summary.json`);
   `source-sha256.txt` identical between the two runs (same frozen bytes). Stage root empty after both runs (cleanup verified).
   Source tree hashes unchanged after all runs.

## 3. Ranked findings

### F1. Freeze exclusion is incomplete relative to `.gitignore` — minor, latent (no current exposure)
`run_validation.sh:111-112` excludes only `./.git`, `./.godot`, `./work`, `./tools/ci/out`. `.gitignore` also excludes `/build/`,
`/dist/`, `/saves/`, `/captures/tmp/`, `__pycache__/`, `*.py[cod]`, `/.env`, `/.env.*`, `.DS_Store`, `.idea/`, `.vscode/`. None of these
exist in this snapshot today (verified by listing and find), so no leak occurred in any run reviewed. But in the shared checkout with other
agents' active work, a future `/.env` (credentials) or build output would be swept into `source.tar`, extracted into the staged copy handed
to Godot import, and hashed into `source-sha256.txt`. The stage is mode 0700 in private scratch, which limits but does not eliminate the
exposure. Recommendation: add these excludes, or refuse to run when `/.env` or large ignored directories exist.
**Verdict: pass for this evidence; changes recommended before pointing the runner at the shared checkout.**

### F2. `timeout` is a GNU-coreutils dependency on macOS — minor
`run_validation.sh:100` uses `timeout -k 5`. Stock macOS has no `timeout`; on this machine it resolves via the Paseo runtime
(`/Volumes/lexar-2tb-2026/Paseo/runtime/bin/timeout`). On a bare macOS the runner dies at the version step with a clear `fatal`
(acceptable failure mode, but an unstated environment assumption). **Verdict: pass; document or detect.**

### F3. Gate-suite failure diagnostics use a wrong directory name — minor, test harness only
`test_runner.sh:79` dumps `$ROOT/${label#*-}/run.log`; e.g. label `negative-malfunction-rejected` yields `malfunction-rejected`, which
never matches the actual output dir (`malfunction`). The `[ -f ]` guard makes it a silent no-op; only failure-reporting richness is lost.
**Verdict: pass; cosmetic fix.**

### F4. "Signaled as a group" claim only partially holds — minor
`run_validation.sh:79-88` kills the child's process group only when the child's pgid equals its pid. Under `/bin/sh` without job control,
background jobs share the script's process group, so the branch almost never fires; the fallback kills the immediate `timeout` child,
which forwards TERM to Godot. Adequate in practice, but the README's "engine processes are ... signaled as a group" slightly overstates.
**Verdict: pass; soften the README claim or use a dedicated process group.**

### F5. Non-ego placement results are recorded but not asserted — minor
`validate_jolt_scenario_probe.gd:58-70` loops production `place_on_route` over all eight bodies and records `observed_all`, but only the
ego pose is compared; non-ego projections are counted, never checked for `ok` or accuracy. Note `race_jolt_backend.gd:179-182` falls back
to `last_safe_transform` and returns `""` on a blocked anchor, so a non-ego fallback would be invisible to the "place_on_route accepts all
eight" check. The all-eight >1 mm motion check still covers body liveness.
**Verdict: pass for a diagnostic; consider asserting non-ego projection status.**

### F6. Geometry limitation is honestly disclosed; the zero measured deltas need careful reading — observation
The probe bakes the complete closed Riviera (measured: 3600.03 m, 1802 frames at 2 m) while the logical route is the fixture's open
1000 m slice at 4 m (251 frames). `geometry_summary()` (jolt_scenario_probe.gd:97-131) interpolates the baked polyline at every 4 m
station and reports `max_centerline_delta_m: 0.0`, `max_heading_delta_deg: 0.0`, `max_width_delta_m: 0.0`, with
`matching_geometry_claimed: false` and an explicit limitation string, asserted in the validator. The zeros are expected, not suspicious:
4 m stations are a subset of the 2 m baked vertices and both derive from the same authored centerline, so at-station interpolation is exact.
What the zeros do **not** quantify is the between-station chord difference (2 m vs 4 m polygons) and the closed-vs-open extent difference;
the summary discloses both qualitatively. **Verdict: pass; no changes required. Do not cite the zero deltas as "geometry matches".**

### F7. Off-line measurement follows production placement and tests meaningful actual 8-car bodies — verified
- Placement is production: `actual_place` calls `bridge.simulation.jolt_backend.place_on_route(...)`
  (`race_jolt_backend.gd:156`), per body, after the committed `LearningEvalLab._arrange_traffic` seam (`learning_eval_lab.gd:163`),
  which writes only logical state; the validator asserts the arrangement advances no clock and moves no body (measured
  `idle_body_max_delta_m: 0.0`, `logical_body_max_delta_m: 0.0` in both real runs).
- The hull-bound arithmetic is internally consistent: `_legal_half_width = (width-1.8)*0.5 - 0.5 = width*0.5 - 1.4`
  (`bridge_transport.gd:199-200`); the off-line requested lateral = legal + 0.8 = `width*0.5 - 0.6`; the production clamp via
  `_road_lateral` = `width*0.5 - 0.9` (`race_simulation.gd:675-677`, `CAR_HALF_WIDTH_M = 0.9` at line 60); measured
  `ego_lateral_error_m = -0.3006` in both real runs, matching the asserted 0.3 m shortfall within the 0.01 m tolerance, with
  `ego_station_error_m = 0.0` and `safe_anchor_matches_body: true`.
- Eight real bodies: setup requires `backend.bodies.size() == 8`, real `global_transform` poses, production `RaceRouteMotion.project`,
  and both clocks advancing by 12 with a real backend result at the final tick. The `all_bodies_moved_over_1mm` metric includes a
  regression check rejecting a listed body at exactly 1 mm.
- Positive-run meaning is bound to frozen bytes: `source-sha256.txt` hashes all production, course, fixture, and probe inputs actually
  used, and `JoltTrainingHost` is confirmed not referenced by any probe dependency (grep over `learning_bridge_lab`, `learning_eval_lab`,
  `learning_pilot`, probe). **Verdict: pass.**

### F8. Runner path safety and cleanup — verified, with two notes
Verified behaviors: `--project` resolved with `cd -P` after argument parsing; `safe_private_path` canonicalizes and requires stage/output
(and TMPDIR/XDG dirs) inside the project's parent and outside the source checkout; `/tmp` stage rejected (exit 2); output inside the source
rejected (exit 2); overwrite/symlink rejected (exit 2) with an atomic `mkdir` claim; `umask 077`; stage removed on all exits including
signals (verified empty after both real runs); TMPDIR/XDG required to be pre-supplied. Two notes:
- Containment is "inside the project's parent directory", not a dedicated private root: with the Roadstorm layout this permits writing
  evidence/stage into sibling directories of the project if the caller points there. Consistent with the documented "task-private" policy,
  but enforcement is against the source checkout, not against siblings. **Minor.**
- A symlink TOCTOU between canonicalization and use is possible in principle; acceptable for a local, opt-in diagnostic. **Minor.**
**Verdict: pass.**

### F9. Exact version pin — verified
`PIN=4.7.2.stable.official.ed1daf0bf` (`run_validation.sh:9`) matches AGENTS.md. Enforcement is byte-exact against a fixture
(`printf '%s\n'` + `cmp`), catching whitespace, multiline, and wrong-version outputs; all three variants rejected in the gate suite, and
the real binary matched exactly. **Verdict: pass.**

### F10. Positive/negative/malformed gates and validation fail paths — verified
Positive requires validator exit 0, a single summary, `pass:true`, `failed:0`, exactly 4 cases each with 8 per-body movements, and no
`ERROR/SCRIPT ERROR/FATAL/USER ERROR/Parse Error/Failed to load script` lines. The negative control additionally requires validator exit
exactly 1 (distinguishing malfunction rc 7 and pass-with-rc-1) and the exact four-string failure set. Missing/duplicate summary, malformed
JSON, import errors, engine-pin mismatch, and empty runs all map to runner failure. All verified by the 11-case gate suite plus both real
runs. Residual gap: the runner greps error patterns only in `import.log`/`validate.log`; warning-level Godot output would not fail the
run, acceptable for a diagnostic. **Verdict: pass.**

### F11. Claims and limitations — verified accurate
The README and summary fields consistently disclaim: diagnostic only, no production fix (`production_fix:false`), no training
(`training:false`), no parity claim (`parity_claim:false`), no matching-geometry claim, no runtime commit claim (hashes only,
`source_identity=frozen content hashes only`), and the repeated off-line seed being a determinism control rather than an independent
sample. I found no overclaim beyond F4's "signaled as a group" nuance. **Verdict: pass.**

## 4. Bottom line

Overall verdict: **pass** for the bounded diagnostic's stated purpose. No changes are required for the evidence reviewed. F1 (freeze
exclusion of `/.env` and build/save dirs) is the one change I would require before this runner is used against the shared, multi-agent
checkout; F2-F5 are low-risk hardening or documentation items.

Verified by my own runs: all five hashes, the 11 fake-engine gate tests (including the freeze-exclusion regression), a real pinned-engine
positive run (exit 0, 107 checks, 0 failures), and a real negative control (exit exactly 1 with exactly the four intended failure strings).
Not verified: nothing material to this review. I did not reuse the coordinator's evidence directories, and I did not evaluate gameplay or
milestone consequences, which the probe itself disclaims.

Reviewer scratch (retained, about 330 KB): `.../resume-jolt-scenario-review-glm/scratch/` — `real-out/` and `real-out-neg/` hold the
evidence from my own runs; gate-test directories were emptied by their own cleanup traps.
