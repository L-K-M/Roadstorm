Reviewer route: Mistral Vibe CLI, model `mistral-large-4-0-3`.

# Independent review: Jolt pre-advance ranking-reuse candidate

- Review ID: resume-jolt-ranking-review-mistral
- Reviewer/model: Mistral Vibe CLI running `mistral-large-4-0-3` (Mistral Large 4), per the session process invocation. No other model was consulted; no subagents were spawned.
- Date: 2026-12-05 (UTC 2026-12-05T09:14Z)
- Reviewed baseline: archive commit `c70d516179597d7d11caa6efa0b64c7bbf64c41f` ("Record scenario validation and watchdog gap"), plus the modified race scripts and `tools/jolt_ranking_reuse_lab/` in `work/agents/resume-jolt-ranking-review-mistral/source` (that directory is git-ignored `work/` content; the main checkout at `c70d516` was read-only for comparison via `git show`).
- Scope honored: read-only on `source/` and Git; no real Godot, no benchmarks, no training, no agents; no `HOME`/`CODEX_HOME` set or overridden; no `/tmp` use (supplied `TMPDIR`/`XDG_*` used); all writes only to this `REPORT.md` and the private scratch `$TMPDIR/review-scratch/`.

## 1. Hash verification (all four match exactly)

| File | Expected sha256 | Observed sha256 | Match |
| --- | --- | --- | --- |
| `src/race/race_jolt_backend.gd` (race_jolt_backend) | `f849a8b12785afa6daf2a1a7b3f4ccbeca2d10e1b7e2b7ccad3bee4a0fd0c7f4` | `f849a8b12785afa6daf2a1a7b3f4ccbeca2d10e1b7e2b7ccad3bee4a0fd0c7f4` | yes |
| `src/race/race_simulation.gd` (race_simulation) | `5f3ff17e2522302619415ddabeb4180dd0cfd5e6c121f698bc1ce7b4f04b9985` | `5f3ff17e2522302619415ddabeb4180dd0cfd5e6c121f698bc1ce7b4f04b9985` | yes |
| `tools/jolt_ranking_reuse_lab/run_validation.sh` (run_validation) | `c46b69083ed2c79fb99c0991c1a29c8fc70cd2a2072d9a6fce4c6627fb41ecd0` | `c46b69083ed2c79fb99c0991c1a29c8fc70cd2a2072d9a6fce4c6627fb41ecd0` | yes |
| `tools/jolt_ranking_reuse_lab/test_runner.sh` (test_runner) | `707e580f69b165511d9f8f22f07d8c3713b1e46e0736b0fe5e699868ec0c6b37` | `707e580f69b165511d9f8f22f07d8c3713b1e46e0736b0fe5e699868ec0c6b37` | yes |

Command: `sha256sum <four files>` in `source/`, re-run after all test execution; unchanged. Archive counterparts at `c70d516` hash `32fc41ac...` (backend) and `e0883396...` (simulation), confirming the candidate files are the archive plus the small diff reviewed below.

## 2. Candidate diff vs archive c70d516 (verified with `git diff --no-index`)

- `race_jolt_backend.gd` (+9/-2), `step()` only: the loop header `for id in owner_simulation().state.ranking():` becomes a hoisted `var ranked_ids: Array = owner_simulation().state.ranking()` followed by `for id in ranked_ids:`, and the observation call becomes `_observation(participant, runtime, ranked_ids)`. A 5-line comment states the no-state-write invariant.
- `race_simulation.gd` (+6/-2), `_observation()` only: new optional parameter `p_ranking: Array = []`; the neighbor loop uses `var ranking: Array = p_ranking if not p_ranking.is_empty() else state.ranking()`.
- No other production lines changed.

## 3. Ranking stability review (code reading, no engine run)

3.1 `RaceState.ranking()` is pure and deterministic: `_ranked_participants()` duplicates `_participants` and `sort_custom(_rank_compare)`; the comparator (`race_state.gd:1293`) is a total order with a final `participant_id` tiebreak (ids unique), so repeated calls on unchanged state return identical arrays. No side effects.

3.2 Nothing inside the backend proposal loop writes any ranking-relevant participant field. `_rank_compare` reads `status`, `finish_tick`, `finish_time_us`, `lap_index`, `next_gate_index`, `progress_m`. The only writers of those are `RaceState.advance_tick` (`_progress_m`, `_process_gate`, `_evaluate_end`) and `withdraw`; in `RaceJoltBackend.step()` both run after the loop (`rules.advance_tick` and `state.advance_tick` near the end of `step()`). Inside the loop the body touches only: `CarBody` fields, `CarRuntime` fields, `runtime.planner` (own `PlannerState`, no sim back-reference), `Motor.propose` (operates on `state_in.copy()`), `DriftPhase.propose` (returns new state), `SupportProbe`, `RouteMotion.project`, and `_recover_invalid_world`, which writes runtime/item fields and calls `rules.note_respawn` — that mutates only the rules' own per-car state, not `RaceState`. Verified by reading all of `step()` (`race_jolt_backend.gd:215-472`), `_recover_invalid_world` (`:558-564` region), `note_respawn` (`race_rules.gd:548`), and `_observation`.

3.3 GDScript `for id in expr` evaluates `expr` once, so the legacy outer loop was already a single snapshot; the candidate only changes the neighbor-loop ranking source inside `_observation`. Since state is loop-invariant (3.2), the hoisted `ranked_ids` equals every per-call `state.ranking()` the legacy code would have produced — parity by construction.

3.4 Recovery and mutable neighbor reads: the in-loop projection-recovery branch (`_recover_invalid_world` then `continue`) skips `_observation` for that car in both legacy and candidate; the post-`motion.tick` invalid-world retry loop and the rules `_recover` in the commit phase run after the proposal loop. Neighbor values in `_observation` are read from `cars[other_id]` runtime fields (`distance_m`, `lateral_m`, `velocity_m_s`) at the same loop point in legacy and candidate; the mid-loop zeroing of a recovered car's runtime affects both identically, and it does not touch participant state, so the ranking source is unaffected. The lab's oracle explicitly models this mid-loop case (`_expected_observations`, the `car2_recovered` special case and the 13-tick no-observation window `INJECT_TICK..INJECT_TICK+12`, matching `recovery_hold_ticks = 12` plus the inject tick).

3.5 Legacy behavior preserved: the other two `_observation` callers — `race_simulation.gd:454` (`_step_tick`, route-local backend) and `src/presentation/race_world.gd:1348` — still call the 2-argument form; the default `p_ranking = []` routes them to the historical per-call `state.ranking()`. The empty-snapshot fallback is unreachable from the Jolt backend (an empty `ranked_ids` means the loop body never runs), so there is no mixed-path edge.

3.6 Fresh post-advance ordering: the first `state.advance_tick` of a tick is at the end of `step()`, so the next `step()` recomputes `ranked_ids` from scratch; `_commit_record` -> `_proximity_pairs()` also reads `state.ranking()` post-advance. The uninstrumented lab records commands in pre-tick ranking order and the runner asserts >= 2 distinct rankings over 120 ticks; the instrumented lab asserts >= 2 distinct proposal orders and >= 1 order change.

## 4. Overlay and trace tests (reviewed; overlay executed in scratch, GDScript not compiled)

- Production race files contain zero diagnostic identifiers (`ranking_reuse_enabled|ranking_override|ranking_reverse|ranking_trace|tick_trace|command_by_id|p_trace`: 0 matches in both files); `run_validation.sh:267` enforces the same grep fail-closed.
- `overlay.py` uses `replace_once` (fails loudly on 0 or >1 anchor matches). Executed in scratch against byte-identical copies of the four hashed files: `instrumented` and `baseline` modes both applied cleanly. Overlay hashes: instrumented backend `3c183f6a...`, instrumented simulation `91718996...`.
- The `baseline` overlay output is byte-identical to archive `c70d516` files (hashes `32fc41ac...` and `e0883396...` match `git show HEAD:`), so the baseline arm is exactly the historical code, not a re-implementation.
- Instrumented overlay adds only test-only fields/params and records per-tick: snapshot ranking, per-observation ranking actually used, neighbor order+values, proposal order, commands, replan ticks, recovered ids, committed Jolt result summary. `jolt_ranking_reuse_lab.gd` runs baseline / candidate / reversed-control, each 120 ticks (`MAX_TICKS`), on the real committed Riviera scene with 6 `CharacterBody3D` hulls, one injected off-route recovery at tick 30, and checks: exact baseline==candidate trace JSON, candidate observations vs an independently constructed pre-tick oracle, replan ticks {0,12,24,36}, recovery witness + `invalid_world_recoveries >= 1`, proposal-order change, neighbor order follows recorded ranking, reversed-ranking control detected, copied-trace mutation detected, commands and final digest equal. Summary hard-codes `"performance_claim":false` and `"four_ms_claim":false`.
- `runtime_trace_lab.gd` is genuinely uninstrumented (reads only production fields `last_invalid_world_recoveries`, `last_result`, `invalid_world_recoveries`, `setup_error`) and writes a 120-tick JSON (pre-tick ranking, commands, result summary, recovery witnesses, final digest). `run_validation.sh` runs it on the byte-exact production stage and on the baseline overlay, requires `cmp` byte-identical output, and asserts via python: 120 ticks, >= 1 invalid-world recovery, recovery present in the trace, >= 2 distinct rankings.

## 5. Shell runner failure/interruption safety (reviewed + fake-engine executed)

`run_validation.sh`: `set -euo pipefail`, `umask 077`; requires an absolute, existing, writable `JOLT_RANKING_PRIVATE_DIR` with no symlink in any component; rejects `/`, `/tmp`, `/private/tmp`, `/var/tmp`, `/private/var/tmp` and any path inside the source tree; creates a unique run dir via `mktemp -d` (O_EXCL) and `chmod 700`; exports only private `TMPDIR`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME` (grep confirms no `HOME=`/`CODEX_HOME` assignment anywhere); exact version gate (`godot --version` bytes must equal `4.7.2.stable.official.ed1daf0bf` or that plus one `\n`); every engine call wrapped in `timeout -k 5` + `lockf -k -w -t` + log capture with `CHILD_PID` tracking; traps on TERM/INT/EXIT run `cleanup` (recursive kill_tree TERM then KILL; `rm -rf` only on the three owned dirs guarded to be under `$PRIVATE`); logs and run dir preserved on failure, stage dirs removed on failure and kept on success; `.godot` pruned only from staged copies; staging is `cp -R` from `$SOURCE` (read-only); the runner has no write path to `$SOURCE`.

Executed in private scratch (`$TMPDIR/review-scratch`, a byte-identical mirror of the 7 lab/source files, hashes re-verified after copy):

```
cd "$TMPDIR/review-scratch" && bash source/tools/jolt_ranking_reuse_lab/test_runner.sh
```

Result (run twice): `PASS: existing sentinel unchanged`, `PASS: symlink parent rejected without writes`, `PASS: source-tree parents rejected without writes`, `PASS: file parent rejected`, `PASS: missing private parent rejected`, `PASS: version incorrect/leading-space/trailing-space/multiline/trailing-blank-lines rejected` (5), `PASS: version nonzero rejected`, `PASS: version timeout killed child and preserved unrelated files`, `PASS: version TERM killed child and preserved unrelated files`, `PASS: missing Godot executable rejected`, `PASS: signal termination killed child and preserved unrelated files` — final `JOLT_RANKING_FAKE_TESTS pass=15 fail=0`, exit code 0. No leftover fake-engine processes; test roots removed by the runner's EXIT trap; source hashes unchanged after all runs.

## 6. Verified issues

None blocking. Minor observations (no change required for this review's verdict):

1. (minor) `run_validation.sh` prints `PRODUCTION_SHA256` before and `PRODUCTION_AFTER_SHA256` after the runs but never compares them fail-closed, and never hash-compares the staged copies against `$SOURCE`. It relies on having no write path to the source tree (which I verified by reading; my own post-run hash re-check confirmed the four files unchanged). An external writer could mutate the files and the runner would still print PASS. A separate hardening task is already addressing exactly this gap.
2. (minor) The summary gate `grep -q '"invalid_world_recoveries":1'` is a substring match and would also accept `:12`-`:19`; the lab itself asserts `>= 1`, so impact is nil.
3. (minor, diagnostics) On a nonzero engine import (`run_godot` under `set -e`), the script exits without printing the log to stderr; the log is still preserved in the run dir. Only the lab stage gets the `cat log` treatment.
4. (minor, test strength) The copied-trace negative control exercises `_first_difference`; `_oracle_errors` itself has no negative control and is only evaluated on the candidate trace. A vacuous oracle would still be masked by the independent baseline==candidate `_first_difference` check, so impact is low.

## 7. Commands run

- `sha256sum` on the four target files in `source/` (before and after all tests).
- `git rev-parse HEAD`, `git show HEAD:<path> | sha256sum`, `git diff --no-index` (archive vs candidate) in the read-only main checkout at `c70d516`.
- Full read of `src/race/race_jolt_backend.gd`, `src/race/race_simulation.gd`, `src/race/race_state.gd` (`ranking`, `_ranked_participants`, `_rank_compare`, `advance_tick`), `src/race/race_rules.gd` (`note_respawn`), `src/simulation/arcade_motor.gd` (`propose`), `src/race/classic_planner.gd` (state ownership), `src/presentation/race_world.gd:1348`, and all of `tools/jolt_ranking_reuse_lab/` (README, test_runner_README, `overlay.py`, `jolt_ranking_reuse_lab.gd`, `runtime_trace_lab.gd`, `run_validation.sh`, `test_runner.sh`).
- `python3 tools/jolt_ranking_reuse_lab/overlay.py instrumented|baseline` on scratch copies; `sha256sum` of overlay outputs; `diff` of baseline overlay vs `git show HEAD:` archive files (0 diff lines).
- `bash source/tools/jolt_ranking_reuse_lab/test_runner.sh` in `$TMPDIR/review-scratch` (fake engine only), twice; exit 0, `pass=15 fail=0`.
- `pgrep`/`ps` checks for leftover fake-engine processes (none).

## 8. Not verified (outside permitted scope)

- Any real Godot execution: the instrumented lab run, both uninstrumented 120-tick runtime traces, imports, and GDScript compilation of the overlays were not run (no real engine allowed). The lab design was reviewed statically; overlay.py was executed and the baseline overlay proven byte-identical to the archive.
- The coordinator-observed strict build and 54-check eight-car functional pass — reported by the coordinator, not re-run here.
- Any performance or 4 ms claim — the lab explicitly disclaims both (`performance_claim:false`, `four_ms_claim:false`); this review makes no performance claim either.
- Cross-process determinism, full-course completion, rendered-frame behavior, production race integration (the lab states these limits itself).

## 9. Verdict

**Pass — no changes required for the reviewed scope.** All four sha256 hashes match exactly. The candidate is a minimal, behavior-preserving reuse of one pre-advance ranking: `state.ranking()` is pure with a total-order comparator, no ranking-relevant field is written inside the proposal loop (recovery paths included), legacy 2-argument callers keep the historical per-call read via the empty-default fallback, and post-advance consumers recompute fresh. The overlay machinery reproduces the archive baseline byte-for-byte, instrumentation exists only in disposable overlays, the instrumented and uninstrumented 120-tick trace designs cover parity, oracle neighbor checks, recovery witnesses, ordering changes, and negative controls, and the shell runner's failure/interruption safety passed all 15 fake-engine scenarios (exit 0) in my private scratch. Not verified: real-engine execution, the coordinator's functional pass, and any performance claim — none of which this review asserts.
