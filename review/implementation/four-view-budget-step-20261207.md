# StepFun review rounds, four-view RaceWorld budget (J53, 2026-12-07)

## Round 1


Status: complete. Findings are recorded in the requested review order.

## 1. Shadow proxy

- Important: none found. `attach()` validates opaque `BaseMaterial3D` surfaces and a common cull mode before disabling the original (`src/presentation/car_shadow_proxy.gd:31-57`). The identity child inherits the car's animated transform/visibility; vertices, normals, winding and offset indices are preserved (`:72-130`).
- LOD levels are rebuilt at the union of source thresholds, selecting each source surface's last eligible level (`src/presentation/car_shadow_proxy.gd:95-117`). The imported Sparrow mesh contains `lods`; current cars have no per-instance visibility ranges, so the proxy does not change their culling contract.
- Livery duplication precedes attachment and changes only the body material (`src/presentation/car_livery.gd:139-149`), while the path cache shares immutable geometry (`src/presentation/race_world.gd:1074-1088`). Cosmetic damage keeps the old mesh path. Teardown frees proxy nodes; the static cache is bounded by the finite manifest paths/cull modes.
- Minor: there is no focused proxy regression test across all 12 assets, LOD boundaries and refusal cases; the supplied captures sample scenes rather than proving every no-shadow/double-shadow frame.

## 2. Budget definition

- Important: none found. The design caps are "visible triangles/250 draw calls" per view and 900k/650 aggregated (`docs/TECHNICAL_DESIGN.md:181`), with shadows recorded separately (`:189`); `docs/BENCHMARKS.md:78` likewise separates shadow work. Comparing 250/650 with main-pass draws is therefore supported, not a shadow-inclusive reinterpretation.
- The implementation also freezes summed/busiest-view draws with shadows and shadow triangles (`tools/four_view_budget_lab/budget_ceilings.json:8-16`), so the separately recorded shadow work has regression ceilings. HUD canvas draws are also frozen rather than folded into the 3D geometry caps.
- Minor scope note: these are one-car (`car.sparrow`) local-exhibition budgets (`docs/evidence/four-view-budget-20261206.md:29-38`), not measurements of every selectable car or mode.

## 3. Ceilings and guards

- Important: the ceiling checker is fail-open for missing coverage. `check_results()` visits only supplied results and `check_one()` only keys present, so a normal-ceiling `--courses=riviera_run` run, a deleted metric, or an omitted layout cap can pass (`tools/four_view_budget_lab/race_world_budget_ceilings.gd:31-48,75-92`). This contradicts the claimed missing-course/metric refusal (`docs/evidence/four-view-budget-20261206.md:450-453`).
- Important: only renderer and panel size are validated (`tools/four_view_budget_lab/race_world_budget_ceilings.gd:57-74`). The accepted options also permit `--mode=scene`, `--shadows=off` and `--shadow-splits=2` (`tools/four_view_budget_lab/race_world_budget_entry.gd:69-86,125-134`); shadows-off records zero shadow work, and one easy frozen scene can satisfy lap ceilings. The check therefore does not ensure the measured quantity.
- Important: the transparency guard recognizes only uppercase `ALPHA` or `blend_add` (`tools/four_view_budget_lab/race_world_budget_inventory.gd:99-106`), but both course shaders declare `blend_mix` (`src/course/course_look.gd:192,273`). The frozen zero and the evidence's "no transparency" overdraw conclusion are not trustworthy.
- Important: inventory skips nodes not visible at measurement (`tools/four_view_budget_lab/race_world_budget_inventory.gd:28-31`). Riviera's aircraft starts hidden (`src/course/riviera_spectacles.gd:323-327`), so the headless guard omits spectacle content present in the measured laps.
- Important: frozen maxima combine default and alternate sweeps, but the registered four-view check runs only default cameras (`tools/ci/labs.list:424`). Metro's 296 summed draws and 211 busiest-view draws with shadows come from alternate cameras; the registered run measures 276 and 209. A regression confined to the alternate layout can pass.
- The negative controls are real: logs show 8/12 windowed violations and 5/19 inventory violations with exit 1. All 96 ceiling values match the stated 10% formula. The extended runner is headless and checks the expected exit (`tools/ci/ci.sh:2069,2174`).

## 4. Lab measurements and memory

- The lab does instantiate the real `scenes/race.tscn`, builds the local exhibition through `RaceWorld`, and feeds the real `LocalRaceControls` path (`tools/four_view_budget_lab/race_world_budget_lab.gd:123-177`; `tools/four_view_budget_lab/race_world_budget_autopilot.gd:39-78,95-117`).
- Important: paired "main" triangles are taken from the shadow-on frame, while `triangles_off` is recorded and unused (`tools/four_view_budget_lab/race_world_budget_lab.gd:533-545`). Compatibility on/off totals differ on 6-54% of retained ticks, by up to 5,280 triangles. Current maxima happen to match, but the per-tick metric and future triangle guard do not consistently measure the claimed main pass.
- Important: `pass` requires only one sample (`tools/four_view_budget_lab/race_world_budget_lab.gd:730-732`), and `_lap_done()` accepts `max_ticks` or skipped non-active seats (`:395-407`). A one-tick or DNF-truncated run can therefore satisfy the ceilings.
- The memory fix is correct: the streamed fold recomputes all 12 final result files with zero maxima mismatches. The residual growth is from the base probe, not the proxy. Minor: the stated 2.6 KB/tick is the 1,200→5,400 endpoint slope; 2,400→5,400 is 3.84 KB/tick (`docs/evidence/four-view-budget-20261206.md:285-291`).
- No new leak regression is evident: the 25-object exit warning also occurs in the no-proxy `m1` inventory log.

## 5. Evidence accuracy and limits

- Source identity checks out: repository HEAD is `8f8eaf8`, and all 20 files in `fix.diff` are byte-identical between staging and the review tree. The reported 72/60 windowed checks, 109 inventory checks and negative-control failures match the retained logs.
- The pose claim is exact: independent pairing of all 18 sweeps gives 35,955/35,958 equal camera snapshots, with the same three one-step differences (`docs/evidence/four-view-budget-20261206.md:188-191`).
- Pixel-diff logs support the stated counts and noise attribution (`work/agents/four-view-budget/runs/pixdiff/base_vs_after.txt:1-60`; `work/agents/four-view-budget/runs/pixdiff/alt_m1_vs_m2.txt:1-20`). Selected before/after PNGs show no visible proxy change. The "no human reviewed" limitation remains explicit.
- The renderer table reproduces from the frame logs within rounding, including Compatibility's paired draw difference, zero GPU timers and the 16.7 ms Forward+/Mobile ceiling (`docs/evidence/four-view-budget-20261206.md:344-381`). The stated host, lap-count, renderer, mode and human-review limits are otherwise accurate.
- Minor: "main-pass draw and triangle maxima are identical ... on all courses and layouts" is false for alternate cameras: Canyon triangles are 164,894→164,640 and shadow triangles 304,476→304,772; Emerald triangles are 143,790→143,792 (`work/agents/four-view-budget/runs/base/laps4alt/canyon_voltage_4v.log:4`; `work/agents/four-view-budget/runs/after/laps4alt/canyon_voltage_4v.log:4`). The overall worst table is unaffected.
- Minor: alternate shadowless captures are not byte-identical between trees, despite `docs/evidence/four-view-budget-20261206.md:228`; the disclosed animated-scene noise explains the differences.

VERDICT: CHANGES REQUIRED: important ceiling/guard fail-open and measurement findings remain; no important shadow-proxy visual or gameplay defect was found.

## Round 2


Read-only review of `j53-verify2/source`, `fix.diff`, Round 1 evidence and retained logs. No Godot/build/export/network/agent use. `python3 -I` independently parsed all 36 before/after result JSONs; every run is lap mode, its expected layout, `every_seat_lapped`, all seats completed, with exactly two unpaired samples. The three registered check logs report six courses and 72/72/60 checks, no violations.

- (a) Resolved. `frozen_layout()` requires the run block, two-element panel array, nonempty course map, all eight metrics and design caps equal to constants; `check_results()` rejects missing/extra/duplicate courses, other layouts, failed/unmeasured results and renderer/panel/settings mismatches (`tools/four_view_budget_lab/race_world_budget_ceilings.gd:58-226`). Registered rows require all courses and `"courses":6` (`tools/ci/labs.list:446-448`); the retained headless log reports 105 cases/224 checks passing, and the real Riviera-only log fails for the other five courses. Metric values and caps are integer-coerced; malformed nonnumeric values fail closed.
- (b) Resolved. `run_settings()` records mode, seats/car, batching/cap, warmup, shadows/pairing/splits, requested/effective cameras, rear-view timing, stagger/deadzone, backend and debris (`race_world_budget_lab.gd:164-178`). The entry compares the planned settings before rendering and each completed result afterward (`race_world_budget_entry.gd:176-190,227-232`); the retained headless refusal names all seven changed settings. No legitimate default registration is wrongly refused: all three real check logs pass.
- (c) Refutation accepted, guard improved. Both course shaders use `blend_mix, depth_draw_opaque` and never access ALPHA (`src/course/course_look.gd:190-268,271-273`), so blend mode alone does not imply transparency. The classifier now checks ALPHA/scissor/hash, screen/depth reads, non-mix/premul blending, BaseMaterial flags, overlays/next passes and instance fades (`race_world_budget_inventory.gd:154-205`); retained controls pass and all measured inventories are zero.
- (d) Resolved. `measure()` traverses all geometry without an ownership filter (`race_world_budget_inventory.gd:52-53`); `_count_geometry()` counts hidden instances and reports hidden triangles/copies (`:76-117`). This includes Riviera's initially hidden aircraft; end-of-lap inventories are also recorded.
- (e) Resolved. `LAYOUTS` defines four-view default, alternate and one-view separately (`race_world_budget_lab.gd:73-77`), each has its own frozen run block/course maxima and a six-course registered row (`tools/ci/labs.list:446-448`). Alternate Metro's 296 main draws now have their own ceiling/run rather than sharing a default-only check.
- (f) Resolved. Paired `_sample()` takes draws, objects and triangles from the shadowless record, retaining shadow-frame triangles separately (`race_world_budget_lab.gd:593-624`); shadow-on unpaired samples produce -1 (`:611-615`). Refrozen alternate Alpine/Canyon/Emerald values match the shadowless evidence.
- (g) Resolved for the reported truncation. `_incomplete_reason()` requires samples, every-seat completion and at most two unpaired samples (`:862-876`); `result()` fails on errors and the checker revalidates completion. The retained 1,500-tick six-course run fails every course and exits through the failed ceiling summary.

New important issue: run completion is still not robust against an empty/short seat set. `_lap_done()` loops over `race._participant_for_slot` and, when that map is empty, sets `finished_reason = "every_seat_lapped"` (`race_world_budget_lab.gd:462-467`). `_incomplete_reason()` then iterates the likewise empty `_seat_completion()` list and checks only sample count, so a map lost after setup can pass. The ceiling checker rejects a zero-seat report (`race_world_budget_ceilings.gd:200-205`), but the lab's standalone `pass`/exit status does not; this is a residual fail-open in the fix's claimed acceptance invariant.

Minor: the planned-run guard deliberately cannot know backend/debris/effective camera values before setup (`race_world_budget_ceilings.gd:38-40,108-109`); those are correctly checked afterward, so a wrong-backend run is wasted work, not a false acceptance. Shader `#include` and unknown material types are conservatively transparent, while a next-pass chain over 16 links is silently truncated (`race_world_budget_inventory.gd:154-168`), a theoretical miss rather than a current-content problem.

Evidence limits: retained logs support the worker's counts, but I did not rerun Godot or independently verify engine-source behavior; the blend_mix refutation relies on the cited renderer rules plus the inspected shader source. No new rendering/measurement regression found.

VERDICT: CHANGES REQUIRED: (a)-(g) are resolved or validly refuted, but the empty-participant-map completion fail-open remains important.

## Round 3


- important: `tools/four_view_budget_lab/race_world_budget_lab.gd:898-903` returns success for SCENE before calling `_seat_set_error()`. `setup()` validates only the initial map (`:211-214`), and scene runs never call `_lap_done()`. A map corrupted after replay can therefore still produce `pass:true` (`:823-825`) and entry exit 0 (`tools/four_view_budget_lab/race_world_budget_entry.gd:213,226-234`). The new control only exercises LAP mode (`tools/four_view_budget_lab/validate_lap_completion.gd:76-85`), so the round-2 invariant remains open for scene results.

Checks:
- Seat expectations are correct: `four_view` and `four_view_alt` require slots `[0, 1, 2, 3]`; `one_view` requires `[0]` (`race_world_budget_lab.gd:74-78,482-492`).
- The negative control calls the real `_lap_done()`, `_seat_completion()` and `_incomplete_reason()` paths. The retained before-fix log fails 8 of 18 checks with `pass:false`; the after-fix log passes 6 cases and 18 checks.
- `tools/ci/labs.list:323` expects exit 0 and an anchored marker requiring positive case/check counts, `failed:0`, empty failures and `pass:true`; CI also rejects engine errors for expected-exit-0 labs (`tools/ci/ci.sh:2279-2303`).
- The 17-link control is correct: 16 materials are inspected, and a remaining 17th makes `material_pass()` transparent (`race_world_budget_inventory.gd:154-168`; `race_world_budget_inventory_check.gd:162,181-188`). The retained inventory log passes 143 checks.
- No delta regression found in items (a)-(f). Item (g) is strengthened for LAP mode but retains the SCENE gap above.

Evidence limits: read-only static review of the supplied tree, diff, evidence and retained logs. No Godot, builds, network or agents were used.

VERDICT: CHANGES REQUIRED: scene-mode seat-map validation still fails open after setup.
