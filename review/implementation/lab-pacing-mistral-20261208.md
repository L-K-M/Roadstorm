# Mistral Large 4 review of race lab pacing and course source checks

## Scope verified
- `candidate.diff` (443 lines, 10 files) was regenerated file-by-file with `git diff --no-index` against `git show 9bc30e8:<path>` and the `source/` snapshot: all changed lines identical for all 10 files — the diff is exactly the change against 9bc30e8.
- 7 Godot labs + `course_content_lab/{validate_source.py, run_tests.sh, README.md}`; the 7 labs match `changed-labs.list` rows 1:1.

## Check 1 — manual ticking still covers intended assertions (7 labs)
- Each lab now calls `root.add_child(world)` **before** `world.set_physics_process(false)` (e.g. `tools/race_world_lab/validate_race_world_lab.gd:50-56`, `tools/controller_input_lab/validate_controller_input.gd:34-41`, same pattern in the other 5), with a settle assertion `_ticks_advanced == 0` (`_check_settled`, race_world_lab:107-111; envelope `_settle_world` returns bool checked at :153; terrain:44; riviera:75; guest probe folds it into `settle_ran_no_tick`). `_ticks_advanced` exists at base (`src/presentation/race_world.gd:223`, incremented at :1506) — no src/ change needed.
- Pacing-dependent assertions were made exact and the arithmetic holds: countdown is 3.0 s × 60 Hz = 180 ticks (`src/race/race_state.gd:54`, :868-873), so controller's 180 manual ticks end exactly at `race_ticks == 0` (check at `validate_controller_input.gd:100-102`); cri's exact `RUN_TICKS + 2 = 122` (`const RUN_TICKS := 120`, `validate_cosmetic_race_integration.gd:11`). Confirmed in controls: `out/B/cri1-fixed/log.txt` shows `race_ticks":122`, `out/C/cri1-fixed/log.txt` shows 124 and fails; C controller fails both "settle frames advance no race tick" and "runtime race is running at race tick 0"; C raceworld settle case fails "got 1/2 expected 0".
- Matrix: A and B all rc=0 (18 rows each, fixed+free), C all rc=1 (16 rows; no organic mutant, consistent with "organic terrain lab keeps live physics"). No lab lost its runtime assertions — B summaries show full check counts with `CHECKS_FAILED=0` (raceworld 212 incl. `settle_frames_run_no_tick` checks:3, env 120, cri1 160, riviera 68).
- Evidence-doc trace-prefix claims verified in logs: `7b75e0fd271e`/`b4060ea8c84e` only in A cri logs, `5e3a244f052b` in both B cri logs.

## Check 2 — finite JSON numeric validation on all inputs
- `tools/course_content_lab/validate_source.py:31-35`: `finite_number` uses exact `type(value) in (int, float)` (rejects bool, since `type(True) is bool`) and `-sys.float_info.max <= value <= sys.float_info.max`, which rejects NaN (comparison false), ±Inf, and 401-digit ints — Python int/float comparison is exact, so `10**400` raises no OverflowError (the old `math.isfinite` path would have).
- Applied to every numeric input in the schema: `finite_vector` (:37-38) for anchor/handle_in/handle_out, plus width_m (:66-69) and bank_deg (:70-73); remaining fields are str/bool/list checked by exact type. Controls at :111-127 cover NaN bank, NaN width, and `10**400` anchor; `gate.log` shows `nonfinite_bank_deg`, `nonfinite_width_m`, `oversized_anchor` all `detected:true`, all six courses `pass:true`, overall `"pass":true`. README:35-40 and run_tests.sh:6-8 document the same.

## Check 3 — summary vs test matrix
- `matrix.log` matches `out/{A,B,C}` statuses exactly (A/B rc=0, C rc=1), matches `changed-labs.list` (7 labs) and the evidence doc (cri0 = cosmetics disabled, guestprec free-rate only, organic unchanged). B lab summaries include the new settle checks with zero failures; gate.log's control routing matches the code's `authoritative_gate` assignments.

Minor, non-blocking notes: race_world_lab appends `settle_case` to the summary JSON only in the setup-ok branch (failure branch still exits nonzero); no other issues found.

**VERDICT: PASS**
