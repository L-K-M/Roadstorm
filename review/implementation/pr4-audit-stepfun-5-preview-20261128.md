# Independent review: PR #4 audit fixes

## Reviewer, candidate and scope

| Item | Value |
| --- | --- |
| Actual model | `step-5-preview` (reported by the harness as `PI_MODEL=step-5-preview`) |
| Actual provider | `stepfun` (`PI_PROVIDER=stepfun`), reasoning level `medium` |
| Session | `01a223b7-848e-77a7-a992-e0232e61ec3e` |
| Date | 2026-11-28 (UTC) |
| Candidate | `606b7d9f3c5187191bbfe6e9d7b274fb88f7c6d5` ("Reap lab processes through the watchdog group"), PR #4 head, branch `audit-roadstorm-release-readiness` |
| Base | `f66b99e72c5bba1b0b2c524b30d7c616b515f0e1` |
| Diff | 16 files, +200/−149 (`git diff --stat f66b99e..606b7d9`) |
| Immutable input | `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/pr4-audit-stepfun-20261128/source` |
| Verdict | **changes required** (no implementation defect found that breaks a check; the required changes are documentation/contract drift inside the changed surface) |

I worked only from the immutable source archive and from `git show`/`git diff` against the
shared repository. I did not coordinate with the other reviewer, did not stage, commit,
pull or push, did not create branches, worktrees, chats or subagents, and modified no file
other than this report. Scratch directories created by the verified commands under the
source archive (`work/`, `tools/ci/out/logs`, `tools/ci/out/project-copy`,
`tools/ci/out/reports`, `tools/ci/out/test-list.txt`) were removed afterwards; the archive
is byte-for-byte as delivered apart from directory mtimes.

## Engine identity (important caveat)

`command -v godot` resolves to `/opt/homebrew/bin/godot`, a symlink to
`/Applications/Godot.app/Contents/MacOS/Godot`.

- `godot --version` prints exactly `4.7.2.stable.official.ed1daf0bf`, the pinned string.
- `shasum -a 256` of that binary is
  `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`, which equals the
  `editor_sha256` recorded in `tools/toolchain/pin/checksums.txt` and equals the digest of
  `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`,
  the install recorded as publisher-verified in
  `docs/evidence/godot-4.7.2-archive-verification.md`.

So every engine result below comes from a binary whose digest matches the recorded local
observation and the coordinator's install. I did **not** re-download the publisher's
`SHA512-SUMS.txt` or the release archive, so I did not independently re-perform upstream
verification; the "publisher-verified" status rests on the project's recorded evidence, not
on this review.

## Capability limits

- Text-only reviewer. No audio output, no rendered image, no windowed/GPU run, no
  controller, no target-platform launch. All audio, visual-readability, rendering-quality
  and input-device claims are **not verified** by me.
- I ran the headless labs and the boot smoke wrapper only. I did not run `ci.sh all`,
  `validate`, `export`, `capture`, `tools/toolchain/verify.sh`, the contract suites, the
  asset-manifest suites or the Python pin tests; those are outside the 16 changed files.
- I did not exercise `--strict-warnings`, `--in-place`, `--reuse-copy`, or the `--keep-scratch`
  paths beyond a single `--log`/`--keep-scratch`-free cancellation run.
- No review of the hosted GitHub Actions run: I could not execute `.github/workflows/ci.yml`
  on this host. `actionlint` is the only CI check I ran.
- Timing numbers are from this host (an external Thunderbolt volume), not from
  `ubuntu-latest`.

## Files inspected

All 16 changed files, plus the surrounding code they call into:

- `tools/smoke/run_boot_smoke.sh`, `tools/smoke/fault_injection.sh`,
  `tools/smoke/boot_smoke.gd`, `tools/smoke/README.md`
- `tools/ci/ci.sh`, `tools/ci/lib/common.sh` (the import path the new wrapper step uses),
  `tools/ci/README.md`
- `tools/drive_lab/run_validation.sh`, `tools/drive_lab/README.md`
- `tools/practice_flow_lab/run_practice_flow_lab.sh`, `tools/practice_flow_lab/README.md`
- `tools/road_strip_lab/validate_road_strip_lab.gd`, `tools/road_strip_lab/README.md`,
  `tools/road_strip_seam_lab/README.md`, `src/course/road_strip_baker.gd`
- `.github/workflows/ci.yml`
- `docs/SETUP.md`, `docs/STATUS.md`, `PLAN.md`, `AGENTS.md`, `plan/IMPLEMENTATION.md`

## Commands actually run and outcomes

All commands were run from the source archive unless noted.

| # | Command | Outcome |
| --- | --- | --- |
| 1 | `sh -n tools/smoke/run_boot_smoke.sh tools/smoke/fault_injection.sh tools/drive_lab/run_validation.sh tools/practice_flow_lab/run_practice_flow_lab.sh` | **pass** (no syntax errors; `sh` is `/bin/sh`, bash in POSIX mode) |
| 2 | `command -v actionlint && actionlint .github/workflows/ci.yml` | **pass**, exit 0, no diagnostics |
| 3 | `GODOT_BIN="$(command -v godot)" sh tools/smoke/run_boot_smoke.sh` | **pass**, exit 0. Pinned build accepted; private copy imported; `[boot-smoke] PASS:` printed; 5.7 s wall clock. Only a `WARNING: 4 ObjectDB instances were leaked at exit` line, which is not in the error pattern |
| 4 | `GODOT_BIN="$(command -v godot)" sh tools/smoke/fault_injection.sh` | **pass**, exit 0, `8/8 cases behaved as expected`, isolation verified, 39.0 s wall clock. Every expected exit code and every expected diagnostic matched |
| 5 | `sh tools/drive_lab/run_validation.sh --project . --godot /opt/homebrew/bin/godot --timeout 120` (cwd `/tmp`, relative `--project .`) | **pass**, exit 0. `DRIVE_LAB_SUMMARY` 17 cases / 5,440 checks / 0 failed, `BAD_CONFIG_RESULT` 99 checks / 0 failed, failure probe rc 3 with `pass:false`. 7.4 s |
| 6 | `sh tools/practice_flow_lab/run_practice_flow_lab.sh --project . --godot /opt/homebrew/bin/godot` (relative `--project .`) | **pass**, exit 0. Pass case 36 checks / 0 failed; `--expect-failure` rc 1 with 1 failed check. 2.3 s |
| 7 | Same runner with `--project ..` from `$S/tools` (a genuinely relative path from a different cwd) | **pass**; the project root was resolved to an absolute path before staging |
| 8 | TERM to the practice-flow runner mid-engine-call (`kill -TERM` 2.5 s in) | exit **143**, engine tree reaped (no `Godot.app` process left), staging and cache directories removed, cancellation notice written to both stderr and `--log` |
| 9 | TERM to the drive-lab runner mid-import (`kill -TERM` 0.4 s in) | exit **143**, no leftover `Godot.app`, no leftover `drive-lab-stage.*` directory |
| 10 | INT to the practice-flow runner 2.2 s in | run completed before the signal (whole run is 2.3 s); not a cancellation test, recorded as such |
| 11 | `sh tools/practice_flow_lab/run_practice_flow_lab.sh --godot ... --timeout 5 --lock <held lock>` (a second process held the lock with `lockf -k`) | **pass** as designed: the run failed after **5.09 s** with exit 2, proving the single watchdog bounds lock acquisition as well as engine execution |
| 12 | `run_validation.sh`/`run_practice_flow_lab.sh` with `--lock /tmp/nope/deep/lock` | **pass** as designed: exit 2 with a visible `/tmp/nope/deep/lock: No such file or directory` and `engine --version failed or timed out`; no silent green |
| 13 | `GODOT_BIN=... sh tools/smoke/run_boot_smoke.sh --project /tmp/othertree` (a separate plain copy) | **pass**, exit 0 |
| 14 | `GODOT_BIN=... sh /tmp/rotree/tools/smoke/run_boot_smoke.sh` on a read-only tree | **pass** as designed: exit 2, `mktemp: mkdtemp failed ... Permission denied`, `FAIL: could not create scratch directory`. No false pass |
| 15 | `tools/ci/ci.sh test --list` | **pass**, exit 0; discovers exactly `res://tests/handling/pure_motor_entry.gd` and `res://tools/smoke/boot_smoke.gd`, matching `docs/SETUP.md` |
| 16 | Private copy: `godot --headless --path <copy> --import`, then `--script res://tools/road_strip_lab/validate_road_strip_lab.gd`, then `--script res://tools/road_strip_lab/failure_probe.gd` | **pass**: `ROAD_STRIP_LAB_SUMMARY {"cases":5,"checks":158,"failed":0,"pass":true}`; failure probe rc 3 with 1 failed check. Exactly the numbers the updated README claims |
| 17 | Private copy: the two `road_strip_seam_lab` commands as newly written in its README (no `--quit-after 1`) | **pass**: `ROAD_STRIP_SEAM_LAB_SUMMARY {"cases":5,"checks":22,...,"pass":true}`; failure probe rc 3 |
| 18 | Direct probes of the shell primitives the refactor relies on | see "Mechanism verification" below |

### Mechanism verification

I verified the two mechanisms the commit's message and `docs/STATUS.md` claim, rather than
assuming them:

- **The lock survives the `exec` and is held for the whole engine call.** macOS `/usr/bin/lockf`
  accepts the fd form (`lockf [-s] [-t seconds] fd`) and implies `-k` for it. Running
  `sh -c '"/usr/bin/lockf" 9 || exit "$?"; shift; exec "$@"' sh /usr/bin/lockf sleep 6 9>>$L`
  and then attempting a second acquisition with `lockf -t 1 $L echo ...` produced
  `lockf: $L: already locked` (exit 75); after the holder exited the same command succeeded.
  `lsof` on the exec target showed fd 9 open on the lock file. So the fd-inherited advisory
  lock is held by Godot itself, and the lock is released when the supervised process exits.
- **`timeout` is the process-group leader and a group kill reaps descendants.** With
  `timeout -k 5 60 sh -c 'sleep 300 & exec sleep 300'`, `ps -o pgid=` showed the `timeout`
  PID equal to the PGID, and `kill -TERM -- -<pid>` removed the supervisor, the exec'd
  `sleep` **and** the grandchild `sleep` that outlived its immediate parent. With a plain
  `sh -c` (no `timeout`), the same group kill correctly failed and the fallback path was
  needed, which is why the `ps -o ppid=` check in `cancel()` matters.
- **GNU `timeout` really terminates the exec'd child on expiry.** `timeout -k 5 2 sh -c 'exec sleep 31'`
  returned 124 and left no `sleep 31`.
- **`exit 143` inside the HUP/INT/TERM trap still runs the EXIT trap**, so `cleanup()` removes
  the staging directory. Verified with a minimal reproduction and then with the real runners
  (commands 8 and 9).

## Ranked actionable findings

No finding below breaks a check that currently passes. Ranked by verified impact.

### F1. `tools/drive_lab/run_validation.sh` documents a lock invocation the code no longer uses

`tools/drive_lab/run_validation.sh:17`

```
# Every engine invocation is serialized on a shared Godot test lock with
# `/usr/bin/lockf -k`, bounded by the requested watchdog, and runs with a
```

The code now uses the descriptor form with no `-k` (`run_validation.sh:144-156`:

```
timeout -k 5 "$_limit" sh -c '
	"$1" 9 || exit "$?"
	shift
	exec "$@"
' sh "$lockf_bin" "$@" 9>>"$lock_file" >>"$_out" 2>&1 &
```

). The `-k` behaviour is now implied by the fd form (macOS `lockf(1)`: "The `-k` option is
implied when a file descriptor is in use"), so the code is right and the comment is stale.
The README was updated (`tools/drive_lab/README.md` now says `/usr/bin/lockf`); the script
header was not.

Classification: **optional improvement** (comment drift inside a changed file; no behavioural
effect). Fix: reword line 17 to "with `/usr/bin/lockf` on an inherited descriptor".

### F2. `run_boot_smoke.sh` reports a missing `tools/ci/ci.sh` as a check failure (exit 1), not a usage error (exit 2)

`tools/smoke/run_boot_smoke.sh:118-122` is the new import step; the preflight at
`run_boot_smoke.sh:82-90` checks only `project.godot` and `tools/smoke/boot_smoke.gd`. The
wrapper now has a hard dependency on `tools/ci/ci.sh` that it never verifies.

Verified by removing `tools/ci/ci.sh` from a private copy of the candidate:

```
[run-boot-smoke] engine is the pinned build: 4.7.2.stable.official.ed1daf0bf
[run-boot-smoke] importing a private project copy
sh: /tmp/nocitree/tools/ci/ci.sh: No such file or directory
[run-boot-smoke] FAIL: headless import failed
exit=1
```

The wrapper's own documented contract (`run_boot_smoke.sh:27-28`, `tools/smoke/README.md:25-27`)
is `2 = the wrapper could not run`. A missing entry point is exactly that, and reporting it as
exit 1 makes an unusable toolchain indistinguishable from a failed check.

Classification: **implementation defect, minor severity** (wrong exit class and a misleading
message; the run does fail loudly, so nothing is silently accepted). Fix: add
`[ -f "$DEFAULT_PROJECT_DIR/tools/ci/ci.sh" ] || die 2 "..."` to the preflight, or check the
`sh` invocation's status separately. `tools/smoke/fault_injection.sh:171` has the same gap
(it checks only for `tools/smoke/run_boot_smoke.sh` in the snapshot).

### F3. `tools/smoke/README.md` and `docs/SETUP.md` still describe the pre-change wrapper

`tools/smoke/README.md` was **not** updated by this PR, yet the wrapper's contract changed:

- `tools/smoke/README.md:18-23` still says the wrapper "runs the check headless and captures
  stdout and stderr" and "fails if the check exits nonzero **or** if the engine reported a
  script error". It does not mention the private-copy import, and it does not mention the new
  required `[boot-smoke] PASS:` completion marker (`run_boot_smoke.sh:141-142`), which is the
  substantive new guarantee.
- `tools/smoke/README.md:77` says "Every case runs in a private temporary directory". The
  fault-injection work directory is now `$PROJECT_DIR/work/boot-fault-injection.XXXXXX`
  (`fault_injection.sh:74-75`) and the wrapper's scratch is
  `$DEFAULT_PROJECT_DIR/work/boot-smoke.XXXXXX` (`run_boot_smoke.sh:108-109`). Both are under
  the gitignored `/work/` tree by design, not under `TMPDIR`.
- `docs/SETUP.md:196` repeats "Both run only in private temporary directories".

Consequences a reader would get wrong: the commands are believed to need no writable path
inside the checkout, and the wrapper is believed not to need a writable checkout at all.
Command 14 above shows a read-only tree now fails with exit 2.

Classification: **missing evidence / documentation drift**. `docs/SETUP.md:161-164` *was*
updated correctly, so the drift is confined to `tools/smoke/README.md` and the one
`docs/SETUP.md:196` phrase. Fix: update the README's steps 2-3, add the completion marker,
and replace "private temporary directory" with "under the repository's ignored `work/` tree".

### F4. The seam cap model in `_check_collision_slivers` does not match the baker's documented rule

`tools/road_strip_lab/validate_road_strip_lab.gd:312-320` computes

```
var cap := minf(OVERLAP_MAX_M, OVERLAP_MAX_CHORD_FRACTION * inside_chord)
```

from **this chunk's own** adjacent chord. The baker
(`src/course/road_strip_baker.gd:1041-1048`) uses the **shorter** of the inside and outside
chords:

```
var shortest := minf(p_inside_chord_m, p_outside_chord_m)
var overlap := minf(COLLISION_SEAM_OVERLAP_M, COLLISION_SEAM_OVERLAP_MAX_FRACTION * shortest)
```

The updated README states the rule as "capped at 25% of the shorter adjacent segment", i.e.
the baker's form. The main fixture uses equal 10 m chords, so both models agree there and the
suite passes; no fixture drives an asymmetric chord through `_check_collision_slivers`, so the
divergence is currently unexercised. The new `_check_short_seam`
(`validate_road_strip_lab.gd:399-429`) measures reach instead and does pin the documented
limits, so there is no false pass today.

Classification: **optional improvement** (latent test/model mismatch; no current false
negative). Fix: use `minf(inside_chord, outside_chord)` in `_check_collision_slivers`, or add
an asymmetric fixture through that function.

### F5. The new wrapper step imports the private copy twice per run

`ci.sh import` calls `ci_prepared_copy`, which runs `--import` itself when the copy has no
`.godot/` cache (`tools/ci/lib/common.sh`, `ci_prepare_copy`), and then `cmd_import` runs
`--import` again (`tools/ci/ci.sh:1054-1080`). The new `run_boot_smoke.sh` step therefore
performs two full cold imports per invocation, and the fault-injection harness performs two
per case: 16 imports for the 8-case suite.

Measured: the whole suite took 39.0 s on this host (about 4.9 s per case). The CI step's
`timeout -k 10 300` bound therefore has headroom, but roughly half of it is redundant work,
and `ubuntu-latest` I/O is slower than this host's.

Classification: **optional improvement** (performance/headroom, not correctness). Fix: have
`cmd_import` skip the second import when `ci_prepared_copy` has just imported, or accept
`--reuse-copy` semantics in the wrapper.

### F6. Cancellation prints a bash job-status line on the runner's stderr

Because the supervised engine call is a background job of the runner shell, killing its
process group makes the shell report it, e.g.

```
tools/practice_flow_lab/run_practice_flow_lab.sh: line 163:  9651 Terminated: 15  env PATH=... timeout -k 5 ... 9>> "$LOCK_FILE" >> "$_log" 2>&1
```

This appears in addition to the intended `[...] cancelled after reaping engine children`
notice, and it echoes the full command line including the lock path and the Godot binary
path. Verified in both lab runners (commands 8 and 9).

Classification: **optional improvement** (log noise; no behavioural effect, no secret
exposure in this project). Fix: `disown` the background job, or run the runner under
`set +m` semantics that suppress job reporting.

### F7. `run_boot_smoke.sh --project <dir>` is not self-contained

The wrapper resolves scratch and the tooling from its **own** tree
(`$DEFAULT_PROJECT_DIR`, `run_boot_smoke.sh:108` and `:121`) while it copies the *target*
`--project` tree. Verified: `run_boot_smoke.sh --project /tmp/othertree` (command 13) ran the
wrapper's own `tools/ci/ci.sh` and created its scratch under the wrapper's `work/`.

Functionally correct and it passed, but `docs/SETUP.md:86-87` advertises `--project <dir>` as
"for another checkout or snapshot" without noting that the wrapper's own tree must be present
and writable. `ci_prepare_copy` also overlays the wrapper's `tools/ci` into the copy, so the
checked-out tooling is not purely the target's.

Classification: **optional improvement** (documentation precision). Fix: state the
provenance, or derive the scratch root and `ci.sh` from `$PROJECT_DIR`.

### F8. `run_practice_flow_lab.sh --help` omits the private-lock fallback

`run_practice_flow_lab.sh:56-59` (the `usage()` text) says only "Every Godot call is
serialized on a shared lock (default `<project>/work/agents/coordinator/godot-test.lock`)".
The file header at `:22-27` and the code at `:195-201` do document the private in-scratch lock
used for a plain source archive. A user reading only `--help` would not learn that the
runner can run outside the live repository.

Classification: **optional improvement**.

### F9. Narrow signal race between `&` and `engine_pid=$!`

In `run_bounded` (`drive_lab/run_validation.sh:144-156`) and `run_engine`
(`practice_flow_lab/run_practice_flow_lab.sh:214-226`), the background job is started and
`engine_pid` is assigned in two separate commands. A HUP/INT/TERM arriving between them would
run `cancel()` with `engine_pid` empty, so the group kill would be skipped; the EXIT trap
would still remove the scratch. This is a sub-millisecond window and I could not reproduce
it.

Classification: **optional improvement** (hardening).

### F10. Cosmetic: the runners report a staging path that no longer exists

`drive_lab/run_validation.sh` ends with `[run-validation] PASS (isolated project: $stage)`
even when `cleanup()` has already removed `$stage`. Same for the practice-flow runner.

Classification: **optional improvement** (cosmetic).

## Items checked and found correct

- **`tools/smoke/run_boot_smoke.sh` cold-checkout import.** The wrapper builds a private copy
  through `ci.sh import`, which excludes `.git`, `.godot`, `work` and `build`
  (`tools/ci/lib/common.sh`, `ci_copy_project`), overlays the live `tools/ci`, and runs
  `--import` with a private `HOME`/`TMPDIR`/`XDG_*`. Verified from a tree with no `.godot/`
  (commands 3, 13, 14).
- **No cache leakage.** `fault_injection.sh`'s own post-run check passed: "isolation
  verified: live `src/boot/` and `scenes/` are unchanged and no cache leaked into the
  checkout" (command 4).
- **The required completion marker.** `run_boot_smoke.sh:141-142` requires
  `^\[boot-smoke\] PASS:` after the exit-status and error-pattern gates. Confirmed present on
  a clean run and confirmed to be the deciding signal: the eight fault cases each failed for
  the right reason, and case 4 (a runtime error that leaves the engine running and the
  in-script verdict at PASS) still exits 1 through the wrapper's error scan.
- **The engine-error gate.** `ERROR_PATTERN` is unchanged and still fails on
  `SCRIPT ERROR|Failed to load script|Parse Error|^ERROR:|^USER ERROR:`. All eight expected
  diagnostics matched, including `res://src/boot/game.gd`,
  `Node not found: "NoSuchNode"`,
  `menu quit button has no 'pressed' connection`,
  `res://src/boot/does_not_exist.gd`, `physics/3d/physics_engine is` and `Jolt Phsyics`.
- **`fault_injection.sh` scratch under `work/`.** `fault_injection.sh:74-75` creates
  `$PROJECT_DIR/work/boot-fault-injection.XXXXXX`; `/work/` is gitignored
  (`.gitignore:2`), and the snapshot `tar` excludes `./work`, so the harness's own work
  directory is never copied into a case. The EXIT trap removes it.
- **All eight fault-injection cases**, with exact expected exit code and expected
  diagnostic (command 4): 8/8.
- **Relative `--project` resolution.** Both lab runners canonicalise the project root before
  staging (`drive_lab/run_validation.sh:119-123`, `practice_flow_lab/run_practice_flow_lab.sh:110-115`).
  Verified with `--project .` from a different cwd and with `--project ..` from
  `tools/` (commands 5, 6, 7). This closes the previously recorded defect where a relative
  path made the private `HOME` relative.
- **Lock acquisition, one watchdog, cancellation.** Verified in "Mechanism verification"
  and commands 8, 9, 11. The lock is held by the supervised process itself (so a killed
  engine cannot leave the shared lock held), `timeout` bounds lock waiting, and
  `kill -TERM -- -<pid>` reaps the whole owned group including reparented descendants.
  Exit 143, no leftover engine process, no leftover staging directory in both runners.
- **Timeout clamping.** `--timeout` is clamped to 120 s in both runners and rejects
  non-numeric input.
- **`road_strip_lab` independent checks.** The validator no longer reads the baker's tuning
  constants; it declares `OVERLAP_MAX_M`, `OVERLAP_MAX_CHORD_FRACTION`, `OVERLAP_MIN_M`
  (`validate_road_strip_lab.gd:18-20`) and adds `_check_short_seam` with a 2 mm chord
  (expected 0.5 mm reach on both chunks) and a 0.2 mm chord (expected no sliver at all).
  Verified: 5 cases / 158 checks / 0 failures, failure probe rc 3 (command 16). The README's
  "5 cases/158 checks" and "exited 3" claims are exact.
- **`road_strip_seam_lab` README commands.** The `--quit-after 1` removal is correct: both
  documented commands now produce output and the expected exit codes (command 17), 5 cases /
  22 checks.
- **`.github/workflows/ci.yml`.** The new step is well-formed (`actionlint` clean), uses the
  digest-verified `steps.godot.outputs.bin` via `GODOT_BIN`, derives the project root from the
  script's own location, and is bounded by `timeout -k 10 300`. Locally the same suite takes
  39 s. Note the step has no `shell: bash` + `set -euo pipefail` like its neighbours; the
  default `bash -e` is sufficient for a single command.
- **`docs/SETUP.md` claims.** `test --list` really discovers exactly the two named checks
  (command 15). The boot-wrapper and fault-injection descriptions are accurate apart from
  F3's "private temporary directories".
- **`PLAN.md`, `AGENTS.md`, `plan/IMPLEMENTATION.md`.** The rewording is internally
  consistent: the named Opus 5.5 / GPT-6.2 Sol reviewer rows are removed from the routing
  table and from the mandatory-review section, replaced by "two separate reviews by different
  permitted models" with a recorded substitution route. The referenced evidence file
  `docs/evidence/m012-checkpoint-9a038b5-decision-20261128.md` exists, and
  `docs/STATUS.md:779` records that the 9a038b5 checkpoint was reviewed by LongCat 2.5 and
  GLM 5.4 with the substitution reason. This is a deliberate governance relaxation, not a
  documentation error. It does remove the previous explicit guarantee "Required Opus/Sol
  review identities may not be silently substituted"; the replacement relies on "record the
  route". Worth a conscious decision, not a fix.
- **`docs/STATUS.md` audit paragraph.** The claims I could check are all true on this
  candidate: the wrapper failed from cold source before and now imports a private copy;
  hosted CI runs the eight-case suite with per-case diagnostics; practice flow resolves a
  relative project path; both runners supervise lock acquisition and Godot under one
  watchdog and cancel the owned group including reparented descendants; the strip validator
  independently checks the 1 mm bound, the shorter-chord cap and the floor with 158 checks
  across five cases; and the pinned local engine passed the cold boot, practice, DriveLab and
  strip checks (commands 3, 4, 5, 6, 16, 17). The claim "The known headless audio shutdown
  warning was still reproducible" is **not verified** by me (capability limit).
- **Cross-reference note, outside the candidate:** this machine's harness-level
  `AGENTS.md` still states that the implementation run must "obtain the required independent
  Opus 5.5 and GPT-6.2 Sol checkpoint reviews", which now contradicts the repository's
  updated `AGENTS.md`/`plan/IMPLEMENTATION.md`. The owner's standing notes (no Anthropic on
  Venice, no OpenAI for subagents) support the repository's new wording. Flagging for the
  coordinator; not a change to this PR.
- **Shared-checkout note, outside the candidate:** the shared repository working tree at
  `f66b99e` carries an unrelated uncommitted modification to
  `.github/workflows/zai-code-review.yml` (+13/−4). I did not create it and did not touch it.

## Disposition of findings

| Finding | Class | Severity | Action |
| --- | --- | --- | --- |
| F2 | implementation defect | minor | **Fix required** before merge: wrong exit class and misleading message for a missing `ci.sh` dependency |
| F3 | documentation drift | minor | **Fix required** before merge: `tools/smoke/README.md` and `docs/SETUP.md:196` describe superseded behaviour |
| F1 | comment drift | trivial | Optional; cheap and low-risk |
| F4 | latent test/model mismatch | minor (unexercised) | Optional |
| F5 | redundant work | minor | Optional |
| F6, F8, F9, F10 | cosmetic / hardening / precision | trivial | Optional |

## Verdict

**changes required.**

The behavioural work is sound: I reproduced the cold-checkout import, the completion-marker
gate, all eight fault-injection cases with their exact exit codes and diagnostics, relative
`--project` resolution, lock acquisition under a single watchdog, cancellation with exit 143
and a fully reaped engine tree, and the independent 1 mm / shorter-chord / floor checks with
the documented 5 cases / 158 checks. No check that should pass fails, and no failure is
reported as a pass. The two required changes are the exit-class contract violation in
`run_boot_smoke.sh` (F2) and the stale `tools/smoke/README.md` / `docs/SETUP.md` description
of the wrapper (F3); both are confined to the changed surface and both are cheap to fix.
Everything else is optional.

## Verification gaps

- No hosted CI run was executed or inspected; `actionlint` is the only CI evidence.
- No audio, visual, windowed, controller, GPU or target-platform verification (text-only
  reviewer). All such claims in the candidate are **not verified**.
- Upstream publisher re-verification of the engine archive was not re-performed; the
  "publisher-verified" status rests on the project's recorded evidence.
- `ci.sh all`, `validate`, `export`, `capture`, `tools/toolchain/verify.sh`, the contract
  suites, the asset-manifest suites and the Python pin tests were not run.
- `--strict-warnings`, `--in-place`, `--reuse-copy`, `--keep-scratch` and the `--log` copy
  paths were not exercised.
- CI timing headroom on `ubuntu-latest` is inferred from a 39 s local run, not measured.

## Scoped recheck of 7931f50

Scoped recheck of the corrected candidate only. No coordination with the other
reviewer; no file other than this report modified; no Git operation performed.

| Item | Value |
| --- | --- |
| Candidate | `7931f507f62a6d35d257eb0b35a1ebdbb3db077c` ("Address PR #4 review findings"), PR #4 head |
| Base | `606b7d9f3c5187191bbfe6e9d7b274fb88f7c6d5` (verified ancestor of the candidate) |
| Correction diff | `git diff 606b7d9..7931f50`: 5 files, +20/−11 |
| Immutable input | `work/agents/pr4-recheck-stepfun-20261128/source` |
| Engine | `/opt/homebrew/bin/godot`, `4.7.2.stable.official.ed1daf0bf` (the pinned build) |

### Commands and outcomes

1. `sh -n tools/smoke/run_boot_smoke.sh tools/smoke/fault_injection.sh tools/drive_lab/run_validation.sh`
   All three parse; exit `0`.
2. Missing-`ci.sh` preflight, run from a fresh snapshot staged under the ignored
   `work/` tree (`.git`, `.godot`, `work/` excluded; `tools/ci/ci.sh` moved aside):
   ```
   stage=$(mktemp -d "$PWD/work/recheck.XXXXXX")
   tar -cf - --exclude=./.git --exclude=./.godot --exclude=./work . | tar -xf - -C "$stage"
   mv "$stage/tools/ci/ci.sh" "$stage/tools/ci/ci.sh.hidden"
   (cd "$stage" && GODOT_BIN="$(command -v godot)" sh tools/smoke/run_boot_smoke.sh; echo "exit=$?")
   ```
   ```
   [run-boot-smoke] FAIL: '.../work/recheck.O5OMUu' has no tools/ci/ci.sh
   exit=2
   ```
   Exit class `2`, as required, with an actionable message, and before any import
   was attempted. (The `work/` parent had to be created first; `mktemp -d` under
   a nonexistent `work/` fails. That is a property of the harness script in the
   task text, not of the candidate.) The scratch stage was removed afterwards.
3. `GODOT_BIN="$(command -v godot)" sh tools/smoke/fault_injection.sh` in the
   live archive: `8/8 cases behaved as expected`, `PASS`, exit `0`, and
   `isolation verified: live src/boot/ and scenes/ are unchanged and no cache
   leaked into the checkout`. Each case's observed exit matched the expected one
   (`0`, `1`, `1`, `1`, `1`, `1`, `1`, `1`), including the completion-marker and
   error-scan diagnostics.

### Reading of the correction

- The new preflight checks `$DEFAULT_PROJECT_DIR/tools/ci/ci.sh`, not
  `$PROJECT_DIR`. That is the correct path: the import step shells out to
  `"$DEFAULT_PROJECT_DIR/tools/ci/ci.sh"`, so the guard now mirrors the exact
  dependency, and `--project <other dir>` cannot mask a broken wrapper install.
- `fault_injection.sh` gained the matching snapshot guard plus a `python3`
  availability check and `|| die 2` on both injection heredocs, so an injection
  failure can no longer be mistaken for an injected fault.
- `tools/smoke/README.md` and `docs/SETUP.md` now describe the private-copy
  import, the required `[boot-smoke] PASS:` marker and the `work/` scratch tree,
  matching the observed behaviour. The `run_validation.sh` header now says
  `/usr/bin/lockf` on an inherited descriptor, matching the code.
- The README edit leaves one ragged line wrap ("the live tree. The live
  sources,"); cosmetic only, and already logged as a trivial optional in the
  original audit.

### Repository state after the recheck

The archive's Git state is unchanged: only the pre-existing, unrelated
modification to `.github/workflows/zai-code-review.yml` and the untracked
review reports remain in `git status`. No branch, commit or index change was
made anywhere.

### Verdict

**pass.** The correction delivers the required exit class `2` for a missing
`tools/ci/ci.sh`, the fault suite still reports `8/8` with exit `0`, syntax
checks pass, and the documentation and comment drift noted as required fixes in
the original audit (F2, F3) plus the optional F1 are resolved. No new finding.
