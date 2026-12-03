# Riviera scenery landmarks

The ordinary Riviera race now resolves three authored landmarks against
the canonical 2 m road samples. The marina sits by the coast sweep at
452 m. The village occupies terraces at 614 m. A stone lintel frames
the tunnel exit at 2,828 m. All 76 meshes and 1,584 triangles are
generated with Godot primitives from the committed recipe and builder.

StepFun 5 Preview via Pi authored the first builder. The coordinator
fit the two side landmarks into the validated plan footprints, aligned
the tunnel lintel to the authored 7 m underside, and verified the
normal teardown. The lab passed 22 checks on pinned Godot 4.7.2 with
CoreAudio. Adding a second landmark group preserved all collision
shape and body identities, masks and transforms, validation gates
and the start grid. The default headless Dummy audio driver reported
intermittent retained WAV playbacks during this focused test. Two
CoreAudio checks and the final corrected run exited cleanly.

The recipe canonical SHA-256 is
`f515c45b41b207119a8bf89131872122f23a742289a90fbc0fd9a5c761664d4a`.
The resolved data canonical SHA-256 is
`7844dabf2a194993a75db68ca35d210c7db659a689c3640e3fffa10ffbb9b881`.
The fixed camera previews in the actual Compatibility renderer are
under `work/agents/continuation-20261203/riviera-landmarks-integration/visual-lintel/`.
Race setup on this host took 6.77 s on the isolated base control and
7.02 s in the final headless integration check. These are individual
setup samples.

The captures show distinct silhouettes. The existing tunnel bank
still shows a visibly angular seam behind the lintel. Animation,
beach and tunnel art polish, full-course visibility and multi-view
performance, the other courses' scenery, and release verification
remain open.

## Compatibility renderer batching

The three landmarks now each use a merged render mesh, with 14
material surfaces across all three. The underlying 76 shapes still
produce 1,584 triangles. The focused lab passed 25 checks after
batching. The three camera previews retained the shapes and colors.

Against exact `3388708`, a matched four-view moving Riviera segment
on the Apple M4 Max reduced peak draw calls from 1,187 to 736.
Both runs submitted 120,390 peak triangles and passed 43 checks.
All 630 measured intervals in each run met the 16.7 ms frame interval
target. Frame p99 moved from 11.249 to 8.193 ms, and simulation tick
p99 measured 3.934 and 3.960 ms. The runs used four independent
scripted inputs and four 1117 by 540 viewports. This segment does
not cover complete laps, other courses, or physical controller play.

Data and screenshots live under
`work/agents/continuation-20261203/3388708-moving/` and
`work/agents/continuation-20261203/riviera-landmark-batching/`.
