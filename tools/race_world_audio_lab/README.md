# RaceWorld audio integration lab

Focused pinned-Godot validation for the kinematic RaceWorld audio integration.
The lab uses the dummy audio driver and proves structure, deterministic mix
targets, profile mapping, lifecycle and teardown only. It cannot prove audible
quality, comfort, speaker output or M3/M5 acceptance.

```sh
sh tools/race_world_audio_lab/run_validation.sh --case all \
  --timeout 120 --overall-timeout 180
```

The runner stages the current tree in a disposable project, verifies the pinned
engine, imports privately, uses private TMPDIR/XDG paths without changing HOME,
and runs bounded commands under the shared Godot lock. `--private-dir` preserves
a fresh stage for debugging; `--log` retains validator output.

The integration case verifies:

- One `AudioDirector`, one `AudioMixPlayer` and 16 owned engine/tire voices.
- Stable car IDs 0..7 independent of rank and complete deterministic mix updates.
- Profile music/effects volume mapping, limiter and global voice headroom.
- Pause, focus-loss, focus-regain and non-racing mute/pause behavior, including
  a focus-out notification pausing the simulation until an explicit resume.
- Looped race music whose `loop_end / mix_rate` matches the manifest's 60 s
  under the default QOA import, with the old byte-count formula kept as a
  negative control, and zero leaked `AudioStreamPlayer` nodes after menu
  return.
- Degree-valued drift slip (10 degrees) reaching and being accepted by the mix.
- Atomic refusal of duplicate, nonfinite and null mix inputs.
- Visible, atomic refusal of invalid profile volume with partial audio cleanup.

The intentional-failure case must exit nonzero and report `pass:false`.
