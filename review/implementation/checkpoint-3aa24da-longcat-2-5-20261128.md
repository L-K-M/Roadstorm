# Independent checkpoint review: candidate `3aa24da` (LongCat 2.5 via Pi)

- Reviewer model/provider: `LongCat-2.5` through Pi (`PI_MODEL=LongCat-2.5`,
  `PI_PROVIDER=longcat`, reasoning level `medium`).
- Session: `01a22426-f7ca-772d-9f63-2421c1a0ab2a`.
- Date: 2026-11-28 (UTC).
- Candidate: `3aa24da39d66f84b9f5c76f743498d3c3251e3d2` ("Record the first M1.7
  handling comparison"), main head.
- Base: `9a038b5a8708d38785403ca2520496fbe24f8a69`.
- Scope: 14 commits, `git diff --stat 9a038b5..3aa24da` = 42 files,
  +4926/-332.
- Immutable source archive reviewed:
  `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/ckpt-3aa24da-longcat-20261128/source`.

## Source identity and method

`diff -r --exclude=.DS_Store` between a fresh `git archive 3aa24da` extraction
and the supplied archive reported no differences, so the archive is byte-for-byte
the candidate tree. The live checkout was not used for measurement.

## Files inspected

- Workflows: `.github/workflows/zai-code-review.yml`, `.github/workflows/ci.yml`.
- Seam lab: `tools/road_strip_seam_lab/README.md`, `validate_road_strip_seam_lab.gd`,
  `failure_probe.gd`, both new fixtures; supporting `src/simulation/ground_support_probe.gd`.
- Handling lab: `tools/handling_comparison/README.md`, `run_validation.sh`,
  `handling_comparison_lab.gd`, `handling_comparison_checks.gd`,
  `validate_handling_comparison.gd`, `failure_probe.gd`; `fixtures/handling/{sweeper,hairpin}.json`;
  `content/cars/starter/{comet,sparrow,slidewinder}.json`; `src/simulation/arcade_motor.gd`;
  `src/data/handling_recipe_mapper.gd`; `docs/BENCHMARKS.md`.
- Provenance: `docs/evidence/oi-02-03-resolution-20261128.md`,
  `provenance/PROVIDER_TERMS.md`, `OPEN_ITEMS.md`, `OWNER_AUTHORITY.md`,
  `licenses/README.md`, `README.md`, and all four provider snapshots under
  `provenance/provider_terms/`.
- Prior evidence checked for continuity: `review/implementation/pr4-audit-*.md`,
  `m012-checkpoint-*-9a038b5.md`, `docs/evidence/m012-checkpoint-9a038b5-decision-20261128.md`.
- Earlier in-range fixes spot-checked: `tools/road_strip_lab/validate_road_strip_lab.gd`,
  `tools/road_strip_lab/README.md`, `src/course/road_strip_baker.gd`,
  `tools/smoke/{run_boot_smoke.sh,fault_injection.sh,README.md}`, `docs/SETUP.md`,
  `tools/{drive_lab,practice_flow_lab,calibration_hairpin_physical_lab}` runners.

Engine: `godot --version` printed `4.7.2.stable.official.ed1daf0bf` (rc 0),
matching `tools/toolchain/pin/engine.txt`. All engine calls ran from a private
copy at `work/review-ckpt-3aa24da-longcat/project` under the ignored `work/`
tree, with private `HOME`/`TMPDIR`/`XDG_CACHE_HOME`/`XDG_CONFIG_HOME`/
`XDG_DATA_HOME`, serialized with `/usr/bin/lockf -k` on a private lock and
bounded with `timeout -k 5`. No Git command mutated state; the only repository
file written is this report.

## Verdicts by focus area

| Focus area | Verdict |
| --- | --- |
| PR #4 audit fixes and merge, follow-up GLM workflow change | Pass. Merge is an ancestor of main; `actionlint` clean; the eight-case fault suite passed 8/8 locally; the unavailable-key step now exits 0 with a warning and an explicit "missing, not clean" summary. |
| M2.1 seam evidence (`tools/road_strip_seam_lab/**`) | Pass at its stated scope. Validator reproduced exactly `cases=29 checks=95 failed=0`, 2968 poses / 14840 rays; probe exited 3 with exactly two deliberate failures. Closed-loop and rapid-grade limits are disclosed honestly. Two clarity notes below. |
| OI-02/OI-03 provenance resolution | Pass. All ten quoted clauses are present verbatim in the captured snapshots; all four snapshot SHA-256 digests match the recorded values; the disposition consistently disclaims waiver, permission and legal determination. |
| M1.7 handling comparison (`tools/handling_comparison/**`) | Pass as a bounded first grip-line measurement. Runner passed with `CHECKS_TOTAL=111 CHECKS_FAILED=0`, probe rc 3; the 17.99% / 18.19% spreads and drag-limited finding reproduce exactly; the drift leg is honestly absent. One runner hardening note and one coverage note below. |

No implementation defect, plan mismatch, or missing-evidence item rises to the
level of requiring changes. Verdict: **pass** with the minor findings below.

## Reproductions (exact commands and outcomes)

Private staging prefix below is `work/review-ckpt-3aa24da-longcat`; `<G>` is
`/opt/homebrew/bin/godot`, `<P>` is the private project copy.

| # | Command (abbreviated) | rc | Outcome |
| --- | --- | --- | --- |
| 1 | `shasum -a 256` of the four provider snapshots | 0 | Digests equal the four recorded values in `docs/evidence/oi-02-03-resolution-20261128.md`. |
| 2 | Tag-stripped text search of the snapshots for all quoted clauses | 0 | LongCat §II.4, §VI.2, §4.2, §4.3, §3.3 (three bullets); StepFun §1.1.6, §5.2, §5.3, §2.2.4, management rule (二): all FOUND after whitespace normalization. The raw HTML splits some words across tags, so plain substring search needs the normalization. |
| 3 | `timeout -k 5 300 lockf ... godot --headless --path <P> --import --quit-after 1` | 0 | Import clean; error gate 0. |
| 4 | seam validator (`validate_road_strip_seam_lab.gd`) | 0 | `cases=29 checks=95 failed=0`, `total_poses=2968`, `total_rays=14840`; scenario lines global 3, banked 16, swept 16, tight 16, rapid 11, closed 28, harness 5; all README table numbers match. Error gate 0. |
| 5 | seam failure probe (`failure_probe.gd`, no `--quit-after`) | 3 | `checks=12 failed=2`; `fixed_pose_supported_misses=0`, `fixed_pose_bare_misses=115/115`, `swept_supported_misses=0`, `swept_supported_ungrounded=0`, `swept_bare_misses=279/279`. Error gate 0. |
| 6 | road-strip validator (`validate_road_strip_lab.gd`) | 0 | `cases=5 checks=158 failed=0`. Error gate 0. |
| 7 | road-strip failure probe | 3 | `checks=2 failed=1`. |
| 8 | `GODOT_BIN=godot sh tools/smoke/fault_injection.sh` | 0 | `summary: 8/8 cases behaved as expected`; expected exit codes and diagnostics matched; isolation verified. 44 s. |
| 9 | `sh tools/handling_comparison/run_validation.sh --runs=10 --timeout 600 --outer-timeout 900` | 0 | `CHECKS_TOTAL=111 CHECKS_FAILED=0`; failure probe rc 3, `pass:false`; 10/10 clean runs per car per fixture; sweeper spread `0.179923`, hairpin `0.181913`; medians Comet 63.5667 / Sparrow 60.7667 / Slidewinder 71.7000 and 33.5667 / 32.0667 / 37.9000; `paired_runs_completed=0` with reason; deterministic repeats. |
| 10 | Same runner `--runs=3 --provisional-profile` | 0 | 111/0; final steady speeds unchanged (4.482 / 4.682 / 3.977 m/s), medians within 0.05 s, confirming the README profile claim. |
| 11 | Scratch script computing the rapid-grade interior road-normal up-dot | 0 | `MAX_UP_DOT 0.108618`; README says "about 0.11". Accurate. |
| 12 | `actionlint .github/workflows/zai-code-review.yml .github/workflows/ci.yml` | 0 | No findings. |
| 13 | `sh -n` on the changed shell runners; `shellcheck -s sh` | 0 | Parse clean; shellcheck only SC1007/SC2016/SC2329/SC2086 informational items. |

Engine error gate across `logs/*.log` and `logs/*.out`: 0 unexpected hits. The
four `ERROR:` lines in `fault-injection.log` are the deliberately injected
faults the harness reports, not hidden gate misses. Godot's `ObjectDB instances
were leaked at exit` warning is outside the gate.

Analytic cross-check of the drag-limited claim: with the authored coefficients,
motor equilibrium solves `accel(v) = drag_rolling + drag_aerodynamic * v^2` at
about 4.0 to 4.7 m/s for the three cars (Comet 0.013 + 0.35 v^2, Sparrow
0.012 + 0.30 v^2, Slidewinder 0.015 + 0.40 v^2 against their curves), matching
the measured final speeds.

## Findings, ranked

### F1. Minor documentation defect: garbled, duplicated `docs/STATUS.md` entry

`docs/STATUS.md:787` is one paragraph concatenated with a second copy of itself
without a separator: it reads "... Sweeper stock spread **17.99At 21:50 UTC on
28 November, ...". The complete text appears again later in the same line, so no
fact is lost, but the entry is malformed and was introduced by the candidate
head commit `3aa24da`. `git show 3aa24da -- docs/STATUS.md` shows the same
join. Suggested fix: split the truncated first copy from the intact second copy
and restore the intended bold span around `17.99%`. Impact is presentation only;
all underlying numbers were independently reproduced (command 9).

### F2. Minor hardening: handling runner signals a PID read from a file without ownership proof

`tools/handling_comparison/run_validation.sh:168` `stop_exact_child` acts on
`$stage/godot.pid` after only `kill -0`, and `cleanup` (`:259`, trap `:266`)
calls it on every EXIT, including normal completion after the last Godot has
already been reaped. If that PID was recycled before cleanup, an unrelated
process receives TERM/KILL. The earlier checkpoint fixed exactly this pattern in
the hairpin runner with `wrapper_pid_is_ours` (alive, direct child, recorded
command line), landed in `0ef3cf1`; the new runner does not carry that guard.
This is a theoretical race, not an observed failure; command 9 and 10 left no
stray processes. Suggested fix: verify the PID is still a live child running the
recorded engine command before signalling, or clear the record once the call is
reaped.

### F3. Minor consistency: handling runner stages scratch under `${TMPDIR:-/tmp}`

`tools/handling_comparison/run_validation.sh:251` creates the stage with
`mktemp -d "${TMPDIR:-/tmp}/handling-comparison-lab-stage.XXXXXX"`. The other
runners moved project scratch to the repository's ignored `work/` tree and the
drive-lab README states project scratch never belongs under `/var` or `/tmp`.
The handling README does not claim otherwise, so this is convention drift rather
than a documentation contradiction. It does not touch the live checkout's
`.godot` cache. Suggested fix: stage under `$PROJECT/work/` like the other labs.

### F4. Coverage, optional: the handling failure probe is harness-only

`tools/handling_comparison/failure_probe.gd:66` proves only that one deliberately
false equality fails the run. It does not mutate any timing, spread or mapping
input, so a systematic error in the elapsed-time or spread computation would not
be caught by the probe. The reported numbers were independently reproduced here
(command 9, 10), so this is a coverage gap, not a detected defect. A coefficient
mutant or a deliberately wrong spread assertion would close it.

### F5. Documentation clarity, optional: closed-loop and rapid-grade rows can be misread

`tools/road_strip_seam_lab/README.md` honestly states in Limits (`:95-104`) that
the loop-closure row is a terminal row of a derived open bake, not a true
closed-chunk shared row, and that rapid-grade gates a raw centre-ray hit rather
than legal support. The scenario table and `docs/STATUS.md:783` still summarize
both as "zero centre misses and zero ungrounded poses", which is literally true
but could be read as seam-support evidence on those fixtures. Suggested fix: mark
those two rows as geometric-only in the table. No code change needed.

### F6. Documentation consistency, optional: stale `docs/STATUS.md` header line

`docs/STATUS.md:5` still says "provenance OI-02/OI-03 still record the
release-rights conflict" and lists provider-output release rights as open. That
is broadly consistent with the conditional disposition and its recorded residue,
but a reader may take it as unresolved while the later entries say
`COMPATIBLE-WITH-CONDITIONS`. Suggested fix: refresh the header sentence to name
the 2026-11-28 conditional disposition and residue.

## Capability limits and not verified

- Hosted GitHub Actions was not executed. The unavailable-key branch of
  `zai-code-review.yml` was read and linted, not run; its `exit 0` plus warning
  and step summary are as written.
- Full `tools/ci/ci.sh` validate/test/export and `--strict-warnings` were not
  run; the focused labs and smoke suite were.
- No uncorrected-source negative control for the seam remedy was run; the
  failure probe's no-collision-stage halves provide the internal contrast.
- Text-only review: audio output, rendered visuals, real controllers and target
  platform launches were not verified.
- Timing counts are from this host on an external Thunderbolt volume, not
  `ubuntu-latest`.
- The U.S. Copyright Office reference is recorded as a URL in
  `provenance/PROVIDER_TERMS.md:89`, not as a digest-pinned snapshot; I verified
  the provider-term quotes and digests, not the government report itself.

## Candidate disposition summary

Implementation defects: none confirmed. Plan mismatches: none confirmed; the
routing and supplementary-review changes match `plan/IMPLEMENTATION.md` and the
owner's standing notes. Optional improvements: F2-F6. Missing evidence: hosted CI
and perceptual/hardware checks, as listed above. The one confirmed candidate
defect (F1) is minor and documentation-only.
