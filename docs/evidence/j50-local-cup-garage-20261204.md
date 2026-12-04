# Local Cup Garage

Local Cup offers Stock and Garage before the first round. Stock keeps
the twelve loaners. Garage takes the selected saved profile's unlocked
cars and equipped upgrades and paint. The eight entrants share the
same configuration for a given car. The cup owns that snapshot until
it ends, including when a human switches to another unlocked car
between rounds. Local Cup grants no credits or Career awards.

Validated in an isolated checkout with Godot 4.7.2:

- Garage snapshot rules passed 159 checks across two, three and four
  human slots. Stock Local Cup rules passed 914 checks with their
  original event and snapshot shape.
- The real two-slot Coastal Garage Cup passed 88 checks. The keyboard
  participant finished three laps at Riviera and Emerald. Both races
  submitted actual classifications and returned to the lobby. Tests
  checked every entrant's motor and paint in both races, including a
  between-round car switch after replacing the selected profile
  snapshot with a different valid profile.
- Lobby routing passed 107 checks. The live Stock withdrawal
  regression passed 34 checks. The Garage drive and these focused
  regressions exited without engine errors or leak warnings.

The live harness feeds deterministic keyboard and synthetic gamepad
samples through the normal control path. This establishes functional
coverage for three saved configurations with Engine and Tires levels
under the kinematic backend. Physical devices, four-human driving and
Chassis effects remain outside this evidence. Local Cup uses Classic
opponents and the existing fixed Rookie difficulty.
