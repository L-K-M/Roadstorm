# Classic calibration golden review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Patch SHA-256 `49471b068120bf0dd4b49a5d1f536d2af858376d12f0f5ae9d40b01480d7352e`.

No findings.

The three updated expectations are justified:

- `classic_calibration_lab_checks.gd:288-293` still expects yaw gains `2.4`/`1.4` and drift damping `0.28`.
- `content/cars/starter/comet.json` now declares `0.12`/`0.12` and `3.0`, respectively.
- `docs/evidence/m1-handling-model-decision-20261203.md` explicitly identifies the old yaw gains as a units error requiring re-derivation, maps both Comet yaw gains to `0.12`, and specifies drift damping `3.0` replacing `0.28`.

The patch merely aligns the recipe-mapping golden test with the current recipe and the decision record. It introduces no handling or historical-evidence claim.

No improper historical claim is apparent. The decision record preserves the old measurements as history while explicitly invalidating them as evidence for the new model. These updates do not retroactively validate older handling comparisons, drift operating speeds, or tuning results.

Limitations:

- This was a read-only review of only the requested patch and three files.
- I did not verify the mapper implementation, test execution, recipe content hash, or external calibration evidence.
- The decision record remains marked provisional pending independent review, and the recipe is provisional/not frozen. The expectation changes are justified as alignment with that provisional contract, not proof of final handling quality or acceptance.
