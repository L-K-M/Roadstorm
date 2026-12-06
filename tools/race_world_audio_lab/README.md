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

- One `AudioDirector`, one `AudioMixPlayer` and 16 owned engine/tire players.
- Every voice loops: tire voices loop one WAV, and each car's J22 engine-family
  voice loops its idle, load and coast layers; all eight cars report family
  engines. `tests/audio/test_engine_families.gd` covers the crossfade itself.
- The 16-voice vehicle budget counts streams: the human's family engine
  reserves two, so 15 sources fill the 16 reserved streams, and the global
  headroom equals 32 minus the streams the adapter actually holds.
- RaceWorld tags every car LOCAL or RIVAL, so the design's category
  reservations apply: the human's engine (2) and tire (1) first, then four
  rival engines, with the remaining 9 streams lent to other rivals.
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
