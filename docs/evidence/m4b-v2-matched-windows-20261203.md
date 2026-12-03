# M4B v2 matched-window and recovery metrics

Date: 2026-12-03 (UTC). Base HEAD: `b0aa78e2f7eca7feae916fab2ee81b569c752933`.
Scope: T5b instrumentation and focused acceptance only. No training, actor
generation or selection, holdout opening, or Git mutation was performed.

## Implemented contract

`tools/learning_pilot/style_tactics.gd` now provides:

- `RecoveryEventLedger`, emitting exactly `(episode_id, participant_id,
  recovery_count, tick, lap_index, station_m, route_bin)` with
  `route_bin = floor(station_m / 100)`. It refuses missing baselines, recovery
  count regressions, malformed rows and inconsistent bins.
- Batch clustering by `(course_revision, difficulty, route_bin)`. A learned
  style/seed batch refuses a bin with at least three events. Classic remains
  diagnostic and is not refused by this rule.
- Wilson score 95% intervals with explicit null estimates for zero denominators.

`tools/learning_pilot/matched_window_lab.gd` provides:

- Deterministic opportunities after 120 ticks, with a maximum 180-tick elapsed
  window or encounter end. Invalid telemetry, recovery, nonfinite state and
  distance discontinuities are excluded with retained reason counts.
- `PrefixCapture`, storing the initial state/digest, executed action prefix,
  opportunity tick/digest and policy state. Reconstruction uses a fresh bridge,
  restores the initial state, executes the complete prefix and requires the
  opportunity digest to match. Bare initial restore and mutated prefixes refuse.
- Semantic labels for follow/attempt, left/right pass, commit within 0.6 s versus
  wait/late commit, and drift entry. Attempt requires 4.5 m legal relative
  progress or 30 ticks of safe alongside. Guard-repaired unsafe proposals do not
  count as useful differences.
- Pair aggregation for Classic-Surge, Classic-Switch and Surge-Switch, including
  numerator/denominator and Wilson 95% intervals. Meaningful differences are
  semantic label changes, not raw numeric changes.
- Policy summaries for pressure-to-pass, clean-pass success, defended wait,
  safe cutback, recovery, off-road, commits and reversals, plus the section 11
  style gates and 0.90-1.10 pace band.
- A deterministic synthetic fixture spanning all three pilot families and one
  private Classic prefix-replay probe. The synthetic fixture is explicitly not
  learned-actor evidence.

The BENCHMARKS text names drift-entry timing categories but does not give
numeric category boundaries. This implementation preregisters the operational
mapping as early before the opportunity, on-time during its first 0.6 s, late
after 0.6 s, or none. This is a instrumentation definition, not a style result.

## Focused acceptance

Engine: Godot `4.7.2.stable.official.ed1daf0bf`.

Checks ran in an isolated `git archive` scratch project with the current owned
files and current learning bridge/evaluation files overlaid. The shared
checkout's `.godot/` cache was not used. Environment isolation was:

```sh
export HOME="$STAGE/home" TMPDIR="$STAGE/tmp" \
  XDG_CACHE_HOME="$STAGE/cache" XDG_DATA_HOME="$STAGE/data" \
  XDG_CONFIG_HOME="$STAGE/config"
```

Exact focused commands:

```sh
godot --headless --fixed-fps 60 --path "$STAGE/src" \
  --script res://tools/learning_pilot/validate_matched_window_lab.gd \
  -- --seed 31337

godot --headless --fixed-fps 60 --path "$STAGE/src" \
  --script res://tools/learning_pilot/matched_window_failure_probe.gd
```

Results:

- Validator exit 0; 19/19 self-checks passed.
- Synthetic fixture: 51 episodes, 153 candidate and valid policy windows, zero
  fixture exclusions, 153 successful prefix replays. Separate negative fixtures
  proved recovery, nonfinite and discontinuity exclusion reasons.
- Each pair has 51 valid synthetic matched windows across all three families:
  - Classic-Surge: 51/51 meaningful differences, estimate 1.000, Wilson 95%
    0.930-1.000.
  - Classic-Switch: 0/51, estimate 0.000, Wilson 95% 0.000-0.070.
  - Surge-Switch: 51/51, estimate 1.000, Wilson 95% 0.930-1.000.
  These values validate aggregation only. They are not actor measurements.
- Private Classic seed 31337, `slower_lead/racer/balanced`: opportunity at tick
  120 after 10 prefix decisions. Initial digest
  `5c2c26b1613035ba843f2a0f99320842160411a8cfa8d11b06faa883dff8849c`;
  opportunity/replayed digest
  `c61decf0ff966e0a991a3dda77c429f4dda80057b87938519a86e8fe9dd9e827`.
  Bare restore differed, a mutated prefix refused, and the next Classic command
  and post-step state digest matched the original fork.
- Failure probe exit 74; 6/6 corruptions refused with distinct codes:
  finish 70, recovery 71, pass 72, intervention 73, window 74, cluster 75.

## Existing checks

```sh
ROADSTORM_STYLE_POLICY="$PWD/work/tmp/m4b-t5b-policy-head.gd" \
  python3 tools/learning_pilot/test_style_tactics.py
```

Result: 5/5 tests passed, including the existing 21 tactical self-checks and
9-counter failure probe. The HEAD policy overlay was necessary because the
shared checkout contains another agent's uncommitted policy/inference changes;
with that live overlay, the existing runner could not resolve
`RoadstormerPolicy`. This failure is unrelated to the owned instrumentation.

Also run:

```sh
work/learning-venv/bin/python tools/learning_pilot/test_pilot.py
work/learning-venv/bin/python tools/learning_pilot/test_ppo.py
work/learning-venv/bin/python tools/learning_pilot/test_styles.py
(cd tools/learning_pilot && python3 -m unittest test_intent_decode -v)
```

Results: pilot 8/8, PPO 6/6, styles 7/7 with one pinned-engine control skipped,
intent decode 4/6 with one failure and one error in the live shared checkout.
Those intent failures concern the concurrent v2 decode changes and do not touch
the owned metrics paths. No training process was started by these tests.

`git diff --check` passed on the owned paths.

## Hashes

| Path | SHA-256 |
| --- | --- |
| `tools/learning_pilot/style_tactics.gd` | `02a74eb4281480b973b28394562e4030a60e8c59b6832ec586ba7e5c1e515142` |
| `tools/learning_pilot/matched_window_lab.gd` | `502c24aa7aaabdec1926dec741913306eedc3585104af68ad79cd2401d2fd1b9` |
| `tools/learning_pilot/validate_matched_window_lab.gd` | `2cb9e61c116b1224e2c85b8a103cdbe7af08643c872a948b4ae3958e17ded014` |
| `tools/learning_pilot/matched_window_failure_probe.gd` | `4199d86002e9c5114d4dc0e0ebff18c3829cc0e6b1efcca8cacd5ffff9ed9829` |
| Frozen source archive | `2035f08fba3f87e1301f3beb050f328023d5c2476c37171dc11bc28070620b35` |
| Validation log | `d4052ed87a3c1359062ce716c182a175b2079106a1c39d13c9f1733086092ea9` |
| Failure-probe log | `163560882e9e65af09871e7fec6d26a3b37ac2fa2bbaeda3c607f75aec78cf28` |

Scratch stage:
`work/tmp/m4b-t5b-final.mfFfud`.

## Deferred and unverified

- No trained `ai_shared_v2` actor exists. Learned-pair window counts, pace
  ratios and all style conclusions remain deferred.
- The 51-window pair counts are synthetic contract fixtures, not the required
  learned pilot evidence and not the six-family final gate.
- No blinded full-race style review was performed. Numeric gates alone cannot
  verify style.
- Wilson intervals over repeated windows are descriptive. Windows within one
  episode are not independent race/scenario samples.
- The private Classic probe is one non-holdout seed and proves reconstruction,
  not finish reliability, whole-course pace or Jolt contact behavior.
- The bridge was not modified with a mid-race `RaceSimulation` restore API, and
  no second simulation was used merely to count windows.
- Independent helper review was attempted but did not complete: LongCat returned
  a usage-limit error and the free OpenCode route timed out. No review approval
  is claimed.
