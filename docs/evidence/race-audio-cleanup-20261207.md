# Race audio per-tick cleanup and quitting without leaked audio

Base `debfeaa` for the final checks. RaceWorld no longer rebuilds the audio
targets or re-applies the mix on ticks where nothing changed, players get a
volume or pitch write only when the value changes, and every product quit path
(window close request, which is also how macOS delivers Cmd+Q, the menu's Quit
button and the export journey's quits) releases live audio before the engine
exits. On two courses the per-tick RaceWorld work outside the physics backend
fell from 0.90 to 0.94 ms to 0.51 to 0.53 ms (median p50), and the audio part
from 0.73 to 0.34 ms. Per-voice volume, pitch, pause and play state, the music
player and the director targets are identical before and after over full
scripted races on two courses and a two-seat race. Simulation traces are
unchanged. The listening review was not done.

The first round was built and measured on `a47e0ed`. `debfeaa` differs from it
only in CI workflows, the player package's `KNOWN_ISSUES.txt` and a comment in
the four-view budget lab, so the timing, apply, burst and base quit-lab runs
below were not repeated; the identity pairs, the quit lab on the fix and the
CI checks were rerun on `debfeaa`. Round-1 review changes: a refused apply
during pause, mute or focus changes is now retried (below), and the AppQuit
timeout is described as the drain-poll bound it is.

All runs: pinned Godot 4.7.2.stable.official.ed1daf0bf, macOS arm64, headless,
Dummy audio driver unless stated, each tree with its own `config/name`. The
host was shared and heavily loaded (1-minute load 7 to 111); load is given
with every measurement. Scratch paths below are under
`work/agents/race-audio/`.

## Changes

- `src/audio/audio_director.gd`: `set_paused()` and `set_muted()` return
  early when the flag is unchanged. Every other input of `_rebuild_targets()`
  already rebuilds the targets when it changes (`setup`, `update`,
  `update_multi`, `advance_multi`, `teardown`), so the skipped rebuild would
  have recomputed the same targets. The one stored value it also reset, the
  backend's live stream report, is now kept for an unchanged admission.
- `src/presentation/race_world.gd`, audio sync only: `_sync_audio_state()`
  applies the mix only when pause or mute changes, when the director holds a
  revision the mix has not applied (the multi-view tick updates the director
  without applying it), or when its last apply was refused. Pause and mute
  rebuild the director targets without a new revision, so a refused apply of
  a pause, mute or focus change is remembered in `_audio_apply_failed` and
  retried on every sync until an apply there succeeds (base re-applied on
  every sync). The music volume is written only when it changes. Nothing in
  the input, pause or reset code changed.
- `src/audio/audio_mix_player.gd`: `apply()` writes a player's `pitch_scale`
  and `volume_db` only when the value differs from the last one written (NaN
  until the first write; reset when players are created or torn down).
- `src/boot/app_quit.gd` (new, `AppQuit`): the one quit path. The boot scene
  installs it under the root and turns off `SceneTree.auto_accept_quit`, so a
  window close request reaches it. A request takes a weak reference to every
  live playback and frees every other root child (the current scene stops its
  players as on any scene change). Once those nodes are gone it starts and
  stops a silent sentinel playback, waits until every tracked playback and the
  sentinel's are released, and quits with the requested exit code. The audio
  thread removes stopped playbacks in one pass over its list, so the
  sentinel's release also covers playbacks stopped earlier that no player
  holds any more (the race's, one frame after leaving it). Frames keep running
  while it waits, with a 1 ms sleep per waiting frame. The 500 ms
  `DRAIN_TIMEOUT_MSEC` bounds the drain poll, not the whole quit: the deadline
  starts with the drain, but the player scan and the queued teardown of the
  freed scene run before `_process()` can first check it, so a slow teardown
  can run past 500 ms. If the driver never mixes, the first poll past the
  deadline prints a warning and quits anyway. Its `_exit_tree()` turns
  auto-accept back on, so the window can never become unclosable.
- `src/boot/boot.gd`, `main_menu.gd`, `native_journey.gd`: install, and the
  three `get_tree().quit()` calls in `src/` replaced by `AppQuit.request()`
  with the same exit codes.
- `tools/audio_quit_lab/` and the `audio_quit` row in `tools/ci/labs.list`
  (extended): the exit regression lab.
- `tests/audio/test_director_pause_mute_change.gd`: unchanged pause and mute
  keep the targets and the live stream report; changed ones still silence and
  restore. It fails on `a47e0ed` ("unchanged pause and mute keep the targets
  and the live stream report") and passes here.
- `tests/audio/test_race_audio_apply_retry.gd`: a pause whose apply is
  refused (a corrupted director slot index, which a target rebuild does not
  reset), then the slot repaired and one `_sync_audio_state()` with no tick in
  between, must pause every active voice player. It fails on the round-0
  version of this change ("the next sync applies the pending pause to every
  active voice") and passes here. It exits through `AppQuit`, so it does not
  load on `debfeaa` itself; base re-applied on every sync, so the missing
  retry existed only in the round-0 change.

## Other per-tick audio work reviewed (item 4)

Left as is, with the reason:

- `stream_paused` is still written for each voice on every apply and for the
  music player on every sync. The engine changes a playback's pause state
  itself on `NOTIFICATION_PAUSED`, `UNPAUSED`, `ENTER_TREE` and `EXIT_TREE`, so
  a cached value could go stale (for example if a later change pauses the
  scene tree). Cost: one playback-list search per playing voice.
- `AudioDirector.update()` and `AudioMixPlayer.apply()` run on every tick
  because their inputs (car positions, speeds, slip) change on every tick.
- `_committed_audio_mix()` allocates one listener and eight car records per
  tick (0.05 ms); `_sync_audio_state()` calls `flow.snapshot()` (a 14-key
  dictionary) per tick. Both are inside the measured 0.007 ms sync and
  0.053 ms record parts; GameFlow has no cheaper public state getter and is
  outside this change.
- Engine-family layers call `set_stream_volume` and `set_stream_pitch_scale`
  per live layer per apply; these are lookups inside the polyphonic playback,
  not AudioServer calls.
- No audio work runs per rendered frame: `RaceWorld._process()` does no audio
  and `AudioMixPlayer` has no `_process()`.

## Identity before and after

Job-local probe `probe/race_audio_probe.gd` (copied into each tree as
`tools/race_audio_probe/`, not part of the patch) drives the production
`RaceWorld.advance_fixed_tick()` one tick per frame and, at every step, records
for all 16 voice players `playing`, `stream_paused`, `volume_db`,
`pitch_scale` and a playback restart count; for all eight engine-family voices
the held and live layers, layer gains, layer `volume_db`, layer pitch and the
smoothed throttle; the music player's theme, `playing`, `stream_paused`,
`volume_db` and restarts; and the full director snapshot (32 targets with
gain, pitch, `volume_db`, admission and streams, plus live streams, limiter,
peak, paused and muted). Scripted events: pause at running tick 300 and resume
20 frames later, focus out at 600 and in at 660. The solo races use the lab
driver to the finish and 30 frames of results. Ticks are paced at 1/60 s of
wall time (`--pace=1`), as in the game.

| Scenario | Steps | Running ticks | Race trace SHA-256 (both trees) | Audio trace SHA-256 (both trees) |
| --- | ---: | ---: | --- | --- |
| Riviera Run, solo, to results | 6,342 | 6,112 | `66db11c5...c51fd` | `36830c17...63268` |
| Metro Sunset, solo, to results | 6,821 | 6,591 | `a3c382da...8bb53` | `d389f6e3...c4749` |
| Riviera Run, two local seats (budget autopilot, multi-listener path) | 3,181 | 2,981 | `49e1eede...65c06` | `ee7900f3...026a0` |

The trace files are byte-identical, so the maximum absolute difference of
every per-voice volume and pitch value is 0 (`probe/compare_audio.py`
reports IDENTICAL; logs `logs/paced-*.log`, traces `runs/paced-*.audio.jsonl`).
No engine-family layer start was refused in these runs. Round 1 reran all
three pairs on `debfeaa` (`basedeb/`, `debfeaa` plus the probe, against
`fixdeb/`, `debfeaa` with the round-1 change plus the probe; its files equal
the final patch except a comment in the new test): the same six
hashes, each pair byte-identical (`logs/r1-traces.log`,
`runs/r1-*.audio.jsonl`).

Sensitivity: a mutant of the fix that applies only on a revision change (no
pause or mute condition) diverges from base at the pause step and differs on
501 of the first 981 steps (`logs/paced-riv-mutant.log`).

Without pacing (`--fixed-fps 60`, ticks back to back) the audio thread mixes
only every few ticks, so a layered engine's `play_stream()` is sometimes
refused for want of a free polyphony slot, and those steps differ from run to
run: base against base differed in 19 of 6,342 steps, fix against fix in 82,
base against fix in 87 (`logs/trace-riv-lab-*.log`), always only in layer
state and the live stream count derived from it; director targets, every
voice player value and the music player were identical in all three pairs.
The old second apply per tick retried a refused layer start a few
microseconds later in the same tick, while the slot was almost certainly still
taken; it is now retried on the next tick, as the adapter documents.

On the paced traces the player volume value changed on 7.3 of 16 voices per
step on average; base wrote all 16 voices twice per tick plus the music
volume. Pitch never changed (layered engines keep player pitch at 1.0).

## Simulation traces

- `cosmetic_race_integration` under `ci.sh labs` (`--fixed-fps 60`): trace
  SHA-256 `7b75e0fd271edea40fef56aa5ff4e4c9caf679400069434b4aa354c9185f3392`,
  unchanged (`ci/ext-cosmetic/logs/labs-extended/labs-5-lab-cosmetic_race_integration.log`).
- Default kinematic races: the race trace hashes above are equal per pair, as
  are the scripted-command runs below (Riviera `e4cfe1c3...`, Metro
  `9b3e33c7...`, every run of both trees).

## Per-tick cost

The measurement mode runs the countdown through production ticks, then 1,500
running ticks through a step-by-step replica of `advance_fixed_tick()` (single
view, the Jolt budget lab's scripted human command, default kinematic backend)
that times each part, one tick per frame. The replica reproduced the
production race and audio trace hashes (`logs/val-riv-*.log`). Runs were
interleaved base, fix, fix, base per course and repeat, one engine process of
this job at a time. Values are medians over runs of each run's statistic, in ms; p99 is
the value at index ceil(0.99 n) - 1 of 1,500 ticks.

Repeats 1 and 2 (load 7 to 16, four runs per tree and course):

| Course | Tree | Whole tick p50 / p99 | Outside backend mean / p50 / p99 | Audio mean / p50 / p99 | Audio share of outside (p50) | Backend p50 / p99 |
| --- | --- | --- | --- | --- | ---: | --- |
| Riviera Run | base | 1.872 / 3.375 | 0.955 / 0.935 / 1.109 | 0.737 / 0.734 / 0.803 | 79% | 0.919 / 2.384 |
| Riviera Run | fix | 1.450 / 2.985 | 0.552 / 0.530 / 0.696 | 0.344 / 0.340 / 0.400 | 64% | 0.903 / 2.402 |
| Metro Sunset | base | 1.816 / 3.256 | 0.921 / 0.904 / 1.067 | 0.731 / 0.730 / 0.796 | 81% | 0.897 / 2.324 |
| Metro Sunset | fix | 1.405 / 2.784 | 0.524 / 0.506 / 0.657 | 0.338 / 0.337 / 0.390 | 67% | 0.884 / 2.250 |

Audio parts, median of run means (base / fix, both courses within 0.003 ms):
mix records 0.054 / 0.053, director update 0.172 / 0.171, apply 0.113 /
0.110, sync 0.396 / 0.007. The saving, 0.40 ms off the p50 outside the
backend on both courses, matches the Jolt budget evidence's estimate of
about 0.4 ms (0.29 ms for the two rebuilds, 0.11 ms for the second apply).
Repeats 3 and 4 ran at load 8 to 92: p50 values were
the same (outside backend 0.90 to 0.92 against 0.51 to 0.52 ms), while p99
rose to 20 to 38 ms in both trees from host stalls, so they do not compare p99.
Summaries: `probe/summarize_timing.py logs runs time- '-r[12]-'`; logs
`logs/time-*.log`, raw per-tick times `runs/time-*.timing.json`.

The volume and pitch write skip on its own (Riviera, 2,000 `apply()` calls on
unchanged targets, one per frame, six runs per tree at load 70 to 111): apply
p50 0.100 to 0.102 ms in base against 0.098 to 0.099 ms (16 volume and 16
pitch writes, about 0.1 µs each); the rest of the frame 0.103 to 0.105 against
0.102 to 0.103 ms (`logs/apply-*.log`). Small at one tick per frame. It
matters when many ticks run without a frame, as in labs that drive ticks
directly or a catch-up frame, because Godot settles volume writes in the next
frames at a cost that grows faster than their number
(`spectacles-riviera-20261206.md`). After 1,000 running ticks in one frame
(load 15 to 27, `logs/burst-*.log`), the next two frames took:

| Tree | Next two frames, ms |
| --- | --- |
| base | 1,845 + 1,721; 2,008 + 1,804 |
| fix without the write skip (old `audio_mix_player.gd`) | 468 + 427; 443 + 409 |
| fix | 134 + 116; 153 + 122; 156 + 119; 159 + 121 |

## Quitting with live audio

Root cause (`quarantine-raceworld-20261207.md`): a stopped playback is removed
from the AudioServer's list by the audio thread's next mix and freed by the
main thread's next `AudioServer.update()`; `AudioServer.finish()` does neither.
After the main loop ends nothing calls `update()` again, so every playback
still live or stopped-but-unmixed at the quit survives the scene teardown.
Whether the engine then prints the warning depends on whether its audio thread
mixes once more during shutdown (the destructor then frees what the thread
removed): with CoreAudio it usually does, with Dummy often not. Quit paths
found: `main_menu.gd` Quit, the window close request (auto-accepted before,
not intercepted by any node; macOS turns Cmd+Q into the same request), and
two quits in `native_journey.gd` (export journey, no audio). No other quit in
`src/`.

`audio_quit` lab (`tools/audio_quit_lab/README.md`): each case boots the game
in a child engine process (`--headless --fixed-fps 60`), opens the default
eight-car race, waits until 16 playbacks have been live for 300 ms of wall
time, tracks them with weak references and quits; the child's `_finalize()`,
after the tree is freed, counts the ones still alive.

| Tree | Driver | close-race | menu-quit | direct-quit control | stalled-driver | Lab |
| --- | --- | --- | --- | --- | --- | --- |
| `a47e0ed` + lab | Dummy | 16 of 16 alive, warning "28 leaked" | 0 of 16 alive | 16 alive, warning "28 leaked" | no handler: quit in 3 ms, 16 alive, warning "28 leaked" | FAIL, 3 of 45 checks |
| `a47e0ed` + lab | CoreAudio | 16 of 16 alive, no warning | 1 of 17 alive (menu theme) | 16 alive, no warning | no handler: quit in 3 ms, 16 alive | FAIL, 3 of 45 checks |
| fix | Dummy | 0 of 16 alive, no warning, quit 6 ms after the request | 0 of 16 alive, 75 ms | 16 alive, warning "28 leaked" | timeout warning, quit after 501 ms, exit 0 | PASS, 45 checks |
| fix | CoreAudio | 0 of 16 alive, no warning, 8 ms | 0 of 17 alive, 9 ms | 16 alive, no warning | timeout warning, quit after 501 ms, exit 0 | PASS, 45 checks |
| `debfeaa` + final fix | Dummy | 0 of 16 alive, no warning, 9 ms | 0 of 16 alive, 33 ms | 16 alive, warning "28 leaked" | timeout warning, quit after 500 ms, exit 0 | PASS, 45 checks |

Final runs: `logs/quitlab-final-baselab-*.log`,
`logs/quitlab-final2-verify-*.log` (round 0) and
`logs/r1b-quitlab-verify-Dummy.log` (round 1), child logs under
`quitlab/final*/` and `quitlab/r1b-verify-Dummy/`. Over
all runs of the fix, including the `ci.sh labs` run, the product quits came 6
to 104 ms after the request, and the control's warning appeared in some runs
only, as the mechanism predicts.

With `--verbose`, the base close-race leak is 16 `AudioStreamPlaybackWAV`, 8
`AudioStreamPlaybackPolyphonic` and 4 `AudioStreamWAV`, the same 28 as the
quarantine probe (`quitlab/verbose/base-close-race.log`). The lab fails on
`a47e0ed` with Dummy (close-race) and with CoreAudio (close-race and
menu-quit), and passes on the fix with both. Under Dummy the menu theme never
plays, so there menu-quit only covers the race's playbacks, which the scene
change had already released on base. The export journey keeps its exit codes:
usage error 2 and the licenses phase 0 on both trees
(`journey2/*.log`).

## Checks run

Final checks, round 1, on `verify/`: a fresh `git archive debfeaa` with
`fix.diff` applied and its own `config/name` (the code was the same as in
the final diff; only this document changed afterwards). Driver commands:
`run_ci.sh`, `run_r1_checks.sh`, `run_r1_traces.sh`.

- `bash verify/tools/ci/ci.sh --project verify --out ci/all --godot
  /opt/homebrew/bin/godot --source-sha debfeaa-audio --no-color --timeout 900
  all`: rc 0, PASS, 36 tests including both new ones, tooling self-test
  320/320 (`logs/ci-all.log`). One test,
  `tests/handling/test_stability_assist_isolation.gd`, printed the engine's
  "28 ObjectDB instances were leaked at exit" (surfaced, not fatal). That
  test frees its race and quits one frame later with its own `quit()`; run
  four times directly, it printed the warning in three runs on `debfeaa` and
  in three on the fix (`logs/r1-stab-*.log`), so it is the existing
  timing-dependent exit leak, not a change here.
- `labs --tier fast`: rc 0, PASS, 115 labs (`logs/ci-labs-fast.log`). Nine
  fast labs print the exit leak warning in this run (ten in round 0, with a
  different set): they end with their own `SceneTree.quit()` while audio
  plays, which is not a product path.
- `labs --tier extended --filter audio`: rc 0, PASS, `race_world_audio`,
  `audio_shutdown_stress`, `audio_quit` (`logs/ci-ext-audio.log`).
- `labs --tier extended --filter race_world`: rc 0, PASS, 13 labs, including
  `race_world`, `race_world_course_selection`, `race_world_car_selection`,
  `race_world_audio` and the budget rows (`logs/ci-ext-race_world.log`).
- `labs --tier extended --filter cosmetic_race_integration`: rc 0, PASS,
  trace hash above.
- Direct (`logs/r1-checks.log`): `test_director_pause_mute_change` rc 1 on
  `basedeb/` and rc 0 on `verify/`; `test_race_audio_apply_retry` rc 1 on
  `r0deb/` (`debfeaa` with the round-0 change and the new test) and rc 0 on
  `verify/`; the audio quit lab with Dummy on `verify/` rc 0, PASS, 45
  checks. The identity pairs above.
- Round 0, on `a47e0ed` with the round-0 change: the same CI steps passed
  (35 tests), plus the audio quit lab with CoreAudio, the base quit lab runs,
  the journey exit codes, timing, apply and burst runs (CI logs in
  `logs/r0/`, the others at the paths given above).

## Limits

- Listening review: not done. Dummy and headless CoreAudio runs show values
  and object lifetimes, not what anyone hears.
- On quit the window shows no scene while audio drains, 6 to 104 ms in these
  runs. The drain poll stops at 500 ms; the scene teardown before the first
  poll is not inside that bound. The stopped voices get the engine's short
  fade-out instead of being cut by process exit.
- The per-tick timing, apply and burst figures are from `a47e0ed` trees and
  the round-0 change; the round-1 retry adds one boolean test per sync and was
  not re-timed.
- The window close request was simulated in-process (the notification, then
  the root window's `close_requested`, which is what `Window` does for the
  event); no real window manager click or Cmd+Q was made. Windows, Linux and
  Steam Deck audio drivers were not run. Ctrl+C in a terminal (SIGINT) still
  ends the engine directly, and a scene started directly instead of through
  the boot scene keeps the engine's auto-accepted close.
- Labs, tools and tests that quit their own SceneTree with audio playing can
  still print the warning; they are not product paths and were not changed.
- Timing used the default kinematic backend and one view; the Jolt budget
  figures were with Jolt. The host was shared, so the comparisons rest on
  interleaved runs; p99 is meaningful only for the quiet batch.
- The race-input worker's concurrent changes to `race_world.gd` were not
  merged here; this patch touches only `_sync_audio_state()`,
  `_initialize_audio()`, `_teardown_audio()` and two new fields.

## Coordinator verification and review

The coordinator applied this diff (sha256 `dfcd6bae...`) to a fresh
`git archive debfeaa`, with a round-0 comparison tree (`debfeaa` plus the
round-0 diff plus the new retry test), and ran, with private `TMPDIR` and
XDG paths: the retry test (fails on the round-0 tree, passes on the fix),
the pause and mute test (passes on the fix), `ci.sh all`, `labs --tier
fast`, and the extended rows matching `audio` (3), `race_world` (13) and
`cosmetic_race_integration` (1), all PASS (`work/agents/ra-verify2/`). It
was then integrated over `55d2be6`, which differs from `debfeaa` only in
the Jolt budget change (no file in common except `tools/ci/labs.list`).

Review round 1 claimed a real window close could bypass `AppQuit`, because
it listens for `NOTIFICATION_WM_CLOSE_REQUEST` on a child of the root
window rather than connecting `close_requested`. That was refuted from the
engine source: in Godot 4.7.2 `scene/main/window.cpp`, the root window's
`WINDOW_EVENT_CLOSE_REQUEST` handler propagates
`NOTIFICATION_WM_CLOSE_REQUEST` to its non-`Window` descendants before it
emits `close_requested`, and macOS Cmd+Q reaches the same window event
through `applicationShouldTerminate`. Round 2 left two minor findings
open: `_audio_error` keeps the last refusal text after a later apply
succeeds (already so before this change), and one redundant apply can
follow a refused sync.
