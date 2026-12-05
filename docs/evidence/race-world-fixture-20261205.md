# RaceWorld configured-entry fixture

The configured-event lab requested a Garage Quick Race without binding a saved
profile. On the pinned engine, the original `6935d82` fixture produced a Solo
Garage profile error followed by a nil-flow script error. The aborted case was
absent from the summary, which misleadingly reported zero failed checks.

The fixture now uses Stock for its configured-event and profile-identity
checks. It records a failed case and returns if scene setup fails. A separate
probe deliberately requests Garage without a profile, verifies that the
expected failure is recorded, and then verifies the Stock case's 12 checks.
That probe intentionally logs one Solo Garage setup error; any script error or
additional engine error is a failure. Run it from an imported scratch project:

```sh
godot --headless --fixed-fps 60 --path /path/to/scratch --script res://tools/race_world_lab/configured_entry_probe.gd
```

The final Stock fixture and guard passed the broader RaceWorld lab with 205
checks and no script errors; that run reported 20 leaked ObjectDB instances at
exit. The focused probe also reported an exit leak warning.
The separate real-menu Garage integration lab passed 76 checks, preserving
coverage of bound-profile tuning and persistence. Tests used isolated project
names and pinned Godot on macOS; they do not establish release acceptance.

Independent [Mistral](../../review/implementation/race-world-fixture-mistral-20261205.md)
and [Step](../../review/implementation/race-world-fixture-step-20261205.md)
reviews supported the fixture correction; a [scoped Step recheck](../../review/implementation/race-world-fixture-guard-step-20261205.md)
covered the guard. The first baseline run was interrupted before reaching the
fixture, as the Step review notes. A later complete baseline run produced the
errors above. The Mistral review's suggestion to use the existing shell runner
was not followed: that runner overrides `HOME`, so the checks were run directly
in private projects instead. The guard probe now also checks the failure's
Garage diagnostic, addressing the scoped review's nonblocking observation.
