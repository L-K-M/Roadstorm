# The tutorial on a real course

Date: 2026-12-08; round 2 the same day.

Base: `4a4e8f09dd52a22096edce92b6dad2bc3539d4a9` ("Prepare the
0.1.0-dev.2 development pre-release"). The work started on `659240a`;
round 1 was checked on `36ff109` (diff sha256 `af41a0ae...`). For round 2
the diff was rebased onto `4a4e8f0`: every file applied with `patch -p1`
except the `docs/STATUS.md` append, which now sits at the new end, and
every result below is from `4a4e8f0` and the round-2 diff unless it says
round 1. `424717d` and `4a4e8f0` change `KNOWN_ISSUES.txt`,
`labs.list` (one row outside the job registry) and `project.godot`
(version) but no line this diff touches.

Scope: the main menu's Tutorial entry now opens a solo Practice session on
Riviera Run in RaceWorld, the production race host, on its default
kinematic backend, with the opening tutorial over it
(`docs/GAME_DESIGN.md`, "Accessibility and onboarding"; PLAN.md M5.3 and
M6.5). Out of scope and unchanged: race simulation and backends, course
data, the DriveLab and its tutorial code, audio, CI scripts and the lab
registry. No lab row was added; the new test is discovered by `ci.sh test`
like every other test.

All checks below use synthetic input events. No person has played the
Tutorial, and no hardware controller was used.

## What changed

| Area | Before (4a4e8f0) | After |
| --- | --- | --- |
| Main menu Tutorial | Opens the DriveLab test straight with `TutorialPrompts` (FlowScene `tutorial_enabled`) | Opens solo Practice on Riviera Run in RaceWorld with `CourseTutorial` over it: one car, no opponents, `free_run`, no timer, no result saved |
| Tutorial refusals | Read-only or unloaded profile, invalid keyboard preset (DriveLab rules) | Read-only or unloaded profile ("Tutorial refused: ..."), and every unusable saved control, keyboard or controller, through the same check as every solo race, titled "Tutorial" |
| Tutorial car | Chosen on the Driving Lab's own join and car screens | The menu's selected car when it is in the garage, otherwise the default starter |
| RaceWorld | No tutorial | `tutorial_enabled` (solo Practice only; any other mode or a local race refuses setup) adds the tutorial panel to the HUD layer at the solo HUD scale; it reads the committed simulation after each running tick and never writes to it |
| Pause menu (Tutorial only) | - | Replay Tutorial (replaces Restart Practice: a new attempt from the grid at step 1), Skip Tutorial while the steps run; on completion the game pauses with Replay Tutorial focused |
| DriveLab tutorial | Reached by the Tutorial button | Kept. No menu button opens it: the Driving Lab host is reached by code through `MainMenu._on_join_pressed()` (which clears the tutorial flag, as before), and its tutorial only when a lab sets FlowScene's `tutorial_enabled` |
| Player guides | `CONTROLS.txt` described the DriveLab tutorial | Describes the course tutorial, including that a drift ended any other way than by letting go means drifting again and that the prompts follow the HUD scale; `KNOWN_ISSUES.txt` says no person has played it and what the bend step measures |

Files: `src/presentation/course_tutorial.gd` (new), `race_world.gd` (70
lines added; the one removed line is Restart Practice, now chosen by
whether a tutorial runs), `main_menu.gd` (`_on_tutorial_pressed`,
`_open_solo_race` and the Join path), the new test, one updated test and
three updated labs (below), the two player guides, `docs/STATUS.md` and
this file.

## Course choice

Opening sections of every course, from each course's road source sampled
by `RoadArcSampler.build_uniform_table` at 8 m (turn from the sampled
headings, minimum radius from the largest heading change per metre; a
job-local probe, `W/src/zz_probe/geometry.gd`, log `W/logs/geometry.log`).
Drift zones are from `content/courses/drift_zones/<course>.json`.

| Course | Start straight | First bend | Drift zone on it | Then |
| --- | --- | --- | --- | --- |
| Riviera Run | 350 m, 16 m wide | `02_coast_sweeper_west`: 88.2 deg right, min radius 129 m, 15-16 m wide, 204 m long | yes (`riviera.coast_sweeper_west`) | 120 m straight, village corners (38, 79, 33 deg), 563 m acceleration straight, next drift zone at 1383 m |
| Alpine Switchback | 240 m | `02_meadow_left`: 39.7 deg, radius 150 m | yes | 260 m climb into two 76 deg hairpins, 12 m wide |
| Emerald Rally | 440 m | `02_forest_entry`: 89.9 deg, radius 258 m, 408 m long | yes | tight forest corners, then gravel |
| Canyon Voltage | 220 m | `02_wind_farm_sweeper`: 78.8 deg, radius 249 m, 349 m long | yes | 400 m straight |
| Metro Sunset | 460 m (two straights) | `03_skyline_sweep`: 88.4 deg, radius 278 m, 440 m long | yes | a second 88.6 deg sweep without a zone |
| Stormpeak Finale | 240 m | `02_dam_approach`: 38.2 deg, radius 180 m | no | 420 m climb |

Riviera Run's opening has, within its first 820 m: a long, wide, flat
straight for accelerating and braking; a bend that is a real corner (88
degrees) and an authored drift zone, the course's widest bend at 15-16 m
and, at 129 m radius, its second gentlest after the 139 m cliff sweeper
north; a short straight to recover on; and three village corners if
the player wants more. It is also the default course and the first in
the catalog. Emerald, Canyon and Metro open with bends twice as wide in
radius that need almost no steering; Alpine and Stormpeak open with
shallow 38-40 degree bends and then climbs, Alpine into narrow hairpins.
The choice is `CourseTutorial.COURSE_ID`; every step works on any course.

What the course does not decide: the drift step completes wherever the
drift happens. In the captures below the drift started on the village
approach straight right after the coast sweeper; a player who drifts in
the sweeper itself completes step 2 only if the car stays on the road to
its exit.

## Step design

Each step reads one committed tick of the human car after
`RaceSimulation._step_tick`, from `RaceWorld.advance_fixed_tick()`, only
while the race phase was RUNNING before the tick (no countdown or pause
ticks). It never reads a key, so it advances identically at any render
rate. The pure rules are `CourseTutorial.Steps.advance(Tick)`; the node
only shows prompts.

| Step | Completes when (committed state) | Does not complete on |
| --- | --- | --- |
| 1a Accelerate | forward speed reaches 50 km/h (13.9 m/s, above the drift entry speed) | reversing, the handbrake with steering |
| 1b Brake | forward speed has dropped 4 m/s in total over ticks whose executed command brakes at 0.5 or more (about half a second of full braking) | coasting, the handbrake alone, a reset, the throttle |
| 2 Take a bend | route distance passes the exit of a bend whose entry it crossed during this step, on the road (`last_rules.on_corridor`) every tick in between and without a reset. Bends are the course's road sections that turn 30 degrees or more (Riviera: 10, the first at 350-554.2 m) | a reset inside the bend, leaving the road inside it (both void that bend; the next one counts) |
| 3 Drift | the drift phase published by the simulation (`CarRuntime.drift_phase`, DriftPhaseModel) is ENTRY or SUSTAINED, without a reset that tick | steering alone, the handbrake alone, a drift attempt below 12 m/s |
| 4 Recover | the drift ends because the player let go of the steering (DriftPhaseModel event STEERING_UNWIND_RECOVERY) and grip is then restored (GRIP_RESTORED) | holding the drift. Every other end of the drift sends the player back to step 3: a reset (automatic or manual, which restores grip at once, as in the DriveLab tutorial), a major impact (MAJOR_IMPACT_RECOVERY), too little speed (LOW_SPEED_RECOVERY), leaving the ground (AIRBORNE), contact, or a change the tutorial cannot classify. An impact during the recovery window after the unwind keeps the phase in RECOVERY and does not undo it (round 2) |
| 5 Reset | a manual reset is committed (`manual_reset_count` grows: the held reset binding or Reset Car in the pause menu) | a short tap of the reset key, an automatic recovery |

How step 4 knows why the drift ended: the simulation publishes the
committed phase each tick but not the transition event. When the phase
changes, the tutorial recomputes the event with the same pure function the
simulation used (`RaceDriftPhase.propose`) from the inputs that tick
started with (the committed car, drift state, previous forward speed and
contact flag, kept from the previous tick) and the command the tick
executed. The event counts only if the recomputed phase equals the
committed one; otherwise the change is unclassified and the player drifts
again. Ordinary kinematic ticks replace the car and drift-state objects,
so the tutorial can retain references to the inputs. A recovery can
mutate the car in place and sends the player back before the event is
checked.

The route-locked kinematic backend keeps the car on the road's curvature
by itself; steering moves it across the road. Step 2 therefore cannot
measure steering skill and checks that the whole bend was driven on the
road. This is stated in the code, in `KNOWN_ISSUES.txt` and in Limits.

Completion pauses the game with Replay Tutorial focused, so replay is one
press away. Resume keeps driving in free Practice; the panel then reads
"TUTORIAL COMPLETE". Skip Tutorial hides the steps ("TUTORIAL SKIPPED") and
resumes; Replay Tutorial starts a new attempt from the grid at step 1.
Return to Menu uses Practice's existing confirm and leaves with no result.

## Prompts per device

The panel sits at the bottom centre of the HUD layer (about 960 px wide
in the 1920 px capture, with a 22 px header, 30 px prompt, 20 px hint
and the race UI theme). Since round
2 it follows the solo HUD scale setting (1.0 to 1.5) as SpeedHud does:
`RaceWorld._apply_solo_settings()` calls `CourseTutorial.set_hud_scale()`,
which scales the panel offsets, text, margins, spacing and border. It uses
`SoloRaceBindings.preset_for(gamepad)` for the device RaceWorld last saw
(`_solo_prompt_gamepad`, which already renames the pause-menu hints) and
`BindingLabels`, so it follows saved remaps and switches in place when the
player touches the other device. Sticks and triggers are fixed in
`BindingPreset`, so the controller text names them literally. Exact text
from `CourseTutorial.prompt_lines` (job-local probe; `W/logs/prompts.log`
and, identical, `W/r2/logs/prompts.log`):

| Step | Keyboard, defaults | Controller, defaults |
| --- | --- | --- |
| 1a | Accelerate: hold W or Up until you reach 50 km/h. | Accelerate: hold RT until you reach 50 km/h. |
| 1b | Brake: hold S or Down to slow down. | Brake: hold LT to slow down. |
| 2 | Take the next bend and stay on the road all the way through. Steer with A / D or Left / Right. | ... Steer with the left stick. |
| 3 | Drift: above 44 km/h, hold a steering key and tap Space (handbrake) or S (brake). | Drift: above 44 km/h, steer with the left stick and tap A (handbrake) or LT (brake). |
| 4 | Recover: let go of the steering until the tires grip again. | Recover: center the left stick until the tires grip again. |
| 5 | Reset: hold R for one second, or pause (Esc) and choose Reset Car. | Reset: hold Y for one second, or pause (Start) and choose Reset Car. |
| hint | Pause (Esc) to replay, skip or leave the tutorial. | Pause (Start) to replay, skip or leave the tutorial. |

Header: "TUTORIAL  Step N of 5: <title>"; after the steps "TUTORIAL
COMPLETE" or "TUTORIAL SKIPPED", with the hint "Pause (Esc) for Replay
Tutorial or Return to Menu." With the test's remapped presets (keyboard
I/K/J/L, handbrake U, reset T, pause P; controller handbrake B, reset X):
"hold I", "hold K", "Steer with J / L", "tap U (handbrake) or K (brake)",
"hold T for one second, or pause (P)"; controller "tap B (handbrake) or LT
(brake)", "hold X for one second, or pause (Start)". With the mph setting
the speeds read 32 mph and 27 mph (rounded up, so the stated target is
always reached).

## Tests

New: `tests/presentation/test_course_tutorial.gd` (`ci-timeout: 300`,
about 22 s locally), 111 checks (90 in round 1). It drives RaceWorld's own
keyboard sampling with physical key events and fixed ticks:

- Every step with wrong actions first (table above), then the right one.
- The bend step voided by a reset inside the bend and by leaving the
  road inside it; the bend list equals Riviera's 10 sections and the
  first is 350-554.2 m.
- Recover: a held drift does not complete; Reset Car from the pause menu
  sends the player back to step 3. Round 2: a crash with D still held
  (the test takes 12 m/s off the committed car between two ticks, because
  the kinematic backend has no walls; the tutorial reads the event as
  MAJOR_IMPACT_RECOVERY) and a drift braked below 8 m/s with D held
  (LOW_SPEED_RECOVERY) both send the player back to step 3 after grip
  returns; releasing the steering is read as STEERING_UNWIND_RECOVERY and
  completes the step once grip is restored.
- Recover on synthetic ticks (the pure `Steps` rules): leaving the ground,
  a contact reset, an unclassified change and leaving the ground after the
  unwind send the player back; an impact inside the recovery window keeps
  the unwind.
- Reset: a short R tap and an automatic recovery do not count; a held R
  completes; in the remapped run, Reset Car from the pause menu completes
  it and pauses on completion (round 2).
- Completion pauses with Replay Tutorial focused; Replay starts attempt 2
  on the grid at step 1; Skip; Return to Menu reaches the main menu.
- Prompt text for keyboard, then the controller after a pad button press,
  and back to the keyboard after a key press.
- A remapped profile: every step's text for both devices, mph, the old W
  no longer accelerating, and I, K, L and U driving every step (round 2:
  the whole run, not only steps 1 and 2).
- HUD scale (round 2): the default profile shows the prompt at 30 px; a
  profile with HUD scale 1.5 shows it at 45 px.
- The menu: a scratch profile (Save), the Tutorial button opens RaceWorld
  in Practice on Riviera with one car, no lap cap or deadline, no profile
  writes, the DriveLab flag off; driving to step 1b leaves the profile
  bytes unchanged.

The tutorial class and the RaceWorld property are looked up at run time,
so the base fails on behaviour rather than on a parse error.

| Tree | Result | Log |
| --- | --- | --- |
| `4a4e8f0` plus the new test only | FAIL as intended, exit 1: 7 checks, 4 failures ("the tutorial's step rules load", "the tutorial is attached to the Practice session" twice, "the menu's Tutorial entry opens RaceWorld") | `W/r2/logs/f-base/test_course_tutorial.log` |
| `4a4e8f0` plus the diff, with step 4 put back to the round-1 rule | FAIL as intended, exit 1: 111 checks, 22 failures, the first integration one "an impact that ends the drift with the steering held sends the player back to the drift step: reset" (the step completed on the crash); the pure checks fail too | `W/r2/logs/f-nofix/test_course_tutorial.log` |
| `4a4e8f0` plus the diff | PASS, exit 0: 111 checks, 0 failures | `W/r2/logs/f-change/test_course_tutorial.log` |

Existing tests and labs, updated with reasons:

- `tests/presentation/test_controls_panel.gd`: its refusal table listed
  the Tutorial under the Join refusal ("Join", `_on_tutorial_pressed`).
  The Tutorial now refuses through the solo race check titled "Tutorial";
  the row says so. Same 124 checks.
- `tools/ui_flow_lab/ui_flow_lab.gd`: entered the DriveLab tutorial
  through the Tutorial button. It now enters the DriveLab through
  `_on_join_pressed()`, checks that Join alone does not enable the
  tutorial, then sets the FlowScene flag to keep its DriveLab tutorial
  coverage.
- `tools/practice_flow_lab/practice_flow_lab.gd`: entered the DriveLab
  through the Tutorial button; now through `_on_join_pressed()`. Its
  checks are unchanged.
- `tools/course_practice_lab/course_practice_smoke.gd`: checked that the
  Tutorial button opened the DriveLab tutorial; now checks that it opens
  RaceWorld in Practice on Riviera with one car and the course tutorial
  active, and the DriveLab flag off.

Unchanged and passing on base and change (direct runs, `W/r2/logs/f-base/`,
`W/r2/logs/f-change/`): `test_controls_panel` 124 checks, `test_remap_prompts`
47, `test_control_remap` 326, `test_race_controls_solo` 70.

## Race simulation: traces and digests

The diff does not touch `src/race/`, `src/simulation/` or any course or
car data. RaceWorld creates the tutorial only when `tutorial_enabled` is
set, which only the menu's Tutorial entry does, and the tutorial only
reads.

Seat trace probe (`work/agents/cv6/seat_trace_probe.gd`, unchanged, copied
into the tree root for the run and removed afterwards), on `4a4e8f0` with
only the new test file added and on `4a4e8f0` plus the round-2 diff
(`W/r2/logs/traces/`; the change chains again on the final code in
`W/r2/logs/traces-final/`). All chains equal the expected ones, and round
1's on `36ff109`:

| Run | Base | Change |
| --- | --- | --- |
| solo, 5400 ticks | `fe43ed06e2a7a4dec059ebb14b2036391daf9266a56674ec3fcf25f62bc3c164` | identical |
| solo, 3600 ticks, Jolt | `5942ca53ac5c66f055401714a0cd1912256d1763afad645666bc4e93ec4adf2c` | identical |
| local, 3600 ticks | `abb5aa62883797a7571a7841ece1caaa6ee9cd9099bbf90c258949f1229465fd` | identical |
| local, 1800 ticks, Jolt | `2f48b9cafa5731a2670da9cb149f3cc11409e91b37c36315ac5adcf562aeed13` | identical |

Lab digests: every 64-hex digest each lab prints, compared between base
and change with `python3 -I work/agents/cv3/compare_hashes.py <base-out>
<change-out>`:

| Run | Lab logs | Digests | Moved |
| --- | --- | --- | --- |
| `labs --tier fast,extended --registry W/labs-tutorial.list` (19 rows plus 8 runner-proof labs) | 27 | 103 | none (`W/r2/logs/digest-compare-registry.txt`) |
| `labs --tier fast` (118 rows plus 8 runner-proof labs) | 126 | 127 | none (`W/r2/logs/digest-compare-fast.txt`) |

No digest moved, so none needs explaining. Engine error lines per lab are
the same on base and change (the runner-proof labs and the declared
allowances of `race_world_audio`, `race_world_car_selection` and
`race_world_course_selection`; `W/r2/logs/error-lines-per-lab.txt`); no
lab log has a script or parse error. Round 1 found the same on `36ff109`.

## Checks and logs

`W` is `work/agents/tutorial`; round-2 trees and logs are under `W/r2`,
round 1's under `W`. Trees are `git archive 4a4e8f0` extractions with a
unique `config/name`: `W/r2/base` (pristine), `W/r2/btest` (base plus
`tests/presentation/test_course_tutorial.gd` and its `.uid` only),
`W/r2/change` (base plus the diff, applied with `patch -p1`) and
`W/r2/nofix` (the change with step 4's round-1 rule put back). Every
Godot and ci.sh run used private `TMPDIR` and `XDG_*` directories under
`W`. ci.sh form: `bash <tree>/tools/ci/ci.sh --project <tree> --out <dir>
--godot /opt/homebrew/bin/godot --source-sha <label> --no-color --timeout
900 <subcommand>`. Logs were grepped for `SCRIPT ERROR`, `Parse Error`
and `^ERROR:`.

| Check | Tree | Result | Log |
| --- | --- | --- | --- |
| `all` | change | PASS: import, validate (tooling self-test 344/344), test 48 checks including the new test | `W/r2/logs/ci/change-all.log` |
| `labs --tier fast` | change / base | PASS, 118 labs each | `W/r2/logs/ci/change-labs-fast.log`, `W/r2/logs/ci/base-labs-fast.log` |
| `labs --tier fast,extended --registry W/labs-tutorial.list` | change / base | PASS, 19 labs each | `W/r2/logs/ci/change-labs-fast_extended.log`, `W/r2/logs/ci/base-labs-fast_extended.log` |
| new test, direct | btest / nofix / change | FAIL as intended / FAIL as intended / PASS 111 checks | `W/r2/logs/f-base/`, `W/r2/logs/f-nofix/`, `W/r2/logs/f-change/` |
| four related tests, direct | base / change | PASS, same counts | `W/r2/logs/f-base/`, `W/r2/logs/f-change/` |
| seat trace probe, four modes | btest / change | chains as expected | `W/r2/logs/traces/`, `W/r2/logs/traces-final/` |
| `sh tools/release_package/run_tests.sh` | change | PASS, 70 tests, 7 probes detected | `W/r2/logs/release-package-change.log` |
| windowed captures, HUD scale 1.0 and 1.5 | change | 11 PNGs each | `W/captures/r2-scale-1.0/`, `W/captures/r2-scale-1.5/`, `W/r2/logs/capture-scale-*.log` |

The code, test and player guides were final before these runs started;
only this file and the STATUS.md paragraph changed after them.

`W/labs-tutorial.list` copies these rows verbatim from
`tools/ci/labs.list` (identical on `36ff109`, `4a4e8f0` and the change):
`drive`,
`race_start`, `practice_flow`, `practice_flow_host_forwarding_mutant`,
`race_entry`, `quick_race`, `local_race_controls`, `input_one_slot`,
`practice_preset`, `ui_flow`, `licenses`, `local_device_replacement`,
`race_world_negative_controls`, `course_practice`, `race_world`,
`controller_input`, `race_world_course_selection`,
`race_world_car_selection`, `race_world_audio`. The DriveLab Practice
host keeps working: `drive`, `practice_flow` (and its mutant),
`practice_preset` and `ui_flow` pass on the change.

Warnings: `all` on the change surfaced three engine warnings, "N ObjectDB
instances were leaked at exit", in
`tests/handling/test_stability_assist_isolation.gd` and
`tests/presentation/test_jolt_recovery_anchor_setback.gd` (28, as in
round 1) and `tests/presentation/test_race_world_seat_settings.gd` (31),
none of which this diff touches. `--verbose` names them as AudioStreamWAV
and AudioStreamPlayback objects. Run directly four times each, base leaked
in 7 of 8 runs and the change in 8 of 8 for the first two (round 1,
`W/logs/leakrep/`), and base in 4 of 4 and the change in 3 of 4 for the
seat settings test (`W/r2/logs/leakrep/`), so this is existing,
timing-dependent audio teardown at exit, not this change. The new test's
own direct runs show the same leak (11 audio objects) intermittently; it
waits 0.5 s for audio before freeing the world.

## Captures and the agent's reading

Windowed GL Compatibility runs of the round-2 change tree (`godot --path
<tree> --resolution 1920x1080 --script res://capture_tutorial.gd --
--hud-scale=<1.0|1.5>`, a job-local probe at `W/capture/capture_tutorial.gd`,
copied into the tree for the run and removed), once at the default HUD
scale and once at 1.5. The real RaceWorld in solo Practice on Riviera Run with the
tutorial, car Sparrow, the default chase camera and HUD, driven by
synthetic key events through RaceWorld's own keyboard sampling at about
90 km/h. Renderer `gl_compatibility`, Apple M4 Max, OpenGL 4.1 Metal. The
window came up 1920x928 (macOS fitted it to the display), so the PNGs are
1920x928. Window focus was lost once at the start of each run and the
probe resumed the pause it caused. PNGs: `W/captures/r2-scale-1.0/` and
`W/captures/r2-scale-1.5/`, values printed per capture in
`W/r2/logs/capture-scale-1.0.log` and `-1.5.log`. Both runs printed the
same stage, speed, station and phase per capture as round 1
(`W/captures/final/`); step 4 completed through the unwind as before. The
table reads the scale 1.0 set unless it says 1.5.

The reading below is an AI agent's reading of the PNGs. No human has
looked at them, and no human has played the Tutorial.

| Capture | State (printed) | Agent's reading |
| --- | --- | --- |
| `01-grid-accelerate` | countdown, step 1a | Panel at bottom centre over the road, yellow border, readable. "GET READY 3" at the top; the pause buttons on the left show Replay Tutorial and Skip Tutorial. The panel does not cover the car. |
| `02-accelerate-driving` | 25 km/h, step 1a | Same prompt while the car moves; the speed readout and the prompt's 50 km/h use the same unit. |
| `03-brake-prompt` | 50 km/h, step 1b | Prompt changed in place to the brake text; still on the start straight, the coast sweeper ahead out of view. |
| `04-bend-prompt-straight` | 43 km/h at 19 m, step 2 | The bend prompt wraps to two lines and stays inside the panel. |
| `05-bend-in-coast-sweeper` | 85 km/h at 410 m, step 2 | Inside the coast sweeper: the road curves right with the sea on the left; the minimap marker is at the corner. |
| `06-...-controller` | same tick after a pad button | Prompt, hint and pause buttons switched to "the left stick", "(Start)" and "Return to Menu (Back)". |
| `07-drift-prompt` | 86 km/h at 567 m, step 3 | On the village approach straight after the sweeper; the drift prompt fits two lines. |
| `08-drifting-recover-prompt` | drift phase SUSTAINED, step 4 | The car is clearly turned across the road, about 45 degrees to it. The HUD drift cue still reads GRIP and the HUD speed (94) differs from the forward speed (71 km/h): the HUD shows its own cue from `drift_slip_deg` and the road speed, not the published phase (existing HUD behaviour). |
| `09-reset-prompt` | lateral 13.7 m, step 5 | After the drift the car left the road onto the grass (the route-locked heading carries it off), so the reset step comes at a natural moment. |
| `10-complete-paused-on-replay` | paused, complete | "PAUSED", "TUTORIAL COMPLETE"; the pause menu has no Skip. The Replay Tutorial focus highlight is subtle (slightly brighter text). The hint "Pause (Esc) for Replay Tutorial or Return to Menu" is accurate once the player resumes but reads oddly while already paused. |
| `11-replay-grid` | attempt 2, step 1a | Back on the grid with the countdown and step 1; same as 01. |
| 1.5: `04-bend-prompt-straight`, `10-complete-paused-on-replay` | HUD scale 1.5 | The panel grows from about 960 px wide at 1.0 to 1440 px at 1.5. The 45 px prompt wraps to two lines and stays clear of the car. At this scale the speed panel at the top left (SpeedHud, not this diff) overlaps the "PRACTICE FREE LAP 1" status line and the top of the pause buttons; that is existing HUD behaviour at 1.5. |

## Limits

- No person has played the Tutorial or looked at the captures. Every
  check uses synthetic events in headless Godot, and the captures are
  windowed but driven by a script.
- No controller hardware: controller prompts were checked with synthetic
  joypad button events only; triggers and sticks were not exercised from
  a pad (the steps read the executed command, which the existing solo
  controller tests cover).
- Step 2 cannot measure steering in the default kinematic backend (above).
  The tutorial was not run on the Jolt backend, which the menu does not
  offer for Practice. Step 4's event reading recomputes the kinematic
  path's drift proposal; the Jolt backend calls the same proposal but was
  not checked, and if the recomputed phase ever disagreed, step 4 would
  send the player back to step 3 rather than complete.
- The crash in the test is a speed loss written into the committed car
  between ticks, because the kinematic backend has no walls; it is not a
  collision.
- The drift is not tied to a place on the course.
- Non-US keyboard layouts were not checked for the panel. HUD scale 1.5
  was checked in the test (font size) and by one capture run; other
  scales between 1.0 and 1.5 were not looked at.
- Not run here: `ci.sh all` on base, the extended rows outside the job
  registry, the desktop and quarantine tiers, and any Linux or hosted
  run. This file and the STATUS.md paragraph were completed after the
  round-2 checks on the final code; only documentation changed after
  them.

## Open owner decisions

- Remove the DriveLab tutorial (`src/presentation/tutorial_prompts.gd`,
  its hook in `src/boot/game.gd` and FlowScene's `tutorial_enabled`)? No
  menu path reaches it now, but the `ui_flow` and `practice_preset` labs
  and the unregistered probes `default_parity_probe`, `gui_focus_probe`
  and `gui_dispatch_extra` still exercise it, and `test_controls_panel`
  checks that Join clears its flag, so it was kept; removing it means
  rewriting those checks.
- Completion pauses the game with Replay Tutorial focused. The
  alternative is to keep driving and show the options only in the panel.
- The Tutorial uses the selected car if it is in the garage, otherwise the
  default starter; it could instead always use the default starter.
- Skip Tutorial is an addition beyond the five steps (the DriveLab
  tutorial had one too).
- The HUD drift cue (slip-based) and the tutorial (published phase) can
  disagree for a moment (capture 08).
- The bend step's meaning in the route-locked backend (above).
- Step 4 now sends the player back to step 3 for every end of a drift
  other than letting go of the steering (round 2, the coordinator's
  suggestion). An alternative would be to show a hint and wait for the
  next drift without moving back a step.

## Review

Round 1 on the `af41a0ae` diff (based on `36ff109`): StepFun
(`work/agents/tutv-review1-step/REVIEW.md`, CHANGES REQUIRED) and DeepSeek
(`work/agents/tutv-review1-deepseek/REVIEW.md`, PASS), triaged by the
coordinator. Round 2 is this diff on `4a4e8f0`.

| Finding | Reviewer | Triage | What changed |
| --- | --- | --- | --- |
| Recover completed on any return to grip, so a major impact (RECOVERY, then GRIP with the steering held) completed it | StepFun, important; verified by the coordinator | Applied | Step 4 completes only on STEERING_UNWIND_RECOVERY followed by GRIP_RESTORED; an impact, low speed, leaving the ground, contact, a reset or an unclassified change sends the player back to step 3. Integration checks for the impact, low-speed and unwind paths and pure checks for the rest; the impact check fails with the round-1 rule (Tests) |
| Recover coverage did not include impact recovery with steering held | StepFun, minor | Applied | As above |
| The panel ignored the solo HUD scale | StepFun, minor | Applied | `set_hud_scale()` applied from `_apply_solo_settings()`; test checks 30 px and 45 px; capture run at 1.5 |
| Step 5 through the pause menu's Reset Car was not covered | DeepSeek, minor | Applied | The remapped run completes step 5 through Reset Car and checks the pause on completion |
| `report()` fields nothing read | DeepSeek, minor | Applied | `visible` and `brake_loss_m_s` removed; `unwound`, `hud_scale` and `drift_event` added for the new checks |
| The `STEP_TITLES[step - 1]` ternary relied on short-circuiting | DeepSeek, minor | Applied | Written as an explicit `if` with a comment |
| "above 44 km/h" rounds up the 43.2 km/h entry speed | DeepSeek, minor | Declined by the coordinator | The prompt states a speed above the real threshold, so the advice is true |
| `_crossed` misses a start exactly on the station | DeepSeek, minor | Not changed | Unreachable at float precision in practice, as the reviewer notes; no change requested |
Round 2 passed both reviews on the patch applied to `4570da4`. The
coordinator checked the two rendered bend prompts at 1920 px. The panel
edges move from x=479 and x=1441 at HUD scale 1.0 to x=238 and x=1682
at 1.5. The larger panel clears the car. The existing speed HUD overlaps
the solo status and the top pause buttons at 1.5. The comment now limits
the state replacement claim to ordinary kinematic ticks. Publishing the
drift event directly can be reconsidered when the tutorial gains a Jolt
path. The existing recomputation was verified for the menu's kinematic
path and treats a mismatched phase as unclassified.

[StepFun review](../../review/implementation/tutorial-course-step-20261208.md)
and [DeepSeek review](../../review/implementation/tutorial-course-deepseek-20261208.md).

On top of the six-course CI commit `9bc30e8`, the focused tutorial
test passed all 111 assertions with no script errors. It emitted an
11-object shutdown warning, also observed in the earlier round-2 run.
This run uses synthesized inputs and provides no physical controller
evidence.

## Committed drift events

The tutorial previously re-ran drift classification from a snapshot of the
previous tick. That snapshot held a reference to a `CarState` the backend
could modify. The simulation now publishes the event with the committed
phase and blend. Recovery clears the event, and Jolt's preparation
checkpoint restores it after a refusal. Tutorial steps read the published
event directly.

On base `b00afd0`, the added assertions fail in three tutorial exits and in
both recovery backends. The candidate passes all 114 tutorial assertions
and all 21 recovery assertions with the pinned Godot version and isolated
profiles. Six checkpoint digests in each of four 3,600-tick traces match
for solo and two-seat local racing on Jolt and kinematic backends.

[StepFun](../../review/implementation/committed-drift-event-step-5-20261208.md)
and [Mistral Large 4](../../review/implementation/committed-drift-event-mistral-large-4-20261208.md)
passed the same scoped source. The existing kinematic failure after drift
commit leaves the existing drift phase and the event together. Fixing that
broader transaction path was deferred.
