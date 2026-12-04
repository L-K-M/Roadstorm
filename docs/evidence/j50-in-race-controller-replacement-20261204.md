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
