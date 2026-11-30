# Session lifecycle laboratory

`src/input/session_lifecycle.gd` is a pure, deterministic `SessionLifecycle`
for one local race session, plus this directory's headless Godot 4.7.2
validation entry point and bounded isolated runner. It is the M3.3 session
decision slice, not an integrated scene, input router or product-ready local
play implementation, and it does not claim M3.3 acceptance.

## Files

| Path | Role |
| --- | --- |
| `src/input/session_lifecycle.gd` | owned component: global pause, focus loss and acknowledgement, disconnect/reconnect/reassignment, attempt retirement, withdrawal to AI at the event boundary, decision/telemetry records |
| `tools/session_lifecycle_lab/session_lifecycle_checks.gd` | 14 lab cases and shared assertions |
| `tools/session_lifecycle_lab/validate_session_lifecycle_lab.gd` | headless `SceneTree` validation entry point |
| `tools/session_lifecycle_lab/failure_probe.gd` | deliberate failing-check control, exit 3 |
| `tools/session_lifecycle_lab/run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Component behaviour

`SessionLifecycle` consumes a committed `PlayerRoster`, an optional committed
`RaceState` and per-slot `OneSlotControls` instances. Every decision returns a
result dictionary with `schema`, `ok`, `code`, `code_name`, `error`,
`decision`, `changed`, the current lifecycle state and a structured
`diagnostic`. A refusal never mutates lifecycle state.

**Global pause.** `request_pause()` toggles a session-wide paused state.
While paused, `advance_race()` and `sample_input()` are suppressed. A second
pause is refused as `ALREADY_PAUSED`; a resume while not paused is refused as
`NOT_PAUSED`.

**Focus loss.** `on_focus_lost()` while an attempt is live retires that
attempt with the deterministic reason `focus_loss` and suppresses human input
until focus returns and the host acknowledges. `on_focus_gained()` clears the
lost-focus flag but leaves input suppressed while the acknowledgement is
pending; `acknowledge_focus_loss()` releases it. A focus-gained event with no
focus loss pending is a successful no-op.

**Disconnect, reconnect, reassignment.** `on_device_disconnected()` marks the
device's slot unavailable without touching roster ownership, and remembers the
slot and stored preference. `on_device_reconnected()` clears the marker and
re-applies the remembered preference through `PlayerRoster.set_preference()`.
`reassign_device()` moves the device through `PlayerRoster.reassign()`; a
refused roster move leaves lifecycle state unchanged, and an unavailable
marker follows the device to its new slot.

**Current-attempt retirement.** `start_attempt()` opens an attempt and
`retire_attempt(reason)` records a non-empty reason. `advance_race(inputs)`
is the only progress application seam and forwards to the bound
`RaceState.advance_tick()` only when the lifecycle allows it; a gated call
returns a refusal and leaves the race state untouched.

**Withdrawal to AI.** `withdraw_to_ai(slot)` records an explicit human-slot
withdrawal. The slot keeps its roster identity but is converted to AI-driven
only by the next `apply_event_boundary()`, which reports the converted slots
in sorted order. This is distinct from a disconnect, which only marks the slot
unavailable. An AI-driven slot refuses human input sampling.

`telemetry()`, `snapshot()` and `decisions()` expose a small deterministic
record for a future scene integrator. The same input sequence applied to two
fresh instances produces identical snapshots, telemetry and decision logs.

Unimplemented seams, explicitly not claimed: real device enumeration and
hotplug, keyboard/gamepad event routing, scene/UI wiring, persistence, AI
command production, RaceState construction, and physical controller
verification. No M3.3 acceptance claim.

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
`src/input/session_lifecycle.gd` and `tools/session_lifecycle_lab/**`, uses
private `HOME`/`TMPDIR`/XDG directories, verifies the pinned engine string,
serializes the engine sequence on `work/agents/coordinator/godot-test.lock`
with `/usr/bin/lockf -k`, and bounds every engine call with `timeout -k 5`. It
runs the validator and the deliberate failure probe. Exit code 0 means the
validator passed, the summary gates held, and the probe exited its distinctive
rc 3; 1 means a validation/output/cleanup gate failed; 2 means unsafe inputs or
an unusable engine.

## Scope limits

- Pure headless component checks; no scene, physics, rendering, audio, GUI or
  integrated race wiring.
- No real device enumeration, hotplug or physical controller verification.
- The component performs no keyboard/gamepad event routing and produces no AI
  commands; it only gates human input and converts slots at an explicit event
  boundary.
- The fixtures are original lab data, not Riviera Run or any shipped course.
- The deliberate-failure case proves only that a failing check exits nonzero.
