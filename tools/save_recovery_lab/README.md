# Save recovery lab

Pinned headless Godot checks for `SnapshotRecovery` and `ProfileLock`. All
recovery, publication, evidence and lock tests use real files in a private job
directory. The project import/cache and HOME/XDG directories are private too.

```sh
tools/save_recovery_lab/run_validation.sh \
  --project /path/to/Roadstorm \
  --godot /path/to/pinned/Godot \
  --job-dir /private/job/dir
```

Optional `--timeout SECONDS`, `--log FILE` and `KEEP_SCRATCH=1` are supported.
Exit 0 requires the pinned engine, a clean import, all `SAVE_RECOVERY_CASE`
checks, a passing `SAVE_RECOVERY_SUMMARY`, and deliberate failure probe exit 3.
The runner never uses the shared project `.godot` cache.

Production entry points:

```gdscript
var lock_result := ProfileLock.acquire(primary_path, profile_id, session_id)
if lock_result.code != ProfileLock.OK:
    # Read-only/unavailable. No verifier means existing locks are retained.
    return
var recovery := SnapshotRecovery.new()
var result := recovery.recover(primary_path, profile_id, lock_result.lease)
# Keep this same lease through any promotion and later ProfileStore mutation/save.
# result.writable == false means writes stay off: conflicts need an explicit
# resolve_conflict(); slot_unreadable needs the named file to read normally.
lock_result.lease.release()
```

See `docs/evidence/wave4-j40-recovery-20261203.md` for the full contract, exact
observed results and native atomicity limitations.
