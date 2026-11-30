# Player roster and preferred-controls laboratory

`src/input/player_roster.gd` is a pure, deterministic `RefCounted` roster for
one to four local players, plus this directory's headless Godot 4.7.2
validation entry point and bounded isolated runner. It is the M3.1
ownership/preference slice, not an integrated input router or a product-ready
local-play implementation.

## Files

| Path | Role |
| --- | --- |
| `src/input/player_roster.gd` | owned component: device identity, slot ownership, join/leave/reassign, per-slot ready state, per-device control preference, deterministic snapshot |
| `tools/player_roster_lab/validate_player_roster.gd` | headless `SceneTree` validation entry point |
| `tools/player_roster_lab/run_player_roster_lab.sh` | pinned-engine wrapper that stages an isolated copy, imports, bounds every Godot run, and runs the pass plus deliberate-failure cases |

## Component behaviour

A `Device` is the single keyboard (`Device.keyboard()`) or one gamepad
(`Device.gamepad(index)`). A device is known only when its kind is valid and its
index is in range: keyboard index 0, gamepad index 0..`MAX_GAMEPADS` - 1. A
device owns at most one of the `MAX_PLAYERS` (4) slots and a slot at most one
device. `join()` uses the lowest free slot, or a caller-selected free slot.
`leave()` frees a device's slot. `reassign()` moves an owned device; a target
owned by a different device is refused as `DEVICE_ALREADY_OWNED` instead of
being stolen. Joining and reassigning clear the destination slot's ready state.

Each device carries one `ControlPreference`: a mapping id (`keyboard_wasd`,
`keyboard_arrows`, `gamepad_default`, or `remap_<index>` with
`0 <= index < MAX_REMAPS`) and a steering deadzone in [0, 1). Joining a device
without a stored preference assigns the provisional per-kind default
(`keyboard_wasd`, `gamepad_default`, deadzone 0.15). Preferences survive
leave/rejoin, follow the device across reassignment, and are returned as copies.
`set_preference()` validates the mapping and deadzone atomically and refuses an
unknown device, null preference, unknown or out-of-range mapping, or a deadzone
outside [0, 1).

Ready state is per occupied slot. `all_ready()` is true only when at least one
slot is occupied and every occupied slot is ready; an empty roster is false.

Every mutating method returns a `Refusal` code (`Refusal.NONE` on success) and a
refusal never mutates roster state. `snapshot()` serializes slots, preferences
(sorted by device id), player count and the all-ready flag. The roster holds no
clock, RNG or engine global state, so the same operation sequence applied to
two fresh instances produces identical snapshots.

Unimplemented seams, explicitly not claimed: real device enumeration and
hotplug, keyboard/gamepad event routing, scene/UI wiring, save/load, car
selection, assists, and `OneSlotControls` integration. `OneSlotControls` is
unchanged and remains the per-slot normalization seam. No M3.1 acceptance
claim; rendering, real device discovery and the integrated menu flow are
separate.

## Run

From the repository root, with the pinned Godot 4.7.2 binary on `PATH` (or
`--godot`):

```sh
mkdir -p work/agents/<job-id>/logs
tools/player_roster_lab/run_player_roster_lab.sh \
    --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
    --log work/agents/<job-id>/logs/player-roster-lab.log \
    --timeout 120
```

The runner checks the engine against `tools/toolchain/pin/engine.txt`, stages a
fresh private copy (project settings, `src/`, `scenes/`, this tool and the pin)
under the ignored `work/agents` tree, redirects `HOME`/`TMPDIR`/XDG caches into
scratch, serializes every engine call on
`work/agents/coordinator/godot-test.lock` with `/usr/bin/lockf`, and bounds each
call with `timeout -k 5`. It runs:

1. `godot --headless --path <private> --import`;
2. the validator pass case (exit 0, `CHECKS_FAILED=0`);
3. the same script with `-- --expect-failure` (nonzero exit, `CHECKS_FAILED>0`).

Exit code 0 means both cases passed; 1 means a check failed or the output was
invalid; 2 means unsafe inputs or an unpinned engine. The validator prints one
machine-readable `PLAYER_ROSTER_RESULT <json>` line per run and a
`CHECKS_TOTAL=... CHECKS_FAILED=...` line.

## Scope limits

- Pure headless component checks; no real device enumeration, hotplug or
  physical controller verification.
- No rendering, audio, GUI, integrated race wiring or save/load.
- Remap ids use a provisional `MAX_REMAPS` bound pending the M3 remap catalog;
  default mappings and the default deadzone are provisional starting values.
- The deliberate-failure case proves only that a failing check exits nonzero.
