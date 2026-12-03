# Riviera view comparison and scenery instancing

The production RaceWorld now uses spatial MultiMeshes for repeated
scenery supported by the course instancer. The individual-instance
path remains available to existing callers. Road meshes, course rules
and static collision retain their existing representation.

A pinned Godot windowed probe used the real lobby and race at four
different Riviera stations on Apple M4 Max, macOS 27.0.1. It captured
120 process-frame intervals after 45 warm-up frames. The native window
was 1920×928. The render targets were 1920×1080 for one view and four
960×540 targets for four views, with scale 1 and VSync disabled.

| Candidate | Views | Frame p99 | Peak reported draws | Peak reported triangles |
| --- | ---: | ---: | ---: | ---: |
| GL Compatibility, individual scenery | 1 | 5.373 ms | 490 | 18,642 |
| GL Compatibility, individual scenery | 4 | 10.843 ms | 3,315 | 123,316 |
| Forward+ Metal, individual scenery | 1 | 16.996 ms | 13 | 18,642 |
| Forward+ Metal, individual scenery | 4 | 17.081 ms | 105 | 123,316 |
| GL Compatibility, instanced scenery | 1 | 4.490 ms | 125 | 19,740 |
| GL Compatibility, instanced scenery | 4 | 5.870 ms | 656 | 98,382 |

The three capture runs passed 71 checks each. The four-view GL
capture before and after instancing kept the road edge, scenery,
car and HUD readable at the sampled locations. Forward+ looked
darker with the same look settings. GL Compatibility remains the
default. Draw-call counters come from each renderer and are meaningful
within the corresponding renderer comparison.

After switching the real RaceWorld call site, the headless local
exhibition lab passed 155 checks. The six-course player-cadence lab
passed 218 checks and the scripted player finished all twelve runs.
Longshot grids still recorded one rival finish on Canyon and zero on
Stormpeak, as observed earlier.

The frame comparison held simulation poses fixed during sampling.
Live multi-lap budgets, hardware controller checks and other
operating systems remain open. Raw captures and logs are in
`work/agents/continuation-20261203/j53-riviera-render-witness/`
and `j53-instancing-candidate/` under the same parent.
