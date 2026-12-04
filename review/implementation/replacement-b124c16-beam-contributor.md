# Independent checkpoint review: b124c16 in-race controller replacement

Coordinator's invocation record: Reflection Beam Contributor via Command Code (`reflection/beam-contributor:free`).

- **Reviewer/model:** reflection/beam-contributor:free (Command Code agent, no subagents).
- **Date:** 2026-12-04.
- **Candidate commit:** `b124c16` (`b124c166af319fdf5975caaf86c5f1fc2f099528`).
- **Base:** `3108eec` (`3108eec...`).
- **Scope:** explicit in-race controller replacement only: `src/input/local_race_controls.gd`, `src/presentation/race_world.gd`, `tools/local_race_controls_lab/validate_local_device_replacement.gd`, extended `tools/local_cup_lab/validate_local_cup_garage_live.gd`, plus called roster/session/input code.

## Source identity

- Snapshot `source/` matched the candidate commit's tracked files for the scoped paths; immutable commit used for verification.
- No repository writes, no shared caches, no physical controllers, no platform acceptance claims.

## Method

- Private absolute `HOME`/`XDG_CONFIG_HOME`/`XDG_DATA_HOME`/`XDG_CACHE_HOME` under the session scratchpad.
- Scratch copy of `source/` (not the shared checkout); headless Godot `4.7.2.stable.official.ed1daf0bf`, `--audio-driver Dummy --fixed-fps 60`.
- Ran the scoped lab plus adjacent replacement-related suites. No Git, GUI, user or shared writes.

## Exact tests and results

| Suite | Command (headless) | Checks | Failures |
|---|---|---:|---:|
| `validate_local_device_replacement.gd` | `--script res://tools/local_race_controls_lab/validate_local_device_replacement.gd` | 48 | 0 |
| `validate_local_race_controls.gd` | `--script res://tools/local_race_controls_lab/validate_local_race_controls.gd` | 180 | 0 |
| `validate_local_cup_deferred_host.gd` | `--script res://tools/local_cup_lab/validate_local_cup_deferred_host.gd` | 35 | 0 |
| `validate_local_cup_withdrawal.gd` | `--script res://tools/local_cup_lab/validate_local_cup_withdrawal.gd` | 34 | 0 |
| `validate_local_cup_garage_live.gd` | `--script res://tools/local_cup_lab/validate_local_cup_garage_live.gd` | 93 | 0 |

Headless import of the scratch copy succeeded with only the pre-existing accepted `tick_probe` project.godot warning.

## Verified scope points

- Routing index vs GUID: `can_offer_replacement()` treats a reused joypad index as eligible only for the selected disconnected seat and only when the GUID differs; an unowned index is eligible; other owners are rejected.
- Authorization: `_request_device_replacement()` selects the host when it is still active, otherwise the lowest active human slot (`active_human_slots()[0]`); a disconnected host retains authority, while retired/AI hosts yield.
- Fresh A edge: `_replacement_held` defaults to held, is seeded at selection, and requires a release before a press can claim; B/Cancel and stale selection paths are handled.
- Connectivity: `device_disconnected`/`device_reconnected` go through the existing adapter; original-controller reconnect cancels a pending replacement for that seat; GUID mismatch is refused rather than remapped.
- Rejection of other seats/stale state: `begin_device_replacement()` refuses live, retired, AI, available, non-paused, and non-live seats; `offer_replacement_button()` cancels if the selected seat is no longer disconnected.
- Cached validation: `_frame_validator` is rebuilt once on successful replacement and is not recreated per tick; `_fresh_neutral_slots[slot]` is set so the claiming controller stays neutral after resume.
- Explicit resume and preserved state: pending replacement blocks `toggle_pause()`; replacement never auto-resumes; participant binding, slot settings, camera, cup grid/standings, simulation identity, and host authority are preserved in the 48-check fixture.

## Bounded failures

- None in the executed suites above.
- Physical hot-plug, pairing consent, and real controller hardware remain unverified by design; synthetic device events only.
- No platform acceptance or release-readiness claim is made.

## Ranked confirmed issues

No confirmed functional defects in the scoped code or executed tests.

Minor observations (not blocking):

1. In gamepad-only sessions, clicking a "Replace P..." button with the mouse calls `_request_device_replacement(slot, keyboard_slot)` with `keyboard_slot == -1`; with any active human present this is refused as unauthorized, so mouse authorization only works when a keyboard seat is configured. Gamepad A authorization still works.
2. When `offer_replacement_button()` returns its `waiting` state, `race_world._handle_device_replacement_input()` does not surface the adapter's release/press message; no state changes.
3. If all human seats are disconnected, `_request_device_replacement()` skips authorization entirely. This is unreachable in normal interactive play because no active human can drive the UI, but it is a loose gate.

## Scoped verdict

Accept for this checkpoint. The scoped replacement flow, authorization chain, fresh-edge gating, cancellation/reconnect handling, validation refresh, and explicit-resume contract behave as the evidence states; all five related suites pass with zero failures. The three observations above are usability/observability nits and do not affect correctness, authority, records, or race state. Physical controller verification remains open and is outside this review's scope.
