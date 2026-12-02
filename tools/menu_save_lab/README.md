# Main-menu profile save lab

Pinned-Godot headless integration proof for the bounded M5.3 menu settings
round trip. It stages a private project, import cache and `HOME`/XDG/TMP
directory under `work/agents/510f6518-97d8-4636-9fbf-5c3da47d7b1d/`. Real
`user://roadstorm-profile.json` and `.bak` writes stay inside that stage. The
live checkout and its `.godot/` cache are not used.

```sh
tools/menu_save_lab/run_validation.sh \
  --log work/agents/510f6518-97d8-4636-9fbf-5c3da47d7b1d/validator.log
```

Options: `--project DIR`, `--godot BIN`, `--timeout SECONDS` (1..120),
`--lock FILE`, `--log FILE`, `--help`. `ROADSTORM_PROJECT`,
`ROADSTORM_GODOT`, `ROADSTORM_GODOT_LOCK`, `ROADSTORM_TEST_TIMEOUT` and
`KEEP_SCRATCH=1` are supported. The default engine is the pinned coordinator
toolchain binary; the shared Godot lock defaults to the coordinator lock when
available. Exit codes: 0 success, 1 failed check/control, 2 setup error.

The validator instantiates the actual menu scene, checks defaults and layout,
saves changed settings through `ProfileStore`, tears down and reinstantiates the
scene, retries generation 2, refuses an invalid name and an injected atomic
write failure, then checks corrupt-primary recovery/refusal. A valid backup is
loaded with a disclosed warning; pressing Save is the explicit recovery
acceptance and replaces the corrupt primary with the next generation. Without
a backup, defaults remain and Save refuses without overwriting the bad file.
The runner also executes a deliberate-failure control and requires a nonzero
exit plus a false summary.

Limits: headless geometry checks do not replace visual inspection on a physical
150% display. The lab does not exercise Practice scene navigation, Quit process
exit, concurrent writers, full CI/export, platform rename semantics, power loss,
M5.3 join/select/race/results/rematch, or M6.4 acknowledgements.
