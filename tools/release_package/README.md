# tools/release_package: candidate release archive assembler

Original project code under the Unlicense. Ownership: `tools/release_package/**`,
`assets/branding/**`, the `application/config/version` and
`application/config/icon` keys in `project.godot`, and the build-identifier
footer of the Licenses screen (`scenes/licenses.tscn`,
`src/presentation/licenses_screen.gd`). Groundwork for PLAN M9.1 and M9.4.

This tool turns already verified export-smoke packages into deterministic
archives that carry a build identifier, the selected notices, the project's
CC0 dedication, the AI-content disclosure, an honest README and the player
documents in `player/`. It never exports, signs, notarizes, uploads or
publishes anything itself; `.github/workflows/release.yml` publishes what it
assembles (see "GitHub release workflow"). It labels every archive with one
of three distribution states and never marks one distributable while a
blocker remains.

## Files

| Path | Purpose |
| --- | --- |
| `assemble.py` | `identity`, `assemble` and `verify` commands (standard library only). |
| `release_gates.json` | Committed owner and verification gates (title, destination, publication, M9.2 per platform, M9.3 quarantine test, M8.6 rights audit). A gate closes only with a `docs/evidence/` record at the same commit. The three publication gates are closed by `docs/evidence/owner-decisions-20261207.md`. |
| `player/` | `CONTROLS.txt`, `KNOWN_ISSUES.txt` and `RELEASE_NOTES.txt`, copied into every archive (docs/ is never packaged). `RELEASE_NOTES.txt` must have a `## <version>` section for the project version. |
| `install_pinned_editor.sh` | Release-workflow helper: downloads the macOS editor named in `tools/toolchain/pin/engine.txt`, checks `editor_archive_sha512` before extraction and `editor_sha256` (`tools/toolchain/pin/checksums.txt`) before execution. |
| `icon.py` | Deterministic generator for `assets/branding/roadstorm_icon.svg` (`--write`, `--check`). |
| `test_assemble.py` | Standard-library suite: synthetic smoke outputs around the real notice tooling, refusals, determinism, gates, icon, identity. |
| `run_tests.sh` | Runs the suite, the icon check and seven mutation probes (always distributable, any stamp accepted, snapshot not bound to the archive, pre-release despite another blocker, pre-release for any version, unlabelled pre-release, registry release check skipped); each must fail its named test. |
| `build_identity_checks.gd`, `run_build_identity_check.sh` | Headless Godot check of the Licenses-screen footer: formatter cases, glyph coverage, footer text against the project's own stamp, footer geometry at 1920x1080 and 960x540, and every notice card still loading. Includes a deliberate-failure probe. |
| `../../assets/branding/roadstorm_icon.svg` | Original application icon (CC0). Exports convert it: the presets leave `application/icon` empty, so Godot falls back to `application/config/icon`. |
| `../../assets/branding/build_stamp.json` | Build stamp with `$Format:%H$` placeholders. |
| `../../assets/branding/.gitattributes` | Marks the stamp `export-subst`, so `git archive` writes the exact commit into it. |

## Build identity

The identifier is `<application/config/version>+<first 12 hex digits of the
source commit>`, for example `0.1.0-dev.1+759ff26a1b2c`. The version is a
pre-release SemVer value; no final release number has been chosen.

Version scheme: a GitHub release tag is exactly `v` + `config/version`, so the
first published build is `v0.1.0-dev.1`. Each later build bumps the numeric
suffix (`0.1.0-dev.2`, ...) in its own reviewed commit before
`scripts/release.sh 0.1.0-dev.2 --push` tags it; the script's pre-tag hook and
the workflow both refuse a tag that differs from the committed version. While
release gates are open the version must carry a pre-release identifier
(`prerelease_version` blocker).

The commit is not written by any tool. `tools/export_smoke/run_export_smoke.sh`
freezes its candidate with `git archive <sha>`, and the `export-subst`
attribute makes Git substitute the archived commit and its date into
`assets/branding/build_stamp.json`. The game reads that packed file and shows
`Build <id> | source commit <sha>` in the Licenses screen footer. A working-tree
copy (editor, `ci.sh` scratch copies) keeps the placeholder and shows
`unstamped source build`. This is the dirty-tree refusal: only committed content
can carry a commit identifier, and `assemble.py` refuses an unstamped package or
a stamp naming another commit. `assemble.py identity --repo .` prints the
identity of `HEAD` and refuses while tracked files have uncommitted changes.
It also prints `gates_digest`, the SHA-256 over `release_gates.json` and every
evidence file a closed gate cites at that commit; the manifest records the
same value under `source.binding.gates_digest`.

## Usage

```sh
# 1. Build smoke packages from a committed candidate (see tools/export_smoke).
sha=$(git rev-parse HEAD)
tools/export_smoke/run_export_smoke.sh --purpose smoke --out work/agents/<id>/smoke

# 2. Assemble candidate archives. Run the candidate's own copy of this tool;
#    a different copy is recorded as the assembler_not_from_candidate blocker.
#    --repo binds the snapshot to the commit; without it the
#    source_repository_unchecked blocker remains.
python3 -I work/agents/<id>/smoke/candidate-snapshot/tools/release_package/assemble.py \
    assemble --smoke-out work/agents/<id>/smoke --source-commit "$sha" \
    --repo . --out work/agents/<id>/release

# 3. Re-verify checksums, manifest listings, notices and the macOS signature.
python3 -I tools/release_package/assemble.py verify --dir work/agents/<id>/release \
    --snapshot work/agents/<id>/smoke/candidate-snapshot

# Refuse instead of labelling: prerelease refuses NOT_FOR_DISTRIBUTION,
# distributable refuses anything but DISTRIBUTION_CANDIDATE.
python3 -I tools/release_package/assemble.py assemble ... --intent prerelease
python3 -I tools/release_package/assemble.py assemble ... --intent distributable
```

`--out` must not exist and each `--platform` may be given once (a repeat is a
usage error before anything is written). `--templates-dir` overrides the
export-template directory (default: the directory of the Linux template
recorded by the inventory). Exit codes: 0 success, 1 refused or verification
failed, 2 usage or environment error.

## Binding the snapshot to the commit

`run_export_smoke.sh` extracts `git archive <sha>` into `candidate-snapshot/`
and retains the archive as `.candidate-snapshot.stage.*/candidate.tar`. Before
it trusts any snapshot file, `assemble` checks that:

- the retained archive hashes to the report's `archive_sha256` and its pax
  comment names `head_commit`;
- `candidate_digest` is the SHA-256 of the report's `archive_sha256`,
  `presets_sha256` and `project_godot_sha256` lines, as the smoke run computes
  it;
- every snapshot file it reads or executes (`project.godot`, the stamp,
  `release_gates.json` and each cited evidence file, the asset registry, pins,
  notice tooling and texts, `pack_inventory.py`, `README.md`, `LICENSE`,
  `licenses/**`) is a regular file reached without symlinks and byte-identical
  to its archive member; `export_presets.cfg` is checked against
  `presets_sha256`.

The report and the archive sit in one writable directory, so these checks
alone cannot exclude a rebuilt pair. With `--repo`, `assemble` also checks
that `head_tree` is the commit's tree and that every bound file (except the
`export-subst` stamp) and the presets match the commit's blobs. Without
`--repo` the `source_repository_unchecked` blocker keeps the archives
`NOT_FOR_DISTRIBUTION`.

Each package file is read once, checked against its inventory, and archived
from those bytes. The inventory itself is bound to the smoke run: its
component count must equal the `components=` count in the report, its `.pck`
digest, path list and entry count must match the packaged `.pck`, and its
release-candidate record must equal a recomputation over that `.pck` and the
committed asset registry.

## Refusal model

Hard refusal (exit 1, nothing written) when the smoke run does not match the
requested commit, engine pin, `project.godot` or presets digests; when the
diagnostic project-setting patch was used; when the packed build stamp is
missing, unstamped or differs from the candidate; when a package failed its
export, notice or inventory check; when any package file is missing from, or
differs from, what `pack_inventory.py` verified; when a package contains a
symlinked file or directory; when the inventory is not bound to the report and
packaged `.pck` (see above); when the snapshot is not bound to the archive or,
with `--repo`, to the commit; when `assets/manifest.json` marks an entry
`release_inclusion: true` whose review is `rejected`, or that has neither an
approved review nor a complete `owner_approval` `release_basis` whose record
is in the candidate (the record is then bound like gate evidence); when the installed templates differ from
`tools/toolchain/pin/checksums.txt`; or when `release_gates.json` is
malformed, misses a required gate, or closes one without a regular evidence
file inside the snapshot. Any failure after writing started, an `OSError`
included, leaves `ASSEMBLY_FAILED.txt` and no `SHA256SUMS`. On macOS archives
a missing `codesign` or a missing `.app` is a failure, never a skipped check.

### Distribution states

| State | When | Archive label |
| --- | --- | --- |
| `NOT_FOR_DISTRIBUTION` | Any blocker outside the set below, or any publication gate (M9.6 title and destination, M9.7 publication) open. | `-NOT_FOR_DISTRIBUTION` name suffix and `NOT_FOR_DISTRIBUTION.txt` |
| `DEVELOPMENT_PRERELEASE` | The only blockers are open `gate:m9_2_macos`, `gate:m9_2_windows`, `gate:m9_2_linux`, `gate:m9_3_quarantine` and `gate:m8_6_rights_audit`: publication is authorized while platform verification or the rights audit is open. | `DEVELOPMENT_PRERELEASE.txt`; README and release notes say "development pre-release" and list the open gates and unverified platforms |
| `DISTRIBUTION_CANDIDATE` | No blocker. | none |

`--intent candidate` (default) writes any state, `--intent prerelease` refuses
`NOT_FOR_DISTRIBUTION`, and `--intent distributable` refuses everything but
`DISTRIBUTION_CANDIDATE`. `verify` recomputes the state from the manifest's
blockers and refuses a manifest whose recorded state those blockers do not
allow.

Blockers (archives are written and labelled as above; every blocker outside
the pre-release set keeps them `NOT_FOR_DISTRIBUTION`):

| Blocker | Meaning |
| --- | --- |
| `smoke_purpose` | The export used `--purpose smoke`. |
| `release_excluded_candidates` | `review.release_inclusion=false` assets are packaged. |
| `unregistered_assets` | Packed `assets/` paths without an asset-registry record (T15). |
| `gate:<id>` | An open gate in `release_gates.json`. |
| `package_version_metadata` | Export presets or the macOS `Info.plist` do not carry the project version. |
| `bundle_identifier` | The macOS preset or `CFBundleIdentifier` is a placeholder or reserved name (`placeholder`, `example`, `invalid`, `localhost`, `test` labels), not reverse-DNS, or the two differ. |
| `product_title` | `config/name` is not the product title `Roadstorm Racer!`. |
| `release_notes` | `player/RELEASE_NOTES.txt` has no `## <version>` section. |
| `prerelease_version` | The version has no SemVer pre-release identifier while gates are open. |
| `engine_default_icon` / `project_icon` | The macOS bundle still has the template icon, or no project icon is set. |
| `macos_launch` | The smoke macOS launch did not pass. |
| `templates_unverified` | Installed templates were not hashed against the pin. |
| `platforms_incomplete` | Fewer than three platform packages. |
| `assembler_not_from_candidate` | The running `assemble.py` differs from the candidate's copy. |
| `source_repository_unchecked` | `assemble` ran without `--repo`, so `head_tree` and the bound files were not checked against the commit. |

Claims never strengthen: the macOS archive is always described as ad-hoc
signed (only when the smoke launch observed that) and not notarized, with the
Intel slice untested. Windows and Linux are described as cross-exported and
never launched unless their M9.2 gate is closed with committed evidence.

## Output

`<out>/` holds one zip per platform, `release-manifest.json`,
`RELEASE_NOTES.md` (the GitHub Release body: status, open gates, unverified
platforms, archives and the player notes for this version) and `SHA256SUMS`
(archives, manifest and notes, `shasum -a 256 -c` compatible). `verify`
requires exactly one well-formed line per file, lines for the manifest and the
notes, no duplicates and `codesign_verify=PASS` recorded for macOS; every
problem, a malformed line or missing manifest included, is a `FAIL ...` line
followed by `verify <dir>: FAIL` and exit 1. Archive
names are `Roadstorm-<version>-<short sha>-<platform>[-NOT_FOR_DISTRIBUTION].zip`
and each has one top folder of the same name containing:

- the exported artifacts exactly as verified (`.app` bundle with its modes, or
  executable plus `.pck`);
- `LICENSE`, `licenses/` and `NOTICE_SELECTION.json` from
  `tools/export_notices` (re-verified with `select.py verify` after extraction);
- `NOTICE.txt`: the release statement and CC0 dedication quoted from
  `licenses/README.md`, and the LLM disclosure quoted from `README.md`;
- `README.txt`: status, blockers or open gates, per-platform launch steps
  (including the unnotarized macOS steps), known issues, licenses, build;
- `CONTROLS.txt`, `KNOWN_ISSUES.txt`, `RELEASE_NOTES.txt` from `player/`;
- `BUILD_INFO.json`: machine-readable identity, status, open gates,
  unverified platforms and platform claims;
- `NOT_FOR_DISTRIBUTION.txt` or `DEVELOPMENT_PRERELEASE.txt` per the state.

Archives are byte-reproducible for the same inputs: sorted members, the
commit time as every member's timestamp, fixed modes and compression. The
manifest records source and candidate digests, engine and template digests,
gates, the snapshot binding (`source.binding`: which checks ran, the bound
file count, `gates_digest` and the gate and evidence digests), blockers,
platform claims, each package inventory's digest and counts, and every
member's size, mode and SHA-256.

## What this verifies and what it does not

It verifies the binding between commit, archive, snapshot, stamp, packages
and inventories; the per-file hashes of everything it repackages; notice
selection on the extracted archive; and `codesign --verify --deep --strict`
on the extracted macOS app (so macOS archives assemble only on a host with
`codesign`). It does not launch anything, verify any platform, notarize,
decide owner gates, judge whether gate evidence is sufficient, approve assets,
or establish legal sufficiency of the notices.

## GitHub release workflow

`.github/workflows/release.yml` runs on a pushed `v*` tag and on manual
dispatch. On a `macos-15` runner it checks that the tag equals
`v<config/version>` and points at the built commit, runs
`tools/asset_manifest/validate_manifest.py --check-hashes`, installs the pinned
editor (`install_pinned_editor.sh`) and templates (`tools/ci/ci.sh
verify-templates` and `install-templates`, publisher digest checked before
extraction), runs `run_export_smoke.sh --purpose release`, assembles with
`--repo .` and `--intent prerelease` (a dry run uses `candidate`), verifies,
and runs the packed headless journey on the macOS archive. It then calls
`native-launch.yml` with the release archives for the hosted Ubuntu 24.04 and
Windows Server 2025 journey. Only when every job passed does the publish job
(the only one with `contents: write`, using `GITHUB_TOKEN`) re-check
`SHA256SUMS` and the manifest and run `gh release create --verify-tag`, as a
pre-release for `DEVELOPMENT_PRERELEASE`. A manual run with `dry_run=true`
(the default) uploads the `release-packages` artifact and publishes nothing;
`dry_run=false` must be started from the tag.

## Tests

```sh
tools/release_package/run_tests.sh
tools/release_package/run_build_identity_check.sh --project <stamped snapshot> \
    --expect stamped --expect-commit <sha> --lock <shared godot lock>
```

## Open follow-ups outside this tool's ownership

- `export_presets.cfg`: the version fields carry `0.1.0` (macOS) and
  `0.1.0.0` (Windows). Keep them in step with `application/config/version`;
  `package_version_metadata` blocks when they differ. The bundle identifier
  is `io.github.l-k-m.roadstorm`, derived from the GitHub repository owner.
- `provenance/routes.json`: the `claude-code-owner-personal` route has no
  `manifest_keys`, so `provenance/tools/check_route_register.py` reports the
  `branding.app_icon` registry entry as unmatched.
- CI wiring for `run_tests.sh` and the build identity check.
