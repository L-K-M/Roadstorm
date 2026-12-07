# Vehicle feedback teardown probe

This bounded, muted probe creates and tears down 50 `VehicleFeedbackPlayer`
instances while the scene tree advances. It tracks weak references to both
streams and their active playback objects, then checks that they are released
and that node and orphan counts return to their starting values. It does not
test audible quality, the race audio mix, other platforms, or long sessions.

From an imported scratch copy of the project, run the pinned Godot binary:

```sh
godot --headless --audio-driver Dummy --path /path/to/scratch --script res://tools/audio_shutdown_lab/stress.gd
```

On macOS, repeat with `--audio-driver CoreAudio`. Each positive run must exit
zero, print exactly one `AUDIO_STRESS_RESULT` with `pass: true`, and have no
engine errors or warnings. The probe mutes the master bus. To check that it can
detect retention, repeat with each of `-- --retain-first`,
`-- --retain-stream`, and `-- --retain-playback`; each must exit nonzero and
report `pass: false`. Use an external timeout when automating these runs.

Each cycle uses the component's minimum 8 kHz sample rate and 100 ms loops,
plays for 120 ms, tears down the player and lets the scene tree advance for
50 ms; a final 500 ms drain precedes measurement. These waits are wall-clock
time with the scene tree advancing, not scene timers: the engine releases a
stopped playback only after its audio driver thread mixes again, in real time,
and `ci.sh labs` runs labs with `--fixed-fps 60`, which turns off real-time
synchronization (with scene timers the whole probe took under 100 ms there
and every object still looked retained). Playback position and the number of
loop wraps are not measured. This does not establish that an immediate process
exit is free of audio shutdown warnings: playbacks stopped within one driver
mix period of exit are never released and are reported as leaked ObjectDB
instances (`docs/evidence/quarantine-raceworld-20261207.md`).
