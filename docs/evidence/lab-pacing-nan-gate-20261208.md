# Race lab pacing and course source numeric checks

Seven labs need RaceWorld to stay on the grid through setup. Five
step the race manually afterward. The Riviera landmarks and guest
binding labs inspect setup state. Disabling physics processing before adding the node did not keep it disabled through
Godot's ready notification. Each lab now disables it immediately after
adding the node and checks that setup advanced zero race ticks. The
organic terrain lab uses live physics frames and keeps its existing setup.

On the pinned Godot 4.7.2 editor, instrumentation of `9bc30e8` recorded
two setup ticks at fixed 60 fps and nine without a fixed render rate in
the cosmetics integration lab. The corrected order records zero in both
modes. With cosmetics enabled, the race trace prefixes changed from
`7b75e0fd271e` and `b4060ea8c84e` to `5e3a244f052b` in both modes.
The seven modified labs passed with the corrected order and failed
their new setup assertions when the old order was restored. The
cosmetics integration lab was also checked with cosmetics disabled.
The guest binding ordering check was exercised without a fixed frame
rate. The raw control and candidate logs are in the ignored
`work/agents/labfix/out/` trees (`A` base, `B` corrected, `C` mutant).

The Python course source gate also refused widths outside 9 to 20 m and
bank angles outside ±12 degrees, but NaN passed the bank comparison
and a boolean could serve as a bank angle. Bank, width and vector
components now require a number in the finite float range. The negative
controls cover NaN bank and width and a 401-digit coordinate that would
otherwise overflow a float conversion. All six course sources pass.

StepFun step-5 and Mistral Large 4 independently passed the checkpoint
on the same ten-file change. StepFun's wording finding about the two
setup-only labs was applied above. The RaceWorld lab reports a setup
failure via its existing failure path before writing the successful-run
settle summary, so Mistral's report-format note needed no code change.

[StepFun review](../../review/implementation/lab-pacing-step-20261208.md)
and [Mistral review](../../review/implementation/lab-pacing-mistral-20261208.md).

The coordinator applied the reviewed change over `60c5033`. All seven
modified labs passed at fixed 60 fps, each with a separate Godot user
directory, and the source gate passed on all six courses. The earlier
fixed and free render-rate matrix covers the `9bc30e8` source.
