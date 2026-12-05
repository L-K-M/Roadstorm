# Independent recheck: portable audio shutdown v3

Verdict: **Pass for the bounded component-level observation, not for production shutdown.** V3 materially addresses the prior reviews while keeping the important evidence limits.

## Prior findings resolved

- Instance IDs are replaced by `WeakRef` objects for both streams and playbacks (`source/tools/audio_shutdown_portable_v3.gd:37-44,54-57,64-71`). This closes the identity/reuse weakness and the previously untracked playback-handle gap.
- Playback starts before teardown and `has_stream_playback()` is required after 120 ms (`audio_shutdown_portable_v3.gd:47-55`). Because the configured loop is 100 ms (`audio_shutdown_portable_v3.gd:31`; `source/src/audio/vehicle_feedback_player.gd:328-337`), this improves the old 30 ms pre-loop test into a nominal post-loop-end active-playback check.
- Positive runs now reject engine errors and all canonical `WARNING:` lines (`coordinator_portable_v3.py:12-14`). Both recorded positives have zero warnings and clean raw logs.
- The Dummy negative controls now separately retain a node, a stream, and a playback (`coordinator_portable_v3.py:7,17-19`). The stream and playback controls fail with baseline node counts, so they test resource accounting rather than only node retention.

## Remaining findings

1. **The coordinator's pass-value gate is not strict** (`coordinator_portable_v3.py:16`). `d.get('pass') == bool(flag)` rejects matching values but accepts a missing/null `pass` and some non-boolean equivalents. Require exact `True` for positives and exact `False` for negatives. The recorded summaries contain real booleans, so current evidence is unaffected.
2. **Loop timing is nominal, not measured** (`audio_shutdown_portable_v3.gd:49-55`). The 120 ms wait exceeds the 100 ms loop and confirms an active sound afterward, but no playback position or wrap count is asserted. `create_timer()` is frame-delta based, so the 500 ms drain is not a wall-clock release deadline; only the coordinator's 60-second subprocess timeout is wall-clock bounded.
3. **Negative controls prove gross retention detection, not delayed server-handle release** (`audio_shutdown_portable_v3.gd:45-57`; `coordinator_portable_v3.py:17-19`). The playback control necessarily also retains its stream, and all controls run on Dummy. They do not demonstrate detection of a subtler post-stop AudioServer handle leak or a CoreAudio-only lifetime defect.
4. **Diagnostic filtering is prefix-limited** (`coordinator_portable_v3.py:12-14`). It rejects line-start `ERROR:`, `SCRIPT ERROR`, and `WARNING:`, but not other diagnostics such as orphan/StringName reports; negative runs also allow warnings without an exact expected count. The positive raw logs contain no such diagnostics, so this is hardening rather than a recorded failure.
5. **Evidence and documentation boundaries remain.** `portable-v3-results.log` records exit codes and the script SHA-256, which matches the inspected script; raw logs pin Godot 4.7.2 and show CoreAudio at 48 kHz. It still lacks a final coordinator-success sentinel, command/timeout record, coordinator hash, and production-source hash or revision. `README.md:10-11` still names the absent old script, and `EVIDENCE_DRAFT.md:9-16` still describes ID-based portable evidence without v3 weak references, playback tracking, or the added controls. Coverage remains one positive run per driver on macOS, muted component-level playback only, with no race-path, immediate-exit, audible-output, other-platform, or long-duration claim.
