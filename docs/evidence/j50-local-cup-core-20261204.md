# Local Cup rules and session binding

The in-memory session uses the same four schedules and standings rules
as solo Career. It freezes eight entrants, stock loaners, a difficulty,
and a seed. It preserves each entrant's points when a human withdraws
and the next event switches the slot to AI. A classified DNF keeps the
human in the session. A completed event can be read or submitted again
without awarding additional points. Each room has distinct event tokens
even when two rooms choose the same seed. Each result remains bound to
its scheduled course.

StepFun 5 Preview via Pi implemented the core at base `7a97be6`.
The coordinator added opposing controls and confirmed four failures on
the worker version, then repaired room, result-course, participant-count
and device binding. The adjusted headless suite runs all four schedules
to completion for each of two, three and four human slots. It also
covers Classic Only, the two mixed-family roster slots, fixed identities,
stock-only car changes, ordinary DNF, withdrawal, snapshots and invalid
or repeated reports. It passed 879 checks on pinned Godot 4.7.2.

Run the focused rules against an isolated imported source snapshot.

```sh
godot --headless --path "$snapshot" \
  --script res://tools/local_cup_lab/validate_local_cup.gd
```

These checks exercise the rules and local lifecycle values. The lobby
and RaceWorld handoff, between-round continuation, Garage snapshot and
physical controller checks remain open. The mixed-family data alone
provides no learned inference evidence.
