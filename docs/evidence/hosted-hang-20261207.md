# Hosted Linux lab timeouts: race_world, controller_input, local_cup_rounds

Investigated on `80afa9f` (base) with `git archive` snapshots of `a0fef05`,
`55d2be6` and `fe74ced`, using the pinned Godot
4.7.2.stable.official.ed1daf0bf headless on macOS arm64 (this host, 14 CPUs,
shared with other workers) and on Linux arm64 in a 4 vCPU container. Engine
source references are to the 4.7.2-stable source archive (pinned commit
`ed1daf0bf001b61586d9930840f2f1394092c079`). No `src/`, scene, project
setting, runner or workflow file changed.

## Summary

The three labs did not hang. Each advances a whole race inside one engine
frame, and every tick RaceWorld writes `volume_db` on its playing
`AudioStreamPlayer`s. Godot 4.7.2 queues one record per such write and
empties that queue once per frame with a linear search per record, so the
two frames after the race cost time quadratic in the number of writes. On
`a0fef05` a race made 200,000 to 257,000 writes; on Linux the cleanup took
longer than the lab timeout. `fe74ced` ("Skip idle race audio work", the
parent of `c951beb`) cut them to 47,000 to 121,000, which is why the sharded
run on `80afa9f` passed. It was neither `c951beb`, `cfad6f6` nor the shard
layout.

On `80afa9f` the cleanup was still most of `local_cup_rounds`' time: 1,589 s
in the Linux container against 95 s with this change. The fix lets these
three labs hand the engine a frame every 30 ticks, with a check in each lab
that fails when a frame carries more than 60 ticks. Only lab code
changed.

| lab | hosted `a0fef05` | hosted `80afa9f` | Linux arm64 base | Linux arm64 fixed | macOS base | macOS fixed |
| --- | --- | --- | --- | --- | --- | --- |
| `race_world` | timeout 900 s | 83 s | 136 s | 39 s | 38 to 43 s | 31 s |
| `controller_input` | timeout 900 s | 72 s | 99 s | 22 s | 25 to 28 s | 18 s |
| `local_cup_rounds` | timeout 2,400 s | 1,265 s | 1,589 s | 95 s | 182 to 194 s | 80 s |

Fixed times are from the final checks in section 6; macOS base times span
three runs, two of them with job-local prints. The hosted runner itself is verified only when the
coordinator's next hosted run passes.

## 1. What changed between the failing and the passing hosted runs

Failing: 47819258067 and 47835183647 on `4c1fccf`, 47875688944 on `a0fef05`,
one job running the whole extended tier. Passing: 47931859364 on `80afa9f`,
five shards. Between `a0fef05` and `80afa9f` are `debfeaa` (comment),
`55d2be6` (Jolt resolver), `fe74ced` (race audio), `c951beb` (race
controls), `cfad6f6` (Jolt gate, recovery, planner) and `80afa9f` (CI).

- **The code, not the order.** In a fresh container that ran nothing else,
  `race_world` timed out at 900 s on `a0fef05` (twice) and on `55d2be6`, each
  log ending in one `[menu] main menu ready`, the hosted signature. On
  `fe74ced` it passed in 135 s, the same as `80afa9f` (136 s). The labs use
  the kinematic backend, so the Jolt commits do not reach them.
- **No accumulated runner state.** In 47875688944 the labs right after the
  timeouts ran at their sharded speed (`play_check` 503 s against 494 s,
  `race_world_course_selection` 102 s against 101 s), and `race_world` had the
  same predecessor (`course_practice`) in the single job and in shard 3.
- **What `fe74ced` did.** `AudioMixPlayer` and RaceWorld now write
  `pitch_scale` and `volume_db` only when the value changes. Counted per
  frame on macOS with a job-local counter on every `volume_db` write of a
  RaceWorld player:

| lab | writes in the race frame, `a0fef05` | `80afa9f` |
| --- | --- | --- |
| `race_world` | 210,479 | 48,023 |
| `controller_input` | 200,542 | 46,714 |
| `local_cup_rounds` round 0 / 1 | 250,291 / 257,295 | 117,768 / 120,999 |
| `local_exhibition` (not changed here) | 108,290 | 49,722 |

`fe74ced` was a performance change for play (about 0.4 ms per tick); it
removed most of these writes as a side effect.

## 2. Reproduction

- **Linux arm64.** colima's default profile (vz VM, 4 vCPU, 4 GiB, Ubuntu
  24.04 container `roadstorm-hang:arm64`: `ubuntu:24.04` plus bash, python3,
  util-linux, procps, gdb, file, unzip and libfontconfig1 from apt, inside the
  image only). The VM's resolver was broken, so containers used
  `--dns 1.1.1.1`. Engine: `Godot_v4.7.2-stable_linux.arm64.zip`, SHA-512
  `dd59918d...533e7e2`, matching the publisher's `SHA512-SUMS.txt`, whose
  x86-64 and macOS lines equal the repository's pins (`9aa00f7a...`,
  `38aa16e5...`). The arm64 build has no repository pin.
- **Linux x86-64.** The pinned `Godot_v4.7.2-stable_linux.x86_64.zip`
  passed `ci.sh verify-engine --archive` and `--binary`, and ran under qemu
  user emulation (no Rosetta on this host) for the engine probe in section 3
  only; whole labs were too slow to run that way.
- Labs ran through the hosted command line: `bash <tree>/tools/ci/ci.sh
  --project <tree> --out <dir> --godot <engine> --no-color --timeout 900 labs
  --tier extended --registry <job registry with the rows unchanged>`, with
  `TMPDIR` and `XDG_*` under the job directory and a unique `config/name`
  per tree.

## 3. Root cause

### Engine mechanism

- `AudioStreamPlayer::set_volume_db()` (`scene/audio/audio_stream_player.cpp:71`)
  calls `AudioServer::set_playback_all_bus_volumes_linear()` for each active
  playback, with no check for an unchanged value. That builds a new
  bus-details record, swaps it in and inserts the old one into
  `bus_details_graveyard` (`servers/audio/audio_server.cpp:1331-1370`).
- `AudioServer::update()` runs once per main-loop iteration
  (`main/main.cpp:5112`) and calls `_cleanup_lists()`
  (`audio_server.cpp:1626`). For every record in the graveyard it calls
  `SafeList::erase(value)`, which first walks the list with `find()`
  (`core/templates/safe_list.h:134-151`). Erased nodes stay linked until
  `maybe_cleanup()`, so the walk is quadratic. The records move to
  `bus_details_graveyard_frame_old` and are erased the same way one frame
  later: two slow frames.
- Engine probe (job-local `bench/graveyard_bench.gd`: 32 playing players,
  Dummy driver, N writes in one frame, wall time of the next frames):

| writes | macOS arm64 | Linux arm64 | Linux x86-64 (qemu) |
| --- | --- | --- | --- |
| 5,000 | | | 0.13 + 0.13 s |
| 10,000 | | | 0.51 + 0.48 s |
| 25,000 | 1.16 + 1.13 s | 1.84 + 1.05 s | 3.18 + 3.07 s |
| 50,000 | 4.64 + 4.53 s | 7.69 + 4.49 s | |
| 100,000 | 18.66 + 18.11 s | | |
| 100,000, a frame every 2,048 writes | 0.79 s in all, slowest frame 17 ms | | |
| 100,000 on 17 players, a frame every 510 writes | 1.36 s in all, slowest frame 8 ms | 1.37 s, slowest 6 ms (with the heap churn below) | |

  Doubling the writes quadruples both frames on every platform. Making the
  writes took 18 ms for 100,000 on macOS; only the cleanup is slow.

### How the labs trigger it

Each lab advances ticks in a plain loop (`race_world` `_finish_rematch`,
`controller_input` `_finish_and_menu_checks`, `local_cup_rounds` round loop),
so a 6,000 to 15,000 tick race runs inside one frame. RaceWorld writes up to
17 player volumes per tick (16 mix voices and the music player). Measured
in `race_world` with timing marks (job-local copies):

| | race (6,052 ticks) | frame after the race | next frame |
| --- | --- | --- | --- |
| macOS, `80afa9f` | 9.7 s | 4.6 s | 4.2 s |
| Linux arm64, `80afa9f` | 11.3 s | 58.9 s | 17.6 s |
| macOS, `a0fef05` | 88.8 s, race and first frame together | | 69.6 s |
| Linux arm64, `a0fef05` | | did not end within the 900 s lab limit | |

The simulation itself runs at about the same speed on both systems. Where the
labs stop on hosted follows from where their first frame after the race
falls: `race_world` changes to the menu (deferred) after its race, so the
menu's ready line prints during that frame's scene change and the cleanup
follows; `controller_input` prints nothing until its summary;
`local_cup_rounds` printed both `CUP_ROUND_START` lines, so it got
through round 0's cleanup and, by inference, timed out in round 1's.

Supporting observations on Linux arm64: during the slow frame the main
thread was at 100% CPU in engine code (gdb, stripped binary) while every
other thread waited; the local debugger's script profiler over the two
frames found no script function above 0.08 s.

### Why Linux is slower than macOS

The per-record cost of the walk is higher on Linux and depends on where the
records sit in the heap. In the probe, replacing 4 random entries of a
65,536-entry pool of small Dictionaries per write (so records land between
other allocations, as during a race) left macOS at 4.66 + 4.56 s for 50,000
writes but raised Linux arm64's first frame from 7.7 s to 15.0 s (18.1 s
with a 2,000,000-entry pool); the second frame, which walks records
allocated together during the first cleanup, stayed at 4.5 s. In the real
race heap the Linux first frame was 13 times the macOS one. The likely
reading is that glibc places the records among other allocations and the
walk misses cache and TLB, more so in a VM (the container and the hosted
runner are both VMs); this was not instrumented further. The hosted
runner sat between the two: on `80afa9f` it ran `race_world` in 83 s,
against 136 s in the container and 38 to 43 s on this Mac.

### Candidates ruled out

- Thread or job pool starvation: the work is on the main thread alone.
  `race_world` on this Mac with `threading/worker_pool/max_threads=2` took
  39 s, the same as without it. The labs use the kinematic backend, so Jolt's
  job system is not involved.
- A wait that never fires: every lab finishes on Linux arm64 once given time
  (`80afa9f`: 136 s, 99 s, 1,589 s).
- Case-sensitive paths, device probing, lost output: no missing resource or
  error lines; headless runs use the Dummy audio driver on both systems; the
  logs end where the slow frames begin, and output printed earlier (banner,
  menu line) arrived.

## 4. Fix

New `tools/race_lab_common/race_frame_pacer.gd`. A lab watches the
RaceWorld it drives and calls `await pacer.after_tick()` after each tick;
once 30 ticks have advanced since the last frame, it waits for the next
frame, holding off the world's `_physics_process` during that frame so the
frame does not add a tick of its own. The pacer counts the world's
presentation updates (one per committed tick, never reset by a rematch) at
every frame and when the world leaves the tree, so a loop that skips the
pacer is still seen. Each of the three labs paces its long loops and adds a
check that no frame carried more than 60 ticks.

- 30 ticks leave at most about 510 records per frame; at that rate no
  probe frame took more than 8 ms.
- Behaviour is unchanged: result digests (SHA-256 of
  `RaceState.results()` JSON, job-local prints) of the paced and unpaced
  races are identical on macOS: `race_world` `1aca5c12...4ded49b` after 6,052
  ticks, `controller_input` `621821d0...2752bf10` after 6,075, and both
  `local_cup_rounds` rounds (results `8e91023f...4ce2d40c` and
  `947baf04...56ba4f232`, standings `7b29f066...69a64c79` and
  `ae41e74a...4673b178aea`). Holding off `_physics_process` matters for
  `controller_input`, whose RaceWorld keeps physics processing on: without
  it the paced frames added 6 ticks during the countdown and the race ended
  differently (5,868 iterations, `ba2b1420...`), with all checks passing.
  Check counts are unchanged apart from the new check (`race_world` 209,
  `controller_input` 82, `local_cup_rounds` 50).
- `local_cup_rounds` now ends through `AppQuit.request()`, the game's own
  quit path, instead of `quit()`. With the slow frames gone the lab quit
  within a few frames of the race audio stopping, and one of three paced
  runs printed `WARNING: 59 ObjectDB instances were leaked at exit`, the
  playback release race `AppQuit` exists for
  (docs/evidence/race-audio-cleanup-20261207.md). Three runs through
  `AppQuit` printed no warning; the exit code still carries the result
  (the guard control below exits 1). `race_world` prints the same
  29-instance leak warning on the base as with this change.
- **Regression check, before and after.** The same three labs with the
  pacer's check but without its `after_tick()` calls fail it: macOS
  `race_world` 6,378 ticks in one frame, `controller_input` 6,078,
  `local_cup_rounds` 15,132; Linux arm64 6,384 and 6,078. With the calls
  all pass.

### Why the game is not affected

The game advances one tick per physics step from `_physics_process`, at
most `physics/common/max_physics_steps_per_frame` (default 8) per frame, so
the graveyard holds at most about 136 records per frame, and 17 at one
tick per frame.
Only code that runs many ticks inside one frame builds the backlog; in this
repository that is lab code. No `src/` file changed, so race traces and
digests do not move.

## 5. Margins and proposals

- `local_cup_rounds` on `80afa9f` without this change: 1,265 s hosted, 53%
  of its 2,400 s limit, and 1,589 s (66%) on Linux arm64. The cost is
  quadratic in writes per round, so 10% more writes would cost about 21% more
  time; that margin was not safe. With the pacer: 95 s on Linux arm64.
- No timeout was changed. Once a hosted run confirms the new times, the
  coordinator could lower `local_cup_rounds` from 2,400 s; this change does
  not propose a value without hosted numbers.
- No workflow change is needed.
- Follow-ups, not changed here: other labs also finish whole races inside
  one frame. `local_exhibition` wrote 49,722 volumes in one frame on
  `80afa9f` (97 s hosted, 600 s limit). `course_practice` (2.3 and 2.8
  times), `race_world_car_selection` (1.6 and 2.1) and `career_race` (1.6)
  were slower in the failing hosted runs than in the passing one, while most
  labs varied by 0.7 to 1.5 times; that fits the same cause but was not
  measured. They can use the same pacer.

## 6. Checks

Job directory `work/agents/hosted-hang/` (J). Final tree: a fresh
`git archive 80afa9f` plus the diff, `config/name` "Roadstorm Racer Hosted
Hang final3".

All on the final tree; `<ci>` is `bash <tree>/tools/ci/ci.sh --project
<tree> --out <new dir> --godot <engine> --no-color --timeout 900`.

| check | where | result | log (under J) |
| --- | --- | --- | --- |
| `<ci> all` | macOS | PASS: self-test 344/344, `test` 42 checks | `logs/mac-final3-all.txt` |
| `<ci> labs --tier fast` | macOS | PASS: 118/118, `jolt_job_waits=0`, 240 s | `logs/mac-final3b-fast.txt` |
| the three labs (`labs --tier extended --registry` with their unchanged rows) | macOS | PASS: 31 s, 18 s, 80 s | `logs/mac-final3-three.txt` |
| the three labs | Linux arm64 | PASS: 39 s, 22 s, 95 s | `arm64-out/logs/arm-final3.txt` |
| guard control (final tree without the `after_tick()` calls) | macOS | FAIL as intended, exit 1: 6,378, 6,078 and 15,132 ticks in one frame | `logs/mac-final3-guard.txt` |
| guard control, `race_world` and `controller_input` | Linux arm64 | FAIL as intended: 6,384 and 6,078 | `arm64-out/logs/arm-final3-guard.txt` |

No log of the three labs has a script, parse or `ERROR:` line. Their only
warning is `race_world`'s 29-instance leak at exit, which the base prints
too. `ci.sh all` surfaced two unaccepted warnings, ObjectDB leaks at exit
in `tests/presentation/test_race_world_seat_settings.gd` and
`tests/handling/test_stability_assist_isolation.gd` (runs of earlier final
trees had one to three such warnings, also in
`test_jolt_recovery_anchor_setback.gd`); the diff does not touch those
tests, and `ci.sh` reports them as not fatal. In the guard control `AppQuit` waited its full 500 ms and warned,
because the control's slow cleanup frames were still running; the fixed
labs do not print it. The `extended` rows this change touches are the three
labs; `local_exhibition` and the other RaceWorld labs were not rerun. No
`src/` file changed, so no race consumer lab was rerun for digests.
The evidence document was completed after these runs; no code changed
after them.

Investigation runs (logs under `J/logs/`, `J/ci-out/` and, for the
container, `J/arm64-out/`):

- macOS base and `a0fef05` with write counters: `mac-count-base`,
  `mac-count-a0fef05`; base and fixed digests: `mac-dig-base`,
  `mac-dig-fix3`; guard control: `mac-guard2`; two worker threads:
  `mac-threads2`.
- Linux arm64: base `arm-base1`; `fe74ced`, `55d2be6`, `a0fef05`:
  `arm-rw-<commit>`; instrumented `a0fef05`: `arm-count-a0fef05-rw`; timing
  marks `arm-probe2`; profiler `arm-prof1`; fixed `arm-fix2` (before the
  physics hold-off and `AppQuit`: 40 s, 22 s, 99 s); guard control
  `arm-guard2`.

## Limits

- The hosted runner is verified only when the coordinator's next hosted run
  passes; everything here ran on this Mac and in a Linux arm64 VM on it.
- Whole labs did not run on x86-64; the engine probe did, under emulation.
- The explanation for Linux's higher per-record cost (heap placement, cache
  and TLB misses in a VM) is inferred from the probe, not instrumented.
- Times are from one shared host with other workers' Godot runs.
- Other labs with the same loop shape were not changed.

## Coordinator verification and review

The coordinator applied the diff (sha256 `5fc122b9...`, six files) to a
fresh `git archive b14c970` (main after the course scenery fit, which
touches none of these files), where it applies cleanly, and ran, with
private `TMPDIR` and XDG paths (`work/agents/cv8/`):

- the three labs through `ci.sh labs --tier extended` with their unchanged
  registry rows, on macOS: PASS on base (41 s, 27 s, 182 s) and with the
  change (30 s, 18 s, 79 s). Check counts are 208 and 209, 81 and 82, 49
  and 50. The `race_world` summary is identical apart from the new check
  and `frame_updates` (6,383 against 6,595: each paced frame adds one
  presentation update). No script, parse or `ERROR:` line; `race_world`
  prints its 29-instance leak warning on both trees;
- result digests, with the worker's job-local prints
  (`work/agents/hosted-hang/scripts/digest_patch.py`) on fresh base and
  change trees: identical, and equal to section 4: `race_world`
  `1aca5c12...` after 6,052 ticks, `controller_input` `621821d0...` after
  6,075, `local_cup_rounds` results `8e91023f...` and `947baf04...`,
  standings `7b29f066...` and `ae41e74a...`;
- a guard control built by deleting every `await pacer.after_tick()` line
  from the changed labs: all three fail the new check with 6,378, 6,078 and
  15,132 ticks in one frame, exit 1;
- Linux arm64, in a new 4 vCPU container from the worker's
  `roadstorm-hang:arm64` image. The engine archive's SHA-512 matches the
  publisher's `SHA512-SUMS.txt`, whose x86-64 line equals the repository
  pin. With the change: PASS in 41 s, 22 s and 94 s. Base `race_world` and
  `controller_input`: PASS in 123 s and 99 s; base `local_cup_rounds` was
  not rerun. The guard control fails `race_world` and `controller_input`
  with 6,384 and 6,078 ticks;
- the hosted `80afa9f` times in section 1 and section 5 (83 s, 72 s,
  1,265 s) match the logs of run 47931859364;
- `ci.sh all`: PASS, with three surfaced, non-fatal ObjectDB leak warnings
  in tests the diff does not touch (`race_drift_jolt.gd`,
  `test_stability_assist_isolation.gd`,
  `test_jolt_recovery_anchor_setback.gd`); `labs --tier fast`: PASS, 118
  labs.

DeepSeek v4 pro passed round 1 with minor findings. StepFun step-5
returned CHANGES REQUIRED for one important finding: that `watch()` drops
the ticks a world advanced just before it is replaced, so an unpaced burst
right before `watch(fresh)` would escape the check. Refuted with an engine
probe (`work/agents/cv8/probe/pacer_switch_probe.gd`): `watch()` samples
the old world before switching, and `tree_exiting` samples a world freed
inside the tree. A 500-tick unpaced burst followed by `watch()` on a new
world is recorded as 500 both when the old world was freed first and when
it was not. A control pacer without that sampling records 1, and the probe
exits 1. Both reviews checked the engine mechanism against the 4.7.2
source and found that the paced frames do not advance the race.

Declined, open (minor):

- `after_tick()` restores the physics processing state it captured, and
  earlier worlds stay connected to `_sample` (StepFun). No caller changes
  processing during a paced frame, and a stale `tree_exiting` call only
  samples the current world.
- `_frame_updates` counts presentation updates as well as ticks, so the
  check over-counts (DeepSeek). The pacer documents it, and it errs on the
  strict side: about 31 per paced frame against the limit of 60.
- The `race_world` lab does not watch its configured-event world
  (DeepSeek). That world runs no tick loop.
- `local_exhibition`, `course_practice`, `race_world_car_selection` and
  `career_race` keep their loop shape (DeepSeek); section 5 lists them as
  follow-ups. StepFun notes that `career_race` already awaits frames and
  that `race_world_car_selection` mostly steps the simulation directly.

Hosted result: the dispatched five-shard labs run on `5abeeb2`
(47971110805, Ubuntu x86-64) passed every extended shard (95 labs) and
the fast tier (118 labs). `race_world` took 70 s, `controller_input` 40 s
and `local_cup_rounds` 164 s, against 1,265 s for `local_cup_rounds` on
`80afa9f` (47931859364). The quarantine leg failed only on its two known
labs, `demonstration_corpus` and `learning_holdout`, as it is allowed to.
