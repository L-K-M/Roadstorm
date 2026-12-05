Coordinator note: this is a scoped recheck of the runner and test files. The subsequent README-only wording correction does not change those files.

# Roadstorm Jolt scenario diagnostic — bounded independent final recheck

Model identity: `baidu/ernie-5.5-flash-preview:free` (provider `openrouter`, reasoning level medium), pi session `01a2443c-b7f4-7682-8483-4cb2667c9913`.

## Hashes (verified)

Source: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/resume-jolt-scenario-final-review-ernie/source` (git archive 4ccfa00 + `tools/jolt_scenario_probe`).

```
ded69d25fb83489e274bd210d166da7c42fdd60102342b95e15c2c50526136aa  tools/jolt_scenario_probe/test_runner.sh
3420eb7306cca70280188112a449d22d67681b328bc810c7dde31117ae015060  tools/jolt_scenario_probe/run_validation.sh
```

Both match the supplied final-runner and gate-test SHA256 values exactly. Re-hashed after the test run: unchanged. No source, Git, HOME, or CODEX_HOME mutation; no `/tmp` use; scratch confined to supplied `TMPDIR`/`XDG_*`.

## Commands and results

1. `shasum -a 256` on the two pinned files (before and after) — match, unchanged.
2. Inspected only `tools/jolt_scenario_probe/{test_runner.sh,run_validation.sh,jolt_scenario_probe.gd,validate_jolt_scenario_probe.gd,README.md}` and `source/.gitignore`.
3. Bounded check for `.env`, `.env.*`, `local.properties`, `commandcode`, `.commandcode` under the source (maxdepth 4) — none present.
4. `sh tools/jolt_scenario_probe/test_runner.sh` (private scratch under supplied `TMPDIR`) — exit 0, all 11 gate cases PASS:
   - expected-negative-success 0; positive-rejected 1; negative-malfunction-rejected 1; negative-wrong-assertions-rejected 1; negative-pass-rc1-rejected 1; version whitespace/multiline/wrong rejected 1; overwrite-rejected 2; unsafe-stage-rejected 2; source-output-rejected 2.
   - Scratch root removed on exit; no `runner-gate-tests.*` leftovers.

## Material findings

- Exclusions are present in both layers. `.gitignore` excludes `/work/`, `.godot/`, `__pycache__/`, `/.env`, `/.env.*` (with `!/.env.example`), `build/`, `dist/`, `captures/tmp/`, `saves/`, `.DS_Store`, `.idea/`, `.vscode/`, `local.properties`, key material (`*.p12/p8/pem/keystore`), and the style-eval policy. The freeze `tar` additionally excludes `.git`, `work`, `.commandcode`, `commandcode`, `tools/ci/out`, and bytecode, and the fake engine asserts the extracted stage contains none of these (root and nested cases). The prior `.env` / local commandcode inclusion is therefore closed for the actual freeze path.
- Path handling is sound: `--project` is physically resolved only after argument parsing; output and stage must canonicalize inside the selected task and outside the source checkout; existing/symlinked output is refused; evidence is created atomically; `TMPDIR`/XDG must be task-private and are re-validated. The `/tmp` stage attempt is rejected with exit 2 before any use.
- Signal handling is bounded: `timeout -k 5`, TERM/KILL to the engine process group when the group id matches, `wait`, stage cleanup on EXIT/HUP/INT/TERM, and exit codes 129/130/143.
- No hard-coded commit/candidate hash claim: the runner records frozen content hashes and states `source_identity=frozen content hashes only`; `jolt_training_host_used=false`.
- Non-material observation: `commandcode`/`.commandcode` and `tools/ci/out` are excluded only by the runner's `tar`, not by `.gitignore`; a future non-tar freeze could regress. Also `--exclude='./.env.*'` would drop a tracked `.env.example` (none present here). Neither affects this diagnostic.

## Verdict

PASS — no changes required.

Not independently verified (outside this bounded recheck): the real 107/0 positive and 107/4 intended-negative runs on matching manifests, the live interruption control, and real Godot/Jolt behavior (the gate run uses fake engines only). Those rest on the coordinator's reported reruns.