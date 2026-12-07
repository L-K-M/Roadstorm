# StepFun review rounds, race audio cleanup and quit path (2026-12-07)

## Round 1

- important: `src/presentation/race_world.gd:1006` derives retry state only from director flags and revision. After a pause/mute/focus change, the flags are updated before `apply()`; if that apply is refused, the next sync sees matching flags and unchanged revision, so `stale` is false and the refused state is never retried until an unrelated revision or flag change. This regresses the previous every-tick retry and contradicts the comment at `:1002`. A repairable invalid target, a supported backend-refusal case in `tools/audio_mix_playback_lab/validate_audio_mix_playback.gd:289`, can leave race audio audible while paused or unfocused. Track pending audio-state failure independently and add a pause/focus refusal-and-repair regression.
- minor: `src/boot/app_quit.gd:99` and `src/boot/app_quit.gd:120` make the 500 ms limit cooperative, not a hard quit bound. The scan and queued scene teardown run before `_process` can check the deadline, and a blocking `_exit_tree()` can exceed it. No current product teardown was identified as blocking, but the evidence should describe this as a drain-poll bound rather than an absolute wall-clock cap.
- minor: `docs/evidence/race-audio-cleanup-20261207.md:3` names base `a47e0ed`, while the reviewed/applied baseline is `debfeaa`. The changed files are identical between those commits, so the evidence remains applicable, but the provenance should name the actual review base.

Verified statically across all 17 changed files, the unpatched base, production quit/audio call sites, and the cited logs. Local read-only Python checks confirmed the three paced audio trace pairs are byte-identical and the timing summaries match the document. The director test log fails on base and passes on the fix; the quit lab logs match the reported 45-check results. No Godot, build, network, or agent execution was used.

No new profile-write or teardown data-loss path was found. The window-close bypass of the menu's pending-result confirmation is pre-existing and explicitly documented at `src/boot/main_menu.gd:1254`, not introduced here.

VERDICT: CHANGES REQUIRED: pause/mute-only apply refusals are not retried

## Round 2

- minor: `src/presentation/race_world.gd:986` does not clear `_audio_apply_failed` when the single-view tick's own `apply()` succeeds. After a prior sync refusal, the following sync therefore performs one redundant apply before clearing the flag. This is bounded to one extra apply and does not recur in healthy play.
- minor: `src/presentation/race_world.gd:1017` clears `_audio_apply_failed` on a successful retry but leaves `_audio_error` unchanged; `ownership_report()` at `src/presentation/race_world.gd:3476` consequently keeps reporting the old "invalid voice slot" refusal after recovery. The same stale diagnostic exists after a successful `update_audio_mix()` at `:986`. Pre-existing error-reporting behavior, not an audio-state correctness failure.

Verified:
- The retry itself is sound: only a successful sync apply or teardown clears the flag; pause/mute/focus refusals retry on every sync; single-view tick failures are also caught by the revision mismatch; multi-view still applies once per tick. No path clears the flag without applying the current accepted targets.
- `tests/audio/test_race_audio_apply_retry.gd:49` corrupts an inactive slot, exercises the real pre-mutation validator refusal, repairs it, verifies every active player plus music pause, then resumes and tears down through `AppQuit`. Static control flow and `logs/r1-test-retry-r0deb.log` / `logs/r1-test-retry-verify.log` confirm the intended one-check r0 failure and 9/9 source pass.
- Round-1 fixes are accurate: AppQuit now documents a drain-poll bound, evidence identifies `debfeaa` final checks and round-0 figures, and the refuted window-close item is not re-raised.
- Evidence matches logs: reviewed source hashes match the checked `verify/` files; CI logs show 36 tests, 115 fast labs, 3 audio labs, 13 race-world labs, byte-identical r1 traces, and 45/45 Dummy quit checks. No Godot, build, network, or agent execution was used.

VERDICT: PASS
