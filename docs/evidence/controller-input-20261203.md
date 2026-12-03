# Synthetic RaceWorld controller input evidence

Date: 2026-12-03. Engine: Godot `4.7.2.stable.official.ed1daf0bf`.

## Scope

This slice adds one local controller slot to the kinematic RaceWorld prototype.
Left-stick steering uses a radial 0.15 deadzone and preserves direction outside
the deadzone. Right and left triggers control throttle and brake. A is
handbrake, Start pauses, Back returns to the menu, and Y requests a rematch from
the results state. Released buttons are removed from held state. An all-neutral
controller preserves the existing keyboard command; an active controller
command replaces it.

The mapping refuses unknown devices, nonfinite samples and out-of-range raw
values. Unknown buttons do not change state. Motion is sampled once per fixed
tick rather than accumulated in the event handler. Focus and pause transitions
clear held controller buttons and keyboard actions.

## Reproduction

```sh
python3 tools/controller_input_lab/run_validation.py \
  --output-dir work/controller_input_lab
```

The runner uses a private source stage and verifies source/stage SHA-256
equality before execution. It serializes Godot with the shared test lock, uses
bounded `timeout` processes, and redirects Godot's macOS `user://` data through
a unique custom-user-directory symlink into the private stage. It never
overrides `HOME`, mutates Git or writes the shared `.godot/` cache. The symlink
and stage were removed after the run.

Artifacts are retained in
`work/agents/controller-input-coordinator-final/`. All seven commands exited 0
with no unexpected engine errors: import, three parse checks, the controller
lab, RaceWorld regression and race-entry regression.

| Check | Result |
| --- | --- |
| Synthetic controller mapping and delivery | 62 checks, 0 failed |
| RaceWorld regression | 5/5 cases, 117 checks, 0 failed |
| Race-entry regression | 29 checks, 0 failed |

The synthetic lab includes negative controls for nonfinite and out-of-range
samples, unknown devices and unknown buttons. It exercises running ticks,
keyboard preservation, focus/pause clearing, results rematch and menu return.

## Frozen source hashes

| Path | SHA-256 |
| --- | --- |
| `src/input/controller_map.gd` | `ee21aa2dcf4320fc32bb1f1f6f64f0a1cf6c5324fe50fe285c602206f5ceb988` |
| `src/presentation/race_world.gd` | `78939554918bc57517895ab2e593802b74a0fae01d624fbb13765153ca997f01` |
| `tools/controller_input_lab/run_validation.py` | `24490ea686a0c9bf2457e8ad338f3c141a81d84a6e501e6aa6e9302927603788` |
| `tools/controller_input_lab/validate_controller_input.gd` | `8b0ec4c5e7a0e72542e70c4967f5807937d69d6facdae89ede6e6181c73bcfe0` |

## Limitations

This is synthetic-device evidence only. No physical controller was connected.
It does not verify device compatibility, handling feel, remapping, four-player
controller ownership, platform behavior, audible output, Jolt driving or M5
acceptance.
