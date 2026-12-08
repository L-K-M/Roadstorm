# DeepSeek v4 pro review rounds, hosted lab timeouts (2026-12-08)

## Round 1

### Findings

- **Root cause is sound (no finding).** `AudioStreamPlayer::set_volume_db` (audio_stream_player.cpp:71) calls `set_playback_all_bus_volumes_linear` for every active playback with no changed-check; `set_playback_bus_volumes_linear` (audio_server.cpp:1345-1369) allocates a new bus-details record and `insert`s the old one into `bus_details_graveyard`. `_cleanup_lists` (audio_server.cpp:1626-1640) drains it over two frames (graveyard -> `_frame_old` -> delete). The quadratic claim is correct: `SafeList::erase` (safe_list.h:153-192) walks the whole list to locate the predecessor (or confirm head) per erase, so draining n records is O(n^2) across the two frames; the probe's "double the writes, quadruple both frames" is the expected signature. `AudioServer::update()` runs `_cleanup_lists` unconditionally once per iteration (main.cpp:5112, audio_server.cpp:1623), so it holds in headless/Dummy mode.

- **"fe74ced is why 80afa9f passed" is well supported.** The changed-check exists in the base (`_written_volume_db`/`_written_pitch` guards, audio_mix_player.gd:265-270). Write counts (a0fef05 210k vs 80afa9f 48k) and the fresh-container `a0fef05`/`55d2be6` timeouts vs `fe74ced` pass rule out order, accumulated state (post-timeout labs ran at sharded speed) and Jolt (labs use kinematic backend). Evidence honestly flags the hosted runner itself as unverified until the next run.

- **MINOR** tools/race_lab_common/race_frame_pacer.gd:76-77,86 - `_frame_updates` is not a pure tick counter: it increments per committed tick (race_world.gd:1555/1667) *and* per `_process` frame (race_world.gd:1642-1643) *and* per explicit `_update_presentation` call (`_hud_units_and_slip` calls it 5x). The measure over-counts, which only makes the `CHECK_LIMIT` guard more conservative; with 30-tick pacing the per-frame delta is ~31 against a 60 limit, so no spurious failure today (guard control fails correctly at 6378/6078/15132, not near 60).

- **MINOR** tools/race_world_lab/validate_race_world_lab.gd:585-589 - the `_configured_event_case` world is created but never `pacer.watch()`ed, so `_ticks_paced()` (line 106-112) samples a freed world (`_count` falls back to `_frame_start`) and only reports the running max from earlier loops. Harmless today (that world runs no race loop), but a latent gap if a loop is added there.

- **MINOR (scope)** tools/local_exhibition_lab/validate_local_exhibition.gd:124, course_practice_lab, career_race_lab, race_world_car_lab still run whole races unpaced inside one frame (local_exhibition wrote ~50k volumes). Evidence documents this as an explicit follow-up and these labs have large timeout margins, so it is a reasonable deferral, not a blocker.

### Root cause and evidence

The engine mechanism, the O(n^2) claim, the two-slow-frames timing, and the Linux-vs-macOS asymmetry (heap placement/TLB in a VM, inferred not instrumented) are all consistent with the cited engine source. Hosted failure logs match the evidence: race_world (labs-80) prints `[menu] main menu ready` once then nothing; controller_input (labs-81) prints only the banner; local_cup_rounds (labs-83) prints both `CUP_ROUND_START` lines.

### Pacer correctness

- The awaited frame cannot advance the race on its own: `_physics_process` is held off (after_tick sets it false, restores after), `_process`/`_update_presentation` only touches visuals/HUD and never the simulation, and deferred calls/input in these labs do not advance ticks. Result digests are confirmed identical (SHA-256 in evidence).
- The physics hold-off is genuinely needed and correct for controller_input, whose world keeps physics on: `Node` re-enables `_physics_process` at `_ready` when the method is overridden (node.cpp:275-276), and controller_input never re-disables it (only line 34, before add_child). race_world (line 50) and local_cup (line 61) re-disable after ready, so `physics` is false there and restore is a faithful no-op.
- Restore is correct: `is_instance_valid(world)` guards a freed world; `watch()` switching mid-await restores the captured (old) world's state, which is fine because these labs never re-watch inside a paced loop; already-off worlds restore to off.
- `_frame_updates` is monotonic (never reset on rematch - only declaration at race_world.gd:221), so `watch()` across rematch/scene changes counts correctly; `tree_exiting`->`_sample` (sampled while the world is still valid) captures a race followed by a scene change.

### Lab changes

- All long tick loops are paced: race_world `_countdown_and_parity`/`_finish_rematch`/`_forced_dnf_results`, controller_input `_runtime_checks`/`_finish_and_menu_checks`, local_cup round loop. Every `after_tick()` call site uses `await` (8 call sites verified); the fast path returns before any `await`, so `await` on the immediate null return does not suspend.
- AppQuit change is correct: `AppQuit.request` records the code and quits via `get_tree().quit(_exit_code)` (app_quit.gd:163-165), so the exit code is preserved (guard control exits 1). The `LOCAL_CUP_ROUNDS_RESULT` marker is printed before the deferred quit.
- No src/, scene, project, registry or workflow change; the new script ships its `.uid`. The game advances one tick per physics step (<= `max_physics_steps_per_frame`, default 8), so it never builds the backlog - the "game unaffected" argument holds.

### Verification performed / limits

Read: full diff, all three labs, pacer, AppQuit, RaceWorld tick/presentation path, engine sources (audio_stream_player.cpp, audio_server.cpp, safe_list.h, node.cpp, main.cpp), probe, hosted + macOS logs (final3 passing and guard-control failing). Spot-checked rather than exhaustively verified: arm64 container numbers and `ci.sh all` results were read from logs, not re-run.

VERDICT: PASS
