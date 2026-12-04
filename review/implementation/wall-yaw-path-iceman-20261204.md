Coordinator-recorded invocation: OpenCode `opencode/iceman-free`.

# Scoped recheck: yaw-wall path-fix patch

- Reviewer model/route: `opencode/iceman-free` (session model `iceman-free`; no subagents).
- Reviewed artifact: `work/agents/resume-wall-yaw-path-fix/out/patch/yaw-wall-pathfix.patch`
- Patch SHA-256 (verified): `f98e6c7ef5f65a015bd58bb65f43f6ada3f27554caaf8af7837052bcc96adf94` (`shasum -a 256`).
- Base (declared): `3e5f971` (`3e5f9718133250c9a9e941b0b5a221dd34cbae30`).
- Prior packaged runner reviewed: `7638e60b6750f1ae948a9ab5398c263adc3a92287186f6c2bf24c349bf1210d0` (known blocker: symlink-ancestor no-write).
- Original test patch: `135d60c9910dd583d0b8e1e3779535c41823386243cb095c01c5c6583c96ad7a`.
- Scope: read-only except `work/agents/resume-wall-yaw-path-review-iceman/`; no `/tmp`, no HOME override, no agents, no Git mutation, no shared writes.

## What changed

- Patch adds 3 files only: `tools/impact_feed_lab/run_yaw_wall_contact_frame_lab.sh`, `tools/impact_feed_lab/yaw_wall_contact_frame_lab.gd`, `tools/impact_feed_lab/yaw_wall_contact_frame_lab_entry.gd`.
- Lab/entry bytes unchanged vs original reviewed test (`diff -ruN` empty; SHA256 `029ac5e1...` / `5e6cc0f3...` identical to fixture source).
- Runner diff vs `7638e60b` adds `canon_path()` (canonicalize without creating: walk to longest existing ancestor, resolve symlink via `cd -P`/`readlink`, re-append unresolved components) and `validate_outside()` (raw absolute/`..`/newline guards, canonicalize, `refuse_unsafe` on canonical, reject canonical inside `$PROJECT`, return canonical). `OUT_PARENT`/`PRIVATE_PARENT` are validated/canonicalized before `mkdir -p`.

## Actual commands/results

1. Hash: `shasum -a 256 .../yaw-wall-pathfix.patch` -> `f98e6c7ef5f65a015bd58bb65f43f6ada3f27554caaf8af7837052bcc96adf94`.
2. Fresh apply: `git archive 3e5f971 | tar -xf - -C src && patch -p1 -d src < .../yaw-wall-pathfix.patch` -> patched 3 files OK. `chmod 755` runner (patch has no mode line). Applied test/runner hashes: lab `029ac5e1...`, entry `5e6cc0f3...`, runner `1373e09ec604a1415d1f9d27b769c459d6b2bb65df396e1d605ac7ab7039448a` (matches candidate).
3. Blocker regression (symlink outside -> project, nonexistent child):
   - `--out <outside>/link-to-project/unwanted-probe` (link-to-project -> project) => `RC=2`, stderr `out parent must be outside project (canonical): .../apply/src/unwanted-probe`, `test -e $PROJ/unwanted-probe` => `MUTATED=NO`.
   - `--private-parent <outside>/link-to-project/unwanted-priv` => `RC=2`, canonical-inside-project refusal, `MUTATED=NO`; also `safe/out2` not created (`NO`) confirming rejection before out mkdir.
4. Path/symlink cases (all before any mutation):
   - Broken symlink whose target resolves inside project (`broken-link -> $PROJ/nope-missing-target`, arg `.../broken-link/child`) => `RC=2`, canonical `.../src/nope-missing-target/child`, `BROKEN_TARGET_CREATED=NO`.
   - Broken leaf symlink pointing into project (`broken-leaf-to-proj -> $PROJ/unwanted-leaf`) => `RC=2`, canonical inside project, `MUTATED=NO`.
   - Relative symlink to project (`../apply/src`) + nonexistent child => `RC=2`, canonical inside project, `MUTATED=NO`.
   - Symlink chain (`chain -> link-to-project -> project`) + nonexistent child => `RC=2`, canonical inside project, `MUTATED=NO`.
   - Path traversal (`.../safe/../evil`) => `RC=2`, `refusing '..' in out parent`.
   - `--private-parent` symlink-to-project + nonexistent child => `RC=2`, `MUTATED=NO`, `safe/out9` not created.
5. Positive bounded real-Jolt run (pinned `4.7.2.stable.official.ed1daf0bf`, private out/private-parent under scratch, no HOME override, timeout 400): `RC=0`; `YAW_WALL_LAB_SUMMARY {"checks":58,...,"failed":0,"pass":true,"physics":"Jolt Physics","event_faked":false,"production_modified":false,...}`; `CHECKS_TOTAL=58 CHECKS_FAILED=0`; unique `run.7w09jP` dir with retained summary/logs.
6. No-clobber: sentinel preserved (`SENTINEL=SENTINEL`), new `run.hCnZkW` created, `RC=0`.
7. Concurrency (same out parent, 2 parallel): `RC1=0 RC2=0`, two distinct run dirs (`run.7TwtDX run.Mc4gPu`).
8. Engine-error/cleanup: fake Godot (pinned version, emits `SCRIPT ERROR: boom`) => `RC=1`, retained summary/status written, staging cleaned (`STAGE_CLEANED`), `NO_UNWANTED_IN_PROJECT`.

## Findings (ranked)

1. **Low (residual symlink semantics, outside-project target creation):** a broken symlink whose target resolves *outside* project to a nonexistent path is accepted (canonical is outside project/not /tmp), and `mkdir -p` then creates that resolved outside target path. Observed: `broken-outside -> $OUTSIDE/nonexist-target/out` with child => `RC=0` and `nonexist-target` created. This is not project mutation and not pre-rejection mutation; but it follows a symlink to create a caller-specified outside path. Acceptable/risky depending on threat model; document if needed.
2. **Low (packaging):** patch carries no executable mode line; fresh `patch -p1` requires explicit `chmod 755 tools/impact_feed_lab/run_yaw_wall_contact_frame_lab.sh` (done in test).
3. **Note:** relative-symlink canonicalization uses `dirname/readlink` string join without normalizing `..` inside the resolved target; `refuse_unsafe` then rejects paths containing `..` (safe fail-closed, but may reject some benign relative symlinks).

## Verdict

**Accept for the reported blocker.** The `7638e60b` symlink-ancestor no-write blocker is fixed: symlink-to-project (+ nonexistent child), broken/relative symlinks, and symlink chains resolving inside project are canonicalized and rejected with `RC=2` before any mutation (no unwanted dirs created in project; out/private not created). Traversal (`..`) rejected. Focused real-Jolt lab passes (RC=0, 58/0), sentinels/concurrency preserved, engine-error exits 1 with cleanup. Residual low-risk note: broken symlink resolving to an outside nonexistent target can be accepted and created at the resolved outside path.

## Skipped / not run (accurate)

- No `/tmp` access (constraint); `/tmp` refusal not re-executed (code path present and previously reviewed).
- No explicit SIGTERM/signal trap live test (trap/cleanup code inspected; cleanup verified on error path and normal path).
- No full `run_impact_feed_lab.sh` parity suite rerun.
- Did not reproduce `7638e60b` pre-fix failure myself; relied on coordinator-reported blocker and verified fixed behavior.
- No broader symlink permutations beyond cases listed (e.g. symlinked project path, TOCTOU races, macOS /private/tmp variants beyond code check).
- No full acceptance/release/perf claims.
