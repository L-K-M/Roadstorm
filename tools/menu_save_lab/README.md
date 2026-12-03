# Main-menu profile and J40 runtime lab

Pinned-Godot headless integration proof for menu defaults, settings persistence,
legacy v1 migration, corrupt-profile quarantine and the live J40 session
lifecycle. The runner stages a private project, import cache and
HOME/XDG/TMP directories; real `user://` and J40 test files stay in private
scratch/data directories.

```sh
tools/menu_save_lab/run_validation.sh \
  --project /tmp/roadstorm-j40-runtime-20261203 \
  --godot /opt/homebrew/bin/godot \
  --lock /tmp/roadstorm-j40-runtime-20261203/private/menu.lock \
  --log /tmp/roadstorm-j40-runtime-20261203/private/menu-validation.log
```

Options remain `--project`, `--godot`, `--timeout`, `--lock`, `--log`, `--help`;
`ROADSTORM_PROJECT`, `ROADSTORM_GODOT`, `ROADSTORM_GODOT_LOCK`,
`ROADSTORM_JOB_DIR`, `ROADSTORM_TEST_TIMEOUT` and `KEEP_SCRATCH=1` are supported.
Exit codes are 0 success, 1 failed check/control, 2 setup error. The runner
requires passing runtime and menu summaries plus nonzero deliberate-failure
controls for both.

`profile_runtime_checks.gd` checks fresh defaults, v1 migration, complete newer
temp selection before progression publication, byte-preserved corrupt primary
and backup, interleaved sessions, same-generation changes, stale generations,
live lock contention, real two-process contention, normal process lease release
and death reclamation only after observing the exact owner PID/token and its
exit. It also checks read-only same-generation conflicts, explicit generation
and slot selection through the service and actual menu controls, explicit
corrupt-profile quarantine and legacy atomic write failure injection.

`menu_profile_checks.gd` retains the menu defaults/layout, generation advancement,
invalid-name refusal, injected write failure, backup recovery and two-press
quarantine/new-profile regressions. Startup recovery now promotes a valid
backup under the same lease before an explicit Save, preserving the displaced
primary bytes and using the recovered generation as the optimistic baseline.

Limits: headless layout checks are not physical 150% display verification. The
lab does not establish Windows/Linux rename semantics, power-loss durability,
PID-reuse safety, cross-device behavior, full CI/export, packaged-app behavior,
or reward-transaction correctness. Process death is exercised only with the
observed, test-owned PID; production stale reclamation still requires an
explicit trusted verifier and is fail-closed without one.
