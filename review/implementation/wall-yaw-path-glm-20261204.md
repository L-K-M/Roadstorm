Coordinator-recorded invocation: OpenCode `zai-coding-plan/glm-5.3-flash`.

# REVIEW — scoped recheck of resume-wall-yaw-path-fix runner patch

Reviewer route/model: opencode CLI, model `zai-coding-plan/glm-5.3-flash` (GLM-5.3-Flash via Z.ai coding plan). Scratch: `work/agents/resume-wall-yaw-path-review-glm/` only; candidate read at `work/agents/resume-wall-yaw-path-fix/`. No external `/tmp` access, no `HOME` overrides, no agents, no Git mutation (read-only `rev-parse`/`archive`; `patch` on scratch only), no shared-checkout writes. No release or acceptance claim is made.

## Subject and hash

- Patch: `work/agents/resume-wall-yaw-path-fix/out/patch/yaw-wall-pathfix.patch`
- Stated SHA-256: `f98e6c7ef5f65a015bd58bb65f43f6ada3f27554caaf8af7837052bcc96adf94`
- Measured (`shasum -a 256`): identical.
- Base: `3e5f971` = `3e5f9718133250c9a9e941b0b5a221dd34cbae30` (`git rev-parse 3e5f971`).
- Adds exactly 3 files with correct `a/b tools` paths: `run_yaw_wall_contact_frame_lab.sh` (330 lines, was 272), `yaw_wall_contact_frame_lab.gd` (314), `yaw_wall_contact_frame_lab_entry.gd` (9).
- Frozen predecessor verified: `preserved-frozen-7638e60b.patch` re-hashes to `7638e60b6750f1ae948a9ab5398c263adc3a92287186f6c2bf24c349bf1210d0` exactly; frozen source/patch not modified by the candidate.

## The fixed defect and the correction mechanism

Coordinator blocker: in `7638e60b`, `refuse_unsafe` ran on the raw string and `mkdir -p "$OUT_PARENT"` ran before any canonicalization, so `--out <symlink-to-project>/missing-child` was `mkdir -p`'d through the symlink and created directories inside the project before rejection.

The fix (read from the patch, lines verified in my fresh-apply copy):
- New `canon_path()`: resolves WITHOUT creating — makes the path absolute, walks up to the longest existing ancestor (stopping at symlink components even when dangling), resolves that ancestor via `cd`+`pwd -P` (existing dir: follows full symlink chains physically) or one `readlink` hop (dangling/non-dir), and re-appends unresolved components.
- New `validate_outside()`: raw guards (absolute, no `..`, no newline) -> `canon_path` -> `refuse_unsafe` on the canonical value (includes `/tmp`, `/private/tmp`, `/var/tmp`, `/`) -> refuses canonical-inside-`$PROJECT` -> outputs the canonical path. Applied to both `--out` and `--private-parent` (and their defaults) BEFORE any `mkdir`.
- `mkdir -p` then operates on the canonical string; post-mkdir `realpath_p` revalidation retained for both parents. `mktemp` run/stage dirs only after all validation.

## Genuine patch application and unchanged test content

```
git archive 3e5f971 -> scratch/fresh; patch -p1 --dry-run && patch -p1   # clean, 3 files
chmod 755 runner; chmod 644 tests                                        # explicit mode restore -> -rwxr-xr-x / -rw-r--r--
cmp vs candidate source: all 3 MATCH
cmp gd+entry vs frozen 135d60c9 originals: MATCH (test content unchanged)
diff -r pristine archive vs patched: only the 3 added files => no production change
```

## Live path-safety battery (all scratch; rc captured without pipelines; mutation asserted after each case)

| Case | rc | Mutation? |
| --- | --- | --- |
| `--out <link->project>/child` (dangling direct symlink + missing child; the coordinator regression) | 2 | NONE (`inside1` not created) |
| `--private-parent <link->project>/priv` | 2 | NONE |
| relative 2-hop symlink chain ending dangling -> project (`--out` and `--private-parent`) | 1 | NONE (mkdir fails ENOENT through the dangling symlink; target never created) |
| symlink chain (relative hop) resolving to existing project dir | 2 | NONE (`tools/x` not created) |
| relative symlink (`./fresh/inside3`) to project | 2 | NONE |
| `--out` containing `..` (traversal) | 2 | n/a |
| plain `--out` inside project, bad `--godot`, `--timeout 0` | 2 | NONE |
| `--out` dangling symlink to outside-project target | run killed later by TERM; validation passed (correct: outside+not-tmp), `nested` dir created through the symlink as documented create-parent semantics | outside scratch target only |
| nonexistent nested child of a valid outside parent (`out/deep/new`) | full run rc=0 | intended creation only |

Project sweep after the battery: no `inside*`/`unwanted*` entries anywhere in the patched project copy. The coordinator's symlink-ancestor no-write blocker is fixed; my extra chain/dangling/relative/private-parent variants also show failure-before-mutation (the dangling-chain case fails at mkdir without creating, exit code 1 rather than the documented 2 — see F1).

## Standard controls re-run on the fixed runner

- Positive focused run (nonexistent nested `--out` parent): `rc=0`, `CHECKS_TOTAL=58 CHECKS_FAILED=0`, `YAW_WALL_LAB_SUMMARY pass=true physics="Jolt Physics"`; measurement values identical to prior reviews (`final_frame_distance_m=0.000420567812398076`, old-from distance `0.099609375`, `world_roundtrip_to_error_m=0.0`) — deterministic.
- Sentinels: pre-planted `summary.txt` + `run.sentinel/` in the out parent preserved byte-identical; only `run.XXXXXX` dirs created.
- Concurrency: two parallel runs, same `--out`: both rc=0, two unique `run.*` dirs, both 58/0, staging cleaned.
- Engine-error path: syntax error injected into a scratch copy's lab -> `rc=1`, scan reports `engine errors ... lab.log`, staging cleaned.
- Cleanup: private staging removed after every non-`--keep-private` case (verified empty).
- Signal: TERM at 6s (during import phase) -> `rc=143`, staging cleaned, no orphan Godot process found afterwards.
- Candidate's own evidence spot-check: `REPORT.md`'s frozen-before regression (probe dir created before rejection on `7638e60b`) vs fixed-after (rc=2, no creation), positive/sentinel/concurrent/error logs — consistent with my independent results.

## Ranked findings

- F1 (minor, exit-code taxonomy): unresolvable symlink cases fail at `mkdir -p` under `set -e` and exit 1 (mkdir's ENOENT) instead of the documented rc=2 "unsafe input" — observed for dangling symlink chains for `--out` and `--private-parent`. Failure is safe (no mutation, run aborted, staging trap cleans), but callers matching on exit codes specifically see 1 where the contract says 2. Same class as the wobble noted in the previous review, now narrower.
- F2 (theoretical, TOCTOU): `canon_path` validates, then `mkdir -p` runs; a concurrent actor could swap a path component between validation and creation on a multi-user host. The post-mkdir `realpath_p` revalidation re-checks and would abort before `mktemp` writes, narrowing but not eliminating the window. Out of scope for this single-user lab harness; not exploitable in the tested environment.
- F3 (skipped test, honest label): symlink resolving into `/tmp`, `/private/tmp`, `/var/tmp` was NOT tested live (reviewer forbidden from `/tmp` access). Coverage is by code-read (the `-d` branch `pwd -P` resolves such targets to `/private/tmp...`, caught by `refuse_unsafe`) plus the candidate's logged raw-string `/tmp` refusals (rc=2). Untested live.
- F4 (info, packaging): `diff -ruN` carries no mode bits; explicit `chmod 755` is required after plain `patch -p1` (verified; REPORT documents it and does not claim `git apply` evidence). The prior companion git-format patch (mode 100755) exists for mode-preserving application if preferred.
- F5 (info, unchanged science): lab files are byte-identical to frozen `135d60c9`; all previously reported limitations (tiny-angle ~2e-4 rad coverage, 1e-4 vs 4.2e-4 m contrast margin, `ProjectSettings`-string Jolt check, endpoint-overlap refusals at larger angles) carry over unchanged.

## Limits and skipped tests

- Symlink-to-`/tmp`-family targets: skipped live per the no-`/tmp` instruction (F3); code-read + candidate logs only.
- TERM landed during the import phase (6s); a TERM precisely during the lab's engine child was not separately reproduced (warm run window too narrow); staging cleanup and no-orphan verified for the tested phase.
- I did not re-run the repo-wide parity suite; unchanged test files and prior parity evidence stand.
- Default `--out`/`--private-parent` paths not exercised live (code-read only; they are deterministic siblings of the project, canonicalized by the same `validate_outside` path).
- TOCTOU window (F2) analyzed, not exploited.

## Verdict

The patch hashes exactly as stated, preserves the frozen `7638e60b` and `135d60c9` artifacts untouched, applies cleanly to a plain `3e5f971` archive with `patch -p1` plus explicit mode restore, changes no production file, and leaves the focused test byte-identical to the previously reviewed version. The coordinator-identified symlink-ancestor mutation blocker is genuinely fixed: canonicalization now happens before any mutation, and my live battery — including the exact regression, relative links, two-hop chains, dangling chains, private-parent variants, and traversal — shows rejection (or safe mkdir failure) with zero writes into the project in every unsafe case, while valid nonexistent parents and outside-project symlink targets still work and the full positive run passes 58/0 deterministically on real Jolt. Remaining findings F1-F2 are minor exit-taxonomy/theoretical-TOCTOU wobbles with no false-pass, no unsafe write, and no silent-failure potential. This review covers the path-safety fix and packaging only; it makes no release, gameplay-readiness, or acceptance claim.
