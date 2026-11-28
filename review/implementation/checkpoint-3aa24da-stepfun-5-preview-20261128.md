# Independent checkpoint review: candidate `3aa24da`

- Reviewer model/provider: `step-5-preview` via Pi (`PI_MODEL=step-5-preview`,
  `PI_PROVIDER=stepfun`). I am the second of two independent reviewers; I did
  not read the other reviewer's report.
- Date: 2026-11-28 (UTC).
- Candidate commit: `3aa24da39d66f84b9f5c76f743498d3c3251e3d2` (main head,
  "Record the first M1.7 handling comparison").
- Base commit: `9a038b5` (the previous dual-checkpoint candidate); 14 commits
  in range, reviewed as the four scope areas below.
- Immutable source archive:
  `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/ckpt-3aa24da-stepfun-20261128/source`
  (no `.git`; the parent checkout was used for `git show`/`git diff` history
  only, read-only).
- Verdict: **pass**.

## Capability limits

Text-only reviewer on one pinned local engine (`godot` on PATH,
`4.7.2.stable.official.ed1daf0bf`, macOS ARM64). I made and verify no
audio/visual claims; nothing here establishes timbre, rendered output, real
hardware, controller behavior, or target-platform launches. I could not reach
GitHub, so "PR #4 merged" is verified only through the local linear history
(the PR commits are ancestors of the candidate), not through the GitHub merge
event. I did not re-run the DriveLab (17/5,440), hairpin (47), cosmetic
(15/120) or practice-flow (36) suites; those are in-range claims from
`0ef3cf1`/`36f9adf`/`ccdd232` with recorded reproductions by the `9a038b5`
and PR #4 reviewers, and I rely on those records rather than my own runs. I
did independently re-test the drive-lab cancellation mechanism (finding-free,
see commands).

## Files inspected

Scope area 1 (PR #4): `.github/workflows/zai-code-review.yml`;
`tools/smoke/run_boot_smoke.sh`, `tools/smoke/fault_injection.sh`,
`tools/smoke/README.md`, `docs/SETUP.md`, `tools/drive_lab/run_validation.sh`
(its `7931f50` header change); `review/implementation/pr4-audit-longcat-2-5-20261128.md`,
`review/implementation/pr4-audit-stepfun-5-preview-20261128.md`.

Scope area 2 (M2.1 seam evidence): `tools/road_strip_seam_lab/README.md`,
`validate_road_strip_seam_lab.gd`, `failure_probe.gd`, both new fixtures
(`fixtures/road_strip_seam_tight_arc.json`,
`fixtures/road_strip_seam_closed_loop.json`); `src/course/road_strip_baker.gd`
(`COLLISION_SEAM_POLICY`), `tools/road_strip_lab/validate_road_strip_lab.gd`
(`0ef3cf1` sliver band checks and `300c469` short-seam case),
`tools/road_frame_lab/fixtures/road_frame_closed_loop.json`,
`road_frame_open_rapid_grade.json`, `road_frame_open_banked_bend.json`.

Scope area 3 (OI-02/OI-03): `docs/evidence/oi-02-03-resolution-20261128.md`,
`provenance/PROVIDER_TERMS.md`, `provenance/OPEN_ITEMS.md`,
`provenance/OWNER_AUTHORITY.md`, `licenses/README.md`, `README.md`, all four
quoted snapshots under `provenance/provider_terms/pi-longcat/` and
`pi-stepfun/`.

Scope area 4 (M1.7): `tools/handling_comparison/README.md`,
`run_validation.sh` (all 456 lines), `handling_comparison_lab.gd`,
`handling_comparison_checks.gd`, `failure_probe.gd`,
`validate_handling_comparison.gd`; `src/simulation/arcade_motor.gd`
(`MotorTuning`), `fixtures/handling/{sweeper,hairpin}.json`,
`content/cars/starter/*.json`, `docs/BENCHMARKS.md` (the 5% aim),
`src/simulation/drift_phase_model.gd`.

Records: `docs/STATUS.md`, `docs/IMPLEMENTATION_LOG.md`,
`plan/IMPLEMENTATION.md`, `docs/evidence/m012-checkpoint-9a038b5-decision-20261128.md`.

## Commands actually run and outcomes

Private staging: `work/ckpt-3aa24da-stepfun-review/` (ignored `work/` tree),
plain copy of the archive at `priv/project`, private
`HOME`/`TMPDIR`/`XDG_*`, every engine call bounded by `timeout`. Git was not
mutated (`git status` clean, HEAD still `3aa24da`).

| # | Command (abridged) | Outcome |
| --- | --- | --- |
| 1 | `godot --headless --path <priv> --import --quit-after 1` | rc 0, clean import |
| 2 | `godot --headless --fixed-fps 60 --path <priv> --script res://tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd` | rc 0. `ROAD_STRIP_SEAM_LAB_SUMMARY {"cases":29,"checks":95,"checks_failed":0,...,"total_poses":2968,"total_rays":14840}` — exactly the README/STATUS numbers. Per scenario: global 0/3, banked_bend_fixed 5/16 (690 poses), swept_driving 2/16 (558 poses, 279 ticks/k, 46.5 m translation, min shared-row distance 0.0 m, 278 straddling poses), tight_curvature 6/16 (640 poses, every centre ray hit), rapid_grade 6/11 (15/15 centre rays hit, all `steep_normal`, road-frame 15/15 refused by the upright gate), closed_loop 10/28 (1020 poses; `closed_loop_unsupported` + `flipped_triangle` recorded for the given fixture; rounded loop 50 interior + 2 closure rows per k all supported), harness 0/5 |
| 3 | `godot ... --script res://tools/road_strip_seam_lab/failure_probe.gd` (no `--quit-after 1`) | rc 3, `checks=12 checks_failed=2`, only the two deliberate failures; evidence `fixed_pose_supported_misses=0`, `fixed_pose_bare_misses=115/115`, `swept_supported_misses=0`, `swept_bare_misses=279/279` — exactly the README |
| 4 | `godot ... --script res://tools/road_strip_lab/validate_road_strip_lab.gd` | rc 0, `{"cases":5,"checks":158,"failed":0}` — matches the current STATUS entry (the `0ef3cf1` band assertions plus the `300c469` short-seam cases) |
| 5 | `sh tools/handling_comparison/run_validation.sh --project <priv> --godot $(command -v godot) --lock <priv lock> --runs=10 --timeout 600 --outer-timeout 900 --log ... --summary-out ...` | rc 0 (`PASS`). Validator `CHECKS_TOTAL=111 CHECKS_FAILED=0`, 6 cases (authored_car_mapping 56, sweeper 20, hairpin 20, stock_spread_report 9, drift_controller_gap 3, mapping_refusal_control 3); failure probe rc 3 `pass:false`. Summary JSON: sweeper spread 0.1799232 (Comet 63.5667 s, Sparrow 60.7667 s, Slidewinder 71.7000 s), hairpin spread 0.1819127 (33.5667 / 32.0667 / 37.9000), 10/10 clean runs per car per fixture, worst repeat difference 0.0 s, drift `paired_runs_completed=0/10` with the recorded reason, steady-state speeds 4.482/4.682/3.977 m/s (drag-limited) |
| 6 | `GODOT_BIN=$(command -v godot) sh tools/smoke/run_boot_smoke.sh --project <priv>` (cold archive, no `.godot/`) | rc 0, `[boot-smoke] PASS: M0 shell boots, hands off and loads the DriveLab-backed practice scene` |
| 7 | `GODOT_BIN=... sh tools/smoke/fault_injection.sh` | rc 0, `summary: 8/8 cases behaved as expected`, isolation verified |
| 8 | Same wrapper on a copy with `tools/ci/ci.sh` removed | rc 2, `FAIL: ... has no tools/ci/ci.sh` — the `7931f50` exit-class fix behaves as documented (a wrapper copy whose own tree lacks `ci.sh` exits 2; removing it only from a `--project` target is not caught, which the PR #4 audit recorded as optional F7) |
| 9 | `sh tools/drive_lab/run_validation.sh --godot <fake-godot shim> ...` with `kill -TERM` mid-import (my own cancellation test) | rc 143, zero leftover shim processes (the `sleep` grandchild included), zero leftover `drive-lab-stage.*` directories, `[run-validation] cancelled after reaping engine children`. Also confirmed `timeout` is the process-group leader (PID == PGID), which is what `kill -TERM -- -$engine_pid` in `cancel()` relies on |
| 10 | Ad-hoc GDScript probe: bake the given sharp-cornered closed fixture at 0.5/1/2/3/4 m spacing | `closed_loop_unsupported` then `flipped_triangle` at every one of the five spacings — the seam README's "every tested spacing from 0.5 m to 4.0 m" is true (but see finding 3: the committed lab gates only 2.0 m) |
| 11 | `shasum -a 256` of the four quoted snapshots; verbatim containment check of all 15 quoted clauses (tag-stripped, whitespace-normalized) | All four digests match the evidence record exactly (`5d71fd8d…`, `f650ac7a…`, `fb3e3705…`, `851b8ddd…`). All 15 clauses appear verbatim; the two initial "misses" were tag-stripping whitespace artifacts (the HTML wraps `AI` in a tag) and match once whitespace is normalized |
| 12 | `ruby -ryaml` parse of `.github/workflows/zai-code-review.yml` | YAML parses; the skip step is `if: env.ZAI_API_KEY == ''`, ends `exit 0`, emits `::warning title=GLM 5.3 review unavailable::` plus a step summary that says the missing review is missing, not clean. The unfinished-review step's `steps.review.outcome == 'failure'` cannot fire on a skipped review |
| 13 | `git log --oneline 9a038b5..3aa24da`, `git show --stat` per commit, `git merge-base --is-ancestor 7931f50 3aa24da` | 14 commits, linear (no merge commits); `7931f50` is an ancestor of the candidate, so PR #4's corrected content is on main. `be825d6` touches only `tools/handling_comparison/**`, so the coordinator's "freeze `git archive 281ca4a` + overlay the lab" reproduction equals the candidate tree exactly |

## Scope-area verification

### 1. PR #4 audit fixes and the GLM review workflow

The `7931f50` corrections are present and behave as documented: the missing
`tools/ci/ci.sh` preflight exits 2 (command 8), the `python3` availability
guard and `|| die 2` on both injection heredocs are in `fault_injection.sh`
(suite still 8/8, command 7), and `tools/smoke/README.md`/`docs/SETUP.md` now
describe the private-copy import and the `[boot-smoke] PASS:` marker (command 6
confirms the described behavior). The `846eee4` workflow change is exactly the
described non-blocking behavior with an explicit "not a clean review" warning
(command 12). The recorded dual review (LongCat pass; StepFun changes required
at `606b7d9`, both pass on the scoped `7931f50` recheck) is consistent with the
committed reports, and the recheck's own re-verification of the guard matches
mine.

### 2. M2.1 seam evidence

Every documented number reproduces exactly (commands 2-4). The two honest gaps
are real and correctly bounded in code, not just prose:

- Closed loop: the committed sharp-cornered fixture is refused by the real
  path (`validate_road_strip_seam_lab.gd:577-609` asserts
  `closed_loop_unsupported` and `flipped_triangle`), and
  `_derive_open_table` (`:1044-1062`) is commented as a measurement adapter
  whose "loop-closure row stays a terminal row of the open strip". The
  README's Limits section says the same. No true closed-chunk closure seam is
  claimed.
- Rapid grade: the fixture is a near-vertical wall (knots
  `[0,0,0]` to `[0,6.667,-0.7]`, rise/run ≈ 9.5), so the 15/15 centre-ray hits
  rejected `steep_normal` are a probe-envelope exclusion, and the scenario's
  gate is the raw ray hit. The README states this explicitly and the numbers
  match my run.

The swept scenario really moves the body (direct transform per 60 Hz tick,
documented as not physics-driven) and the lab gates `straddle_pose_count > 0`
and `min_shared_row_distance_m <= 1 mm`, so the zero-miss result is not
vacuous. The `0ef3cf1` sliver-band assertions use lab-local constants
(`OVERLAP_MAX_M`, `OVERLAP_MAX_CHORD_FRACTION`, `OVERLAP_MIN_M` in the
road-strip lab after `300c469`) rather than re-reading the baker's tuning
constants, which keeps the check independent.

### 3. OI-02/OI-03 provenance resolution

All quoted clauses are verbatim against the bounded snapshots and all four
recorded SHA-256 digests match (command 11). The disposition does not
overclaim: the register rows, `OPEN_ITEMS.md`, `OWNER_AUTHORITY.md`,
`licenses/README.md` and the evidence record all repeat that this is project
acceptance of provider-term risk, "not a provider waiver", "not provider
permission", "not a legal determination", record the accepted-revision and
account-applicability residue as unresolved, and commit to replacement through
an eligible route if the four conditions fail. No provider was contacted and
no agreement revision is asserted. `licenses/README.md`'s labeling section
quotes the same clauses (verified) and the root `README.md` disclosure it
relies on exists verbatim at `README.md:4`. OI-01, OI-04 through OI-08, OI-10,
OI-11 and OI-12 remain open, as the STATUS entry says.

### 4. M1.7 handling comparison

The lab passes with exactly the documented 111 checks (command 5) and the
reported spread is honest: it is computed with the `docs/BENCHMARKS.md:32`
formula `(slowest median - fastest median) / fastest median` and reported as
`within_documented_5_percent: false`-valued measurements, never asserted as
met. The absent drift leg is a real, verified gap, not a false pass: I
confirmed independently that `ArcadeMotor.MotorTuning`
(`src/simulation/arcade_motor.gd:78-92`) has no drift yaw/damping fields, that
no `scripted_drift` controller exists anywhere under `src/` or `tools/` (the
fixtures name it with "revision identifier is reserved"), that
`DriftPhaseModel` is not integrated into DriveLab, and that the lab reports
`paired_runs_completed = 0/10` with the reason recorded. The drag-limited
finding is real: steady-state speeds are 3.98-4.68 m/s against 30/18 m/s
entries, so the elapsed times are drag-dominated, and the lab tuned nothing
(the mapping case asserts exact authored field equality). The
`--provisional-profile` equivalence claim I did not run; it follows from the
same drag limit and is low-stakes.

## Ranked actionable findings

No implementation defect was found that breaks a check, and no measured claim
in the four scope areas was false. The findings below are documentation and
record-consistency items; none changes a measurement.

1. **Minor, provenance-record accuracy.** The OI evidence record states that
   the root `README.md` "is outside this work item's owned paths ... so it was
   not modified; the coordinator may add the same labeling-fulfillment
   sentence" (`docs/evidence/oi-02-03-resolution-20261128.md:224-228`), but the
   work item's own source commit `7668aff` modified `README.md` (the
   reviewer-routing sentence plus the AI-labeling pointer). The change itself
   is correct and is what condition (b) depends on, and the STATUS entry
   correctly credits it; only the evidence record's attribution is wrong. Fix:
   correct the "Records updated" paragraph to state that the README pointer
   landed in `7668aff`.
2. **Minor, register consistency (OI-11).** `provenance/OPEN_ITEMS.md:23`
   keeps OI-11 open because the register row "was not corrected here", but
   `7668aff` did correct the row (`provenance/PROVIDER_TERMS.md:45` now reads
   "invoked through Pi with `--provider stepfun --model step-5-preview`"), and
   `OPEN_ITEMS.md:88` declares the notation resolved. The open table, the
   "Not open" note and the 20:56 STATUS entry disagree about OI-11's state.
   The close condition's second half (keep the OpenRouter
   `stepfun/step-5-preview` alternative distinct) is still not visible in the
   row. Fix: close OI-11 in the table or restate what remains open.
3. **Optional improvement.** `tools/road_strip_seam_lab/README.md:101` limits
   the sharp-cornered closed fixture with "refuses it with `flipped_triangle`
   at every tested spacing from 0.5 m to 4.0 m", and the STATUS entry repeats
   "at every spacing tried", but the committed lab gates only
   `SPACING_M := 2.0` (`validate_road_strip_seam_lab.gd:40`). I verified the
   breadth claim myself (command 10), so it is true, but it is not
   regression-covered. Fix: add a spacing sweep to the lab or attribute the
   breadth to a manual probe.
4. **Optional improvement, plan-adjacent.** The `9a038b5` decision and the
   `OPEN_ITEMS.md` close condition for OI-02/OI-03 read "Establish applicable
   output-use permission, labeling compliance and unrestricted dedication
   compatibility, then mark the register VERIFIED or COMPATIBLE-WITH-CONDITIONS".
   The disposition establishes labeling compliance and accepts the residual
   risk on the owner's dated direction, but explicitly does not establish
   output-use permission or unrestricted dedication compatibility. Marking the
   items "resolved" is therefore a coordinator risk-acceptance judgment rather
   than the close condition's evidentiary standard. It is defensible on the
   recorded owner direction and is hedged everywhere, but the release-rights
   gate should still be read as conditional. Related: the STATUS header
   (`docs/STATUS.md:5`) still says "provenance OI-02/OI-03 still record the
   release-rights conflict" and "provider-output release rights ... remain
   open", which contradicts the 20:56 conditional resolution in the same file.
   Fix: update the header sentence to "resolved COMPATIBLE-WITH-CONDITIONS
   with recorded conditions; release clearance remains conditional".
5. **Optional improvement.** `docs/IMPLEMENTATION_LOG.md` stops at the 19:55
   UTC entry; the four newer STATUS entries (PR #4 merge at 20:27, seam
   extension 20:45, OI resolution 20:56, M1.7 21:50) have no interim-log
   lines, breaking the repository's per-batch logging convention.
6. **Optional improvement.** `tools/handling_comparison/run_validation.sh:25`
   defaults `GODOT_BIN` to a coordinator-only path, so the README's documented
   command (no `--godot`) exits 2 from a plain archive with a clear message.
   This matches the drive-lab runner's pattern and fails loudly, but the
   README's Command section could say `--godot`/`ROADSTORM_GODOT` is required
   outside the live repository.

Deferred rather than blocking: the PR #4 audit's optional findings F6 (bash
job-status line on stderr during cancellation, which I also observed in
command 9), F8 and F9 remain open by disposition; they are log noise and
sub-millisecond hardening, not correctness.

## Verdict

**pass.** All four scope areas reproduce their documented measurements
exactly on the pinned engine from a private cold archive; the closed-loop,
rapid-grade, drift-leg and drag-limitation gaps are honestly bounded in both
code and prose; the provenance quotes are verbatim with matching digests and
the disposition does not overclaim. The findings above are record-consistency
and coverage items that do not change any measurement or gate. Whole M0-M9,
M4B, M1.7, M1.8, M2.1, M5.9, M0.2 and the release-rights conditions remain
open, as the candidate's own records state.
