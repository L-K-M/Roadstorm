# Optional Jolt RaceWorld runtime evidence

The candidate enables the Jolt backend only through an explicit RaceWorld
mode. A normal Quick Race remains kinematic. Both modes use the same
RaceState and controls. Jolt installs the baked track colliders and
resolves the shared motion tick before committing legal gate progress.
Rematch rebuilds the backend from the same initial state. The replay
writer explicitly refuses Jolt while it supports kinematic state only.

The pinned-engine runtime lab ran 1,500 sequential eight-car ticks and
passed 30 checks, including static walls, car contact, rematch, airborne
controls and no forward progress from a recovery. The deliberate control
exited 1 and the project scan passed. In the final local run p99 was
5.076 ms against a 4.0 ms threshold. The run observed 202 invalid-world
recoveries across the eight cars. One preceding run reached 4.535 ms.
The motion tick suite passed 442 checks, the kinematic replay suite passed
51 and the RaceWorld suite passed 204. The RaceWorld teardown logged the
same 20 leaked ObjectDB instances in the baseline and candidate.

This is an opt-in runtime experiment. The eight-car performance budget,
recovery frequency, full-course pacing, renderer timing and the production
backend decision remain open. M4B training stays blocked.

Runner and output: `tools/race_backend_runtime_lab/run_validation.sh`
and `work/agents/continuation-20261203/j24-coordinator-runtime/final-runner.log`.
