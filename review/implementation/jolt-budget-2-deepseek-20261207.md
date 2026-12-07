# DeepSeek v4 pro review rounds, Jolt tick budget round 2 (2026-12-07)

## Round 1

## Findings

- minor — src/race/race_motion_tick.gd:512-532 `_matching_refused_final`: the
  `body`/`hull_shape`/`tick_start_transform`/`start_heading_rad` comparisons are
  vacuous. `_refused_final_items` holds `_Prepared.input` references to the same
  `CarInput` objects the backend mutates in place (`race_jolt_backend.gd:614-618`,
  `656-661`), so `previous.input` and the current `car` are one object and those
  four checks always pass. Reuse safety actually rests on the resolver-outcome
  comparison (travel/correction/final_heading), the `final_planned` flag, and the
  invariant that only the refused car's input is mutated (its `final_planned` is
  false, so it is never reused). Correct today and backed by matching traces, but
  fragile: a future caller that clones `CarInput`s or mutates a non-failed car's
  pose/heading would reuse stale slide legs.

- minor — src/race/race_motion_tick.gd:190-202: the reuse contract comment
  ("body, pose, hull or proposed transform differs is planned again") is
  inaccurate. `proposed_transform`/`proposed_heading_rad` are never compared (they
  need not be: the legs derive from the resolver outcome, not the proposal), and
  the body/pose/hull checks are vacuous per the finding above.

- minor — tools/jolt_budget_lab/run_budget_table.sh:1574,1596,1610: `eval
  "tree_$name=\$dir"` / `eval "src=\$tree_$name"` re-expand the unvalidated tree
  `dir`, so a path containing spaces or shell metacharacters breaks or injects
  commands. `name` is validated, `dir` is not. Operator-supplied input, low
  severity, but indirection or arrays would be safer.

- minor — tools/jolt_budget_lab/run_budget_table.sh:1612: `rm -rf "$dst"` under an
  unvalidated `--out` (e.g. `--out /` deletes `/trees/<name>`); the path is quoted
  but the parent is not guarded.

- minor — tools/jolt_budget_lab/run_budget_table.sh:1624,1645: depends on
  non-POSIX `timeout` and macOS `sysctl -n vm.loadavg`; fine on this host (brew),
  not portable.

## Verification notes

- `_emit_apart` (src/simulation/car_car_resolver.gd:815) replicates `_sweep_pair`'s
  cheap reject and `_end_overlaps`' height/circle rejects with identical arithmetic
  on identical values; it fires only when every enabled pair is both sweep-rejected
  and end-overlap-rejected, which is exactly when the full solve produces no contact
  and no overlap. Outcome fields match `_emit`'s unmoved output (`needs_recovery`
  uses `0.0 > recovery_overlap_m`, matching `residual == 0`). Non-finite/duplicate/
  non-Participant/`>MAX_PARTICIPANTS` inputs return false and fall through to
  `_build_bodies` refusal, never a silent skip. `_accept` witness validation runs on
  both paths.
- `_correct_positions` (src/simulation/car_car_resolver.gd:1856) merged scan: the
  `depth > contact_slop_m` filter is exactly `_end_overlaps(..., contact_slop_m)`'s
  `depth > minimum_depth` condition in the same physical order; the residual report
  reuses the same scan only when no body moved in between. Bit-identical.
- Lab tools/car_car_resolver_lab/validate_no_contact_shortcut.gd: `ReferenceResolver`
  restores the verbatim `6cdd07a` two-scan `_correct_positions` and disables the
  shortcut. 1409 checks = 1200 random + 200 boundary + 6 edge `_compare` calls + 3
  final `_check`s; boundary fields sit at the swept-circle equality, and sign-of-zero
  is covered by `_outcome_bytes`/digest. Count matches the evidence.
- Profiler counters (race_tick_profiler.gd; race_jolt_backend.gd:634,643) are
  null-guarded and never touch race state. `Status.keys()` returns a name array
  (confirmed via src/data/definition_identity.gd:100-103), so `status_names[int]` in
  the lab is correct.
- No staggered-planning code remains in `src/`; `race_simulation.gd` is unchanged (the
  "5 Hz" references are the pre-existing synchronized cadence).
- Evidence accuracy: 1409 checks and 43+1 lab rows match the diff; the 4 ms p99 miss
  is stated plainly and summarize_table.py reports per-run p99/range/worst with no
  cherry-picking or stall averaging.

VERDICT: PASS

## Round 2

## Findings

No important findings.

- minor — src/race/race_motion_tick.gd:547-555: `_final_leg_key` covers every input the
  reused legs depend on. `_plan_slide_leg` (race_world_physics.gd:368) consumes only the
  body RID, `hull_shape` (size), `world_config`, the `from` transform, motion and basis;
  all are captured except `world_config` and static geometry, which the reuse contract
  (race_motion_tick.gd:193-206) declares unchanged within a tick. BoxShape3D `margin` is
  not captured, but no caller mutates shape geometry; the initial-plan reuse is the same.

- minor — tools/jolt_budget_lab/run_budget_table.sh:103,132,153: `ls -A --` and `timeout`
  are GNU-isms. Not portable to a bare macOS without coreutils, while `loadavg()`
  (line 111) carries a macOS fallback implying both platforms. Fine on the Linux dev host
  and this Mac (coreutils present).

- minor — tools/jolt_budget_lab/summarize_table.py:23: the log-name regex permits `-` in
  tree names while run_budget_table.sh restricts to `[a-z0-9_]`; never triggered.

- minor — runs/r1/final_reuse_lab_entry-after-fix.log is an intermediate run (48 checks,
  2 failed: signed-zero variants still matched). Unreferenced by the evidence but sits
  beside the passing logs and could be misread as a final result.

## Recheck

- Final-leg key: taken at refusal in `_keep_refused_final` (race_motion_tick.gd:521-525)
  before `tick()` returns, so the backend's in-place CarInput edits cannot reach it.
  Bytewise `var_to_bytes` is correct: signed zero differs, NaN is bit-compared
  deterministically, and the resolver refuses non-finite inputs before any outcome exists.
  Reuse is per-tick: race_jolt_backend.gd:542 enables, :351-353 disables and clears.

- final_reuse_lab: fails on the old matcher and passes now, confirmed in r1 logs. Old
  matcher (final-reuse-on-unfixed.log): 6 cases, 48 checks, 10 failed, including
  `pose_shift ... final travel differs by 0.500000 m` (stale legs reused) and signed-zero
  variants matching. Fixed tree (final-reuse-after-fix-2.log): 6 cases, 50 checks, 0
  failed. Reuse vs fresh is compared byte for byte via `var_to_bytes(_result_fingerprint)`.

- Shortcut lab: `ReferenceResolver` is the verbatim two-scan `_correct_positions` with the
  shortcut disabled; `_compare` checks ok/reason/digest/outcome-bytes and (when captured)
  the response-trace digest. Vertical fields (400) and 64 two-car height cases assert the
  path via `_check(took == ...)` and match the frozen path. Mutation logs drop_swept 54,
  drop_end 0, drop_height 0, height_strict 0, drop_both 485, matching the evidence.

- run_budget_table.sh / summarize_table.py: no `eval`; names, dirs and options validated;
  `--out` must be new/empty (line 103-104); extra args reach the lab as `"$@"`. p99 is
  honest: `_percentile` uses sorted[ceil(0.99 n)-1] (jolt_budget_lab.gd:456-459), and the
  summary prints per-run p99, mean, range and worst without declaring a false pass.

- Evidence accuracy: shortcut counts (698/170/474, 427 contact fields, 12 pair contacts),
  the mutation table, the trace_sha256 digests and the counting-copy counts
  (shortcut_hits 529/409/85; slide_reuse 13 Alpine / 2 Stormpeak; 10918+13=10931,
  11249+2=11251) all match the r1 logs.

- Round 1: all important findings are fixed or refuted (the vertical-sweep concern is the
  coordinator-refuted misreading: the swept-circle reject runs first, so an XZ-overlapping
  pair never reaches the end-pose test). Only the `timeout`/`ls --` nit above remains.

VERDICT: PASS
