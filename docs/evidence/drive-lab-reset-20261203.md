# Practice reset-to-authored-start evidence

Date: 2026-12-03. Worker: StepFun 5 Preview DriveLab reset implementation.
Uncommitted shared-checkout work. No Git mutation was performed; concurrent
unowned changes were preserved.

## Implementation

- `DriveLab.reset_to_authored_start()` captures the authored spawn once, then
  restores `CarState`, canonical gearbox/mirror, body transform, drift and surge
  episode, wall-event scope/policy, per-attempt counters/logs and replay/pose
  block. It preserves the existing body, motor/adapter call path, camera, HUD,
  feedback component, handling-lab world, tuning and selected camera mode.
- Reset is explicit. Failure/halt flags are not cleared by sampling, focus
  loss, pause, state-only restore or configuration. Only the public reset call
  reconciles and clears them. It emits `reset_committed(reset_count)` after
  reconciliation. `reset_count` is lifetime observable; current-attempt counters
  restart. Wall scope generation advances so old IDs cannot be regenerated.
- Keyboard R uses the existing `ResetHoldGate` in KEYBOARD mode only. It fires
  at 60 fixed ticks (one second), never repeats while held, and rearms after
  release. Release, focus loss and pause clear held input and gate progress.
  The firing tick returns a neutral command so pre-reset throttle/brake cannot
  leak into the new pose. Scripted mode does not sample GUI reset input.
- Pause adds Reset Car. It calls the same public reset and resumes the same
  GameFlow attempt. Pause disables automatic ticks and restores the prior
  auto-tick setting on resume. Restart remains Abandon plus a new attempt.
- Tutorial step 6 displays the current OS keycode string for R, advances only
  on a committed reset signal, and retains Skip and Replay. The unavailable
  reset limitation was removed.
- The DriveLab isolated runner now stages `assets/fonts`, which the real HUD
  scene requires. The practice lab drains audio for 2.5 real seconds because
  `--fixed-fps` scene timers can outrun the wall-clock audio mix thread.

## Focused regressions

Added `reset_to_authored_start` to `tools/drive_lab/drive_lab_driver.gd`:
29 checks covering exact one-second timing, no held repeat, early release,
focus/pause cancellation, scripted-input isolation, captured destination after
a spawn marker changes, explicit failure recovery, stale replay-block clearing,
body/state/gearbox/drift/surge reconciliation, telemetry and wall scope restart,
same body/camera/world identity, and atomic refusal before a car is built.

Added UI-flow checks for the current R prompt, no tutorial advancement without
a reset, measured advancement, Replay/Skip behavior, explicit failure recovery,
pause reset/resume, same attempt/no rewards, preserved body/camera identity and
attempt telemetry restart. Existing restart tests still require a new attempt
and reject the old attempt's result.

## Commands and final results

Run from the checkout root with the pinned Godot 4.7.2 official `ed1daf0bf`.

```sh
tools/drive_lab/run_validation.sh --log /tmp/roadstorm-drive-reset.log
```

PASS. 20 cases, 10,977 checks, 0 failures. Focused reset case: 29 checks, 0
failures. Bad-config fixture: 99 checks, 0 failures. Deliberate failure probe:
nonzero exit with one intentional failure, as required. No script errors.

```sh
tools/ui_flow_lab/run.sh --log /tmp/roadstorm-ui-reset.log
```

PASS. Positive run: 96 checks, 0 failures. Deliberate failure run: 26 checks,
exactly 1 intentional failure and nonzero exit. No script errors or ObjectDB
leak warnings. The expected explicit not-ready warning remains.

```sh
tools/practice_flow_lab/run_practice_flow_lab.sh \
  --log /tmp/roadstorm-practice-reset.log
```

PASS. CoreAudio positive run: 47 checks, 0 failures, two Practice cycles.
Deliberate failure proof: 1 intentional failure and nonzero exit. Root-HUD
mutation control also failed as expected. Final run had no ObjectDB leak
warnings. Earlier fixed-fps runs intermittently retained four audio objects at
shutdown; verbose inspection identified two `AudioStreamWAV` and two
`AudioStreamPlaybackWAV` instances. The bounded real-time drain above removed
that race without weakening the runner's leak check.

```sh
git diff --check -- src/laboratory/drive_lab.gd src/boot/game.gd \
  src/presentation/tutorial_prompts.gd tools/drive_lab tools/ui_flow_lab \
  tools/practice_flow_lab
```

PASS, no output.

## Limitations

These are headless structural, numerical and UI-flow checks. The wall lab uses
real adapter sweeps, but no new Jolt contact or full-handling acceptance is
claimed. No rendered GUI, visual readability, audible quality, physical
keyboard, remapping UI, gamepad, full handling, full course, M1 or M5 acceptance
is claimed. UI completion still injects the existing course-limit halt. No Git
operations were performed.
