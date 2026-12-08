# Audio drain at headless test exit

Local `ci.sh all` on `0bee22d` passed 53 checks and 345 tooling
cases. Five fixture processes reported ObjectDB leak warnings during
engine shutdown. In the verbose seat-settings rerun, the retained
instances were polyphonic and WAV audio playbacks and WAV streams.
Immediate fixture frees still produced warnings in three focused tests.

The five tests now exit through the existing `AppQuit` audio drain.
They keep their scene teardown sequence and exit codes. The same
engine ran each repaired fixture with zero warning lines.

| Fixture | Passed checks |
| --- | ---: |
| Stability assist isolation | 41 |
| Course spectacles | 100 |
| Jolt recovery anchor setback | 16 |
| RaceWorld seat settings | 61 |
| Solo HUD layout | 20 |

The canonical baseline, verbose engine output and focused logs are
retained under `work/agents/resume-canonical-ci/` and
`work/agents/resume-test-shutdown-warnings/`.
