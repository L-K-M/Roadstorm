# Player-cadence race check

Run a menu-to-results check in a pinned Godot source snapshot.

```sh
tools/play_check_lab/run_validation.sh --output work/play-check
tools/play_check_lab/run_validation.sh --windowed --output work/play-check-windowed
```

The lab selects Sparrow and Longshot on each catalog course through the real
menu. A synthetic W key drives the first 60 racing ticks. The built-in lab
driver supplies the rest of the steering and throttle while the normal
scene advances one fixed simulation tick per active frame. Each row reports
the first 300 ticks' recoveries, speed at tick 600, human and rival finish
results, and the actual results buttons. The windowed run also writes running
and results PNGs for every pair.

`--source REF` checks a frozen historical version. `--course-limit` runs a
shorter subset for diagnosing a failure. Each run keeps the exact source
SHA and logs in the chosen output directory. The full run covers single-player
kinematic scene flow. Opponent pacing and hardware have separate gates.
