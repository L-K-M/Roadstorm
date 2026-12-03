# Player-cadence race check on all six courses

On pinned Godot `4.7.2.stable.official.ed1daf0bf`, a frozen `e7130bd`
snapshot plus the test passed 146 headless checks across 12 races. The source
snapshot plus the camera update passed 170 checks and saved 24 PNGs at
1280×720 on an Apple M4 Max with real GL Compatibility rendering. CameraLab
passed 186 checks and the deliberate negative. The windowed run eliminated
the engine's Camera3D interpolation warning by letting the camera follow
already interpolated visual poses once.

Sparrow and Longshot both reached the results screen on each course. Each
run sampled a synthetic W key for the first 60 racing ticks, used the lab
driver thereafter, and saw zero recoveries in the first 300 racing ticks.
All cars exceeded 25 m/s at tick 600. Longshot had one of seven AI finishers
on Canyon Voltage and zero on Stormpeak Finale within the standard deadline.
Every other course and car pair had seven AI finishers. These results keep
the pacing and full handling gates open.

A frozen `845cc440b66fded6b469d20a446bd8b2e936321b` control, before both
the progress and reward-car drag fixes, failed the recorded race checks.
Both cars recovered during the first 300 racing ticks. Longshot reached
4.288 m/s at tick 600 and recorded a DNF, with only Return to Menu available
and GRID still shown.

Run outputs and PNGs are under the ignored work directory for the active
implementation session. This suite covers the current kinematic scene flow
with reproducible controller commands. Split-screen, Jolt race throughput,
human driving feel and physical input still have separate checks.
