# Attributable impact timing record

Date: `2026-12-04T16:37:26Z`.
Engine: Godot `4.7.2.stable.official.ed1daf0bf`, Jolt Physics, headless, fixed 60 Hz.
Host: `Mac16,9`, Darwin `27.0.0`, macOS `27.0.1` (`26A434`), ARM64, 14 CPUs,
38,654,705,664 bytes reported physical memory. Load averages after sampling:
`2.75 5.98 7.85` (1/5/15 minutes).

## Method

`tools/attributed_impact_lab/attributed_impact_benchmark_entry.gd` runs two
independent real-Jolt head-on pairs (four cars) for three variants:

- `disabled`: default capture off, no feed.
- `capture_only`: ordered witness capture on, no feed.
- `capture_feed`: capture on and `RaceImpactFeed.accept()` on every tick.

Each variant uses `20` warm-up ticks and `1000` measured ticks. Three sequential
processes were run on the final source, giving `3000` measured samples per
reported series. Bodies reset to the same tick-start poses before every tick.
The feed variant uses increasing tick indices and a fresh feed per process.
Tick and feed durations use `Time.get_ticks_usec()`. Percentiles use the
nearest-rank method over the combined raw samples.

Reproduce from the plain source snapshot:

```sh
GODOT_BIN=/path/to/pinned-godot \
  tools/attributed_impact_lab/run_attributed_impact_lab.sh
TMPDIR=/assigned/tmp XDG_DATA_HOME=/assigned/data \
  XDG_CONFIG_HOME=/assigned/config XDG_CACHE_HOME=/assigned/cache \
  godot --headless --fixed-fps 60 --path . \
  --script res://tools/attributed_impact_lab/attributed_impact_benchmark_entry.gd
```

Raw logs are retained outside the patch at
`work/agents/release-resume-attributed-impact/evidence/attributed-impact-benchmark-round1.log`,
`round2.log` and `round3.log` in the same directory.

## Results

Microseconds per tick. Feed time is separate from tick time.

| Variant | Series | Count | Mean | p50 | p95 | p99 | Min | Max |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| disabled | tick | 3000 | 548.127 | 538 | 604 | 634 | 516 | 690 |
| capture_only | tick | 3000 | 613.058 | 604 | 675 | 711 | 579 | 864 |
| capture_feed | tick | 3000 | 619.744 | 612 | 684 | 712 | 585 | 852 |
| capture_feed | feed | 3000 | 299.629 | 293 | 333 | 355 | 280 | 449 |

The legacy resolver digest was identical in every round and variant:
`404b3845975b41d4b140b14fc9fa4e6186fd847aef4224143d03d67dab53af25`.

The capture-only witness digest was stable at
`8a847c44476f3e1a611826c6d47ce78d9b7a9c5a9682f41a24ba28f3691a6ec4`.
The capture-feed digest records the first increasing tick index and was stable
across rounds at
`9206cefdb1f105e185edcf1b49748c0ff44c2460c09efe3cfe7bc1c40ae21433`.
Each capture-feed round published `4` events and retained `4` events. Later
measured ticks coalesced the same sustained contact identities instead of
publishing duplicate ledger records.

## Limits

This is a small local laboratory workload, not a full race or four-view
benchmark. The slightly lower capture-feed tick mean relative to capture-only
is host/order noise, not evidence that feed work makes physics cheaper. No
confidence interval, cross-platform result, rendering measurement or 4 ms race
budget conclusion is claimed. Capture remains opt-in and off in production.
