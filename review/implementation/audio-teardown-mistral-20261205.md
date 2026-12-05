# Independent review: portable v3 audio shutdown diagnostic

Read-only review of `work/agents/resume-audio-shutdown/source/tools/audio_shutdown_portable_v3.gd`,
`work/agents/resume-audio-shutdown/coordinator_portable_v3.py`, and
`portable-v3-results.log`, compared against the two prior reviews of the v1
portable artifacts (`resume-audio-stress-review-step/REVIEW.md` and
`resume-audio-stress-review-mistral/REVIEW.md`). Raw per-run logs
(`v3-{dummy,coreaudio,node_negative,stream_negative,playback_negative}.log`),
the v2 predecessors, `vehicle_feedback_player.gd`, `COORDINATOR_FINDINGS.md`,
`EVIDENCE_DRAFT.md`, and `README.md` were inspected for context.

No scripts were executed and HOME was neither set nor overridden. The recorded
`script_sha256 f45b1780...d48ff6` in `portable-v3-results.log` matches an
independent `sha256sum` of the on-disk v3 script. The coordinator copies
`os.environ` and overrides only `TMPDIR`/`XDG_*`, redirecting them into
`coordinator-env/`; `coordinator_portable_v3.py` contains no HOME assignment,
so it complies with the no-HOME-change constraint.

Verdict: **v3 closes the concrete gaps both prior reviews raised, every
coordinator gate is satisfied by the recorded logs, and the conclusions are
appropriately bounded. It remains component-level evidence for
`VehicleFeedbackPlayer` teardown, not a general clean-shutdown proof.**

## v3 versus the findings in the two prior reviews

| Prior finding (v1) | v3 status |
|---|---|
| step: instance-ID tracking can false-positive on recycled IDs (`is_instance_id_valid`) | Fixed. v3 tracks `Array[WeakRef]` for streams and playbacks (`.gd:6-7,37-38,54-55`); liveness is measured on the objects, not IDs. |
| mistral: `AudioStreamPlaybackWAV` handles never tracked; a playback-only leak would pass | Fixed. `playback_refs` are captured while playback is active (`.gd:54-55`) and `pass` requires `live_playbacks == 0` (`.gd:74`). |
| step + mistral: harness never fails a positive run on warnings | Fixed for positive runs. `coordinator_portable_v3.py:14` rejects any positive run with a `^WARNING:` line; both positive logs show zero warnings. |
| step: negative control only proves gross node retention | Strengthened. Three controls: `--retain-first` (node), `--retain-stream` (stream only), `--retain-playback` (playback only), each with a coordinator assertion on the exact leak signature (`:17-19`). |
| step: exit status/command not recorded in results log | Improved. `portable-v3-results.log` records exit code, summary count, warning count, parsed JSON, and script hash per run. The full command line is still not logged. |
| step + mistral: README commands point at nonexistent `res://tools/audio_shutdown_lab/stress.gd` | Still stale. `README.md` documents only the v1 path and `--retain-first`; v3 lives at `tools/audio_shutdown_portable_v3.gd` with three controls. |
| mistral: class under test not on the race path; immediate-exit leak open | Still true. `VehicleFeedbackPlayer` is consumed only by `src/laboratory/drive_lab.gd`; `AudioMixPlayer`/`AudioDirector` in `src/audio/` are untested, and `EVIDENCE_DRAFT.md` keeps the immediate-exit warning open. |

## Weak reference lifetimes

- `stream_refs`/`playback_refs` hold `WeakRef`s, which do not keep referents
  alive, so `live_streams`/`live_playbacks` measure actual object release.
  This is strictly stronger than v1's ID-validity check.
- The strong retention arrays (`retained_streams`, `retained_playbacks`,
  `.gd:8-9`) are members of the `SceneTree` script, so they live through the
  final measurement; they stay empty in positive runs. The asymmetry is
  correct: weak refs for detection, strong refs only inside controls.
- The streams are `LOOP_FORWARD` (`vehicle_feedback_player.gd` sets
  `loop_mode = LOOP_FORWARD`), so playback cannot end naturally during the
  0.12 s wait; the `has_stream_playback()` check (`.gd:50`) confirms teardown
  happens while both voices are active, and the playback weak refs are
  captured at that moment. `teardown()` runs `_clear_playback()`, which stops
  the players, detaches streams, frees the players, and nulls the refs; the
  positive runs' `live_streams == 0` and `live_playbacks == 0` confirm the
  audio server releases its handles after the drain.
- Bound: liveness is evaluated once, after the last cycle's
  `process_frame` + 0.05 s + 0.5 s drain. That proves release within the
  bounded frame-paced drain, not per-cycle immediacy; `create_timer` is not a
  monotonic deadline. The docs state the bound honestly.

## Controls

- The three flags are mutually exclusive; combining them prints
  `AUDIO_STRESS_FAIL incompatible negative controls` and exits 2 (`.gd:19-22`).
  That path exists but no run exercises it; the coordinator would treat exit 2
  as an invalid run (fail-closed), not as a validated guard.
- `node_negative` (`--retain-first`): cycle 0 stays in the tree; log shows
  `nodes` 4 vs baseline 1, `live_streams` 2, `live_playbacks` 2, `pass=false`,
  exit 1, plus the expected 4-instance ObjectDB `WARNING:` in the raw log.
  Coordinator asserts `live_streams >= 2 and nodes > baseline_nodes`. Triggered.
- `stream_negative` (`--retain-stream`): only the engine WAV is strong-retained
  after teardown+free; log shows `live_streams` 1, `nodes == baseline`,
  `pass=false`, exit 1. The assertion `live_streams >= 1 and nodes ==
  baseline_nodes` proves node cleanup was correct and isolates the stream
  leak. Triggered.
- `playback_negative` (`--retain-playback`): only the engine playback is
  retained; log shows `live_playbacks` 1 (and `live_streams` 1, since a live
  playback keeps its stream), `nodes == baseline`, `pass=false`, exit 1.
  Assertion `live_playbacks >= 1 and nodes == baseline_nodes`. Triggered.
- All controls run on the Dummy driver only; there is no CoreAudio negative,
  and each configuration has n=1.

## Positive error and warning gates

- Error gate, all runs: any `^SCRIPT ERROR` or `^ERROR:` line fails the run
  (`coordinator_portable_v3.py:14`). Fail-closed, and none of the five logs
  contain one.
- Warning gate, positive runs: `warning_count` (`^WARNING:` lines) must be
  zero (`:14`); recorded as 0 for dummy and coreaudio. Negative runs are not
  warning-gated; `node_negative`'s single WARNING is the expected exit-leak
  report. Acceptable design, since controls are expected to fail via exit 1
  and `pass=false` anyway.
- Exit code gate: 0 for positives, 1 for controls (`:14`); exactly one
  `AUDIO_STRESS_RESULT` line; the `AUDIO_STRESS_DRIVER <driver>` marker must
  match the requested driver; `pass` must equal the inverse of the control
  flag (`:16`). All satisfied in `portable-v3-results.log`.
- Each invocation is bounded by `timeout=60`; a timeout raises uncaught
  (traceback, nonzero coordinator exit), so it fails closed, though without a
  clean message.
- `script_sha256` is printed for provenance but not compared against a pinned
  expected value, so it is not a gate against script drift between runs.

## Boundedness of conclusions

The v3 script header calls itself a "bounded teardown check" and marks the
controls as must-fail. `portable-v3-results.log` contains raw numbers only.
`COORDINATOR_FINDINGS.md` and `EVIDENCE_DRAFT.md` explicitly bound the claims:
50 cycles per run, pinned Godot 4.7.2 on this macOS host, Dummy and muted
CoreAudio drivers, no audible-mix claim, no other-platform or multi-hour
claim, the immediate-exit warning remaining open, and no production code
changed. Nothing in the v3 artifacts claims general clean shutdown; the bounds
match what the logs can support.

## Remaining gaps

1. README still documents the v1 script path and only `--retain-first`.
2. Negative controls are Dummy-only and n=1; positives are n=1 per driver.
3. Liveness is checked once at the end, not per cycle (low risk given the
   per-cycle 0.55 s drain, but the claim is steady-state, not per-cycle).
4. `script_sha256` is recorded but not pinned; the quit(2) incompatible-controls
   path is unexercised; the full command line is not logged.
5. Setup uses the minimum 8000 Hz / 0.1 s configuration, not the class
   defaults (44100 Hz / 0.5 s).
6. The race-path audio classes (`AudioMixPlayer`, `AudioDirector`) and the
   immediate-quit leak remain outside this evidence, as the findings docs
   state.

Recommended use: keep as a bounded regression smoke test for
`VehicleFeedbackPlayer` teardown; update the README to the v3 path and
controls; consider pinning the script hash and adding a CoreAudio negative
control. Do not promote it to a clean-shutdown or release-readiness claim.
