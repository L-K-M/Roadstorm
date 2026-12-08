# Jolt standing-start timing probes

A stock balanced starter drove actual solo Jolt Practice from a
standing start on each course. The probe used the authored quarter
planes and committed cast segments to time all four sectors. It also
counted wall and car contact ticks across the lap.

The cautious Classic driver kept a 24 m/s cap on five courses. Riviera
used 21 m/s after the 24 m/s trial recorded 11 contact ticks. The
following attempts completed without wall or car contact ticks or
recoveries.

| Course | Four sectors in seconds | Lap in seconds |
| --- | --- | ---: |
| Alpine Switchback | 44.236154, 41.376920, 41.458698, 41.366874 | 168.438646 |
| Canyon Voltage | 44.751434, 43.098265, 43.312104, 42.993162 | 174.154965 |
| Emerald Rally | 38.931857, 37.177502, 37.139437, 37.225153 | 150.473949 |
| Metro Sunset | 41.987423, 40.537723, 40.181495, 40.411313 | 163.117954 |
| Riviera Run | 44.992307, 43.255102, 43.206732, 43.655100 | 175.109241 |
| Stormpeak Finale | 43.735912, 42.096776, 41.971290, 41.781788 | 169.585766 |

Five separate Riviera runs at 21 m/s reproduced the same four
microsecond times, each with zero contact ticks. The two initially
blocked courses needed different pacing for valid runs. Before the
cap, Alpine's final travel differed from the resolver by 7.667 mm.
Stormpeak's accepted endpoint overlapped static geometry. Both triggered
the existing recovery path.

These measurements establish a repeatable sector probe. The remaining
reference work includes the other stock cars, the final handling freeze
and measured mistake margins. The Arcade Rush catalog still uses its
existing reference set. The probes and logs are under
`work/agents/resume-jolt-arcade-rush-reference-probe/`.
