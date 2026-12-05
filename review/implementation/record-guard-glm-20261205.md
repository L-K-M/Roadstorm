Reviewer route: GLM 5.3 Flash via Mistral Vibe

# Independent review: Time Attack / Arcade Rush record-entry guards

Reviewer: GLM (read-only, static). Date: 2026-12-05.

Scope:

- `work/agents/resume-record-entry/source/src/boot/main_menu.gd` compared
  against `src/boot/main_menu.gd` (main checkout).
- `work/agents/resume-record-entry/source/tools/record_entry_lab/guard_probe.gd`.

Constraints honored: no tests run, no git mutations, no HOME/home/CODEX_HOME
overrides, no quarantine access, no helpers, no reads outside the repository.
Everything below is static analysis; nothing here was executed, so probe
pass/fail claims are not verified by this review.

## Diff summary

The two source trees differ in exactly one content file plus the new
`tools/record_entry_lab` package (`guard_probe.gd`, `record_entry_probe.gd`,
`run_probe.py`) and a renamed `config/name` in the worktree's
`project.godot` ("Roadstorm Record Entry Guard 20261205"). In `main_menu.gd`
the only change is 12 added lines: two guard clauses at the top of
`_on_time_attack_pressed` and `_on_arcade_rush_pressed`, mirroring the
existing guards in `_on_race_graybox_pressed`:

- `_profile_load_refused and not _guest` -> mode-specific "refused: restore
  or recover the profile first."
- `_profile_write_refused and not _guest` -> mode-specific "refused: profile
  is read-only. Resolve or reload the profile first."

## Findings: main_menu.gd

### F1 (fix confirmed, important): base silently started unbound solo races

In the base tree, with a load or write refusal active, Time Attack and
Arcade Rush still entered the race: `_open_solo_race` skips
`world.bind_solo_profile(...)` when either refusal flag is set, so the race
ran with `_solo_profile_session == null`. Records were silently unwritten;
`race_world.gd:2045` (`_save_time_attack_record`) only reports "Profile
unavailable. Personal best not saved." at race end, after the run is
already spent. Quick Race already refused entry at the menu. The worktree
guards close this gap and match Quick Race's wording and check order. This
is a real correctness/UX fix, not a cosmetic one.

### F2 Guest behavior preserved

Guest state sets `_profile_write_refused = true` and `_profile_load_refused
= false` (`_select_profile_slot(0)`); the guards' `not _guest` qualifier
correctly exempts Guest, and `_open_solo_race` still calls
`world.bind_guest_profile()` (MEMORY_ONLY persistence, no session). Guest
healthy behavior is unchanged by the diff.

### F3 Healthy behavior preserved

The change is purely additive at function entry. With a healthy saved
profile both flags are false, so the guards never fire and control flow is
byte-identical to base. `_garage_racing_available()` already forced the Solo
Configuration selector back to Stock under refusals, so Garage selection
cannot bypass the new guards either.

### F4 Minor: quarantine-state wording

When the profile load refused with `no_valid_snapshot`, the actual recovery
action is the Save button, which becomes "Create new profile (quarantine
old)" after `_quarantine_offered`. The new Time Attack / Arcade Rush
messages say "restore or recover the profile first" and do not mention that
path. This matches the existing Quick Race message verbatim, so it is
consistent with the established pattern, but the wording is slightly
imprecise for the quarantine case.

### F5 Minor: refusal precedence over course/car validation

The guards now fire before course/car selection checks, so a user with both
a refused profile and no valid course sees the profile message. This is the
same precedence Quick Race uses and is the right order (profile repair is
the blocking action), but it is a visible UX ordering change for the two
modes.

### F6 Minor: no committed test coverage

`tests/` is unchanged and contains nothing referencing
`_on_time_attack_pressed` or `_on_arcade_rush_pressed`. Coverage for the
new guards exists only in the lab probes below, which are not part of
`tools/ci/ci.sh`. No test regression found; a coverage gap only.

## Findings: guard_probe.gd

### F7 (main probe finding): not wired into any runner

`run_probe.py` executes `tools/record_entry_lab/record_entry_probe.gd` and
matches the marker `RECORD_ENTRY_RESULT` with its own expected-red failure
labels ("remained on real menu", "visible mode-specific profile refusal",
"no RaceWorld without a profile session"). `guard_probe.gd` prints
`RECORD_GUARD_PROBE` with a different vocabulary ("changed scene", "no
refusal message", "did not start", "wrong ownership") and no other file
references it. It is an ad-hoc manual probe; it cannot be substituted into
the runner and nothing runs it. Drift and duplication risk.

### F8 (probe strength): white-box injection proves wiring, not the refusal path

The probe sets `menu._profile_load_refused` / `menu._profile_write_refused`
directly after `_ready`, then presses the mode handler. That proves only
that the guard clauses read the flags. It does not prove a real load or
write refusal ever reaches those flags. `record_entry_probe.gd` covers this
end to end (corrupt primary bytes for the load case; an external writer
advancing the generation plus `_on_save_pressed()` for the write case), and
also covers Quick Race and Practice, storage-write absence via directory
hashes, and `_solo_event_id` allocation. `guard_probe.gd` is a strict
functional subset with weaker checks.

### F9 (probe strength): the "saved" healthy case is weak and environment-dependent

The `saved` case never seeds a profile and uses the real `user://`
slot-1 paths (no `_primary_path`/`_backup_path` seam). It asserts only that
`world._solo_profile_session != null` and persistence == SAVED. Because
`bind_solo_profile` (`race_world.gd:1999`) sets SAVED persistence whenever
`ProfileStore.serialize_profile` succeeds, this check passes even with no
profile on disk and `_has_valid_profile == false`. It does not verify
profile identity binding, `_solo_event_id`, unchanged storage, or the
absence of refusal messages. Its result depends on whatever happens to be
in the ambient `user://` directory.

### F10 (probe hygiene): isolation depends on the manual project rename, single-frame settle

The probe does not set a per-case data dir or custom user dir. Within this
worktree it is isolated from real Roadstorm storage only by the manually
renamed `config/name`, which redirects `user://` to a fresh app_userdata
directory. Run elsewhere against the standard project name, a load that
triggers backup promotion could write to whatever `user://` resolves to
(the same recovery flow that reports "promoted it under a profile lease").
The created user directory is never cleaned up. After pressing the button
the probe awaits exactly one `process_frame`; `record_entry_probe.gd` uses
12 frames. `change_scene_to_node` defers the scene swap, so one frame is
tight and can be flaky.

## Regressions assessed

- No test regressions: `tests/` untouched; no existing assertions conflict
  with the guards.
- No UX regression for Guest or healthy profiles (F2, F3).
- Behavior change for refused profiles in the two modes is the intended
  fix (F1); messages are mode-specific and actionable.
- No unrelated changes in the menu file; no doc updates for the new
  refusal states in `docs/STATUS.md` or `CHANGELOG.md` (minor).

## Verdict

- `main_menu.gd`: approve. Minimal, correct, and consistent with the
  existing Quick Race guard pattern; it fixes a real silently-unrecorded
  entry path for Time Attack and Arcade Rush while preserving Guest and
  healthy behavior. Findings F4 and F5 are minor wording/precedence notes;
  F6 is a coverage gap, not a defect.
- `guard_probe.gd`: do not merge as a deliverable. It is a scratch-grade
  probe that is superseded by `record_entry_probe.gd` + `run_probe.py`
  (F7, F8, F9) and has isolation caveats (F10). Either fold its mode
  coverage into `record_entry_probe.gd` (which already covers these two
  modes) or wire it into a runner with seeded seams; as written it adds
  drift risk without adding proof.

Nothing was executed for this review; probe pass/fail status is unverified.
