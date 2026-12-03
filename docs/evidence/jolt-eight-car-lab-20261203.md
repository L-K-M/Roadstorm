# Eight-car real-Jolt Riviera integration evidence, 2026-12-03

Scope: one isolated eight-car Jolt laboratory on the real Riviera collision
course. This is not production `RaceWorld` integration, full-race driving,
mutual-impulse physics, M1.8/M4.5 acceptance or release readiness.

## Implementation

The lab builds one world with the committed Riviera scene collision and eight
canonical `CharacterBody3D` box hulls. Each car advances through the existing
`MotorBodyAdapter.step()` exactly once per 60 Hz tick under ordinary normalized
`DriverCommand` inputs. The scenario stays on the straight Riviera start span.

The coordinator found and fixed a sweep-ordering defect in the worker draft.
`Adapter.step()` commits its body transform, so restoring only the current car
was insufficient. The lab now restores all eight tick-start transforms before
every sweep and installs the captured committed transforms after all queries.
Results are indexed by car rather than appended in sweep order. An opposite
sweep-order regression now requires identical events, poses and ledger digest.

Contact events come only from real paired adapter witnesses through the
committed `CarCarImpactProducer` and `ImpactEvent.Ledger`. No event is injected
or synthesized by the validator.

## Command and result

```sh
sh tools/jolt_eight_car_lab/run_validation.sh --timeout 120 \
  --capture work/agents/jolt-eight-coordinator-capture.json
```

Result: exit 0, `[jolt-eight] PASS`.

- Pinned engine: `4.7.2.stable.official.ed1daf0bf`.
- Backend: Jolt Physics.
- Checks: 13,775 passed, 0 failed.
- Cars per world: 8.
- Primary scenarios: 3, each repeated in a fresh world.
- Opposite sweep-order control: passed.
- Collision-suppressed failure probe: passed with zero events and 480 steps.
- Capture: 330,423 bytes, below the 1 MiB bound.

| Scenario | Ticks | Adapter calls | Events | Contact ticks | Event digest | Pose digest |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| `rear_end` | 60 | 480 | 2 | 9 | `317f8e4ffd2e2896405e9ce8d0ad640e871f4d4cb6bf9f2145d57b79d934164f` | `8fad648a268da41add2feb3212522082dac228b82fd0e0df1f74bc71b15d3b36` |
| `separated_recontact` | 120 | 960 | 4 | 8, 65 | `e2cbc62cc230e0ad6282b5a692d636ca2912dca2388a084a3455c9350dd7fe8e` | `23a988b1a01939543f7b7f765fbdb92cb86ede1d2ddf9bb3440a89dced8d0c55` |
| `separated_negative` | 60 | 480 | 0 | none | `4f53cda18c2baa0c0354bb5f9a3ecbe5ed12ab4d8e11ba873c2f11161202b945` | `bc15df9cd130ad818e40a03b7b10058e98702d82ec8b8ace72c073e55eac1ee3` |

The recontact validator also measures physical separation greater than the
3.8 m hull length plus 0.5 m between the two contact epochs.

Capture SHA-256:
`a4e346e35005b6d5d122f4ab8b25de33a231b39f3ec5626cd05b15bf6de3c8a8`.

## Source hashes

| Path | SHA-256 |
| --- | --- |
| `tools/jolt_eight_car_lab/jolt_eight_car_lab.gd` | `3647fc0a0c3eec49bd222cdc1ede16e6df5d7f2249169b94fc52366a8e14ba8e` |
| `tools/jolt_eight_car_lab/validate_jolt_eight_car_lab.gd` | `50628092aace7bbf45c24a3ecc6deb8d03097a459a4aaa2efdd96e466aa7b355` |
| `tools/jolt_eight_car_lab/run_validation.sh` | `f375fea64762751058934291392504aa916413a752b2da0e4f032a67fb39993d` |
| `tools/jolt_eight_car_lab/recipe.json` | `faa70d94642ebc5ba69e25d66096ac5ce8ac44d31d8e0bfbd731b50bc68ecd8f` |

The complete source hash set is recorded in the `JOLT_EIGHT_SUMMARY` output.

## Limitations

- The lab covers only the straight start span, not a full Riviera lap or
  route-following behavior.
- The existing adapter response is ordered and independent per body. It is not
  a mutual-impulse resolver and does not establish contact fairness or blame.
- No production `RaceWorld`, input, camera, HUD, audio, save, release or central
  manifest code is changed.
- Same-host deterministic replay does not establish cross-platform determinism.
- No human-driven handling, visual/audio review, controller verification,
  four-player split-screen or final package validation was performed.
