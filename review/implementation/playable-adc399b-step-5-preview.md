# Independent checkpoint: adc399b-step-independent

## Identity and method

- Model/provider: `step-5-preview` / `stepfun` (`PI_MODEL`, `PI_PROVIDER`; medium reasoning).
- Coordinator-attested source label: `adc399b`. The snapshot has no Git metadata, so the full coordinator SHA cannot be independently recovered.
- Independent source digest: `ccfbf268aaa5cfafb015bd884214cc645001a97e`, computed as SHA-256 of the sorted `shasum` listing for all files except `review/`, `work/`, `tools/`, `assets/`, and `licenses/`. This is a review artifact digest, not a substitute for the attested Git SHA.
- Engine: `/opt/homebrew/bin/godot`, exactly `4.7.2.stable.official.ed1daf0bf`.
- Checks used disposable source stages and private HOME/TMP/XDG directories. No shared `.godot/` cache was used.
- No Git, GUI, network, installs, agents, training, source edits, or other independent reviews.

## Independently run results

| Check | Result | Evidence |
| --- | --- | --- |
| Existing 76-case solo lab | PASS | `python3 tools/solo_config_lab/run_validation.py`; `CHECKS_TOTAL=76 CHECKS_FAILED=0`; `SOLO_CONFIG_PRIVATE_VALIDATION PASS` |
| Existing pure cup-rules lab | PASS | Validator 155 checks, 0 failed; expected failure probe rc=3/one failure; all 8 source mutants caught; 41 catalog-refusal cases and 300 seeded standings-oracle cases |
| Existing live telemetry regression | PASS | 1117 checks, 0 failures; 1100 real fixed ticks; standalone trace 1100, bounded live trace 600 with exact ticks 501..1100; state/results unchanged |
| Existing Local Cup withdrawal integration | PASS | 34 checks, 0 failures; live paused withdrawal, exact-seat authority, classified DNF, one commit, no points/reward, next-grid AI conversion, last-human termination |
| Replay lab | NOT RUN | Existing runner archives Git HEAD, incompatible with this intentionally unversioned snapshot. Exact source inspected instead. |
| Requested “913 pure cup cases” | NOT REPRODUCED AS 913 | The available pure cup-rules runner reports the counts above, not 913. No alternative 913-case runner was identified. |

Logs: `work/tmp/independent-solo.log`, `work/tmp/independent-cup.log`, `work/tmp/independent-telemetry.log`, `work/tmp/independent-withdrawal.log`, and `work/tmp/independent-cup-summary.json` in the reviewed source checkout. Scratch stages were deleted.

## Ranked applicability and risks

1. **Save/payout identity and exactly-once boundaries: no confirmed material defect.** `src/progression/race_progress.gd:9` validates profile, outcome, eligibility, profile/car identity, event sequence, classified place, lap, style, then seals the detached candidate. `src/presentation/race_world.gd:1681` publishes through the optimistic ProfileSession and reports refusal rather than success. Time Attack keys bind car, Stock/Garage configuration and levels, assists, course/handling/timer/style revisions (`race_world.gd:1579`, `src/modes/time_attack_records.gd`). Paint does not enter the key; Garage receives no credit. The 76-case lab exercised real menu startup, Stock/Garage physics, a completed Garage lap, record/ghost reload, unchanged credits, and Guest Stock-only behavior.
2. **Profile slots/Guest and exact seat authority: no confirmed material defect.** Saved slots use distinct paths and slot-specific identities; Guest is memory-only with writes disabled (`src/boot/main_menu.gd:228`, `:253`). Withdrawal requires a paused running race, an active own slot, and a matching confirming actor; the host substitutes only for an unavailable slot (`race_world.gd:2454`, `:2461`). Classification requires the withdrawn participant in DNF before applying the next-event lifecycle boundary (`src/progression/local_cup.gd:151`, `:204`). The withdrawal integration passed these paths, including the host being refused for a connected P3.
3. **Bounded telemetry versus replay API: residual low-applicability risk, not a confirmed production failure.** `RaceSimulation` intentionally keeps the live 600-tick window outside replay schema (`src/race/race_simulation.gd:360`), and RaceWorld enables it on every attempt (`race_world.gd:1093`). `RaceReplay.capture` accepts any built non-Jolt simulation and derives its expected digest from that simulation's result (`src/race/race_replay.gd:94`), while restore reruns an unbounded fresh simulation (`:169`). A caller that captures from a bounded simulation and restores against the same committed inputs can therefore get a telemetry-digest mismatch. No production `RaceReplay.capture` call site exists in this snapshot, so current gameplay/records/payout are not shown to be affected. If replay capture is intended to support arbitrary simulation instances, it should explicitly reject an active live-history bound or define a bounded replay scope.
4. **LocalCup service versus presentation boundary: residual defensive-contract risk.** `LocalCup.withdraw` queues a permanent conversion, but `controller_for` still reports human and `select_car` still permits a car change until `complete` applies the lifecycle boundary (`src/progression/local_cup.gd:204`, `:242`, `:259`). The UI path immediately retires and withdraws the seat, and the tested end-to-end handoff is correct. A direct service caller that withdraws and then selects a car before completing the live round can mutate the withdrawn slot's current-round loaner despite the between-rounds API comment. No production caller demonstrating this sequence was found.
5. **Live Riviera style and mode startup/finish: scoped pass with explicit coverage limit.** Riviera zones are resolved only for kinematic Quick Race/Career (`race_world.gd:321`), enabled on each restored attempt (`:1093`), and style points feed accepted solo payout only for reward-eligible completion (`:1681`). DNF and Local Cup withdrawal do not pay. The solo lab and withdrawal lab passed mode startup/finish. The changed Riviera policy itself was not independently fuzzed here, and Jolt style behavior was not exercised.

## Scoped verdict

**PASS for the independently exercised save/record/payout, Guest, seat-authority/withdrawal, bounded live telemetry, and solo mode startup/finish paths.** No confirmed material in-scope production defect and no required code change from this checkpoint.

The two API observations above are ranked residual risks, not verified user-facing failures. Replay execution, the alleged exact 913-case count, Jolt Riviera style, visual/audio/device behavior, platform behavior, and release readiness remain **not verified**. No visual/audio/device/release conclusion is made.
