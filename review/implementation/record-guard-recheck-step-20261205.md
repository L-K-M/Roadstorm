Reviewer route: StepFun Step 5 via OpenCode

# Guard probe scoped recheck

## Scope and method

Static recheck of the revised `tools/record_entry_lab/guard_probe.gd` against the findings in `REVIEW.md`. No code or tests were executed. No environment variables were set and no paths outside the repository were accessed.

## Verdict

**The prior ambient-state safety and healthy-path false-positive findings are addressed. No blocking probe-correctness issue remains in static review.**

The revised probe now uses isolated per-case profile paths, creates a real saved profile for saved-owner cases, and checks the important ownership, mode, event, and UI-error properties. Remaining limitations concern direct flag injection, narrow storage assertions, and CI integration rather than the guard behavior itself.

## Addressed findings

### Ambient profile safety: addressed

`guard_probe.gd:4-19` creates a unique `user://record-guard-<pid>-<ticks>` folder and assigns a distinct `profile-<serial>.json` plus backup path to every menu before it enters the tree. This activates the menu's explicit path seam and avoids the default `user://roadstorm-profile.json` state. Each of the eight cases receives a new serial and path, so cases do not share profile bytes.

The probe no longer depends on or intentionally mutates the user's normal profile. The unique folder is reported at `guard_probe.gd:75` but not removed, which is minor cleanup hygiene rather than a profile-safety defect.

### Healthy saved-profile false positive: addressed

For each saved-owner case, `guard_probe.gd:54-60` calls `_on_save_pressed()` and then requires `_has_valid_profile`, both refusal flags false, and an existing primary file. This rules out the prior `NOT_FOUND` case where a default profile could be bound and labeled `SAVED` without any saved profile.

The world assertions at `guard_probe.gd:67-73` now verify initialization, the requested mode, exact menu-session identity, `SAVED` persistence, `player_one` profile identity, and a non-empty saved event ID. Guest assertions still require no saved session and `MEMORY_ONLY` persistence.

### Weak UI-error assertion: addressed

`guard_probe.gd:41-46` now requires the status label to be visible, the text to begin with the correct `Time Attack refused:` or `Arcade Rush refused:` prefix, and the text to contain the expected cause detail: `restore or recover` for load refusal or `read-only` for write refusal. A swapped mode or swapped cause no longer passes.

### Scene settling: improved

Both refusal and allowed paths wait three process frames after invoking the handler (`guard_probe.gd:39-40` and `guard_probe.gd:65-66`), reducing the risk that scene replacement or race initialization is observed before it settles.

## Remaining limitations

### Direct flag injection and direct handler calls remain

Refusal cases still set `_profile_load_refused` or `_profile_write_refused` directly and call the handlers directly (`guard_probe.gd:30-38`). Allowed cases also call handlers directly (`guard_probe.gd:61-64`). Therefore this probe does not establish that real unreadable or unwritable profile states set the flags, or that the wired button signals reach these handlers. It remains a focused guard probe, not end-to-end entry proof.

The storage assertion is also narrower than a full no-write proof: `guard_probe.gd:33-34` and `guard_probe.gd:47-48` compare only primary-file existence, not content hashes, backup files, markers, or other recovery artifacts.

### uncovered edge cases remain

The refusal loop still sets exactly one refusal flag at a time, so the both-flags-set precedence case is not exercised. The Guest ownership check does not assert that `_solo_event_id` is empty, and the UI check uses the label's local `visible` property rather than `is_visible_in_tree()`. These are minor coverage gaps, not contradictions of the revised behavior.

### CI integration remains absent

No source reference to `guard_probe.gd` or `RECORD_GUARD_PROBE` exists outside the probe itself. The canonical record-entry runner still invokes `record_entry_probe.gd` (`tools/record_entry_lab/run_probe.py:108-116`) and records source hashes only for that probe and the runner (`run_probe.py:148-152`). Thus a revised guard-probe pass is not automatically executed or attested by the existing runner or CI path.

## Verification limits

No runtime result is claimed. Statically, the revised probe resolves the prior safety and false-positive findings for its intended focused scope, but direct flag injection and missing CI wiring still limit what a passing result would prove.
