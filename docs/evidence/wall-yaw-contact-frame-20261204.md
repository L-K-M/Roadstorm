# Wall-contact frame with changed final yaw

A real Jolt wall hit now has a focused regression for the collision-time
coordinate frame when the accepted final pose has changed yaw. The fixture
commits one wall witness and publishes an impact; it does not inject an event.
The 58 checks compare the event against the contacted sweep endpoint and reject
both the old segment-start and the final-yawed coordinate mappings. The
accepted yaw changes by 0.0002 radians, so this is limited-angle evidence.

The sweep adapter holds its starting basis across each segment and installs
rotation at the accepted endpoint. Segment start and end bases therefore do
not differ in yaw. The test does not claim continuous-rotation coverage or
full M1.8 acceptance. The opt-in impact and cosmetic paths, the 4 ms race
budget and broader release gates remain open.

The original test-only patch `135d60c9910dd583d0b8e1e3779535c41823386243cb095c01c5c6583c96ad7a`
was reviewed independently. Its first packaged runner patch
`7638e60b6750f1ae948a9ab5398c263adc3a92287186f6c2bf24c349bf1210d0`
was later found to create a directory through a symlink before rejecting an
unsafe path. The corrected combined patch, based on `3e5f971`, was
`f98e6c7ef5f65a015bd58bb65f43f6ada3f27554caaf8af7837052bcc96adf94`.
Two independent scoped rechecks verified the correction, real-Jolt lab,
output isolation, error paths and cleanup. The reviews and the coordinator's
correction to the earlier runner verdicts are retained under
`review/implementation/wall-yaw-*-20261204.md`.

The runner is `tools/impact_feed_lab/run_yaw_wall_contact_frame_lab.sh`; supply
the pinned engine with `--godot` or `GODOT_BIN`. The reviewed patch used a
plain unified diff, so the coordinator explicitly restored its executable bit.
The worker's earlier unbounded parity probe was stopped and excluded from
validation. It wrote a generic `/tmp/parity_base.log`; its attempted cleanup
was automatically rejected. The coordinator left it untouched because the
prior contents of that shared path were unknown. The separate bounded impact
feed lab passed its enabled/disabled trace comparison.

Hosted CI run `47409628374` passed all six jobs for preceding commit `3e5f971`,
including native headless launches on Windows and Ubuntu. That run does not
cover this later test-only addition.
