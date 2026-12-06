# Independent release-package review

Reviewed `work/agents/release-package/fix.diff` against base `759ff26` and the patched tree under `work/agents/release-package/source/`.

**Verdict: changes required. Important findings remain.**

## Important

1. **Gate closure is not bound to the reviewed commit.** `cmd_assemble` checks the report commit, `project.godot`, presets and packed stamp, but never validates `head_tree`, `archive_sha256`, `candidate_digest`, or a digest of the gate/evidence files (`tools/release_package/assemble.py:950-970,1073-1076`). It then trusts the mutable candidate snapshot (`tools/release_package/assemble.py:325-358,1004`). After a legitimate `--purpose release` smoke run, changing only the snapshot's open gates to closed and adding evidence files leaves every checked input unchanged and permits `DISTRIBUTION_CANDIDATE`, although the source commit's gates were open. This defeats the same-commit guarantee in `tools/release_package/release_gates.json:3`.

2. **Closed-gate evidence follows symlinks.** The evidence check uses `(snapshot / safe_relative(evidence)).is_file()` (`tools/release_package/assemble.py:347-350`). That accepts a committed `docs/evidence/...` symlink, or a symlinked intermediate directory, pointing to any host file. `safe_relative` is only lexical. An external file can therefore satisfy a gate without a committed evidence record. Reject symlinks in every evidence path component and require a regular file resolving under the snapshot.

3. **The placeholder bundle identifier can still become a distribution candidate.** Version validation covers only version keys and plist versions (`tools/release_package/assemble.py:565-589`); nothing rejects `dev.roadstorm.placeholder` in the preset or `CFBundleIdentifier`. The clean-release fixture itself uses that identifier and expects `DISTRIBUTION_CANDIDATE` (`tools/release_package/test_assemble.py:230,466-482`). The evidence calls this a remaining blocker (`docs/evidence/release-package-20261206.md:88-90`), but the final manifest's 13 blockers omit it. Add an explicit identifier blocker and regression, and correct the evidence wording.

4. **`verify` passes when `SHA256SUMS` omits the manifest.** The archive-set check subtracts `MANIFEST_NAME` from the sums but never requires that entry (`tools/release_package/assemble.py:1128-1141`). A read-only in-memory probe simulating one valid `NOT_FOR_DISTRIBUTION` archive with only that archive's checksum returned `PASS`. This contradicts the documented “archives plus manifest” contract (`tools/release_package/README.md:108-109`). Require exactly one valid manifest checksum and reject duplicate sum names.

5. **Skipped macOS signature verification is reported as success.** When `codesign` is unavailable or no top-level `.app` is found, `verify_extracted` returns `codesign_verify=NOT_RUN` normally (`tools/release_package/assemble.py:889-900`). Assembly records that value and exits 0 (`tools/release_package/assemble.py:1060-1065`); `verify --snapshot` likewise ignores the returned result (`tools/release_package/assemble.py:1158-1163`). With other blockers closed, a distribution candidate can be produced without the claimed signature check. Treat `NOT_RUN` as failure when macOS verification is expected, or report a distinct non-pass outcome.

6. **Post-write `OSError` failures leave unmarked partial candidate output.** Only `Refusal` gets `ASSEMBLY_FAILED.txt` (`tools/release_package/assemble.py:1029-1034`); `OSError` simply exits 2 (`tools/release_package/assemble.py:1197-1199`). Repeated `--platform` values are accepted and not deduplicated (`tools/release_package/assemble.py:974,1043-1055`), so the second `O_EXCL` write raises `FileExistsError` after the first archive is complete. With no blockers, that first archive already has a distribution-candidate name and no `NOT_FOR_DISTRIBUTION` marker, while the failed invocation leaves no failure marker. Reject or deduplicate repeated platforms before writing and mark every post-write failure.

7. **Package files are verified and then reread, allowing a check/use race.** `load_package` hashes files but stores `Path` objects for later use (`tools/release_package/assemble.py:470-493`). `_write_outputs` reads those paths after preflight (`tools/release_package/assemble.py:847-848,1046`). A concurrent modification can therefore be packaged; the readback comparison uses entries derived from the newly read bytes, not the inventory (`tools/release_package/assemble.py:1057-1059`). Read and verify each path-backed file once into immutable bytes, or recompare it to the inventory immediately before archiving.

## Minor

- **The unstamped mutation probe does not create an accepting assembler.** It removes the placeholder and SHA checks but leaves `$Format:%cI$` to fail date parsing (`tools/release_package/run_tests.sh:65-73`; `tools/release_package/assemble.py:292-298`). The suite fails only because the expected “unstamped” message changes (`tools/release_package/test_assemble.py:525-528`), not because an unstamped package was accepted. Bypass the date check too, or use a placeholder commit with a valid date, so the probe tests the claimed refusal boundary.

- **Symlinked directories are silently skipped rather than refused.** `os.walk` does not follow them, and only file symlinks are rejected (`tools/release_package/assemble.py:463-469`). The output omits such directories, but the package can contain unverified paths while assembly succeeds. Reject or explicitly prune symlink directory entries for a consistent refusal model.

## Verification performed

Read the full patch, all new release-package files, the affected project/scene/script, and the existing export-smoke and notice tooling. Inspected the final manifest and checksums. Read-only Python checks confirmed that matching versions with `dev.roadstorm.placeholder` produce no metadata problem and that `verify` returns PASS without a manifest checksum. No Godot, build, export, network, agent, or write-producing test suite was run. No source files were changed.
