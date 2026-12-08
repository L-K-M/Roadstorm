# Arcade playability pass

The race start shows 3, 2, 1 and GO from the committed race clock. A
four-way race shares the signal above the split. The signal hides while
paused and clears 36 ticks after GO.

The speed HUD reads each seat's committed drift phase and measured slip.
Solo style scoring shows qualification and earned points beside speed.
The forward chase views ease their aim toward the slide, with yaw
limited to 10 degrees and no change to camera position, horizon or FOV.
Hood and rear views keep their standard aim.

A solo Quick Race result offers the next catalog course with the same
driver and event options. The transition recomputes the safety reference
for the new track. The previous event still owns its reward and save.

## Verification

- The old layout fixture with the new checks failed at the missing start
  signal. The candidate passed 27 race HUD and timing checks.
- The speed and camera component labs passed 426 and 212 checks.
- The pending-result integration suite passed 152 checks, including a
  blocked transition on a failed save, wrapping Stormpeak to Riviera, a
  fresh saved event identity and no repeat credit publication. Controller
  acceptance in this suite used synthetic joypad events.
- A scripted driver on macOS finished the native-rendered Riviera race in
  1:54.833 with 21 style points. Enter on the focused result button started
  Alpine Switchback with the same car, lap count and difficulty. The
  rendered checks covered a 960×540 race and results screen and the
  1280×800 start signal in solo and four-way racing.
- Four paired 1,200-tick traces matched the baseline. They covered solo
  and two-seat input on the kinematic and Jolt backends.
- The standard fast tier passed all 121 labs. The tooling self-test
  passed all 345 cases. The optional strict warning gate surfaced a
  Jolt drift fixture shutdown warning on the candidate and baseline.
- Both candidate desktop exports passed their package inventory checks.
  The same compiled binaries and the new sidecars booted to the menu
  headlessly on Woody and Steam Deck in isolated user-data directories.

## Independent checkpoint

Both reviewers passed the exact code patch
`5fb036e6418138e324ce4d3ab69a241dc18c1992530b3e0d959a0f0c9f600a90`
over `e906c84`. Mistral Large 4 used Vibe after the requested DeepSeek route
fell back. StepFun Step 3.7 Flash used OpenCode. Both inspected code. The
coordinator ran the rendered and engine verification. Integration trimmed
a trailing blank line in the HUD layout test.

- [Mistral Large 4](../../review/implementation/arcade-playability-mistral-large-4-20261208.md)
- [StepFun Step 3.7 Flash](../../review/implementation/arcade-playability-step-3.7-flash-20261208.md)

The next-course action uses the same profile binding as a launch from
the main menu. The local status loop updates its seat labels during the
countdown, and every results-button rebuild focuses the next-course
action when available. The other notes concerned internal names and
comments. The reviewed behavior was retained.
