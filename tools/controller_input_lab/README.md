# Synthetic RaceWorld controller input lab

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, headless. Run from the checkout:

```sh
python3 tools/controller_input_lab/run_validation.py \
  --output-dir work/controller_input_lab
```

The runner copies source (excluding Git, `work/` and `.godot/`) into a private
stage, verifies source/stage SHA-256 equality, serializes Godot with the shared
test lock, and sets private `TMPDIR`/XDG paths without overriding `HOME`. It
removes scratch by default. Logs, commands, hashes and summaries remain in the
output directory.

Checks cover the pure mapping contract, radial deadzone/normalization, trigger
ranges, existing RaceWorld actions, synthetic motion/button delivery, running
ticks, keyboard preservation, focus/pause clearing, synthetic
`Input.joy_connection_changed` disconnect/reconnect (held A cleared, race
paused, stale axes ignored, no auto-resume), Back opening the abandon confirm
during a live race (Start cannot resume behind it, A on the focused "Keep
Racing" resumes, D-pad down then A abandons), real results rematch and real
menu return. Negative controls refuse nonfinite/out-of-range raw values,
unknown devices and unknown buttons. Affected `race_world_lab` and
`race_entry_lab` headless regressions run against the same isolated stage.

This is synthetic-device evidence only. No physical controller, feel/tuning,
four-player ownership/remapping, platform, final handling or M5 acceptance is
claimed.
