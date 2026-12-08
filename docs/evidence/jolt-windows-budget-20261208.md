# Windows 11 Jolt tick budget

Measured source `51924e4` using the official pinned 4.7.2 Standard engine.
The Windows engine ZIP was verified locally and on the host against the
[published SHA-512 list](https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/SHA512-SUMS.txt)
before extraction. The private source export was hash-checked on transfer.

The host was Windows 11 Pro build 26100 x64 on a Ryzen 7 5800X3D
(8 cores, 16 threads), with the Balanced power plan and reported CPU
load of 0–5% at the boundaries of the runs. The stage used an isolated
`APPDATA`, an imported project and session 0. Each course ran 1,500
logical ticks through the eight-car RaceWorld Jolt budget lab. The
second pass reversed course order. The lab was headless with fixed FPS.

| Course | First p99 (ms) | Second p99 (ms) |
| --- | ---: | ---: |
| Riviera Run | 10.276 | 10.250 |
| Alpine Switchback | 10.349 | 10.162 |
| Canyon Voltage | 10.235 | 10.282 |
| Emerald Rally | 10.601 | 10.710 |
| Metro Sunset | 10.136 | 11.704 |
| Stormpeak Finale | 10.081 | 10.142 |

All 12 runs completed and the two trace hashes for each course matched.
The 4 ms p99 physics target was exceeded on all 12. This measures the
scripted workload on one host. Rendered full laps, the three-lap
benchmark, physical input and production handling acceptance remain
open. Raw logs and the runner are in `work/agents/jolt-windows-budget/`.

## Riviera attribution

A separate profiled 1,500-tick run on the same Windows source matched
the unprofiled Riviera trace and final digest exactly. Whole-tick mean
was 8.525 ms and p99 was 10.256 ms. The backend step averaged 7.527 ms
with 9.310 ms p99. Audio averaged 0.676 ms with 0.790 ms p99.

| Backend phase | Mean (ms) | p99 (ms) |
| --- | ---: | ---: |
| Support probes | 0.734 | 0.822 |
| Route sweeps | 0.730 | 0.902 |
| Motor | 0.681 | 0.756 |
| Telemetry | 0.620 | 0.954 |
| Final motion plan | 0.603 | 0.862 |
| Pair resolver | 0.602 | 1.726 |

This profile attributes a scripted headless workload on one machine.
The phase percentiles describe separate distributions. Production Jolt
and the conditioned handling freeze for learning remain open.

## Release-template comparison

A diagnostic PCK built from the same source opened the budget lab as
its main scene. That private pack used the verified Windows executable
from the published dev.2 ZIP. The base build came from the original
player package. The diagnostic changes were limited to the entry point
and the pack's asset filter.

The release template completed 1,500 Riviera ticks with the same trace
and final digest as the editor. Its whole-tick mean was 6.655 ms, with
8.076 ms p99. The backend alone had a 7.320 ms p99. That leaves the
4 ms gate open on the measured release-template workload. The editor
and template both had profiling enabled, and the editor attribution
also timed its presentation segments. This comparison uses one profile
per executable and one course.

## Small optimization trials

Two isolated candidates used source `51924e4` with the same Windows
editor. Every 1,500-tick Riviera run passed with the original trace.

- Passing a static mask to the ground probe replaced two writes to the
  car body mask. In the interleaved base, candidate, candidate, base
  runs, support-phase means were 0.735, 0.727, 0.730 and 0.742 ms.
  Whole-tick p99 values were 10.335, 10.289, 10.416 and 10.384 ms.
  The macOS `support_ground_adapter` lab also passed on the candidate.
- Typing the hot Jolt step's simulation, driver and rule decision
  locals produced 10.206 ms p99 in one run. The repeatability limit
  of the nearby baselines leaves that small change inconclusive.

The trials remain in `work/agents/jolt-support-mask/` and
`work/agents/jolt-typed-tick/`. Neither changed the performance gate.

## Paired resolver and audio trial

On `d7e83ee`, two diagnostic PCKs ran with the same verified dev.2
Windows executable and the same 1,500-tick, eight-car Riviera workload.
The second PCK added an overlap rejection that preserves the existing
pair thresholds, plus a more selective audio admission sort that preserves
the existing voice order. All four runs used the same profiler. The Ryzen
7 5800X3D reported 5% CPU load before the trial and 2% afterward, with
the Balanced power plan. The diagnostic APPDATA was private.

| Run | Whole-tick mean (ms) | Whole-tick p99 (ms) | Pair-resolver mean (ms) |
| --- | ---: | ---: | ---: |
| Base | 6.732 | 8.276 | 0.468 |
| Candidate | 6.659 | 8.168 | 0.461 |
| Candidate | 6.651 | 8.174 | 0.458 |
| Base | 6.728 | 8.240 | 0.468 |

The trace SHA-256 was `f6b222bfae3b6a0b58121c9aec31d463f224060857e34753575e128ff1cdda86`
on all four runs and the final digests matched. Separate local checks
preserved the pair-test summaries and 60 seeded audio admission sequences.
The paired trial cannot isolate each change's whole-tick cost. Both
changes remain in scratch given the small measured gain and the 4 ms
target. This is headless timing and does not establish audible mix quality.
The script, pack hashes, exact candidates and logs are retained under
`work/agents/resume-windows-cost-abba/`, `work/agents/resume-pair-separation-cost/`
and `work/agents/resume-audio-admission-cost/`.

## Four-view lab on Windows

The Windows renderer could initialize OpenGL Compatibility on the RTX
4090, driver 621.47. The lab then tried to run the POSIX `ps` command.
The portable path reads resident working-set memory in KiB through
Windows PowerShell. The existing POSIX path reads RSS in the same unit.
A failed or invalid reading produces the existing missing-sample value.
External sampling time remains excluded from the frame intervals.

A Windows probe on the old lab printed an engine error and returned
`-1` for RSS. The same probe on the candidate returned 218,456 KiB
without that error. The candidate also bounds zero-progress scene
replay at 121 consecutive frames. A test that holds tick 0 indefinitely
on the old lab exits with the expected stall diagnostic on the
candidate. The focused test passed on Windows and in the pinned macOS
CI driver, including both deliberate failing-process checks.

On Windows, the patched lab completed a 60-frame Riviera scene with
four views and shadows on at tick 120 and again at tick 420 after the
local race started. The frame intervals were 4.036 ms and 4.326 ms
p99. Both runs use a frozen pose, dummy audio and Windows SSH session 0.
The warm lap, three timed laps, visible desktop and physical controls
remain unverified by this run.

## Review

The reviewed lab/test patch has SHA-256
`c49ac6a66b23ecf82a1ed17b4436c5cdfef3971c83c6306c5da562e662459405`
on `17e9af6e0416b0fde6edf4b3e0c1f4d369ee8caf`. The lab's inputs match
the corresponding files on the Windows measurement source
`51924e45fe7f39d2b8218f4a0dbae98d1c9f91b6`. Both independent
reviewers passed the scoped patch.

- [StepFun Step 5](../../review/implementation/jolt-windows-budget-step-5-20261208.md)
- [Mistral Large 4](../../review/implementation/jolt-windows-budget-mistral-large-4-20261208.md)

Mistral's optional progress-output suppression is deferred. The focused
Windows query returned clean numeric stdout, and the PowerShell progress
record in the comparison log came from the outer runner's stderr. The
stall path returns before the scene-reached memory sample.

## Clear translation probe

A private diagnostic tested an expanded-hull clearance check before
the original per-segment casts. On six 1,500-tick course runs, no
translation reached the initial four-segment cutoff. A three-segment
Riviera diagnostic certified 15,218 plans with zero disagreements.
Its guard issued 46,672 queries, while the certified plans had 45,654
original casts to remove.

A separate two-query candidate checked that the original rounded
segments fit inside an expanded straight sweep. It retained the
original commit and rotated endpoint checks. The motion and
post-commit suites passed 445 and 56 checks respectively. The same
verified Windows release executable ran the exact diagnostic base
and candidate packs in baseline/candidate/candidate/baseline order.

| Cell | Mean (ms) | p99 (ms) |
| --- | ---: | ---: |
| Baseline 1 | 6.668 | 8.089 |
| Candidate 1 | 6.595 | 7.986 |
| Candidate 2 | 6.598 | 8.056 |
| Baseline 2 | 6.655 | 8.139 |

All traces and final digests matched. Mean savings were about
0.065 ms. The candidate remains private. The 4 ms target remains
open. The query counts, candidate, pack hashes and Windows cleanup
proof are under `work/agents/resume-jolt-clear-sweep-cost/`.

## Current release-template calibration

At source `4c4a56a`, the same verified Windows release executable ran
a fresh private diagnostic PCK, with the budget lab as the entry
scene. Only the entry seam and the pack filter were changed. The
Ryzen 7 5800X3D used the Balanced power plan. Every trial completed
1,500 committed ticks with eight racers. On Riviera, the profiler
was off, on, on, off across four separate launches.

| Course or repetition | Profiler | Mean (ms) | p99 (ms) |
| --- | --- | ---: | ---: |
| Riviera 1 | Off | 6.621 | 8.057 |
| Riviera 2 | On | 6.682 | 8.105 |
| Riviera 3 | On | 6.674 | 8.090 |
| Riviera 4 | Off | 6.603 | 7.999 |
| Alpine Switchback | Off | 6.635 | 8.001 |
| Canyon Voltage | Off | 6.548 | 8.009 |
| Emerald Rally | Off | 6.858 | 8.221 |
| Metro Sunset | Off | 6.615 | 7.841 |
| Stormpeak Finale | Off | 6.522 | 7.910 |

The four Riviera runs had the same trace SHA-256 and final digest.
Profiling added about 0.066 ms to the paired means. All six courses
still exceeded the 4 ms p99 target without it. This calibration
measures fixed-step scripted gameplay on one Windows host. Rendered
production pacing and the handling freeze remain open.

A separate macOS observer counted a potential redundant endpoint
query when a nonempty final travel plan had zero correction and a
byte-identical correction basis. The six 1,500-tick course runs
observed 477–1,078 opportunities per course, or about 0.32–0.72
queries per tick. The observer skipped no queries and changed no
published code. The calibration, observer and logs are under
`work/agents/resume-jolt-production-budget-next/`.
