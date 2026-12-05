# Jolt bridge wall-contact decision probe

Optional lab. It does not modify production files, train a model, use the
network, or inject impact events. It consumes the current archive's production
`RaceTrainingBridge`, `RaceJoltBackend`, `RaceImpactFeed`, committed motion tick,
and Jolt physics world.

## Run

```sh
tools/jolt_bridge_contact_probe/run_validation.sh \
  --godot /opt/homebrew/bin/godot --timeout 120
```

The runner copies required sources into a scratch project, uses private
`TMPDIR`/XDG directories, pins Godot `4.7.2.stable.official.ed1daf0bf`, bounds each
Godot invocation with `timeout`, takes a Godot lock, gates logs on engine/script
errors, and removes its scratch project. It never overrides `HOME`.

Set `ROADSTORM_LOG` to retain the combined version/import/positive/negative log.
The initial run is retained at `work/jolt_bridge_contact_probe/validation.log`
inside the private archive at `work/agents/resume-jolt-bridge-contact/source/`.
The later corrected run is recorded in [project evidence](../../docs/evidence/jolt-decision-contact-20261205.md).

## Method

- Build the real baked Riviera Run course and a one-hull training bridge. One
  hull prevents unrelated AI car-car response witnesses from refusing the feed.
- Attach the production Jolt backend to a private `World3D`; automatic host
  ticking is disabled.
- Execute twelve real 12-tick bridge pre-roll decisions. Verify the supplied
  candidate attached-reset guard refuses `bridge.reset(73)` without changing the
  digest, real body transforms, or backend identity.
- Install a real static box wall 0.35 m ahead of the hull front, synchronize
  Jolt, then reset only the production impact feed before the measured decision.
- Execute one real 12-tick bridge decision. No impact event is synthesized.
- Attribute a retained ledger event only when it is committed and valid, belongs
  to `sparrow.0`, has no second car, is a front contact above 5 m/s, has its
  committed contact point on the exact wall box face with the outward response
  normal, and a static ray at that contact face resolves to the wall's actual
  collider ID. Proximity alone is never accepted.
- Read `backend.last_impact_report` immediately after `bridge.step()` returns.
  Prove omission by finding a retained attributable wall event from an earlier
  motion tick in `[start_race_tick, end_race_tick)` whose ID is absent from the
  boundary report's `published` array.
- Repeat with the same wall node and geometry but collision layer 0. The same
  contact and omission assertions must fail, the hull origin must cross the disabled
  wall plane, and no ledger event may remain. The negative-control gate requires
  exactly those two intended assertion failures and no others.

## Recorded source identity

The initial source directory was an archive, not a Git checkout. Its parent checkout
was at `e0cc484c514b8bb39a2bb9a0b2f1305376ddb9bc` (`Probe Jolt training host
reconstruction`) at first inspection. While this bounded lab ran, the parent
advanced to `92dce96e4779c321ab08ea095edfbc24a83098e7` (`Record committed Jolt
reset guard check`). The archived production file hashes below did not change;
these selected hashes identify the checked files, not the complete copied
project. Course data, other dependencies, and the runner are not covered by
this selected manifest. Guard behavior is also verified at runtime.

SHA-256:

| File | SHA-256 |
| --- | --- |
| `project.godot` | `1d7a3c6216e879f77fe20361ca7b13d03ce26aea7a912c59bcf7f3147e54fad4` |
| `src/race/race_jolt_backend.gd` | `32fc41aca0de7d427ca0e2a5453ba5bee204dc938496df17ca4ae95f700c9587` |
| `src/race/race_impact_feed.gd` | `26b13f986e790ba51bd2797125e69183c6886b45fc9048ed73bc662e802c64ad` |
| `src/race/race_motion_tick.gd` | `67758f60ec441ff56c9d68069bd2b9004648c859e940cc1d3ef35ea60579c675` |
| `src/race/race_world_physics.gd` | `35811fd6b828f699a7af38878dcf19be873c4344e321eb0462ebeac48302230a` |
| `src/race/race_simulation.gd` | `e0883396b5f174add0f2a739ccb1e0478758891da9e283286e1702f2bfbdb9f4` |
| `src/learning/race_training_bridge.gd` | `88cd529e0f2f5199a8fea00b6f61442259443363839e15e87239f4465cfcf0c8` |
| `src/simulation/impact_event.gd` | `c5b3de433423213dc1365c47d0bc00ffdde9d15dbf9ab81f5acc4507d06eb154` |
| `tools/jolt_bridge_probe/jolt_bridge_probe.gd` | `faedc255f998672d03d2e423c2f946eccad2e35cf1608eacf27687a60ff56cb3` |
| `tools/cosmetic_terrain_lab/validate_organic_terrain.gd` | `04273621ca66834386d9cb4834badb64f1e900ec4f90621b1598c22c7a9e62f8` |

The complete per-run JSON also hashes the lab scripts themselves.

## Initial recorded result

Command exit: `0`. Final runner line: `[jolt-contact-probe] PASS`.

Positive (`control=wall`):

```text
checks=30 failed=0 pass=true failures=[]
start_logical_tick=144 end_logical_tick=156 consumed_ticks=12
start_race_tick=144 end_race_tick=156 boundary_motion_tick=155
ledger_event_count=1 wall_event_count=1
event_id=jolt.contact.1:sparrow.0 tick_index=144
primary_car_id=sparrow.0 other_car_id="" region=front
severity_m_s=15.5478048324585 committed=true
contact_point_world_m=[-0.699999988079071,0.0503263473510742,-15.0266590118408]
contact_normal_world_m=[0.0,0.0,1.0]
wall_collider_id=360810817087
last_impact_report_published_ids=[] last_impact_report_coalesced=1
impact_feed_last_refusal=""
boundary_omission_observed=true
```

The event is from motion tick 144, the first tick of the measured decision.
`bridge.step()` committed twelve ticks and returned at race tick 156 with
`last_result.tick_index=155`. The event remains in the production ledger, but its
ID is absent from the boundary report's empty `published` array. Therefore
`last_impact_report` at the decision boundary does not include a real committed
wall event from an earlier tick. This is expected for a per-tick report; a
decision-level consumer must collect reports during the decision.

No-wall negative (`control=no-wall`):

```text
checks=27 failed=2 pass=true negative_control_passed=true
failures=[
  "decision contains a committed attributable wall event",
  "decision boundary last_impact_report omits an earlier same-decision wall event"
]
start_race_tick=144 end_race_tick=156 boundary_motion_tick=155
ledger_event_count=0 wall_event_count=0
last_impact_report_published_ids=[] impact_feed_last_refusal=""
body origin offsets from wall plane: start=-2.25 end=0.949548721313477
boundary_omission_observed=false
```

The hull origin crossed the disabled wall plane. All non-contact assertions passed; the
runner rejected any additional negative-control failure. The validator now also
explicitly checks that the no-wall ledger is empty and that selected source
hashes are available; later runs can therefore report different check counts.

## Limitations

- This is a deterministic one-hull laboratory scenario on Riviera Run, not a
  gameplay, training-parity, multi-car, replay, or release-readiness claim.
- The feed replaces builder event IDs with `jolt.contact.N` IDs and does not retain
  the original wall collider ID in the published event. Attribution therefore
  combines the committed ledger record, exact box-face contact point and normal,
  and a static ray resolving that face to the actual wall collider. It does not
  claim the final event ID encodes the collider.
- The demonstrated omission is at the 12-tick bridge return boundary. The lab
  does not inspect intermediate `last_impact_report` values inside the
  synchronous bridge loop, so the empty boundary refusal does not prove that
  every earlier tick was accepted. It does not propose a production fix.
- Ledger retention is bounded. This run's first-tick event remained retained at
  the boundary; other contact timings can be pruned before a consumer reads them.
- No production diagnostics, rewards, event injection, or existing-file changes
  were made. No commit or push was performed.

## Opt-in decision diagnostic

`RaceTrainingBridge.set_decision_impact_diagnostic(true)` enables a bounded
copy of the next decision's per-tick impact reports in the step response and
through `decision_impact_diagnostic()`. Capture is disabled by default and
changes neither observations nor rewards. The schema is
`roadstorm.jolt_decision_impact.v1`.

Successful countdown calls are counted separately in `countdown_tick_count`;
they have no running motion attribution and do not consume the twelve running
record slots. Each running record identifies its pre-step race tick and has
`published`, `coalesced`, `no_contact`, `refused`, or `unavailable`
attribution. Failed calls are recorded without events. `overflow_tick_count`
reports any records beyond the bound. `complete` covers the observed running
reports: it is false for failed, unavailable, refused or overflowed records.
When a refusal has no allocated report, the diagnostic copies the available
`last_refusal()` string; it cannot reconstruct a complete report array.
It does not assert that the feed can attribute every physical contact. A new
valid decision replaces the prior diagnostic, and disabling it clears the
stored copy. Invalid step requests leave the last completed diagnostic intact.

The diagnostic lab covers a real one-hull wall impact and controlled countdown,
refusal, failed-tick and finish transitions. It does not establish multi-car
attribution, a production Jolt reset lifecycle, rewards, training parity or
performance readiness.
