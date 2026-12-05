# Jolt curriculum placement diagnostic

This development lab measures the existing curriculum's logical arrangement
against real Jolt bodies. It does not change production placement, connect the
training host, run training, or establish backend parity or release readiness.

On the tested straight Riviera section, arranging the logical cars after body
setup advanced no ticks and moved no Jolt bodies. The off-line recovery request
was 7.4 m lateral, or 0.8 m beyond the 6.6 m legal corridor. Production
`place_on_route` clamped the hull center to 7.1 m; route projection measured
7.0994 m, about 0.3006 m short of the request. Two in-corridor controls matched
within the lab's 0.01 m tolerance. Each of the four short cases used eight
real bodies and one 12-tick decision. The repeated off-line case is not an
independent station sample.

The bridge fixture is an open 1,000 m course slice sampled at 4 m; the baked
collision scene is the complete closed course sampled at 2 m. Their center,
heading and width agree at the 251 shared sample stations checked, but this
does not establish equality between samples or beyond the slice. Banked roads,
other stations, mirrored requests, complete episodes and gameplay effects
remain unverified. The lab does not use `JoltTrainingHost`.

## Validation and review

On a private source export based on `4ccfa00`, pinned Godot
`4.7.2.stable.official.ed1daf0bf` passed 107 positive checks. The deliberate
logical-only control produced exactly four intended failures, and the runner
accepted that expected failure; the positive and negative source manifests
matched and neither engine log contained script or load errors. The final
runner's fake-engine suite passed its version, malfunction, overwrite, path
and staging-exclusion controls. The coordinator reproduced `.git`, `.env` and
local tool-directory inclusion before the exclusions and verified their
absence afterward. A separate interruption control terminated a fake engine
and child, removed the owned stage and prevented continuation.

Independent candidate reviews by [GLM 5.3 Flash](../../review/implementation/jolt-scenario-glm-20261205.md)
and [Mistral Large 4](../../review/implementation/jolt-scenario-mistral-20261205.md)
reproduced the real-Jolt checks. The first identified additional ignored files
that needed excluding. The second reviewer overrode `HOME` despite being told
not to; the coordinator's final checks used private scratch without changing
`HOME`. Both original reports have model or environment corrections noted in
their headers. After the runner fix, scoped rechecks by
[GLM 5.3 Flash](../../review/implementation/jolt-scenario-final-glm-20261205.md)
and [ERNIE 5.5 Flash Preview](../../review/implementation/jolt-scenario-final-ernie-20261205.md)
passed the fake-engine gates. The only subsequent change was README wording to
describe the signal behavior accurately, followed by the final real-Jolt runs.
These are diagnostic reviews, not milestone acceptance.

The final executable inputs are:

| File | SHA-256 |
| --- | --- |
| `tools/jolt_scenario_probe/jolt_scenario_probe.gd` | `7ae21f4410e49ace48a5174a32a288bf638180b473ad479b9cdab1c1f4dec3f4` |
| `tools/jolt_scenario_probe/validate_jolt_scenario_probe.gd` | `2488a9130eadf3247b6c6404404dc1e5dece55792c3ba547f33487b0a78c1c77` |
| `tools/jolt_scenario_probe/run_validation.sh` | `3420eb7306cca70280188112a449d22d67681b328bc810c7dde31117ae015060` |
| `tools/jolt_scenario_probe/test_runner.sh` | `ded69d25fb83489e274bd210d166da7c42fdd60102342b95e15c2c50526136aa` |
| `tools/jolt_scenario_probe/README.md` | `30afa13ef2222bef8cd9ed72f408a7ed48e439b9049e11cd88e231b5bbb285e3` |

The source-freeze runner requires a private stage parent outside its selected
source tree. Its platform commands include `timeout`; the signal check covered
TERM on this macOS host, not every platform or signal. Captured error and
negative-control runs remain distinct from the passing evidence.

The coordinator also ran `scripts/build.sh -- --strict-warnings` on a fresh
`4ccfa00` source export with the final diagnostic files. Import, settings,
resource/script scan, tooling self-tests, all seven engine checks and the
failure-exit proofs passed.
The strict build's signaled-export self-test also left an orphaned timeout
watchdog and its `sleep 300` child after the build reported success. The
coordinator terminated those owned processes. The build result above records
the test assertions, not complete subprocess cleanup; the watchdog behavior
is under separate investigation.
A fresh archive of committed source `1a3e914` subsequently reproduced the
107-check positive run and the four intended negative-control failures.
