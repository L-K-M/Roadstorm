# Independent CI review

Reviewed `work/agents/ci-registry/fix.diff` and the pinned tree under `work/agents/ci-integrate/source/`.
Read-only only: no Godot, `ci.sh`, builds, exports, network, agents, or `HOME` changes. No file except this report was modified.
`bash -n` and `actionlint .github/workflows/ci.yml` passed. ShellCheck reported existing/info noise and two dynamic-export warnings in the new helper; no substantive new ShellCheck defect was confirmed. Python registry parsing found 214 unique entries, no missing scripts, and no invalid Python regexes: fast 109, extended 81, quarantine 11, desktop 13.

## Important findings

### I1. Local macOS lab runs can delete or overwrite the developer's real profile

- `tools/ci/ci.sh:1835-1841` states that macOS ignores the private XDG tree and labs share the project's real `user://` directory; `HOME` is unchanged.
- The fast registry invokes `menu_save_profile` and `race_entry` (`tools/ci/labs.list:99,140`). `tools/menu_save_lab/menu_profile_checks.gd:45-48` deletes `user://roadstorm-profile.json` and its backup, then removes them again at `:144-145`.
- `tools/race_entry_lab/race_entry_lab.gd:113-131` overwrites those same paths with an "Entry Sentinel" profile and leaves it behind.
- `tools/ci/README.md:347-354` discloses shared macOS user data, but only warns that stale fixtures can fail a lab. It does not warn that a normal `ci.sh labs --tier fast` can destroy the user's saved game.
- This is a data-loss regression from the old wrappers' private `HOME`. Use a private macOS `HOME`/user-data root, or refuse profile-touching labs without an isolation hook. The stale-profile timeout in `work/agents/ci-registry/logs/ci-labs-fast-d85e97e-interrupted.log:270` corroborates the shared-state hazard.

### I2. A registered timeout or signal status can be judged PASS

- Registry validation accepts every `expected_exit` from 0 through 255 (`tools/ci/ci.sh:1748-1750`).
- The judge rejects 124 and statuses above 128 only when the actual status differs from the expected status (`tools/ci/ci.sh:1981-1989`). If a custom registry says `expected_exit=143`, a watchdog-killed lab passes when it printed its marker before hanging. The same applies to 137/129 and a lab-produced 124.
- This is realistic for summary-then-hang behavior: `work/agents/ci-registry/logs/survey/controller_input_lab__validate_controller_input.log:4` prints a passing summary before the recorded timeout.
- The current `labs.list` is not affected: its only nonzero expectation is 1 (`tools/ci/labs.list:163`). The runner proof also misses this case (`tools/ci/ci.sh:2019-2067`).
- Reject expected statuses 124 and 128+, or always fail actual timeout/signal statuses regardless of the registry, and add a proof case for it.

### I3. The added contract suite writes bytecode into the checkout

- The workflow says the suites "never write into the checkout" (`.github/workflows/ci.yml:647-648`) and adds `tools/release_package/run_tests.sh` to the exact-checkout loop (`:664-671`).
- That script invokes `python3 -I` without `-B` (`tools/release_package/run_tests.sh:28,36,47,52`). `-I` ignores `PYTHONDONTWRITEBYTECODE`; this host reports `sys.flags.dont_write_bytecode == 0` under `python3 -I`.
- `tools/release_package/test_assemble.py:43-51` imports local `assemble.py` and `icon.py`, which creates `tools/release_package/__pycache__/`. `tools/ci/README.md:536-538` admits this, contradicting the workflow comment and the stated no-write isolation rule.
- GitHub's checkout is ephemeral and `__pycache__/` is ignored, so tested sources are not changed, but the isolation claim is false. Use `python3 -I -B`, set `sys.dont_write_bytecode` before local imports, or run the suite from a scratch copy.

## Minor findings

### M1. Empty `--list` selections succeed despite the documented failure contract

`tools/ci/ci.sh:1654-1657` returns success before the empty-selection check at `:1659`. Thus `labs --tier fast --filter no-such-lab --list` exits 0, while `tools/ci/README.md:356-359` says an empty selection fails. Run mode is fail-closed; only listing is affected.

### M2. The runner proof does not exercise all judgment gates

`tools/ci/ci.sh:2030-2066` proves the missing-marker and exit-status paths, including positive controls, but not engine errors, Jolt warnings, strict warnings, timeouts, or expected signal statuses. The worker logs show the proof can fail when misjudged, but a labs-specific gate regression could go unnoticed.

### M3. The final 81-lab extended tier was not run as one tier

`work/agents/ci-registry/logs/9c85066/ci-labs-extended.log:2,362,444` records 80 selected, 79 passed, and `time_attack_race` failed. Isolated reruns pass `time_attack_race` (`work/agents/ci-registry/logs/ci-labs-probe-time_attack_race.log:15,25-28`) and `career_race` (`work/agents/ci-registry/logs/ci-labs-probe-career_race.log:15,28-31`); `career_race` is now extended (`tools/ci/labs.list:221`). The split is supported per lab, but the final combined tier and the claimed hosted slowdown lack a supplied clean run.

### M4. Concurrent labs invocations share mutable selection and output paths

`tools/ci/ci.sh:1725-1728` uses fixed `labs-selected.txt`/`labs-seen.txt` files, and `:1892-1897` uses one output directory per ID. Two local invocations sharing `CI_OUT` can truncate each other's selection or delete each other's lab output. Use a private per-run directory or `mktemp` files.

### M5. Comments and help text drift from behavior

- `.github/workflows/ci.yml:328` says "No job-level condition", but `:341` adds one.
- `tools/ci/ci.sh:106-108` says every lab must leave no engine errors, while `:1991` intentionally skips that gate for nonzero expected exits. The README's lab section states the exception correctly.

## Evidence assessment

- Registry validation otherwise covers duplicate IDs, unknown tiers, bad timeouts, bad exit types, missing/non-project scripts, invalid environment names, uncompilable markers, and literal ID-substring filters. Empty run selections fail.
- Fast classification is well supported: 109/109 passed in 209 seconds, 220 seconds wall time (`work/agents/ci-registry/logs/9c85066/ci-labs-fast.log:483,594-596`).
- Quarantine is defensible: all 11 current entries have recorded failures. The two former entries that passed isolated probes, `race_start` and `career_race`, were removed from quarantine.
- No current registry entry was observed to pass a recorded failing run. Three markers do match failing logs: `controller_input` (`tools/ci/labs.list:279`, timeout), `play_check` (`:282`, exit 2), and `race_world_audio` (`:358`, exit 0 with an engine error at `work/agents/ci-registry/ci-out/logs/labs-quarantine/labs-13-lab-race_world_audio.log:4`). The exit/error gates correctly reject them.
- Workflow structure is valid: push/PR/dispatch retain the prior jobs, scheduled runs skip them, `native-headless` skips through its skipped dependency, and only the quarantine matrix leg is non-blocking. Extended remains blocking.
- Fast fits the 60-minute job budget on recorded local timing. Extended's recorded 3694 seconds plus the 173-second `career_race` probe is about 64.5 minutes locally; even the claimed 2.6x hosted slowdown is about 168 minutes, below 300. The 1.8x-2.6x claim in `tools/ci/labs.list:27` and `.github/workflows/ci.yml:702-703` is not corroborated by the supplied logs.

Verdict: CHANGES REQUESTED. Three important findings remain: macOS profile safety, expected timeout/signal statuses, and checkout-writing isolation. No current-registry false PASS or workflow skip was found.
