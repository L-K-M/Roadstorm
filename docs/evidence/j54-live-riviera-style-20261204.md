# Live Riviera drift scoring

Riviera Quick Race and Career start each kinematic attempt with one style
state for the solo human. The state samples committed travel, authored
turn direction, drift phase, and the car's signed slip. Rule refusals,
off-road travel, recovery, immunity, and nearby traffic suppress a drift
attempt. The traffic check uses the existing proximity witness. It is not
a physical impact measurement.

The HUD shows earned style points. The existing solo payout consumes
those points on a classified finish. The attempt is reset through the
normal race lifecycle. Race initialization and replay identities remain
compatible with prior snapshots.

## Verification on the a78abbf overlay

- With the pinned engine, `tools/riviera_style_lab/run_validation.sh`
  passed 211 fixed-tick and reward checks and six checks through a
  normal eight-entrant RaceWorld. The same scene refused two style
  assertions when activation incorrectly required a one-entrant grid.
- The one-car production Sparrow completed the canonical 3,600.027 m
  Riviera circuit in 7,263 race ticks. Four handbrake inputs yielded 18
  points at up to 23.54 degrees of slip, with four recoveries. An
  identical command trace without scoring produced the same committed
  station, lateral position, speed, slip, drift phase and classification.
- The earned points convert to one style credit before lap scaling.
  A separate reward fixture verified 50 points pay 268 total credits
  for eighth in a one-lap event, with no second payment for the same
  event and no reward on DNF. The scripted drive did not write a profile.
- The existing race replay validator passed all 57 checks on this overlay.

The drive is a deterministic single-racer witness. Real traffic limits,
human pad play, style zones on the other courses, and drift-exit surge
remain open.
