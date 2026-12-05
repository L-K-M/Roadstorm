# Jolt contact focused recheck

Reviewer route: `stepfun/step-5` through Pi.

## Focused recheck

**No new blocker found.**

- **Per-tick semantics preserved:** `validate_contact_probe.gd` measures a 12-tick decision (`144 → 156`), separately checks logical/race clocks and boundary motion tick `155`, and limits boundary-omission evidence to earlier retained events. Both evidence documents explicitly describe `last_impact_report` as per-tick, not decision-aggregated. They do not claim feed loss or a production defect.
- **No-wall ledger assertion preserved:** the validator explicitly requires an empty ledger. `final-v3.log` records `ledger_event_count=0`, exactly the two intended contact/omission failures, and `negative_control_passed=true`.
- **Source-hash limitations preserved:** hashes cover a selected file set; both documents disclose that this is not a complete project/runner-input identity and that the runner version pin does not authenticate executable provenance. Current `contact_probe.gd` and `validate_contact_probe.gd` hashes match the retained log.
- **Origin labeling preserved:** metrics consistently use body-origin offsets from the wall plane. Both final controls start at `-2.25 m`; only the no-wall hull crosses the plane.
- **Runner cleanup coverage:** `run_validation.sh` has staged scratch cleanup and process-group signal handling. `test_runner.sh` covers version rejection and selected-project defaults, while the stubborn-engine/child interruption case is separate evidence, not part of that automated script. The documentation appropriately scopes that evidence to the tested process chain rather than arbitrary descendants. `final-v3.log` retains both summaries and the final runner PASS.

**Scope:** read-only static inspection of `tools/jolt_bridge_contact_probe/`, `docs/evidence/jolt-decision-contact-20261205.md`, and retained runner/interruption evidence. Shell syntax and script hashes were checked; no tests were rerun, no network was used, and no files were edited.
