# Game-flow state evidence (2026-12-03)

## Scope

Bounded M5.3 single-player game-flow component for job
`7846578c-754b-4a94-89eb-5f57f06ee06c`. This is a pure deterministic controller,
not UI wiring, a playable tutorial, a save round trip, full M5.3 acceptance or
M6.4 reward acknowledgement.

## Implementation

`src/presentation/game_flow.gd` models states, events, readiness, outcomes and
refusals with enums. It implements menu, join, profile/car selection, explicit
readiness, race start, completed-result submission, rematch and return to menu.
All validation precedes mutation. Invalid and out-of-order events return an
actionable refusal with `changed: false` and leave the snapshot unchanged.

Accepted results are copied into private state and returned as deep copies.
Rematch increments the deterministic attempt identity, clears the active
accepted result and retains the selected profile/car. Pre-race cancellation and
post-start abandonment return to the menu with `CANCELLED` and `ABANDONED`
outcomes respectively; neither creates an accepted result or awards completion.

## Exact final commands and results

Working directory: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`.

```sh
sh -n tools/game_flow_lab/run_validation.sh
```

Result: exit 0, no output.

```sh
tools/game_flow_lab/run_validation.sh --timeout 120 \
  --log work/agents/7846578c-754b-4a94-89eb-5f57f06ee06c/game-flow-validator.log
```

Result: exit 0.

- Engine: `4.7.2.stable.official.ed1daf0bf`.
- Engine hash: `ed1daf0bf001b61586d9930840f2f1394092c079`.
- Validator: 13 cases, 487 checks, 0 failed checks.
- Summary: `{"cases":13,"checks":487,"checks_failed":0,"pass":true,"schema":"roadstorm.game_flow_lab.summary.v1"}`.
- Deliberate failure control: 2 checks, 1 deliberate failure, exit 1 as
  required. Its summary reported `"pass":false` and 1 failed check.
- No `ERROR`, `SCRIPT ERROR`, `FATAL`, `USER ERROR`, `Failed to load script` or
  `Parse Error` lines occurred in the final import/validator run.

The final runner staged and removed its private project/cache. It did not
write the live `.godot/` cache, mutate Git or access saves.

An earlier development run exposed strict-warning parse errors from inferred
Variant types and an incorrect engine-version dictionary key. Explicit Variant
annotations and the engine `hash` prefix check fixed those issues; the final
command above was rerun after the corrections and additional type-validation
checks.

## Coverage

- Positive menu -> join -> select -> ready -> race -> results -> rematch flow.
- Invalid profile/car shape, invalid/unset readiness, start before readiness,
  stale/duplicate/malformed results and out-of-order events.
- Atomic refusals, including the unsupported event matrix across all states.
- Cancellation from join/select and abandonment from racing.
- Result deep-copy integrity and retention of accepted completion.
- Fresh rematch attempt identity with retained profile/car.
- Deterministic replay and instance independence.

## Limits

- No scene/UI integration, rendered GUI review, physical input or hardware test.
- No real race-simulation result production; completed results are lab inputs.
- No profile/car existence validation against a store and no persistence.
- No M6.4 event allocation, generation, save replacement/recovery or reward
  acknowledgement system.
- No whole-milestone acceptance claim.
