# Tutorial drift and reset progression

Base: `df1432a`. The tutorial previously accepted any non-GRIP phase as a
completed drift and had no handler for its recovery step, so a jump could
advance the drift prompt and a player could become stuck at recovery. It now
requires the ENTRY or SUSTAINED drift phase and advances recovery only after
that witnessed drift returns to GRIP. The recovery prompt describes the
measured outcome rather than claiming a specific reason for returning to grip.

A committed reset now re-baselines sampled speed and heading, so a reset cannot
count as braking or a turn. If reset occurs during recovery, the prompt returns
to drift initiation and requires a fresh drift; its completed-step count is
adjusted. A reset at the reset step still completes the tutorial, while skip
and replay retain their existing behavior.

The independent focused probe against the original code failed exactly three
expected assertions (airborne and recovery incorrectly count as drift; grip
cannot advance the recovery step) without engine errors. The candidate passed
the same probe. The real-scene UI lab with added assertions initially failed
four related checks; after the first fix it passed 149. A reviewer identified
reset-during-brake and reset-during-recovery cases: both new checks failed
before the reset fix, and all 151 passed afterward. A further six-step sequence
uses injected speed, heading and phase telemetry and the real committed-reset
signal. An additional scripted 200-tick drive uses committed DriveLab commands
to enter drift, return to grip and advance the tutorial to Reset. With the
original production code, this same drive reached grip but stayed at the
recovery prompt; the final lab reported nine failures. With the fix all 158
UI checks passed. This is an automated drive, not a human playtest. Skip, replay
and normal UI navigation are included. Logs are retained under
ignored `work/agents/resume-tutorial-recovery/`.

A fresh archive with the final candidate and driven test passed pinned Godot
4.7.2 strict import and seven discovered engine checks, including failure-exit
proofs. A final indentation-only correction followed that run; the focused UI
lab then executed the exact corrected source and all 158 checks passed. The
scratch project's name alone was changed to isolate Godot user data. Its final
run emitted the lab's intentional not-ready warning with no shutdown leak.
Earlier runs of the driven test and of the original code with new assertions
reported one AudioStreamWAV and one AudioStreamPlaybackWAV alive at shutdown;
other candidate and original-suite runs did not. The cause is not established,
and the intermittent warning remains open. No visual, audible, hardware-controller
or user-driven drift acceptance is claimed. The full tooling self-test suite
was not rerun for this focused change.

Reviewers observed that a low frame rate could miss a short drift phase when
sampling once per render frame; no cadence test was run. Returning to grip
can result from slowing or impact as well as steering release. These limits
remain open for integrated tutorial and handling acceptance.

Independent Mistral Large 4 and StepFun Step 5 reviews of the first candidate
confirmed the original faults. StepFun additionally identified reset-driven
false advances; its claim that 149 checks could not match the source was
incorrect: the original lab had 140 checks and the candidate added nine.
Mistral's scoped recheck accepted the corrected production code and identified
frame cadence and driven-test limitations; the supplemental committed-command
drive was added afterward. The StepFun recheck timed out, and an alternate
Z.ai GLM 5.3 Flash review returned a rate limit. The second final recheck was
waived under the user's instruction, not treated as passed. The two review
summaries are retained under `review/implementation/`.
