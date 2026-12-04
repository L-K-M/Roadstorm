Coordinator-recorded invocation: OpenCode `zai-coding-plan/glm-5.3-flash`.

Coordinator later reproduced a symlink-before-write defect in this reviewed candidate; the subsequent path-fix reviews cover the correction.

# REVIEW — scoped final recheck of resume-wall-yaw-packaged runner patch

Reviewer route/model: opencode CLI, model `zai-coding-plan/glm-5.3-flash` (GLM-5.3-Flash via Z.ai coding plan). Work confined to `work/agents/resume-wall-yaw-final-glm/` (scratch) plus read-only inspection of `work/agents/resume-wall-yaw-packaged/`. No external `/tmp` access, no shared-checkout edits, no Git mutation (read-only `rev-parse`/`archive`; `patch`/`apply` only on scratch), no agents, no `HOME` overrides. No release or acceptance claim is made.

## Subject and hash

- Patch: `work/agents/resume-wall-yaw-packaged/out/patch/yaw-wall-packaged.patch`
- Stated SHA-256: `7638e60b6750f1ae948a9ab5398c263adc3a92287186f6c2bf24c349bf1210d0`
- Measured (`shasum -a 256`): identical.
- Base: `3e5f971` = `3e5f9718133250c9a9e941b0b5a221dd34cbae30` (`git rev-parse 3e5f971`; also the shared HEAD observed at review time).
- Patch adds exactly 3 files, standard correct `a/tools/...`/`b/tools/...` paths: `run_yaw_wall_contact_frame_lab.sh` (272 lines, new runner), `yaw_wall_contact_frame_lab.gd` (314), `yaw_wall_contact_frame_lab_entry.gd` (9). Format `diff -ruN` (no mode bits; see F4).
- Frozen predecessor verified: `preserved/yaw-wall-yaw-fixture.patch` re-hashes to `135d60c9910dd583d0b8e1e3779535c41823386243cb095c01c5c6583c96ad7a` (the patch reviewed earlier at base `516ff65`).

## Unchanged test files (comparison vs frozen 135d60c9)

Fresh extraction of base `3e5f971`, patch applied with plain `patch -p1`:
`yaw_wall_contact_frame_lab.gd` and `yaw_wall_contact_frame_lab_entry.gd` byte-match (`cmp`) both the candidate `source/` copies and the previously reviewed frozen originals. The test science is unchanged; only the runner is new.

## Actual fresh application (plain archive, patch -p1, explicit mode restore)

```
git archive 3e5f971 -o base.tar && tar -xf base.tar -C base        # no yaw/run_yaw files pre-exist (purely additive)
git apply --check <patch>                                          # OK
patch -p1 --dry-run < <patch> && patch -p1 < <patch>               # "patching file" x3, clean
ls -la .../run_yaw_wall_contact_frame_lab.sh                       # -rw-------  (644; -ruN has no mode line)
chmod +x .../run_yaw_wall_contact_frame_lab.sh                     # mode restored explicitly -> -rwx------
cmp all 3 files vs candidate source                                # MATCH
diff -r base2(pristine archive) vs base                            # only the 3 added files => no production change
```

Candidate staging equivalence: `diff -r` of candidate `source/` vs my fresh apply = identical (excluding Godot-generated `.godot`/`*.import`/`*.uid`); candidate `baseline/` == pristine `3e5f971` archive. The earlier coordinator-flagged applycheck problems (`a/b/tools` paths, `--no-index` silent skip) are resolved in this artifact: paths are correct and I proved application on a plain archive outside any Git context.

## Independent bounded runner execution (mine)

Pinned engine verified: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot` = `4.7.2.stable.official.ed1daf0bf`.

```
run_yaw_wall_contact_frame_lab.sh --project <scratch>/base --godot <pinned> \
  --out <scratch>/out --private-parent <scratch>/tmp --timeout 300
  rc=0; LAB_RC=0; FINAL_RC=0; ACTUAL_RUN_DIR=.../out/run.m81D83
  CHECKS_TOTAL=58 CHECKS_FAILED=0; YAW_WALL_LAB_SUMMARY pass=true physics="Jolt Physics"
  engine-error grep on lab.log: 0; staging removed (private parent empty)
```

Measurement JSON matches the frozen run bit-for-bit (`final_frame_distance_m=0.000420567812398076`, `local_to_vs_old_from_distance_m=0.099609375`, `segment_from_to_yaw_delta_rad=0.0`, accepted/final yaw `1.57099632678718`, `world_roundtrip_to_error_m=0.0`) — deterministic across base `516ff65` and `3e5f971`.

## Safety / failure cases executed (all in scratch)

| Case | Result |
| --- | --- |
| Sentinel no-clobber: pre-existing `summary.txt`, `status.txt`, `run.sentinel/` in `--out` | preserved byte-identical; only `run.m81D83` created; outputs only inside it |
| Staging cleanup after pass | private parent empty afterwards |
| Concurrency: two parallel runs, same `--out` | both rc=0; two unique `run.*` dirs; sentinel untouched; both 58/0; staging cleaned |
| `--godot /nonexistent/godot` | rc=2 |
| `--out` inside project | rc=2, nothing created |
| `--out` relative | rc=2 |
| `--out` containing `..` | rc=2 |
| `--timeout 0` / `--timeout abc` | rc=2 |
| unknown option | rc=2 |
| symlink `--out` resolving to existing dir inside project | rc=2 via post-mkdir realpath revalidation; target left empty (0 entries) |
| symlink `--out` dangling (target absent) | rc=1 (`mkdir -p` fails under `set -e`), nothing written — see F1 |
| corrupted lab (syntax error injected in scratch copy) | rc=1; engine-error scan fires (`SCRIPT ERROR: Parse Error...`) |
| `--keep-private` on the error path | rc=1; staging retained as documented; `PRIVATE_STAGE` reported |
| SIGTERM mid-run (~4s, pre-engine phase) | rc=143; staging cleaned; no orphan Godot found (see limits) |

## Candidate evidence spot-check

`out/fresh-apply.log` (applycheck3 route) shows the new-format run on the freshly patched archive: `LAB_RC=0`, `FINAL_RC=0`, `CHECKS_TOTAL=58 CHECKS_FAILED=0`, same physics JSON, outputs under `fresh-apply-run/run.Nd0ohc`. `sentinel-out/` retains the pre-planted sentinels (`summary.txt`, `status.txt`, `import.log`, `lab.log`, `retained-summary.txt`, `keep.txt`) plus its `run.ZNQTC2`; `concurrent-out/` has `run.6QSPhZ` + `run.zQ0XFB` + preserved `summary.txt`; `err-out/run.ld9ik8` holds the error-run status inside the run dir. Consistent with REPORT claims. Note: top-level `out/status.txt` in the candidate is a pre-fix draft artifact (old `OUT_DIR=` format, 20:41) superseded by the run-parent model; it corroborates the coordinator-noted bug history rather than the final runner.

## `/tmp` provenance

The packaged REPORT explicitly corrects the earlier report's incorrect blanket "no `/tmp` output" claim (orphan probe write, coordinator-observed, excluded from evidence, preserved unchanged under `preserved/`). Per instruction I did not access `/tmp` and take the orphan observation as coordinator-reported only. The packaged task's own claim of no `/tmp` usage is consistent with everything I observed, and the runner refuses `/tmp`-family paths by string before mkdir and again after realpath resolution (code lines 86-94, 127, 143-144, 148-150).

## Ranked findings

- F1 (minor, exit-contract wobble): a dangling-symlink `--out` fails at `mkdir -p` under `set -e` and exits 1 with a mkdir error instead of the documented rc=2 "unsafe input"; nothing is written and the realpath revalidation still catches resolvable symlinks (verified rc=2). Similarly, unexpected set -e exits (e.g. tar staging failure) could yield codes outside the documented 0/1/2 mapping. No false pass possible; only the exit-code taxonomy is approximate.
- F2 (minor, hardening): `PROJECT` never passes through `refuse_unsafe`; a project under `/tmp` would be read (staged read-only via tar). The runner never writes to `PROJECT`, so this is read-path hygiene, not a write-safety defect.
- F3 (minor, unverified signal path): `trap 'exit 143' HUP INT TERM` does not reap a live engine child. My live TERM tests landed in the pre-engine phase (warm runs complete in <10 s, so the import window could not be hit reliably); worst case the orphaned engine is still bounded by `timeout -k 5 $TIMEOUT_S`. Staging cleanup on signal was verified (rc=143, private parent empty). The repo's hardened runners (per docs/STATUS.md) do reap engine children; this runner does not.
- F4 (info, packaging): the reviewed patch is `diff -ruN` and carries no mode bits, so plain `patch -p1` yields a non-executable runner and the documented explicit `chmod +x` is required (I verified it works). The companion `yaw-wall-packaged-git.patch` is a proper `diff --git` patch with `new file mode 100755` and would preserve the mode under `git apply`; either route is fine, but the applied-artifact step must not be skipped.
- F5 (info, unchanged science): the lab and its limits are exactly those reviewed at `135d60c9` (tiny-angle ~2e-4 rad coverage, contrast margin 1e-4 vs 4.2e-4 m, `ProjectSettings`-string Jolt check, endpoint-overlap refusals at larger angles). No new test behavior to re-judge.

## Limits

- I did not exercise the default `--out`/`--private-parent` paths live (code-read only; they are deterministic sibling dirs of the project and write only into `run.XXXXXX`).
- The TERM-during-engine-child path is unverified live (F3); TERM pre-engine verified.
- I did not re-run the repo-wide `run_impact_feed_lab.sh` parity suite in this pass; parity evidence from the earlier review and the candidate's retained logs stands unchanged, and the test files are byte-identical to those reviewed then.
- `/tmp` was not accessed; orphan-probe observations are taken from the coordinator and the candidate's own preserved logs only.
- Engine-error scan covers `import.log`/`lab.log` only; tar staging failures surface as set -e exits, not the scan.

## Verdict

The packaged patch hashes exactly as stated, adds three tests-only files with correct paths, applies cleanly to a plain `3e5f971` archive with `patch -p1` (mode restored by explicit `chmod +x`, verified executable and byte-identical to the candidate's tested copies), leaves the previously reviewed test files byte-unchanged from `135d60c9`, and changes no production file. The new runner fixes the coordinator-identified clobber bug (unique `run.XXXXXX` output dirs, sentinels and concurrent runs preserved — reproduced live), validates unsafe paths before mutation (rc=2 cases reproduced live, no writes), cleans staging (including on signal, rc=143), reports real exit codes without pipeline loss (rc=0 pass, rc=1 engine/lab failure reproduced with an injected parse error), and passes the focused 58/0 lab deterministically on real Jolt with measurements identical to the prior review. Findings F1-F3 are minor robustness/contract wobbles, none enabling a false pass, silent failure, or unsafe write. This review verifies the packaging, safety, and reproduction of the tests-only change; it makes no release, gameplay-readiness, or acceptance claim.
