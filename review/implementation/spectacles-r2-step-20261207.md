# Roadstorm Round 2 independent review

Scope: read-only review of `work/agents/spectacles/fix-r2.diff` as applied in
`work/agents/sp2-verify/source/`. I did not run Godot, builds, exports, agents,
network access, or modify anything outside this report and `scratch/`.
Notation: `SRC/` is `work/agents/sp2-verify/source/`; `LOG/` is
`work/agents/spectacles/logs/`. Runtime conclusions rely on supplied evidence.
## Important findings

None. No important correctness, setup-ordering, collision, digest, test-validity,
or evidence issue remains in this change.
## 1. Stall diagnosis and real-race impact

The probes support the diagnosis: 2,000 direct ticks produce 9.5/8.9 s frames,
3,700 produce 30.3/27.4 s, audio teardown reduces the latter to 79/65 ms, and
yielding every 60 ticks reduces it to at most 11 ms (`LOG/r3-stall-2000-plain.log:4`,
`LOG/r3-stall-3700-plain.log:4`, `LOG/r3-stall-3700-noaudio.log:4`,
`LOG/r3-stall-3700-yield.log:4`). The isolated player probe reproduces the
two-frame, roughly quadratic `volume_db` backlog, while `pitch_scale` does not
(`LOG/r3-volume-20000-volume_db.log:3`, `LOG/r3-volume-40000-volume_db.log:3`,
`LOG/r3-volume-40000-pitch_scale.log:3`). The exact engine mechanism is inferred,
not proven from engine source, as the evidence acknowledges.
The real-race bound is structurally justified: production commits ticks only
from `RaceWorld._physics_process` (`SRC/src/presentation/race_world.gd:1370-1371`),
so Godot's eight-step cap bounds the backlog. Focus loss pauses the world
(`SRC/src/presentation/race_world.gd:2831-2838`). The engine-path probe shows
13 ms normally, 17 ms after an eight-tick hitch, and 14 ms after pause resume
(`LOG/r3-hitch.log:3-5`). Four-player local and eight-car races use the same
16-voice mixer, so player/car count adds no unbounded write path; a four-player
hitch was not separately measured.
Per-tick `volume_db` setting is not shown to warrant a production fix: 40,000
setter calls cost 7 ms in isolation, and real-race backlog is capped. The
redundant second mix apply each tick is optional cleanup (M1).
## 2. World-test validity

The test still uses real RaceWorld and manually commits every tick. RaceWorld
physics/process are disabled, and `_step` yields only after eight commits
(`SRC/tests/presentation/test_riviera_spectacles_world.gd:83-86,389-395`), so
pumped frames cannot advance the race. Slow and pumped runs have the same solo
start tick 3205, local start tick 1509, pose, and timeline SHA
(`LOG/r3-world-1.log:8`, `LOG/r3-world-2.log:8`). The intentional-failure path
reaches its deliberate check and exits 1 with 36 checks and one failure
(`LOG/r3-world-fail.log:8-9`).
Frame pumping removes the artificial thousands-of-ticks-in-one-frame backlog,
not real-race behavior. The sight check is deliberately narrow: head-versus-tree
occlusion, not FOV or every rendered occluder
(`SRC/tests/presentation/test_riviera_spectacles_world.gd:289-327`). The chase
captures independently corroborate the visible result.
## 3. Landmark/bake ordering and failure paths

Landmarks now resolve before the bake so Riviera's clearing reaches
`CourseBaker.bake` (`SRC/src/presentation/race_world.gd:424-437`). Each new early
return frees the detached landmark root: clearing failure, bake failure, scene
identity mismatch, and instantiation failure
(`SRC/src/presentation/race_world.gd:433-450`). Spectacle-build failure also
frees landmarks and the instantiated course
(`SRC/src/presentation/race_world.gd:453-463`). I found no new failure-path leak
by inspection; there is no dedicated injected setup-failure test.
The horizon still receives the same attached landmark root
(`SRC/src/presentation/race_world.gd:464-490`). The Riviera scene-digest change
is explained by the removed trees; the other five course digests are identical
(`LOG/r3-scene-digest-base-run.log:3-8`, `LOG/r3-scene-digest-source.log:3-8`).
## 4. `tree_clearings`, consumers, and gameplay

The option defaults empty, uses inclusive station spans, and leaves all other
per-station hashes unchanged
(`SRC/src/course/generators/course_tree_generator.gd:298-306,341-388,742-777`).
Recipe overrides cannot set it because it is filtered with the other
section-selection keys (`SRC/src/course/course_scenery_source.gd:194-209,963-979`).
RaceWorld passes it only for Riviera (`SRC/src/presentation/race_world.gd:429-432`).
Trees own no collision, and the 5,400-tick kinematic/Jolt chains plus cosmetic
trace SHA are unchanged (`LOG/r3-trace-base-run-kinematic.log:13`,
`LOG/r3-trace-source-kinematic.log:13`, `LOG/r3-trace-base-run-jolt.log:13`,
`LOG/r3-trace-source-jolt.log:13`, `LOG/r3-cosmetic-base-run.log:1`,
`LOG/r3-cosmetic-source.log:1`). The clearing removes 11 left trees, changes 602
trees to 591, and allows all 52 places; sight counts are 2/45 to 52/52 at the
trigger and 1/45 to 48/52 about 100 m earlier (`LOG/r3-sight-base-run.log:3-8`,
`LOG/r3-sight-source.log:3-8`).
The four-view budget lab still plain-bakes, keeping those 11 trees and no
spectacle view, as evidence discloses
(`SRC/tools/four_view_budget_lab/four_view_budget_lab.gd:131-168`). No test or
lab digest pin disagrees with RaceWorld; supplied CI and lab runs pass. Its
“built as RaceWorld builds it” comment is stale for Riviera (M4).
## 5. Evidence and captures

The sight-line numbers match the final probe logs. The c-f before/after PNGs
support the description: no figures at 3445/3470 m before, a distant band/row
after, and a cheering left-side crowd at 3495/3520 m. The PNGs are 1280x720 and
the capture logs identify GL Compatibility/OpenGL 4.1 Metal.
## Minor findings

- **M1:** The audio path applies the mix twice per committed tick, so it writes
  32 voice volumes plus music, not 16 plus music
  (`SRC/src/presentation/race_world.gd:947,968,1452,1875-1880`;
  `SRC/src/audio/audio_mix_player.gd:243-256`). Optional cleanup, not a
  demonstrated real-race frame problem.
- **M2:** `captures/r3-before/fans_a.png` and `fans_b.png` are byte-identical and
  show the countdown HUD, although `LOG/r3-capture-before.log:5-6` labels them
  as different racing stations. The visibility conclusion uses distinct c-f
  captures, so it is unaffected.
- **M3:** The Limits section still says “No frame time or memory measurement”
  (`SRC/docs/evidence/spectacles-riviera-20261206.md:164`) despite Round 2's
  frame probes. Stale wording only.
- **M4:** The four-view lab says course mode is “built as RaceWorld builds it”
  (`SRC/tools/four_view_budget_lab/four_view_budget_lab.gd:10-13`), but Riviera
  now differs by the clearing and spectacle view. Evidence discloses this;
  only the comment/documentation needs alignment.

Verdict: No important findings; the Round 2 change is supported by the supplied evidence, with only minor documentation and test-hygiene follow-ups.
