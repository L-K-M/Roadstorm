# StepFun review rounds, github-release (2026-12-07)

## Round 1


Read-only review of `work/agents/github-release/fix.diff` against `6cdd07a`, checked in
`work/agents/rel-verify/source` at `8f8eaf8`. The isolated project name was ignored.

## 1. Release workflow

No important finding. Tag/dispatch values enter through environment variables, not shell
source; the tag must equal `v<config/version>` and resolve to `GITHUB_SHA`
(.github/workflows/release.yml:60-114). The editor ZIP is SHA-512 checked before `ditto`,
and its executable SHA-256 checked before execution
(tools/release_package/install_pinned_editor.sh:50-70). Templates are checked before
extraction and after installation (.github/workflows/release.yml:124-135). Actions use
full commit SHAs. Permissions are read-only except publish's `contents: write`; checkout
does not persist credentials (:35-36, :232-242). Prerelease intent refuses
`NOT_FOR_DISTRIBUTION` (:147-168); publish rechecks sums, commit, version and tag and uses
`--prerelease` (:250-298). Artifact downloads reject digest mismatches. No injection or
secret exposure found.

## 2. Assembler state machine and tests

No important finding. Only the five named open gates permit `DEVELOPMENT_PRERELEASE`;
excluded candidates, unregistered assets and every other blocker force
`NOT_FOR_DISTRIBUTION` (tools/release_package/assemble.py:432-444, :993-1055). Candidate
findings are recomputed from the PCK and committed registry (:864-884). Prerelease intent
refuses before output; verify recomputes status and checks labels, notes and documents
(:1720-1846). Tests cover publication gates, excluded/unregistered assets, version,
notes, state/label and checksum tampering (tools/release_package/test_assemble.py:473-495,
:656-788). All six probes require the named test to fail
(tools/release_package/run_tests.sh:47-65, :68-122). No unfailable test was identified.

## 3. Native journey in shipped binaries

- **Important:** the journey is not read-only against real saves. Accidental triggering is
  prevented: the first user argument after `--` must be `--roadstorm-journey`
  (src/boot/boot.gd:30-35). But both phases call `ProfileSession.load()` on the real
  `user://roadstorm-profile.json` (src/boot/native_journey.gd:163-170, :235-239). Load
  performs recovery: a newer backup/temp can be promoted over primary after evidence is
  copied, and conflicting valid slots write a persistent `.recovery-conflict.json` marker
  (src/save/snapshot_recovery.gd:210-217, :238-258). The hidden test can therefore change a
  real profile's layout and leave progression writes disabled. The initial save refuses
  unless all slots are absent, and valid profiles are not directly overwritten, but the
  read-only claim is false. Use a dedicated journey path or non-mutating inspection.

Without the driver's sandbox, `race-save` writes the real profile; the driver redirects
HOME/APPDATA/XDG under its logs (tools/export_smoke/launch_native_package.py:91-98).

## 4. Asset registry and validator

The owner words match exactly: "Anything an LLM made is fine to use." The record applies
this to use and release inclusion without claiming perceptual review
(docs/evidence/owner-decisions-20261207.md:12). All 39 entries retain pending reviews and
the dated basis. No rights-record overstatement found.

- **Important:** a rejected asset can pass the release path. The validator rejects
  `status: rejected` with `release_inclusion: true`
  (tools/asset_manifest/manifest_validator.py:2638-2643), but neither release.yml nor
  export smoke runs it. Their policy only excludes `release_inclusion: false`
  (tools/export_smoke/lib/pack_inventory.py:634-647), which the assembler trusts
  (tools/release_package/assemble.py:864-884). A scratch probe with rejected status, true
  inclusion and an owner basis returned `verdict: PASS`, zero excluded assets. Since the
  workflow requires no passing CI run, such a tag can publish the rejected asset. Run the
  manifest validator in the publishing job and fail closed.

Unregistered packed assets do block (tools/release_package/assemble.py:933-943,
:1016-1019). Basis validation checks shape/existence, not semantic truth; this registry
matches the cited record.

## 5. Bundle identifier and save paths

No important finding. Only the macOS bundle identifier changes, to
`io.github.l-k-m.roadstorm` (export_presets.cfg:126). `config/name` and user-data paths do
not change; no `custom_user_dir` or sandbox entitlement is added. Profiles remain under
`app_userdata/Roadstorm Racer!`, primarily `user://roadstorm-profile.json`
(src/boot/main_menu.gd:14-15). `KNOWN_ISSUES.txt:48-51` matches Godot's standard paths.

## 6. Player documentation

- **Important:** generic driving controls contradict the advertised solo race paths.
  Quick Race, Career, Time Attack and Arcade Rush instantiate RaceWorld without
  `local_config` (src/boot/main_menu.gd:1199-1202). That path uses P to pause, Escape for
  the abandon-menu request and R for rematch/restart, with no C camera, R reset or Shift
  rear view (src/presentation/race_world.gd:268-274, :2774-2828, :3062-3084). Its controller
  map has Y rematch and no X reset/RB rear view (src/input/controller_map.gd:29-35). This
  contradicts `tools/release_package/player/CONTROLS.txt:18-21,29-32`. Those bindings exist
  in the local-lobby path (src/input/binding_preset.gd:42-65); distinguish the paths or
  implement the advertised solo controls.

- **Minor:** `KNOWN_ISSUES.txt:38-39` says the first cup "takes" 13 to 16 minutes. STATUS
  calls this a reference-pace model result on assumed places, not playtest data
  (docs/STATUS.md:2194-2199).

Other known issues match STATUS: Classic-only opponents, kinematic default/Jolt budget,
Riviera-only rendered spectacles and listed scenery defects (docs/STATUS.md:2126-2134,
:2287-2319). Platform limits and absent perceptual review are accurate; no M9 acceptance
or target verification is claimed.

## 7. Evidence accuracy

No important finding. Logs support 64 assembler tests/six probes
(work/agents/github-release/rp-tests.log:1-10), the six-blocker refusal
(`asm-c4-prerelease.log:1-7`), three exports (`exports-c4.log:9-29`) and macOS 9/5/5 checks
with 74 notices (`journey/c4-mac/journey-summary.json:5-81`). The editor digest matches
the saved publisher sums (work/agents/godot-SHA512-SUMS.txt:19). This review independently
confirmed actionlint 1.7.12 with shellcheck and both new shell scripts are clean.

Evidence correctly states the workflow, hosted Linux/Windows journeys, macOS-runner
template install and `gh release create` never ran, and real-title prerelease status was
derived, not observed (docs/evidence/github-release-20261207.md:91-96, :110-119). No
M9.2/M9.3 closure or perceptual review is claimed. This review ran no Godot, build,
export, workflow or network operation.

- **Minor:** "Nothing was committed, tagged, pushed or published" (:6-7) is too broad:
  the record documents scratch commit `14d2815e0c31` and a local scratch tag. Say no
  project commit/tag/push occurred.

VERDICT: CHANGES REQUIRED (3 important findings; 2 minor).

## Round 2 (scoped recheck)


Read-only recheck of `work/agents/github-release/fix.diff` against `8f8eaf8`, applied at
`work/agents/rel-verify2/source` on `5dbf8ad`; the private `config/name` is ignored.

## Prior important findings

1. **Native journey profile isolation: resolved.** Both journey sessions are constructed with
   `user://native-journey/roadstorm-profile.json` (`src/boot/native_journey.gd:68-69,175-180,247-248`).
   Locks, backups, temp files, recovery markers and quarantine copies derive from that path. The
   licenses phase reads only `res://` documents, and boot does not hand off to the menu when the
   journey flag is present (`src/boot/boot.gd:30-35`). No phase or early/failure return reaches the
   real profile path. The launcher also redirects user-data environment variables and checks the
   planted canary after success or any phase failure (`tools/export_smoke/launch_native_package.py:104-111,188-234`).

2. **Rejected or basis-less release assets: resolved.** The workflow runs the full manifest
   validator with hash checks before building (`.github/workflows/release.yml:120-122`). The
   assembler independently refuses rejected release-included entries and non-approved entries
   without a complete owner basis whose record exists in the candidate, before creating output
   (`tools/release_package/assemble.py:513-538,1613-1624,1671`). Owner records are read into the
   candidate binding. Excluded candidates and unregistered packed assets remain blockers, and
   publication requires the build and hosted journeys plus checksum/status rechecks.

3. **Player controls: important contradiction resolved.** Solo bindings now match RaceWorld's
   P/Escape/R/G map and controller map; local-lobby C/Shift and Y/RB bindings match
   `BindingPreset`, with R/X documented as unused in races; the tutorial's held-R reset matches
   DriveLab. See `tools/release_package/player/CONTROLS.txt:16-78`, `src/presentation/race_world.gd:268-274,2774-2828`,
   `src/input/binding_preset.gd:42-65`, and `src/boot/game.gd:83-107,194-200`.

## Prior minors

- Resolved: `KNOWN_ISSUES.txt:45-48` now labels the cup length as a reference-pace model estimate.
- Resolved: evidence lines 6-9 distinguish no project commit/tag/push from private scratch commits/tag.

## New findings

- **Minor:** `CONTROLS.txt:10-11` says Escape goes back in menus. The main menu has no
  cancel/back handler, and lobby Escape leaves a joined slot rather than returning to the menu
  (`src/presentation/local_lobby.gd:805-807,954-959`). Qualify this as applying where a back action exists.
- **Minor:** evidence line 83 claims 11 launcher tests, but supplied `r2-lnp.log` and `lnp.log`
  both record 10. The current source defines 11, so the logged evidence is stale or incomplete.

No new important finding.

## Checks

`validate_manifest.py --check-hashes` passed with 0 errors/warnings. Pure probes confirmed rejected,
basis-less and missing-record entries are refused, allowed owner/approved entries pass, and only
the five authorized gates yield `DEVELOPMENT_PRERELEASE`. Five changed Python files parsed;
isolated actionlint was clean; shellcheck was clean on the two new shell scripts. No Godot, build,
export, workflow, network operation, agent, or HOME change was performed.

VERDICT: PASS WITH MINOR FINDINGS (0 important; 2 minor).
