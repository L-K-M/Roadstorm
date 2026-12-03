# Independent scoped checkpoint review — J47 local exhibition

## Identity and route

- Reviewer route: Mistral Vibe CLI, single main agent (path `/root`), no
  subagents, no helper models, no GUI. `VIBE_ACTIVE_MODEL=mistral-large-4`
  was requested; the session notice (see `stderr.log` in this directory)
  reads "Model 'mistral-large-4' is not available — running 'Mistral Large
  4'", so the actual model that produced this review is **Mistral Large 4**
  served through the Vibe main thread.
- Reviewed commit: `6ad623ecb13397a8d2db2fdef53fa0b9fa755ade`
  ("Start split-screen exhibitions from the lobby"), parent / base
  `d400b25877c92a6e0072c012cfb1f4f369525fe2`. Commit tree:
  `872690b2a83ef70783a81f33f2eb0b23859e7332`.
- No other J47 review was read (`j47-live/`, `j47-local-presentation/` were
  not opened).

## Private exact snapshot (no shared edits, no Git mutations)

All work happened inside this directory. Git use was read-only
(`archive`, `show`, `rev-parse`, `status`); no branches, checkouts,
clones or worktrees were created. The shared checkout was not modified by
this review (its HEAD advanced from `d356c8c` to `0bb37a7` during the
session due to other agents' commits, not from any action here).

- `git -C <repo> archive --format=tar 6ad623ecb13397a8d2db2fdef53fa0b9fa755ade -o archive/roadstorm-6ad623e.tar`
- SHA-256 of `archive/roadstorm-6ad623e.tar`:
  `2807e6cd91005d545a7c97139e9d3df6d35e642577c11f9eb19c35027029d2fe`
- Integrity: `git -C <repo> archive 6ad623e... | sha256sum` reproduces the
  same `2807e6cd...` digest, so the tar is byte-identical to the commit's
  `git archive` output. Extracted to `snapshot/` as a plain tree (no
  `.git`); all tests below ran from that extraction.

## Commands executed and results

Engine: `/opt/homebrew/bin/godot` = `4.7.2.stable.official.ed1daf0bf`
(pinned build, verified with `godot --version | grep -Fx`).

1. Headless "stage 155" exhibition lab, run from `snapshot/` with isolated
   `HOME`/`TMPDIR`/`XDG_*` (script kept at `run_headless_155.sh`, logs in
   `run155/`):
   - `godot --headless --import` → `import_status=0`
   - `godot --headless --fixed-fps 60 --script res://tools/local_exhibition_lab/validate_local_exhibition.gd -- --capture-dir=run155`
     → `race_status=0`, result line
     `LOCAL_EXHIBITION_RESULT {"checks":155,"failures":[]}`
   - Error grep over both logs (`SCRIPT ERROR|^ERROR:|Parse Error|leaked
     at exit`): 0 matches.
   - This independently reproduces the coordinator's exact executable
     headless stage 155 on the exact snapshot: 155/155 checks, exit 0.
2. Focused presentation-host lab on the same private snapshot:
   - `snapshot/tools/local_race_presentation_lab/run_validation.sh --project snapshot --timeout 300 --log run_presentation_lab.log`
     → `status=0`, engine pinned `4.7.2.stable.official.ed1daf0bf`,
     `LOCAL_RACE_PRESENTATION_RESULT checks=374 failures=0 pass=true`,
     plus the injected-defect negative proof
     (`expect_failure=true injected_failures=2`, `INJECTED_CHECKS_FAILED=2`,
     `MAIN_CHECKS_FAILED=0`). Log: `run_presentation_lab.log`.

## Scope findings (file anchors are paths at 6ad623e)

- **Lobby start path.** `src/presentation/local_lobby.gd`:
  `_on_start_pressed` (builds and validates config, emits
  `local_race_requested`, then `_enter_local_race` loads the real
  `res://scenes/race.tscn`, sets `race.local_config`, and
  `change_scene_to_node`, with a `_race_pending` re-entry guard and an
  atomic failure path that restores the lobby). The old "Split-screen
  races are unavailable in this build" message is gone (grep: no matches).
- **Typed local seats.** `src/presentation/local_race_config.gd`
  `validate()`: exact key sets, slots unique in 0..3, one device per slot
  (`duplicate_device`), keyboard identity pinned to `keyboard/0/""`,
  gamepad `device_id` must match index, `host_slot` must name a joined slot,
  every player explicitly ready, and `stock_loaners == true` with
  `career_rewards == false` are hard refusals otherwise (lines ~45-46).
  `src/modes/event_config.gd` accepts `local_exhibition` only with
  `stock` configuration and a full 8-grid.
- **Shared simulation.** `src/presentation/race_world.gd`
  `_initialize_local_config` / `_human_entrants`: one `RaceSimulation`
  with 8 participants, local seats mapped via `_participant_for_slot`,
  Classic fills the rest. `advance_fixed_tick` feeds per-seat samples
  through `LocalControls.sample_tick`; `src/race/race_simulation.gd` now
  records `executed_command` per car (new at this commit), which the lab
  uses to prove each seat applies its own throttle. Lab checks confirm
  `simulation.cars.size() == 8` and distinct per-seat throttles.
- **Per-seat cameras/HUD.** `src/presentation/local_race_presentation.gd`
  + `four_view_rig.gd` + `viewport_layout.gd`: one SubViewport, CameraRig
  and SpeedHud per joined seat, all viewports share the single
  `RaceWorld.get_world_3d()` (never a new world); sparse slots keep their
  identities via sorted slot→panel mapping; 3-seat plan reserves the
  nonrendered spare quadrant for the standings `RaceMinimap`. Lab checks:
  one viewport per seat, independent camera instances, shared world_3d,
  per-seat HUD with `P<n>` identity and LAP status, spare map only at
  3 seats with 8 markers.
- **Focus / pause / reconnect.** `race_world.gd` `_notification`
  (focus out → lifecycle `focus_lost()` + pause + audio unfocus; focus in
  records `focus_gained()` only, never auto-resumes),
  `toggle_pause`/`_apply_local_pause`, `src/input/session_lifecycle.gd`
  `request_pause`/`request_resume` (resume refused while focus lost or any
  disconnect unresolved), `src/input/local_race_controls.gd`
  `device_disconnected`/`device_reconnected`/`focus_lost` (reconnect
  demands a fresh neutral frame via `_fresh_neutral_slots`;
  `start_attempt` re-arms neutrality on rematch), and
  `race_world.gd` `_begin_attempt` blocks a new attempt while
  `unresolved_disconnect_slots()` is non-empty. Lab checks: pause freezes
  `_ticks_advanced`, resume clears held drive input, result-screen device
  loss blocks rematch while results stay, reconnect resolves it and
  rematch starts attempt 2.
- **Audio listener wiring.** `race_world.gd` `_local_listeners()` builds
  one `ListenerRecord` per seat from that seat's own camera
  (`_local_camera(slot).get_camera()`); `_initialize_audio` uses
  `setup_multi(_local_listeners(), ...)` and `_update_audio_from_simulation`
  drives `update_multi`/`advance_multi` each tick. `src/audio/audio_director.gd`
  keeps the existing shared budget (16 car voices inside the global 32,
  16 reserved for other audio). Lab check: listener count equals seat
  count. Limit: `src/audio/audio_mix_player.gd` explicitly has no bus/pan
  and renders gain+pitch only (`stream.stereo = false`), so stereo pan is
  not connected — matches the stated open item.
- **No credits.** `local_race_config.gd` forces `career_rewards=false`;
  `src/presentation/game_flow.gd` derives `reward_eligible` from
  `mode_allows_rewards` (only QUICK_RACE/CAREER) and refuses a mismatched
  supplied value; lab asserts the finished exhibition result is
  `reward_eligible == false` and `FlowScene.profile_snapshot["credits"]`
  is unchanged after a full solo race + rematch.
- **Host rights.** Lobby: `_device_can_act` restricts course option,
  host transfer, start and back to the host slot; per-slot controls are
  gated by their own `lobby_action` meta; `transfer_host` refuses a
  non-host requester; `build_config` requires all joined slots ready.
  Race: `_handle_local_menu_input` accepts menu/pause/rematch only from the
  host device. No bypass found.
- **Isolation.** `src/input/input_router.gd` `accept_join` refuses
  unknown device, fingerprint mismatch, join during a live attempt
  (`LOBBY_ONLY`) and slot/device collisions; presentation host is
  presentation-only (never advances or writes the simulation); each seat's
  input is isolated per slot and unconfigured slots are dropped
  (`_finish_tick` sets `authorized=false` and a neutral command).

## Verdict

**Pass within the assigned scope.** The exact headless stage 155 was
independently reproduced on a private plain archive of `6ad623e`
(155/155, exit 0, clean logs), and the focused presentation-host lab
passed 374/374 with its negative proof detected. Code review found no
important issues in lobby start, typed seats, shared simulation, per-seat
cameras/HUD, focus/pause/reconnect, audio listener wiring or the
no-credits guarantee; host rights and seat/device isolation hold at the
reviewed commit.

## Limits (not verified here)

- The coordinator's stage 159 real-GL windowed run and the 4 layout
  screenshots were **not** re-run: this review was headless-only and GUI
  was out of scope. They remain coordinator-attested
  (`docs/evidence/j47-local-exhibition-20261203.md`); the headless lab
  skips PNG capture by design when `DisplayServer` is headless, so
  `run155/` contains no screenshots.
- Open as stated: physical controllers, profiling/graphics timing,
  Local Cup, and stereo pan/backend placement. Known minor: 3-player
  standings labels can crowd together at the grid (evidence doc).
- Broader CI (`tools/ci/ci.sh`), contract suites and export smoke were not
  run; this was a focused exact-snapshot review only.
