Reviewer route: Mistral Large 4 via Vibe (`mistral-large-4-0-3`).

Review complete. Read-only throughout: no files written, no tests run, no network or credentials touched.

# Findings: Jolt-attached reset guard (resume-jolt-reset-guard-combined vs main @ e0cc484)

## Change set (exact diff vs current main)

Only four files differ; nothing else in `src/` or the probe directory changed:

- `src/learning/race_training_bridge.gd` — 3 lines added as the **first statement** of `reset()` (combined lines 148-151):
  ```gdscript
  if simulation != null and simulation.jolt_backend != null:
      return _error("jolt_backend_attached", "detach the Jolt backend and its bodies before reset")
  ```
- `tools/jolt_bridge_probe/reset_attached_check.gd` — new, 32 lines.
- `tools/jolt_bridge_probe/run_validation.sh` — new attached-reset stage + log plumbing (diff hunks at lines 95-102, 129, 138).
- `tools/jolt_bridge_probe/README.md` — one paragraph updated to describe the new stage.
- `jolt_bridge_probe.gd`, `validate_jolt_bridge_probe.gd`, `test_pin_gate.sh`, `test_runner_interrupt.sh` are byte-identical to main. The combined evidence `source-hashes.txt` matches the actual files (I recomputed SHA-256 of all four; all match).

## 1. Guard atomicity — sound

The guard runs before any mutation in `reset()` (`options` duplicate, `base_options` writes, `simulation` reassignment, and all episode-state resets come after it), and `_error()` returns `{"ok": false, "error": code, "detail": ...}` (`race_training_bridge.gd:1047`). A refused reset mutates nothing: no partial state, no leaked replacement. The check empirically confirms this — `after-final.log` reports `"preserved":true,"unchanged":true` (same simulation object, same backend object, same state digest, same body transforms, same `base_options`). Single-threaded GDScript, so no TOCTOU on the `simulation.jolt_backend` read.

## 2. Compatibility — sound

- `RaceSimulation.jolt_backend` defaults to `null` (`src/race/race_simulation.gd:109-110`, "Null preserves the historical kinematic regression backend") and is set only by `attach_jolt_backend()` (`:115-126`). So the guard fires only when a host explicitly attached Jolt.
- All training-facing `bridge.reset()` callers on main operate on logical sims with `jolt_backend == null`: `configure()` itself (`race_training_bridge.gd:142`, fresh bridge, `simulation == null` so the guard passes), `tools/learning_holdout_lab/holdout_lab.gd:116`, `tools/learning_bridge_lab/validate_m4b_v2.gd` (many repeated resets), and the Python pilot via `bridge_env.py` (no Jolt attach anywhere in `tools/learning_pilot/*.gd`).
- Production `RaceWorld` never calls the bridge's `reset()`; it swaps `Simulation` directly and already detaches the old backend first (`src/presentation/race_world.gd:1155-1164`, teardown at `:2493-2495`). `race_replay.gd:105` already refuses when a backend is attached — the guard is consistent with that direction.
- Empirical: coordinator `bridge-lab.log` = `LEARNING_BRIDGE_SUMMARY {"pass":true,"cases":12,"checks":684,"failures":0}` (includes repeated-reset, restore-digest, determinism checks); `bridge-v2-lab.log` = `M4B_V2_SUMMARY {"pass":true,"checks":152,"failures":0}` (includes "three resets of seed 91 in one run get three distinct episode_ids"). Detached resets are unaffected by the guard.
- No consumer pattern-matches reset error codes, so the new `jolt_backend_attached` code breaks no caller.

## 3. Test authenticity — genuine, non-vacuous

- `reset_attached_check.gd` uses the real probe: baked Riviera course, private `SubViewport`/`World3D`, production `RaceJoltBackend` via `attach_jolt_backend()` + `install_bodies()`, placement awaited (`jolt_bridge_probe.gd:83-102`). It then calls the real `bridge.reset(0, "expert")` with **valid** arguments, so the only possible refusal cause is the guard. It asserts refusal, the exact error code, identity preservation of simulation and backend, and unchanged digest/bodies/options.
- Before/after pair in the coordinator proves the test fails without the guard: `before-final.log` (check run against `before-source`, which has the check script but no guard — I verified 0 occurrences of `jolt_backend_attached` there) shows `{"code":"","pass":false,"preserved":false,"refused":false,...}`; `after-final.log` shows `{"code":"jolt_backend_attached","pass":true,"preserved":true,"refused":true,"unchanged":true}`. On unguarded main, `reset()` would proceed and replace the simulation under the attached backend — exactly the hazard the guard blocks.
- The runner requires all three of rc==0, no `ERROR`/`SCRIPT ERROR`/parse lines, and `"pass":true` in `ATTACHED_RESET_SUMMARY`. The unchanged negative controls (`decision-extra-tick`, `idle-extra-tick`) still must fail with their named assertions, authenticating the positive validator in the same stage. Combined `evidence/run.log` shows the full sequence: 23-check validator pass, attached-reset pass, both controls failing with the intended assertions, `[jolt-bridge-probe] PASS`.
- Minor gap (not a defect): the check does not also verify that a reset *succeeds after detaching* on the same bridge; that path is covered indirectly by `configure()` and the bridge labs above. In the check's failure path, `previous_backend.shutdown()` followed by `probe.shutdown()` could double-shutdown one backend, but `RaceJoltBackend.shutdown()` (`race_jolt_backend.gd:68`) only clears references and is harmless if repeated.

## 4. Cleanup — sound

- Runner: `mktemp -d` stage under `work/jolt_bridge_probe/tmp` (`/work/` is gitignored, `.gitignore:2`); `trap cleanup EXIT` does `rm -rf "$stage"` on every exit including the signal path (`stop_on_signal` exits, triggering the EXIT trap). `.godot` caches are pruned from the copy and die with the stage; `TMPDIR`/`XDG_*` are redirected into the stage; `HOME`/`CODEX_HOME` are not overridden (README claim accurate). The lock file intentionally persists under the ignored `work/` dir. Unchanged `test_runner_interrupt.sh` still covers interrupt cleanup (exit 143, stage removal).
- Check/probe teardown: `probe.shutdown()` shuts the backend down, nulls it, frees host and viewport before the process quits (`jolt_bridge_probe.gd:127-137`); the check awaits one process frame before `quit()`.

## 5. Runner behavior — sound

The new stage runs as its own headless Godot process on the same scratch copy, after the positive validator and before the negative controls (`run_validation.sh:95-102`), under the same `lockf` serialization, `timeout -k 5`, and process-group kill. The stage copy list includes the whole `tools/jolt_bridge_probe` dir, so `reset_attached_check.gd` is staged. On failure the runner tails `attached-reset.log` and `--log` output includes it (`:129`, `:138`). Status accumulation is conjunctive (rc, error-regex, summary) — no single green line can mask a failure.

## Minor observations

- README "Checks and controls" section doesn't mention the attached-reset check (the Run section does, lines 18-21) — doc asymmetry only.
- README line 21 is an over-long merged line from the edit.
- The guard checks attachment, not body installation; a backend attached but with no bodies installed is still refused — conservative and correct.

## Verdict

**Pass.** The guard is a minimal, correctly placed, atomic early-refusal in `reset()`; it is compatible with every main-branch caller (only hosts that explicitly attach a Jolt backend are refused, and no production path does that through the bridge); the regression test is authentic and proven non-vacuous by the coordinator's before/after logs (fails on unguarded source, passes with the guard, with state verifiably preserved); the bridge labs (684 + 152 checks) confirm detached reset behavior is unchanged; runner and probe cleanup are complete. Nothing found that would block this change.
