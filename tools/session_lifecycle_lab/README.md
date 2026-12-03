# Session lifecycle laboratory

`src/input/session_lifecycle.gd` is a pure, deterministic `SessionLifecycle`
for one local race session, plus this directory's headless Godot 4.7.2
validation entry point and bounded isolated runner. It is the M3.3 session
decision slice, not an integrated scene, input router or product-ready local
play implementation, and it does not claim M3.3 acceptance.

## Files

| Path | Role |
| --- | --- |
| `src/input/session_lifecycle.gd` | owned component: shared pause latch with gated resume, focus loss, disconnect/reconnect, explicit device replacement, lobby reassignment, whole-attempt and per-slot retirement, withdrawal to AI at the event boundary, host succession, decision/telemetry records |
| `src/input/player_roster.gd` | owned dependency: device fingerprints, slot ownership, slot settings, host slot (see `tools/player_roster_lab/`) |
| `tools/session_lifecycle_lab/session_lifecycle_checks.gd` | 23 lab cases and shared assertions |
| `tools/session_lifecycle_lab/validate_session_lifecycle_lab.gd` | headless `SceneTree` validation entry point |
| `tools/session_lifecycle_lab/failure_probe.gd` | deliberate failing-check control, exit 3 |
| `tools/session_lifecycle_lab/run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Component behaviour

The rules follow docs/GAME_DESIGN.md:228-234 and
docs/TECHNICAL_DESIGN.md:139. `SessionLifecycle` consumes a committed
`PlayerRoster`, an optional committed `RaceState` and per-slot
`OneSlotControls` instances. Every decision returns a result dictionary with
`schema`, `ok`, `code`, `code_name`, `error`, `decision`, `changed`, the current
lifecycle state and a structured `diagnostic`. A refusal never mutates
lifecycle or roster state.

**Global pause.** One shared latch. `request_pause(slot)` lets any human slot
(or the host shell, with `NO_SLOT`) open it; focus loss and a disconnect during
a live attempt open it too. Opening a pause clears held input for every
occupied slot: the decision lists `input_cleared_slots`, and each slot's
controls get `clear_lifecycle_state()` before its next sample. Only
`request_resume()` closes it, and it refuses while focus is lost
(`FOCUS_LOST`) or while a human slot is disconnected and unresolved
(`DISCONNECT_UNRESOLVED`, naming the slots). `pause_notice()` reports the cause,
the slot to name and the remaining blockers.

**Focus loss.** `on_focus_lost()` pauses and clears input; it never retires the
attempt. Regaining focus does not resume by itself. The slice before J20
retired the live attempt on focus loss and waited for a host
acknowledgement; that behaviour and its lab assertion were removed because the
design says "Focus loss pauses and releases held input".

**Disconnect.** `on_device_disconnected()` keeps roster ownership, records the
owner's fingerprint and preference, and clears that slot's input. During a live
attempt a human slot's disconnect opens the pause with cause `disconnect` and
names the slot. In the lobby it only marks and names the slot, and
`start_attempt()` refuses until it is resolved. A disconnect is resolved by
reconnect, explicit replacement, per-slot retirement of the current attempt, or
a withdrawal to AI that has taken effect.

**Reconnect and fingerprints.** Devices carry a (kind, index, GUID, name)
fingerprint. `on_device_reconnected()` accepts only the recorded controller; a
reused index with a different GUID is refused as `FINGERPRINT_MISMATCH`. Names
are informational and not compared.

**Replacement.** `replace_device(slot, device)` puts an unowned pad, including
one that reused the disconnected index, into the slot through
`PlayerRoster.replace_device()`. The slot keeps its settings, participant
binding and host status. During a live attempt it is accepted only while
paused. An owned pad is never stolen.

**Fresh neutral input.** After reconnect or replacement, `sample_input()`
refuses non-neutral raw values with `NEUTRAL_INPUT_REQUIRED` without touching
the controls. One sample with pedals at rest (at most
`NEUTRAL_PEDAL_THRESHOLD`), the stick inside the slot's deadzone and no button
held is accepted and releases the slot.

**Retirement.** `retire_attempt(reason)` retires the whole attempt.
`bind_participant(slot, id)` names the race participant a slot drives (checked
against a bound `RaceState`). `retire_slot(slot, reason)` retires one slot from
the live attempt and returns its `participant_id` for the caller to pass to
`RaceState.withdraw()`; the slot refuses input until the next attempt.

**Host succession.** The roster's host slot holds menu authority. When the host
slot retires or converts to AI, authority passes to the lowest active human
(occupied, not AI, not disconnected, not retired). With no active human left
the host stays and the decision reports `no_active_humans`. Lobby succession
on leave is handled by `PlayerRoster`.

**Withdrawal to AI.** `withdraw_to_ai(slot)` records a Local Cup withdrawal;
the next `apply_event_boundary()` converts the slot to AI-driven and reports
converted slots in sorted order. An AI-driven slot refuses human input.

**Lobby reassignment.** `reassign_device()` moves a device through
`PlayerRoster.reassign()` and is refused during a live attempt (`LOBBY_ONLY`).
Per-slot lifecycle state follows the device.

Per-slot lifecycle state is stamped with the roster's `slot_generation()`; a
change made directly on the roster makes it stale and it is ignored.
`telemetry()`, `snapshot()` and `decisions()` expose a deterministic record.
The same input sequence applied to two fresh instances produces identical
snapshots, telemetry and decision logs.

Unimplemented seams, explicitly not claimed: real device enumeration and
hotplug, keyboard/gamepad event routing, scene/UI wiring, persistence, AI
command production, RaceState construction or withdrawal, and physical
controller verification. No M3.3 acceptance claim.

## Lab cases

`pause_and_resume`, `pause_and_resume_refusals`,
`pause_suppresses_race_and_input`, `pause_clears_held_input`,
`focus_loss_pauses_without_retirement`, `focus_loss_while_paused`,
`focus_gain_without_focus_loss`, `disconnect_and_reconnect`,
`disconnect_pauses_and_names_slot`, `lobby_disconnect_blocks_next_attempt`,
`reconnect_requires_fresh_neutral_input`, `reused_index_guid_mismatch`,
`unowned_pad_replaces_slot_device`, `reassign`, `retirement_then_new_attempt`,
`per_slot_retirement_returns_participant`, `host_lowest_slot_succession`,
`withdrawal_to_ai_at_boundary`, `input_sampling_gate`, `refusals_are_atomic`,
`deterministic_replay`, `instance_independence`,
`roster_integration_boundaries`. A case aborted by a script error is reported
as a failed case, so the validator still exits 1 instead of waiting for the
outer timeout.

## Run

From the repository root, with the pinned Godot 4.7.2 binary on `PATH` (or
`--godot`):

```sh
mkdir -p work/agents/<job-id>/logs
sh tools/session_lifecycle_lab/run_validation.sh \
  --project . \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --work-root work/agents/<job-id>/scratch \
  --lock work/agents/coordinator/godot-test.lock \
  --lock-wait 300 --outer-timeout 120 \
  --log work/agents/<job-id>/logs/session-lifecycle-lab.log \
  --summary-out work/agents/<job-id>/logs/summary.json \
  --evidence-out work/agents/<job-id>/logs/evidence.txt \
  --keep-scratch
```

The runner exports a plain `git archive` of the committed HEAD, overlays only
`src/input/session_lifecycle.gd`, `src/input/player_roster.gd` and
`tools/session_lifecycle_lab/**`, uses private `HOME`/`TMPDIR`/XDG
directories, verifies the pinned engine string, serializes the engine sequence
on `work/agents/coordinator/godot-test.lock` with `/usr/bin/lockf -k`, and
bounds every engine call with `timeout -k 5`. It runs the validator and the
deliberate failure probe. Exit code 0 means the validator passed, the summary
gates held, and the probe exited its distinctive rc 3; 1 means a
validation/output/cleanup gate failed; 2 means unsafe inputs or an unusable
engine, with the reason printed on stderr.

## Scope limits

- Pure headless component checks; no scene, physics, rendering, audio, GUI or
  integrated race wiring.
- No real device enumeration, hotplug or physical controller verification;
  GUIDs and names are synthetic lab strings.
- The component performs no keyboard/gamepad event routing and produces no AI
  commands; it only gates human input and converts slots at an explicit event
  boundary.
- `NEUTRAL_PEDAL_THRESHOLD` and the slot-settings ranges are provisional.
- The fixtures are original lab data, not Riviera Run or any shipped course.
- The deliberate-failure case proves only that a failing check exits nonzero.
