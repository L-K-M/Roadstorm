# Owner direction reconciliation review

Reviewer route and model: stealth/glyph-cluster:free

Candidate: revision 6d68bf0 with the route-disposition patch. The recheck covers the revised snapshot after the findings below were addressed.

## Initial review

## Verdict

**Mostly accurate, with one manifest consistency defect.** The patch in `work/agents/release-resume-route-disposition` aligns with the 2026-12-04 owner direction: it authorizes identified model routes as project-accepted with conditions, keeps account/terms/legal facts unverified, preserves unknown-route attribution gaps, and keeps review/notice/audio/visual/release gates intact. I found no evidence it invents additional owner approval or claims legal verification/release clearance.

## Findings

- **Medium – duplicated limitation text in 7 manifest entries.** The codex-coordinator car entries repeat the same route/rights limitation twice, creating inconsistent manifest text and noisy review evidence. Examples: `work/agents/release-resume-route-disposition/assets/manifest.json:904-905` (`car.meridian_visual`), `:1043-1044` (`car.rook_visual`), `:1182-1183`, `:1321-1322`, `:1460-1461`, `:1599-1600`, `:1738-1739`. Each pair duplicates “COMPATIBLE-WITH-CONDITIONS…” with slightly different residue wording.

## Instruction/consistency checks

- **Owner direction represented accurately.** `provenance/OPEN_ITEMS.md:3-21,89-116` records the 2026-12-04 direction, applies it to identified routes, explicitly says no individual route approval is outstanding, and preserves unresolved account/legal/notice/quality-gate evidence.
- **Unknown facts preserved, not invented.** The two unknown-route entries remain `UNKNOWN/BLOCKING` for attribution only: `provenance/routes.json:6,602,641` and `provenance/PROVIDER_TERMS.md:3,206,221`. Open items keep them as attribution gaps, not consent requests (`provenance/OPEN_ITEMS.md:48-49,95`).
- **No added owner-approval gate / no legal overclaim.** `provenance/PROVIDER_TERMS.md:3,5-21` frames status as project use decision, not provider permission, account verification, or legal determination; it requires actual notice/AI-label/review/quality gates and re-check on change.
- **Quality/release gates remain intact.** Manifest scope/limitations keep candidates unapproved for final visual/audio/release inclusion (`assets/manifest.json:6,84-90,220,354,488,2003,2015,2114,2204,...,2947`). `licenses/README.md:18-26,171-181,272-302` preserves third-party notice duties and open release gates.
- **Register/terms/test consistency.** `provenance/routes.json` marks 22 identified routes `COMPATIBLE-WITH-CONDITIONS` and 2 unknown routes `UNKNOWN/BLOCKING`; `provenance/PROVIDER_TERMS.md` table/status text matches; `provenance/tools/test_check_route_register.py:90-106` adds a live-checkout assertion for that disposition while still requiring no `VERIFIED` entries.

## Focused verification (read-only, in `work/agents/release-resume-route-review`)

- `python3 -m unittest provenance.tools.test_check_route_register -v` in `work/agents/release-resume-route-disposition`: **17/17 passed**.
- `python3 -m unittest discover -s work/agents/release-resume-route-review/provenance/tools -p 'test_check_route_register.py' -v`: **18/18 passed** (includes the new disposition test).
- `python3 work/agents/release-resume-route-disposition/provenance/tools/check_route_register.py --root work/agents/release-resume-route-disposition --json`: **ok, 0 findings**; counts `register_rows=24, manifest_assets=24, review_files=232, evidence_files=200, identifiers=82, captures=33`.

## Residual caution (not a patch defect)

- Route acceptance is broad by design; unresolved account/plan/region/accepted-revision facts remain explicitly unverified (`provenance/OPEN_ITEMS.md:97-116`, `provenance/PROVIDER_TERMS.md:3,11-21`). That is consistent with the instruction, but release/legal claims should continue to treat those as evidence limits, not cleared facts.


## Recheck

# Route disposition recheck

Rechecked `work/agents/release-resume-route-review/output.log` against revised snapshot `work/agents/release-resume-route-disposition` (patch `route-disposition.patch`, SHA-256 `921d9231eb2345b0e0efe9d7aefc85e6b26692775d59c751465e77a5ea40b4a6`, 17 files, +395/-245). No Git mutations, no agents/worktrees.

## Verdict

**Pass.** The previously reported medium finding is resolved. I did not find material new issues in the revised snapshot.

## Prior finding: duplicate manifest limitation text

Resolved. The seven codex-coordinator car visual entries now contain one route-disposition limitation each:

- `car.meridian_visual` (`assets/manifest.json:902-906`)
- `car.rook_visual` (`:1039-1043`)
- `car.lagoon_visual` (`:1176-1180`)
- `car.ionline_visual` (`:1313-1317`)
- `car.cinder_visual` (`:1450-1454`)
- `car.kestrel_visual` (`:1587-1591`)
- `car.vantage_visual` (`:1724-1728`)

Each now states: codex-coordinator route COMPATIBLE-WITH-CONDITIONS under 2026-12-04 owner direction; exact model variant/account facts remain unverified; OI-01 retains unverified account/legal evidence; visual review remains pending. No duplicated limitation remains.

## Revised-snapshot inspection

- **Manifest disposition cleanup:** top-level notes reflect the 2026-12-04 identified-route decision without claiming legal verification/final approval; `open_items` contains only `OI-01`. Spot checks found no stale `pending owner disposition`, `Unknown legal origin remains blocking`, or resolved `OI-02`/`OI-03 remain open` text in manifest notes/limitations.
- **Route register/checker:** `check_route_register.py` adds manifest disposition checks for stale open items, stale disposition text, and duplicate route-disposition limitations. It still attributes routes and does not claim terms/legal verification. `routes.json` records `owner_direction_date` and `resolved_route_open_items: [OI-02, OI-03]`.
- **Tests:** `test_check_route_register.py` adds focused fixture regressions for stale open item, stale disposition text, duplicate disposition limitations, and current disposition pass case; live checkout assertions cover zero unregistered routes and owner disposition reflected without claiming verification.
- **Policy boundaries preserved:** identified routes are represented as owner-accepted with conditions; unknown-route attribution gaps remain UNKNOWN/BLOCKING in register/terms/open items; OI-01 account/legal evidence remains unverified; review/notice/audio/visual/release gates remain open.

## Focused checks

Run from repo root, read-only:

- `python3 -m unittest discover -s work/agents/release-resume-route-disposition/provenance/tools -p 'test_check_route_register.py' -v` — **24/24 PASS**.
- `python3 work/agents/release-resume-route-disposition/provenance/tools/check_route_register.py --root work/agents/release-resume-route-disposition --json` — **ok, 0 findings** (`register_rows=24, manifest_assets=24, review_files=232, evidence_files=200, identifiers=82, captures=33, unregistered_routes=0`).
- Manifest spot-check script (duplicate COMPATIBLE-WITH-CONDITIONS limitations, stale disposition patterns, open_items) — **duplicate_assets=[], stale_hits=0, open_items=['OI-01']**.

## Residual caution (non-blocking)

Route acceptance remains broad by recorded owner direction; account/plan/region/accepted-revision facts and legal verification are still unverified. Unknown-route attribution gaps (`unknown-82923d41`, `unknown-j47-glm54`) remain blocking for attribution. These are preserved evidence limits, not new patch defects.

## Committed-source recheck

# Scoped recheck: 3f6235e vs 6d68bf0

Scope: committed source at `3f6235e` (reconciling `6d68bf0` owner-direction record), reviewed as immutable `git show` plus an isolated `git archive 3f6235e` scratch under `work/agents/release-resume-route-review/scratch-3f6235e`. No shared files edited, no Git mutations, no worktrees, no agents.

## What changed (coordinator additions after prior review)

`git diff --stat 6d68bf0..3f6235e` shows 20 files, +682/-244. The coordinator additions named in scope are:

- `provenance/routes.json`: added `command-code-glyph-cluster` and `opencode-iceman` routes (both `COMPATIBLE-WITH-CONDITIONS`, review role), raising register rows from 24 to 26; added `owner_direction_date`/`resolved_route_open_items`/`disposition_basis`; moved 22 identified routes to `COMPATIBLE-WITH-CONDITIONS`, leaving only `unknown-82923d41` and `unknown-j47-glm54` as `UNKNOWN/BLOCKING`.
- 24-route count/wording updates across provenance/docs/manifest: `PROVIDER_TERMS.md` status now says "All 24 identified routes..." and "two entries whose route is unknown..."; `OPEN_ITEMS.md`, `OWNER_AUTHORITY.md`, `STATUS.md`, manifest notes/open items, and provider intake texts aligned.
- Two review records: `review/implementation/owner-direction-glyph-20261204.md` and `review/implementation/owner-direction-second-20261204.md`.
- `docs/STATUS.md` entry "2026-12-04 owner direction reconciliation" linking those two review records.
- Checker/test updates in `provenance/tools/check_route_register.py` and `test_check_route_register.py` for manifest disposition consistency.

## Route attribution

Both new review records self-identify in their headers:

- `owner-direction-glyph-20261204.md:3` — `Reviewer route and model: stealth/glyph-cluster:free`
- `owner-direction-second-20261204.md:3` — `Reviewer route and model: opencode/iceman-free`

These match the new route register entries:

- `command-code-glyph-cluster`: `COMPATIBLE-WITH-CONDITIONS`, roles `["review"]`, service `Command Code hosted preview`, model `stealth/glyph-cluster:free`, term capture `provenance/provider_terms/command-code/INTAKE.md`, `header_patterns: ["stealth/glyph-cluster:free"]`.
- `opencode-iceman`: `COMPATIBLE-WITH-CONDITIONS`, roles `["review"]`, service `OpenCode hosted free model Iceman`, model `opencode/iceman-free`, term capture `provenance/provider_terms/opencode/INTAKE.md`, `header_patterns: ["opencode/iceman-free"]`.

`provenance/routes.json` `review_attributions` does not contain explicit overrides for these two files; attribution is resolved by header pattern matching in `check_route_register.py`. The checker JSON confirms attribution: `owner-direction-glyph-20261204.md -> command-code-glyph-cluster`, `owner-direction-second-20261204.md -> opencode-iceman`.

## 24-route count / disposition

`routes.json` contains 26 total routes: 24 `COMPATIBLE-WITH-CONDITIONS`, 2 `UNKNOWN/BLOCKING` (`unknown-82923d41`, `unknown-j47-glm54`). `resolved_route_open_items` is `["OI-02","OI-03"]`; `owner_direction_date` is `2026-12-04`. This matches the stated "24 identified routes" framing and preserves unknown-route attribution gaps as blocking only for attribution.

The new review records both document initial findings and a recheck pass over the revised route-disposition snapshot; they do not claim legal verification, provider permission, or release clearance. They preserve the residual cautions (unverified account/plan/region/accepted-revision facts, unknown-route attribution gaps, and unchanged quality/release gates).

## User direction representation

The committed owner-direction record is represented consistently in the checked surfaces: identified routes are `COMPATIBLE-WITH-CONDITIONS` as a project use decision under the 2026-12-04 owner direction; OI-02/OI-03 remain recorded as resolved route-open items/conditions where referenced; OI-01 remains open; unknown account/legal facts remain unverified; unknown-route attribution gaps remain `UNKNOWN/BLOCKING`; review/notice/audio/visual/platform/release gates remain required. I did not find text in the scoped files claiming provider permission, verified account facts, or legal determination.

## Tests / checker

Run in isolated scratch (`scratch-3f6235e`, extracted from immutable `3f6235e`):

- `python3 -m unittest discover -s .../provenance/tools -p 'test_check_route_register.py' -v` — **24/24 OK**.
- `python3 .../provenance/tools/check_route_register.py --root ... --json` — **ok, 0 findings**; `counts: {'register_rows': 26, 'manifest_assets': 24, 'review_files': 234, 'evidence_files': 200, 'identifiers': 84, 'captures': 33}`. The review-file count increased by 2 over the pre-addition evidence cited in the new review records (232 -> 234), consistent with the two added review records.

## Verdict

**Pass (scoped).** The two new review routes are registered with truthful status/roles/terms/header patterns, and the two review records are correctly attributed by header pattern. The 24-identified-route / 2-unknown-attribution-gap framing is consistent across `routes.json`, provenance docs, status, manifest, checker, and tests. No scoped finding indicates invented owner approval, invented account facts, or weakened gates.
