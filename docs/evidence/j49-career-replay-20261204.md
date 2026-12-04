# Career cup replay

Candidate source used `5a8467e` plus the replay changes. The Career menu
requires a second activation before restarting a completed cup. A restart
keeps its best completion and previously earned cars. Finishing a better cup
can award a newly earned car. A prior event result cannot advance the replay
or pay credits again.

Godot `4.7.2.stable.official.ed1daf0bf` passed the isolated Career rules and
save suite (158 checks) and the isolated main menu through RaceWorld and back
suite (74 checks). The rules suite reopens a saved replay, exercises a
legacy completion, and retains Highlands completion and the Meridian when
restarting Coastal. Three additional checks failed against the initial
implementation and passed after the schema fixes. Those checks cover the
higher cup prerequisite, an empty archived legacy completion, and an event
token shared across current and archived results.

The real race fixture uses each cup's declared AI upgrade levels. It verifies
Coastal and Highlands. Skyline and Storm Tour still require the Chassis
handling effect.
