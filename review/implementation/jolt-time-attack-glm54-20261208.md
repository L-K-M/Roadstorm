# Independent correctness review: opt-in Jolt Time Attack

- Review ID: jolt-time-attack-2026-12-08-QywjF2iz
- Reviewer route: opencode CLI, single main-thread session, model `zai-coding-plan/glm-5.4`; read-only, no delegation, no builds, no network
- Date: 2026-12-08
- Base: `93de00316649b3e9bdcf926254329ec22c229ef5` (as supplied in `REVIEW_BASE_SHA`; not verifiable, the archive has no Git metadata)
- Patch: `bc927dad2fc851ad8dff3f14ac2f1cd81515660a9f6186a4d91c92a16012841f` (verified locally: SHA-256 of `REVIEW_CANDIDATE.diff`, 308 lines; the read-only working files match its post-image)
- Files inspected: `REVIEW_CANDIDATE.diff`; `src/modes/time_attack_race.gd` (full); `src/modes/time_attack_session.gd` (full); `src/presentation/race_world.gd` (363-367, 1401-1484, 1570-1619, 2340-2435, 2568-2630, 2676-2679, 3372-3386); `src/race/race_jolt_backend.gd` (254-329, 820-1034, 1240-1282); `src/race/race_simulation.gd` (512-551); `tests/handling/race_jolt_time_attack.gd` (in diff); all five `REVIEW_EVIDENCE/*.log`
- Not verified: I did not run anything. Other reviewers' reports were not read.

## VERDICT

**ACCEPT: no important correctness or timing-trust defect found. Six minor findings and three evidence gaps.** No path was found by which a Jolt lap could be timed faster than its witnessed crossings: withheld timing always invalidates, never approximates. The default kinematic path is unchanged by reading. This supports the opt-in, no-default, no-reference-catalog scope only; it is not a production-readiness claim.

## Ranked findings (all minor)

1. **Invalidation reason is untrue for withheld timing.** `time_attack_race.gd:86-87` and `:111` call `session.invalidate_missed_gate()` for three different cases: a missing or stale witness, an accepted gate whose timing the backend withheld (`crossing_time_us == -1`), and a crossing outside the gate width. The results screen then shows "Lap invalid  missed gate" and records `dnf_reason: missed_gate` (`race_world.gd:2604`, `:2625`). Evidence: `timing-failure-probe.log:4-5` shows race gate 18 accepted, then `reason: missed_gate`. Fix: add a distinct session reason such as `timing_withheld`, or document the conflation.

2. **Any gate crossed in a contact tick ends the attempt.** `_crossing_time_us` returns -1 for wall or car contact, world clamp, commit discrepancy, multiple travel plans or partial segments (`race_jolt_backend.gd:994-1016`), and the mode turns that into an invalid lap. The full-throttle probe died at gate 18 after 40.45 s. This is conservative and safe for records, which is why it is minor, but it will invalidate many human laps. A tick-end upper bound would never be faster than the real crossing (at most 16.7 ms per gate); otherwise state the limitation in the mode's own copy.

3. **`start()` does not verify the accepted run-up placement.** `place_on_route` reports success for a setback anchor (up to 4 x 0.5 m behind, `race_jolt_backend.gd:40-41`, `:321-328`) and for the last-safe-pose fallback (`:329+`). `time_attack_race.gd:51` then forces lateral 0 into `position_m`, ignoring the accepted `runtime.lateral_m` set at `race_jolt_backend.gd:290`. The consequence is fail-safe: a short or absent run-up, or a `missed_gate` invalidation, never an earlier start. Only Riviera's hull position is asserted (`tests/handling/race_jolt_time_attack.gd:210-215`). Fix: refuse when the accepted station differs from the requested one beyond the setback tolerance.

4. **A refused start on rematch leaves a stale drive attached.** `_begin_attempt` swaps `simulation` and frees the old backend (`race_world.gd:1445-1456`) before calling `TimeAttackRace.start`, and never clears `_time_attack` first (`:1462-1469`). The patch adds two refusal reasons (missing `.jolt-v1`, failed placement). If a rematch start is refused and ticks continue, the previous session's "invalid/reset" snapshot would be resubmitted under the new `attempt_id`. The structure predates the patch and is unlikely to trigger, since the first placement on the same course succeeded. Fix: `_time_attack = null` before `start`. On the failure path only four runtime fields are restored (`time_attack_race.gd:46-49`), which is harmless at GRID.

5. **Identity suffix is hand-maintained.** `.jolt-v1` (`race_world.gd:2350-2351`) carries no Jolt backend revision or configuration, so a Jolt tuning change that forgets to bump it would compare against older Jolt records. Records, ghost index, medal catalog and `record_attempt` all key on the session identity (`race_world.gd:1463-1465`, `:2376-2382`, `:2571-2582`), so kinematic and Jolt records, ghosts and medals cannot mix. `TimeAttackRace.start` enforces the suffix when a backend is present, and a mismatched reference is refused by `TimeAttackSession._validate_reference`.

6. **Seam and gate 1 in one tick invalidates falsely.** `forward_start_seam_witness` requires a post-commit `next_gate_index == 1` and exactly one swept crossing (`race_jolt_backend.gd:925-932`). A gate within one tick's travel of the seam would be reported as `missed_gate`. Conservative; not hit by the completed Riviera lap.

## Evidence assessment

| Evidence | Result |
| --- | --- |
| `baseline-test.log` | Baseline refuses with the old message, fixture records 1 failure: the test detects pre-patch behavior |
| `candidate-reset-stale-test.log` | 22 checks, 0 failures; seam at 123316 us, 133333 - 123316 = 10017 us matches |
| `timing-failure-probe.log` | Run 1: gate 18 witness -1 (1 wall, lateral -6.30), invalid. Run 2: completed, 46 gates, 97501822 us; 102806114 - 5304292 = 97501822 matches |
| `mode-probe.log` | 6 starts, all `ok`, all courses; checks only `ok`, `setup_error`, `step_error` |
| `prior-time-attack-lab.log` | Kinematic lab 37 checks, 0 failures |

Gaps:

- **Kinematic lab not shown on the candidate.** The 37-check log is labelled "prior". Non-regression rests on reading alone: the reverse-crossing branch moved ahead of the forward branch, which is equivalent when `backend == null` because a reverse crossing implies the distance did not increase; the identity, setup guard and `backend_mode` default `KINEMATIC` (`race_world.gd:162`) are unchanged for kinematic; no `*.gd` file still references the two old error strings. Re-run the lab on the candidate.
- **One completed Jolt lap only.** The other five courses have start checks but no completed lap, and the 97.501822 s Riviera lap used a scripted Classic driver, not a human.
- **Fixture seam test is partly synthetic.** `_prepare_seam` teleports the hull to -0.12 m and edits private participant fields (`tests/handling/race_jolt_time_attack.gd:282-296`). The "caller-supplied" label overstates one check: the world computes the suffix itself.

## Properties confirmed by reading

- **Witness binding:** participant id, integer gate index and tick index, integer time inside `[tick_start_us, tick_end_us]` using the same rounding formula on both sides, finite lateral within half gate width. Stale witnesses fail the tick equality; reconsuming the same tick is idempotent; a refused step is never consumed (`race_world.gd:1578-1580`, `:1596-1600`).
- **Recovery and reset:** every `recovery_count` change (`race_jolt_backend.gd:858-862`, `:1277`) emits a RESET crossing, the session reports "reset", and the rematch rebuilds a GRID attempt with a fresh 90 m run-up.
- **Seam:** a reverse seam crossing cannot start or finish a lap. A forward restart needs a real swept crossing of gate 0 from the mode's own previous negative distance.
- **Scope:** no Jolt default, no reference catalog change, no kinematic behaviour change found.
