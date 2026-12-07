# Release review: github-release (deepseek-v4-pro)

Change under review: work/agents/github-release/fix.diff (against 6cdd07a), applied on main 8f8eaf8 at work/agents/rel-verify/source/.

Owner decisions: docs/evidence/owner-decisions-20261207.md.
Evidence: docs/evidence/github-release-20261207.md (added by the change; the path does not exist on 6cdd07a).
Worker logs: work/agents/github-release/.

## 1. Release workflow (.github/workflows/release.yml, native-launch.yml)

No important findings.
- Triggers: push tags `v*` + workflow_dispatch (`dry_run` boolean, default true). Mode step derives `publish` from event/input; `dry_run=false` requires a tag ref.
- Permissions: top-level `contents: read`; `build` and the reusable `hosted-launch` inherit read; only `publish` has `contents: write`, and uses `GITHUB_TOKEN` (`${{ github.token }}`) alone. No other secrets, no `id-token`.
- Tag/version validation (identity step, release.yml:255-289): `assemble.py identity` re-reads the committed `config/version`; requires checked-out commit == `GITHUB_SHA`; for a tag, requires `GITHUB_REF_NAME == "v<version>"` and the tag object to point at the commit. All comparisons are quoted string tests; no eval, no injection from tag names or inputs.
- Pinned action SHAs present (checkout v7.0.1, download-artifact v8.0.2, upload-artifact v7.0.2) with `digest-mismatch: error`.
- Engine/templates: `install_pinned_editor.sh` checks `editor_archive_sha512` before extraction and `editor_sha256` before the binary runs; `ci.sh verify-templates --archive` before `install-templates` and `verify-templates --dir` after.
- NOT_FOR_DISTRIBUTION refused at two layers: assembler `--intent prerelease` (assemble.py:3740-3747) and the publish job `case` (release.yml:441-454) which only accepts DEVELOPMENT_PRERELEASE / DISTRIBUTION_CANDIDATE. Prerelease marked via `gh release create --prerelease`.
- Artifact integrity: publish re-runs `sha256sum -c SHA256SUMS` and re-checks manifest status/commit/version == tag.
- Minor: identity relies on `git rev-parse refs/tags/<ref>^{commit}` existing in the shallow checkout; never executed on GitHub (flagged unverified in the evidence).

## 2. Assembler state machine and tests

No important findings.
- `distribution_status` (assemble.py:409-422) yields DEVELOPMENT_PRERELEASE only when every blocker is one of the five `gate:m9_2_*`/`m9_3`/`m8_6` gates; any other blocker (publication gates, `release_excluded_candidates`, `unregistered_assets`, `bundle_identifier`, `product_title`, `prerelease_version`, `release_notes`, `smoke_purpose`, `platforms_incomplete`) keeps NOT_FOR_DISTRIBUTION.
- `--intent prerelease` refuses NOT_FOR_DISTRIBUTION; `--intent distributable` refuses anything but DISTRIBUTION_CANDIDATE.
- Verified by running `tools/release_package/run_tests.sh`: suite PASS (64 tests) and all six mutation probes detected (always-distributable, accept-unstamped, unbound-snapshot, prerelease-on-any-blocker, prerelease-any-version, prerelease-unlabelled).

## 3. Native journey in shipped binaries (src/boot/native_journey.gd, boot.gd)

No important findings.
- boot.gd:1939-1950 loads the journey only when `OS.get_cmdline_user_args()[0] == "--roadstorm-journey"` (i.e. args after `--`); a normal boot is unchanged and the race code is not otherwise reachable.
- race-save refuses to write unless `session.load()` returns `NOT_FOUND` (native_journey.gd:2122-2126), so an existing or unreadable profile is never overwritten. readback and licenses are read-only.
- Minor: the journey writes a fresh "Journey Racer" profile to `user://roadstorm-profile.json`, the game's real primary profile path (profile_session.gd:45), when invoked manually with `-- --roadstorm-journey race-save`. It cannot corrupt an existing profile, but a manual run on a machine with no profile would create one in the real user-data directory. Accidental trigger is effectively impossible (requires the literal `-- --roadstorm-journey` on the command line).

## 4. Asset registry and validator

No important findings; three minors.
- `release_basis` matches the owner's words exactly: `statement` is "Anything an LLM made is fine to use." (owner-decisions-20261207.md line 12), `scope` paraphrases the applied column, `record` names the decision file. Validator requires all five fields, a real ISO date, and an existing record under `docs/evidence/` or `provenance/`, and keeps `review.status` pending (manifest_validator.py:2348-2423, 2619-2645).
- Unregistered paths are blocked by the `unregistered_assets` blocker (assemble.py:1016-1019). Rejected entries with `release_inclusion: true` are rejected by the validator (`unapproved-release`).
- Minor (defense-in-depth): the assembler's `check_release_candidates` (pack_inventory.py:634-681) only excludes `release_inclusion is false` entries and does not itself re-validate the basis of a `true` entry; `release.yml` never runs `validate_manifest.py` (it runs in `ci.yml`). A committed registry edited to mark a rejected/unbased entry `release_inclusion: true` would pass the assembler but fail `ci.yml`.
- Minor: the owner was asked about "38 entries"; the change applies the same approval to 39 (the new `car.visual_family_manifest`, an `llm_script_generated` metadata file, covered by the blanket statement).
- Minor: `branding.app_icon` limitations still state "The product title (PLAN M9.6) is still open" (manifest.json) although `m9_6_title` is now closed.

## 5. Bundle identifier and save paths

No findings. `io.github.l-k-m.roadstorm` is a valid reverse-DNS from `l-k-m.github.io`; Godot derives `user://` from `config/name` ("Roadstorm Racer!", unchanged), and no App Sandbox is set, so the save location does not move. KNOWN_ISSUES.txt documents the correct per-platform `app_userdata` paths.

## 6. Player documents accuracy

No findings. CONTROLS.txt matches `binding_preset.gd` keyboard/gamepad defaults exactly (steer A/D+arrows, throttle W/up, brake S/down, handbrake Space/A, camera C/Y, reset R/X, rear-view Shift/RB, pause Esc/Start). KNOWN_ISSUES.txt honestly states ad-hoc/unnotarized macOS, no Windows 11 or Linux desktop verification, no human play, LLM-authored assets. RELEASE_NOTES.txt has the `## 0.1.0-dev.1 (development pre-release)` section matching `config/version`. No claim exceeds the evidence.

## 7. Evidence accuracy

No important findings.
- Evidence's "Not verified" list is accurate: the workflow, hosted Linux/Windows journeys, template install on a macOS runner and `gh release create` never ran; only the macOS journey ran (Apple Silicon). Owner approval is explicitly not claimed as a review.
- Re-verified locally: `test_assemble.py` 64 OK + 6 probes; `test_manifest_validator.py` 201 OK (14 skipped) and `validate_manifest.py --check-hashes` PASS; `test_launch_native_package.py` 10 OK; `shellcheck` on release.sh and install_pinned_editor.sh clean.
- The `actionlint rc=1` in work/agents/rel-verify is a harness artifact: it resolves `./.github/workflows/native-launch.yml` against the outer checkout's stale copy (no `workflow_call.inputs`). In a clean scratch repo holding both updated files, `actionlint` is clean.

VERDICT: No important findings remain. The release pipeline is safe and honest on every review item; only minor items (a stale M9.6 line in the icon entry, a defense-in-depth gap where the assembler trusts the registry basis validated only by ci.yml, and the journey writing to the real profile path when manually invoked) are worth a follow-up.
