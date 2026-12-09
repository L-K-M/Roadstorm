# Roadstorm Racer! improvement backlog

Reviewed main at `18d01d2` with the pinned Godot 4.7.2. The source implements a 3D chase-camera arcade racer. The requested top-down influence is an opportunity for a distinct camera mode and a way to make local play easier to read. Keep the existing chase perspective available. The audience is a first-time player who wants a useful race within a few seconds and a couch group that wants to get on the same grid without opening a manual.

The pinned source booted on an Apple M4 Max with GL Compatibility. The walkthrough inspected the menu and Quick Race in 960×540 and 1280×800 macOS windows, switched to Guest at 960×540 and paused with Escape at 1280×800. Existing native-rendered [menu captures](docs/evidence/small-menu-provenance-20261208.md) and [race, results and four-seat captures](docs/evidence/arcade-playability-20261208.md) provide additional coverage. The source walkthrough covers boot, race entry, race HUD, pause, results, persistence, controller routing and timing. Physical controller feel, listening, a full hand-driven race and comparative frame pacing are unverified.

The palette, compact cars and sharp silhouettes give the circuits a useful arcade identity. Keep the bold paint and authored landscapes. For the shell, take cues from a race timing board. Put the next event and its main action up front. Give results a legible running order and a high-contrast background. Bring character in with actual track outlines, course colors and the selected livery. For macOS, make the window, keyboard shortcuts, resizing and close behavior dependable. Keep the race itself expressive.

A second review of `0e13745` rendered fresh and loaded title screens and inspected the December 8 race, finish and split-screen captures. Two implementation PRs cover the fresh cup itinerary and the finish clock on each local seat. Check their disposition before starting related work. [Career itinerary](https://github.com/L-K-M/Roadstorm/pull/15), [local finish countdown](https://github.com/L-K-M/Roadstorm/pull/16).

## Improvements

### Finish the controller-only route from the title

`MainMenuPlaceholder._input` explicitly handles A only on Controls. The Controls panel, lobby and race screens each implement their own confirm rules. Verify the shipped InputMap and Godot popup behavior with synthetic input, then prove the journey on a real controller. A fresh boot should reach a race, surface the enabled actions, let the player select a car and course, and return to a predictable focus after a popup, Garage or Controls. Add explicit rules for editable name/slider controls and accept/back in popups. Test that UI confirmation never joins a guest slot or becomes a handbrake. Separately, `RaceWorld.CONTROLLER_DEVICE` hard-codes device 0 even though connected IDs can differ. Choose a connected device once at launch, preserve it until a deliberate replacement and test two connected pads and hot-unplug of the active one.

### Put play first and move profile maintenance out of the starting grid

At 960×540 the rendered first screen devotes its top half to settings and persistence. Quick Race is the second of eight equally styled buttons below the Career/profile fields. Initial focus lands on the profile slot. The Career text exposes `R1`, `preset (0/0/0)` and physics details beside the race choices.

Turn the landing screen into a short mode list with Quick Race initially focused on a fresh profile. Use a route silhouette and one inline line naming the car and track. Give race configuration its own sheet or dedicated scene. Move profile and volume maintenance to a predictable Settings entry and keep Garage next to car choice. Show recovery only when it requires attention. Phrase the Career summary as the next round and unlock condition, reusing existing data. Prototype with existing skin and no new font dependency. At 960×540 and 1280×800, verify first race in one confirm with defaults, keyboard and controller traversal, no hidden focused controls, Guest and pending-save recovery, and back navigation that restores the launching field.

**Prove that every menu action scrolls fully into view.** Run `tools/menu_visual_lab/run_menu_visual_lab.sh` on the current tree. At `0e13745` the default and loaded profiles each reported 3 clipped rectangles at 100% and 33 at 150%, with zero name overflows, undersized controls or sibling overlaps. At 150% the scroll container itself spans x = −6 to 966 in the 960-pixel fixture. The lab scales a parent Control, while the native window uses viewport stretch. At 960×540 and 1280×800, tab from first focus through Quit, then reverse direction. Measure each focused rect against the scroll viewport after it settles. Check horizontal fit independently, including the scrollbar. Retain the deliberately shrunken name field as a failing control. This distinguishes actual lost controls from reachable content below the fold.

### Design a results board that can be read in a glance

The Riviera results capture places a small unbacked list over the sky, retains a mostly idle speed widget and leaves the stopped field bunched across the finish. The current focus position and next-course action are useful. Keep them and make place, time and reward visually distinct.

Make one legible results layer with player row, race time or DNF reason, rewards and save state. Put Rematch, Race Next Course and Return on one clear focus path. Use the route color and number plate motif. Use a static course angle or the current camera behind the overlay. Address the visible pile with presentation first. If finished cars later roll away, verify the treatment has no effect on contacts or ranking of active entrants. Prove long names, full eight-car results, pending save, four-seat standings and 150% text.

In the recorded Riviera finish the player's speed stays at 138 km/h. Compare a stationary trackside view of the gantry against the final chase frame. Verify the timing board against the brightest sky and measure finish-to-rematch delay before selecting a camera.

### Reclaim the road in split-screen

At 1280×800 the rendered four-seat HUD repeats a broad dark speed/drift panel in each quadrant, including when stationary in Grip. The position/lap readout remains at the opposite corner and the P1 action stack sits below speed. While driving, give each seat a narrow row for place, lap and speed. Show a drift cue on entry, sustain and recovery, and keep a machine-readable and high-contrast status when the cue is visible. Move nonessential mouse actions into the paused surface or behind a compact Pause button while preserving their existing shortcuts. Test concurrent drift, pause and reconnect with all four seats, including an independently scaled HUD and readable car identity.

### Check physics interpolation on visual car roots

`RaceWorld._update_presentation` writes interpolated transforms in `_process`, while project physics interpolation is enabled. `CameraRig._ensure_camera` opts out for its frame-driven camera. Car and Time Attack ghost meshes inherit the global interpolation setting. Test whether that creates relative jitter at high refresh or just after a reset. Capture the car's screen position relative to camera on a fixed replay at 60 Hz and 120 Hz, including resets and an accelerating turn. Compare with interpolation disabled on manually positioned visuals only. Keep normal animation and committed state unchanged, and require trace parity and smaller measured relative steps before landing a change.

### Measure first-race hitches separately from steady-state frame pacing

`RaceWorld._ready` builds course, grid visuals, camera setup and audio on entry. `MusicLoop.from_wav` prepares streams at scene boundaries. Race and Garage setup are candidates for main-thread stalls. One older loaded-host capture measured 6.0–8.1 seconds from RaceWorld instantiation to ready and another 0.5–0.6 seconds to its first frame. Rebaseline the current build against that record. Record click-to-first-visible-grid, longest frame across that transition, and three warmed laps on two heavy courses in one and four views. Use a cold launch plus consecutive next-course and rematch transitions, with the same settings and input trace. Split CPU instrumentation into course generation, mesh/import resource lookup, material/shader first use and audio startup before changing anything. Set a product target once baselined. Try one yield to a real transition frame, followed by caching reuse of static course or audio resources only where timings support it. Keep Attempt IDs, seed and save ownership unchanged. Report p50/p95/p99 and missed display intervals, plus CPU/GPU timing where available. [Four-view loading evidence](docs/evidence/four-view-budget-20261206.md#audio-memory-and-loading).

### Keep rendering performance and physics promotion as separate gates

The current Windows release template measured opt-in Jolt at 7.841–8.221 ms p99 against the 4 ms logical-tick gate. The production backend uses kinematic motion. Profile presented frames independently on that backend. [Windows timing evidence](docs/evidence/jolt-windows-budget-20261208.md). Extend the existing divergent-view budget coverage to three real mixed-visibility laps after warm-up at 1280×800 and 1920×1080. Inspect CPU, GPU, draw/triangle counts and presented intervals separately. Add a player-facing 3D resolution option only after it reduces frame misses on an actual target. Verify HUD sharpness stays independent and report a single shared world and exactly one active viewport per seat.

### Shrink live diagnostic cost with evidence

Prior headless evidence puts the capped 600-tick race telemetry window at roughly 55 MB with eight cars. The old growing local session log has already been bounded. Inventory live consumers of `RaceSimulation.telemetry` and retain the newest record or a compact set of live fields where that satisfies their contracts. Keep full traces in the explicit replay, calibration and training paths. Compare resident and Godot static memory after 600 ticks and after rematch in Practice, Quick Race, Time Attack and four-player Local. Require identical committed trace chains and equivalent working diagnostics before reducing default data. [Race memory evidence](docs/evidence/race-memory-20261207.md).

The old four-view lab also measured about 0.14 ms median per redundant `_update_presentation(0.0)` call. The current tick path still calls it and `_process` calls the frame path. If the cost persists, keep transition cues, simulation and replay-visible state on their committed tick and move only purely visual updates to the frame path. Preserve the headless assertions that rely on synchronous UI updates. Validate a countdown, local disconnect, manual recovery, HUD drift and championship results on a real window with trace parity. Audit the multilistener mixer separately, where `update_multi()` and `advance_multi()` each rebuild targets. Preserve standalone atomic validation and smoothed mixer snapshots at every call boundary. [Duplicate work measurements](docs/evidence/four-view-budget-20261206.md#duplicate-work-audit).

Time Attack provides a specific allocation probe. Each HUD refresh in `RaceWorld._update_status` requests a full GameFlow snapshot. During a flying lap it also requests a TimeAttackSession snapshot that copies identity, thresholds and gate arrays. Count calls and profile allocations during run-up, a flying lap, pause and results at 60 and 120 Hz. If material, read committed scalar time and cache the stable medal text for the attempt. Compare the full visible clock and medal states, including an ineligible car and a reset, and verify replay parity.

### Prototype an elevated camera for the top-down play style

The three existing camera modes are chase, near chase and hood. Add a reversible solo Practice prototype with a higher, less foreshortened view and speed-based look-ahead. Test Riviera's hairpin and an elevation-heavy track using identical input traces, with a player-car silhouette that survives both pale and dark road surfaces. Compare how early the exit becomes visible, whether it is easy to distinguish reverse from forward motion and whether the car is ever hidden by scenery. Only offer it in multiplayer after one-seat readability, corner perception and two/four-view performance hold. Keep this a camera option, with no changes to grip or checkpoints.

### Make circuit atlases and route cues carry the art direction

The Riviera capture reads the road edge well but repeats tree forms and cyan/yellow roadside marks at high frequency. Metro's skyline and long shadows are legible and give the route a separate identity. Add three situated landmarks per course whose silhouettes can be spotted before a meaningful turn. Prefer a switchback's clearing, a tunnel mouth, an overlook or a sculpture over repeating more scenery. Use existing generated route geometry for a course-selection silhouette and a short course note. At race speed run a three-second approach capture per landmark and check recognition, turn direction and road-edge contrast at 1280×800 split-screen.

**Keep car silhouettes legible in direct sun.** In the Riviera drift capture and the two-seat Alpine start, the pale roof and rear deck lose facet detail. Capture one existing starter livery at a fixed driving distance in sun, shade and a tunnel approach. Try a darker rear-deck facet using an existing material slot and compare it at quarter-screen size. Require a distinct roof, glass and deck in all three lighting conditions and unchanged draw calls before applying the treatment to more cars.

### Finish accessibility and desktop behavior with an actionable matrix

The plan calls for per-player FOV and scale, non-color cues, more audio controls and reduced motion. Main menu exposes music, effects and units. Inventory which options reach the production scene versus labs. Start with one focused change. Candidate changes include reliable fullscreen/window shortcuts with remembered valid window bounds, a persisted HUD scale applied in solo and split, or separate music/engine/environment/UI and mono controls backed by the existing audio routing. Verify keyboard-only navigation in all available states, a readable 150% scale, a padding-safe localized string stress fixture and the actual macOS window lifecycle. Preserve drag-resize and Cmd+Q semantics. Document real devices/platforms tested.

For the macOS window pass, resize at the title, start with the keyboard, hold throttle, move focus to a second display and return. Check focus restoration, fresh throttle input on resume, access to close/minimize/resize, and a single Command-Q request. Include the pending-save case.

### Offer friendly competition without widening the release

Two bounded experiments suit the existing game. Add a Time Attack sector comparison against the local personal-best ghost using the committed timing gates. Give the delta a clear plus or minus sign and let players hide it. Give Practice one repeatable corner challenge using the existing drift-zone definitions and safe reset rules. Report whether the drift qualified and how many points it earned. Keep these optional, offline and separate from race progression. Measure whether someone can retry the corner or compare a sector before opening a manual. Leave new cups, learned opponents and cosmetic damage rollout to their existing milestone gates.

For the sector comparison, try a Riviera marshal's pit board at an existing timing gate. Use the owning driver's signed split, with a brief readable text equivalent. Verify the first lap, a missing ghost, and an invalidated or reset lap before producing artwork for other circuits.

### Turn landmarks into unlockable garage postcards

Give each course a postcard showing a recognizably Roadstorm landmark, a route outline and the player's best result. Award the first postcard on a clean finish, including low placements. Make the postcard available in Garage and return focus to the next race action. Prototype one Riviera card with existing scene geometry and local profile fields. Verify Guest behavior, safe dismissal with a controller and that repeating a finish cannot duplicate an award. Only commission the other five once the reward helps players remember and choose circuits.

### Restore hosted PR review feedback

The hosted GLM review completed with `startup_failure` and created zero jobs for the pending-quit, solo results and local HUD patches. GitHub rejected a rerun of the first failed run. The local workflow linter passed. Identify the startup rejection from the GitHub Actions run details and repository configuration. Verify a scoped same-repository PR starts the reviewer and shows a clear completed, skipped or failed result for its current revision. [Example failed run](https://github.com/L-K-M/Roadstorm/actions/runs/48267020381).
