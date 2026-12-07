# StepFun review rounds, quarantine-raceworld (2026-12-07)

## Round 1


Read-only review of `work/agents/quarantine-raceworld/fix.diff` against the verified source tree. No builds, exports, Godot execution, network access, or agent delegation.

## 1. Allowance implementation and runner proof

- No important finding. Literal matching is exact, patterns must start `^ERROR: ` and end in an unescaped `$`, alternation is rejected, and the judge removes each matched line from the pool before the next entry (`tools/ci/lib/common.sh:738-789`, `799-838`). Script/parse/load errors are filtered before matching (`common.sh:729`, `802-804`). Synthetic checks confirmed extra, missing, duplicate-count, split-line, forbidden-error and overlapping-pattern cases fail; CRLF literals validate but do not match LF logs, so they fail closed. Empty/comment-only files, bad counts, bad anchors and malformed regexes are rejected (`common.sh:743-747`, `754-772`).
- Minor: the “inside the project” claim is only lexical. `ERRORS:` rejects absolute paths and any `..`, but `-f` follows symlinks, so a repository symlink can name an allowance outside the project (`tools/ci/ci.sh:1824-1829`; `docs/evidence/quarantine-raceworld-20261207.md:104-109`). This is trusted repository configuration, not an unexpected-log bypass.
- The fifth runner case exercises the real engine and judge for pass, extra error, absent allowed line and wrong count (`tools/ci/ci.sh:2394-2411`). The 30 hermetic cases add validator, forbidden-error and registry coverage (`tools/ci/tests/run_tests.sh:920-1095`). Ordering/overlap, CRLF and symlink containment are not covered by the engine proof.

## 2. RaceWorld reclassifications

- No important finding. `git show 3c6d021` confirms EventConfig validation deliberately moved ahead of car/course loading; the parent is `a191371`. The revised missing-selection expectation still requires the EventConfig diagnostic plus atomic refusal (`tools/race_world_course_lab/validate_course_selection.gd:127-160`). Reverting that ordering or accepting an empty ID fails this control.
- `git show 0bb37a7` confirms the garage gate was deliberate; the parent is `d356c8c`. The new negative control exercises the real menu refusal and menu retention (`tools/race_world_car_lab/validate_car_selection.gd:519-554`). Every positive car still must load `race.tscn`, initialize RaceWorld, match identity/tuning/ownership, drive a full lap and tear down (`validate_car_selection.gd:95-189`), so sealing the garage does not hide a genuine scene-load regression. The old Prism log is absent and its cause remains unproven, as the evidence discloses; three retained fixed runs cover Prism successfully.
- Minor precision: the garage is synthesized, not produced by calling the career award/progression code. Legacy cup rows and unlocked IDs are appended, then `ProfileSchemaV2.seal` validates that the cars are earned (`validate_car_selection.gd:197-210`; `src/save/profile_schema_v2.gd:292-304`). “Through the real unlock path” in the claim overstates this; the lab tests selection, not award application.
- `race_world_audio` is correctly classified: its 155 checks pass before and after, and the sole allowed line is the intentional invalid-volume refusal (`tools/race_world_audio_lab/validate_race_world_audio.gd:219-227`; `src/presentation/race_world.gd:254-259`). Removing the diagnostic fails the exact-count allowance; accepting invalid volume fails the lab checks.

## 3. practice_flow input probe

- Important: moving the probe to `_input()` weakens the regression check. The probe now runs before the game host and asserts only that some key event arrived (`tools/practice_flow_lab/practice_flow_lab.gd:92-100`, `248-298`). DriveLab still accepts the same key through its `_unhandled_input()` fallback (`src/laboratory/drive_lab.gd:538-551`). If the host forwarding block in `src/boot/game.gd:102-106` regresses, W can still reach DriveLab unhandled, so movement and the new probe check pass; `unhandled_probe_events` merely changes and is not asserted. The retained no-delivery mutation removes both paths and therefore does not catch this regression.
- The deliberate routing change itself is confirmed by `git show 6935d82` (parent `6ad09b0`), and the old `_unhandled_input` expectation was stale. The replacement should prove the host path specifically, for example by asserting the expected KEY_W press reaches `_input()` and no unhandled arrival occurs while DriveLab motion passes.

## 4. Audio stress wait and exit leak

- No important finding in the wait change. `_wait_wall()` advances frames while waiting on monotonic wall time, so `--fixed-fps 60` no longer measures before the Dummy driver mixes (`tools/audio_shutdown_lab/stress.gd:14-25`, `62-76`). The 120 ms, 50 ms and 500 ms windows and zero-retention criterion are unchanged; a permanently retained stream/playback still fails. The README explicitly excludes immediate-exit cleanliness (`tools/audio_shutdown_lab/README.md:20-33`).
- The 28-instance exit leak is real and correctly quantified: retained Dummy logs show 16 `AudioStreamPlaybackWAV`, 8 `AudioStreamPlaybackPolyphonic` and 4 `AudioStreamWAV`, both with the live race and one frame after freeing it, and zero after a 200 ms wall drain (`work/agents/quarantine-raceworld/logs/race-exit-Dummy-{immediate,freed,drained}.log:94-104`). The pinned engine source supports the mechanism: stop marks fade-out, cleanup is main-thread update work, and `AudioServer::finish()` does not drain `playback_list` (`engine-src/servers/audio/audio_server.cpp:1289-1320`, `1626-1663`).
- Minor wording: “not leaked by the product” is too absolute. This is an AudioServer shutdown lifetime leak triggered by race audio that is active or not yet mixed; process exit merely reclaims the memory. The evidence does correctly leave mitigation as follow-up rather than claiming this patch fixes it (`docs/evidence/quarantine-raceworld-20261207.md:177-199`).

## 5. Tier and timeout choices

- No important or minor finding. The retained CI runs justify the rows: course 46-56 s with a 300 s limit, car 204-262 s with 900 s, audio 24-26 s with 300 s, stress 10 s with 120 s, and practice 4-5 s with 120 s (`tools/ci/labs.list:158-161`, `328-331`; `work/agents/quarantine-raceworld/logs/labruns-summary.txt:1-8`). The limits leave roughly 3.4x to 24x headroom. Keeping the three RaceWorld integrations and the audio-thread-dependent stress probe in `extended` is consistent with their runtime and timing risk; `practice_flow` at 4-5 s fits `fast`.

## 6. Evidence accuracy

- The quantitative evidence matches retained artifacts: 272/272 course checks with five errors, 825/825 car checks across all twelve cars with five errors, 155/155 audio checks with one error, 55/55 practice checks, 10 s stress passes, 112/112 fast labs, `ci.sh all` pass, and 311/311 self-tests (`work/agents/quarantine-raceworld/logs/{course-fixed-1,car-fixed-1,audio-fixed-1,practice-fixed-1,ci-stress1,ci-fast2,ci-all,selftest-1}.log`). Targeted lab logs have no warning lines. Hosted CI, other OSes and wrappers are explicitly left unverified (`docs/evidence/quarantine-raceworld-20261207.md:206-240`).
- Minor validation gap: the claimed three stress retention controls, `--inject-root-hud` control and dash exercise are not retained as result logs in the worker directory. The no-delivery mutation and `--expect-failure` are retained, and the dash script exists, but the other reported outcomes cannot be independently checked from the supplied evidence (`docs/evidence/quarantine-raceworld-20261207.md:140-146`, `197-204`, `235-240`).
- The evidence's statement that the new probe records where the key enters the pipeline is literally true, but its regression-proof wording inherits the important fallback gap in item 3 (`docs/evidence/quarantine-raceworld-20261207.md:137-142`).

Read-only syntax check: `bash -n` passes for `tools/ci/ci.sh`, `tools/ci/lib/common.sh` and `tools/ci/tests/run_tests.sh`.

Verdict: changes requested; one important finding remains: the practice_flow probe can pass through DriveLab's unhandled-input fallback if the deliberate host-routing path regresses.

## Round 2 (scoped recheck)


Read-only review of `work/agents/qrw-verify2/source/` against `5dbf8ad`, the revised `fix.diff`, evidence and retained `r2-*` logs. No Godot, builds, exports, tests, network or agents were run.

## Round-1 important finding

- Resolved. `InputEventProbe` records both input phases and is moved last in root order before each drive (`tools/practice_flow_lab/practice_flow_lab.gd:90-113`, `262-327`). Each drive now requires the W press in `_input()`, zero key events in `_unhandled_input()`, and finite motion. A real host-forwarding regression leaves W unhandled while DriveLab's fallback still moves the car, so the routing check fails.
- The mutant row is a sound negative control and cannot pass vacuously. `--mutate-host-forwarding` disables the host's `_input()`; the row expects exit 1 and the exact marker `caught=2/2 other_failures=0` (`practice_flow_lab.gd:271-285`, `733-746`; `tools/ci/labs.list:173`). Skipped drives, extra failures, a working host, or an early abort cannot satisfy that marker.
- Retained evidence confirms the mechanism: `r2-practice-mutant-1.log` and `r2-practice-source-mutant.log` each show exactly two routing failures, `unhandled=2`, 14 committed ticks and 0.201 m movement; `r2-practice-source-mutant-round1-lab.log` shows the round-1 lab passing the same source mutant 55/55.

## Round-1 minors

- Resolved: `ci_project_file_inside` rejects a symlinked final file and resolves parent components physically, rejecting paths that leave the project while allowing an internal directory symlink only when its physical target remains inside (`tools/ci/lib/common.sh:731-745`).
- Resolved: allowance validation rejects CR and trailing spaces/tabs (`tools/ci/lib/common.sh:752-811`). Section 9a has 39 cases total, nine new relative to round 1: three whitespace cases, five path cases and one registry symlink case (`tools/ci/tests/run_tests.sh:952-1085`). `r2-selftest-dash.log` and `r2-ci-all.log` retain 320/320 passes.
- Resolved wording: the car lab and evidence now say the garage is synthesized and tests selection, not award application (`tools/race_world_car_lab/README.md:37-45`; `docs/evidence/quarantine-raceworld-20261207.md:61-65`). The audio evidence now distinguishes delayed release from the real AudioServer shutdown-lifetime leak and notes process exit reclaims memory (`docs/evidence/quarantine-raceworld-20261207.md:211-230`).
- Resolved evidence gap: the three stress retention controls, root-HUD control, expect-failure control, host mutant and source-mutant patch are retained under `work/agents/quarantine-raceworld/logs/r2-*`; their outcomes match the evidence.

## `labs.list` merge

- Compared with `git show 5dbf8ad:tools/ci/labs.list`. Every unrelated row and comment is retained. The only removals are the five promoted quarantine blocks; the four extended promotions, `practice_flow`, the new mutant row and the related documentation updates are present.
- Among the 18 files in `fix.diff`, the worker source and `qrw-verify2/source` differ only in `tools/ci/labs.list`, as expected for the coordinator's hand merge. Worker execution evidence remains on `8f8eaf8`; the `5dbf8ad` merge was checked statically.

## New findings and checks

- Important: none.
- Minor: none unresolved.
- `bash -n` passes for `tools/ci/ci.sh`, `tools/ci/lib/common.sh` and `tools/ci/tests/run_tests.sh`. Read-only Python comparisons confirmed the diff-file and registry merge checks.

Verdict: approve; the round-1 important finding is resolved, the mutant control is sound and non-vacuous, the minors are resolved, and no new important issue was found.
