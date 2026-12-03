# Independent checkpoint review: 9415859 (Arcade Rush menu/arches, drift handbrake, Career cup, receipt window)

- **Provider/model:** GLM 5.3 via Pi / Z.ai (zai-coding-plan/glm-5.3 route)
- **Exact candidate source:** `94158595081fa1d861c4242cb535c9fe4dfbf393` (private git-archive directory, verified via `git rev-parse HEAD`; range reviewed: `369825e..9415859`)
- **Scope:** consequential correctness and integration regressions in the changed paths: resource wiring, transactional result/replay behavior, timing/reference identity, locked mode/cup behavior, route physics determinism.
- **Engine:** `/opt/homebrew/bin/godot`, version verified `4.7.2.stable.official.ed1daf0bf` (pinned build). All checks ran in a byte-for-byte copy of the archive with isolated `HOME`/`TMPDIR`/XDG paths under this job directory (`review-9415859-glm53/tmp`, since removed; logs kept in `review-9415859-glm53/out`). The original archive directory was left untouched (no `.godot`, no `work/` created; verified after the run).
- **No milestone closure is claimed.** No other reviewers were read; no learning probe or optimizer was run.

## Files inspected

Full diff of `369825e..9415859` (36 files, +4651/-79) plus surrounding context read in full:

- `src/race/race_simulation.gd`, `src/race/race_drift_phase.gd`, `src/race/race_jolt_backend.gd`, `src/race/race_replay.gd` (drift proposal/commit/reset, replay identity)
- `src/modes/arcade_rush_race.gd`, `src/modes/arcade_rush_records.gd`, `src/modes/arcade_rush_references.gd`, `src/modes/arcade_rush_timer.gd`, `src/modes/event_config.gd`, `src/modes/time_attack_records.gd`
- `src/presentation/race_world.gd` (career binding, arcade rush wiring, timing-gate arches, result submission)
- `src/progression/career_launch.gd`, `src/progression/race_progress.gd`
- `src/boot/main_menu.gd` (new menu: Arcade Rush entry, Career panel), `scenes/main_menu.tscn`
- `src/save/profile_schema_v2.gd`, `src/save/profile_store.gd` (320 records, 128-receipt window, 1 MiB bound)
- `content/progression/arcade_rush_references.json` (72-entry measured catalog, machine-checked)
- `tests/handling/race_drift_{phase,keyboard,jolt}.gd`, `tools/career_race_lab/`, `tools/arcade_rush_race_lab/`, `tools/save_lab/`, `tools/time_attack_records_lab/`
- `PLAN.md` M5/M6, evidence `docs/evidence/j54-playable-race-drift-20261204.md`, `j49-coastal-cup-play-20261204.md`, `j56-arcade-rush-play-20261204.md`

## Checks run and results

All commands used the pinned `/opt/homebrew/bin/godot`; each lab stages its own source copy and private HOME/TMP.

| Check | Result |
| --- | --- |
| `godot --headless --import` (isolated copy) | PASS, no parse/script errors |
| `tests/handling/race_drift_phase.gd` | PASS: 147 checks, 0 failures (includes drift replay digest after serialization) |
| `tests/handling/race_drift_keyboard.gd` (real menu → Practice scene) | PASS: `RACE_KEYBOARD_DRIFT_RESULT {"failures":[]}`, entry at 24.579 m/s, blend 1.000 |
| `tests/handling/race_drift_jolt.gd` (Jolt body path) | PASS: entered=true, max_blend=1.0, `JOLT_DRIFT_FAILURES=0` |
| `tools/arcade_rush_race_lab/validate_arcade_rush_race.gd` (menu-to-race witness) | PASS: 22 checks, 0 failures; finish 68.663405 s, matching the calibration-time measurement |
| `tools/career_race_lab/run_validation.sh --private-source` (menu → RaceWorld → CareerCup/ProfileSession) | PASS: 62 checks, 0 failures (`CAREER_RACE_RESULT {"checks":62,"failures":[]}`) |
| `tools/save_lab/run_validation.sh` (godot override) | PASS: 12 cases, 157 checks, 0 failures, including `recent_receipt_window` and deliberate failure proof |
| `tools/time_attack_records_lab/run_validation.sh` | PASS: 111 checks, 0 failures (includes expected-failure control) |
| Independent reviewer fail-case probe (new, `tools/reviewer_probe/reviewer_fail_probe.gd`, since deleted) | PASS: 27/27 checks, exit 0 |
| Catalog machine check (python3 stdlib over `arcade_rush_references.json`) | 72 entries = 6 courses × 12 cars; all entries carry course/recipe hashes, engine revision, drift phase revision 1, 4 sector and 3×4 margin rows; catalog schema matches the reader |

Probe coverage (production code, fail cases favored): EventConfig refusals for career (1 lap, 7 participants, `free_run`, negative seed) and arcade_rush (seeded grid, 3 laps, 2 participants), plus valid acceptances; ArcadeRushReferences refusal on hash mismatch and unknown course; record refusals for a failed run, a car outside the garage, and a stale event id; idempotent replay of an applied event id; best-time replacement under the same key; slower-run retention; 200-event rolling receipt window staying ≤ 128, unique and in event order.

Cross-cutting verification notes:

- Route physics determinism: the 147-check drift suite replays a real drift recording and preserves its digest; the Arcade Rush witness reproduced the 68.663405 s finish measured at calibration revision `dac6ba1`, so the drift rules produce identical route physics across the `dac6ba1` → `9415859` range.
- Replay identity: `race_replay.gd` accepts the new `drift_phase_revision` option only at `RULE_REVISION` and keeps legacy option shapes valid; `initial_state()` output is unchanged for revision 0 (key order preserved).
- Transactional identity: `RaceProgress.complete`, `TimeAttackRecords.record_attempt` and `ArcadeRushRecords.record` all route through `ProfileSchemaV2.append_receipt`; receipts are zero-padded event ids, so the sort-then-pop-front prune in `append_receipt` provably removes the oldest receipt; pruned ids can no longer match `next_event_sequence` and are refused as stale. Verified by the save lab and my 200-event probe.
- Career pending round: the menu binds the immutable context and rebinds a stale pending token through a durable candidate before launch; RaceWorld refuses a token that does not name the current saved event sequence before starting the race (career lab exercises DNF, resume, withdrawal, duplicate award refusal).
- Locked modes: arcade_rush/career refusals verified at the EventConfig layer and at the menu layer (garage car requirement, missing measured timing).

## Findings (ranked)

No important findings (correctness, security, data loss, broken build, materially degraded behavior) were verified in the changed paths. Three minor observations, none blocking:

1. **Minor, low risk, not verified reachable** — `src/boot/main_menu.gd:310`: the legacy-completed detection in `_refresh_career()` indexes `track["completed_event_ids"]` directly while every other access in the function uses `get()` with defaults. A cups track dictionary that is non-empty but lacks both `status` and `completed_event_ids` would raise an invalid-key error inside `_ready()`. Schema-validated v2 profiles and the v1 migration path always populate these fields, so no production path to this state was found; flagging only because the guard branch exists precisely for unusual tracks. Reproduction would require hand-crafting such a profile dict and calling `_refresh_career()`.
2. **Minor UX coupling, intentional-looking** — `src/boot/main_menu.gd:451`: a new Career cup takes its difficulty from the Quick Race difficulty dropdown (`_quick_race_difficulty.selected`). The Career panel does not show the chosen difficulty before the cup starts, so a player can start a cup at expert without the panel saying so. Correctness is unaffected (the started cup persists and displays its difficulty afterwards), and the career lab covers the flow.
3. **Minor, unreachable today** — `src/modes/arcade_rush_records.gd:13`: profile integrity validation (including the checksum) runs before the mode-specific guards, so a caller passing an unsealed profile would surface "checksum must be 64 lowercase hexadecimal digits" instead of an Arcade Rush message. `RaceWorld.bind_solo_profile()` always seals through `ProfileStore.serialize_profile()` before binding, so the production path cannot hit this; noted while probing refusals.

## Scope verdict

**Pass.** The changed paths behave correctly under the strongest feasible headless checks with the pinned engine in this exact-source snapshot: drift proposal/commit/replay identity, Arcade Rush measured-timing validation and transactional records, Career cup launch/resume/pending-token behavior, receipt-window monotonic save, and route physics determinism. Platform, controller and audible proofs remain open scope gaps (not behavior findings), per the task's own framing; milestone M5/M6 closure is not assessed or claimed here.
