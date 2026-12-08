# deepseek review of the Riviera Run tutorial

## Round 1


Findings first; all paths relative to the repo root. Code reviewed in
`work/agents/tutv/source`, base `36ff109`.

## Important

None found. State handling is sound: `CourseTutorial.Steps.advance`
(course_tutorial.gd:125) reads committed ticks only, never keys; every
step completes on exactly its intended action. Wrong actions are ignored:
coasting/handbrake/reset/throttle in brake (brake field is distinct from
handbrake, one_slot_controls.gd:203); a reset or leaving the road voids the
bend (course_tutorial.gd:158); drift requires the published ENTRY/SUSTAINED
phase (race_world.gd:1600 observes only when `phase_before == RUNNING`);
recover only on GRIP and a reset sends it back to DRIFT; reset needs both
a recovery and a `manual_reset_count` change, so automatic recovery and a
short tap do not count. Completion pauses once (observe returns false once
COMPLETE, course_tutorial.gd:128) and Replay/Skip/Menu all restart through
`_begin_attempt` which calls `_tutorial.restart` (race_world.gd:1482),
resetting every attempt to step 1. No signal connections and a single
`_tutorial` node, freed with the world, so no leak. All other paths guard
on `_tutorial == null`; `tutorial_enabled` defaults false, so non-tutorial
Practice and other modes are unaffected (confirmed by identical lab digests
and seat traces in the logs). `_writes_profile()` is false for practice, so
no profile write or result.

## Minor

- course_tutorial.gd:316 + 349: `_speed_text` rounds up, so the drift prompt
  "above 44 km/h" overstates the real 43.2 km/h (12 m/s) entry speed; a
  player just above 43.2 km/h can drift while the prompt says 44. Cosmetic.
- course_tutorial.gd:301: the header `STEP_TITLES[step - 1]` only avoids an
  out-of-bounds index via the ternary short-circuit when `step == 0`;
  correct but non-obvious.
- course_tutorial.gd:173: `_crossed` returns false when `p_from` equals the
  station exactly; unreachable at float precision in practice.
- tests/presentation/test_course_tutorial.gd: step 5 completing via the
  pause-menu "Reset Car" (claimed in the docs/evidence) is not covered; only
  the held-R path is asserted, and Reset Car is exercised only in step 4's
  reset-back-to-drift. Same `_request_manual_reset` path, so likely fine,
  but untested.
- course_tutorial.gd:270: `report()` exposes `brake_loss_m_s` and `visible`
  that no test or lab asserts (harmless, mild dead surface).

Test quality: the new test drives wrong actions before each right one and
fails on base (6 checks / 3 failures) rather than on a parse error; 90
checks pass on the change (logs confirm). Lab edits are sound: no lab was
weakened, and the ui_flow/practice_flow/course_practice edits keep the
DriveLab host covered via `_on_join_pressed`. Prompts follow remapped
presets, switch device in place via `_note_solo_prompt_device`, and use the
profile's km/h vs mph; prompt log matches the evidence exactly.

Evidence and player docs are accurate against code and logs (no overclaim:
no human play, no controller hardware, agent-only capture reading).

VERDICT: PASS

## Round 2


- minor `src/presentation/course_tutorial.gd:113-115`: the comment says the simulation "replaces the car and the drift state with new objects every tick instead of changing them". Resets contradict this: `RaceSimulation._recover` mutates `runtime.car` in place (`src/race/race_simulation.gd:754-757`). The evidence doc states the exception correctly ("only a reset changes the car in place"); the code comment omits it. No correctness impact: a reset increments `recovery_count`, so `advance`/`_advance_recover` branch on `p_reset` before consulting the recomputed event, and the next tick re-reads the reset car.

- minor `src/presentation/course_tutorial.gd:116-119,145-152`: step 4 re-runs `RaceDriftPhase.propose` from presentation, holding references (not copies) to `CarState`/`DriftPhase.State` and reading `CarRuntime` internals (`car`, `drift_phase_state`, `previous_forward_speed_m_s`, `drift_contact`, `drift_tuning`, `executed_command`). This crosses the presentation/simulation boundary AGENTS.md prefers encapsulated, and is exact only because the kinematic backend replaces those objects each tick and because `executed_command` is the same object `_propose_drift` received. On the kinematic backend the recomputation is bit-identical (same object references, same lagged impact), so the event always reproduces the committed phase; on Jolt the save/restore object reuse (`src/race/race_jolt_backend.gd:996-1041`) breaks the invariant, but the menu never offers Jolt for Practice and a mismatch degrades to `UNCLASSIFIED` -> back to step 3 (fail-safe), never a wrong completion. A simpler, more robust route is to publish the event the simulation already computes: add `drift_event` to `CarRuntime` and set it in `_commit_drift` (`race_simulation.gd:946-951`), removing the reference-aliasing dependency.

- Recover rule is correct: `_advance_recover` accepts only `DRIFT_SUSTAINED`, `STEERING_UNWIND_RECOVERY` (sets `unwound`), then `GRIP_RESTORED` (completes); every other phase change or a reset returns to step 3. An impact during the recovery window keeps phase RECOVERY with event NONE, so phase-unchanged -> early return and `unwound` is preserved.

- Impact test: the 12 m/s in-place speed loss drives the drift model's real impact branch (`impact >= impact_exit_speed_loss_m_s` -> `MAJOR_IMPACT_RECOVERY`), the same computation a wall hit produces; major impact is checked before unwind (`src/simulation/drift_phase_model.gd:412,430`), so a real wall hit cannot emit `STEERING_UNWIND_RECOVERY` and cannot complete step 4. The test cannot pass while a real wall hit completes the step.

- HUD scale correct: `set_hud_scale`/`_apply_layout` multiply every size, font, margin and border; it is called from `_apply_solo_settings` guarded by `_tutorial != null`, so other modes are unaffected; the test covers 30 px and 45 px and the capture runs 1.0 and 1.5. No regression.

- Evidence and player docs are accurate and do not overclaim: no human play or controller hardware, the crash is a speed loss not a collision, Jolt unchecked, and the declined rounding note is sound.

VERDICT: PASS
