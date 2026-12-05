# Scoped review: corrupt-profile Quick Race guard

Date: 2026-12-05

Method: read-only source and evidence review. No scripts, Godot, lint or typecheck were run. `HOME` was not set or overridden.

## Verdict

**Scoped pass.** The added guard closes the non-Guest load-refused Quick Race gap without changing Guest or other-mode policy. No new in-scope defect found.

## Findings

- The guard at `work/agents/resume-profile-write-refusal/src/boot/main_menu.gd:925` is the first handler check. It covers every non-Guest `_profile_load_refused` state and returns before course/car validation, Flow state mutation, profile binding or scene change. The status gives a recovery action.
- The regression at `work/agents/resume-profile-write-refusal/tools/menu_save_lab/local_profiles_checks.gd:150` creates corrupt slot 4, confirms refused/default identity and invalid publication, then asserts unchanged scene, actionable status and exact `PackedByteArray` equality.
- Red/green evidence is sensitive: `load-refusal-red.log` reports 51 checks with exactly the two expected failures, scene change and recovery message; `load-refusal-green.log` reports 51/51 passing. The corrupt-byte assertion passes in red, isolating the defect to race entry and messaging.
- Corrupt bytes remain retained. The no-valid-snapshot recovery path only reads slots (`src/save/snapshot_recovery.gd:180`), and the new handler performs no I/O. The test compares exact bytes after the refused press.
- Guest policy is preserved: Guest selection clears `_profile_load_refused`, sets `_profile_write_refused`, and the `not _guest` exemption permits memory-only Stock Quick Race. Existing checks confirm no bound session and unchanged top-level saved files. The previously noted Guest finish/rematch reward semantics remain separate and are not closed by this guard.
- Other modes remain unchanged: Practice, Join, local lobby and Career already refuse load-refused non-Guest profiles; Time Attack and Arcade Rush remain non-credit paths. Quick Race is the credit-paying menu entry this guard closes.

## Evidence notes

- Candidate `main_menu.gd` and `local_profiles_checks.gd` byte-match the green source. Red and green validation projects have distinct names, `Roadstorm Profile Write Validation red d8ca810` and `Roadstorm Profile Write Validation green d8ca810`; the runner stages private `HOME`/XDG paths.
- The retained red-source test copy is the older 48-check version, while the red log reports 51 checks. The exact red invocation is not retained, so the script-path provenance cannot be audited, although the 51-check failure/pass comparison is internally consistent.
