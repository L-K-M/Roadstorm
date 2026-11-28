# Road-strip seam support laboratory

Gated regression check for the M2.1 road-strip seam support gap, built on the
measurement that first exposed it. It is not M2.1 acceptance and does not claim
a car falls through or that a car can cross a seam at speed.

Every scenario reuses the real
`RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame -> RoadStripBaker`
path and the real `GroundSupportProbe` with real Jolt rays. Each bake's real
`ConcavePolygonShape3D` chunks are instantiated under separate `Node3D`
containers, and one `CharacterBody3D` with the default
`GroundSupportProbe.Config` and matching `BoxShape3D` is probed. All queries
are real Jolt rays at 60 Hz fixed-fps.

## Scenarios

| Scenario | Fixture | What it measures |
| --- | --- | --- |
| `banked_bend_fixed` | `tools/road_frame_lab/fixtures/road_frame_open_banked_bend.json` | The original fixed-pose gate: exact interior frame rows across lateral fractions plus a +1 mm forward control, world-upright and car-rolled, at `max_segments_per_chunk` 1 and a single-chunk control. |
| `swept_driving` | same banked bend | The probe body is really translated along the road at a constant 10 m/s, one support sample per 60 Hz tick, at one segment per chunk and a single-chunk control. The run records the closest approach to a shared row and the number of hull-straddling poses. |
| `tight_curvature` | `tools/road_strip_seam_lab/fixtures/road_strip_seam_tight_arc.json` | An authored 16 m radius quarter arc with 20 m approach and exit. Centre and lateral-fraction support at exact shared rows, world-upright and road-frame, at one segment per chunk and a single-chunk control. |
| `rapid_grade` | `tools/road_frame_lab/fixtures/road_frame_open_rapid_grade.json` | The committed near-vertical grade. Centre and lateral-fraction rays at exact shared rows, world-upright and road-frame. The probe's legal-normal envelope excludes the wall, so the scenario gates the raw centre-ray hit (geometric seam closure) and reports the legal-support exclusion. |
| `closed_loop` | `tools/road_frame_lab/fixtures/road_frame_closed_loop.json` plus `tools/road_strip_seam_lab/fixtures/road_strip_seam_closed_loop.json` | The committed sharp-cornered closed fixture is recorded through the real path (open frame refusal, then baker `flipped_triangle` at the corner). The authored 16 m constant-radius closed loop is baked as a derived open strip and measured at the loop-closure row and the interior shared rows. |

The banked-bend fixed-pose gate is unchanged: a centre miss or an ungrounded
pose at an exact shared row fails the run for the remedied baker, in both the
world-upright and car-rolled sets and in the single-chunk control. The new
ground scenarios apply the same gate. The pre-remedy candidate reported 26
centre misses and 11 ungrounded poses at one segment per chunk on the banked
bend, against zero of each with a single chunk.

## Commands

Run from a private plain source archive with the publisher-pinned Godot editor:

```sh
godot --headless --path <private-project> --import --quit-after 1
godot --headless --fixed-fps 60 --path <private-project> \
  --script res://tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd
godot --headless --fixed-fps 60 --path <private-project> \
  --script res://tools/road_strip_seam_lab/failure_probe.gd
```

The failure probe awaits physics frames before it reports, so it must not be
given `--quit-after 1`: under that flag it prints nothing and exits 0, which
would read as a pass. Run it without the flag and require a nonzero exit.

## Measured outcomes

Recorded 2026-11-28 with `4.7.2.stable.official.ed1daf0bf`, real Jolt, 60 Hz
fixed-fps, from a private plain source archive with private `HOME`/`TMPDIR`/XDG.
The validator exited 0 with `cases=29 checks=95 checks_failed=0`,
`total_poses=2968`, `total_rays=14840`.

| Scenario | Cases | Checks | Poses | Centre misses | Ungrounded | Notes |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `global` | 0 | 3 | 0 | 0 | 0 | config, hull and physics-backend checks |
| `banked_bend_fixed` | 5 | 16 | 690 | 0 | 0 | k=1 upright 0/0, k=1 rolled 0/0, k=1024 0/0 |
| `swept_driving` | 2 | 16 | 558 | 0 | 0 | 279 ticks per k, 46.5 m translation, closest shared-row distance 0.0 m, 278 hull-straddling poses |
| `tight_curvature` | 6 | 16 | 640 | 0 | 0 | 32 exact rows x 5 lateral fractions x 4 configurations; every centre ray hit |
| `rapid_grade` | 6 | 11 | 60 | 15 (world-upright, per k) | 15 (world-upright, per k) | 15/15 centre rays hit and are rejected `steep_normal`; road-frame probes 15/15 refused by the upright gate |
| `closed_loop` | 10 | 28 | 1020 | 0 | 0 | given fixture refusals recorded; rounded loop 50 interior rows and 2 closure rows per k all supported |
| `harness` | 0 | 5 | 0 | 0 | 0 | fixture-pipeline and work-cap checks |

The rapid-grade centre misses and ungrounded poses are reported, not gated as
seam failures: the fixture is a near-vertical wall, the probe's
`min_up_dot = 0.5` legal-normal rule rejects its surface normal (measured
maximum road-normal up-dot about 0.11), and the raw centre rays still hit the
collision surface at every exact shared row. A centre miss on that fixture is
therefore a probe-envelope exclusion, not a seam gap. The gate for that
scenario is the centre-ray hit plus the legal-support exclusion.

## Failure probe

`failure_probe.gd` is a seam-specific negative control rather than a bare
boolean. It bakes the banked bend at one segment per chunk and runs the real
probe twice: with the chunk collision stage, where every shared-row pose must
be supported, and with no collision stage at all, where every pose must miss.
It then repeats the contrast for the swept-driving scenario. The deliberate
failing assertions make it exit 3.

Recorded with the same engine: exit 3, `checks=12 checks_failed=2`, evidence
`fixed_pose_supported_misses=0`, `fixed_pose_bare_misses=115/115`,
`swept_supported_misses=0`, `swept_supported_ungrounded=0`,
`swept_bare_misses=279/279`. The only failures are the two deliberate ones.

## Limits

- Diagnostic baseline only: no car dynamics, no drivability claim, no scene
  integration. A measured centre-miss gap would be a baseline, not proof of a
  car falling through; a clean result is not a seam-safety certificate.
- The gated numbers cover the sampled poses on these fixtures only. Point rays
  have no skin or radius, so a seam can still fall between the five sample
  points.
- The closed-loop measurement uses a derived open table: the real open frame
  transport refuses closed tables, so the planar constant-radius loop's ordered
  samples are re-labelled `open_start`/`open_end` and baked as an open strip.
  The loop-closure row therefore remains a terminal row of the open bake, not a
  true closed-chunk shared row. The committed sharp-cornered closed fixture
  cannot be baked at all: its corner quad twists and the baker refuses it with
  `flipped_triangle` at every tested spacing from 0.5 m to 4.0 m.
- The rapid-grade scenario measures a wall. The probe's documented slope limit
  excludes it; the scenario gates the raw centre-ray hit instead of legal
  ground support.
- The swept-driving body is moved by directly setting its transform each tick;
  it is not a physics-driven car and no contact or depenetration behaviour is
  exercised.
