Reviewer route: Mistral Vibe `zai-glm-5-3-flash`.

# Independent review: final impact-feed runner (`tools/impact_feed_lab/run_impact_feed_lab.sh`)

Reviewer: GLM (release-resume-impact-runner-review-glm)
Scope: the runner file inside `work/agents/release-resume-impact-feed/impact-feed.patch`,
SHA-256 `a20a3dc96b4e37487ef00a8877fee5a85adf66452b4b2431c39b1ebf6601427e`
(verified against the delivered file). Production GDScript sources were reviewed
separately and are out of scope here, except where runner behavior interacts
with them.

## Verdict

PASS with findings. The runner is safe to keep as the validation entry point
for this patch. All six requested areas check out, one provenance
inconsistency and one partial hermeticity gap should be recorded (see
Findings 1 and 2). No finding invalidates the functional results.

## Evidence inspected

- `impact-feed.patch` (runner at patch lines 1157-1301; byte-identical to
  `patch/tools/impact_feed_lab/run_impact_feed_lab.sh`).
- `runner-validation/` (round 1, HOME-sentinel variant) and
  `runner-validation-2/` (final): `runner-output.log`, `nested-parent.log`,
  `snapshot-file-list.txt`, preserved private dir
  `private-parent/roadstorm-impact-feed.6CWfjx` (logs kept, `source/`,
  `tmp/`, `data/`, `config/`, `cache/` removed).
- Coordinator: `normal.log` (full pass at 13:18:19 against the delivered
  runner bytes - verified byte-identical to the patch's runner),
  `failure.log` + `log-parent/road-...nhSaiU` (deliberate import-failure
  run), `fail-godot` stub.
- My own isolated checks with a stub `GODOT_BIN` (harness under
  `/tmp/rs-review-check/`, no shared sources touched):
  1. Symlinked `IMPACT_FEED_PRIVATE_DIR` resolving inside
     `ROADSTORM_SOURCE`: exit 2, canonical rejection message, no child
     directory created.
  2. Chained symlink (link -> link -> outside) plus `..`-containing parent:
     chained link resolved to the outside parent and the run proceeded to
     the labs; the `..` parent was rejected with exit 2.
  3. Mid-run failure (stub lab emits `"pass":false`): nonzero exit,
     `IMPACT_FEED_LOG_DIR` already printed, logs and summaries kept, all
     five disposable subdirectories removed, caller sentinel preserved.
  4. Copy exclusions probed from inside the run: `.env`, `build/`,
     `saves/`, `.god/`ot, `work/` absent from the copied source; required
     `tools/` entry points present.

## Focus areas

### Safe cleanup - OK

- `cleanup()` removes exactly the five disposable subtrees plus the lock
  file, never `$PRIVATE` itself, so logs, JSONs and summaries survive for
  inspection. Verified in both preserved private dirs and in my check 3.
- `trap cleanup EXIT` plus `trap 'exit 143' HUP INT TERM` covers normal,
  failed and signalled exits; the signal trap routes through the EXIT trap.
  The trap is installed after `PRIVATE` is assigned, so no unbound variable
  in the trap.
- Caller-owned contents of `IMPACT_FEED_PRIVATE_DIR` (sentinels) survive in
  all runs. Rejections happen before any directory is created.
- Minor: one retained log directory accumulates per run under the parent
  (intentional for discoverability, unbounded over many runs).

### Canonical nested/symlink parent isolation - OK

- Both `ROOT` (`pwd -P`) and `PRIVATE_PARENT` (`os.path.realpath`) are
  canonicalized before the inside-source prefix test, so nested and
  symlinked parents cannot smuggle the private tree into the source or vice
  versa. Verified live (checks 1-3) and by `nested-parent.log` (including a
  `..` path). Rejection is exit 2 before `mkdir -p`, so nothing is created
  in the source.
- Additional guards: `project.godot` presence, `.git` absence (isolated
  snapshot, not a checkout), required entry points, exact engine pin string
  match. All pass in the evidence.
- `ROOT="/"` would degenerate the prefix test, but that is not a realistic
  source; not a finding beyond this note.

### Log discoverability, including failure - OK

- `IMPACT_FEED_LOG_DIR=$PRIVATE` is echoed before any Godot call, so even
  hard failures (timeout kill, engine abort under `set -e`) leave a
  discoverable directory. Demonstrated by the coordinator's real import
  failure: `failure.log` holds only the `IMPACT_FEED_LOG_DIR` line and the
  private dir retains `import.log` with the failure text.
- On engine-error detection, `check_engine_log` cats the full log to stderr
  before exiting. On summary/JSON gate failures the step's grep pipeline
  fails under `pipefail` and the summary line was already tee'd to
  `*-summary.log`.
- Minor: a nonzero `run_godot` with a clean-looking log (e.g. `timeout`
  rc 124) exits via `set -e` without a specific message; the log is still
  discoverable at the printed path. Cosmetic only.

### Status checks - OK

- Each lab is gated on its final `*_SUMMARY` line with `"pass":true`, and
  the combined lab additionally on `CHECKS_TOTAL=...CHECKS_FAILED=0`.
- Race enabled/disabled runs are cross-checked in Python: both `pass`,
  identical full trace digests, `feed_published_before_lifecycle > 0` only
  when enabled. Both deliberate failure controls must return rc 1 with
  `pass:false`, and their logs are still error-scanned.
- Assumption: the `scan_project.gd` step is only error-scanned, so its
  violation handling relies on that script exiting nonzero (repo-owned,
  outside runner scope).

### `lockf` and `timeout` - OK with one design note

- Flags are valid on this macOS (`usage: lockf [-knsw] [-t seconds]`);
  every Godot call is bounded at 600 s plus a 5 s `-k` grace.
- Design note: `LOCK` lives inside the per-run `$PRIVATE`, so the lock can
  never contend with another run and `-w -t 600` can never block; within a
  run the calls are sequential anyway. `lockf` is currently a no-op. If it
  was meant to serialize concurrent runner invocations against shared
  state (see Finding 2), the lock path would need to be shared (e.g. under
  `PRIVATE_PARENT` or a fixed user path).

### Source copy - OK

- `tar -cf - . | tar -xf -` is covered end to end by `pipefail`; no
  verification digest of the copy, which is acceptable given the later
  import would fail on a truncated tree.
- Exclusions verified two ways: the `snapshot-file-list.txt` from the real
  run (no `work/`, `build/`, `dist/`, `saves/`, `.godot/`, `captures/tmp/`,
  `__pycache__`, `.env*`, `.DS_Store`; only `.gitignore`/`.github/`
  match `.git`, and the runner independently rejects a `.git` checkout) and
  my in-run probe (check 4).
- No symlinks exist in either validation copy (`find -type l` empty), so
  symlink escape through the copy was not exercised by the real runs; the
  runner's own writes are confined to `$PRIVATE`, and lab outputs go to
  `--output` paths inside `$PRIVATE`.

## Findings

1. **Provenance inconsistency (should be recorded, not blocking).**
   `REPORT.md` (line 17) and `evidence/SHA256SUMS` record the final patch
   as `cd1e4494...`, but the delivered `impact-feed.patch` is
   `a20a3dc9...`; the patch and the embedded runner were rewritten at
   13:17:29, after the manifest (13:17:06) and `REPORT.md` (13:16:58).
   The runner bytes in the delivered patch are identical to the ones the
   coordinator validated end to end at 13:18 (`normal.log`, full pass), so
   the delivered runner does have passing evidence - but
   `runner-validation-2/` evidence was produced by the earlier revision and
   the recorded manifest is stale. The manifest and REPORT should be
   refreshed to `a20a3dc9...`.
2. **macOS hermeticity gap: Godot writes into the real `$HOME` (moderate).**
   The runner redirects `TMPDIR`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and
   `XDG_CACHE_HOME` but deliberately never assigns `HOME` (matching
   `run_validation.sh` conventions). On macOS Godot ignores the XDG
   variables for its Library paths: the round-1 `home-sentinel` shows
   `Library/Application Support/Godot/editor_settings-4.7.tres` and
   `Library/Caches/Godot/editor_doc_cache-4.7.res` created under a
   redirected HOME, and the final runs wrote to the real HOME -
   `~/Library/Application Support/Godot/app_userdata/Roadstorm Racer!/logs/godot2026-12-04T13.16.15.log`,
   `...13.17.53.log`, `...13.18.02.log` and `editor_settings-4.7.tres`
   (mtime 13:17:52) all correspond to the final validation and coordinator
   runs. Consequences: runs are not fully hermetic, the user's real HOME
   engine state is mutated, and concurrent runner invocations contend on
   the same editor settings file (unprotected, see `lockf` note). The
   round-1 `HOME=$sentinel` invocation shows the fix: bind-mount-style
   `HOME=` redirect when invoking the runner, or set it inside the runner
   to `$PRIVATE/home`.
3. **Minor, accepted:** retained log dirs accumulate one per run under
   `IMPACT_PRIVATE_PARENT`/default `TMPDIR`; `timeout` kills exit without a
   dedicated message; `lockf` is a no-op as wired.

## Bottom line

Cleanup, isolation, gating, copy and failure behavior all behave as
documented and were reproduced independently where cheap. Record Finding 1
(stale SHA in REPORT/manifest) and decide whether Finding 2 (real-HOME
writes on macOS) is accepted for validation use or fixed with a `HOME`
redirect before the runner is relied on for unattended/CI runs.
