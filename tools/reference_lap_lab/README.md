# Development reference laps

Run `tools/reference_lap_lab/run.sh work/reference-laps` from the project.
The runner exports one commit, hashes the source archive and imports it
under a private Godot home. Pass `--private-source` when testing an
explicitly prepared plain archive. Optional course and car IDs select other
committed stock combinations. The output records the revision,
archive checksum, measurements and engine logs.

The driver follows the centreline in RaceSimulation's transported road
frame. Lateral offset, sideslip velocity and heading drive steering.
Target speed comes from a fixed lateral acceleration envelope, a 120 m
braking preview and the stock car's speed limit. All driver commands are
supplied explicitly with no handbrake or tactical decisions.

The default pilot runs on Riviera with stock Comet and Sparrow at 60 Hz. Each car
and mode has a retained warm-up followed by five attempts. Time Attack
uses the 90 m run-up and its actual ordered-gate session. The standing
Arcade Rush lab starts at the seam and times the quarters against a
generous test allowance. Clean records require a completed timing
session with no recovery, off-corridor tick or wrong-way tick. The
validator also requires two retained deliberately failed runs.

These are developmental measurements on the kinematic backend. The
five fixed-seed repeats check repeatability. Calibration for medals and
Arcade Rush still needs the other courses, final handling, authored
timing gates, and measured mistake margins.
