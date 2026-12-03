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

## Independent review and repair

Both reviewers required changes on `e6a609f`. Mistral reproduced mirrored
lateral placement. GLM found many repeat recoveries as all seven rivals
became stuck near 399 m, plus rejection of valid road positions beyond a
four-metre projection limit. Both flagged ignored explicit AI overrides and
the missing rematch witness. Their original reports are in
`review/implementation/j24-runtime-e6a609f-glm-5-4.md` and
`review/implementation/j24-runtime-e6a609f-mistral-large-4.md`.

The repair uses the correct lateral basis, sizes the projection bound to
the authored road and keeps the flat hull above the measured footprint
relief. It applies explicit commands to any participant and uses the race
tick duration. The current lab covers lateral placement, an actual rematch,
a seven-metre projection and all rivals passing the previously blocked
section. It passed 42 checks and its deliberate failure control. The
slowest rival reached 549.52 m within 1,500 ticks. Invalid-world recoveries
fell from 202 to 8 with zero recovery travel. The run measured 5.793 ms p99
against the unchanged 4.0 ms budget. Full-course pacing, performance and
both rechecks of the repaired candidate are open. The smaller telemetry
and presentation differences in the GLM report remain follow-ups.
