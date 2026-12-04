# Explicit controller replacement during a local race

The pause menu identifies each disconnected seat. The host can select and
confirm that seat. If the host is unavailable, the lowest available local
seat can confirm while the host slot stays assigned. Pressing A on the
replacement controller after release binds its exact fingerprint to the
selected seat. B or the Cancel button clears the selection. Returning
with the original controller cancels the pending replacement. Press
Resume to continue after resolving disconnected seats.

The adapter reuses the session lifecycle and input router replacement.
A changed GUID under the same controller index can replace its selected
disconnected seat. Other seats keep their devices. The validated frame
router is refreshed once on success. Holding the pair button cannot
drive the car after resuming. A neutral gameplay sample is required
before the replacement controller can issue commands.

StepFun 5 Preview via Pi implemented the private prototype. The
coordinator repaired pairing consent, seat routing and multi-seat sample
validation before integration. On the pinned engine, the actual local
race scene passed 48 checks for the flow and refusal paths. The Garage
Cup lab completed its two three-lap races and passed 93 checks, including
ownership through the intervening lobby and the second race. The
adjacent local input, host reconnect and withdrawal checks passed
180, 35 and 34 respectively. The pure lifecycle suite passed 909 checks.

The tests used synthetic controller events. Physical pairing and
hot-plug remain open. The frozen source commands use the pinned engine
with private HOME and XDG directories:

```sh
godot --headless --path <snapshot> --import
godot --headless --audio-driver Dummy --fixed-fps 60 --path <snapshot> \
  --script res://tools/local_race_controls_lab/validate_local_device_replacement.gd
godot --headless --audio-driver Dummy --fixed-fps 60 --path <snapshot> \
  --script res://tools/local_cup_lab/validate_local_cup_garage_live.gd
```

## Solo menu and pairing follow-up

The first packaged Quick Race displayed a stray replacement button. The
debug build had a null-controller runtime error that halted solo menu
construction. A regression run on the first revision failed all twelve
normal and paused solo menu checks across the six circuits. Three more
checks reproduced repeated confirmation during pairing and selection by
an unavailable seat when all devices had disconnected.

Pairing buttons now belong to paused local races. While a seat awaits
pairing, the menu offers Cancel and keeps the selected seat fixed. A
connected host, or the lowest connected seat if the host is unavailable,
authorizes from their assigned device. If no seat remains connected, the
pause menu can authorize recovery with mouse or keyboard. Controller A
and B are handled before the GUI when selecting or pairing, so a focused
button cannot consume the event first.
