# Main-menu profile save lab

Pinned-Godot headless integration proof for J28 profile v2 settings,
persistence and the recoverable corrupt-no-backup flow. The runner stages a
private project, import cache and HOME/XDG/TMP directories; real `user://` saves
stay inside that stage.

```sh
tools/menu_save_lab/run_validation.sh --project work/agents/continuation-20261203/j28/private/stage --lock work/agents/continuation-20261203/j28/private/menu.lock --log work/agents/continuation-20261203/j28/private/menu-validation.log
```

Options remain `--project`, `--godot`, `--timeout`, `--lock`, `--log`, `--help`;
`ROADSTORM_PROJECT`, `ROADSTORM_GODOT`, `ROADSTORM_GODOT_LOCK`,
`ROADSTORM_TEST_TIMEOUT` and `KEEP_SCRATCH=1` are supported. Exit codes are 0
success, 1 failed check/control, 2 setup error. The runner requires a passing
summary and a nonzero deliberate-failure control.

The validator instantiates the actual menu scene, checks defaults/layout,
saves schema v2 through `ProfileStore`, verifies zero initial credits and only
starter cars, reloads settings, retries generation 2, refuses invalid names and
injected atomic write failure, and verifies corrupt-primary backup recovery.
Without a backup, Save first refuses and changes the existing button to
`Create new profile (quarantine old)`. The next explicit press creates a fresh
generation-1 profile, retains exact corrupt bytes in a `.corrupt-*` file and
discloses its path. A subsequent Save is an ordinary generation-2 write, not a
second quarantine.

Limits: headless layout checks are not physical 150% display verification. The
lab does not cover Practice navigation, Quit process exit, concurrent writers,
full CI/export, Windows/Linux rename semantics, power loss, or J40/J45 reward
and locking protocols.
