# Course content expansion source evidence, 2026-12-03

Scope: three additional original closed-loop source recipes and a focused
validation lab. This is source-content evidence only. It is not M2.7 or M7
acceptance, final visual/design approval, measured handling evidence or release
readiness. Riviera and central scene/project files are unchanged.

## Added recipes

| Course ID | Name | Length m | Frame count | Gates | Reset anchors | Grid slots | Clearance checks |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `course.alpine_switchback` | Alpine Switchback | 4407.382298041096 | 2205 | 56 | 90 | 8 | 733 |
| `course.canyon_voltage` | Canyon Voltage | 4941.42689354466 | 2472 | 63 | 100 | 8 | 815 |
| `course.stormpeak_finale` | Stormpeak Finale | 5153.825948801724 | 2578 | 66 | 105 | 8 | 853 |

Each recipe uses the existing `roadstorm.road_source.v1` schema, twelve closed
spans, finite numeric data, route-local surface IDs, explicit start-grid and
scenery-exclusion tags, and original section/theme metadata. The cohort uses
asphalt, concrete and gravel only.

The three recipes share a twelve-knot topological family while varying scale,
elevation, width, banking, surfaces, section tags and themes. They are not yet
proven to provide three sufficiently distinct driving layouts. Topology and
section-rhythm differentiation remains a design-review item before final
course acceptance.

## Commands and results

Working directory: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`.

```sh
python3 tools/course_content_lab/run_validation.py --timeout 120
```

The worker completed two independent passing runs. The coordinator then
removed the runner's private `HOME` override, leaving private `TMPDIR` and XDG
cache/config/data paths, and reproduced the complete wrapper:

- Source gate: exit 0.
- Godot import and all three validators: exit 0.
- Alpine Switchback: 2,402 checks, 0 failed.
- Canyon Voltage: 2,650 checks, 0 failed.
- Stormpeak Finale: 2,762 checks, 0 failed.
- Total: 7,814 Godot checks, 0 failed.
- Negative controls detected: nonclosed geometry, duplicate gate stations,
  invalid cohort surface ID and missing start grid.

The coordinator summary is
`work/agents/course-content-coordinator-summary.json`; its private run directory
is `work/course_content_lab/run-h1_g2oqn`.

The runner stages a disposable source tree under `work/course_content_lab/`,
uses the pinned Godot `4.7.2.stable.official.ed1daf0bf`, bounds every engine
command to 120 seconds, and does not use a shared `.godot/` cache or mutate Git.

## Validation

The Python source gate checks exact schema keys, finite vectors, closed spans,
unique section IDs, design width/bank bands and the cohort surface allowlist.
The Godot validator uses the committed source parser, arc sampler, transport
frame builder, scene baker, progress builder and clearance component. It checks
deterministic 2 m sampling, closed transport, scene-description baking, gate
spacing no greater than 100 m, one progress wrap, eight on-table grid slots,
reset anchors, starter-car clearance and independent regeneration hashes.

Gates are lab-authored through the existing progress option. They are not new
source-schema fields or final authored checkpoint placement.

## Hashes

File SHA-256 values are identical across both worker runs and the coordinator
run:

| Path | SHA-256 |
| --- | --- |
| `content/courses/alpine_switchback.json` | `8f98e704f0a2bc2b7b5871f30405fe71b954bb423d755f57e1b6a40139ea8616` |
| `content/courses/canyon_voltage.json` | `42fdbc7a6a8658095c80eb756a71156b4b3a919bdf0bbc4d8f6546a244526ff6` |
| `content/courses/stormpeak_finale.json` | `ddb36a903e564592290abdde98aa5ad3de365e2805ce526f5ec01048bafa70ca` |
| `tools/course_content_lab/courses.json` | `88d0281fb3aba6e78a3ac4223a17f2cf95ebeb70050a7172e171afdb2b5da0ad` |
| `tools/course_content_lab/run_validation.py` | `d12f7248078ae18a771e0601d28573a11c915c5139ff690690c2419b256fa210` |
| `tools/course_content_lab/validate_course_content_lab.gd` | `1af5a29fca78dec81d6b501e2d394f6c92a5bc8a82e8c86b0501ecd253e4cc38` |
| `tools/course_content_lab/validate_source.py` | `c8f675692aef100235d191871d8c414420559aadafbddca0b88139df61942efc` |

Canonical source-document SHA-256 values reported by Godot:

| Course | Canonical source SHA-256 |
| --- | --- |
| Alpine Switchback | `53a73aa0989c22f7cc09c7d6f89a4a414836125b69ded3255e360a556c0b7044` |
| Canyon Voltage | `70b333924d195ad868f63b920e41bcc336a18f71afa85b4707b4dfe2f18c1f7d` |
| Stormpeak Finale | `2c6a11062b3a58d12eef38184f217679396ff5c6e0b4a6a89057e4c3718d8da0` |

Derived frame, scene, progress and clearance hashes are preserved in each
`COURSE_CONTENT_LAB_SUMMARY` record in the private run logs.

## Limitations

- No car was driven. Lap pace, handling, curvature suitability, recovery,
  contact behavior and full-course completion remain unmeasured.
- No rendered visual review, final art, runtime occupancy, illegal-intersection
  check, controller verification or platform export was performed.
- Static clearance uses existing generated scenery bounds, not final landmark
  placement.
- The shared twelve-knot topology is provisional and requires design review.
- No central roster, asset manifest, release manifest or package was changed.
