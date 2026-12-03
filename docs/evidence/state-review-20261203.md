# Implementation state review and completion roadmap, 2026-12-03

Produced by the Claude Code coordinator (model `claude-opus-5-5`, run `ab3613a4-6630-4106-aa0d-0b17c834251e`) through workflow `wf_4c52a8aa-eee`: nine read-only area reviewers (M0/M9, M1, M2, M3, M4, M4B, presentation, M6, hands-on play check) and one synthesizer, against HEAD `ee27a39` plus the then-uncommitted M4B repairs. Area claims are reviewer findings with file references, not acceptance evidence. Raw outputs are in the ignored `work/agents/review-state-20261203/`.

# Roadstorm Racer! completion roadmap: state on 2026-12-03

**Checkout:** shared main is now at **3e3061f**, not ee27a39. The M4B repairs were committed as cdfa93f, and the dual recheck (`docs/evidence/m4b-v2-recheck-decision-20261203.md`) returned *changes required* with 13 items, R1-R13. Training stays blocked. The M4B area review predates that recheck.

**Verification of the area reviews:** I re-checked two of their claims against the code.
- Reward-car `drag.aerodynamic` is 0.30-0.45, against 0.00043-0.00061 for the starters.
- `RaceSimulation._recover` uses `maxi(1, next_gate_index-1)` and rebases `distance_m`.

## Bottom line
- Nothing in PLAN beyond M0.1, M0.5-M0.9 is checked off, and no milestone acceptance gate has closed.
- The project has many well-tested **lab components** but only a thin, defective **player game**.
- Most of the remaining work is turning labs into the real game flow. A small set of physical and human gates genuinely needs resources this host does not have.

## What a player can do today (source build on macOS)
**Boot and menu.** Boot leads to a plain menu with an original font that has broken glyphs ("C-RIP", "Roadstorrn", no `"` character).

**Practice.** Join, select (identity only) and ready lead to DriveLab: one grey box on a 500 m straight with no walls.
- Space is brake, the handbrake is hard-wired to 0, and the drift cue always reads GRIP.
- The menu's course and car choice are ignored.

**Race Graybox.** A one-lap, rookie, 8-car race against 7 Classic AI on 6 courses.
- The race is **kinematic and route-locked**: corners need no steering, there is no collision or drift, and it uses no Jolt.
- **All 8 cars teleport onto one point at GO** (progress_jump reset to gate1-1 m) and stay stacked. Same-model AI tie to the millisecond.
- **The 9 reward cars top out at about 16 km/h** (drag units bug) and cannot finish.
- Every course renders **near-white** because course meshes have no materials, and uses 628-756 draw calls in one view against a budget of 250.
- The race theme likely loops at about 12 s (a QOA-import loop formula).
- UI defects: DNF strands the flow ("GRID", `<null>`); after Rematch the Rematch button stays and Pause disappears; Units is ignored; Esc abandons the race without confirmation; focus loss does not pause.

**Other screens.** The Licenses screen works from source but **would show every document missing in an exported build** because the .txt files are not packed.

**Not present:** split-screen, lobby, Roadstormers, modes, progression, garage, minimap, landmarks.

## Per-milestone state
| MS | State | Key facts |
|---|---|---|
| M0 | 6/9 boxes | M0.2 needs a layout decision and stale-text cleanup. M0.3 is blocked on the owner (unregistered opencode/DeepSeek route, OI-12). M0.4: `validate` only checks that paths exist and `ci.sh test` finds 2 checks. **`scripts/build.sh --export` fails on HEAD**: the `[menu]` marker was removed and candidate assets are fail-closed with no smoke mode. The second-developer exercise is 370+ commits stale. |
| M1 | partial, gate not met | Grip has no speed limit: yaw_gain saturates the yaw cap, so any corner can be taken flat out. Drift curvature is fixed at 0.28 rad/s. stability_factor is never applied. There are no surfaces and no slopes or air (adapter is flat +Y). The 5% sweeper parity is unmet (0.898, controller-limited). The frame trace is stale. Post-6acbec5 slices have no review. |
| M2 | partial | The Riviera pipeline is strong and executed. Alpine, Canyon and Stormpeak are one convex 12-knot oval whose tags are false (hairpins of 115-319 m). The Emerald grid sits in a 34-59 m bend. Feature tags are never consumed. The game samples at 8 m while the validators check at 2 m. No course lab runs in CI. |
| M3 | components only | Roster, layout, lifecycle and FourViewRig exist only in labs. Lifecycle semantics contradict the design: focus loss retires the attempt, disconnect does not pause, a pad cannot be reassigned, and identity is the bare index. There is no InputRouter or lobby. The four-view budget lab cannot tell 1 view from 4. AudioDirector supports one listener. |
| M4 | partial | The pure RaceState, Rules and Planner work is solid. Integrated defects: grid teleport, forward recovery, distance rebase, curvature units x100/x1e4, and wrong-way checked against the wrong frame. The **seeded 300-race evidence ran on a 1 km open slice with a grid clamp**. Five courses never ran a race tick (the lab fabricates results). There are no contacts or footage. |
| M4B | blocked | The v2 pilot (iteration 3, final) has not launched. The dual recheck found R1-R13, including a real reset failure, probe unpacking, the matrix personality type and an unvalidated final actor. **The training environment is the defective kinematic RaceSimulation with no contacts**, but PLAN acceptance requires contact criteria. There is no runtime learned driver. |
| M5 | early graybox | 3 of 12 car meshes (flattened by material_override). 1 of 8 music pieces. Engine loops are unused. Damage is a reducer only. There are no landmarks, minimap, paints or rival presentation. |
| M6 | not started | Only ProfileStore v1 (deletes newer temp files, no checksum or lock) and a settings-only schema exist. A corrupt profile with no backup locks the player out. There are no modes, credits, cups, unlocks, loadouts, records or ghosts. |
| M7 | ahead of gates | Five provisional course sources exist (three need reshaping). There is no set-piece or spectacle system. |
| M8 | not started | Depends on everything above. |
| M9 | early | Presets carry placeholder versions and icons. Packages have no assembler, version or README/AI disclosure. Windows and Linux packages have never been launched. The CI export artifacts ship without notices. |

## Evidence that must be treated as invalid or overstated
- **M4.5 seeded matrix and all M4B bridge or corpus data:** produced with the grid, recovery and curvature defects.
- **Car-selection lab:** advanced only 180 countdown ticks.
- **Six-course RaceWorld lab:** fabricated its results row.
- **Handling comparison:** grip is unlimited, so the drift/grip ratio has no physical meaning.
- **Four-view budget:** 49 draw calls on a graybox sweeper, and it does not discriminate 1 view from 4.
- **Frame trace:** zero-steer and recorded before the motor rewrite.
- **Licenses screen:** presented as M9.1-ready although exports do not pack the texts.

## Critical-path strategy (recommended coordinator rulings)
1. **Fix the race core first** (wave 1: grid teleport, recovery, units, reward drag, RaceWorld defects). Every other measurement depends on it.
2. **Decide the production race backend on data.** Today 8 Jolt cars on Riviera run at about 77 ms per tick against a 4 ms p99 budget, and this has not been profiled. The choice is Jolt or a curvature-aware simulation with a coordinated contact resolver. It must be made **before** M4B training: M4B acceptance needs contact and pace criteria, and training on the route-locked simulation would spend the last pilot iteration on an environment that is about to change.
3. **Make the motor need braking and drifting** (grip limit, steerable drift, stability assist) before recipe tuning, parity runs or any play checkpoint.
4. **Put CI in front of every lab** (only about 8 of 84+ labs are gated) so wave fixes stay fixed.
5. Hold M7 bulk content until M1, M3 and M5 gates pass (PLAN principle 2). Course reshapes count as M2 repair.
6. **Reviews:** more than 59 commits have landed since the last checkpoint. Schedule dual checkpoints for M1 slices, the race-core fixes, and packaging (c0048e2/ff13b11 were never reviewed).

## Shared central files: one owner per wave
`race_world.gd`: W1 J03, W2 J10, W3 J32, W5 J47, W6 J52, W7 J55, W8 J58.

`race_simulation.gd`: W1 J01, W2 J10, W3 J24, W6 J54. W7 J55 does not touch it.

`main_menu.gd`: W1 J05 (marker only), W2 J11, W3 J28, W4 J37, W5 J49, W7 J55.

`game_flow.gd`: W1 J03, W2 J11.

`project.godot`: W2 J11 only.

`export_presets.cfg`: W1 J05, W4 J43.

`.github/workflows/ci.yml` and `tools/ci/`: W2 J14 and W4 J41. Later lab jobs hand their registry rows to the CI owner.

`assets/manifest.json`: W2 J13, W3 J32, W4 J42, W5 J50.

## Achievable by agents on this macOS ARM host
- All code, labs, content generators and decision records.
- Headless and windowed captures on the M4 Max.
- Synthetic multi-pad input.
- Hosted Ubuntu/Windows **headless** launches (partial M9.2).
- Ad-hoc signed, unnotarized macOS packages with a quarantine probe.
- M4B training within the preregistered caps, once reviewed.
- Dual LLM checkpoint reviews, subject to reviewer-route capacity.

## Externally blocked (see gate_blockers)
- Physical gamepads and operators (M1.6, M3, M5, M8).
- Human listening (M5.4, M5.8).
- Human play, experience and footage review (M1 gate f, M4 footage, M4B blinded style review, M5, M6 pacing, M8).
- Windows 11 and Ubuntu 24.04 desktops (M6.4, M8.4, M9.2).
- Reference-profile hardware and a native 1080p display (M3.5, M8.3).
- Apple Developer ID (optional).
- Owner dispositions: DeepSeek route terms, OI-12, OI-08, title and destination, publication.


## Gate blockers that agents on this host cannot close

- **M1 acceptance (f): independent motion/control experience review and owner play checkpoint**: A human driver (the owner or an independent playtester) driving a live build with keyboard and controller.
- **M1.6 controller run captures; M3 physical-device record and T08 (four gamepads, keyboard plus three gamepads: ownership, join/leave, unplug/reconnect, reassignment, remapping)**: At least four physical gamepads of two or more models, plus a human operator. MACHINE_INVENTORY records 0 joypads.
- **M1.5, M5.4, M5.6 and M5.8 audio quality: race theme, menu and results themes, engine and tyre mix, four-player mix and loop seams**: A human listener on real speakers or headphones. Dummy and CoreAudio structural runs cannot establish audible quality.
- **M3.5, M8.3 and TECHNICAL_DESIGN final frame-time gates at 1-4 views**: Reference-profile hardware (Apple M1 8 GB; GTX 1650-class Windows and Linux machines) and a true native 1920x1080 display. The only display is a JetKVM capture with a 1920x960 usable area.
- **M4 acceptance: close-racing footage review from player and overhead cameras**: A human reviewer of the footage. This also requires J24 real contacts first.
- **M4B style gate: blinded full-race review of Surge vs Switch; M4B.7 clip review**: Two independent blinded reviewers. Plan section 11 requires human or approved independent reviewers, and LLM review is recorded separately.
- **Dual independent checkpoint reviews required by IMPLEMENTATION.md for every milestone**: Reliable capacity on two permitted independent reviewer routes. LongCat hit usage limits, the free fallback timed out, and the owner has restricted Anthropic and OpenAI subagent routes.
- **M5 and M7 acceptance: landmark recognition, car handling identity, four-player session from a fresh launch; M6 pacing (first cup in about 10 min); M8 human playtest**: Human playtesters, including a four-person local session, with physical controllers.
- **M6.4, T07 and T16 atomic replace and recovery on each target OS; M8.4 clean-machine and offline tests**: Windows 11 x86-64 and Ubuntu 24.04 desktop machines. Only a macOS ARM host is available.
- **M9.2 native package verification on target operating systems**: Windows 11 x86-64 and Ubuntu 24.04 x86-64 desktop hosts with GPUs. Hosted runners give only partial headless evidence, and Windows Server is not Windows 11.
- **M9.3 Developer ID signing and notarization**: Apple Developer ID certificate and notarization credentials. This is optional: the ad-hoc, unnotarized fallback is permitted if labelled.
- **M0.3 and M0 acceptance 'no creative input has unknown terms'**: Owner disposition of terms and output-dedication compatibility for the opencode/deepseek-v4.1-flash-free authoring route (engine loops), and the OI-12 decision on reviewer-route material scope.
- **M5.8, M9.6 and OI-08 title, car and rival name trademark screening; final title and release destination**: Owner confirmation, plus trademark and legal screening capability.
- **M9.7 publication**: Explicit owner publication authorization.

## Roadmap jobs

Waves order dependencies; the coordinator may merge or re-split jobs. Wave 1 was dispatched as workflow `wf_142fc8e8-740` (J01-J07, J13, J15, J20, J21, J23, J30; J08/J09 run separately as the M4B repair workflow `wf_9c88d773-ac6`).

| Wave | Job | Milestone | Size | Title | Depends on |
| --- | --- | --- | --- | --- | --- |
| 1 | J01 | M4 | M | Fix RaceSimulation start, recovery, progress continuity, wrong-way frame and Classic curvature units | - |
| 1 | J02 | M1/M7 | M | Correct reward-car aerodynamic drag units and add a top-speed sanity gate | - |
| 1 | J03 | M3/M4/M5 | L | RaceWorld player-facing defect batch | - |
| 1 | J04 | M2.4/M5.1 | M | Course surface materials and per-course palettes | - |
| 1 | J05 | M0/M9.1 | L | Make export smoke pass on HEAD: launch marker, smoke/release purpose, packed legal texts | - |
| 1 | J06 | M1.4/M3.4 | M | Profile the Jolt adapter on real Riviera collision (1 and 8 cars) | - |
| 1 | J07 | M1 | S | Handling-model decision record | - |
| 1 | J08 | M4B | L | M4B v2 orchestration, selection and evaluation repairs (recheck R2, R3, R5, R6, R7, R9, R11, R12) | - |
| 2 | J09 | M4B | M | M4B v2 bridge and transport repairs (recheck R1, R4, R8, R10) | J01, J08 |
| 2 | J10 | M4.1/M6.1 | M | EventConfig-driven RaceWorld: laps, difficulty, seeded grid, personalities, design deadlines | J01, J03, J04 |
| 2 | J11 | M5.3/M6 | S | Flow identity, mode-tagged results, single Practice entry, stale placeholder text | J03, J05 |
| 2 | J12 | M2.4/M3.4 | M | MultiMesh, LOD and visibility ranges in CourseSceneInstance | J04 |
| 2 | J13 | M5.5 | S | Repair UI font outlines and add a contour-validity gate | - |
| 2 | J14 | M0.4/M0.5 | L | CI: content validation, lab registry and hash checks | J01, J02, J03, J05 |
| 2 | J15 | M1.1/M1.3 | M | ArcadeMotor: friction-limited grip, steerable drift curvature, applied stability assist | J07 |
| 2 | J16 | M1/M4 | S | Race physics backend decision record | J06, J07 |
| 2 | J17 | M5.3/M4 | M | Committed end-to-end play-check lab at player cadence | J01, J02, J03 |
| 2 | J18 | M4.5 | M | Full closed-loop Riviera seeded acceptance matrix with aggregates | J01 |
| 2 | J19 | M2.7/T09 | M | Course rhythm and tag contract validator | - |
| 2 | J20 | M3.1/M3.3 | M | Align SessionLifecycle and PlayerRoster with local-multiplayer rules | - |
| 2 | J21 | M6.2 | M | Reward calculator, cup catalog, unlock graph and cup standings | - |
| 2 | J22 | M5.4 | M | Audio: tight-loop frame stall and per-car engine-family streams | J03 |
| 2 | J23 | M1.8/M4.4 | L | Coordinated car-car contact resolver laboratory | - |
| 3 | J24 | M1/M4 | L | Implement the chosen race backend in RaceSimulation | J15, J16, J23, J10, J18 |
| 3 | J25 | M1.1 | M | Re-derive starter handling recipes and mapper units under the new model | J15, J02 |
| 3 | J26 | M1.3/M1.5 | M | DriveLab/Practice: OneSlotControls, handbrake, drift cue, selected-car tuning, surge policy | J15, J11 |
| 3 | J27 | M1.4 | L | Ground support, slopes, crests and landings in MotorBodyAdapter (if J16 chooses Jolt) | J16 |
| 3 | J28 | M3.1/M6.4 | M | Profile schema v2 with progression and control-preset state and v1 migration | J11, J21 |
| 3 | J29 | M3.1 | M | InputRouter with binding presets, hotplug and per-slot normalization | J20 |
| 2 | J30 | M0.3 | M | Reconcile provenance: routes, dependencies and open items | - |
| 2 | J31 | M5.5 | M | Minimap and numbered player-marker widget | - |
| 3 | J32 | M5.2/M5.5 | M | Race presentation: starter paint slots, per-surface materials, unified HUD typography, minimap hook | J10, J13, J31 |
| 3 | J33 | M2.5/M7.1 | M | Reshape Alpine Switchback and move the Emerald Rally grid onto a straight | J19 |
| 3 | J34 | M7.2/M7.3 | M | Reshape Canyon Voltage and Stormpeak Finale to distinct layouts | J19 |
| 2 | J35 | M5.1/M7.4 | M | Course scenery recipe schema and strict loader | - |
| 3 | J36 | M3.4 | M | Multi-listener AudioDirector for 1-4 local cameras | - |
| 4 | J37 | M3.1 | M | Local lobby: device join, per-slot car select, ready, host settings | J29, J28 |
| 4 | J38 | M4B | M | Freeze the M4B candidate, run the real no-optimization dry run, re-baseline R13, dual recheck | J08, J09, J14, J24 |
| 4 | J39 | M1.7/M1 gate | L | Equal-entry, limit-seeking grip vs drift comparison including esses and gravel | J25, J26 |
| 4 | J40 | M6.4 | M | Snapshot recovery protocol, quarantine and per-profile lock | J28 |
| 4 | J41 | T09/M2 | S | Six-course contract test in CI and course catalog refresh | J33, J34, J14 |
| 4 | J42 | M5.9/M7.8 | L | Generalize the car visual generator: starter bumper and wing parts and the first three reward cars | J32 |
| 4 | J43 | M9.1/M9.7 | L | Release packaging: AI disclosure, NOTICE, version and build ID, icons, release assembler | J05, J11 |
| 2 | J44 | M9.2 | M | Hosted native headless launch smoke on Ubuntu 24.04 and Windows runners | J05 |
| 4 | J45 | M6.2/M6.4 | L | Progression service: event IDs, exactly-once transactions and garage loadouts | J21, J28, J25 |
| 4 | J46 | M5.1 | L | Riviera landmarks part 1: sea, beach and marina generators | J35, J12 |
| 5 | J47 | M3.2 | L | Split-screen RaceWorld for 1-4 local humans | J37, J32, J24, J36 |
| 5 | J48 | M4B | L | M4B v2 probe, pilot training, validation-only selection and holdout (coordinator-authorized) | J38 |
| 5 | J49 | M6.1 | L | Mode select and Quick Race / Career / Local Cup flow wiring | J45, J37, J10 |
| 5 | J50 | M7.8/M5.2 | L | Reward car meshes batches B and C | J42 |
| 5 | J51 | M5.9 | M | Cosmetic damage presenter with pooled debris and sparks in races | J24, J42 |
| 6 | J52 | M3.3 | M | Wire SessionLifecycle and InputRouter into split-screen RaceWorld | J47, J29, J20 |
| 6 | J53 | M3.5 | M | Four-view RaceWorld budget and renderer comparison record | J47, J12, J46 |
| 6 | J54 | M4B.6 | L | Runtime Roadstormer observation builder and learned driver kind with Classic fallback | J48 |
| 7 | J55 | M4B/M5.7 | M | Default roster with two Roadstormers, badge, rival identity and Classic Only setting | J54, J52 |
| 5 | J56 | M6.1 | L | Time Attack sessions, record book, ghosts and Arcade Rush timer rules | J21 |
| 5 | J57 | M5.4/M7.4 | L | Loudness meter and the remaining original music | - |
| 8 | J58 | M6.1 | M | Integrate Time Attack, Arcade Rush and ghost playback into RaceWorld | J56, J55, J49 |
| 7 | J59 | M7.4/M5.1 | L | Set pieces and spectacles: shared spectacle state plus Riviera part 2 | J46, J35, J47 |
| 8 | J60 | M5 gate | M | Integrated look/listen package and M5 dual checkpoint | J55, J53, J59, J50, J57 |
| 9 | J61 | M8/M9 | L | Release candidate: perf per course and player count, two-hour soak, economy report, SETUP refresh, M0/M9 checkpoint | J60, J43, J58 |
