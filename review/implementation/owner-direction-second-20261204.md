# Owner direction reconciliation review

Reviewer route and model: opencode/iceman-free

Candidate: revision 6d68bf0 with the route-disposition patch. The recheck covers the revised snapshot after the findings below were addressed.

## Initial review

# Release-resume route disposition — independent review

- Reviewed snapshot: `work/agents/release-resume-route-disposition`
- Compared against git revision: `6d68bf0` (`6d68bf0e5c9b537177c6dffa59fd10ab23399707`)
- Scope: changed provenance docs, route register, manifest, and tests in the snapshot; no shared files modified; no Git/worktree/agent actions taken.
- Owner direction treated as stated input: all available models allow generated assets in this project; no individual approvals needed; keep DeepSeek engine sounds, Claude contributions, Z.ai code; extend LongCat/StepFun acceptance across tools. This review checks faithful recording/preservation, not legal sufficiency.

## Checks run

```sh
git diff --no-index <(git show 6d68bf0:<file>) work/agents/release-resume-route-disposition/<file>
python3 work/agents/release-resume-route-disposition/provenance/tools/check_route_register.py --root work/agents/release-resume-route-disposition
python3 work/agents/release-resume-route-disposition/provenance/tools/check_route_register.py --root work/agents/release-resume-route-disposition --json
python3 -m unittest provenance.tools.test_check_route_register  # from repo root, passes: 17 tests
python3 - <<'PY'  # manifest spot checks: structure, release_inclusion, route limitations, path existence
```

Observed check results:
- `check_route_register.py --root ...`: `register_rows: 24, manifest_assets: 24, review_files: 232, evidence_files: 200, identifiers: 82, captures: 33, unregistered routes: 0, register findings: 0`.
- Attributed routes (19): `claude-code-opus 62, claude-code-owner-personal 1, codex-cli-agent 5, codex-coordinator 7, command-code-reflection-beam 8, devin-cli 1, openai-codex-sol 76, opencode-deepseek 2, opencode-seaglass 3, opencode-stepfun 2, opencode-zai-glm 4, pi-longcat 7, pi-mistral 1, pi-stepfun 33, pi-venice-opus 13, pi-zai-glm 19, unknown-82923d41 1, unknown-j47-glm54 1, vibe-mistral 10`.
- Unattributed registered routes (5, no review/manifest evidence in checked sources): `codex-cli-zai-glm, codex-longcat, devin-github-pr, gha-zai-code-review, opencode-particle`.
- `python3 -m unittest provenance.tools.test_check_route_register`: `Ran 17 tests ... OK`.
- All manifest `output_paths`/`files`/`output_files` paths checked exist in the snapshot; no `release_inclusion: true`; no `UNKNOWN/BLOCKING`/`pending owner disposition` strings in manifest limitations.

## Findings

### 1) High — `assets/manifest.json` still marks OI-02/OI-03 as open and overstates legal-origin blocking after the 2026-12-04 disposition

**Why actionable:** The manifest is a provenance/rights record. Its top-level notes and `open_items` still tell readers OI-02/OI-03 remain open and that "Unknown legal origin remains blocking..." as a blanket condition, while the same snapshot resolves OI-02/03 as COMPATIBLE-WITH-CONDITIONS (2026-11-28) and records the 2026-12-04 owner direction as closing route-acceptance gaps for identified routes. This contradicts `provenance/OPEN_ITEMS.md`, `provenance/PROVIDER_TERMS.md`, `provenance/OWNER_AUTHORITY.md`, and `provenance/routes.json`. It can mislead release/readiness review into treating resolved route dispositions as unresolved or into missing the narrower real residue (unverified account/legal facts, actual notice/review/quality gates).

**Evidence:**
- `assets/manifest.json:2970` note: "Candidate entries may retain unknown authoring provider/model facts. Unknown legal origin remains blocking, and OI-01, OI-02 and OI-03 remain open."
- `assets/manifest.json:2975-2978` `open_items`: `["OI-01","OI-02","OI-03"]`.
- `provenance/OPEN_ITEMS.md:14-21,85-87,119-120` resolves OI-02/03 as historical COMPATIBLE-WITH-CONDITIONS and states 2026-12-04 owner direction closes OI-12 and OI-13 route acceptance; unknown account/legal facts remain unverified but not pending owner approval.
- `provenance/PROVIDER_TERMS.md:3,7-21,47-52` states all 22 identified routes COMPATIBLE-WITH-CONDITIONS under 2026-12-04 direction; unknown-* entries are attribution gaps.

**Exact fix:** Update manifest note/open_items to preserve the real conditions without reopening resolved route dispositions. For example, replace note 3 with wording that: authoring/provider/model facts may remain unknown where not recorded; route acceptance for identified routes is covered by the 2026-12-04 owner direction and recorded OI-02/OI-03 conditions; account/legal facts remain unverified; actual notice, AI labeling, review, audio/visual, platform and release gates remain required; no release-rights/legal clearance is claimed. Remove `OI-02`/`OI-03` from `open_items` unless a manifest-specific open residue is separately justified and named.

**Checks:**
```sh
rg -n "OI-01, OI-02 and OI-03 remain open|Unknown legal origin remains blocking|\"OI-02\"|\"OI-03\"" work/agents/release-resume-route-disposition/assets/manifest.json
python3 work/agents/release-resume-route-disposition/provenance/tools/check_route_register.py --root work/agents/release-resume-route-disposition
```

### 2) Medium — Two StepFun-authored manifest entries retain stale OI-02/OI-03 "remain open" limitation text

**Why actionable:** `car.trailbox_visual` and `car.longshot_visual` say "Provider terms and upstream dedication authority remain open under OI-01, OI-02 and OI-03." OI-02 is LongCat, not StepFun; OI-03 is StepFun and resolved COMPATIBLE-WITH-CONDITIONS on 2026-11-28, with the 2026-12-04 owner direction covering identified routes. The stale text misattributes the relevant route issue and contradicts the disposition. It also weakens faithfulness because other StepFun entries were updated.

**Evidence:**
- `assets/manifest.json:628` (`car.trailbox_visual`, `authoring.provider=pi-stepfun`): "Provider terms and upstream dedication authority remain open under OI-01, OI-02 and OI-03."
- `assets/manifest.json:766` (`car.longshot_visual`, `authoring.provider=pi-stepfun`): same text.
- `provenance/OPEN_ITEMS.md:53-87` OI-02/03 resolved COMPATIBLE-WITH-CONDITIONS with conditions; 2026-12-04 direction extends acceptance to identified routes.
- `provenance/routes.json` has `pi-stepfun` as `COMPATIBLE-WITH-CONDITIONS`.

**Exact fix:** Replace both limitations with the same condition-preserving pattern used by other StepFun candidate entries, e.g. "The pi-stepfun route is COMPATIBLE-WITH-CONDITIONS under OI-03 and the 2026-12-04 owner direction; OI-01 retains unverified account/legal evidence, not a pending route approval." Keep visual/release limitations intact.

**Checks:**
```sh
rg -n "remain open under OI-01, OI-02 and OI-03" work/agents/release-resume-route-disposition/assets/manifest.json
python3 - <<'PY'
import json
from pathlib import Path
m=json.loads(Path('work/agents/release-resume-route-disposition/assets/manifest.json').read_text())
for a in m['assets']:
    if a['id'] in {'car.trailbox_visual','car.longshot_visual'}:
        print(a['id'], a['authoring']['provider'])
        print(a['review']['limitations'])
PY
```

### 3) Low — `check_route_register.py` validates route attribution but not manifest disposition consistency

**Why actionable:** The snapshot updated provenance docs/register to the 2026-12-04 owner disposition, but the checker still passes with manifest notes/open_items/limitations that contradict that disposition (Findings 1-2). The checker is described as an attribution/terms-capture cross-check, which is true, but the new owner-direction reconciliation makes stale manifest disposition text an easy regression. This is a coverage gap, not a false failure.

**Evidence:**
- `provenance/tools/check_route_register.py:1-35,206-239,356-415` checks register agreement, manifest authoring route attribution, review/evidence/identifier attribution, and capture hashes; no check for manifest `open_items`, top-level notes, or limitation strings conflicting with resolved route disposition.
- `provenance/tools/test_check_route_register.py:89-101` adds a live-checkout status assertion but no manifest disposition consistency test.
- Findings 1-2 exist while `check_route_register.py --root ...` reports zero findings.

**Exact fix:** Either extend `check_route_register.py` with a narrow "manifest disposition consistency" check (flag OI-02/OI-03 "remain open" / `open_items` entries when routes.json marks them resolved/covered; flag "pending owner disposition" / blanket "unknown legal origin remains blocking" after owner-direction reconciliation marker) or explicitly document the non-goal in the tool docstring and add a separate manifest-provenance test. If adding checks, include fixture tests in `test_check_route_register.py`.

**Checks:**
```sh
python3 work/agents/release-resume-route-disposition/provenance/tools/check_route_register.py --root work/agents/release-resume-route-disposition
python3 -m unittest provenance.tools.test_check_route_register
```

## Non-findings / preserved conditions

- Register consistency is good: `routes.json`, `PROVIDER_TERMS.md`, review attribution, manifest authoring keys, identifiers, and capture hashes pass the existing checker.
- The 2026-12-04 disposition is recorded as owner/project acceptance with conditions, not provider permission, not verified account facts, and not legal clearance. That wording is preserved in the main provenance docs.
- The two `unknown-*` routes remain `UNKNOWN/BLOCKING` attribution gaps; no route was guessed.
- All manifest entries remain `release_inclusion: false`; no visual/audio/quality/release gate is weakened by the disposition text.
- `licenses/README.md` still carries the required AI-generated notice and CC0/Unlicense scope statements; no removal observed in diff.

## Residual risks / unverified

- I did not verify provider terms/legal applicability beyond the captured records and snapshot text; account type/plan/region/accepted revision remain unverified as recorded.
- I did not validate audio/visual assets, export packages, or runtime behavior.
- I did not review files outside the changed provenance/manifest/test surface except where needed for cross-checks.


## Recheck

# Recheck — release-resume-route-disposition

- Reviewed snapshot: `work/agents/release-resume-route-disposition`
- Compared baseline: `6d68bf0` (`6d68bf0e5c9b537177c6dffa59fd10ab23399707`)
- Prior findings source: `work/agents/release-resume-route-second-review/FINDINGS.md`
- No shared files modified; no Git/worktree/agent actions taken; did not read other review.

## Commands run

```sh
python3 work/agents/release-resume-route-disposition/provenance/tools/check_route_register.py --root work/agents/release-resume-route-disposition
python3 -m unittest provenance.tools.test_check_route_register
rg -n "remain open under OI-01, OI-02 and OI-03|OI-01, OI-02 and OI-03 remain open|Unknown legal origin remains blocking|pending owner disposition" work/agents/release-resume-route-disposition/assets/manifest.json work/agents/release-resume-route-disposition/provenance -S
python3 - <<'PY'  # manifest open_items/notes/limitations spot check for OI-02/OI-03 stale text, duplicate disposition limitations, path existence, release_inclusion
...
PY
git diff --name-status 6d68bf0 -- work/agents/release-resume-route-disposition  # via diff against git show per file; snapshot is not a git worktree
```

## Prior findings

1. **High — stale manifest OI-02/OI-03 open/blocking text: FIXED.** `assets/manifest.json` now has `open_items: ["OI-01"]`; note 3 now records identified routes as `COMPATIBLE-WITH-CONDITIONS` under the 2026-12-04 owner direction including recorded OI-02/OI-03 conditions, unverified account/legal facts, and required notice/AI-labeling/review/audio-visual/platform/release gates. No `OI-02/OI-03 remain open`, no blanket `Unknown legal origin remains blocking`, and no top-level `OI-02/OI-03` open items remain.
2. **Medium — two StepFun car entries stale OI-02/OI-03 limitation: FIXED.** `car.trailbox_visual` and `car.longshot_visual` limitations now use the StepFun condition-preserving wording: `pi-stepfun` route COMPATIBLE-WITH-CONDITIONS under OI-03 and 2026-12-04 owner direction; OI-01 retains unverified account/legal evidence, not pending route approval. No `remain open under OI-01, OI-02 and OI-03` strings remain in manifest.
3. **Low — checker/test coverage gap for manifest disposition consistency: FIXED.** `provenance/tools/check_route_register.py` adds `check_manifest_disposition(...)` and calls it from `check_manifest`; it flags resolved open items, stale OI-02/OI-03 remain-open/pending-owner-disposition/blanket unknown-legal-origin-blocking text, and duplicate route-disposition limitations. `provenance/routes.json` adds `owner_direction_date` and `resolved_route_open_items: ["OI-02","OI-03"]`. `provenance/tools/test_check_route_register.py` adds coverage for these cases and a current-disposition-pass case; full suite passes.

## New important issues

- None found in the changed provenance/manifest/test surface.

## Residual risks / unverified

- Provider/account/legal applicability remains unverified as recorded; this recheck only verifies disposition text/consistency and existing checker/test behavior.
- `check_route_register.py` only flags the specific stale disposition patterns it encodes; novel contradictory wording could still slip through, but the previously reported gap is covered.
- Audio/visual assets, package/runtime behavior, and non-provenance surfaces were not validated.

## Final verdict

**Pass.** The three previously reported findings are fixed in the revised snapshot; route-register checks and the expanded unit suite pass; no new important provenance/manifest/test issues identified.

## Committed-source recheck

# Final recheck — 3f6235e vs 6d68bf0

- Scope: committed Roadstorm source `3f6235ecabd296b11791b5092736ae6477cc80cd` vs `6d68bf0e5c9b537177c6dffa59fd10ab23399707`; additions since prior recheck: two new truthful reviewer route entries, 24-route count updates, two review records, STATUS entry.
- Method: immutable git archives exported under `work/agents/release-resume-route-second-review/final-recheck/src-6d68bf0` and `.../src-3f6235e`; checks run read-only against those archives. No shared files edited; no Git mutation; no worktrees; no agents.

## Commands

```sh
git -C /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm rev-parse 6d68bf0 3f6235e
git -C /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm diff --name-status 6d68bf0..3f6235e
git -C /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm archive 6d68bf0 | tar -x -C .../final-recheck/src-6d68bf0
git -C /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm archive 3f6235e | tar -x -C .../final-recheck/src-3f6235e
(cd .../src-3f6235e && python3 provenance/tools/check_route_register.py --root .)
(cd .../src-3f6235e && python3 -m unittest provenance.tools.test_check_route_register)
(cd .../src-3f6235e && python3 provenance/tools/check_route_register.py --root . --json > .../check-3f6235e.json)
rg -n "24 identified routes|22 identified routes|command-code-glyph-cluster|opencode-iceman" .../src-3f6235e/provenance/{README,OPEN_ITEMS,OWNER_AUTHORITY,PROVIDER_TERMS}.md .../src-3f6235e/docs/STATUS.md .../src-3f6235e/provenance/routes.json
```

## Results

- `check_route_register.py --root .` (3f6235e archive): `register_rows: 26`, `review_files: 234`, `manifest_assets: 24`, `identifiers: 84`, `captures: 33`, `unregistered routes: 0`, `register findings: 0`.
- Attributions include `command-code-glyph-cluster: 1` and `opencode-iceman: 1`; review records map to `review/implementation/owner-direction-glyph-20261204.md -> command-code-glyph-cluster`, `review/implementation/owner-direction-second-20261204.md -> opencode-iceman`.
- `python3 -m unittest provenance.tools.test_check_route_register` (3f6235e archive): `Ran 24 tests ... OK`.

## Verification

- Two new route entries are present and truthful in shape: `command-code-glyph-cluster` (`stealth/glyph-cluster:free`, Command Code hosted preview, review role, terms `provenance/provider_terms/command-code/INTAKE.md`, `COMPATIBLE-WITH-CONDITIONS`) and `opencode-iceman` (`opencode/iceman-free`, OpenCode hosted free model, review role, terms `provenance/provider_terms/opencode/INTAKE.md`, `COMPATIBLE-WITH-CONDITIONS`) in `provenance/routes.json` and `provenance/PROVIDER_TERMS.md`.
- Route totals/counts are updated consistently in `routes.json` (26 rows), `PROVIDER_TERMS.md`, `OPEN_ITEMS.md`, `OWNER_AUTHORITY.md`, `docs/STATUS.md`, and checker output.
- The two added review records self-identify their routes/models and are attributed by the checker without register findings.
- Owner-direction boundaries remain preserved: identified routes are `COMPATIBLE-WITH-CONDITIONS` by project decision, no `VERIFIED` entries, `unknown-82923d41`/`unknown-j47-glm54` remain `UNKNOWN/BLOCKING`, account/legal facts remain unverified, review/notice/audio/visual/release gates remain open.

## Finding

- **Low — stale 22-route count in `provenance/README.md`.** `provenance/README.md:35` still says `OWNER-ACCEPTED WITH CONDITIONS — 22 identified routes ...`; all other reconciled provenance docs and register/checker report 24 identified routes / 26 rows. This is a documentation inconsistency introduced by the 24-route update pass, not a register/checker failure. Fix: change `22 identified routes` to `24 identified routes` on that line.

## Verdict

**Pass with one low documentation inconsistency.** Route attribution, register/checker integrity, added review records, and owner-direction/quality-gate boundaries are correct; update `provenance/README.md:35` to the 24-route count.
