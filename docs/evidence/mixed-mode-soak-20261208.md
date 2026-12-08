# Two-hour mixed-mode soak

The pinned Godot 4.7.2 macOS arm64 build ran source `d7e83ee` in one
headless process for 7,200.153 wall-clock seconds. The harness advanced
the real RaceWorld on physics frames using the production kinematic
backend and Dummy audio. It cycled courses and modes. Career always
used its actual menu handoff to Riviera. Local Exhibition used four
synthetic seats.

| Mode | Legs with verified throttle | Running ticks |
| --- | ---: | ---: |
| Practice | 10 | 88,222 |
| Quick Race | 10 | 64,926 |
| Career | 10 | 88,293 |
| Time Attack | 10 | 46,341 |
| Arcade Rush | 10 | 44,918 |
| Local Exhibition | 10 | 61,894 |

The process exited 0 after 405,314 simulated ticks including countdowns.
Every leg confirmed that throttle reached its active runtime on the first
running tick. Every scene was freed. The 60 post-free samples each had
one node and zero orphans. After the first 20 minutes, all 50 post-free
samples retained 154 resources. Godot static memory after warm-up
ranged from 132.54 to 133.80 MB. First- and second-half medians were
132.572 and 132.635 MB. The last sample was 132.757 MB. RSS medians
were 246,000 and 247,104 KiB, with higher second observations in
several small same-course samples. The engine reported no script
errors and the driver reported no stalls or input failures.

The test covers repeated mode entry, driving and scene teardown on that
source. Per-leg input checks were synthetic. The final release candidate
still needs its physical controller and playback checks and its own
endurance run. The small step changes in sampled memory are recorded
for comparison on that run.

The private user directory was checked before opening any scene.
The existing profile, backup and ghost canaries had identical hashes
after the soak. The harness, raw rows and extracted summary are in
`work/agents/resume-endurance/`.
