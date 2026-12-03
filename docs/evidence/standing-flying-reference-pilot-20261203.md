# Riviera standing and flying reference pilot

This pilot exercised the ordinary kinematic motor and committed timing
paths from a private source archive using pinned Godot 4.7.2. The
controller uses only track geometry, a speed envelope and its own
car state. It corrects position and heading in the transported road
frame. Projecting a world turn bearing into the control input also
steered through turns the kinematic frame already traverses. Removing
that duplicated steering brought the clean Comet flying time from the
earlier 450.63 s slow-control test to 115.72 s.

| Mode | Stock car | Clean attempts | Median |
| --- | --- | ---: | ---: |
| Time Attack flying | Comet | 5/5 | 115.723963 s |
| Time Attack flying | Sparrow | 5/5 | 116.800658 s |
| Arcade Rush standing | Comet | 5/5 | 118.993914 s |
| Arcade Rush standing | Sparrow | 5/5 | 120.191539 s |

All four series retain their warm-up and five fixed-seed attempts.
The repeats matched within each series. Two forced full-lock attempts
were rejected and kept in the capture. Removing one retained attempt
failed the evidence validator.

The standing runs started at the seam at 0 m/s. Comet's quarter splits
were 34.656511, 26.565712, 25.522965 and 32.248726 seconds. Sparrow's
were 35.080768, 26.902528, 25.739301 and 32.468942 seconds. The standing
timer used a development-only allowance to measure clean crossings.
The race did not use those splits as a target pace.

The archive runner, raw attempts, timestamps, speed samples and hashes
are available under
`work/agents/continuation-20261203/reference-pilot-route-local/final/`.
Run the committed harness with
`tools/reference_lap_lab/run.sh work/reference-laps`.
Production medal and timer tables require broader car/course coverage,
authored gate choices, final handling and measured mistake margins.
