# Five quarantined RaceWorld, practice and audio labs

Investigated and bisected on `0d73387`, then rebased onto `8f8eaf8` after
review round 1; the final runs below are on `8f8eaf8`. Five `quarantine` rows
of `tools/ci/labs.list` were root-caused, bisected on `git archive` snapshots
and repaired. None of the causes is a product regression. Three labs kept
expectations from before a deliberate product change, one probe timed its
waits with scene timers that
`--fixed-fps 60` decouples from the audio thread, and three RaceWorld labs
print deliberate product errors (the car lab only once it gets past its first
failure) that `ci.sh labs` had no way to allow. No product code changed. The
runner gained an exact per-lab error allowance. All runs used pinned Godot
4.7.2.stable.official.ed1daf0bf headless on macOS arm64, each snapshot with
its own `config/name` so its `user://` was private, and runs through
`ci.sh labs` got fresh per-lab user data. Engine source references are to
the pinned commit `ed1daf0bf001b61586d9930840f2f1394092c079`.

| lab | classification | cause | before on `0d73387` | after | tier |
| --- | --- | --- | --- | --- | --- |
| `race_world_course_selection` | stale expectation, plus deliberate error lines | `3c6d021` | 272 checks, 1 failed, 5 error lines, 46 s | 272 checks, 0 failed, 5 allowed lines, 46 s | extended |
| `race_world_car_selection` | stale expectation, plus deliberate error lines | `0bb37a7` | 222 checks, 1 failed, stopped at the first locked car, 44 s | 825 checks, 0 failed, 5 allowed lines, 196 s | extended |
| `race_world_audio` | runner limitation: deliberate error line | none (correct behaviour) | 155 checks, 0 failed, 1 error line, 21 s | 155 checks, 0 failed, 1 allowed line, 21 s | extended |
| `practice_flow` | stale expectation | `6935d82` | 55 checks, 2 failed, 4 s | 57 checks, 0 failed, 5 s; its new mutant fails as designed | fast |
| `audio_shutdown_stress` | harness limitation (`--fixed-fps 60`) | never passed under the registry flags | exit 1, 100 streams and 100 playbacks live, under 1 s | exit 0, 0 live, 9 s | extended |

Times above are direct local runs; the `ci.sh labs` runs are listed at the
end.

## race_world_course_selection

The only failing check was `missing_selection reports unknown-id`. Commit
`3c6d021` (J10, [evidence](wave2-j10-20261203.md)) made RaceWorld validate
its `EventConfig` before the course catalog lookup, so an empty selection is
now refused by `EventConfig.validate` with `EventConfig: course_id must be a
course.* catalog id` instead of `CourseCatalog unknown-id: `. The refusal is
still atomic (no course, simulation, HUD or camera; the other four checks of
that control pass). Bisect: `a191371` (parent) passed 272 of 272 checks,
`3c6d021` failed exactly this one. The lab now expects the EventConfig
refusal for that control, citing the commit; no check was removed or relaxed.

## race_world_car_selection

The failing check `<car>: race scene loaded` is not a race-scene load bug: the
scene change is never requested. Commit `0bb37a7` (J49, "Quick Race selects
... an unlocked stock car", [evidence](j49-quick-race-20261203.md)) added a
garage gate to the main menu's Quick Race handler (`src/boot/main_menu.gd`,
`_on_race_graybox_pressed`): a car missing from the profile's
`unlocked_car_ids` is refused with the visible status "Quick Race uses the
cars in your garage." A probe on `0d73387` with fresh user data printed that
status and an unlocked list of the three starters when Trailbox, the first
reward car in catalog order, failed. The lab stops at the first failing car,
so its negative controls never ran. The car that fails is the first one the
profile in `user://` does not own: Trailbox with fresh data. The single
Prism failure in the registry classification came from a run whose log was
not retained; it is consistent with a shared `user://` profile that had
earned Trailbox, Longshot and Meridian, but that was not reproduced. Bisect:
`d356c8c` (parent) passed 808 of 808 checks in 146 s, `0bb37a7` failed at
Trailbox. The play-check lab was adapted in `0bb37a7` itself; this lab was
not.

Before each entry the lab now gives the real menu a synthesized in-memory
profile: four legacy cup completion rows and the nine reward car IDs are
written directly, and `ProfileSchemaV2.seal` must accept every car as earned.
This tests car selection, not award application. The menu runs it as Guest so
the lab driver writes no progression (the play-check lab's approach). A new negative control, `garage-locked-car`, keeps the J49 gate
covered: with the default profile the menu refuses Trailbox with the visible
garage status and stays on the menu. A race entry that never loads now
reports the menu's visible status in its failure. With the gate satisfied
the lab runs all twelve cars and its seven earlier negative controls for the
first time since `0bb37a7`: 825 checks, 196 s locally, so the row's timeout
is 900 s for hosted runners.

## Deliberate RaceWorld error lines

`race_world_course_selection`, `race_world_car_selection` and
`race_world_audio` make RaceWorld refuse its setup on purpose (unknown,
missing, stale, missing-source and release-included catalog entries; an
invalid profile volume). `RaceWorld._ready()` then calls
`push_error("RaceWorld setup failed: " + setup_error)`. That is the right
product behaviour: RaceWorld only refuses when its caller handed it something
the menu, lobby or profile validation should already have refused, so the
refusal reports a broken handoff explicitly instead of failing silently
(AGENTS.md "Validation and errors"). The labs' own wrappers already filtered
these lines (the course wrapper by the prefix `ERROR: RaceWorld setup
failed:`, the audio wrapper by the exact line). The registry runner now
allows them per lab and exactly (next section) instead of the product being
changed.

## Allowance design

A registry entry may name one engine error allowance with an `ERRORS:<file>`
token in its `args`, next to the existing `ENV:NAME=value` convention; it is
never passed to the lab, and the marker stays the last field. The file is
project-relative, by convention `tools/ci/lab_errors/<id>.allow`, with one
`<count>|<line>` entry per deliberate line: the exact count, then either the
whole literal `ERROR: ...` line or an extended regular expression anchored as
`^ERROR: <literal text>...$` without alternation. All three committed
allowances use literal lines.

- Judge (`ci_log_error_allowance_judge`, `tools/ci/lib/common.sh`): every
  engine error line must be covered by an entry (a line counts for the first
  entry that covers it) and every entry must match exactly its count. An
  extra or different line fails the lab as `engine-errors`; a missing line or
  a different count fails it as `error-allowance`; each mismatch is printed.
  Lines matching `SCRIPT ERROR`, a parse error or `Failed to load script` are
  never covered, whatever the file says.
- Validation (`ci_error_allowance_validate`, run for every registry line on
  every `ci.sh labs` invocation): the path must be project-relative and the
  file must physically be a regular file inside the project
  (`ci_project_file_inside`: a symlinked file, or a symlinked directory that
  leads out, is refused), an entry may carry at most one allowance and only
  with expected exit `0`, and each entry needs a positive count, no carriage
  return or trailing whitespace, an `ERROR: ` or `^ERROR: ` start with literal
  text, a closing anchor, no alternation, a valid expression, no duplicate and
  no never-allowable line.
- `--list` prints each allowed line with its count.
- Runner proof: `labs_judge_probe.gd --mode=allowed-errors` prints a passing
  summary and two deliberate errors. Against allowances written into the run
  directory it must pass with both lines allowed once (one literal, one
  pattern), fail as `engine-errors` with only the first allowed, and fail as
  `error-allowance` with an extra line that never appears or a line expected
  twice.
- The hermetic self-test (`tools/ci/tests/run_tests.sh`, section 9a) adds 39
  cases: 18 validator cases (one accepted, 17 malformed, including CRLF and
  trailing blanks), the three committed files, 7 judge cases on synthetic logs
  (including a SCRIPT ERROR and a failed script load that an unvalidated
  allowance tries to cover), 5 path cases on symlinks in a throwaway project
  and 6 registry cases through `ci.sh labs --list --registry`.
- Declined in review round 1: a broad pattern such as
  `^ERROR: RaceWorld setup failed: .*$` validates and could cover a future,
  unrelated refusal with the same prefix. Refusing it would need a judgement
  about how specific a pattern is, which a validator cannot make. Every
  committed allowance is an exact literal, `tools/ci/README.md` says to prefer
  literals, and review of each new entry is the control.

## practice_flow

Both failures were `cycle{0,1}.drive.synthetic_key_reached_the_input_pipeline`
while the car demonstrably moved (14 committed ticks, 0.201 m, 1.6 m/s). The
audio driver is not involved: on `0d73387` the lab failed identically with
`--audio-driver CoreAudio` and with Dummy. Commit `6935d82` ("Use saved keys
in the DriveLab tutorial", [evidence](drivelab-preset-focus-20261205.md))
made the game host (`src/boot/game.gd`, `_input`) forward bound driving keys
to DriveLab and call `set_input_as_handled()` ahead of GUI focus. Godot then
stops propagation (`SceneTree::_call_input_pause` breaks on
`is_input_handled()`), so the key never reaches `_unhandled_input()`, where
the lab's probe listened. Bisect: `6ad09b0` (parent) passed 55 of 55,
`6935d82` failed these two checks.

The probe now records in both `_input()` and `_unhandled_input()` and is
moved last in the root's children before each drive. Godot calls both in
reverse tree order, so the probe sees the key first in each phase. DriveLab
keeps its own `_unhandled_input()` fallback (`src/laboratory/drive_lab.gd`),
so movement alone cannot show which path delivered the key. Review round 1
(StepFun) found that the first version of this fix, which only required the
key in `_input()`, would pass if the host forwarding regressed. Each drive now
requires the W press in `_input()`, no key event in `_unhandled_input()`
(`drive.host_routed_the_driving_key_ahead_of_unhandled_input`) and a moving
car. Only the host's `_input()` forwarding satisfies all three. That is 57
checks, up from 55.

Mutation checks, all with fresh user data on `8f8eaf8`:

- `--mutate-host-forwarding` (new, registered as the fast row
  `practice_flow_host_forwarding_mutant`, expected exit 1) switches the
  host's `_input()` off during each drive. The car still moved 0.201 m
  through the fallback, and exactly the two host routing checks failed
  (`unhandled=2` in each cycle): `PRACTICE_HOST_FORWARDING_MUTANT caught=2/2
  other_failures=0`.
- Source mutant: deleting the forwarding block from `src/boot/game.gd`
  (`_input`, the last `if`) in a scratch copy failed the same two checks
  while every movement check passed. The round-1 lab passed that mutant with
  55 of 55 checks, confirming the review finding.
- `--inject-root-hud` still fails its 7 overlay checks, and `--expect-failure`
  still fails.

The README no longer implies an audio-driver dependence.

## audio_shutdown_stress and the audio shutdown warning

Under the registry (`--headless --fixed-fps 60`, as `ci.sh labs` runs every
lab) the probe reported 100 of 100 streams and playbacks live and the engine
then printed `WARNING: 200 ObjectDB instances were leaked at exit`. With the
README's documented command (no `--fixed-fps`) the same probe on `0d73387`
passed with Dummy and with CoreAudio in about 9 s. At `d8ca810`, the commit
that added it, it failed the same way with `--fixed-fps 60`: it never passed
under the registry flags, so this is not a regression.

Mechanism, from the pinned engine source and an instrumented copy of the
probe:

1. `--fixed-fps` disables real-time synchronization: `Main::iteration`
   returns before `OS::add_frame_delay` (`main/main.cpp`, `if (fixed_fps !=
   -1) return exit;`), and each frame advances scene time by 1/60 s. The
   probe's 50 cycles of 120 ms and 50 ms scene timers plus its 500 ms drain
   (about 9 s of scene time) took 84 ms of wall time.
2. Stopping a player only marks its playback `FADE_OUT_TO_DELETION`
   (`AudioServer::stop_playback_stream`). The audio driver thread's next mix
   step removes it from `playback_list`, deferring its destructor, and the
   main thread's `AudioServer::update()` runs `playback_list.maybe_cleanup()`,
   which drops the playback reference and with it the stream. The Dummy driver
   mixes in wall time (`AudioDriverDummy::thread_func` sleeps one buffer
   period). At the probe's measurement `AudioServer.get_time_since_last_mix()`
   was 0.085 s, no mix since start; all 100 playbacks and streams were released
   12 ms (1258 frames) later.
3. `AudioServer::finish()` stops the drivers and frees the buses but does not
   drain `playback_list`. A playback whose stop was not yet mixed keeps its
   stream alive through shutdown, and ObjectDB reports both as leaked: 200 =
   100 playbacks + 100 streams.

So the stress probe's objects were not retained: they were not yet released
when measured. A process exit inside that window turns them into a real
AudioServer shutdown-lifetime leak, triggered by live or not-yet-mixed race
audio, and the engine reports it in the exit warning. That is also the root cause of the roadmap's open "audio
shutdown warning". It does occur with real races: a scratch probe that loaded
`scenes/race.tscn` (17 audio players), waited 300 ms and quit with the race
still in the tree, or one frame after freeing it, reported 28 leaked ObjectDB
instances with Dummy (`--verbose`: 16 `AudioStreamPlaybackWAV`, 8
`AudioStreamPlaybackPolyphonic`, 4 `AudioStreamWAV`), and none when it waited
200 ms of wall time after freeing the race. With CoreAudio the same probe
quit cleanly in 7 of 7 runs, but one CoreAudio `practice_flow` run on
`0d73387` reported 2 leaked instances, so a desktop driver narrows the window
rather than closing it. The registry classification logs also show exit
warnings of 4 to 55 leaked instances after race labs such as `race_world`,
`quick_race_progress` and `guest_result`; their classes were not recorded, so
they are consistent with this mechanism but not attributed to it. Windows,
Linux and Steam Deck drivers were not measured. The process exit reclaims
the memory, so the cost is the warning, not lasting memory use. A
product-side mitigation, stopping audio and waiting for one mix before
`quit()`, is a follow-up and was not made here.

The probe now waits in wall-clock time (each wait advances frames with a 1 ms
sleep until the deadline), keeping its 120 ms, 50 ms and 500 ms windows; no
threshold changed. It passes with `--fixed-fps 60` (Dummy and CoreAudio) and
without it, in about 9.4 s, and exits without warnings. The three retention
controls still fail on `8f8eaf8`: `--retain-first` with 2 streams, 2
playbacks and 3 extra nodes live, `--retain-stream` with 1 stream,
`--retain-playback` with 1 of each (logs `r2-stress-control-*.log`). Because its pass depends on the audio thread mixing within those
wall-clock windows, it is registered in `extended`, not the blocking tier.

## Checks run

All sequential on a macOS machine shared with other workers (load average
about 11 to 18), with fresh per-lab user data. Logs named below are under
`work/agents/quarantine-raceworld/logs/`.

Final, on `8f8eaf8` plus this patch (after review round 1):

- `ci.sh ... --timeout 900 all`: pass in 775 s; its tooling self-test passed
  320 of 320 cases and `test` 26 checks (`r2-ci-all.log`).
- `ci.sh labs --tier fast`: 113 labs and the runner proof passed in 282 s,
  `practice_flow` 57 of 57 checks and `practice_flow_host_forwarding_mutant`
  `caught=2/2 other_failures=0` among them (`ci-r2-fast.log`).
- `ci.sh labs --tier fast --filter practice_flow`: both rows passed again
  (`ci-r2-practice.log`).
- `ci.sh labs --tier extended`, one run per promoted row: course selection
  272 of 272 in 44 s and car selection 825 of 825 in 187 s, each with exactly
  its five allowed lines; `race_world_audio` 155 of 155 in 20 s with exactly
  its one allowed line; `audio_shutdown_stress` in 9 s with 0 live
  (`ci-r2-cw.log`, `ci-r2-audio.log`, `ci-r2-stress.log`).
- None of these lab logs had a warning line, and every `ci.sh labs` run passed
  its runner proof, including the allowed-errors case.
- `tools/ci/tests/run_tests.sh` under `/bin/dash`: 320 of 320
  (`r2-selftest-dash.log`). Two direct runs under `sh` (bash) failed only
  cases 229 and 233, the macOS Apple Silicon export (`r2-selftest-sh.log`,
  whose case 124 also failed before its throwaway project got a
  `project.godot`, and `r2-selftest-sh-2.log`). The engine's export temp
  directory is the per-user system temp, not `TMPDIR`, and the synthetic
  project name is fixed, so concurrent self-tests from other workers collide
  there ("CodeSign: Failed to process nested resources", "MachO: Can't open
  file"). This patch does not touch that path, and the `sh` self-test inside
  `ci.sh all` above passed 320 of 320.
- Direct controls: `--mutate-host-forwarding`, the `game.gd` source mutant
  and the round-1 lab against it, `--inject-root-hud`, `--expect-failure`,
  and the three stress retention controls (`r2-practice-*.log`,
  `r2-stress-*.log`, mutant diff `r2-practice-source-mutant.patch`).

Round 1, on `0d73387`, before the rebase:

- `ci.sh labs`: course and car selection three times each (course 46-56 s,
  car 204-262 s), `race_world_audio` twice (24 and 26 s),
  `audio_shutdown_stress` twice (10 s), `practice_flow` twice (4 s), and the
  full fast tier twice. The first fast run failed only `body` and
  `support_ground_adapter`, which this patch does not touch, on the Jolt
  warning "Jolt Physics job system exceeded the maximum number of jobs" while
  about 20 other Godot processes ran; the rerun passed all 112 labs.
- `ci.sh all`: pass in 668 s. `run_tests.sh`: 311 of 311.
- Bisect snapshots `a191371`, `3c6d021`, `d356c8c`, `0bb37a7`, `6ad09b0`,
  `6935d82` and `d8ca810`, with direct runs.

Not run: hosted CI; other operating systems; the labs' own wrappers.
Source snapshots, logs and probes are under ignored
`work/agents/quarantine-raceworld/`.

## Integration and reviews

Integrated by the coordinator on main `d06afc0`. The round 2 diff was cut
against `8f8eaf8`; one `labs.list` hunk failed on `5dbf8ad` because the
handling quarantine rows had moved, so the coordinator removed the two
remaining promoted quarantine rows by hand and kept the handling
retirement note. No file of this change differs between `5dbf8ad` and
`d06afc0`.

Coordinator checks:
- Round 1 diff (with the per-seat assists and spectacles changes) on a
  fresh `e7804db` tree: `run_tests.sh` 311/311 and the registry list
  passed; `ci.sh all` failed only two macOS export self-test cases under
  heavy host load (the concurrent export collision this change's worker
  identified). The run was stopped when the review asked for changes.
- Round 2 diff with the merged `labs.list` on a fresh `5dbf8ad` tree:
  `run_tests.sh` 320/320, registry list exit 0, `ci.sh all` PASS (26 test
  checks), `ci.sh labs --tier fast` PASS (115 labs with the runner proof),
  and the six promoted or new rows (course, car, audio, stress,
  practice_flow and its host forwarding mutant) PASS through `ci.sh labs`.

Reviews (`review/implementation/quarantine-raceworld-{step,deepseek}-20261207.md`):
- GLM was asked first; its run stopped before writing findings, the third
  such failure that day, so DeepSeek took the second review.
- DeepSeek round 1: approve, no important findings; minors on broad
  allowance patterns (declined, see above) and CRLF or trailing whitespace
  entries (applied in round 2).
- StepFun round 1: one important finding, applied. `practice_flow` could
  pass through DriveLab's unhandled-input fallback if the host forwarding
  regressed; each drive now requires the key in `_input`, none in
  `_unhandled_input`, and motion, and a registered mutant row proves the
  check catches a disabled host path. Minors applied: physical path
  resolution for `ERRORS:` files, whitespace rejection, two wording
  corrections and retained control logs.
- StepFun round 2 (scoped recheck, including the hand-merged `labs.list`):
  approve; no important or unresolved minor findings.
