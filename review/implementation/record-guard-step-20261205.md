Reviewer route: StepFun Step 5 via OpenCode

# Resume record guard review

## Scope and method

Static, read-only review of `candidate.diff` and `tools/record_entry_lab/guard_probe.gd`, with supporting context read from the same source snapshot. No tests were run and no source files were changed. No environment overrides, quarantine paths, external directories, or helpers were used.

## Verdict

**Request changes to the probe. No production-code blocker was found.**

The diff correctly refuses non-Guest Time Attack and Arcade Rush entry when profile loading or writing is refused, while preserving Guest and healthy saved-profile entry. The probe, however, is not reliable standalone evidence for all requested paths because it depends on ambient profile data, can falsely pass the healthy saved-profile case without a saved profile, and checks the UI error too weakly.

## Findings

### 1. Medium: the probe uses ambient `user://` profile state

`guard_probe.gd:9-16` and `guard_probe.gd:32-50` instantiate the real menu without assigning `_primary_path` or `_backup_path`. The menu therefore loads the default `user://roadstorm-profile.json` and backup during `_ready` (`src/boot/main_menu.gd:112-123`). Profile recovery can perform recovery writes, including conflict-marker writes, so the probe can both depend on and affect the user's real profile state.

This makes the saved-profile cases nondeterministic: corrupt, missing, contested, or read-only ambient data changes the result. The companion `record_entry_probe.gd:152-163` demonstrates the required isolation by assigning explicit test paths before adding the menu to the tree. `run_probe.py:108-116` invokes that companion probe, not `guard_probe.gd`, so the guard probe is not currently part of the existing runner evidence.

### 2. Medium: the healthy saved-profile assertion can pass with no saved profile

The saved-path check at `guard_probe.gd:47-50` only requires a non-null session and `SAVED` persistence. A `NOT_FOUND` profile load leaves `_profile_load_refused` and `_profile_write_refused` false, creates a session, and sets `_has_valid_profile` to false (`src/boot/main_menu.gd:364-369`). `_open_solo_race` still binds that session and default profile when both refusal flags are false (`src/boot/main_menu.gd:1031-1032`), and `bind_solo_profile` marks it `SAVED` (`src/presentation/race_world.gd:1997-2002`).

Consequently, the probe can report a healthy saved-profile pass when no saved profile exists. It should assert `_has_valid_profile`, both refusal flags false, the expected profile identity, and that the world received the menu's exact session.

### 3. Medium: the UI error assertion does not verify mode or cause

`guard_probe.gd:22-25` accepts any status containing the substring `"refused"`. A Time Attack failure showing an Arcade Rush message, or a load-refusal message shown for a write refusal, would still pass. That does not establish the requested mode-specific UI behavior.

The production strings themselves are correctly mode-specific and actionable (`candidate.diff:9-14` and `candidate.diff:22-27`), and `ProfileStatus` is a normal visible label in `scenes/main_menu.tscn:208-213`. The test should assert the exact mode prefix and the expected load-versus-write explanation, preferably also checking that the label is visible in the tree.

### 4. Low: refusal coverage is guard-unit coverage, not real entry coverage

`guard_probe.gd:15-20` injects refusal flags and calls the handlers directly. This verifies the new early returns, but it does not verify that real unreadable or unwritable profile states set those flags, that the wired button signals reach the handlers, or that refused entry leaves storage unchanged and allocates no race world. The companion `record_entry_probe.gd:62-96` covers real corrupt JSON, an external writer conflict, button signal emission, scene state, and storage hashes.

Additional uncovered edges are both refusal flags being true, where the production load guard takes precedence, and healthy-path mode/record semantics such as the expected `event_config.mode` and saved event ID. These are test gaps rather than defects in the added guards.

## Production behavior assessment

- Non-Guest load refusal: both handlers return before selection validation or race creation and show a mode-specific recovery message.
- Non-Guest write refusal: both handlers return before race creation and show a mode-specific read-only message.
- Guest: bypassing `_profile_write_refused` is correct because Guest intentionally sets that flag; `_open_solo_race` binds Guest as memory-only.
- Healthy saved profile: the new conditions are false and the existing saved-session binding path remains unchanged.
- Both flags set: the load message wins consistently in both handlers, which is reasonable and deterministic.

## Verification limits

No runtime or test result is claimed. The production diff passes static review for the requested guard behavior, but `guard_probe.gd` should be isolated and strengthened before its pass is treated as complete verification.
