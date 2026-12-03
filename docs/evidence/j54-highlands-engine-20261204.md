# Engine levels and Highlands Cup

Highlands opponents now use the scheduled 1/0/0 preset. Engine levels
one and two multiply the stock acceleration curve by 1.03 and 1.06,
and the declared forward speed limits by 1.015 and 1.03. The applied
drive and surge stop at the new cap while existing over-cap momentum
coasts or brakes normally. A missing declared speed refuses an Engine
upgrade. Stock motor and replay identities keep the previous behavior.
The solo player's stock physics remain in use.

StepFun 5 Preview via Pi implemented the Engine-only adapter. The
coordinator reproduced both a one-tick throttle overshoot and partial
application with a missing cap, added the fixes and preserved the
current RaceWorld drift option. Loadout passed 79 checks, the expected
failure probe and all five mutants. Career persistence passed 133
checks. Replay passed 57 checks and the expected failure probe,
including a saved upgraded identity and a stock/upgraded mismatch.

The private `fb28b4f` source overlay passed all 73 normal menu Career
checks. It finished both Coastal rounds and then both Highlands
rounds on Alpine Switchback and Canyon Voltage. Both Highlands
classifications published once and the guaranteed Meridian award
survived reload. After completion, the menu made Skyline eligible and
explained why its Tires and Chassis preset is still unavailable.

Player Garage equipment, remaining upgrade effects, pacing calibration,
and final championship and learned-opponent gates remain open.
