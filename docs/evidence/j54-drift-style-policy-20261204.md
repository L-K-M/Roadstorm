# Drift style scoring policy

The pure policy applies the existing surge qualification rules to signed
turn samples. Once a drift qualifies it earns one point every three
eligible 60 Hz ticks, up to 80 per turn per lap. Contact and reset clear
qualification while preserving previously earned points. The policy is
ready for the race simulation to supply authoritative zone and motion
samples. Live credits and the automatic exit surge remain open.

StepFun 5 Preview via Pi authored the policy and its focused tests. The
coordinator reproduced all 40 checks on pinned Godot 4.7.2 and verified
the deliberate failure returned exit 1. Coverage includes reverse
travel, false starts, airborne samples, reset/contact suppression,
independent lap/turn caps, the heading seam and copied-state replay.
