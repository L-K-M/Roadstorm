Coordinator-recorded invocation: OpenCode `zai-coding-plan/glm-5.3-flash`.

# Independent scoped review: Roadstorm corrected cosmetic-envelope candidate

Reviewer: opencode CLI, model `zai-coding-plan/glm-5.3-flash` (this session's model). Read-only outside
`work/agents/resume-envelope-final-review-glm/`; no Git mutations, no agents, no HOME/CODEX_HOME overrides.

## Artifact identity (verified)

- Candidate patch: `work/agents/resume-envelope-bound-fix/cosmetic-envelope-combined.patch`
- SHA-256 (my run of `shasum -a 256`): `b3fa2422bcc4d71891d58231a3b0c872bb29c6c3ed1e77b770ee0cdb245a724f` — matches the assignment.
- Base: `516ff655f563b1bc3996f08467b58bf32f838d70` (`516ff65`), which is still the shared checkout HEAD; working tree unmodified by me.
- Frozen original candidate patch SHA `6ae970ebee5596dae009fe13e42947340738c9f43c7cb2a045eb02ace314178f` (from candidate `REPORT.md`/`SHA256SUMS`; the value is a 64-hex blob hash, not a Git commit; it is not a rev in this repo).
- Candidate `SHA256SUMS`: `shasum -a 256 -c` reports all entries OK, 0 failures.
- Candidate root untouched by me (read-only access to `source/`, `baseline/`, `verify/`, `evidence/`).

## Scope of changes (verified against base and frozen original)

The combined patch touches the same 7 files as the frozen original candidate. I reconstructed the
original-vs-combined patch delta: it is confined to exactly three files.

1. `src/presentation/cosmetic_damage_state.gd` (only production file):
   - `distance_to_point()` now returns `INF` unless the point and both bounds are finite and
     each min component <= its max component (fail closed for NaN/±INF/inverted bounds).
   - `_select_part()` becomes a two-tier scan: first eligible region with exact containment
     (`contains_point(point)`, i.e. `distance == 0.0`), then first eligible region within the
     5 cm envelope; otherwise `-1` -> `NO_PART_AT_CONTACT`. Eligibility (`allows_region`)
     gates both tiers; configured order is preserved within each tier.
   - Doc comments updated to state the two-tier rule and the provisional status of 5 cm.
2. `tools/cosmetic_envelope_lab/run_validation.sh`: adds `default_exact_before_envelope` and
   `malformed_bounds_fail_closed` to the required case set (209 -> 211 lines).
3. `tools/cosmetic_envelope_lab/validate_cosmetic_envelope_checks.gd`: adds the two matching
   test cases (393 -> 482 lines). The default case uses `default_regions(true)` with the
   coordinator's exact example `Vector3(0, 0.31, 1.5)` REAR event: asserts wing is envelope-only,
   rear is exact, and the reducer detaches rear while the wing stays intact; plus exact/exact and
   tolerance/tolerance overlap controls in both orders. The malformed-bounds case covers NaN/±INF
   bounds, per-axis inverted bounds, NaN/±INF points, a valid degenerate-box control, and asserts
   `PartRegion.validate()` reasons are unchanged.

Byte-identical to the frozen original candidate (verified with `cmp`): the e2e validator
(`validate_cosmetic_envelope_e2e.gd`, SHA `976bd34d…`), both race-integration lab files, the
impact-feed validator, and `src/simulation/impact_event.gd` (== base). No unrelated files changed.

## Checklist findings

### 1. Malformed bounds fail closed — PASS
- Code: `distance_to_point()` refuses nonfinite point/min/max and inverted bounds with `INF`;
  `contains_point()` maps that to `false` in both the exact tier (`distance == 0.0`) and the
  envelope tier (`INF <= 0.05 + eps` is false). Standalone helper now fails closed independently
  of `configure_car()` validation (the seaglass round-1 hardening gap).
- Test: my own run exercised `malformed_bounds_fail_closed` (7 malformed-bound controls,
  3 invalid points, degenerate control); all pass. Failure-before artifact `run.PXo75y`
  (168 checks, 9 failures, all direct helper assertions) retained in the candidate tree and
  consistent with the report; I did not reproduce it myself.

### 2. Exact eligible match beats envelope-only; configured priority within each tier — PASS
- Code: loop 1 exact, loop 2 envelope, both `allows_region`-gated, array order within tier.
- The exact tier is semantically equivalent to the baseline component comparison for valid
  boxes: `clampf` is exact in range, `stable_norm` returns exactly `0.0` for zero input
  (`impact_event.gd:399-406`), so `distance == 0.0` iff the point is inside the inclusive box.
  Existing exact-match behavior is preserved; envelope matching is added only for
  otherwise-unmatched contacts. For malformed regions the old standalone helper was fail-open;
  refusing those is the intended fix, not a behavior regression on any production path
  (`configure_car()` validated regions are finite).
- Test: my own run exercised `default_exact_before_envelope` (default wing-first order, rear
  point selects rear; both exact/exact and tolerance/tolerance order controls) — passes.
  Failure-before artifact `run.tGKIlY` (185 checks, exactly the two expected default-case
  failures) retained and consistent; not reproduced by me.

### 3. No unrelated changes — PASS
- Only production change is the reducer; all other patched files are test harnesses/labs.
- Original-vs-combined delta (121 added / 17 removed lines) fully accounted for by the two
  fixes and their tests (verified by diffing the two patch files).

### 4. Same semantics for existing exact matches — PASS
- Verified analytically (checklist 2) and by regression: my focused run's 185 contract checks
  include the retained exact-inside, boundary (inclusive 0.05, just-outside 0.050001),
  eligibility/no-fallback, overlap/tie, three-starter-asset, nonfinite-atomic, and
  cooldown/effects cases — all pass; real-Jolt `exact_front` still detaches only the front
  bumper with one fragment.

### 5. Real-Jolt, no fake event — PASS (independently run)
- The runner's static scan reports `COSMETIC_ENVELOPE_SYNTHETIC_EVENT_API_MATCHES 0` in my run
  (no `ImpactEvent.Builder`, `Impact.Builder`, `Support.make_event`, `ledger.publish`, or
  `last_impact_report=` assignment in the e2e script).
- My e2e run shows a real committed event `jolt.contact.1:sparrow.human`, tick identity
  102/102/103, witness collider == wall instance id, local point
  `(-0.2, 0.174876, -1.900357)`, front distance `0.04262356`.

### 6. Traces and evidence binding — PASS (independently run)
- Focused lab: enabled/disabled traces identical for all three modes in my run; trace SHA
  `1484564cdd289f66af815b76ac5f7cbc08d374c6598567f95943406b3571d741` equals the report value.
- Race integration: enabled 150 / disabled 18 checks, traces identical, SHA `fd9a91bf…` equals
  the report; deliberate failure control exits 1 as designed.
- Impact feed: 115/445/410 checks pass, race trace identical enabled/disabled
  (`9d88eded…`, equals the report), both failure controls exit 1.
- Binding: I rebuilt the tree myself from `git archive 516ff65` + the combined patch
  (`patch --dry-run` then apply, `chmod +x` runner) and `diff -qr` against the candidate
  `source/` is byte-identical (excluding `work/`, `.godot`, `__pycache__`). Timestamps of the
  candidate's counted evidence runs (20:09:00–20:12:06) all postdate the final production-file
  change (20:08:47); earlier interrupted runs are retained separately, matching the report.

## Tests I ran myself (private copy `scratch/verify/`, guarded timeouts, no HOME overrides)

Environment: pinned Godot `4.7.2.stable.official.ed1daf0bf` (`/opt/homebrew/bin/godot`), my own
staged copies, private `TMPDIR`/`XDG_*` created by the runners inside my folder.

| Command (from `scratch/verify`) | Result |
| --- | --- |
| `GODOT_BIN=/opt/homebrew/bin/godot timeout -k 10 900 tools/cosmetic_envelope_lab/run_validation.sh` | rc=0; checks 185/0, e2e 117/0, 3 modes, `COSMETIC_ENVELOPE_TRACE_IDENTICAL 1484564c…`, synthetic-event scan 0, stage cleanup pass, main cache unchanged (run `run.Tbj9iQ`) |
| `… timeout -k 10 1500 tools/cosmetic_race_integration_lab/run_validation.sh` | rc=0; 150/18 checks, trace `fd9a91bf…` identical, failure control rc=1 (run `run.eCvPfk`) |
| `… timeout -k 10 900 tools/cosmetic_damage_visual_lab/run_validation.sh` | rc=0; acceptance pass (run `run.NOs4aY`) |
| `ROADSTORM_SOURCE=$PWD IMPACT_FEED_PRIVATE_DIR=$PWD/../impact-feed-private GODOT_BIN=… timeout -k 10 2400 tools/impact_feed_lab/run_impact_feed_lab.sh` | rc=0; 115/445/410 checks, race trace `9d88eded…` identical enabled/disabled, impact and motion failure controls rc=1 (run `roadstorm-impact-feed.vspTu0`) |

Engine-log scans across all my run logs: no ERROR / SCRIPT ERROR / FATAL / parse / leak lines.

## Evidence attested but not re-executed by me

- Canonical CI (`scripts/build.sh --strict-warnings`): candidate evidence report
  `evidence/ci-out/reports/all-20261204T191213Z-1PezcF.txt` shows import/tooling-selftest
  (278/278)/contracts/validate/test (6/6, strict warnings)/all = pass, against this candidate
  tree. I verified the artifacts exist and are internally consistent; I did not re-run full CI.
- Failure-before runs (`run.PXo75y`, `run.tGKIlY`): artifacts present, counts and failing
  assertion names match the report; not reproduced by me.
- `--baseline` runner mode: not exercised by me (it requires staging pristine production code
  with the new harness; inherited harness contract, unchanged from the reviewed original).

## Ranked findings

No important findings. Verdict-relevant observations, ranked:

1. **Minor — unresolved calibration and coverage gaps are disclosed but remain open.**
   The 5 cm envelope is still a single-sample provisional calibration (one recorded real
   Sparrow/Jolt gap of ~42.6 mm), with no multi-car/per-part distribution, and no schema
   enforcement of a >=5 cm inter-box separation invariant; two boxes that are both
   envelope-only within 5 cm of a point still resolve by array order (unreachable with current
   manifests, minimum known gap 0.255 m, and the new exact tier narrows the old wing-capture
   exposure). Side mapping still has no clean RaceWorld side fixture (synthetic LEFT/RIGHT
   controls plus the real-Jolt `side_right` refusal remain the evidence). No four-view,
   performance, gameplay, export, or release validation exists. These are correctly disclosed
   in `REPORT.md` (lines 5, 10, 234-238) and the code header; they must be resolved in later
   milestones before any release claim. Not blockers for this scoped fix.
2. **Minor — exact tier expressed via `distance == 0.0`.** Equivalent to the baseline
   component comparison for valid boxes and strictly safer for malformed ones (fail closed);
   noted because it relies on `stable_norm` returning exactly 0.0 for zero input, which I
   verified in `impact_event.gd:399-406` and through the retained exact-inside regressions.
3. **Minor — `default_exact_before_envelope` reports no measurements.** The case carries its
   evidence in pass/fail assertions only (empty `measurements` dict). Cosmetic observability gap.
4. **Minor — CI report `source-sha` line.** `all-…1PezcF.txt` prints `source-sha 516ff65…`
   while the tested tree is base+patch (the snapshot has no `.git`). Provenance is established
   by the patch SHA plus my byte-identical rebuild, not by that line; do not cite it alone.

## Limitations of this review

- I ran the four focused/compatibility labs on my own private rebuild but did not re-run the
  canonical CI, the baseline e2e control, or the failure-before reproductions; those rest on
  retained artifacts verified for consistency only.
- I did not audit every line of the unchanged lab files against the base; their equality with
  the already-reviewed frozen original was verified by hash/comparison instead.
- No performance measurement was attempted; "performance gaps unresolved" means no measurement
  exists, not that a degradation was found.

## Verdict

**Pass, as a scoped provisional cosmetic candidate.**
The two directed fixes are correctly implemented and independently verified by my own runs:
malformed bounds fail closed, and an eligible exact containment always wins over envelope-only
matches with configured order preserved within each tier, preserving semantics for existing
exact matches. Changes are confined to the intended files, the real-Jolt fixture is genuine,
traces and evidence binding check out, and all focused/compatibility suites pass in my private
copy. The 5 cm calibration, side fixture, four-view, and performance gaps remain unresolved and
disclosed; they gate any release-readiness claim, not this candidate.
