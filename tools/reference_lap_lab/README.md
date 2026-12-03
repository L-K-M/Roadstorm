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
timing gates, and human experience validation.

## Optional Arcade Rush mistake calibration

```sh
tools/reference_lap_lab/run.sh --rush-calibration work/rush-riviera \
  course.riviera_run car.balanced_starter
tools/reference_lap_lab/run.sh --rush-calibration --private-source work/rush-canyon \
  course.canyon_voltage car.balanced_starter
```

The calibration mode keeps the default runner, five-clean-run/results format,
Time Attack captures and deliberate full-lock failure probes unchanged when the
flag is absent. It measures one car/course at a time with a retained warm-up,
five clean one-lap standing starts, and four additional one-lap attempts. Each
additional attempt applies the same ordinary mistake in a different quarter.
All nine attempts are retained in `measurements.json`; a failed or dirty run is
written with its abort reason and makes validation fail. It is never dropped or
replaced. The separate `validate_calibration.py` recomputes every median, margin,
variation and sector sum from the raw attempts.

The mistake starts on the first racing tick at or beyond 25% into the selected
quarter and lasts exactly 30 physics ticks (0.5 s). It releases throttle, applies
0.60 brake and adds 0.45 steering to the otherwise unchanged clean command, then
restores that controller. This is a reproducible late-braking/oversteering
proxy, not a claim about human behavior. Actual trigger station, observed start
station, tick numbers and all 30 command records are retained. The mistake is not
selected by observed loss, and no threshold is adjusted to make a run pass.

For each quarter, the clean reference is the median of five clean sector times.
Rookie margin is `max(0, mistake_sector_us - clean_median_us)` using the completed
mistake in that quarter. Expert variation is `max(clean_sector_us) -
min(clean_sector_us)`. These deterministic repeats can legitimately produce zero
Expert variation. That is a controller repeatability measurement, not measured
human variance. Candidate budgets apply the production integer round-half-up
rule with factors 1.20 and 1.02 respectively; they are development proposals, not
frozen Event data.

Every attempt binds the source archive SHA and source revision, course ID and
source SHA/revision, car recipe SHA, stock configuration hash, fixed seed,
policy revision, motor/handling mapper, simulation, motor, body adapter,
Arcade Rush timer and adapter content hashes. The event binding is explicitly
recorded as absent because EventConfig has no Arcade Rush mode; the real
ArcadeRushRace adapter supplies the production timer binding. Lab quarters are
the adapter's quarter distances, not authored final production gates.

`--private-source` measures the current plain snapshot without any Git command
that modifies state. Set `ROADSTORM_SOURCE_REVISION=<commit>` to record its base
revision; `source-sha.txt` binds the actual exported bytes. The default
non-private mode archives exactly `HEAD`, so commit the lab extension before
using that mode for an exact committed-snapshot capture. Neither mode writes to
the source archive or a shared Godot home. Outputs include `source-revision.txt`,
`source-sha.txt`, `import.log`, `measurements.log` and `measurements.json`.
