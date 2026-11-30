# Independent checkpoint review: candidate `6acbec5` (LongCat 2.5 via Pi)

- Reviewer model/provider: `LongCat-2.5` through Pi (`PI_MODEL=LongCat-2.5`,
  `PI_PROVIDER=longcat`), session `01a228e5-561d-725e-a1cf-faa8df3ded0f`.
- Date: 2026-11-29 (UTC).
- Candidate: `6acbec5d0d8a77773863c39da093e269421cefaa` ("Record the drafting
  model and measurement"), main head.
- Base: `3aa24da39d66f84b9f5c76f743498d3c3251e3d2`; 25 commits,
  `git diff --stat 3aa24da..6acbec5` = 47 files, +9406/-332.
- Immutable source archive reviewed:
  `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/ckpt-6acbec5-longcat-20261129/source`.
- Verdict: **pass** (no implementation defect confirmed; findings are
  documentation, plan-text and coverage items, ranked below).

## Source identity and method

`diff -r --exclude=.DS_Store` between a fresh `git archive 6acbec5` extraction
and the supplied archive reported no differences (rc 0), so the archive is
byte-for-byte the candidate tree. The archive has no `.git`; `git log`/`git
show`/`git diff` history was read from the parent checkout read-only. Engine
`godot --version` printed `4.7.2.stable.official.ed1daf0bf`, matching
`tools/toolchain/pin/engine.txt`.

All engine calls ran from private copies under the ignored
`work/review-ckpt-6acbec5-longcat/` tree, with private
`HOME`/`TMPDIR`/`XDG_CACHE_HOME`/`XDG_CONFIG_HOME`/`XDG_DATA_HOME`, serialized
with `/usr/bin/lockf -k` on a private lock and bounded with `timeout -k 5`.
No Git command mutated state. One side effect: `tools/drive_lab/run_validation.sh`
staged under the archive's `work/` and left an empty directory; I removed it and
re-verified the archive byte-for-byte afterward (diff rc 0). The only repository
file written by this review is this report.

## Files inspected

Scope area 1 (drift): `src/simulation/arcade_motor.gd`,
`src/laboratory/drive_lab.gd`, `src/simulation/motor_body_adapter.gd`,
`src/data/handling_definition.gd`, `src/data/handling_recipe_mapper.gd`,
`tools/handling_comparison/{README.md,run_validation.sh,handling_comparison_lab.gd,
drift_schedule.gd,failure_probe.gd}`, `tests/handling/pure_motor_entry.gd`,
`content/cars/starter/*.json`, `fixtures/car_recipe/**`,
`tools/data_lab/{validate_data_lab.gd,data_lab_checks.gd}`,
`tools/car_draft_lab/validate_car_draft_lab.gd`,
`docs/evidence/m17-drag-reconciliation-20261128.md`.

Scope area 2 (closed loop): `src/course/road_transport_frame.gd`,
`src/course/road_strip_baker.gd`, `tools/road_frame_lab/{README.md,
road_frame_checks.gd,validate_road_frame_lab.gd,failure_probe.gd,fixtures/*}`,
`tools/road_strip_lab/{README.md,validate_road_strip_lab.gd,failure_probe.gd}`,
`tools/road_strip_seam_lab/{README.md,validate_road_strip_seam_lab.gd,
failure_probe.gd,fixtures/*}`.

Scope area 3 (surge): `src/simulation/arcade_motor.gd`,
`src/laboratory/drive_lab.gd`, `src/simulation/motor_body_adapter.gd`,
`tools/drive_lab/{README.md,drive_lab_driver.gd,drive_lab_checks.gd,run_validation.sh}`,
`tools/handling_comparison/handling_comparison_lab.gd`,
`tests/handling/pure_motor_entry.gd`.

Scope area 4 (drafting): `src/simulation/drafting_model.gd`,
`tools/drafting_lab/{README.md,drafting_lab_driver.gd,drafting_measurement.gd,
validate_drafting_lab.gd,run_validation.sh}`, `content/cars/starter/comet.json`,
`fixtures/handling/draft.json`, `docs/BENCHMARKS.md`.

Also in range: `src/simulation/wall_contact_policy.gd`,
`tools/wall_contact_policy_lab/**`, `docs/STATUS.md`,
`docs/IMPLEMENTATION_LOG.md`, `provenance/OPEN_ITEMS.md`,
`docs/evidence/oi-02-03-resolution-20261128.md`,
`review/implementation/checkpoint-3aa24da-*.md`,
`review/2506a658-428a-4846-ad5d-f0a1c9af0ded.md`.

## Reproductions (exact commands and outcomes)

Private prefix below is `work/review-ckpt-6acbec5-longcat` (`<R>`); `<SRC>` is
the immutable archive, `<P>` is `<R>/project` (private plain copy), `<G>` is
`/opt/homebrew/bin/godot`. Every Godot call used private `HOME`/`TMPDIR`/XDG
and `/usr/bin/lockf -k` on `<R>/godot-test.lock`.

| # | Command (abbreviated) | rc | Outcome |
| --- | --- | --- | --- |
| 1 | `diff -r --exclude=.DS_Store <R>/archive-fresh <SRC>` | 0 | No differences; archive is exactly `git archive 6acbec5`. |
| 2 | `timeout -k 5 300 lockf ... <G> --headless --path <P> --import --quit-after 1` | 0 | Clean import; 0 `ERROR`/`SCRIPT ERROR` lines. |
| 3 | `TMPDIR=<R>/tmp sh <SRC>/tools/handling_comparison/run_validation.sh --project <SRC> --godot <G> --lock <R>/godot-test.lock --runs=3 --timeout 600 --outer-timeout 900 --log <R>/logs/cmp.log --summary-out <R>/logs/cmp.json` | 0 | PASS. 10 cases / 457 checks / 0 failed; probe rc 3, `pass:false`. Per case 68/33/20/20/63/63/89/89/9/3. |
| 4 | `TMPDIR=<R>/tmp sh <SRC>/tools/drafting_lab/run_validation.sh --project <SRC> --godot <G> --private-dir <R>/draft-stage --case=all --timeout 600 --log <R>/logs/draft.log` | 0 | PASS. 10 cases / 299 checks / 0 failed; intentional-failure proof rc nonzero, `pass:false`. |
| 5 | `env HOME=<R>/priv/home TMPDIR=<R>/priv/tmp XDG_*=<R>/priv/* timeout -k 5 600 lockf ... <G> --headless --fixed-fps 60 --path <P> --script res://tools/road_strip_lab/validate_road_strip_lab.gd` | 0 | `ROAD_STRIP_LAB_SUMMARY {"cases":9,"checks":761,"failed":0,"pass":true}`. |
| 6 | Same pattern, `res://tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd` | 0 | 42 cases / 130 checks / 0 failed; `total_poses=4318`, `total_rays=21590`; `closed_chunk_closure` 13/35, 66 interior rows, 5 closure poses per mode per k, bare control 5/5 misses per k. |
| 7 | Same pattern, `res://tools/road_frame_lab/validate_road_frame_lab.gd` | 0 | 8 cases / 2191 checks / 0 failed; `closed_residual_roll_deg=1.192995`, seam position/tangent error 0.0. |
| 8 | `TMPDIR=<R>/tmp sh <SRC>/tools/drive_lab/run_validation.sh --project <SRC> --godot <G> --timeout 600 --log <R>/logs/drive.log` | 0 | PASS. 19 cases / 10948 checks / 0 failed; bad-config 99/99; probe rc 3. Surge case: trigger tick 169, second exit 229, max per-tick grant 0.0499259, speed advantage 0.9664 m/s. |
| 9 | Same pattern, `res://tests/handling/pure_motor_entry.gd` | 0 | `SLICE_SUMMARY {"cases":27,"checks":5508,"failed_cases":0,"pass":true}`. |
| 10 | Same pattern, `res://tools/wall_contact_policy_lab/validate_wall_contact_policy_lab.gd` | 0 | 8 cases / 2587 checks / 0 failed. |
| 11 | Same pattern, `res://tools/road_strip_seam_lab/failure_probe.gd` | 3 | 12 checks / 2 deliberate failures; `fixed_pose_supported_misses=0`, `fixed_pose_bare_misses=115/115`, `swept_supported_misses=0`, `swept_bare_misses=279/279`. |
| 12 | Same pattern, `res://tools/road_strip_lab/failure_probe.gd` | 3 | 2 checks / 1 deliberate failure. |
| 13 | Same pattern, `res://tools/road_frame_lab/failure_probe.gd` | 3 | 2 checks / 1 deliberate failure. |
| 14 | `TMPDIR=<R>/tmp sh <SRC>/tools/data_lab/run_validation.sh --project <P> --godot <G> --private-dir <R>/data-stage --timeout 180 --log <R>/logs/data.log` | 0 | PASS. 805 checks / 0 failed; intentional-failure proof `pass:false`. |
| 15 | `TMPDIR=<R>/tmp sh <SRC>/tools/car_draft_lab/run_validation.sh --project <P> --godot <G> --private-dir <R>/cardraft-stage --timeout 180 --log <R>/logs/cardraft.log` | 0 | PASS. 571 checks / 0 failed; intentional-failure proof `pass:false`. |
| 16 | `CAR_RECIPE_WORK_DIR=<R>/tmp sh <SRC>/tools/car_recipe_schema/run_tests.sh` | 0 | `Ran 98 tests ... OK`. |

Note on the task's suggested commands: `tools/road_strip_lab/run_validation.sh`
does not exist in this candidate (the directory has only `README.md`,
`validate_road_strip_lab.gd`, `failure_probe.gd`), and
`tools/road_strip_seam_lab/` likewise has no runner. I ran those two validators
directly as shown. The drive-lab runner clamps `--timeout` to 120 s with a
printed notice; the run passed under that clamp.

Engine error gate across all logs: 0 unexpected `ERROR`/`SCRIPT ERROR`/`FATAL`/
`Parse Error` lines.

## Verdicts by focus area

| Focus area | Verdict |
| --- | --- |
| 1. Drift | Pass at its stated scope. The kernel blend is exact at endpoints, the mapper carries the authored drift coefficients, DriveLab forwards blend/stability once per committed tick, and the comparison's motor probe reproduces the authored drift/grip yaw-time ratios 1.7143/2.1538/1.1176. The fixture drift/grip elapsed ratios are 0.9982699/1.0/1.0 (sweeper) and 0.9959596 (hairpin), honestly controller-limited. Two documentation defects below. |
| 2. Closed loop | Pass. `build_closed_frame_table` closes the rounded non-planar fixture within tolerance (residual roll 1.193° distributed, seam right/up coincide), refuses the sharp-cornered fixture with `closed_tangent_mismatch`, and `bake_closed_strip` lays out row 0 as the shared closure row with the same sliver policy on every boundary. The true closed-chunk closure-seam scenario measures zero centre misses and zero ungrounded poses at k=1 and k=1024 with a 5/5 no-collision control. |
| 3. Surge | Pass at its stated scope. The pure helper is a C1 smoothstep with a start gate; DriveLab owns the 2 s post-trigger lockout and differences the curve into per-tick grants. The drive-lab oracle reproduces every cumulative grant and the cooldown countdown; the comparison's off/0.5/1.0/1.5 m/s legs reproduce the README numbers exactly and every on/off pair is faster. Runoff and controller limits are disclosed. One plan-text item below (top-speed cap). |
| 4. Drafting | Pass at its stated scope. Geometry (5-20 m, ±10°, 1.5 m), timing (0.7 s qualify, 0.5 s fade, resume), 2% cap and no-stacking all validate; the two-car real-motor measurement closes 0.5219 m at 10 m and 0.5010 m at 20 m, the outside controls show no advantage, and no overtake occurs on the measured course. |

No implementation defect, plan mismatch, or missing-evidence item rises to the
level of requiring changes for this checkpoint. Verdict: **pass** with the
findings below.

## Findings, ranked

### F1. Documentation defect: the handling-comparison README's fourth-run drift paragraph is stale and false

`tools/handling_comparison/README.md:382-387` (introduced by `0acaa9c`, which
inserted the fourth-run section above it) says: "The sweeper drift schedule
matched the grip median exactly for all three cars to the recorded tick; the
hairpin drift schedule was about 0.2% faster ... the measured blend does not
change the motor response".

Both claims are false for this candidate. My run (`logs/cmp.json`) measures
sweeper drift/grip ratios 0.9982699 (Comet), 1.0 (Sparrow), 1.0 (Slidewinder)
and hairpin 0.9959596 for all three; the fourth-run section has no drift table,
so the reader is left with the third-run numbers. The blend does change the
motor response: the drift case's `coefficient_response_beyond_schedule` check
passes with final heading deltas 6.7e-6 to 4.0e-5 rad and velocity deltas
2.0e-4 to 1.2e-3 m/s between the authored and grip-copied tunings, and the
README's own line 16 and Limits say so. Suggested fix: delete or rewrite the
paragraph with the current ratios, or move it back under the third-run section
and drop "the measured blend does not change the motor response".

### F2. Documentation/coverage defect: the README claims a drift/grip ratio gate the code does not implement, and the current candidate could not satisfy it

`tools/handling_comparison/README.md:58-60` says the drift/grip elapsed-time
ratio "must differ from 1.0 by more than one 60 Hz tick of noise for at least
one car on each fixture". The code only records the deviation and the noise
bound (`tools/handling_comparison/handling_comparison_lab.gd:834-840`); no
check consumes them, despite the comment at `:832-833` ("a mapped drift
response must move the ratio beyond it"). Worse, the current candidate could
not pass that gate: my run's sweeper Comet deviation is
`0.0017301038062282892` against a tick noise of
`0.0017301038062283738` (slightly below), and Sparrow/Slidewinder are exactly
1.0. Suggested fix: either implement the gate with the intended tolerance or
reword the README to "per-car deviations and tick-noise bounds are recorded as
measurements" and delete "must differ".

### F3. Plan mismatch (minor, provisional): the design's surge top-speed cap is not implemented

`docs/GAME_DESIGN.md:31` says the surge is "capped at the car's ordinary
upgraded top speed". `src/simulation/arcade_motor.gd:435-436` adds the per-tick
grant with no top-speed cap, `src/laboratory/drive_lab.gd:1966-1999`
(`_advance_surge`) has no cap, and `SurgeTuning` has no cap field. The
measurement is far below top speed (exit speeds ~18-30 m/s against a ~60 m/s
equilibrium), so the cap is not exercised and no README/STATUS text claims it.
Address before M1.3 acceptance, or record the cap as a deferred integration
item.

### F4. Plan/design tension (optional): drafting's "normal maximum-speed allowance" is not enforced

`docs/GAME_DESIGN.md:67` says drafting "cannot stack or exceed the normal
maximum-speed allowance". `src/simulation/drafting_model.gd` reduces drag (which
raises the equilibrium speed by about 1%) and
`tools/drafting_lab/drafting_measurement.gd` `_scaled_tuning` applies it with no
top-speed cap. The historical review `review/2506a658-...md:274-275` proposed
allowing a bounded terminal-speed gain inside the wake, which is what the
implementation does; the design text was not updated. Optional: record the
interpretation so the design and the model agree.

### F5. Documentation gap (optional): DriveLab README does not document the drift case or the new measured totals

`tools/drive_lab/README.md:50` lists `drift_phase_integration`, and line 158
adds an "M1.3 surge wiring" section, but there is no drift-phase section and no
measured 19 cases / 10,948 checks; the measured-results prose stops at 17 cases
/ 5,428 checks (`:308`). The drift ownership is documented in
`src/laboratory/drive_lab.gd:37-73` and in STATUS. Optional.

### F6. Record consistency (optional): IMPLEMENTATION_LOG gap and non-chronological STATUS

`docs/IMPLEMENTATION_LOG.md` stops at `2026-11-28 22:30 UTC`; the six 29
November batches (drift kernel/integration, comparison drift leg, drift
mapping, closed-loop frame, closed strip, surge kernel/wiring/measurement,
drafting) have STATUS entries but no log lines. `docs/STATUS.md` is also not
chronological: the 13:20 entry (`:793`) follows the 14:35 entry (`:792`).
Optional.

### F7. Evidence wording (minor): "no overtake within 500 m" is measured only to ~459 m

`docs/STATUS.md:798` says "no overtake within 500 m". The two-car measurement
runs on the DriveLab 500 m straight but `_course_limit_reached` stops at
`500 - COURSE_END_MARGIN_M` = 460 m minus hull half-length
(`src/laboratory/drive_lab.gd:229,415,1852-1862`). My run's leader station is
458.79 m and the follower 449.32 m, so coverage is ~459 m, not the full 500 m.
The projected catch time at 10 m is 99.3 s, so the conclusion is unaffected.
Suggested fix: reword to the measured distance or extend the course.

### F8. Carried-over optional: seam-lab spacing breadth is not regression-covered

`tools/road_strip_seam_lab/README.md:107` says the sharp-cornered closed
fixture is refused "at every tested spacing from 0.5 m to 4.0 m", but the
committed lab gates only `SPACING_M := 2.0`
(`tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd:43`). The breadth
claim is not covered by the lab. (Same optional finding as the `3aa24da`
StepFun review.)

### F9. Carried-over optional: handling-comparison failure probe is harness-only

`tools/handling_comparison/failure_probe.gd` maps the recipe and records the
drift fields, but its only failing assertion is the deliberate
`yaw_gain_grip == 0.0` check. A systematic error in the elapsed-time or spread
computation would not be caught. The reported numbers were independently
reproduced here (command 3), so this is a coverage gap, not a detected defect.
(Same optional finding as the `3aa24da` LongCat review.)

### F10. Optional: dead public constant

`src/data/handling_recipe_mapper.gd:81` declares `MOTOR_INPUT_PATHS` (now 13
paths) but nothing reads it (`grep` finds only the declaration). Either consume
it in the data lab or remove it.

### F11. Optional, carried over: handling runner scratch default

`tools/handling_comparison/run_validation.sh:251` still stages under
`${TMPDIR:-/tmp}` by default, unlike the other labs. My run set `TMPDIR` to the
ignored work tree, so nothing touched `/tmp`. Convention drift only.

## Capability limits and not verified

- Text-only reviewer on one pinned local engine (`godot`
  `4.7.2.stable.official.ed1daf0bf`, macOS ARM64, external Thunderbolt
  volume). No audio, rendered visual, controller, hardware or target-platform
  claim is verified; the candidate's own audio/visual claims are not checked.
- Full `tools/ci/ci.sh` validate/test/export, `--strict-warnings`,
  `tools/export_smoke`, and hosted GitHub Actions were not run; the focused
  labs, the schema suite and the smoke-relevant probes were.
- Mutation/negative controls that require an altered source tree (the
  `STEER_LEVEL` mutation, the pre-change surge control, the old-source
  closed-frame control) were not re-run; the labs' internal deliberate-failure
  probes and the zero-delta/no-collision controls were.
- The `--provisional-profile` equivalence claim was not run; the default
  `fixture_entry_speed_as_constant_target` profile was.
- The drafting two-car run covers ~459 m of the 500 m straight (F7); the
  projected catch point is a disclosed linear extrapolation, not a simulated
  overtake.
- The surge top-speed cap (F3) and drafting max-speed allowance (F4) are not
  exercised by any measurement.

## Candidate disposition summary

Implementation defects: none confirmed. Plan mismatches: F3 (surge top-speed
cap, minor/provisional) and F4 (drafting max-speed allowance, design-text
tension); neither is exercised by the candidate's measurements and both are
honestly labelled provisional. Optional improvements: F1, F2, F5-F11. Missing
evidence: full CI/export/hosted runs, audio/visual/hardware checks, source
mutants, and the two plan-text items above.

All four focus areas reproduce their documented measurements exactly on the
pinned engine from private copies; the archive is byte-for-byte the candidate;
the closed-loop, surge and drafting limits are disclosed in code and prose.
The two candidate-introduced documentation defects (F1, F2) do not change any
measurement or gate. Verdict: **pass**.
