# Stormpeak Finale turbine ridge

Based on `1b107c5`. StepFun 5 Preview through Pi authored the animation and
focused validation. The coordinator shared one batched three-blade mesh
among the three turbines and reused RaceWorld's cached scenic pause binding
for Alpine and Stormpeak.

The authored 5-second period drives three fixed-phase rotors. Pausing freezes
the phase, and continuing resumes from that phase. At 60 updates per second,
the angle advances by 72 degrees after 60 updates and returns to its original
phase after 300. One-degree samples put the combined swept geometry inside the
authored 120 m width, 400 m length and 110 m height. The measured extents were
105.600 m, 360.000 m and 106.738 m. Minimum sampled road and shoulder clearance
was 90.683 m.

Stormpeak still draws 2,544 landmark triangles. The ridge adds one visual
owner, three pivots and three rotor draws. The total is 23 landmark material
surfaces across the course. The focused lab found zero new collision bodies
or shapes. These counts describe the scene. GPU time remains unmeasured.

On the pinned engine the real-scene checks passed:

| Check | Passed |
| --- | ---: |
| Stormpeak landmarks and road isolation | 52 |
| Stormpeak turbine motion, pause and swept clearance | 26 |
| Alpine cable cars and shared pause wiring | 184 |
| Metro landmarks and road isolation | 42 |

Three 1280 × 720 GL Compatibility captures from the same Stormpeak road
camera show the ridge at 0.00 s, 1.25 s and 2.50 s. The coordinator inspected
the frames on the Apple M4 Max. Logs and captures are retained under
`work/agents/continuation-20261203/stormpeak-turbine-integration/`.
