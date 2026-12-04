# Reuse the accepted grounded Classic command in Jolt

A successful grounded Classic plan already followed that tick's
intent and observation. The optional Jolt backend reuses the planned
command on that path. The separate follower still handles every
non-replan tick, airborne observation and unsuccessful plan. The
same player override applies after planning.

Four interleaved 1,500-tick actual eight-car runs on the Apple M4 Max
passed all 54 runtime checks per run. The witness hash over committed
positions, headings, velocities, grounded state, recovery counts,
ordered gates, and inputs matched in every run.

| Run | Baseline p99 | Candidate p99 |
| --- | ---: | ---: |
| First pair | 5.782 ms | 5.376 ms |
| Reverse pair | 5.633 ms | 5.256 ms |

The baseline was frozen at `eacf154` and each copy had its own import
cache. The witness ran outside the timer. Both candidate runs exceed
the 4.0 ms gate, and the optional backend remains out of the standard
races. These measurements cover one scripted scenario on this Mac.
