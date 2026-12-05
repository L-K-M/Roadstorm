Coordinator attribution: actual route was Mistral Vibe `zai-glm-5-3-flash`. This is a scoped recheck of the runner and test files. The subsequent README-only wording correction does not change those files.

# Roadstorm scenario diagnostic source freezing — independent final recheck

Reviewer model identity: Mistral Vibe CLI coding agent (Mistral AI). Exact
model version string is not exposed inside this harness; identity recorded as
the running agent only.

## Scope and bounds

Isolated source:
`/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/resume-jolt-scenario-final-review-glm/source`
(git archive 4ccfa00 plus `tools/jolt_scenario_probe`). Scratch ran only under
the supplied `TMPDIR`/XDG directories, all of which resolve inside this agent
directory. No source, Git, HOME, CODEX_HOME, or `/tmp` use outside the runner's
own refusal test; no other agents started.

## Hash verification (pre- and post-run)

| File | Expected SHA256 | Observed | Result |
| --- | --- | --- | --- |
| `tools/jolt_scenario_probe/run_validation.sh` (final runner) | `3420eb7306cca70280188112a449d22d67681b328bc810c7dde31117ae015060` | identical | MATCH |
| `tools/jolt_scenario_probe/test_runner.sh` (gate test) | `ded69d25fb83489e274bd210d166da7c42fdd60102342b95e15c2c50526136aa` | identical | MATCH |

Both digests re-hashed after the gate run: unchanged.

## Commands and results

`sh source/tools/jolt_scenario_probe/test_runner.sh` (scratch under
`$TMPDIR/..` inside this agent dir; `timeout` resolved to
`/Volumes/lexar-2tb-2026/Paseo/runtime/bin/timeout`; python3 from
`/opt/homebrew/bin`):

```
PASS expected-negative-success: exit 0
PASS positive-rejected: exit 1
PASS negative-malfunction-rejected: exit 1
PASS negative-wrong-assertions-rejected: exit 1
PASS negative-pass-rc1-rejected: exit 1
PASS version-whitespace-rejected: exit 1
PASS version-multiline-rejected: exit 1
PASS version-wrong-rejected: exit 1
PASS overwrite-rejected: exit 2
PASS unsafe-stage-rejected: exit 2
PASS source-output-rejected: exit 2
PASS all runner gate tests (fake engines only)
```

Exit 0. Scratch cleaned by the runner's trap; no `runner-gate-tests.*`
directories remain.

## Inspection findings

- `run_validation.sh` tar freeze excludes `.git`, `.godot`, `work`,
  `.commandcode`, `commandcode`, `tools/ci/out`, build/dist/saves/captures/tmp,
  `.env`, `.env.*`, `local.properties`, `__pycache__`/`*.py[co]`/`*.pyd`,
  `.DS_Store`, `.idea`, `.vscode`, `*.p12`/`*.p8`/`*.pem`/`*.keystore`, and the
  known `roadstormer_policy.gd`. The prior leak paths (`/.env`, `/.env.*`,
  local commandcode files) are covered.
- Gate test verifies exclusion end-to-end: `fake-godot --headless` checks the
  staged copy extracted from the archive, so excluded data is confirmed absent
  from the actual freeze, not just from the tar invocation.
- Path handling: `safe_private_path` canonicalizes via `pathlib.resolve()`,
  requires output and stage roots inside the selected task directory and
  outside the source checkout; overwrite refused for existing paths and
  symlinks (`-e` or `-L`); required `TMPDIR`/XDG variables validated and
  re-exported; `umask 077`.
- Signal handling: HUP/INT/TERM traps signal the active child's process group
  (TERM then KILL when the pgid matches), clean the stage on EXIT, and exit
  with mapped codes 129/130/143. `set -u` throughout.
- Version pin: exact byte comparison of engine output against a fixture,
  catching whitespace/multiline/wrong-version spoofing (gate cases pass).

## Material findings

None blocking. Two informational notes:

1. `.gitignore` does not list `.commandcode/` or `commandcode/`; their absence
   from the freeze is enforced by the runner's tar excludes only. That meets
   the stated fix, but a bare `git add .` outside this runner could still
   stage local commandcode dirs if a user creates them.
2. `timeout -k` (GNU coreutils) is required by both the runner and gate test;
   present on this host, a portability caveat on machines without coreutils.

## Verdict

PASS. Hashes match, all 11 gate tests pass with fake engines only, the
exclusion, path, and signal handling behave as described, and no source,
Git, HOME, CODEX_HOME, `/tmp`, or out-of-bounds state was touched. The two
informational notes above do not affect the checked properties.
