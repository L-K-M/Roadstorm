# Four-view RaceWorld rendering budget (J53, PLAN M3.5, 2026-12-06)

Status: measured on one development Mac and frozen as a regression budget.
Not a release gate result: nothing here was measured on reference hardware,
and no human reviewed the captures or played the measured races.

Round 1 (2026-12-07) rebased the change onto main `5dbf8ad`, addressed the
review findings and refroze the budget there, then rebased onto `4c1fccf`
for the final checks: see "Round 1" at the end. The sections from "Method"
to "Real-pace laps" are round 0 measurements on `0d73387`, corrected where
the review found them inaccurate; "Frozen budget" and "Checks run" describe
round 1.

## Scope and source identity

Work was done in private plain snapshots of main `0d73387` under
`work/agents/four-view-budget/`. Three trees were measured:

| Tree | Contents |
| --- | --- |
| before (m1) | `0d73387` plus the budget lab only |
| after (m2) | `0d73387` plus the lab and the car shadow proxy (the change below) |
| probe | `0d73387` plus the lab and job-local CPU, memory and image probes (not part of the patch) |

Godot `4.7.2.stable.official.ed1daf0bf`, rendering method `gl_compatibility`
(OpenGL 4.1 over Metal 91.7), Apple M4 Max, macOS 27.0.1, 14 CPU threads.
Fullscreen on the 1920x1080 display, so four-view panels are 960x540 and the
one-view panel 1920x1080, 3D scale 1.0, no MSAA, VSync disabled, frame cap
off, `--audio-driver Dummy`. The host was shared with other workers' Godot
runs throughout; load averages are recorded per run. This is the only host
available to this job. It is not one of the reference profiles of
docs/TECHNICAL_DESIGN.md, so frame times here say nothing about them.

## Method

`tools/four_view_budget_lab/race_world_budget_entry.gd` builds the real
`scenes/race.tscn` as a local exhibition: four gamepad seats plus four AI
fill the eight-car grid (or one seat plus seven AI for the one-view
control), car `car.sparrow`, default slot settings, the kinematic backend
RaceWorld uses by default. Everything RaceWorld builds is present: course
scenery and LOD, landmarks, horizon, Riviera's spectacles, the per-seat
HUDs, the shared audio mix and music. Cosmetic debris is not: it is
development-only and off by default (`cosmetic_damage_development_enabled`
false, and it requires the Jolt backend), so the default race measured here
has none.

Input is `RaceWorldBudgetAutopilot`: each seat's own ClassicPlanner steering
and handbrake with full throttle, sent as raw gamepad frames through the
real `LocalRaceControls` path. Seat k starts k x 600 ticks (10 s) after GO,
so the four views are spread over the lap instead of showing one pack; the
third panel holds the rear view for 3 s of every 20 s. Nothing reads a clock
or random source, so a tick replays to the same state (two repeated Riviera
sweeps matched their first runs' camera poses at 2,127 and 2,128 of 2,128
ticks, the odd one by one rounding step of the record).

Lap sweeps run from the grid until every seat has driven a full lap (6,300
to 6,900 ticks). Each step advances three committed ticks, pins the drawn
pose to that tick and draws it twice: with the course sun's shadows and
without. Three sweeps per tree: four views with the default camera, four
views with an alternate set (near chase, hood, chase, chase; rear view on
panels 1 and 4), and the one-view control. Scene runs replay to a chosen
tick, freeze, time 600 frames with shadows and 600 without, save panel and
window PNGs, and draw Godot's overdraw debug view.

Counters are `Viewport.get_render_info()` per panel SubViewport, read once
per drawn frame and summed over the panels. Measured property of Godot
4.7.2's Compatibility renderer: the directional shadow passes' draw calls
and objects are counted under `RENDER_INFO_TYPE_VISIBLE`, and
`RENDER_INFO_TYPE_SHADOW` reports only their primitives (with the sun's
shadows off, visible triangles are unchanged and visible draws fall). The
lab therefore reads main-pass draws from the shadowless frame of each pair,
and shadow draws are the difference. GPU timers are not available in
Compatibility (`viewport_get_measured_render_time_gpu` returns 0); per-view
render CPU time is recorded.

Desktop interference: another project's session on this Mac opened its own
Godot windows from time to time, which took the screen from the lab's
fullscreen Space; macOS then stops drawing the hidden window. The lab never
steps the race past an undrawn state, asks for its window back after 20 s
without a drawn frame and counts each request (`race.window_reclaims`, 0 or
1 in the final sweeps), and leaves the first frame interval after a gap
untimed. A local race also pauses when its window loses focus; the lab then
resumes it as a player would, without a simulation step, and lists the tick
(`race.focus_resume_ticks`). Runs that failed this way before the reclaim
retry existed were rerun; one scene run hung in a capture wait (fixed, see
the lab README) and was rerun.

## Which draws the caps count

docs/TECHNICAL_DESIGN.md sets "≤350k visible triangles/250 draw calls in one
view; ≤900k triangles/650 draw calls aggregated across four views" and adds
"Geometry totals are summed per output frame across active views; repeated
geometry counts again. ... Record shadows/overdraw separately".
docs/BENCHMARKS.md says "Triangle/draw totals sum submissions across active
views, including repeated objects, with shadow work and overdraw recorded
separately." This record reads the caps as main-pass (view) draws and
triangles: the triangle cap says "visible", and both documents keep shadow
work out of the totals and record it separately. The 650 and 250 figures
are therefore compared with main-pass draws. Draws including the 16
directional shadow passes (4 splits x 4 panels) are recorded beside them and
frozen as their own ceilings, so neither can grow unnoticed.

## Four-view worst frames per course

Round 0 (`0d73387`). Highest value of each metric over both four-view lap
sweeps (default and alternate cameras, after the change below; these
main-pass maxima are the same before and after, see the change section for
the two alternate-camera exceptions). Headroom is against the TECHNICAL_DESIGN
caps. Round 1 values on `5dbf8ad`, per layout, are in "Round 1".

| Course | Main draws (cap 650) | Triangles (cap 900k) | Busiest view draws (cap 250) | Busiest view triangles (cap 350k) | Draws with shadows | Shadow triangles |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Riviera Run | 353 (46%) | 177,990 (80%) | 119 (52%) | 48,970 (86%) | 764 | 355,800 |
| Alpine Switchback | 489 (25%) | 172,054 (81%) | 133 (47%) | 47,365 (86%) | 949 | 469,872 |
| Emerald Rally | 321 (51%) | 148,178 (84%) | 119 (52%) | 41,414 (88%) | 624 | 298,378 |
| Canyon Voltage | 287 (56%) | 170,210 (81%) | 98 (61%) | 46,922 (87%) | 571 | 310,234 |
| Metro Sunset | 296 (54%) | 154,954 (83%) | 97 (61%) | 43,108 (88%) | 630 | 301,686 |
| Stormpeak Finale | 357 (45%) | 184,210 (80%) | 118 (53%) | 50,422 (86%) | 764 | 369,844 |

Worst four-view frames overall:

- Main draws: Alpine Switchback, tick 1371, 489 draws (132, 103, 127,
  127 per panel). The seats are at 704 m, 262 m and 18 m (two panels) into
  the lap, so the views diverge; this is the least headroom of any cap (25%).
- Triangles: Stormpeak Finale at GO (tick 201), 184,210, all four cameras
  on the grid looking down the start straight. The grid frame is the
  triangle maximum on every course; divergent frames stay below it.
- Draws with shadows: Alpine Switchback, tick 1374, 949 (before the change:
  1,237 on the Alpine grid during the countdown).

Every seat drove its full lap in every sweep. Riviera's aircraft crossing
and finish spectators, Emerald's helicopter and Canyon's freight train ran
during the measured laps (event counts are in each result's
`race.spectacle_events`).

## One-view control

| Course | Draws (cap 250) | Triangles (cap 350k) | Draws with shadows | Shadow triangles |
| --- | ---: | ---: | ---: | ---: |
| Riviera Run | 90 (64%) | 44,672 (87%) | 208 | 88,058 |
| Alpine Switchback | 116 (54%) | 42,942 (88%) | 291 | 116,100 |
| Emerald Rally | 91 (64%) | 35,828 (90%) | 187 | 74,514 |
| Canyon Voltage | 71 (72%) | 41,316 (88%) | 156 | 77,338 |
| Metro Sunset | 96 (62%) | 37,510 (89%) | 199 | 88,794 |
| Stormpeak Finale | 87 (65%) | 44,812 (87%) | 241 | 111,572 |

The busiest four-view panel (133 draws, 50,422 triangles) is close to the
one-view maximum (116, 44,812). The four-view sum is about four times a
single view because each panel draws the full world again; repeated
geometry counts again, as the design text requires.

## Shadow cost

The course sun casts four PSSM splits up to 250 m into a 4096 shadow
atlas, rendered per SubViewport: 16 directional shadow passes per
four-view frame. Before the change below, shadow passes were most of the
submitted draws (Alpine grid: 760 of 1,237), and shadow triangles were 1.8
to 2.7 times the main-pass triangles. Scene runs at the worst frames (600
timed frames each) put a number on it: the summed per-panel render CPU time
(median) is 1.7 to 2.7 ms with shadows against 1.1 to 1.5 ms without, and
the median frame interval grows by 0.5 to 1.2 ms. Shadow splits are
computed from each panel's own camera, so the passes cannot be shared
between views.

## Change: one shadow draw per car (car shadow proxy)

A starter car mesh has four material surfaces (body, glass, tire, trim),
and every shadow pass drew each surface separately: up to 4 draws x 4
splits x 4 panels = 64 shadow draws per car per frame. The depth a car
writes into a shadow map does not depend on its materials.
`src/presentation/car_shadow_proxy.gd` (`CarShadowProxy`) gives each car
visual one `SHADOWS_ONLY` child that draws all its triangles as one surface
and stops the visual itself from casting. The merged mesh is built once per
source mesh and shared. It keeps the imported automatic LODs: the merged
surface gets a level at every threshold any source surface uses, built from
each surface's own level for that threshold, so it draws the same triangles
as the separate surfaces at every distance. The visual keeps its mesh,
materials, transform and visibility. `RaceWorld._make_visual()` attaches it
for starter LOD cars (four lines); development cosmetic damage, which edits
car meshes, keeps the old path. A visual is left unchanged when a material
is not an opaque `BaseMaterial3D` or the surfaces disagree on cull mode.

Lap maxima, before to after:

| Course | Draws with shadows, four views | Shadow draws, four views | Shadow triangles, four views | Draws with shadows, one view |
| --- | ---: | ---: | ---: | ---: |
| Riviera Run | 839 to 764 | 486 to 411 | 355,800 to 355,800 | 211 to 208 |
| Alpine Switchback | 1,237 to 949 | 760 to 531 | 469,872 to 469,872 | 337 to 291 |
| Emerald Rally | 657 to 624 | 373 to 347 | 298,378 to 298,378 | 190 to 187 |
| Canyon Voltage | 614 to 571 | 346 to 291 | 310,234 to 310,234 | 159 to 156 |
| Metro Sunset | 693 to 630 | 460 to 388 | 301,686 to 301,686 | 223 to 199 |
| Stormpeak Finale | 818 to 764 | 515 to 447 | 369,844 to 369,844 | 295 to 241 |

Main-pass draw maxima are identical before and after on all courses and
layouts, and so are the triangle maxima with the default cameras and in
one view. With the alternate cameras two triangle maxima moved: Canyon
164,894 to 164,640 and Emerald 143,790 to 143,792 (the round 0 lab read main
triangles from the shadow frame, see below; Canyon's alternate-camera shadow
triangles also moved, 304,476 to 304,772). Per tick (default cameras, about 2,100 to 2,300 paired
ticks per course), the proxy removes 11 to 300 shadow draws per four-view
frame, 34 to 98 on average per course. Simulation is untouched: camera
poses match at 35,955 of 35,958 compared ticks over all 18 sweep pairs, and
the other three differ by one rounding step of the record (0.01 m or 0.1
degrees).

Run-to-run variation: two draws of the same pinned state are not always
counted identically. Within one run, the shadow and shadowless draws of a
tick differ in main triangles on about 6% of ticks (typically a few
hundred, at most 3,520). Between two runs of the same tree, about 2% of
ticks differ in main triangles, shadow draws by up to 8 and shadow
triangles by up to 4,200. Before/after differences in triangles are of the
same order (shadow triangles within 5,600 per tick, maxima identical); the
shadow draw reduction is far outside that band.

Look: scene captures of the same frozen state with and without the proxy
were compared pixel by pixel (job-local Godot image diff, every panel and
the window, with and without shadows). At the six worst draws-with-shadows
scenes (default cameras) and two alternate-camera scenes (near chase and
hood panels, Riviera tick 2796 and Alpine tick 2262), every difference
also appears between two runs of the same tree, or with the sun's shadows
off, or both:

| Scene | Panels with differences, before vs after | Same tree, two runs |
| --- | --- | --- |
| Canyon tick 3, Emerald tick 3150 | none | not repeated |
| Alpine tick 3 | up to 21 pixels per panel | up to 18 pixels |
| Riviera tick 195, Metro tick 3708 | up to 154 pixels, at most 2 by more than 8 levels | up to 7 pixels, at most 2 by more than 8 levels |
| Stormpeak tick 2928 | first panel: about 1,070 pixels, with and without shadows | about 1,090 pixels, same area |
| Riviera tick 2796, alternate cameras | hood panel: 84 pixels by 1 level; fourth panel: up to 202 pixels, 6 by more than 8, also without shadows | not repeated |
| Alpine tick 2262, alternate cameras | near-chase panel: 3,000 to 4,500 pixels in the upper half, with and without shadows; hood panel: about 70 pixels at its right edge | 1,700 to 4,300 and 54 to 72 pixels, same areas |

The larger differences between runs of one tree appear with the sun's
shadows off as well, so they come from something animated in those views,
not from shadows. Nothing in the comparisons is attributable to the
proxy. No human compared the captures.

One counter effect remains: with the proxy, the shadow-on frames of the
hood and near-chase panels report 2,268 fewer and 508 more visible
triangles than the shadowless frame of the same state on about half the
alternate-camera ticks; without the proxy the two frames agree. The
shadowless frames' counts are identical in both trees. Their captures are
not byte-identical: the alternate-camera shadowless captures differ between
the trees by up to 3,071 pixels (Alpine near-chase panel) and 202 pixels
(Riviera fourth panel), in the same areas and of the same size as the
differences between two runs of one tree (table above), so they are
attributed to animated content, not to the proxy. The effect is a property
of how Compatibility attributes triangles while the shadow passes run, not
a change in what is drawn; its cause was not identified. Since round 1 the
lab reads main-pass triangles from the shadowless frame, so the effect no
longer enters the budget figures (the shadow frame's count is kept as
`triangles_with_shadows`).

## Transparency and overdraw

The four-view exhibition has no transparent surface (the scene inventory
counts 0 on every course, also with the round 1 classifier, which follows
the renderer's own rules; see "Round 1", item 3) and no omni or spot light. The transparent
materials in `src/presentation` belong to modes or features that are not
in this race: the time-attack ghost, cosmetic-damage sparks and debris.
Arcade Rush checkpoint labels (`Label3D`) are not built for an exhibition.
Each scene run drew Godot's overdraw debug view on every panel
(`Viewport.DEBUG_DRAW_OVERDRAW`, which Compatibility supports) and records
red-channel statistics. These are an uncalibrated indicator, not a fragment
count. Over the twelve four-view worst scenes the per-panel mean red level
(of 255) was 45 to 78 and the 95th percentile 83 to 136; the one-view worst
scenes read 48 to 59 and 107 to 133. The highest readings are mid-lap
frames with the seats spread over the course (Stormpeak tick 2928: means 65
to 78; Emerald tick 3150: 60 to 63 on two panels); grid frames read 47 to
54. With no transparency in these scenes, overdraw comes from opaque depth
complexity only; no reduction was attempted.

## Audio, memory and loading

- Audio is one shared multi-listener mix, not one mix per seat. Peaks: 12
  active vehicle voices (budget 16 vehicle, 32 global), 15 live streams and
  13 playing players in four-view laps; 15, 16 and 16 in one-view laps.
  Measured with the Dummy output driver, so these are mix decisions, not
  heard output.
- Load: RaceWorld ready 6.0 to 8.1 s after the scene is instanced, first
  frame 0.5 to 0.6 s later, on a host at load average 7 to 28 (target 10 s
  on the reference SSD; not measured here). Video memory peaks at 51 to
  52 MB four-view and 47 to 48 MB one-view; 632 to 754 nodes.
- In the sweeps, Godot static memory grew by about 128 MB (four views) and
  76 MB (one view) per measured lap. A headless probe (`RaceWorld` with the
  same autopilot, 2,400 ticks, no lab records) separated the causes:
  - RaceSimulation keeps a rolling window of per-tick telemetry. RaceWorld
    bounds it for every attempt (`src/presentation/race_world.gd:1290`,
    `PRACTICE_TELEMETRY_LIMIT` = 600 records, `src/race/race_simulation.gd:52`;
    trimming at `race_simulation.gd:382-385`). Each record holds deep copies
    of every car's planner and rules telemetry
    (`race_simulation.gd:538-545` and `:779-800`), about 83 KB per tick, so
    the full window holds about 50 MB: clearing it freed 49.7 MB (four
    views) and 53.2 MB (one view). The window is bounded, so this is a
    fixed cost per race, not growth across a race or across rematches.
    Possible follow-up, not done here (`src/race/` belongs to another
    worker): keep only the fields the live consumers read in the rolling
    window, or shorten it, if 50 MB matters on the target hardware.
  - Most of the rest was the lab: it kept every frame record in memory, about 17 KB
    per four-view record and 8 KB per one-view record (75 MB and 26 MB per
    lap). The lab now folds frames into running statistics as they arrive
    (`race_world_budget_lab.gd`, `_fold()`), and writes them only to the
    frames file. With that change (real-pace laps below), static memory
    rises by about 60 MB over the first 1,000 ticks while the telemetry
    window fills and then stays within 1 MB for the next 1,500 ticks.
  - A smaller residual remains (headless probe, Riviera, four seats, static
    memory every 600 ticks): flat from tick 1,200 to 2,400 (191.9 MB, then
    191.4 MB), then growing by about 3.84 KB per tick to 202.9 MB at tick
    5,400. The endpoint slope from tick 1,200 to 5,400 is 2.6 KB per tick;
    the growth itself runs at 3.84 KB per tick. Object and node counts stay
    constant, so it is array or dictionary data, not nodes. About 16 MB
    over the rest of a four-view lap; the source was not identified in this
    job. Follow-up: find it before multi-lap races; if it stayed linear, a
    three-lap race (about 19,000 ticks) would add about 65 MB.
  - RSS samples (`ps`) are noisy on this host because macOS compresses
    memory under pressure from other workers (one run read 346 MB after
    ready where the others read 454 to 465 MB), so static memory is the
    figure to compare.

## Duplicate work audit

| Candidate | Finding | Action |
| --- | --- | --- |
| Shadow maps per SubViewport | 16 directional passes per four-view frame; splits follow each panel's camera, so they cannot be shared | Car surfaces merged for shadows (above); split count measured below, not changed |
| Environment and post per view | One `WorldEnvironment` and one sun in the shared world; no per-view environment or post effect | None needed; guarded by the inventory check |
| Root 3D pass | The root viewport has no 3D camera; it draws only canvas (5 to 8 draws) | None needed; guarded |
| HUD per seat | One HUD per panel is required; all four share one panel style; updating all four costs 0.023 ms per tick (median) | None |
| Presentation update | `_update_presentation()` runs at the end of each committed tick and again each rendered frame: 0.14 ms per extra call in four-view (median) | Not changed: small, and `race_world.gd` is shared with other workers |
| Audio per seat | One shared mix; `update_multi()` and `advance_multi()` each rebuild all targets every tick: 0.14 ms per extra rebuild (median) | Not changed: small, audio code is outside this job |
| Duplicated resources per view | Views share the world and its resources; car liveries duplicate the mesh per car (eight cars), not per view | None |
| Scenery animation per view | Spectacles are driven once by the simulation tick; cameras never touch them | None |
| Car LODs | The cars' imported LOD levels are used for both passes; the separate LOD1/LOD2 starter files are not loaded by RaceWorld | Follow-up only |

## Experiment, not applied: two shadow splits

Same scenes with the sun at `SHADOW_PARALLEL_2_SPLITS` instead of four
(`--shadow-splits=2`, a lab override; course code unchanged):

| Scene (four views) | Draws with shadows, 4 to 2 splits | Shadow triangles, 4 to 2 splits | Frame p50 with shadows, 4 to 2 splits |
| --- | ---: | ---: | ---: |
| Alpine Switchback, tick 3 | 937 to 753 | 468,856 to 241,884 | 3.78 to 3.69 ms |
| Canyon Voltage, tick 3 | 542 to 452 | 309,284 to 181,972 | 2.95 to 2.65 ms |
| Emerald Rally, tick 3150 | 624 to 510 | 280,114 to 149,428 | 3.21 to 3.06 ms |
| Metro Sunset, tick 3708 | 630 to 479 | 298,742 to 157,264 | 3.15 to 2.88 ms |
| Riviera Run, tick 195 | 764 to 612 | 355,546 to 210,502 | 3.49 to 3.16 ms |
| Stormpeak Finale, tick 2928 | 749 to 573 | 368,078 to 192,072 | 3.44 to 3.19 ms |

Two splits remove 17 to 24% of the submitted draws and 41 to 48% of the
shadow triangles. The median frame interval with shadows fell by 0.1 to
0.3 ms, but the shadowless blocks of the same runs moved by -0.5 to +0.3
ms, so the frame-time effect is inside this host's run-to-run spread. It
also changes the look: 0.4 to 1.8% of the window's pixels change by more
than 8 of 255 levels with shadows, while the shadowless captures match
within run-to-run noise, because each split then covers more distance at
the same shadow resolution. It is recorded as an option for slower
hardware, not applied.

## Renderer comparison (indicative, this Mac only)

The same scenes in Forward+ and Mobile (both Metal 4.0 on this Mac) and in
GL Compatibility, fullscreen, VSync disabled, 600 timed frames per block.
The project renderer was not changed. Counters mean different things per
renderer (Forward+ and Mobile report shadow-pass draws under SHADOW,
Compatibility under VISIBLE), so the table lists main and shadow draws as
each renderer reports them.

| Scene | Renderer | Main draws | Shadow draws | Frame p50 / p99 with shadows | Render CPU per frame (median) |
| --- | --- | ---: | ---: | ---: | ---: |
| Alpine Switchback, tick 3, four views | GL Compatibility | 477 | 460 | 3.78 / 6.34 ms | 2.54 ms |
| Alpine Switchback, tick 3, four views | Forward+ | 469 | 427 | 16.66 / 16.88 ms | 0.44 ms |
| Alpine Switchback, tick 3, four views | Mobile | 365 | 204 | 16.66 / 17.20 ms | 0.36 ms |
| Stormpeak Finale, tick 201, four views | GL Compatibility | 356 | 294 | 3.49 / 6.77 ms | 2.18 ms |
| Stormpeak Finale, tick 201, four views | Forward+ | 356 | 288 | 16.67 / 16.87 ms | 0.40 ms |
| Stormpeak Finale, tick 201, four views | Mobile | 276 | 108 | 16.67 / 17.16 ms | 0.32 ms |
| Riviera Run, tick 195, four views | GL Compatibility | 353 | 411 | 3.49 / 6.68 ms | 2.28 ms |
| Riviera Run, tick 195, four views | Forward+ | 353 | 403 | 16.66 / 16.97 ms | 0.43 ms |
| Riviera Run, tick 195, four views | Mobile | 222 | 88 | 16.67 / 17.30 ms | 0.33 ms |
| Metro Sunset, tick 3708, four views | GL Compatibility | 243 | 387 | 3.15 / 6.67 ms | 1.96 ms |
| Metro Sunset, tick 3708, four views | Forward+ | 243 | 387 | 16.67 / 16.94 ms | 0.43 ms |
| Metro Sunset, tick 3708, four views | Mobile | 147 | 117 | 16.65 / 17.34 ms | 0.33 ms |
| Alpine Switchback, tick 1725, one view | GL Compatibility | 98 | 185 | 1.82 / 4.88 ms | 0.70 ms |
| Alpine Switchback, tick 1725, one view | Forward+ | 98 | 185 | 16.67 / 17.27 ms | 0.18 ms |
| Alpine Switchback, tick 1725, one view | Mobile | 76 | 84 | 16.66 / 17.36 ms | 0.16 ms |
| Riviera Run, tick 795, one view | GL Compatibility | 75 | 133 | 1.65 / 4.74 ms | 0.57 ms |
| Riviera Run, tick 795, one view | Forward+ | 75 | 133 | 16.67 / 17.15 ms | 0.18 ms |
| Riviera Run, tick 795, one view | Mobile | 54 | 47 | 16.66 / 17.23 ms | 0.14 ms |

- In Forward+ and Mobile the frame interval stayed at the display's
  16.7 ms in every run, fullscreen and windowed, although VSync was
  disabled and reported disabled. Their frame intervals therefore show only
  that these scenes held 60 fps, not how much headroom remains.
  Compatibility frames were not limited (median 3.2 to 3.8 ms four-view).
- GPU timers returned 0 in all three renderers on this host, so no GPU time
  is reported. The render CPU time per frame (sum of the panels' measured
  render CPU time) is four to seven times lower in Forward+ and Mobile.
- Forward+ reports the same main and shadow draws as Compatibility's paired
  difference (within 8%, equal on three of six scenes), which supports the
  paired-frame reading of the Compatibility counters. Mobile submits 20 to
  40% fewer main draws and a quarter to a half of the shadow draws for the
  same scenes; triangles are within 2% across all three renderers.
- Visual equivalence of the renderers was not reviewed; an earlier capture
  comparison on Riviera found Forward+ darker with the same look settings
  (docs/evidence/j53-riviera-views-20261203.md).

Recommendation, with its limits: nothing measured here argues for leaving
Compatibility. Its four-view worst frames ran at a median 3.2 to 3.8 ms and
p99 6.3 to 6.8 ms on this Mac. The other renderers' much lower render CPU
time is the one point in their favour, and it should be weighed on the
reference hardware, where the M3 renderer decision belongs. This Mac is not
a reference profile and was shared with other workers during every run.

## Real-pace laps (indicative, shared and loaded host)

One four-view lap per course at real pace (one simulation tick per engine
physics step, RaceWorld's own interpolation, shadows on, VSync disabled),
after the change. Each seat drove a full lap; the third panel used the rear
view for 3 s of every 20 s. Load averages during these runs were 13 to 22.
Emerald was rerun: in the first run another application's window hid the
lab for most of the lap (real pace keeps racing while hidden, so only 4,761
frames were drawn), and the window reclaim was then extended to real pace.
The rerun still lost ticks 2,337 to 3,548 (about 20 s) to another window
before its reclaim, and ran at load 22; its 106 ms maximum is a single
frame at tick 1,546, not investigated.

| Course | Frames | Frame p50 | p95 | p99 | Max | Draws with shadows (max) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Riviera Run | 23,328 | 3.78 ms | 6.85 ms | 7.49 ms | 24.0 ms | 764 |
| Alpine Switchback | 23,228 | 4.38 ms | 7.05 ms | 7.68 ms | 21.4 ms | 954 |
| Emerald Rally | 20,482 | 2.93 ms | 8.53 ms | 9.28 ms | 106.2 ms | 612 |
| Canyon Voltage | 25,287 | 3.59 ms | 6.59 ms | 7.29 ms | 14.9 ms | 574 |
| Metro Sunset | 21,110 | 3.74 ms | 6.82 ms | 7.51 ms | 14.5 ms | 630 |
| Stormpeak Finale | 21,742 | 5.35 ms | 7.41 ms | 8.04 ms | 16.0 ms | 764 |

These are presented frame intervals of an uncapped Compatibility renderer
on a 14-thread M4 Max shared with other workers' Godot runs. They do not
establish the 16.7 ms p95 or 25 ms p99 release gates of
docs/TECHNICAL_DESIGN.md on any reference profile. BENCHMARKS.md asks for a
warm-up lap and at least three timed laps per course and layout; this
record has one real-pace lap per course and four-view layout, plus the
counter sweeps above. The other maxima are isolated single frames; they
were not investigated further.

## Frozen budget

Round 1. `tools/four_view_budget_lab/budget_ceilings.json` freezes, for the
`gl_compatibility` renderer, three layouts measured on `5dbf8ad` plus this
patch: `four_view` (default cameras, 960x540 panels, rear view on the third
panel), `four_view_alt` (near chase, hood, chase, chase; rear view on the
first and fourth panels) and `one_view` (1920x1080). Each layout has its
frozen run settings (`run`) and, per course, a ceiling for eight metrics:
main-pass draws and triangles (summed and busiest view, both from the
shadowless frame), draws including the shadow passes (summed and busiest
view), shadow triangles, and HUD canvas draws. Ceiling = ceil(1.10 x that
layout's lap maximum on the course in the after-sweep), never above a design
cap; the 10% margin covers the run-to-run variation above and small content
changes. The design caps (650/900k summed over four views, 250/350k per
view) are constants in the checker and are checked as well. Measured maximum
/ ceiling:

`four_view`:

| Course | Main draws | Triangles | Busiest view draws | Busiest view triangles | Draws with shadows | Busiest view with shadows | Shadow triangles | Canvas draws |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Riviera Run | 353 / 389 | 178,050 / 195,856 | 119 / 131 | 49,006 / 53,907 | 764 / 841 | 230 / 254 | 355,392 / 390,932 | 64 / 71 |
| Alpine Switchback | 489 / 538 | 172,054 / 189,260 | 133 / 147 | 47,365 / 52,102 | 949 / 1,044 | 280 / 308 | 469,872 / 516,860 | 64 / 71 |
| Emerald Rally | 321 / 354 | 148,178 / 162,996 | 119 / 131 | 41,414 / 45,556 | 624 / 687 | 206 / 227 | 298,378 / 328,216 | 64 / 71 |
| Canyon Voltage | 287 / 316 | 170,210 / 187,232 | 98 / 108 | 46,922 / 51,615 | 571 / 629 | 175 / 193 | 310,234 / 341,258 | 64 / 71 |
| Metro Sunset | 276 / 304 | 154,954 / 170,450 | 97 / 107 | 43,108 / 47,419 | 630 / 693 | 209 / 230 | 301,686 / 331,855 | 64 / 71 |
| Stormpeak Finale | 357 / 393 | 184,210 / 202,632 | 118 / 130 | 50,422 / 55,465 | 764 / 841 | 258 / 284 | 369,844 / 406,829 | 64 / 71 |

`four_view_alt`:

| Course | Main draws | Triangles | Busiest view draws | Busiest view triangles | Draws with shadows | Busiest view with shadows | Shadow triangles | Canvas draws |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Riviera Run | 349 / 384 | 167,696 / 184,466 | 119 / 131 | 49,006 / 53,907 | 739 / 813 | 223 / 246 | 341,152 / 375,268 | 64 / 71 |
| Alpine Switchback | 481 / 530 | 168,051 / 184,857 | 133 / 147 | 47,365 / 52,102 | 920 / 1,013 | 272 / 300 | 406,688 / 447,357 | 64 / 71 |
| Emerald Rally | 320 / 352 | 143,790 / 158,169 | 119 / 131 | 41,414 / 45,556 | 622 / 685 | 196 / 216 | 291,956 / 321,152 | 64 / 71 |
| Canyon Voltage | 286 / 315 | 164,640 / 181,105 | 89 / 98 | 46,922 / 51,615 | 543 / 598 | 167 / 184 | 304,496 / 334,946 | 64 / 71 |
| Metro Sunset | 296 / 326 | 150,154 / 165,170 | 97 / 107 | 43,108 / 47,419 | 627 / 690 | 211 / 233 | 300,618 / 330,680 | 64 / 71 |
| Stormpeak Finale | 348 / 383 | 179,576 / 197,534 | 118 / 130 | 50,422 / 55,465 | 762 / 839 | 258 / 284 | 371,400 / 408,541 | 64 / 71 |

`one_view` (one panel, so summed and busiest-view figures are equal):

| Course | Main draws | Triangles | Busiest view draws | Busiest view triangles | Draws with shadows | Busiest view with shadows | Shadow triangles | Canvas draws |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Riviera Run | 90 / 100 | 45,092 / 49,602 | 90 / 100 | 45,092 / 49,602 | 208 / 229 | 208 / 229 | 87,746 / 96,521 | 16 / 18 |
| Alpine Switchback | 116 / 128 | 42,942 / 47,237 | 116 / 128 | 42,942 / 47,237 | 287 / 316 | 287 / 316 | 116,100 / 127,711 | 16 / 18 |
| Emerald Rally | 91 / 101 | 35,828 / 39,411 | 91 / 101 | 35,828 / 39,411 | 187 / 206 | 187 / 206 | 74,514 / 81,966 | 16 / 18 |
| Canyon Voltage | 71 / 79 | 41,316 / 45,448 | 71 / 79 | 41,316 / 45,448 | 156 / 172 | 156 / 172 | 78,008 / 85,809 | 16 / 18 |
| Metro Sunset | 96 / 106 | 37,510 / 41,261 | 96 / 106 | 37,510 / 41,261 | 199 / 219 | 199 / 219 | 88,794 / 97,674 | 16 / 18 |
| Stormpeak Finale | 87 / 96 | 44,812 / 49,294 | 87 / 96 | 44,812 / 49,294 | 241 / 266 | 241 / 266 | 111,572 / 122,730 | 16 / 18 |

Headroom against the design caps (after the change): four views, main draws
489 of 650 (Alpine, 25% left), triangles 184,210 of 900k (Stormpeak), busiest
view 133 of 250 draws (Alpine) and 50,422 of 350k triangles (Stormpeak); the
alternate cameras stay within those figures. One view: 116 of 250 draws
(Alpine), 45,092 of 350k triangles (Riviera). The file also records the
measured maxima behind each ceiling and, per course, the frozen content
inventory (`inventory`): triangles 127,142 to 143,042, shadow-caster
triangles 99,302 to 113,036, draw units 402 to 454 and geometry instances 355
to 415, each including 3 to 6 hidden instances (2,100 to 2,848 triangles),
with 0 transparent, 0 alpha-clipped and 0 unmeasured surfaces, no local
lights, and the sun's four splits to 250 m.

Checks that read the file:

- Windowed, desktop tier, one row per layout over all six courses:
  `race_world_four_view_budget`, `race_world_four_view_alt_budget` and
  `race_world_one_view_budget` run `race_world_budget_entry.gd --courses=all
  --layout=<layout> --ceilings=...` and exit 1 for any violation listed in
  item 1, 2 and 7 of "Round 1"; their markers require `"courses":6` and
  `"pass":true`. `race_world_four_view_budget_lowered` runs Riviera against
  `budget_ceilings_lowered.json` (every ceiling and inventory growth count
  halved) and must exit 1 with exceeded ceilings. Run them fullscreen on a
  1920x1080 display with the engine flags in the registry comment.
- Headless, extended tier: `race_world_budget_inventory` compares each
  course's four-player content inventory with the frozen one plus 5%
  (triangles, shadow-caster triangles, draw units, instances, unranged
  triangles), at most the frozen transparent, alpha-clipped and unmeasured
  surfaces and local lights, exactly one WorldEnvironment, one sun, four
  cameras and four SubViewports, no root 3D camera and the sun's shadow
  settings, after the transparency classifier's 16 controls;
  `race_world_budget_inventory_lowered` must fail;
  `race_world_budget_refused_options` must refuse a ceiling check with
  measurement-changing options; `race_world_budget_ceilings_check` feeds the
  checker synthetic results (105 cases, see item 1);
  `race_world_budget_lap_completion` checks the lab's seat-set rule (item 7).

## Checks run

Round 1, on scratch copies of `4c1fccf` plus this patch,
`tools/ci/ci.sh --source-sha 4c1fccf-budget-r1 --timeout 900`:

- `all`: PASS (doctor, import, validate, 27 tests including the new
  `test_car_shadow_proxy.gd`, export-prep; 887 s).
- `labs --tier fast`: PASS, 115 labs (285 s).
- `labs --tier extended --filter race_world_budget`: PASS, 4 labs:
  `race_world_budget_inventory` (142 checks, 43 s),
  `race_world_budget_inventory_lowered` (exit 1 as registered, 5 of 36
  checks failed), `race_world_budget_refused_options` (exit 1 as
  registered, all seven settings named) and `race_world_budget_ceilings_check`
  (105 cases, 224 checks).
- After the recheck fix (seat set, next-pass chain), on `4c1fccf` plus the
  updated patch: `labs --tier extended --filter race_world` PASS, 13 labs,
  including `race_world_budget_lap_completion` (6 cases, 18 checks) and
  `race_world_budget_inventory` (143 checks); the windowed
  `race_world_four_view_budget` row passed again (72 checks, six courses,
  259 s).
- `labs --tier extended --filter race_world`: PASS, 12 labs, including
  `race_world` (187 s), `race_world_course_selection` (extended on main now,
  44 s), `race_world_car_selection`, `race_world_audio`,
  `race_world_negative_controls`, both Riviera style RaceWorld labs,
  `cosmetic_terrain_race_world` and the four budget rows.
- `test --filter test_car_shadow_proxy` (497 checks) and `test --filter
  test_lod_visibility`: PASS.
- `cosmetic_race_integration` (extended): PASS, race trace SHA-256
  `7b75e0fd271edea40fef56aa5ff4e4c9caf679400069434b4aa354c9185f3392`
  unchanged. With `--cosmetic-enabled=1` (run directly, headless): 156
  checks pass, trace SHA-256
  `b4060ea8c84edcd56c4d74dd50ae0a52960d06646104033246cd7a56ba9cea0e`,
  identical to pristine `4c1fccf` without this patch (the hook leaves the
  development debris path on the original meshes). Round 0 recorded
  `7b75e0fd...` for this run on `0d73387`; the change comes from main, not
  from this patch.

Windowed, fullscreen on the 1920x1080 display with `--rendering-method
gl_compatibility --audio-driver Dummy --disable-vsync`, on `4c1fccf` plus
this patch, with the registered arguments:

- `four_view`: pass, 72 checks over six courses (256 s); `four_view_alt`:
  pass, 72 checks (245 s); `one_view`: pass, 60 checks (148 s). These runs
  reproduced 138 of the 144 frozen maxima exactly; the other six differ
  within the run-to-run variation (shadow triangles by up to 670, draws with
  shadows by up to 3). The highest value relative to its ceiling was 91%
  (alternate-camera Canyon, 546 of 598 draws with shadows). No window
  reclaims; one focus resume (alternate-camera Riviera); every lap complete
  with two unpaired samples.
- Lowered file, Riviera: exit 1, 13 violations: all eight Riviera metrics
  above their halved ceilings, and the five courses not run.
- Riviera only, real file: exit 1; Riviera passed its 12 checks and the five
  other courses were reported as not measured.
- `--max-ticks=1500`, real file: refused before measuring, exit 1 (1 s).
- Truncated, all six courses with `--max-ticks=1500` against the job-local
  file with a 1,500-tick run block: exit 1, every course "no valid
  measurement" with each seat's reason (88 s).
- Headless on the same tree, run directly: the inventory check, its lowered
  control, the option refusal, the checker regression and the proxy test
  gave the same results as in CI.

The Riviera runs log Godot's "MultiMesh interpolation is being triggered
from outside physics process" warning from the spectacle flags, because the
lab steps ticks itself; round 0 logged it too. No run logged an engine
error.

## Limits and not done

- One host, not a reference profile, shared with other workers' Godot runs
  (load averages 7 to 28). No reference-hardware claim is made, and the
  frame-time gates of docs/TECHNICAL_DESIGN.md remain open.
- Counts are for `gl_compatibility` at 960x540 four-view and 1920x1080
  one-view panels; other renderers or panel sizes need their own ceilings.
- GPU time was not available in any renderer here; Forward+ and Mobile
  frame intervals were limited to the display rate.
- One real-pace lap per course in four views, not the warm-up lap plus
  three timed laps per layout that docs/BENCHMARKS.md asks for; no
  real-pace one-view laps.
- Cosmetic debris (development-only, off by default) and other modes (time
  attack ghost, Arcade Rush labels) were not measured.
- No human looked at the captures, listened to the audio or played the
  measured races. Audio figures are mix decisions with the Dummy driver.
- Not identified: the source of the residual memory growth (3.84 KB per
  tick after tick 2,400 in the probe), and why the shadow-on frames of
  near-camera panels report different visible triangles with the proxy.
- Not changed, left as follow-ups: the shadow split count, the duplicate
  presentation and audio target updates per tick, the size of the
  telemetry window, and use of the cars' separate LOD files.
- Round 1 froze each layout from one sweep on `5dbf8ad`; the 10% margin was
  not re-derived from repeated sweeps. The final checks ran on `4c1fccf`,
  whose changes since `5dbf8ad` touch no rendering, RaceWorld, course or car
  file.
- The headless inventory sees content present at setup. Nodes created later
  in a race are covered only for the measured laps, through the windowed
  end-of-lap inventory; none appeared.

## Round 1 (2026-12-07): review fixes, measured on `5dbf8ad`

Two independent reviews of round 0: StepFun (changes required) and DeepSeek
(approve). Neither found a problem with the car shadow proxy. Round 1
rebased the change onto main `5dbf8ad` (8f8eaf8 clears Riviera's finish
trees, which changes Riviera's counts), fixed the ceiling checks that failed
open, and refroze the budget from new sweeps of the rebased tree. Copies:
`5dbf8ad` plus the lab only (before, m1) and `5dbf8ad` plus this patch
(after, m2), each with its own `config/name`.

### Item 1: the ceiling check covered only what the run produced

Round 0's `check_results()` judged only the results it was given and the
metrics present in them. Run against the round 0 ceiling file, the round 0
checker passed a Riviera-only four-view run, the same run with Riviera's
`sum_shadow_triangles` ceiling and the four-view `sum_draws` design cap
deleted from the file, and a result whose settings said scene mode, shadows
off and max_ticks (job-local probe on the round 0 tree, all three `pass:
true`).

Now a check judges one whole layout (`check_results(path, layout,
results)`) and fails when a course the layout freezes has no result, when a
result is for a course the layout does not freeze or for another layout,
when a course entry in the file lacks any of the eight required metrics
(`REQUIRED_METRICS`), when a result lacks one or could not measure it, or
when the file's design caps differ from TECHNICAL_DESIGN's (now constants
in the checker). The result reports how many courses passed; the registered
rows run `--courses=all` and their markers require `"courses":6`. A
Riviera-only four-view run against the real file now fails (exit 1, the
five other courses "frozen for this layout but not measured by the run",
Riviera itself within its ceilings). The new extended row
`race_world_budget_ceilings_check` builds one synthetic result per frozen
course at exactly the frozen ceilings with the frozen run settings (the
control, which passes) and changes one thing at a time: 105 cases over the
three layouts, 224 checks, every change fails with the expected violation
(missing or extra course, duplicate result, metric deleted from the file or
the result, unmeasured metric, design cap raised or deleted, no run block,
nine changed run settings, an unknown setting, a truncated lap, max_ticks
reported as a pass, a seat short of its lap, another renderer, panel size,
panel count or layout, and each metric one above its ceiling).

### Item 2: runs with measurement-changing options

Each layout in the ceiling file now carries the run settings it was frozen
with (`run`: mode, seats, car, ticks per frame, tick cap, warm-up, shadows
on and paired, shadow split override, requested and effective camera modes,
rear-view panels, autopilot stagger and rear-view timing, deadzone,
backend, cosmetic debris). The lab records the same block in every result
(`settings.run`). With `--ceilings`, the entry compares the planned run
with the frozen block before building anything and refuses a difference
with exit 1; this refusal needs no renderer, so the new extended row
`race_world_budget_refused_options` checks it headless with `--mode=scene
--shadows=off --shadow-splits=2 --tpf=2 --max-ticks=1500
--camera-modes=hood,...` (all seven settings named). After the run the
checker compares each result's full block, including the settings known
only after setup, in both directions, so an unknown new setting also fails.

### Item 3: transparency guard

StepFun's finding was that the guard misses `blend_mix` in
`src/course/course_look.gd`. That premise is wrong. The road and shoulder
shaders (`ROAD_SHADER_CODE` and `SHOULDER_SHADER_CODE`, lines 190-192 and
271-273) declare `render_mode blend_mix, depth_draw_opaque, cull_back,
diffuse_lambert, specular_schlick_ggx`, never read or write ALPHA and read
no screen or depth texture. The Godot 4.7 spatial shader reference
(docs.godotengine.org/en/4.7/tutorials/shaders/shader_reference/spatial_shader.html)
says of `blend_mix`: "Mix blend mode (alpha is transparency), default.",
and of ALPHA: "Alpha (range [0.0, 1.0]). If read from or written to, the
material will go to the transparent pipeline." The Compatibility renderer
decides the same way (`drivers/gles3/storage/material_storage.cpp` at
`4.7.2-stable`, `SceneShaderData::casts_shadows()`): `has_base_alpha =
(uses_alpha && !uses_alpha_clip) || has_read_screen_alpha` and `has_alpha =
has_base_alpha || uses_blend_alpha`, where `uses_blend_alpha` is set only
for `blend_add`, `blend_sub` and `blend_mul`. `blend_mix` sets none of
these, so both shaders are opaque.

The guard was a keyword test all the same, so it was replaced:
`RaceWorldBudgetInventory.material_pass()` applies those renderer rules to
shader code with comments stripped (ALPHA used without
ALPHA_SCISSOR_THRESHOLD or ALPHA_HASH_SCALE, `hint_screen_texture`,
`hint_depth_texture` or `hint_normal_roughness_texture`, non-mix blending,
premultiplied alpha counted as transparent, code it cannot see through
`#include` counted as transparent), applies BaseMaterial3D's equivalent
flags (alpha and depth-prepass transparency, non-mix blend, refraction,
proximity fade, pixel-alpha distance fade), follows next passes and
overlays, and counts the instance's own `transparency` and visibility-range
fade. Alpha-scissor and alpha-hash surfaces are counted separately
(`alpha_clip_surfaces`), and geometry without countable triangles
(particles, sprites, labels, CSG) as `unmeasured_geometry_instances`. The
inventory check first runs 16 controls with a known pass (the course-style
`blend_mix` shader, ALPHA written, ALPHA read, ALPHA only in comments,
ALPHA with a scissor threshold, `blend_add`, screen and depth texture
reads, StandardMaterial3D default, alpha, scissor, additive and
refraction, a transparent next pass, a next-pass chain longer than the 16
materials the classifier follows, which counts as transparent, an instance
with transparency 0.5).
Re-measured on `5dbf8ad`: 0 transparent, 0 alpha-clipped and 0 unmeasured
surfaces on all six courses, in the headless setup inventory and in the
windowed end-of-lap inventories. The overdraw conclusion stands.

### Item 4: content that appears during a race

The inventory now counts every GeometryInstance3D, visible or not, and
MultiMesh instances beyond `visible_instance_count`, and reports hidden
ones separately. Hidden at setup: Riviera 6 instances (2,848 triangles: the
aircraft crossing's airframe and propeller, 340 triangles, and four course
`LOD_1` sets), the other courses 3 or 4 `LOD_1` sets (2,100 to 2,572
triangles). Nodes added after setup would not be in a setup inventory, so
the windowed lab also records one at the end of every lap: on all six
courses and both four-view layouts it equals the headless setup inventory
(triangles, instances, draw units, hidden instances, transparent surfaces,
shadow-caster triangles), so no measured lap added geometry.

### Item 5: a regression confined to one layout

Round 0 merged the default and alternate-camera maxima into one four-view
ceiling and registered only the default-camera run, so the alternate
layout's own headroom went unchecked (Metro's summed main draws, 296, and
busiest-view draws with shadows, 211, came from the alternate cameras; the
registered default-camera run measured 276 and 209). The lab now has named
layouts (`--layout=four_view|four_view_alt|one_view`, see the lab README);
each is frozen from its own sweep with its own run block, and each has a
registered desktop row over all six courses
(`race_world_four_view_budget`, `race_world_four_view_alt_budget`,
`race_world_one_view_budget`).

### Item 6: main-pass triangles from the shadowless frame

`_sample()` now reads `triangles` (and so `sum_triangles` and
`max_view_triangles`) from the shadowless frame of a pair, as it already did
for draws and objects; the shadow frame's count is kept as
`triangles_with_shadows` and reported as `sum_triangles_with_shadows`. An
unpaired frame drawn with shadows now reports -1 for main triangles, as for
draws. In the round 1 after-sweeps the two readings have equal lap maxima on
every course with the default cameras and in one view; with the alternate
cameras they differ on Alpine (168,051 shadowless against 168,291 with
shadows), Canyon (164,640 against 164,894) and Emerald (143,790 against
143,792). The frozen triangle ceilings use the shadowless values.

### Item 7: every seat must complete its lap

A lap result now lists each seat's lap, status, progress and
`completed_lap`, and passes only when the lap ended because every seat drove
it (`finished_reason` `every_seat_lapped`, not `max_ticks`, the race's end
or an interruption), every seat has lap index 1 or more, and at most two
samples lack a shadowless partner (the frame at tick 0 and the last frame,
which every run has; more would mean frames were silently left out of the
main-pass maxima). Otherwise the result fails with the reasons, the entry
exits 1, and the ceiling check reports "no valid measurement". The checker
also re-checks `finished_reason` and every seat's completion itself. Every
round 1 sweep and check lap had exactly those two unpaired samples and every
seat completed its lap. Control: four views over all six courses with
`--max-ticks=1500`, against a job-local copy of the ceiling file whose
four-view run block says 1,500 ticks (so the option comparison passes),
exited 1; each course reported "no valid measurement (the lap ended by
max_ticks at tick 1500; seat 0 did not complete its lap (lap 0, ACTIVE,
813.0 m); ...". The same options against the real file are refused before
measuring ("run setting max_ticks=1500.0 changes what is measured").

Recheck finding (StepFun, round 2): `_lap_done()` looped over the race's
seat map, so an empty map ended the lap as `every_seat_lapped`, and
`_incomplete_reason()` then had no seat to object to; a map missing a seat
passed on the remaining ones, and a seat naming a participant the race does
not have crashed the lab with a script error. The ceiling checker already
rejected such reports, but the lab's own pass and exit status did not. Now
`_seat_set_error()` requires the seat map to hold exactly the layout's slots
(0 to 3, or 0 for one view), each naming a participant of the race. Setup
refuses a run without it, `_lap_done()` ends the lap as
`seat_set_mismatch` instead of `every_seat_lapped`, and
`_incomplete_reason()` reports the mismatch and the seat count (for example
"the race has seat slots [], the four_view layout needs [0, 1, 2, 3]").
Missing participants are reported instead of crashing. Control: the new
extended row `race_world_budget_lap_completion` builds a four-player
Riviera RaceWorld headless, binds a lab to it and sets lap indices
directly. The complete map with no seat lapped keeps the lap running, and
with every seat lapped it passes. An empty map, a map without seat 3, a
seat naming an unknown participant, and four seats under the one-view
layout must each fail with a seat reason (6 cases, 18 checks). On the lab
before this fix the control failed 8 of 18 checks (exit 1): the empty, short
and one-view maps passed as `every_seat_lapped` with no reason, and the
unknown participant raised a script error. After the fix it passes.

Recheck finding (StepFun, round 3), applied by the coordinator:
`_incomplete_reason()` returned success for a scene run before the seat
check, so a scene result relied on the setup check alone. The seat check
now runs before the scene return and fails a scene run the same way. The
control gained four scene cases (the complete map passes; the empty, short
and unknown-participant maps must fail with a seat reason): 10 cases and 22
checks. With the round 2 lab it failed 3 of 22 checks (exit 1), the three
failing-map scene cases; with the change it passes. The five headless
`race_world_budget` rows pass on `4c1fccf` with the change
(`ci.sh labs --tier extended --filter race_world_budget`). No registered
row measures in scene mode; `race_world_budget_refused_options` uses it
only to prove the refusal.

### Item 8: minor findings

- New test `tests/presentation/test_car_shadow_proxy.gd` (runs in
  `ci.sh test`, headless; the dummy renderer keeps surface and LOD data):
  for all twelve catalogued cars, body paint applied as RaceWorld does, the
  merged mesh's vertices equal the surfaces' vertices in order, normals
  within 1e-3 (Godot stores normals compressed; largest deviation 1.06e-4),
  full-detail indices equal the offset surface indices, and every merged
  LOD level has the source threshold and exactly the indices of each
  surface's last level at or below it (7 to 9 levels per car); the visual
  casts nothing, the proxy is a shadows-only identity child with one
  surface of the source cull mode, and a second car of the model shares the
  merged mesh; 16-bit and 32-bit index decoding is checked against Godot's
  own storage at 300, 65,536, 65,537 and 70,000 vertices (2-byte indices up
  to 65,536 vertices); a transparent surface, mixed cull modes, a material
  override, a ShaderMaterial surface, a non-ArrayMesh, an unindexed surface
  and a null visual are refused and leave the visual casting. 497 checks
  pass. It fails on broken merges: choosing a surface's level only below its
  own threshold (95 of 461 checks fail), not offsetting LOD indices (72 of
  497) and switching to 32-bit indices at 65,536 vertices (2 of 497), each
  exit 1.
- The static merged-mesh cache is documented in `CarShadowProxy`: process
  lifetime, never cleared, one mesh per source path and cull mode (133 to
  144 KB each, 1.6 MB for all twelve cars, as the test reports), freed at
  exit; a mesh reimported at the same path keeps the old merge until
  restart.
- Memory slope, "main-pass maxima identical" and the alternate shadowless
  captures are corrected in place above (sections "Change" and "Audio,
  memory and loading").


### Before and after the proxy on `5dbf8ad`

Lap maxima of the round 1 sweeps, without (m1) and with (m2) the car shadow
proxy:

| Course | Layout | Draws with shadows | Shadow draws | Shadow triangles | Main draws | Main triangles |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Riviera Run | four_view | 839 to 764 | 486 to 411 | 355,392 (same) | 353 (same) | 178,050 (same) |
| Alpine Switchback | four_view | 1,237 to 949 | 760 to 531 | 469,872 (same) | 489 (same) | 172,054 (same) |
| Emerald Rally | four_view | 657 to 624 | 373 to 347 | 298,378 (same) | 321 (same) | 148,178 (same) |
| Canyon Voltage | four_view | 614 to 571 | 346 to 291 | 310,234 (same) | 287 (same) | 170,210 (same) |
| Metro Sunset | four_view | 693 to 630 | 460 to 388 | 301,686 (same) | 276 (same) | 154,954 (same) |
| Stormpeak Finale | four_view | 818 to 764 | 515 to 447 | 369,844 (same) | 357 (same) | 184,210 (same) |
| Riviera Run | four_view_alt | 808 to 739 | 475 to 405 | 341,152 (same) | 349 (same) | 167,696 (same) |
| Alpine Switchback | four_view_alt | 1,053 to 920 | 611 to 511 | 406,688 (same) | 481 (same) | 168,051 (same) |
| Emerald Rally | four_view_alt | 649 to 622 | 372 to 341 | 291,956 (same) | 320 (same) | 143,790 (same) |
| Canyon Voltage | four_view_alt | 604 to 543 | 342 to 286 | 304,394 to 304,496 | 286 (same) | 164,640 (same) |
| Metro Sunset | four_view_alt | 671 to 627 | 455 to 377 | 300,958 to 300,618 | 296 (same) | 150,154 (same) |
| Stormpeak Finale | four_view_alt | 811 to 762 | 507 to 441 | 371,400 (same) | 348 (same) | 179,576 (same) |
| Riviera Run | one_view | 211 to 208 | 136 to 133 | 87,746 (same) | 90 (same) | 45,092 (same) |
| Alpine Switchback | one_view | 339 to 287 | 245 to 184 | 116,100 (same) | 116 (same) | 42,942 (same) |
| Emerald Rally | one_view | 190 to 187 | 124 to 121 | 74,514 (same) | 91 (same) | 35,828 (same) |
| Canyon Voltage | one_view | 159 to 156 | 96 to 93 | 77,338 to 78,008 | 71 (same) | 41,316 (same) |
| Metro Sunset | one_view | 223 to 199 | 155 to 143 | 88,794 (same) | 96 (same) | 37,510 (same) |
| Stormpeak Finale | one_view | 295 to 241 | 217 to 163 | 111,572 (same) | 86 to 87 | 44,812 (same) |

Main-pass draw and triangle maxima are unchanged on 17 of 18 course and
layout pairs; one-view Stormpeak main draws went from 86 to 87, within the
run-to-run variation. Shadow triangle maxima moved on three pairs by 102 to
670, also within it. Per paired tick, the proxy removes 11 to 300 shadow
draws per four-view frame with the default cameras (33.5 to 97.7 on average
per course). With the alternate cameras the per-tick change is -206 to +3,
and in one view -75 to +5; the positive values are inside the run-to-run
variation of up to 8 shadow draws. Camera poses match at 35,954 of 35,958
compared ticks; the other four differ by one rounding step of the record
(0.01 m or 0.1 degrees).

### Bases and copies

Measured and frozen on `5dbf8ad`: the before and after sweeps, the frozen
ceilings and the inventory. Main then moved to `4c1fccf` (d06afc0, the
GitHub release pipeline, and 4c1fccf, quarantined RaceWorld, practice and
audio labs back). Those commits change release tooling, a boot self-test
path, CI scripts, the lab registry and the version string, and no
rendering, RaceWorld, course or car file. The patch was rebased onto
`4c1fccf` (`tools/ci/labs.list` merged without conflict), the headless
inventory there equals the `5dbf8ad` one on every course, and the final
checks below ran on `4c1fccf` plus this patch.
