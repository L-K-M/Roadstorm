# Stock Local Cup races

The local lobby can now start all four stock cup schedules with two to
four ready slots and Classic opponents. RaceWorld drives and classifies the
actual round, then returns to the lobby with the same room and scores.
Player car changes reach the next round. An active cup refuses roster
additions, generic slot removal and a switch to Exhibition.

StepFun 5 Preview via Pi authored the initial integration. The coordinator
corrected the returned lobby's mode, roster input reuse, round binding,
generic AI visual fallback and result actions. The pinned Godot 4.7.2
full Coastal Cup run passed 45 checks across two three-lap races. It
exercised the joined keyboard and simulated pad seats, verified that the
keyboard-driven seat finished each round and matched cumulative standings
to actual classifications. Exhibition passed 155 adjacent checks. The
final combined source with Alpine scenery passed 47 transition and UI
checks using an explicitly shortened safety cap. Two action-label checks
failed before the results-screen correction. Local Cup result eligibility
excludes profile rewards.

Run the full race test on a private imported snapshot with
`godot --headless --fixed-fps 60 --script res://tools/local_cup_lab/validate_local_cup_rounds.gd`.
The shortened diagnostic is retained with the work evidence, outside the
game source. Team withdrawal, replacement input, Garage snapshot and
physical controllers remain open.
