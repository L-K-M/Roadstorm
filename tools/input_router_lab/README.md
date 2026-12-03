# Synthetic InputRouter lab (J29)

This lab exercises `InputRouter` and `BindingPreset` above the frozen J20
`PlayerRoster`, `SessionLifecycle` and `OneSlotControls`. It uses synthetic
frames only. It does not enumerate physical devices, read Godot Input, change a
scene or controller adapter, persist a profile, or establish M3 hardware
acceptance.

## Run

```sh
tools/input_router_lab/run_validation.sh \
  --godot /path/to/Godot-4.7.2 \
  --lock work/agents/continuation-20261203/j29/private/test.lock
tools/input_router_lab/run_validation.sh --expect-failure \
  --lock work/agents/continuation-20261203/j29/private/test.lock
```

The runner copies `project.godot`, `src/` and this lab into a temporary private
project, imports with an isolated HOME/XDG data directory, bounds every Godot
process with `timeout 120`, and removes the copy. An optional lock uses
`/usr/bin/lockf -k`; no shared `.godot` cache is imported. It fails on parser
errors and on any `SCRIPT ERROR` in the test log, not just a nonzero process
status. `--expect-failure` requires the semantic conflict probe to exit nonzero.

## Typed API for J37/J52

Construct with a roster; the lifecycle is created when omitted:

```gdscript
var roster := PlayerRoster.new()
var router := InputRouter.new(roster)
var pad := PlayerRoster.Device.gamepad(0, "guid", "Pad")
router.attach_device(pad)
router.set_raw(pad, {"steer": 0.6, "throttle": 1.0, "brake": 0.0,
    "handbrake": false, "buttons": 0, "keys": []})
var frame: Dictionary = router.tick(1.0 / 60.0)
for record in frame["commands"]:
    var command: DriverCommand = record["command"]
    # record also has slot, tick, age and consumed.
    router.consume(record["slot"])
for event in frame["events"]:
    # join_request, joined, device_disconnected, device_reconnected,
    # device_replaced, pause_requested, camera, rear_view
    pass
```

- `attach_device()` / `attach_device_with_preset()` register neutral synthetic
  devices. They do not join them. `detach_device()` uses lifecycle disconnect
  and retains ownership; `reconnect()` restores the recorded fingerprint.
- `set_raw()` replaces a complete frame atomically. Keyboard `keys` is an array
  of Godot `Key` codes. Gamepad `buttons` is a `JOY_BUTTON_*` bit mask; stick and
  triggers are analog values. Missing/extra fields, nonfinite or out-of-range
  values, duplicate key codes and input from a disconnected device are refused.
- `accept_join(device, slot)` is the only automatic-to-explicit lobby claim.
  A/Enter presses emit `join_request` once per press in the lobby and never join
  by themselves. During a live attempt the request is suppressed and an
  explicit claim returns `LOBBY_ONLY` without mutation.
- `set_preset(device, BindingPreset)` validates completeness, kind, conflicts,
  deadzone and sensitivity before writing roster preference or slot controls.
  Deadzone and sensitivity are applied by `OneSlotControls`; the deadzone is
  mirrored into the roster preference. Presets follow devices, not slots.
- `tick(dt)` calls lifecycle input gates, then `SessionLifecycle.sample_input`
  for every eligible slot. Neutral-required slots are allowed to submit their
  neutral confirmation. A pause action opens lifecycle pause; camera, rear view
  and pause are edge events, not `DriverCommand` fields.
- Commands are replaced by each fresh sample and otherwise expire at age two.
  `consume(slot)` succeeds once and does not extend lifetime. Consumers should
  read the returned command in the same or next tick, never retain it as live
  input.
- `replace_device(slot, device)` supports explicit reused-index replacement.
  J20 enforces pause during a live attempt and fresh-neutral re-entry. It keeps
  slot settings/host and installs the replacement's default preset.
- `drain_events()` is a read-and-clear queue. `telemetry()` reports ticks,
  pending records, consumed and expired commands. Refusals use stable
  `InputRouter.Refusal` names; roster/lifecycle failures retain their structured
  decision dictionaries.

## Defaults and scope

Keyboard defaults follow `docs/GAME_DESIGN.md:9`: WASD and arrows are aliases for
one slot; Space handbrake, C camera, R reset, Shift rear view, Escape pause.
Gamepad defaults are left stick, RT/LT, A handbrake, Y camera, X reset, R1 rear
view and Start pause. Enter/A are lobby join requests. `BindingPreset` rejects
cross-action duplicate bindings, including aliases that collide after remap.

The design specifies adjustable deadzone/sensitivity but no numeric values.
The router therefore retains J20/OneSlotControls provisional defaults 0.15 and
1.0, and accepts deadzone [0,1) and sensitivity [0.1,3.0]. These are not
play-tested production tuning. The existing radial gamepad stick convention is
preserved through `OneSlotControls`' one-axis normalization; a future adapter
may precompose the radial X value.

No production `Input` adapter is included. J37 owns the lobby and its car/ready
UI; J52 owns the real Godot scene/controller adapter and physical hotplug.
Neither should infer join from this lab: call `accept_join()` only after the
lobby accepts the request.
