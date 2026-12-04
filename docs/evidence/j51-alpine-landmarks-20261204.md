# Alpine Switchback landmarks

The committed Alpine scenery recipe now places a waterfall at 550 m,
a cable line and cabins at 2,036 m, and snow-capped peaks with a distant
viaduct at 2,378 m. The three render meshes use 12 material surfaces and
produce 2,301 triangles. They are static. The existing road deck and piers
remain the drivable viaduct.

StepFun 5 Preview via Pi authored the static layout. The coordinator
turned the waterfall face toward the road and refined the peak silhouettes
after reviewing captures. Pinned Godot 4.7.2 passed 26 checks through the
Alpine Practice scene. The checks cover authoring envelopes, at least 6 m
of overhead clearance, unchanged road physics bodies and masks, start grid
and progress gates. The adjacent Riviera lab passed 25 checks.

Four fixed road-level captures were taken at 500, 1,980, 2,280 and 2,450 m
in the Compatibility renderer on the Apple M4 Max. They are under
`work/agents/continuation-20261203/j51-alpine-integration/visuals-tuned/`.
The waterfall and cable cues are visible on approach, and the smaller
peaks keep the route horizon clear. The waterfall and cabin animation,
moving multi-view performance, and final art remain open. Rerun the
checks if Alpine's road or scenery recipe is reshaped.
