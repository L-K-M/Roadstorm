# Review: J39 grip-drift comparison (fix.diff, job plan M1.7)

Reviewer: independent, read-only. Patched tree inspected at
`work/agents/gd-integrate/source/` (main `fa16ebb` + the J39 lab). Verdict and
findings below; a stub was written first as instructed.

## Findings

### Important

None. I could not find an unfair comparison, a measurement that does not come
from production rules, a conclusion the data does not support, or a check that
cannot fail.

### Minor

1. `docs/evidence/grip-drift-comparison-20261206.md` ("Result in brief"):
   "the drift holds the 12-40 degree band" is true of per-corner medians, but
   instantaneous sustained slip dips to 9.4-9.5 degrees on the hairpin
   (slip-band table, min 9.5). The detailed table discloses this; the brief
   bullet could be read as stronger than the data.
2. Surge legs on the drift runs use DriveLab's controlled test mode
   (clean-exit grant) rather than `SurgePolicy` qualification, because of the
   sign bug in finding 1 of the evidence. Disclosed, and it cannot inflate the
   measured gap (surge only helps drift), but it means the surge table is not
   the production qualification path.
3. The first full run required chain Jolt clean status and failed 29 checks;
   the requirement was then scoped to the four committed fixtures. This is
   disclosed and the direction of the conclusion is insensitive to it (every
   clean chain pair is > 20 points slower for drift), but reviewers should
   know the mixed-chain clean-pair counts (4-10 of 10) are recorded counts,
   not requirements.

## Verification performed

- (b) World-frame integration: `tools/grip_drift_comparison/fixture_runner.gd`
  `run_motor` calls `DriftPhaseModel.propose`, `MotorScript.propose`
  (`src/simulation/arcade_motor.gd`) and `MotorTuning.for_surface` per tick —
  the committed kernels, not a re-implementation. The Jolt path drives the
  committed DriveLab scene with the same controller. Confirmed.
- (a) Fairness: both styles get the identical 51-run budget
  (`grip_drift_lab.gd` FULL_USAGES/COARSE_A), the same line family, speed law,
  perturbation set and hull-margin/fallback rule. The drift controller is
  bounded (fixed 25-degree nose hold, one-tick handbrake tap, ENTRY_LEAD_S
  0.2 s), and the evidence says exactly that: the gap is "under these
  controllers", and the scratch P1/P3 candidates show a stronger controller
  and higher drift limits would be needed. No structural handicap found.
- (c) CI test: `tests/handling/grip_drift_quick.gd` asserts real measured
  values (clean pairs, band, surge shortening) and exits 1 on failure; the
  lab's `--intentional-failure` mode proves failure detection works; three
  full runs produced byte-identical cell lines. Deterministic on one host,
  same-host-only determinism disclosed.
- (d) Evidence accuracy: spot-checked against
  `work/agents/grip-drift/grip_drift_full_summary.json` — sweeper deltas
  11.56/12.44/13.06/14.61/16.69/17.33, mixed chain 21.72-28.03, route-local
  probe (133.4 degrees heading change, 29.04 m/s^2 demand, 405 of 1236 ticks
  above the grip limit), clean-pair counts (7/10, 4/10, 6/10, 8/10) — all
  match the tables in the evidence.
- (e) Worker bug reports, all five verified correct:
  1. `src/laboratory/drive_lab.gd:2163` (`_surge_sample`) passes
     `drift_slip_deg` raw while `SurgePolicy.evaluate` (`surge_policy.gd:105`,
     `slip * zone >= MIN_SLIP`) and `src/race/race_simulation.gd:842` (which
     negates, "Positive follows nose rotation") use the opposite convention —
     an in-band DriveLab drift cannot qualify. Real.
  2. Kinematic default is route-local (zero lateral offset, heading pinned to
     the route) and cannot represent corners. Real.
  3. `src/progression/loadout.gd:267-268` — Tires touches
     `lateral_damping_grip_per_s` and `drift_exit_blend_time_s` only, never
     `lateral_accel_grip_m_s2`. Consistent with `docs/GAME_DESIGN.md:183`,
     which itself specifies only damping. Real.
  4. Chassis refused by `GarageLoadout.apply_to_motor`
     ("unrepresentable-effects" path), so max representable loadout is
     Engine 2 / Tires 2 / Chassis 0. Real.
  5. `MotorTuning.for_surface` has no `src/` caller — only the lab and tests
     call it. Real.
- (f) Relaxing the mixed-chain clean-pair requirement: acceptable. It is
  disclosed with the failing pair dissected (0.06 m inside-edge crossing), and
  the conclusion it feeds (drift > 20 points slower on the chain) holds for
  every clean chain pair, so the relaxation cannot flip the result.

## Verdict

No important findings remain. The comparison is fair within its disclosed
bounded-controller scope, the numbers are accurate against the summary JSON,
the CI test can fail, and all five worker bug reports are correct as stated.
Recommend acceptance of the evidence document and the lab as an M1 input, not
as M1 acceptance.
