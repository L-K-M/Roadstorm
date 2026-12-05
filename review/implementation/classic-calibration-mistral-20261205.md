# Classic calibration golden review

Reviewer: Mistral Large 4 through Pi (`pi-mistral`). Patch SHA-256 `49471b068120bf0dd4b49a5d1f536d2af858376d12f0f5ae9d40b01480d7352e`.

## Verdict: no defects found. The patch's three new values are correct and the staleness/evidence claims hold.

### Value verification

| Assertion | Patch after | `comet.json` (rev 0.2.0) | Match |
| ---: | ---: | ---: | --- |
| grip yaw gain | 0.12 | `handling.yaw_gain.grip` = 0.12 | yes |
| drift yaw gain | 0.12 | `handling.yaw_gain.drift` = 0.12 | yes |
| drift lateral damping | 3.0 | `handling.lateral_damping.drift_per_s` = 3.0 | yes |

All other assertions in the patched hunk that the patch leaves unchanged also match `comet.json`: braking 9.0, aero drag 0.000522513, rolling 0.013, grip damping 6.0, max yaw 2.8, drift entry 12.0, slip min 12.0.

### Staleness is legitimate

The tracked `tools/classic_calibration_lab/classic_calibration_lab_checks.gd` still contains exactly the patch's "before" values (2.4 at line 288, 1.4 at 289, 0.28 at 291), while the recipe moved to revision 0.2.0 with the new values. So the golden assertions are stale relative to the current recipe, not evidence of a regression.

### Decision-record consistency

`docs/evidence/m1-handling-model-decision-20261203.md`:
- Section 1.1 defines yaw gain as rad/m with Comet reference 0.12; the section 1.2 mapping table lists Comet grip 0.12, drift 0.12, and drift damping "3.0 (replaces 0.28)" — matching all three patch values.
- Section 8 invalidates exactly what REPORT.md says it invalidates: handling comparison runs 2-6, surge tables, the hairpin setpoint `0.28 rad/s * 30 m = 8.4 m/s`, and the M1.3 fixed-0.28 tuning pass. Section 7 preserves zero-steer evidence including calibration-driver speed profiles (steer 0), matching the report's claim.

### Overclaim check

No overclaim detected. The report explicitly states the fingerprint is compared dynamically (not a hard-coded historical value), labels the candidate provisional, and its Limitations section correctly disclaims CI, gameplay, and steering/drift evidence. The historical-evidence statements are framed as "invalidated, not rewritten," which matches the decision record's section 8 framing.

### Limitations of this check

- Read-only: I could not run the validator, so the 4133-check before/after counts, exit codes, logs, archive SHA-256, and the git commit `e9729b27...` claim are unverified (taken from REPORT.md).
- I did not read `docs/evidence/wave3-j25-20261203.md`, the private snapshot copy of the checks file, or any logs; only the patch, REPORT.md, comet.json, the decision record, and the tracked checks file were inspected.
- `work/agents/resume-ci-watchdog/source` was not accessed, per instruction.
