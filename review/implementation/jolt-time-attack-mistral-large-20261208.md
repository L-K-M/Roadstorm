# Independent read-only correctness review: opt-in Jolt Time Attack (3 files)

Reviewer model was Mistral Large 4 via Vibe.

- Reviewer route: Mistral Vibe CLI, main thread, direct read-only review in this
  worktree. No subagents, no delegation, no network, no builds, no source edits.
- Base (git): `93de00316649b3e9bdcf926254329ec22c229ef5` (REVIEW_BASE_SHA)
- Patch SHA: `bc927dad2fc851ad8dff3f14ac2f1cd81515660a9f6186a4d91c92a16012841f` (REVIEW_CANDIDATE_SHA, REVIEW_CANDIDATE.diff, already applied)
- Files in patch: `src/modes/time_attack_race.gd`, `src/presentation/race_world.gd`, `tests/handling/race_jolt_time_attack.gd` (new)
- Files inspected beyond the patch (affected functions only): `src/modes/time_attack_session.gd`, `src/race/race_jolt_backend.gd` (witness publication, `forward_witnesses`, `forward_start_seam_witness`, `place_on_route`, `_crossing_time_us`), `src/race/race_simulation.gd` (`jolt_backend`, `_step_tick` routing, telemetry), `src/modes/time_attack_medal_catalog.gd`, `src/modes/time_attack_records.gd`, plus all five `REVIEW_EVIDENCE/*.log`.

## VERDICT: PASS (approve; no correctness blockers found)

## Evidence reviewed (all actual runs, read as-is)

- `baseline-test.log`: at base, Jolt Time Attack setup is refused explicitly
  ("Time Attack requires the kinematic timing path"), fixture reports the
  unsupported baseline (2 checks, expected failure) instead of crashing.
- `candidate-reset-stale-test.log`: 22 checks, 0 failures, incl. manual reset
  to a fresh run-up and the stale physical seam crossing being refused
  (missing committed witness -> state invalid, `missed_gate`, no interpolation).
  Seam commit measured at 123316 us, elapsed 10017 us, medals pending.
- `mode-probe.log`: six Jolt starts (riviera, alpine, canyon, emerald, metro,
  stormpeak) all `ok:true` with empty setup/step errors.
- `prior-time-attack-lab.log`: existing kinematic menu/ghost/full-lap lab,
  37 checks, 0 failures; Riviera flying lap 01:04.646, 46 gates, GOLD, ghost
  and personal best saved — default kinematic path unaffected.
- `timing-failure-probe.log`: full-throttle wall-touching probe accepted race
  gate 18 but its witness carried `crossing_time_us: -1` (walls:1), so the lap
  was correctly invalid (`missed_gate`, `time_us: -1`, 0 gates). Second run:
  whole actual Riviera flying lap completed, 46 gates, 97.501822 s
  (`time_us: 97501822`), finish witness 102806114 us in-tick.

## Analysis per requested bug class

1. Untrustworthy timing: not found. Jolt crossings never interpolate; they
   require a committed witness (`_valid_jolt_witness`): participant, gate_index
   and `tick_index == tick - 1` identity, integer `crossing_time_us` strictly
   inside [tick_start_us, tick_end_us], finite lateral with
   `absf(lateral) <= gate.width_m * 0.5`. The backend withholds timing (-1) on
   any contact, wall witness, clamped resolver, multi-plan, partial-segment or
   commit discrepancy (`_crossing_time_us`), and witnesses are published only
   for real `gate_accepted` events after a successful RaceState commit. -1
   fails the bounds check, so a wall touch invalidates instead of timing — the
   observed, scoped conservative limitation, not a wrong time.
2. Recovery/retry/reset and accepted-event identity: sound. Same-tick reconsume
   returns the identical snapshot (idempotent, test-verified); a skipped or
   out-of-order tick is refused ("missed a committed racing tick") via
   telemetry.back().tick matching. Recovery count change -> RESET -> session
   reset -> `_restart_time_attack` -> rematch -> fresh GRID -> new
   `TimeAttackRace.start`, which re-places the physical hull. Reverse seam
   (>=0 to <0) still invalidates as `reversed_crossing` before any forward
   branch. Stale witnesses cannot match: tick identity is monotonic across
   attempts, and the stale-seam test confirms refusal.
3. Fresh Jolt run-up placement: `start()` sets the -90 m (capped at 25% lap)
   unwrapped distance, wrapped station, zero lateral, then
   `backend.place_on_route(station, 0.0)`; on failure all four runtime fields
   are rolled back and start is refused. Physical placement verified in the
   fixture against `backend._route_transform(...)`.
4. Strict bounds/time/address: tick times are bounded integers
   (MAX_DURATION_US, nondecreasing), crossing count capped
   (MAX_CROSSING_SAMPLES), unknown crossing fields rejected, int-type checks on
   all witness fields. No float clock anywhere in witness validation.
5. Same-tick calls: guarded by `tick == _last_tick` and `tick == _last_tick + 1`
   plus telemetry tick equality; test confirms idempotent reconsume.
6. Records/medals identity: `.jolt-v1` is appended to `handling_revision` only
   when `backend_mode == JOLT`, and `TimeAttackRace.start` refuses a Jolt race
   without that suffix. `time_attack_records.gd` keys records over the full
   binding incl. `handling_revision` (no cross-backend collision);
   `TimeAttackMedalCatalog.for_identity` requires the exact kinematic
   HANDLING_REVISION, so Jolt attempts get no reference and report medals
   "pending" (evidence confirms) — no inherited kinematic medal targets.
7. Default kinematic path: unchanged. Every new branch is guarded by
   `backend != null`; `backend_mode` still defaults to KINEMATIC, Arcade Rush
   still requires kinematic, non-solo/multi-lap/seeded Jolt Time Attack is
   refused in `_initialize`. Evidence: 37-check kinematic lab and the 46-gate
   97.501822 s full lap pass on the candidate.

## Concrete issues

- None blocking. Minor, scoped: in Jolt mode any wall/car contact during a gate
  tick withholds sub-tick timing and invalidates the lap (by design; evidence
  shows gate 18 wall touch -> invalid, time -1). `_previous_lateral_m` is still
  tracked in Jolt mode but only consumed by the kinematic branch (harmless).
  Error-string text changed from "...kinematic race" to "...closed race"
  (cosmetic). No Jolt default, no reference-catalog change, no production
  claim added.

## Verification limitations

Read-only review; I did not run builds or tests myself — the cited logs are the
candidate's actual runs, which I read and cross-checked against the code paths
they exercise. Witness internals beyond the inspected functions (e.g. full
MotionTick) were out of scope.
