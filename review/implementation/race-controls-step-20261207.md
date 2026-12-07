# StepFun review rounds, race controls and manual reset (2026-12-07)

## Round 1

- important: `src/race/race_jolt_backend.gd:761` handles manual reset only after Jolt motion and route progress have committed at `:714-733`. `_recover()` therefore targets the post-tick distance, so a reset can move the car and its rank one tick ahead, contrary to `docs/GAME_DESIGN.md:51` and kinematic behavior. The worker's own probe confirms `behind=false` (`logs/jolt-reset-probe.log:4`).
- important: `src/presentation/race_world.gd:3141` resumes a local race directly from the host's Escape/Start event, but the physical button remains held. The next running sample can present a fresh pause edge to `src/input/input_router.gd:495` and immediately re-pause. This occurs when the host did not open the pause (for example, a guest paused, or focus was lost); tests miss it by releasing each tap before the next tick.
- important: solo key handling at `src/presentation/race_world.gd:2940` does not reject `InputEventKey.echo`. Holding Escape can toggle pause repeatedly, and holding R into results can generate repeat rematch events, contradicting the fresh-press guarantee and `tools/release_package/player/CONTROLS.txt:63-65`. The local keyboard path correctly guards echoes at `:3138`.
- minor: `src/input/local_race_controls.gd:368` times local reset holds during countdown, while `src/presentation/race_world.gd:1476` discards a reset fired before RUNNING. Holding Y through GO consumes the one-shot gate and requires release/repress; solo instead starts timing at GO.
- minor: Practice's Reset Car action at `src/presentation/race_world.gd:2603` calls `request_manual_reset()` even during countdown, which `src/race/race_simulation.gd:431` refuses. The advertised pause-menu reset then does nothing and leaves Practice paused before GO.
- minor: `tools/release_package/player/CONTROLS.txt:65` says Career rounds cannot be raced again, but `src/presentation/race_world.gd:2818-2821` offers Retry Round for an incomplete Career result; only a completed round is blocked.

Checked: the three new tests fail on the base logs (29/11/13 failed checks) and pass after; changed labs retain their prior restart, confirmation, pause and mapping assertions. All five no-reset trace-chain values match between base and source. Kinematic reset keeps lap/gate progress, rejects AI/non-running requests, coalesces duplicate requests, and disables replay capture after an applied reset. Lobby polling now ticks once and expired join requests do not accumulate; no lost or duplicated cup/guest event was found.

VERDICT: CHANGES REQUIRED: Jolt resets can advance progress, local host resume can immediately re-pause, and solo key repeats violate fresh-press controls.

## Round 2

- minor: `docs/evidence/race-controls-20261207.md:203-204` says every listed check exited 0, but the base and round-1 negative-control test runs recorded failures and therefore exited nonzero. State that those expected failures are the exception.

No code findings. The Jolt manual-reset branch suppresses the reset tick's motion before route commitment and applies rule recovery without gate credit (`src/race/race_jolt_backend.gd:433,773-781`); the request is human-only, coalesced, and cleared after commitment (`src/race/race_simulation.gd:425-445`). Kinematic recovery retains its pre-tick progress and empty gate list.

Countdown hold cancellation starts local timing at GO (`src/input/local_race_controls.gd:339-341`, `src/presentation/race_world.gd:1478-1481`). Practice rebuilds its buttons at GO and guards the immediate reset (`race_world.gd:1513-1516,2618-2626,2839-2844`). The confirm label follows its origin, and Time Attack reset invalidation submits a reset DNF before rematching (`race_world.gd:1534-1540,3290-3304`). No reset path selects an AI participant.

The held-resume regression checks exercise guest pause, focus loss and pad-host suppression; the logged neutral-substitution mutant fails all three. Base/round-1 failures match the stated reasons, and source logs pass. The five no-reset trace chains and cosmetic trace are identical between base and source. Existing lab edits retain their intended assertions.

`CONTROLS.txt` and `KNOWN_ISSUES.txt` match the implemented bindings and reset behavior. Review was static plus supplied logs only; no Godot run or rendered UI verification was performed.

VERDICT: PASS
