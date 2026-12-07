# GitHub release pipeline and owner release decisions, 2026-12-07

Draft record by a Claude Code worker (`claude-opus-5-5`), rebased onto
`8f8eaf8` after review round 1. It applies the owner decisions in
`docs/evidence/owner-decisions-20261207.md` and adds a GitHub Releases
pipeline. It is not M9 acceptance and not platform verification. No project
commit, tag or push occurred and nothing was published; only private scratch
repositories in the worker's job directory received commits and one local
tag. The release workflow has never run on GitHub.

## What changed

- Gates (`tools/release_package/release_gates.json`): `m9_6_title`,
  `m9_6_destination` and `m9_7_publication` are closed with that owner record
  as evidence. `m9_2_macos`, `m9_2_windows`, `m9_2_linux`, `m9_3_quarantine`
  and `m8_6_rights_audit` stay open.
- Asset inclusion: the owner was asked about 38 registry entries; the
  approval ("Anything an LLM made is fine to use.") is applied to all 39 now
  registered, including the new `car.visual_family_manifest` (an
  LLM-generated metadata file the statement covers). Each entry carries
  `review.release_inclusion: true` and `review.release_basis`
  (`kind: owner_approval`, date, record path, the owner's words, scope).
  `review.status` stays `pending`, and `perceptual_review` and `limitations`
  still say that no listening, visual or play review happened. The validator
  accepts owner approval as a separate basis only when every basis field is
  present and the record exists; a rejected entry still cannot ship.
  `assets/audio/race_theme_manifest.json` is now an output of
  `music.race_theme_candidate_01`. The `branding.app_icon` limitation now
  records the decided title instead of an open M9.6.
- Release-inclusion guard (review round 1): export smoke only excludes
  `release_inclusion: false`, so a rejected entry marked for release used to
  pass. `release.yml` now runs `validate_manifest.py --check-hashes` before
  building, and `assemble.py` itself refuses, before writing anything, any
  entry marked for release whose review is `rejected` or that has neither an
  approved review nor a complete owner approval whose record is in the
  candidate (that record is then bound like gate evidence).
- Identity: the macOS bundle identifier is `io.github.l-k-m.roadstorm`.
  Godot derives `user://` from `config/name`, and the preset has no App
  Sandbox, so no save location moves.
- Version: `project.godot` `config/version` is `0.1.0-dev.1`. A release tag is
  exactly `v` + that value; `scripts/release.sh` and the workflow refuse any
  other tag.
- Pre-release labelling (`assemble.py`): `DEVELOPMENT_PRERELEASE` when the
  only blockers are the five platform and rights gates above, with
  `DEVELOPMENT_PRERELEASE.txt`, open gates and unverified platforms in the
  README, `BUILD_INFO.json`, manifest and `RELEASE_NOTES.md`. Any other blocker
  keeps `NOT_FOR_DISTRIBUTION`. Intent `prerelease` refuses
  `NOT_FOR_DISTRIBUTION`.
- Player documents (`tools/release_package/player/`): `CONTROLS.txt` now
  describes the three control paths as they are: solo races (P pause, Escape
  leave, R race again or restart, G ghost, no camera, look-behind or reset),
  local lobby races (C/Y camera, Shift/RB look-behind, Escape/Start pause; the
  reset binding does nothing in races) and the keyboard-only Tutorial (hold R
  to reset). `KNOWN_ISSUES.txt` lists the solo/lobby difference and calls the
  first-cup length a reference-pace model estimate, not playtest data. No
  product control was changed.
- Release workflow (`.github/workflows/release.yml`): see "How to run it".
  `tools/toolchain/pin/engine.txt` records `editor_archive_sha512` for the
  macOS editor (matched on 2026-11-26, re-read from the publisher's
  `SHA512-SUMS.txt` today); `install_pinned_editor.sh` checks it before
  extraction and the binary digest before execution.
- Hosted journey: official 4.7.2 export templates refuse `--script`,
  `--main-pack` and scene overrides, so the game carries a packed self-test,
  `src/boot/native_journey.gd`, reached only when the first user argument is
  `--roadstorm-journey`. After review round 1 it keeps every profile file,
  backup, lock and recovery marker under `user://native-journey/`, which the
  game never reads. `launch_native_package.py --journey` plants a valid
  sealed canary pair (generation 1 primary, newer generation 2 backup,
  `tools/export_smoke/canary/`) at the real `user://roadstorm-profile.json`
  before the first phase and requires it byte-identical, with no new
  sibling, after the last. One `ProfileSession.load()` of that pair in the
  4.7.2 editor promoted the backup and left two `.recovery-*` copies, so the
  check catches a journey that merely loads the player's profile.

## Checks run on the rebased tree

| Check | Result |
| --- | --- |
| `tools/ci/ci.sh ... all` (private `config/name`, restored afterwards) | PASS: import, validate (658 scripts, 0 failures), self-test 281/281, 26 headless checks, both exit-code proofs |
| `tools/release_package/run_tests.sh` | 70 tests pass; all seven mutation probes detected, including a skipped registry check |
| `tools/asset_manifest/run_tests.sh`; `validate_manifest.py --check-hashes` | PASS; PASS (0 errors, 0 warnings) |
| `tools/car_visual_lab` registry test and `--check` | OK; 13 entries, 139 outputs match |
| `test_pack_inventory.py`, `test_common.sh`, `test_launch_native_package.py` | 31 OK; 323 pass, 0 fail; 11 OK (a mutant that ignores the canary fails three cases) |
| `actionlint` 1.7.12 with shellcheck (isolated git repository); shellcheck on the new shell scripts | clean |

End to end on a private candidate (the rebased tree with the committed stamp
placeholder and a private `config/name`, scratch commit `5e3d97e55856`):

| Command | Result |
| --- | --- |
| `run_export_smoke.sh --purpose release` | exit 0; three packages; notices and macOS headless launch PASS |
| `assemble.py assemble --intent prerelease --repo` | refused, nothing written: 6 blockers |
| `assemble.py assemble --repo`; second assembly; `verify`; `shasum -c` | 3 archives, codesign PASS; byte-identical; PASS; 5/5 OK |
| `launch_native_package.py --archive <macOS zip> --journey --expect-stamped` | boot PASS; race 10/10, read-back 5/5, Licenses 5/5 (74 documents); canary pair byte-identical, no new sibling |
| Same candidate with one entry set to `rejected` | validator exit 1; Linux export smoke still PASS; assembler refused before writing |

The six blockers are the five open gates and `product_title`, which exists
only because of the private `config/name`. Without it the candidate's own
`distribution_status()` returns `DEVELOPMENT_PRERELEASE`. That is derived, not
observed: a real-name candidate was not assembled because its macOS launch
would use the real `user://` directory on this host.

## How to run it

After integration: Actions > release > Run workflow on `main` with `dry_run`
true. It validates the registry, builds, assembles with intent `candidate`,
runs the macOS journey and the hosted Linux and Windows journeys, and uploads
the `release-packages` artifact; it publishes nothing. To publish the first
pre-release, tag the integrated commit `v0.1.0-dev.1` (for example
`scripts/release.sh 0.1.0-dev.1 --push`). The tag run assembles with intent
`prerelease`, so `NOT_FOR_DISTRIBUTION` fails before anything is uploaded, and
the publish job creates a GitHub pre-release only after every earlier job
passed.

## Not verified

- The release workflow, the hosted Linux and Windows journeys, template
  installation on a macOS runner and `gh release create` have never run.
  Only the macOS journey ran, on this Apple Silicon host.
- Windows Server 2025 is not Windows 11, and the hosted runners have no GPU,
  display session, audio device or controller. The journey renders nothing
  and drives no menus, lobby, physics or input. M9.2 and M9.3 stay open.
- The controls in `CONTROLS.txt` were read from the code, not played.
- Owner approval is not a review: no asset was listened to, looked at or
  played.

## Integration and reviews

Integrated by the coordinator on main `5dbf8ad` (the round 2 diff was cut
against `8f8eaf8`; the intervening commit touches none of its files).

Coordinator checks:
- Round 1 diff on a fresh `8f8eaf8` tree: release `run_tests.sh`, the asset
  manifest suites and `--check-hashes`, the three export smoke suites and
  `scripts/release.sh --check` passed. actionlint is clean in an isolated
  git repository (run inside `work/` it read the outer checkout's older
  `native-launch.yml`). `ci.sh all` failed only two macOS export self-test
  cases under heavy host load; a direct `run_tests.sh` rerun passed
  281/281.
- Round 2 diff on a fresh `5dbf8ad` tree: isolated actionlint, release
  `run_tests.sh` (70 tests, seven probes detected), asset manifest suites
  and hashes, export smoke suites (the launcher suite ran 11 tests) and
  `ci.sh all` (self-test and 26 test checks) all passed.
- After the coordinator's wording fix to `CONTROLS.txt` (Escape goes back
  only where a screen has a back action), release `run_tests.sh` passed
  again.

Reviews (`review/implementation/github-release-{step,deepseek}-20261207.md`):
- DeepSeek round 1: no important findings. Minors: the assembler trusted
  the registry basis (fixed in round 2), the journey wrote the real profile
  path when invoked by hand (fixed), the icon entry's stale M9.6 line
  (fixed), and the 38 versus 39 entry count (recorded above).
- StepFun round 1: three important findings, all applied. The journey
  could change a real profile through snapshot recovery; it now uses its own
  `user://native-journey/` tree, and the launcher checks a planted canary
  profile pair is byte-identical afterwards. A rejected asset could pass the
  release path; the workflow now runs the manifest validator and the
  assembler refuses such entries itself. `CONTROLS.txt` described the lobby
  bindings for every race; it now describes solo, lobby and tutorial
  controls as they are, and `KNOWN_ISSUES.txt` lists the difference.
- StepFun round 2 (scoped recheck): all three resolved; no new important
  finding. Two minors: the menu Escape wording (fixed by the coordinator)
  and a stale 10-test count in the worker's launcher log (the source and
  the coordinator's run have 11).

Not yet run anywhere: the release workflow itself, the hosted Linux and
Windows journeys, and `gh release create`. The coordinator dry-runs the
workflow after this commit and publishes only after a green dry run.
