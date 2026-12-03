# RaceReplay CLI validation evidence (2026-12-03)

## Scope

Bounded production capture/verify CLI for the committed `roadstorm.race_replay.v1` format. Replay remains `route_local_kinematic_initial_state`: no Jolt contacts, no mid-race physics restore, and no cross-engine determinism claim. No RaceReplay schema or simulation behavior changed. This is not M4.5 or M4B acceptance evidence.

Frozen source SHA: `689b33d4c2f542672e60170e3544a58c94a71595`.
Engine: Godot `4.7.2.stable.official.ed1daf0bf`.

## Fixes

- Parse Godot's actual `OS.get_cmdline_user_args()` output. The engine removes `--` from both command-line accessors, so looking for that separator in `get_cmdline_args()` discarded every user argument.
- Support both `--name=value` and `--name value` for `--replay-output`, `--replay-input`, and `--identity-file`. Refuse missing values, empty values, repeated options, unknown options, and extra positional arguments.
- Track a global `exit_code`, defaulting to usage 65. Success and replay refusals set it explicitly. Parser refusals quit with the emitted refusal code because this engine build can ignore the global value on that early return.
- Write runner output to a private file before moving it to `runner.log`, avoiding truncation when `cat` reads and writes the same path.
- Resolve the repository with `git rev-parse --show-toplevel`, archive that root, normalize the stage root, extract a private archive, and reject a missing `project.godot`. Applied to the CLI and seeded-race runners.

## Final CLI validation

Command:

```sh
tools/race_replay_cli/run_validation.sh \
  --output work/agents/abaa1369-10ae-4c3f-9954-d9a9a6054e01/validation \
  --timeout 600 --keep-scratch
```

Result: exit 0, `pass: true`, 122/122 checks. Artifacts are in `work/agents/abaa1369-10ae-4c3f-9954-d9a9a6054e01/validation/`; scratch was removed after the run.

- Two independent captures were byte-identical: 13,517 bytes, SHA-256 `bdf6067f100cb4b658579b585affb0db76c5cf52befb50947faf1b213468d781`.
- Fresh restore matched expected and actual final digest: `21e941fb06f9f4d55be988edbea54f8435a58cd17b5a179da36472e0d1c68acc`.
- Independent Python canonical sealing matched the capture's record digest after integral-float normalization and sorted compact JSON serialization.
- Verification output matched the emitted JSON result.
- Every refusal below produced no new output, left existing output unchanged, and left no `*.tmp.*` files.
- GNU timeout's one-second capture probe returned 124 before any JSON result or output file.

| Probe | Expected and actual code | Name |
| --- | --- | --- |
| Corrupted record hash | 3 | bad_hash |
| Unsupported schema | 2 | bad_schema |
| Resealed wrong final digest | 9 | digest_mismatch |
| Malformed record shape | 4 | bad_shape |
| Malformed override command | 6 | bad_override |
| Unknown override participant | 6 | bad_override |
| Source identity mismatch | 7 | identity_mismatch |
| Recipe identity mismatch | 7 | identity_mismatch |
| Oversized input | 10 | too_large |
| Malformed JSON | 1 | bad_record |
| Malformed identity file | 4 | bad_shape |
| Empty recipe identity map | 4 | bad_shape |
| Missing, empty, repeated, unknown, or extra parser arguments | 65 | cli_error |
| Output path in missing directory | 64 | cli_error |
| Timeout | 124 | external timeout, no CLI result |

Parser-positive checks exercised all three options in both spellings, mixed spellings, and option ordering. Capture and verify successes returned 0. Refusal process status matched the emitted code.

## Nested-export validation

A separate checkout-shaped directory was produced with `git archive HEAD | tar -x` under `work/tmp/replay-nested.sajEfM`. Because the replay CLI is still uncommitted, the owned tooling and replay implementation were copied into that fixture before invoking the runner. No Git mutation was performed.

```sh
tools/race_replay_cli/run_validation.sh \
  --project work/tmp/replay-nested.sajEfM \
  --output work/agents/abaa1369-10ae-4c3f-9954-d9a9a6054e01/nested-validation \
  --timeout 600
```

Result: exit 0, `pass: true`, 122/122 checks at the same source SHA. The fixture and generated scratch were removed afterward.

## Related labs

- `tools/race_replay_lab/run_validation.sh`: exit 0, 38/38 checks, 9/9 cases, expected failure-probe code 3.
- `tools/seeded_race_lab/run_validation.sh --seeds 10`: exit 0, expected failure-probe code 3.
- A nested-export seeded-lab retry reached the 600-second runner timeout and was terminated; it is not counted as a pass. The non-nested seeded lab and the nested CLI runner passed. This does not change the route-local limitations above.

## Limitations

The CLI validates deterministic capture and fresh reconstruction from committed initial state. It does not establish Jolt contact replay, mid-race physics restoration, other-engine determinism, release readiness, M4.5 acceptance, or M4B acceptance. Identity files are a bounded test hook containing plain expected identities, never executable content or simulation objects.
