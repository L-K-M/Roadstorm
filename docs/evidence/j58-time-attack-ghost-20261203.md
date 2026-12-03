# Time Attack personal-best ghost

A legal flying lap records world transforms at 20 Hz relative to its measured
start-line crossing. Capture interpolates the two adjacent committed 60 Hz
poses. The ghost uses the selected car mesh with a translucent material and
runs as presentation only. It appears after the timing line and can be
hidden or shown with G. The current ghost captures position and rotation.
Separate wheel and drift animation remain open.

The binary record is size-bounded, verifies its payload digest and is stored
under the SHA-256 of the complete file. The profile publishes the index only
after read-back verification. Playback validates the active configuration,
car, assists, course, handling and engine identity together with the recorded
best time. An equal time leaves the existing profile alone. A faster time can
save without a ghost when storage is unavailable, and drops the older ghost
index for that record. Unreferenced blobs are retained. Cleanup policy for
those blobs is open.

## Verification

- Pinned Godot 4.7.2. On the normal menu-to-race path, the Riviera Comet
  produced a 64.645910 s legal flying lap with 46 gates. The verified blob
  accompanied the profile best. Retry loaded it, kept it hidden in the
  run-up, and showed it during the timed lap. An off-edge seam remained
  invalid and paid no reward.
- Private full project on the 7dd5027-equivalent input closure, with the
  ghost changes applied. Headless 30 checks. Windowed GL Compatibility at
  1280×720, 31 checks and a manually inspected capture showing the ghost and
  player car. Artifacts under
  `work/agents/continuation-20261203/j58-ghost-live/visual2/`.
- Ghost codec and playback 132 checks, record book 107, filesystem store 38,
  and Time Attack timer 65. All deliberate failure controls rejected.
  Two simultaneous filesystem writers produced one verified blob with no
  transient staging files or locks.
- The initial integration reproduced a failed profile seal with its old
  checksum. It now uses the profile serializer, with a duplicate candidate
  for the optional ghost index. The record lab checks an equal time and a
  faster time that lacks a replacement ghost.
- Scope covers Riviera and a stock Comet in the real race path. Course-wide
  timing and medal calibration, garage loadouts, and native-platform
  verification remain open.
