# Provider-terms intake

Status: **OWNER-ACCEPTED WITH CONDITIONS — no entry is `VERIFIED`. All 29 currently identified routes are `COMPATIBLE-WITH-CONDITIONS` under the owner's 2026-12-04 direction. The two entries whose route is unknown remain `UNKNOWN/BLOCKING` for attribution, not pending owner approval.** This status records the project's use decision, not provider permission, account verification, or a legal determination. Exact accepted revisions, account applicability and legal conclusions remain unverified. Public candidate documents remain evidence, not verification. This register covers all LLM-produced project material, including software, docs, tests, recipes, scores, review reports and training tools.

## Owner direction and project disposition, 2026-12-04

The owner states: "All of the models you have access to allow usage of generated assets in this project. You don't need to ask for each one." The owner specifically directed retention of the DeepSeek/OpenCode engine sounds, Claude contributions and Z.ai code, and extended the earlier LongCat/StepFun acceptance to other harnesses. This authorizes use and project decisions for registered routes, including authoring, coordination and review output. It supersedes the per-route acceptance questions in OI-12/OI-13. No further individual owner approval is required.

The currently identified routes are **COMPATIBLE-WITH-CONDITIONS** on that basis. The earlier `pi-longcat` and `pi-stepfun` dispositions remain included; their 2026-11-28 evidence is retained. The two `unknown-*` entries preserve missing route evidence and are not resolved by guessing a harness, model or account.

Conditions for identified routes:

1. Retain accurate route/model attribution and captured terms. Unknown account type, plan, region and accepted revision stay unknown; they are evidence limitations, not a new consent requirement.
2. Keep actual applicable notice and AI-labeling duties, including any provider-embedded identifiers. The existing disclosure and third-party notices remain required; this reconciliation does not certify that every route's labeling duty has been legally verified.
3. Preserve independent review, visual, audio, mix, platform, quality and release gates. Route acceptance is not asset approval or release acceptance.
4. Re-check on a change in provider terms, route or owner direction. Correct or replace affected material if an actual applicable condition fails.

This is project acceptance of provider-term risk, not a provider waiver, custom agreement, signature, or finding that restrictions are inapplicable. No provider was contacted and no legal facts were verified by this reconciliation.

Rule: register each route before first use and retain its terms evidence, input-rights basis and output-use assessment. Apply the owner disposition above to identified routes. Do not infer one provider's terms from another, invent unknown route facts, or treat route acceptance as a substitute for third-party notices or quality gates. Keep private identifiers and credentials out of this public record.

Prepared 2026-11-26 from input revision
`0ea596a4fa85ade19375e130313f020ed6010619`. Reconciled 2026-11-27 by job
`42e44973-c074-4141-aac7-9e7f0524a9e1` (StepFun 5 Preview through Pi): the
reviewer/checkpoint routes that authored committed `review/` reports are now
registered below with terms still UNKNOWN/BLOCKING, correcting the earlier
statement that no advertised route had produced repository material. The two
authoring routes and their bounded snapshots are unchanged. Nothing here
verifies terms or clears rights.

**Reconciled 2026-12-03 by job J30** (Claude Code, `claude-opus-5-5`, on the
owner's personal Claude account, per the coordinator's assignment), from
source `d508477`. Thirteen further routes that produced or reviewed
committed material, or were named as reviewers, were registered in
[Routes registered 2026-12-03](#routes-registered-2026-12-03), then marked
UNKNOWN/BLOCKING. Several authored committed code or assets (Devin, GLM 5.4
through Pi, OpenCode Particle-1 and DeepSeek, the Codex and Codex/LongCat
coordinators, and Claude Code on the owner's personal account), so the earlier
picture of two authoring routes was incomplete; see OI-13 in
[`OPEN_ITEMS.md`](OPEN_ITEMS.md). Public terms for those routes were captured
on 2026-12-03 with retrieval time and SHA-256 under
[`provider_terms/`](provider_terms/). The machine-readable companion
[`routes.json`](routes.json) and the cross-check
[`tools/check_route_register.py`](tools/check_route_register.py) must agree
with every table below that starts with a "Route ID" or "Route" column.

**Disposition 2026-12-04:** the owner direction above extends acceptance to
all identified routes. The 2026-11-28 OI-02/OI-03 disposition remains the
specific record for `pi-longcat` and `pi-stepfun`; it is project acceptance of
provider-term risk, not a provider waiver or legal determination. Its evidence
record is retained at
[`docs/evidence/oi-02-03-resolution-20261128.md`](../docs/evidence/oi-02-03-resolution-20261128.md).

## Observed authoring routes

| Route ID | Service / API route | Model(s) observed | Terms document, version, date | Input-rights basis | Output redistribution / dedication compatibility | Verification |
| --- | --- | --- | --- | --- | --- | --- |
| `pi-longcat` | LongCat (Meituan); base URL `https://api.longcat.chat/openai/v1`; accessed through the local Pi harness | `longcat/LongCat-2.5` | LongCat AI Platform Terms of Use (part of LongCat AI User Service Agreement); operator Beijing Kuxun Interactive Technology Co., Ltd.; **no printed version/date**; retrieved 2026-11-26 — [intake](provider_terms/pi-longcat/INTAKE.md). Owner reports standard public agreement, no custom route (2026-11-27). | §3.9/§4.2: user warrants rights to submit; user retains IP in Input and Output (§4.2, subject to law + agreement) | §4.2 user retains output IP, **but** §4.3 grants LongCat a free/worldwide/transferable/sublicensable license to Input+Output by default; §3.3 AI-labeling on distribution; general terms §II.4/§VI.2 contain non-commercial-use language. **COMPATIBLE-WITH-CONDITIONS (2026-11-28): project accepts the provider-term risk under the owner's dated direction; dedication compatibility is conditional, not provider-cleared.** | **COMPATIBLE-WITH-CONDITIONS** (2026-11-28), basis: owner's dated 2026-11-27 direction + captured terms + recorded copyrightability reference; project acceptance of provider-term risk, **not** a provider waiver or legal determination; residue: accepted revision and account applicability remain unverified; re-check on terms/route/owner-direction change; see [evidence record](../docs/evidence/oi-02-03-resolution-20261128.md) |
| `pi-stepfun` | StepFun (Step Plan); base URL `https://api.stepfun.ai/step_plan/v1`; invoked through Pi with `--provider stepfun --model step-5-preview` or `--model step-5` | `step-5-preview`, `step-5` | StepFun开放平台用户协议 (Open Platform User Agreement); operator 上海阶跃星辰智能科技; stated effective 2026-04-08; retrieved 2026-11-26 — [intake](provider_terms/pi-stepfun/INTAKE.md). Owner reports standard public agreement, no custom route (2026-11-27). | §2.1.3: input rights remain with you/original author; §5.2 output IP belongs to you/rights-holder under law (within law) | §5.2 assigns output IP to user, **but** §5.3 + §6.5 grant StepFun broad default licenses over uploaded content/data (incl. "improve the large-model service"); §2.2.4 AI-labeling on redistribution; §1.1.6 restricts commercial use of outputs. **COMPATIBLE-WITH-CONDITIONS (2026-11-28): project accepts the provider-term risk under the owner's dated direction; dedication compatibility is conditional, not provider-cleared.** | **COMPATIBLE-WITH-CONDITIONS** (2026-11-28), basis: owner's dated 2026-11-27 direction + captured terms + recorded copyrightability reference; project acceptance of provider-term risk, **not** a provider waiver or legal determination; residue: Step Plan endpoint document, accepted revision and account applicability remain unverified; re-check on terms/route/owner-direction change; see [evidence record](../docs/evidence/oi-02-03-resolution-20261128.md) |

Observed task references at preparation time:

- `pi-longcat`: jobs `00b1219c-b656-45e1-b2ad-84f26776eb36` (this rights job),
  `c0a9220f-157c-4641-8c7a-82b3b64b6aa2` (schemas), and the M0 tick-probe job
  described as LongCat 2.5. Job/task text is evidence of the route used, not of
  terms.
- `pi-stepfun`: job `9390c59e-cae3-4e4e-baba-d86618c7a2ed` (M0 shell).

The local service names and base URLs come from the environment's non-secret
Pi provider metadata. They are not license terms. The owner subsequently
confirmed standard public agreements for both routes, without naming a custom
route or instrument. Plan, legal entity, and accepted terms revision are not
inferred. The local auth file
contains credentials and was not copied or inspected for content.

### Incorporated public documents and commercial-use issue (2026-11-27)

The [LongCat general terms](provider_terms/pi-longcat/INCORPORATED.md) and
[StepFun management rules](provider_terms/pi-stepfun/INCORPORATED.md) were
retrieved from the official sites and stored with SHA-256 hashes. LongCat's
general Terms of Use §II.4 and §VI.2 contain non-commercial-use language; its
API terms prevail on conflict but do not expressly state whether that language
is displaced for API outputs. StepFun's open-platform user agreement §1.1.6
says generated outputs should not be used for commercial purposes. Both routes
also have AI-labeling duties. These clauses create a material unresolved
question for a project whose Unlicense/CC0 dedication permits unrestricted
commercial use. Output ownership and a broad license to the provider do not
by themselves answer it. **Disposition 2026-11-28:** the project accepts this
risk for its public-domain dedication intent on the owner's dated direction;
both routes are marked COMPATIBLE-WITH-CONDITIONS with the conditions and
residue recorded in the [evidence record](../docs/evidence/oi-02-03-resolution-20261128.md),
and affected material is replaced through an eligible route if those
conditions fail. That acceptance is not a provider waiver and not a legal
determination that the restrictions do not apply.

### Owner direction on continued use (2026-11-27)

The owner instructed the implementation team to continue using LongCat and
StepFun for this public-domain-intended project, asserting that their output is
not copyrightable and may be used in public-domain projects. This authorizes
continued development and local verification; it is not a provider waiver or
evidence of the accepted agreement revision. The [U.S. Copyright Office's
2025 copyrightability report](https://www.copyright.gov/ai/Copyright-and-Artificial-Intelligence-Part-2-Copyrightability-Report.pdf)
says purely AI-generated material lacks U.S. copyright protection, while human
creative contributions can be protected case by case. That copyrightability
question does not establish how the [LongCat general
terms](https://longcat.chat/privacy/en/user-service/) or [StepFun open-platform
agreement](https://platform.stepfun.com/legal/user-agreement.html) apply to this
account's service use and output. As of 2026-11-28 the recorded project
disposition is COMPATIBLE-WITH-CONDITIONS for both routes
([evidence record](../docs/evidence/oi-02-03-resolution-20261128.md)), which
accepts the provider-term risk subject to the recorded conditions rather than
denying the restrictions. Do not claim unrestricted rights or provider
permission from the owner's instruction alone. No provider was contacted.

## Disposition of OI-02/OI-03 (2026-11-28)

Both authoring rows are **COMPATIBLE-WITH-CONDITIONS**. Basis: the owner's
dated 2026-11-27 direction, the captured public terms quoted in this register
and its intakes, and the recorded U.S. Copyright Office 2025
copyrightability reference. The conditions, which must all hold, are:

1. The owner's standing direction covers the configured routes
   (`pi-longcat`, `pi-stepfun`) for this project.
2. The AI-labeling duties are fulfilled in the shipped notices
   ([`licenses/README.md`](../licenses/README.md)).
3. The provider-term restrictions and the accepted-revision /
   account-applicability residue remain recorded here and are re-checked if
   the provider terms or the owner direction change.
4. Affected material is replaced through an eligible route if the conditions
   fail.

This is a project acceptance of the provider-term risk. It is not a provider
waiver, not a custom agreement, not a signature, and not a legal determination
that the restrictions do not apply. No provider was contacted and no
identity, entity, or agreement revision is asserted. Full record:
[`docs/evidence/oi-02-03-resolution-20261128.md`](../docs/evidence/oi-02-03-resolution-20261128.md).

## Reviewer/checkpoint routes observed in committed repository material

Committed reports under [`review/`](../review/) self-identify the authoring
route that produced them. Those are tracked repository files, so the earlier
statement that no advertised route had "produced repository material yet" was
inaccurate. Each route below is registered with its self-reported model and the
committed evidence. **No provider/account terms have been verified.** The
owner's 2026-12-04 direction authorizes retaining this review output and removes
the separate acceptance decision previously recorded as OI-12. Reports remain
review evidence; acceptance does not expand the public-domain claim or approve
any reviewed candidate. Attributions are read from the files' own headers;
they are evidence of the route used, not verification of terms, and no
credential, account, or private identifier was inspected to compile this table.

| Route ID | Service / route | Model(s) (self-reported) | Evidence (committed `review/` files) | Verification |
| --- | --- | --- | --- | --- |
| `devin-cli` | Local Devin CLI (Cognition); since 2026-11-28 also an **implementation-authoring** route (Devin SWE-2.1 Max workers) | `swe-2-1-max` | `973757bc-5a9b-492b-b9aa-9926f7c5d33c`; worker output integrated per `docs/IMPLEMENTATION_LOG.md` 2026-11-28 (for example frame repair `ee44a11`, calibration bridge over `043b190`) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); [public terms captured 2026-12-03](provider_terms/devin/INTAKE.md); account and plan unknown |
| `opencode-zai-glm` | Zai coding-plan through OpenCode | `zai-coding-plan/glm-5.4`, `zai-coding-plan/glm-5.3` | `baddc856-cf9f-4c90-922a-3c23a75f00f4`; `implementation/m4b-experiment-plan-v2-glm53-1b57de8d`, `…-glm-recheck-c0f09626` | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); [Z.ai](provider_terms/zai/INTAKE.md) and [OpenCode](provider_terms/opencode/INTAKE.md) terms captured 2026-12-03; account type unknown |
| `pi-mistral` | Mistral Large 4 via the local Pi harness (exact Pi provider ID not recorded in the file) | `mistral-large-4` | `84f146b5-54df-4256-a229-ec14c0a834e7` | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); [public terms captured 2026-12-03](provider_terms/mistral/INTAKE.md); account type unknown |
| `claude-code-opus` | Claude Opus 5.5 through first-party Claude Code (account not recorded) | `claude-opus-5-5` | `2506a658-428a-4846-ad5d-f0a1c9af0ded`; 61 implementation reviews 2026-11-27/28, for example `a525aeef-0873-477c-a666-a4d8d8795041` | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); [candidate public documents captured](provider_terms/claude-code-opus/INTAKE.md); account applicability unverified |
| `pi-venice-opus` | Claude Opus 5.5, provider `venice`, through Pi; closed for new work by the owner's 2026-11-28 note forbidding Anthropic models on the Venice account | `claude-opus-5-5` | 13 implementation reviews 2026-11-26 to 2026-11-28, for example `m0-five-jobs-opus-0bbb2f75…`, `m2-road-source-recheck-opus-5-5-63fa101` | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); [Venice terms captured 2026-12-03](provider_terms/pi-venice-opus/INTAKE.md) (a later revision than the dates of use) |
| `openai-codex-sol` | OpenAI Codex, GPT-6.2 Sol (native agent, CLI or API session) | `gpt-6.2-sol` | 76 implementation reviews, for example `m0-five-jobs-sol-native`, `m0-checkpoint-sol-recheck-15faf0d`; on 2026-12-03 `m4b-v2-recheck-gpt-6-2-sol-cdfa93f` (Paseo agent `0270f48c`), a **route deviation** against the owner's 2026-11-28 note asking agents to stop using OpenAI models for subagents, kept as review evidence per [`m4b-v2-recheck-decision-20261203.md`](../docs/evidence/m4b-v2-recheck-decision-20261203.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); [candidate public documents captured](provider_terms/openai-codex-sol/INTAKE.md); account applicability unverified; no further subagent use |
| `codex-cli-agent` | Codex CLI/agent (plan reviews); exact model not exposed | unknown (one self-reports GPT-5-based) | plan reviews `386eb383…`, `6a45bc14…`, `737d6d48…`, `acd5167d…`, `eb571c59…` (`82923d41…` moved to `unknown-82923d41`: that report names no route) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); [OpenAI candidate documents](provider_terms/openai-codex-sol/INTAKE.md) only; model and account unknown |

The `pi-venice-opus` and `openai-codex-sol` routes are the plan's mandated
independent implementation reviewers (Opus 5.5 plus GPT-6.2 Sol; see
[`PLAN.md`](../PLAN.md) and [`plan/IMPLEMENTATION.md`](../plan/IMPLEMENTATION.md)),
so their committed review output is expected. The plan-review cluster also
includes several Codex-agent reviews whose exact model the reviewer recorded as
unknown rather than guessed.

## Candidate routes not yet adopted for project output

The session environment advertises other authoring routes (for example Cline,
Command Code and remaining OpenRouter free routes). Mistral through Vibe and
the Zai/Devin/Codex/GLM routes that were used are registered (2026-12-03,
next section). Several routes once described only as candidates have produced
committed repository material and are registered as reviewer/checkpoint routes.
Any new route still needs its own register entry before first use, but the
owner's 2026-12-04 standing direction does not require a separate approval
request for each model. The mandatory independent checkpoint reviewers required
by [`PLAN.md`](../PLAN.md) retain their review obligations; route acceptance
does not treat a report as approval of its candidate.

## Routes registered 2026-12-03

Registered by job J30. At registration every row was UNKNOWN/BLOCKING. The
owner's 2026-12-04 direction now supplies the project disposition for the
identified routes below: **COMPATIBLE-WITH-CONDITIONS**. Public terms are
captured where retrievable, but account type, plan and accepted revision remain
unknown unless independently recorded. The two unknown-route entries remain
UNKNOWN/BLOCKING for attribution. Evidence is read from committed files,
commit metadata, and the ignored coordinator lease records
`work/agents/coordinator.lock*/owner.txt` (non-secret run IDs and supervisor
labels only). Historical questions are retained in
[`OPEN_ITEMS.md`](OPEN_ITEMS.md#historical-owner-questions).

| Route ID | Role | Service / harness | Model(s) | Evidence | Terms | Verification |
| --- | --- | --- | --- | --- | --- | --- |
| `pi-openrouter-nemotron` | review | Pi through OpenRouter | `nvidia/nemotron-3-ultra-550b-a55b:free` | Ranking and CI watchdog reviews (2026-12-05) | [OpenRouter / NVIDIA intake](provider_terms/pi-openrouter-nemotron/INTAKE.md); hosted model terms unverified | **COMPATIBLE-WITH-CONDITIONS** under owner direction; account and actual upstream unverified |
| `pi-openrouter-ernie` | **authoring** and review | Pi through OpenRouter | `baidu/ernie-5.5-flash-preview:free` | Ranking reuse experiment and scenario-runner final recheck (2026-12-05) | [OpenRouter / ERNIE intake](provider_terms/pi-openrouter-ernie/INTAKE.md); hosted model terms unverified | **COMPATIBLE-WITH-CONDITIONS** under owner direction; account and actual upstream unverified |
| `opencode-deepseek` | **authoring** and review | OpenCode hosted free model | `opencode/deepseek-v4.1-flash-free` | Engine-family loops (`audio.engine_family_loops_candidate_01`, job `ff26a92c`, `1c3b9a6`); review `m5-checkpoint-9b91df4-deepseek-eb250f44` | [OpenCode](provider_terms/opencode/INTAKE.md); DeepSeek [candidate upstream terms](provider_terms/opencode-deepseek/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); engine loops retained as directed; account facts unknown |
| `opencode-deepseek-v4-pro` | Review | DeepSeek provider identifier through OpenCode | `deepseek/deepseek-v4-pro` | Six archived checkpoints in the [launch evidence](../docs/evidence/review-route-recovery-20261208.md) | [OpenCode intake](provider_terms/opencode/INTAKE.md) and [candidate DeepSeek documents](provider_terms/opencode-deepseek/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** under the 2026-12-04 owner direction for review evidence. Account facts and the accepted revision remain unverified. |
| `unknown-j47-glm54` | review | Harness and account unrecorded | GLM 5.4, as attributed by the coordinator | `j47-local-exhibition-6ad623e-glm-5-4` | Candidate provider terms depend on the unidentified route | **UNKNOWN/BLOCKING** for route attribution; no owner approval pending |
| `command-code-reflection-beam` | review, authoring | Command Code hosted preview | `reflection/beam-contributor:free` | `playable-adc399b-reflection-beam` and later scoped verification, plus five draft drift zone records | [Command Code and Reflection intake](provider_terms/command-code/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `command-code-glyph-cluster` | review | Command Code hosted preview | `stealth/glyph-cluster:free` | Owner direction reconciliation recheck | [Command Code intake](provider_terms/command-code/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); account facts unverified |
| `opencode-iceman` | review | OpenCode hosted free model | `opencode/iceman-free` | Owner direction reconciliation review and recheck | [OpenCode intake](provider_terms/opencode/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); account facts unverified |
| `opencode-particle` | **authoring** | OpenCode free model "Particle-1 free" | exact ID not recorded | 3-case physical strip lab, adjusted by the coordinator and pushed in `9f9ef37` (`docs/IMPLEMENTATION_LOG.md` 2026-11-28 08:58 UTC) | [OpenCode](provider_terms/opencode/INTAKE.md); model maker unknown | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `opencode-mimo` | attempted review, no verdict | OpenCode hosted free model | `opencode/mimo-v2.6-flash-free` | learning-wheel review attempt timed out (`docs/evidence/learning-wheel-hashes-20261205.md`) | [OpenCode](provider_terms/opencode/INTAKE.md); upstream host and model-specific terms unverified | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); account facts unknown |
| `opencode-nemotron` | review | OpenCode hosted free model | `opencode/nemotron-3.5-super-vl-free` | `jolt-decision-capture-nemotron-20261205` | [OpenCode](provider_terms/opencode/INTAKE.md); upstream host and model-specific terms unverified | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); account facts unknown |
| `opencode-hy4` | **authoring** and review | OpenCode hosted free model | `opencode/hy4-flash-free` | `jolt-contact-hy4-20261205`; learning wheel artifact audit (`docs/evidence/learning-wheel-hashes-20261205.json`) | [OpenCode](provider_terms/opencode/INTAKE.md); upstream host and model-specific terms unverified | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); account facts unknown |
| `opencode-seaglass` | review (one repair job produced no files) | OpenCode hosted free stealth model | `opencode/seaglass-alpha-free` | `followup-54e31e2-seaglass-5a389f5a`, `…-seaglass-recheck-bb6c74a9`, `m5-checkpoint-9b91df4-seaglass-8e797bee` (the last two decline to name their model; route from the decision records) | [OpenCode](provider_terms/opencode/INTAKE.md): during the free period "collected data is retained and used to improve the model"; maker undisclosed | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `opencode-stepfun` | **authoring** and review | StepFun Step Plan provider through OpenCode | `stepfun-ai-step-plan/step-5-preview` | `m4b-experiment-plan-v2-stepfun-15235d5e`; `roadstorm-release-resume-assets` cosmetic-part preparatory geometry and integration (`docs/evidence/cosmetic-part-prep-integration-90ee1ae.md`) | [StepFun](provider_terms/pi-stepfun/INTAKE.md), [OpenCode](provider_terms/opencode/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction extends StepFun acceptance to this harness); account facts unknown |
| `pi-zai-glm` | **authoring** and review | Z.ai through Pi provider `zai` | `glm-5.4`, `glm-5.3` | GLM 5.4 DriveLab wall-policy draft completed by the coordinator and pushed as `73ea89b`; the OPEN strip baker in `9f9ef37`, which `docs/STATUS.md` records as a timed-out GLM 5.4 draft corrected by the coordinator; reviews `checkpoint-f90c7f8-glm-5-4-49c9bf6d`, `checkpoint-a2e2896-glm-recheck-65fabaae`, `m012-checkpoint-glm-5-4-9a038b5`, `m4b-experiment-plan-glm53-884e7297` | [Z.ai](provider_terms/zai/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `codex-cli-zai-glm` | review (planned second checkpoint reviewer) | Codex CLI configured with Z.ai | GLM 5.3 (exact ID not recorded) | `docs/STATUS.md` 2026-12-03 takeover entry; no committed report yet | [Z.ai](provider_terms/zai/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `gha-zai-code-review` | PR review (supplementary, non-blocking) | GitHub Actions `.github/workflows/zai-code-review.yml`, action pinned at `7e2222d` | `glm-5.3`, `glm-5.3-flash`; StepFun `step-5-preview` fast tier | Workflow added in `414a7d3`, made non-blocking in `846eee4`; output is PR comments, not repository files; whether it has run was not checked | [Z.ai](provider_terms/zai/INTAKE.md), [StepFun](provider_terms/pi-stepfun/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `claude-code-owner-personal` | **authoring**, review and coordination | Claude Code sessions and workflow subagents on the owner's personal Claude account | `claude-opus-5-5` | Coordinator lease run `ab3613a4` from 2026-12-03 14:36 UTC; commits `cdfa93f`, `3e3061f`, `d508477`; review `m4b-v2-recheck-claude-opus-5-5-cdfa93f`; wave-1 workers (including J30) | [Anthropic Consumer Terms, Usage Policy and Claude Code legal page, captured 2026-12-03](provider_terms/claude-code-owner-personal/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); plan tier and region unknown; the captured consumer terms contain a non-commercial-use clause |
| `codex-coordinator` | coordination and **authoring** | Codex sessions holding the coordinator lease: run `1e3d39cf` from 2026-11-26 and run `e3a36bbc` from 2026-11-30 to 2026-12-03 14:36 UTC | not recorded | Coordinator status, evidence and decision records and the small coordinator repairs recorded in `docs/STATUS.md` | [OpenAI candidate documents](provider_terms/openai-codex-sol/INTAKE.md) only; account and model unknown | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `codex-longcat` | coordination and **authoring** | Codex harness configured with LongCat (Paseo agent `899d66d6`), coordinator lease run `20c321ca`, 2026-11-28 19:47 to 2026-11-30 19:23 UTC | `LongCat-2.5` | Coordinator status, evidence and integration records in that window | [LongCat](provider_terms/pi-longcat/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction extends LongCat acceptance to this harness); account facts unknown |
| `devin-github-pr` | **authoring** | Devin (devin.ai) GitHub integration | not recorded | PR #1, merged as `414a7d3` ("Generated with Devin", `devin-ai-integration[bot]` co-author): `AGENTS.md`, `CLAUDE.md`, workflows, `scripts/` | [Cognition](provider_terms/devin/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `vibe-zai-glm` | review | Mistral Vibe CLI through the Mistral allocation | `zai-glm-5-3-flash` | Impact runner and response-witness rechecks (2026-12-04) | [Z.ai](provider_terms/zai/INTAKE.md); [Mistral](provider_terms/mistral/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction); account facts unverified |
| `vibe-mistral` | review | Mistral Vibe CLI | `mistral-large-4` (one recheck reports `mistral-large-4-0-3`) | `session-checkpoint-20261201-mistral-a480098e`, `…-recheck-da28be6a`, `followup-54e31e2-mistral-d20f741f`, `…-recheck-55de2e2f` | [Mistral](provider_terms/mistral/INTAKE.md) | **COMPATIBLE-WITH-CONDITIONS** (2026-12-04 owner direction) |
| `unknown-82923d41` | review | Not stated: the report records "Reviewer / model: unknown" | unknown | `review/82923d41-d525-4f2f-9008-8c6bde4369d7.md` (earlier grouped with `codex-cli-agent` without support in the file) | none identifiable | **UNKNOWN/BLOCKING** for route attribution; no owner approval pending |

Attempted routes that produced no committed material are not registered as
routes, but are recorded here so the gap stays visible (all from
`docs/STATUS.md` and `docs/IMPLEMENTATION_LOG.md`): Venice with HTTP 402
insufficient balance; Pi/OpenCode job `53b24b04` with 403 model access
disabled; Pi `openai-codex` with an invalidated OAuth session; OpenRouter with
insufficient credits; OpenCode Zen with insufficient balance; a free OpenCode
route that timed out during the M4B v2 matched-window review; and Devin and
Particle-1 attempts rejected by free-tier rate limits before edits. Under the
intake rule each of these needed a register entry before first use; that was
not done at the time.

Not every implementation job in `docs/STATUS.md` names its route (for
example the M4B v2 repair workers `8a2f6e6e`, `ebf1efff` and `3d66ea1e`
integrated in `cdfa93f`). Such material cannot be attributed by this
register; mapping affected paths to routes is part of OI-13.

### Terms captured 2026-12-03

| Capture directory | Routes | Documents (retrieval and SHA-256 in each `CAPTURES.json` and `INTAKE.md`) |
| --- | --- | --- |
| [`claude-code-owner-personal/`](provider_terms/claude-code-owner-personal/INTAKE.md) | `claude-code-owner-personal` | Anthropic Consumer Terms (effective Oct 8, 2025), Usage Policy (effective Nov 12, 2026), Claude Code legal and compliance page |
| [`opencode/`](provider_terms/opencode/INTAKE.md) | `opencode-*` | OpenCode Terms of Use (effective Nov 25, 2026), Privacy Policy (effective Dec 1, 2026), console models page |
| [`opencode-deepseek/`](provider_terms/opencode-deepseek/INTAKE.md) | `opencode-deepseek` | DeepSeek Open Platform Terms (effective April 29, 2026) and Terms of Use (last update March 27, 2026), as candidates |
| [`zai/`](provider_terms/zai/INTAKE.md) | `pi-zai-glm`, `opencode-zai-glm`, `codex-cli-zai-glm`, `gha-zai-code-review`, `vibe-zai-glm` | Z.ai Terms of Use (last update April 14, 2026; HTML and Markdown), subscription terms |
| [`mistral/`](provider_terms/mistral/INTAKE.md) | `pi-mistral`, `vibe-mistral`, `vibe-zai-glm` | Mistral commercial terms, EEA and non-EEA consumer terms, usage policy |
| [`pi-venice-opus/`](provider_terms/pi-venice-opus/INTAKE.md) | `pi-venice-opus` | Venice Terms of Service (last updated November 15, 2026) |
| [`devin/`](provider_terms/devin/INTAKE.md) | `devin-cli`, `devin-github-pr` | Cognition Platform Terms of Service (last updated November 16, 2026), Acceptable Use Policy |

Directories are named by operator where several routes share one, which
departs from the `provider_terms/<route-id>/` convention below; each intake
lists the routes it serves. All captures are single point-in-time fetches
with a generic user agent and no account. None of them establishes the
revision in force on a past date of use or the terms of a specific account.

### Cross-check

`python3 provenance/tools/check_route_register.py` attributes every review
report, manifest authoring entry, evidence filename and recorded route
identifier to a route in this register and verifies the capture hashes. At
input revision `6d68bf0` it attributed all 232 review reports and 24 manifest
entries across 24 register rows and reported zero unregistered routes or
register findings, with 33 capture hashes checked. It also rejects stale
manifest disposition text, resolved OI entries listed as open, and duplicate
route-disposition limitations. It does not verify terms.

## Intake procedure

For each new provider/service/account or route used to produce project
material:

1. Create a register row before or at first use, with the route and model ID.
2. Capture the applicable official terms URL, document/version, and retrieval
   date. Store a bounded snapshot under
   `provenance/provider_terms/<route-id>/` with its SHA-256; link it here.
3. Record the input-rights basis: who supplies prompts/data and what rights
   apply to those inputs.
4. Record output ownership/redistribution permission and whether public-domain
   dedication (Unlicense/CC0) by the owner/operator is compatible with those
   terms.
5. Mark the entry `VERIFIED`, `COMPATIBLE-WITH-CONDITIONS`, or
   `UNKNOWN/BLOCKING`. Re-review when the provider terms or route version
   changes.
6. Link every affected authoring record to this register entry and to the standing
   authority record in [`OWNER_AUTHORITY.md`](OWNER_AUTHORITY.md).
7. Never store API keys, tokens, passwords, or personal identifiers here.

An agent cannot execute these records on a person's behalf. Provider terms may
grant or restrict the user's rights independently of the project's dedication
intent. Apply the owner's 2026-12-04 disposition to identified routes, preserve
unknown account facts, and enforce actual applicable conditions rather than
inventing an individual-consent requirement.

Intake and capture notes dated before 2026-12-04 are point-in-time evidence.
Their then-open status wording is historical; the current disposition is the
owner-direction section above.

## Entry template

```text
Route ID:            <provider-or-cli>/<service-or-model-route>
Service/account:     <official service name>; account type/plan if legally relevant
Model(s):            <model ID(s)>
Terms source:        <official URL>
Terms version/date:  <version or document date>; retrieved <YYYY-MM-DD>
Snapshot:            provenance/provider_terms/<route-id>/<file>  sha256:<hash>
Input-rights basis:  <who supplied inputs; licensed/owned/public domain/unknown>
Output rights:       <ownership and redistribution permissions>
Dedication check:    <compatible / conditions / incompatible / unknown>
Verification:        <verified / unknown-blocking>
```

## Primary-source retrieval and bounded snapshots (2026-11-26)

The official terms for both observed routes were retrieved once on 2026-11-26
(~21:46 UTC) and stored as bounded snapshots under
`provenance/provider_terms/<route-id>/` with SHA-256. Per-route notes quote the
operative input/output clauses and list unknowns. Retrieving and quoting a
document does **not** verify account applicability or dedication compatibility;
both intake items remain OPEN.

| Route | Primary source | Retrieval (UTC) | HTTP / bytes | Server `Date` / `ETag` | Raw snapshot | Raw SHA-256 |
| --- | --- | --- | --- | --- | --- | --- |
| `pi-longcat` | https://longcat.chat/platform/private/ | 2026-11-26 21:46:53 | 200 / 74419 | 2026-11-26 21:48:00 GMT / `"a8cd11297a9a9c7b13898560f117bfb1"` | [`private.20261126T214653Z.html`](provider_terms/pi-longcat/private.20261126T214653Z.html) | `5d71fd8d9bee5aa97587234ffd657ec5c5b5093adc35fc795592477620e0670d` |
| `pi-stepfun` | https://platform.stepfun.com/legal/user-agreement.html | 2026-11-26 21:46:53 | 200 / 208680 | 2026-11-26 21:48:01 GMT / `W/"32f28-1a2123c0be1"` (Last-Modified 2026-11-25 10:24:14 GMT) | [`user-agreement.20261126T214653Z.html`](provider_terms/pi-stepfun/user-agreement.20261126T214653Z.html) | `fb3e3705fb0c8d77c09696424fa93ed0091ec39c77ab7fd2bda403f2e72259ba` |

Each route directory also holds a stdlib HTML→text extraction of its snapshot
(for quoting) and an `INTAKE.md`:

- [`provider_terms/pi-longcat/INTAKE.md`](provider_terms/pi-longcat/INTAKE.md)
  (text SHA-256 `6413137fcf43bab70e936df5dca98e93d658e5af35bd82f144813f565a958867`)
- [`provider_terms/pi-stepfun/INTAKE.md`](provider_terms/pi-stepfun/INTAKE.md)
  (text SHA-256 `56c4dd406c3f3b50191b48055473ae15f1fd7728bfb2327e3c2fd9ff69cfdcb7`)

These captures are one point-in-time evidence of the public pages; they support
the 2026-11-28 COMPATIBLE-WITH-CONDITIONS disposition of OI-02/OI-03 and are
not legal determinations. Re-capture and re-read on any route, model, or terms
change.
