# Six-course split-screen start benchmarks

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, Apple M4 Max, GL
Compatibility, exact game source `f36aef6`. A private driver exercised the
ordinary local lobby and eight-car exhibition on every course with one to
four seats. The renderer window was 1280 × 720 with VSync disabled. The
four-view rig rendered four 960 × 540 targets. Each layout used 300 warm-up
frames followed by 360 wall-clock samples while independently scripted
drivers moved all joined cars. The probe checked distinct cameras and
HUDs, one shared world, a spare quadrant only at three seats, and a
listener per seat.

| Circuit | 1 view p99 | 2 views p99 | 3 views p99 | 4 views p99 |
| --- | ---: | ---: | ---: | ---: |
| Riviera Run | 6.565 ms | 7.280 ms | 8.504 ms | 8.441 ms |
| Alpine Switchback | 7.226 ms | 7.178 ms | 8.022 ms | 11.050 ms |
| Emerald Rally | 7.043 ms | 7.496 ms | 8.324 ms | 7.966 ms |
| Canyon Voltage | 7.303 ms | 7.852 ms | 9.027 ms | 10.300 ms |
| Metro Sunset | 7.970 ms | 8.666 ms | 10.641 ms | 10.784 ms |
| Stormpeak Finale | 7.267 ms | 7.331 ms | 8.400 ms | 10.852 ms |

All 774 checks passed across the 24 cases. All 8,640 frame intervals
were within 16.7 ms. The highest observed frame interval was 11.671 ms on
four-view Metro. The highest synchronous race-tick p99 was 4.118 ms on
four-view Alpine. The largest observed four-view submission was 1,371
draw calls and 153,658 triangles summed across subviews.

These are moving starts on the provisional kinematic backend. Full laps,
divergent positions around each course, physical input, audio perception,
independent GPU timers, and the M8 reference machines remain unverified.
One screenshot per four-view course, the dated log, and the private driver
are under `work/agents/continuation-20261203/f36aef6-layout-matrix/`.

- Driver at `source/tools/layout_matrix_witness.gd` SHA-256
  `eb230323c5439ef34a966c0088d023bf3509f73825450297dc3199ed053bf462`.
- `matrix.log` SHA-256
  `28d330b20e9df845e6976b83a86b0cdd76637828e5e9a37b52951ac51625b287`.
