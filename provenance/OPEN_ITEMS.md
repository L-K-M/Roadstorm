# Open and unverified items

## Owner direction on model output, 2026-12-04

The owner states that all models available to the project allow generated
assets to be used in this project and directs that individual model routes
need not be submitted for separate approval. The owner also directed that
the existing engine sounds, Claude contributions and Z.ai code be kept,
and extended the earlier LongCat and StepFun acceptance to other tools.
This supersedes the requests for individual route-acceptance decisions below.
Retain actual route attribution and captured terms as provenance evidence.
Account details not supplied by the owner remain unverified.

Reconciled 2026-12-04 from input revision `6d68bf0`: all 24 identified routes
are `COMPATIBLE-WITH-CONDITIONS` under this direction. OI-12 and the
route-acceptance part of OI-13 are resolved; no individual route approval is
outstanding. The two `unknown-*` entries remain attribution gaps, not consent
requests. Account type, plan, region, exact accepted revision and legal
conclusions remain unverified. Third-party notices, AI labeling, independent
review, visual/audio/quality gates and release acceptance are unchanged. See
[`PROVIDER_TERMS.md`](PROVIDER_TERMS.md).

Consolidated initial M0.3 status, prepared 2026-11-26 from input revision
`0ea596a4fa85ade19375e130313f020ed6010619`. Revised 2026-11-26 by audit job
`a67680d9-2923-4992-a350-5804f0fcc193` (StepFun `step-5-preview` through Pi):
OI-01 was re-scoped to the plan's actual requirement and OI-11 was added.
Reconciled 2026-11-27 by job `42e44973-c074-4141-aac7-9e7f0524a9e1` (StepFun 5
Preview through Pi): OI-07 and OI-09 were sharpened to match committed
artifacts and policy, and OI-12 was added for reviewer/checkpoint route terms
and the review-report material-scope question. Reconciled 2026-12-03 by job
J30 (Claude Code, `claude-opus-5-5`, owner's personal Claude account, from
source `d508477`): OI-04, OI-06, OI-10 and OI-12 residues were brought up to
date, OI-13 was added for authoring routes without a disposition, and the
owner questions were listed in [Historical owner questions](#historical-owner-questions).
The table records the earlier audit status and should be read alongside the
owner direction above and subsequent evidence.

| ID | Item | Why open | Blocks | Close condition |
| --- | --- | --- | --- | --- |
| OI-01 | Owner/contributor dedication authority basis | The standing basis is recorded from user-supplied plan/instructions in [`OWNER_AUTHORITY.md`](OWNER_AUTHORITY.md); the plan requires that standing record, not a signed instrument. All currently identified routes are `COMPATIBLE-WITH-CONDITIONS` under the 2026-12-04 owner direction. Residue: exact account/plan/region and accepted agreement revisions, the legal-basis assessment where no copyright arises, external-contributor records, and no legal review performed | Shipping while an actual recorded condition fails; M0 acceptance “no dependency or creative input has unknown terms”; T15 public-domain claims beyond the evidence | [`OWNER_AUTHORITY.md`](OWNER_AUTHORITY.md) remains the standing record; actual conditions and third-party notices remain satisfied; each new external contributor adds their own record. Unknown account facts are not a pending owner-approval requirement |
| OI-04 | Per-build engine/export-template notice reconciliation | The pinned-template reconciliation passes `--require-complete` for its declared component set. The [published dev.2 audit](../docs/evidence/dev2-package-audit-20261208.md) verifies archive notice hashes and native offline Licenses loads. The [4c4a56a smoke check](../docs/evidence/latest-source-package-checks-20261208.md) verifies all three inventories, 30 macOS and 26 Windows/Linux external notices per package, and 78 offline documents on macOS and Windows. Residue includes the exact linked-component set and the final release package review. | Final third-party notices, offline Licenses screen completeness, T15 package audit | Apply the seven closure conditions in [the notice audit](../docs/evidence/export-notices-20261201.md) to the final M9.1 archives, including per-path hashes, linked components on each platform, OI-10, `--require-complete`, final Licenses loads and M8.6/T15 review. |
| OI-05 | Development-tool notice copies | Python/Git/FFmpeg license texts are located by path/hash but not copied into `licenses/`; no relevant tool is currently redistributed | Distribution only if those code/binaries become package inputs | Pin tools and copy required notices when redistribution becomes relevant |
| OI-06 | Training-stack versions and licenses | Development-only stack recorded in [DEPENDENCIES.md](DEPENDENCIES.md) D8/D11. The font generator still has the separate D12 tooling question. Bounded BC/PPO pilots and Gymnasium validation predate the production backend. An isolated Apple Silicon [CPython 3.11.9 build](../docs/evidence/learning-python-3119-20261208.md) verified the publisher source signature and audited all 25 hash-locked wheels. Residue includes wheel publisher signatures, copied license texts for any redistributed artifact, supporting environment and historical model-card records, and production training preregistration. The production Jolt and handling freeze prerequisite is still open. | Any accepted M4B training result; distributing model artifacts with dependency notices | Complete the production freeze, preregister and evaluate the three-seed production run in the approved allocation, record the exact training environment and resolve publisher-signature and redistribution notice requirements for the artifacts that ship. |
| OI-07 | External creative inputs | None selected; the baseline must remain original LLM-produced content. Open policy boundary: [`docs/ASSET_PRODUCTION.md`](../docs/ASSET_PRODUCTION.md) states that only verified item-level CC0 is compatible with the creative-asset policy, while these records describe a possible explicit-scope-decision exception; whether any non-CC0 external creative input can ever be admitted (and on what terms) is an unresolved policy decision, not settled here | Release if any external input is proposed without evidence | A recorded policy decision on the CC0-only vs. scope-decision boundary, plus item-level CC0 evidence (or approved exception terms) and manifest lineage before any inclusion |
| OI-08 | Trademark/privacy/publicity screening | The [preliminary screen](PRELIMINARY_NAME_SCREEN.md) found a similarly named racer and several car name overlaps. The [owner selected Roadstorm Racer!](../docs/evidence/owner-decisions-20261207.md) and accepted the title risk without trademark clearance or registration. The separate car and rival name, privacy and publicity evidence remains open. | M5.8 preliminary screening and any remaining release-content findings | Preserve the title decision and record the scope, findings and limits of the remaining content review. |
| OI-10 | Engine-bundled font/mark notices in exports | Separate notices exist for all six candidate engine font families and both embedded font/mark records. The [published dev.2 audit](../docs/evidence/dev2-package-audit-20261208.md) and [4c4a56a smoke check](../docs/evidence/latest-source-package-checks-20261208.md) confirmed the Open Sans SemiBold WOFF2 and Godot logo PNG in both macOS slices, Windows and Linux. The macOS application icon and its Windows raster matches were checked on dev.2. Five candidate fonts remain unobserved by the bounded scan. Other resource formats and final archive-screen reconciliation remain open. | Final offline Licenses screen/package audit | Apply the five closure conditions in [the engine font and mark audit](../docs/evidence/engine-font-mark-notices-20261201.md) to the final M8.6/T15 packages. Confirm any other font formats, icon lineage, logo attribution and modification statement. |
| OI-11 | StepFun route notation in [`PROVIDER_TERMS.md`](PROVIDER_TERMS.md) | Resolved 2026-11-28: the register row now reads "invoked through Pi with `--provider stepfun --model step-5-preview`" (session evidence for jobs `9390c59e`, `a04dc96f`, `a67680d9`), and the OpenRouter alternative (`openrouter` / `stepfun/step-5-preview`) is kept distinct. No residue. | Nothing directly | Closed 2026-11-28 |
| OI-12 | Reviewer/checkpoint route acceptance and review-report scope | Resolved for route acceptance 2026-12-04: the owner authorizes generated output without individual approvals. The 232 committed `review/` reports at `6d68bf0` are attributed by [`tools/check_route_register.py`](tools/check_route_register.py) to 19 registered routes. Reports remain review evidence, not approval of their candidates or an expanded public-domain claim. Two Seaglass reports use documented coordinator attribution. Residue: `unknown-82923d41` has no recorded route; account and terms facts remain unverified | Attributing the unknown-route report; treating any report as candidate approval; T15 claims beyond the evidence | Route acceptance is closed. Preserve the unknown attribution unless new evidence identifies it; retain normal review and release gates |
| OI-13 | Authoring-route acceptance and attribution | Resolved for route acceptance 2026-12-04: the owner specifically retained DeepSeek/OpenCode engine sounds, Claude contributions and Z.ai code, and extended LongCat/StepFun acceptance to other harnesses. All identified authoring routes are `COMPATIBLE-WITH-CONDITIONS`; no per-route approval is outstanding. Residue: some jobs in `docs/STATUS.md` name no route, and `unknown-j47-glm54` lacks a recorded harness, so not all material can yet be attributed. Account type, plan and accepted revision remain unknown | Accurate attribution of still-unmapped material; candidate review and release gates | Route acceptance is closed. Add a path-to-route map only where new evidence identifies a missing route; do not guess or request routine approvals |

On 2026-11-27 the owner directed continued use of LongCat and StepFun for the
public-domain-intended project despite the recorded public-term restrictions,
on the view that generated output is uncopyrightable. That direction governs
implementation work. It does not supply a provider waiver or establish the
accepted agreement revision; on 2026-11-28 the project recorded the
disposition below, which accepts the provider-term risk subject to conditions
rather than finding the restrictions inapplicable; see
[`PROVIDER_TERMS.md`](PROVIDER_TERMS.md). No provider was contacted.

## Resolved 2026-11-28: OI-02 and OI-03 (`COMPATIBLE-WITH-CONDITIONS`)

OI-02 (`pi-longcat`, `longcat/LongCat-2.5`) and OI-03 (`pi-stepfun`,
`step-5-preview`) are resolved as **COMPATIBLE-WITH-CONDITIONS** in
[`PROVIDER_TERMS.md`](PROVIDER_TERMS.md). Basis: the owner's dated 2026-11-27
direction, the captured public terms (quoted verbatim in the evidence record),
and the recorded U.S. Copyright Office copyrightability reference. This is a
project acceptance of the provider-term risk for the Unlicense/CC0 dedication
intent; it is **not** a provider waiver, not provider permission, and not a
legal determination that the non-commercial-use or AI-labeling restrictions do
not apply. Record:
[`docs/evidence/oi-02-03-resolution-20261128.md`](../docs/evidence/oi-02-03-resolution-20261128.md).

Conditions, all of which must hold:

1. (a) The owner's standing direction covers the configured routes
   (`pi-longcat`, `pi-stepfun`) for this project.
2. (b) AI-labeling duties are fulfilled in the shipped notices
   ([`licenses/README.md`](../licenses/README.md)).
3. (c) The provider-term restrictions and the accepted-revision /
   account-applicability residue remain recorded and are re-checked if the
   provider terms or the owner direction change.
4. (d) Affected material is replaced through an eligible route if the
   conditions fail.

The register rows, this file, and the evidence record agree. OI-01 and the
other rows above retain their stated residues. OI-12 and the route-acceptance
part of OI-13 were subsequently resolved by the 2026-12-04 owner direction.

## 2026-12-04 route-disposition reconciliation

The owner direction at the top is the decision basis for all identified model
routes. It is not conditional on identifying each account's plan, region or
accepted agreement revision, and this reconciliation does not invent those
facts. The two unknown-route register entries remain visible as attribution
gaps. Their status does not reinstate a request for individual owner approval.

The following evidence remains genuinely unresolved:

- Exact account type, plan, region and accepted terms revision where not
  supplied, including the applicability of captured candidate documents.
- The route for plan review `82923d41` and the harness/account for the J47
  GLM 5.4 review; the model attribution for J47 remains as recorded.
- Path-to-route mapping for implementation jobs that never named a route.
- Legal-basis assessment where no copyright arises and the absence of legal
  review. No legal conclusion is asserted here.
- OI-04/OI-10 package and notice reconciliation, OI-05/OI-06 tool notices and
  training evidence, OI-07 external-input policy, and OI-08 trademark/privacy
  screening.
- Actual visual, listening, mix, controller, platform, independent review and
  release-quality gates. Owner route acceptance does not approve an asset or
  candidate.

Historical owner questions below are superseded as acceptance requests. They
remain useful as a record of facts that were unknown on 2026-12-03.

## Historical owner questions

The owner direction recorded above supersedes the requests for separate
model-route acceptance. The questions are retained as historical context.
Account and terms details remain unverified where they were not supplied.

1. **DeepSeek through OpenCode (OI-13).** The engine-family loops were
   authored through `opencode/deepseek-v4.1-flash-free`. Was that an unpaid or
   paid OpenCode account? Should the route be accepted for the CC0 dedication
   intent with recorded conditions, or should the loops be re-authored through
   a dispositioned route?
2. **Same providers, other harnesses (OI-13, OI-12).** Do the 2026-11-27
   direction and the 2026-11-28 `COMPATIBLE-WITH-CONDITIONS` disposition for
   LongCat and StepFun extend to `codex-longcat` (coordinator, 2026-11-28 to
   2026-11-30), `opencode-stepfun`, and the StepFun fast tier of
   `gha-zai-code-review`? Were those the same accounts?
3. **Claude Code on the personal account (OI-13).** Which plan tier and
   region does the account have? The captured Consumer Terms are the
   EEA/Switzerland version and contain a "Non-commercial use only" clause; the
   Claude Code legal page says advertised plan limits "assume ordinary,
   individual usage". Does the owner accept this route for authoring project
   material, and on what conditions?
4. **Z.ai (OI-13, OI-12).** Which account type and terms variant applied to
   Pi `zai`, OpenCode `zai-coding-plan`, Codex CLI on Z.ai and the GitHub PR
   reviewer? Should the GLM 5.4-authored code in `73ea89b` and `9f9ef37` be
   accepted or replaced? Do the Z.ai AI-labeling clauses need anything beyond
   the README disclosure?
5. **Devin (OI-13).** Which account and plan did the Devin CLI workers and the
   PR #1 integration use? Accept or replace Devin-authored code and the
   repository entry points?
6. **OpenCode Particle-1 (OI-13).** The road strip lab in `9f9ef37` came from
   a free model whose exact ID and maker are not recorded. Accept or replace?
7. **Codex coordinator sessions (OI-13).** Which model and account did
   coordinator runs `1e3d39cf` and `e3a36bbc` use? Accept their status,
   evidence and repair contributions?
8. **Review reports as project material (OI-12).** Do committed review
   reports count as dedicated project material? This includes the two
   Seaglass reports that decline to name their model and plan review
   `82923d41`, whose route is unknown.
9. **OpenAI subagent deviation (OI-12).** Confirm the coordinator's handling
   of the 2026-12-03 GPT-6.2 Sol review (kept as review evidence; no further
   OpenAI subagent reviews).
10. **Venice reports (OI-12).** Confirm that the 13 Venice-route reports from
    2026-11-26 to 2026-11-28 stay as review evidence after the 2026-11-28
    note closing that route for Anthropic models.
11. **Mistral (OI-12).** Which account type did the Pi and Vibe Mistral
    sessions use? This matters only if question 8 makes review reports project
    material.

## Not open

- **OI-09, formal runtime pin approval:** closed by the owner-authorized
  `PLAN.md` M0.1 pin and the coordinator's dated [scoped technical decision](../docs/evidence/m01-pin-decision-20261127.md)
  after publisher-digest/Sigstore checks, verify-before-private-extract evidence
  and independent pin comparison. The older host installations remain a local
  drift baseline, not publisher-authenticated; whole M0 acceptance remains open,
and OI-02/OI-03 are resolved `COMPATIBLE-WITH-CONDITIONS` (2026-11-28) subject
to their recorded conditions.
- Root Unlicense preservation: `LICENSE` is unchanged relative to input revision
  `0ea596a4` and its SHA-256 is recorded in
  [`../licenses/README.md`](../licenses/README.md).
- Owner/operator standing authority basis: recorded from user-supplied
  instructions (see OI-01 for the residue). The earlier framing — "no executed
  dedication-authority instrument has been found", with signer identity, legal
  entity, execution date, and jurisdiction required — was stricter than
  [`PLAN.md`](../PLAN.md) M0.3 and
  [`docs/ASSET_PRODUCTION.md`](../docs/ASSET_PRODUCTION.md) and was corrected by
  job `a67680d9` without inventing identity, signature, or legal conclusions.
- Godot source license/inventory extraction at commit
  `ed1daf0bf001b61586d9930840f2f1394092c079`: complete as an initial source-tree
  extraction (see OI-04 for per-build reconciliation).
- External creative packs/samples/datasets: none downloaded or selected. Any
  future input starts as OI-07 and must pass intake.

**OI-11 disposition:** corrected by the coordinator to record the actual Pi `--provider stepfun --model step-5-preview` invocation. This resolves the notation only; OI-03 was subsequently resolved `COMPATIBLE-WITH-CONDITIONS` on 2026-11-28, with its accepted-revision residue recorded.

## Continuation path mapping for OI-12 and OI-13

The continuation inherited the previous coordinator's uncommitted workflows
at `2b1d73d`. The table records those authored inputs and later changes.
Local verification and Git integration do not change an input's authoring
route.

| Commits or paths | Authored material | Recorded route |
| --- | --- | --- |
| `dfe05ed`, `91e77c8`, `e075af2`, `07c9058`, `d649c33`, `b495fc9` | Inherited contact resolver, course palettes, minimap, lifecycle, scenery source, reward-car tuning, and RaceWorld controls/results fixes | `claude-code-owner-personal`, with coordinator integration and checks |
| `845cc44` | Riviera profiler and archived measurements, plus runner fix and backend decision | Inherited lab through `claude-code-owner-personal`; runner path fix and decision through `codex-coordinator` |
| `489e5ac` | Inherited start/recovery and M4B repairs, including their lab tools | `claude-code-owner-personal` for original repairs; `pi-stepfun` for the recovery-bin fix and integration evidence; `codex-coordinator` for the seeded-lab expectation and coordinator evidence |
| `c2a7d02`, `7086965` | Aerodynamic bound enforcement and schema/bake fixture updates | `codex-coordinator` from the inherited J02 schema change |
| `f5e434b`, `1442c87`, `a191371`, `3c6d021`, `fca43ad`, `b90d546` | Input router, contact probe extraction, Practice and result modes, EventConfig, ground support, and profile v2 | `pi-stepfun`; the event result enum conversion, test assertions and integration evidence also use `codex-coordinator` |
| `review/implementation/j16-j07-*-845cc44.md` | Independent backend checkpoint evidence | `pi-stepfun` and `pi-zai-glm`; actual invocation and the StepFun report's route-label correction appear in the backend disposition |
| `assets/audio/themes/` and associated unintegrated J57 source | Inherited music compositions and renders | The manifest records `claude-code-owner-personal`. The route is accepted under the 2026-12-04 owner direction; this separate untracked material remains pending integration and audio review. |

The `pi-stepfun` disposition and the 2026-12-04 owner acceptance for inherited
authoring and reviewer routes apply. Review and release gates remain unchanged.

## 2026-12-04 runtime music and package evidence

The inherited `assets/audio/themes/` material above was a separate,
untracked authoring batch. The playable course, menu and results music now
uses eight tracked candidates. Their actual source paths, outputs,
reproducible hashes and StepFun via Pi route are recorded in
[`assets/manifest.json`](../assets/manifest.json). OI-03 governs the
StepFun route conditions. OI-01, actual listening and mix approval remain
open.

The candidate WAVs are runtime resources. The development export includes
them and records them in its inventory with the `NOT_FOR_DISTRIBUTION`
stamp. Release purpose fails if candidate paths are present. On
`cba06a8` Linux release purpose refused 22 candidate assets at 117 paths.
Packaged legal text hashes passed on all three targets. The macOS
application showed all 74 offline notice cards. The exact linked-component
and font/mark reconciliation under OI-04/OI-10 remains open.
[Package evidence](../docs/evidence/playable-cba06a8-packages-20261204.md).

## 2026-12-08 development follow-through

OI-06 has a verified local CPython 3.11.9 environment. The Python.org
detached source signature validated before extraction. The 25 locked
wheel hashes and installed files passed audit, with warnings on nine
historical metadata items. Wheel publisher signatures and
measurement-derived production training preregistration remain open.
The previous environment and training records were preserved.
[Pinned environment evidence](../docs/evidence/learning-python-3119-20261208.md).
