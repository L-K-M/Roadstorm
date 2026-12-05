# Jolt contact probe review

Reviewer route: `stepfun/step-5` through Pi.

## Verdict

**Supported for the narrow conclusion:** in this recorded one-hull Riviera Run scenario, a real committed wall-contact event from tick 144 remained in the ledger but was absent from `last_impact_report` after the 12-tick decision returned at race tick 156. The no-wall control failed the contact/omission assertions as intended.

This does **not** establish intermediate-tick report behavior, general contact attribution, training parity, multi-car behavior, or production readiness.

## Findings

Paths below are relative to `work/agents/resume-jolt-bridge-contact/source/`.

1. **Current validator no longer matches the recorded run's source hash.**
   `tools/jolt_bridge_contact_probe/validate_contact_probe.gd:9-17,41-45`
   `work/jolt_bridge_contact_probe/validation.log:698,703`
   The log records validator SHA-256 `d3c93197...e243034`; the current file hashes to `19616891...bbc1`. It was modified concurrently during this review. The recorded result remains interpretable, but the current working tree is not the exact tested validator. Re-record against a frozen tree before treating it as final evidence.

2. **The negative-control documentation promises more than the runner enforces.**
   `tools/jolt_bridge_contact_probe/README.md:45-48`
   `tools/jolt_bridge_contact_probe/run_validation.sh:84-89`
   The README requires “no ledger event may remain,” but the runner only requires the two named failures and passing summaries. An unrelated non-wall ledger event would not fail the gate. The recorded no-wall run does have `ledger_event_count=0` at `validation.log:703`, so the recorded result satisfies the stronger statement even though future runs are not gated on it.

3. **Source identity covers selected files, not the complete executed snapshot.**
   `tools/jolt_bridge_contact_probe/validate_contact_probe.gd:9-17`
   `tools/jolt_bridge_contact_probe/run_validation.sh:54-55`
   The runner copies all of `src`, `scenes`, `assets`, and `content`, but hashes only twelve files. Course JSON, baked-scene dependencies, other production scripts, assets, the runner, and README are outside the hash manifest. The README's “identify the tested source” wording at `README.md:50-58` should therefore be read as selected-file identity, not complete reproducibility. This is a provenance limitation, not evidence against this run.

4. **The retained `validation.log` cannot itself prove exit status or final runner PASS.**
   `tools/jolt_bridge_contact_probe/README.md:79`
   `tools/jolt_bridge_contact_probe/run_validation.sh:97-102`
   The runner writes final PASS outside `LOG_FILE`. `validation.log` ends with the negative summary. The separate `work/jolt_bridge_contact_probe/final-run.log` does contain `[jolt-contact-probe] PASS`, but neither file records the numeric process exit status. This is a documentation/evidence packaging gap only.

## What I verified

- **Wall attribution:** `validate_contact_probe.gd:96-106,165-186` requires a retained, committed, valid `sparrow.0` front event above 5 m/s, no second car, contact on the exact box face with matching normal, and a ray resolving to the wall collider. The recorded event satisfies these conditions: wall origin `[-1.6, 0.8753216, -15.2766590]`, half-depth `0.25`, contact `[-0.7, 0.0503263, -15.0266590]`, normal `[0,0,1]`, collider `360810817087` (`validation.log:698`).
- **Omission evidence:** event tick 144 is inside `[144,156)` and earlier than boundary tick 155; its ID is absent from the boundary report's empty `published` array (`validation.log:698`).
- **Negative control:** identical pre-roll clocks, speed, wall transform, and start-plane position; collision layer disabled; hull crosses from `-2.25` to `0.9495487`; exactly the two intended failures; zero ledger events (`validation.log:703`).
- **Runner pin:** exact version-string comparison against `4.7.2.stable.official.ed1daf0bf` at `run_validation.sh:58,67-70`. This verifies the reported engine version, not binary provenance or an executable digest.
- **Scratch defaults:** defaults resolve under the selected project's `work/jolt_bridge_contact_probe`, with stage, lock, and log overridable; `TMPDIR` and XDG directories are private to the stage, `.godot` caches are removed from the copy, and `HOME` is not overridden (`run_validation.sh:25-33,53-62`).
- **Signal cleanup:** traps cover HUP/INT/TERM; the background process group is terminated and then killed if necessary; stage removal is trapped on exit (`run_validation.sh:34-52`). I inspected a live invocation and confirmed `timeout`, `lockf`, and Godot shared the timeout process's process group, matching the group-kill branch.
- **Output gates:** import and both modes gate nonzero exits and recognized engine/script errors; positive requires `pass:true`; negative additionally requires `negative_control_passed:true` and both exact failure lines (`run_validation.sh:66-91`).
- **Hashes:** all logged production hashes and `contact_probe.gd` matched the archive when checked. The current validator mismatch is reported above.

No files were edited and no network commands were run.
