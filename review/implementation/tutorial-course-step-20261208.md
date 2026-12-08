# step review of the Riviera Run tutorial

## Round 1


Read-only review of the diff, applied source, focused tests, labs, player guides, evidence and supplied logs/captures. No commands or agents were run.

- **important** `work/agents/tutv/source/src/presentation/course_tutorial.gd:148`: Recover accepts any return to GRIP without a reset, not specifically recovery by releasing steering. `DriftPhaseModel.propose()` enters RECOVERY on a major impact and subsequently GRIP while steering remains held (`src/simulation/drift_phase_model.gd:412`, `:454`). A collision can therefore complete the recovery step without the taught action. Require an observed unwind/restored-grip path, or otherwise distinguish impact recovery from player recovery.
- **minor** `work/agents/tutv/source/src/presentation/course_tutorial.gd:211`: The new HUD panel hardcodes font sizes and ignores the solo `hud_scale` setting, unlike SpeedHud (`race_world.gd:858`) and the other HUD elements. At the supported larger scale the tutorial text does not enlarge, weakening the accessibility behavior required by `docs/GAME_DESIGN.md:240`; the evidence explicitly leaves other scales unchecked.
- **minor** `work/agents/tutv/source/tests/presentation/test_course_tutorial.gd:199`: Recover coverage checks a held drift and reset, but not impact-driven recovery with steering held, so it cannot catch the important defect above. The integration test otherwise exercises real committed ticks and fails on the unpatched base rather than merely failing to parse.

No additional stale-state, double-completion, signal-leak, non-tutorial regression or documentation overclaim was found in the reviewed paths. The bend-step limitation and absence of human/hardware validation are disclosed accurately.

VERDICT: CHANGES REQUIRED: Recover can complete on impact recovery without releasing steering

## Round 2


Read-only review of the 14-file diff, applied source at `4570da4`, base, round-2 delta, tests, logs, player guides and supplied captures. No Godot, build, network or agent was run. Paths below are relative to the repository root.

- **minor** `src/presentation/course_tutorial.gd:315-329`; `docs/evidence/tutorial-course-20261208.md:126-128,353`: HUD scale enlarges fonts, spacing and height, but not the panel width as claimed. In the supplied 1920 px captures, the bend panel remains approximately 1120 px wide at both 1.0 and 1.5; the label's scaled `custom_minimum_size.x` does not enlarge this autowrapping PanelContainer under its CanvasLayer. The 1.5 prompt is larger and still readable, so this is not a blocker, but either fix the width or correct the evidence's “every size” and “1.5 times larger panel” claims and assert the actual geometry.
- **minor** `src/presentation/course_tutorial.gd:111-115`; `docs/evidence/tutorial-course-20261208.md:106-109`: The comment/evidence says the simulation replaces the car and drift state every tick “instead of changing them.” That is true for the tutorial's kinematic path, but not generally: Jolt updates `runtime.car.heading_rad` and `grounded` in place before proposing (`src/race/race_jolt_backend.gd:503,508`), and recoveries mutate the car in place (`src/race/race_simulation.gd:754-757`). Scope the claim to the kinematic backend; the reset case is already disclosed separately.

Recover assessment: the recomputation receives the prior committed car, prior drift state, prior forward speed/contact, the executed command, tuning, fixed 60 Hz dt, and the car's committed grounded/impact-derived inputs. `RaceDriftPhase.propose` and `DriftPhaseModel.propose` copy state and do not mutate the simulation. The phase-equality guard fails closed to DRIFT. On the shipped kinematic path the inputs match; resets are excluded before event acceptance. Replaying drift on Jolt is not exercised, and the tutorial is correctly restricted to solo Practice on the default backend. No current wrong-player-completion path was found.

The simulated impact is not a collision, and the evidence says so. It does exercise the same real `_propose_drift`/`_commit_drift` path and the exact speed-loss input that classifies a major impact; the supplied old-rule log fails that regression. It cannot establish wall-response behavior, but a real impact that ends the drift through this same classification is rejected.

A simpler, less coupled design would publish the already-computed proposal event alongside `CarRuntime.drift_phase` and let presentation read it. The current presentation-to-race preload duplicates coordinator knowledge, although no repository rule inspected forbids it and it does not alter simulation results.

HUD application is correctly gated to solo Practice and called after tutorial creation. Tests verify 30/45 px text; the remapped pause-menu reset and 111-check logs are consistent. Evidence accurately discloses synthetic-only testing, no human/controller play, the non-collision crash, and untested Jolt behavior.

VERDICT: PASS
