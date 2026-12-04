# Local Cup race withdrawal

While a Local Cup race is paused, a connected player can request and
confirm their own withdrawal. The current host can confirm withdrawal
of a disconnected seat. The request binds the named seat and the acting
device through both confirmations. Resuming clears the pending choice.

The race classifies that entrant DNF. The cup refuses a conflicting
finish receipt, retains earlier points, and converts the same entrant
and car to Classic AI when it accepts the round. The following lobby
reserves controls and viewports for the remaining humans. The last
withdrawal ends the current event without scoring, and the room clears
when the players return to the main menu.

## Verification

- Pinned Godot passed 913 Local Cup rule checks, including refused
  contradictory classifications, host succession, and preservation
  of earlier standings.
- The focused `validate_local_cup_withdrawal.gd` passed 34 checks and
  exited cleanly. A three-lap Riviera round used actual fixed-tick
  controls and race classification. The test covered a refused
  connected-rival withdrawal, explicit confirmation, zero points for
  the withdrawn seat, a finish for the remaining human, the next
  real Emerald grid with the fixed AI replacement, and return to the
  main menu after the last human withdrew.
- The adjacent lobby, Exhibition and solo-style scenarios passed
  107, 155 and six checks respectively. The accelerated withdrawal
  driver yields periodically to Godot's scene callbacks and sends
  neutral input before applying throttle after a pause.

These runs use scripted input. Hardware pad and replacement-device
testing remain open, along with Garage mode for Local Cup.
