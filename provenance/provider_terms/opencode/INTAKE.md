# Provider-terms intake: OpenCode hosted models and harness

Covers the routes that ran through OpenCode:

| Route | What OpenCode provided | Model |
| --- | --- | --- |
| `opencode-deepseek` | Hosted free model (OpenCode inference endpoint) | `opencode/deepseek-v4.1-flash-free` |
| `opencode-mimo` | Hosted free model; review attempt returned no verdict | `opencode/mimo-v2.6-flash-free`; upstream host and model-specific terms unverified |
| `opencode-nemotron` | Hosted free model | `opencode/nemotron-3.5-super-vl-free`; upstream host and model-specific terms unverified |
| `opencode-hy4` | Hosted free model | `opencode/hy4-flash-free`; upstream host and model-specific terms unverified |
| `opencode-seaglass` | Hosted free stealth model | `opencode/seaglass-alpha-free` |
| `opencode-particle` | Hosted free model recorded as "Particle-1 free" | exact ID not recorded |
| `opencode-zai-glm` | Harness only; the model came from the Z.ai coding-plan provider | `zai-coding-plan/glm-5.4`, `zai-coding-plan/glm-5.3` |
| `opencode-stepfun` | Harness only; the model came from the StepFun Step Plan provider | `stepfun-ai-step-plan/step-5-preview` |

Prepared 2026-12-03 by job J30 from source `d508477`. No OpenCode account,
plan, balance or credential was inspected. Whether the project's OpenCode use
was on an unpaid or paid account is **not recorded**.

## Retrieval evidence

Plain HTTPS GET (`curl -sS -L --max-time 120`, generic user agent, no
cookies); values repeated in [`CAPTURES.json`](CAPTURES.json). The request
for `https://opencode.ai/docs/zen` redirected to the console models page
captured below.

| Final URL | Retrieved (UTC) | HTTP / bytes | Server headers | Raw snapshot, SHA-256 | Derived text, SHA-256 |
| --- | --- | --- | --- | --- | --- |
| https://opencode.ai/legal/terms-of-service | 20261203T155618Z | 200 / 105341 | Thu, 03 Dec 2026 15:56:18 GMT; no ETag or Last-Modified sent | `terms-of-service.20261203T155618Z.html` `a43b6d79a9c923de1dd52d3d8fe25233c3bb74790385bbd8a09c690098640c6c` | `terms-of-service.20261203T155618Z.txt` `b754374a326ff647af7601ad2c84fc2622f8220c26368ecd364b860efdd5fb32` |
| https://opencode.ai/legal/privacy-policy | 20261203T155618Z | 200 / 196295 | Thu, 03 Dec 2026 15:56:18 GMT; no ETag or Last-Modified sent | `privacy-policy.20261203T155618Z.html` `158a76f11a4dfc0880018e28b5a005f1378776056e6dcecc118d59d111e13cc1` | `privacy-policy.20261203T155618Z.txt` `d11ce20515f55b2f311eab11346fac010f387f99e695dea17fb0ea9bc009a61a` |
| https://opencode.ai/docs/console/models/ | 20261203T155618Z | 200 / 109584 | Thu, 03 Dec 2026 15:56:18 GMT; no ETag or Last-Modified sent | `console-models.20261203T155618Z.html` `323acbf50d66dc0de167a1177e7d079806e87982af84f11daaa7c26f01e7a822` | `console-models.20261203T155618Z.txt` `5229dd3aecbaf4422b0d11e983c94fa823de2ba899945846b132458f9e050161` |

## Document identity (as printed)

- **Terms of Use** for the website and hosted services: "Effective date:
  Nov 25, 2026". The page lists earlier revisions back to the first
  publication (effective Dec 16, 2025).
- **Privacy Policy**: "Effective date: Dec 1, 2026 · Text last changed Nov
  30, 2026".
- **Console models** documentation page: no printed date; lists the hosted
  models, the free models and per-model privacy statements at capture time.
  "Particle-1" does not appear on the page at this capture.

## Clauses that bear on these routes (verbatim)

- Terms, ownership: "As between you and us, and to the extent permitted by
  applicable law, you (a) retain your ownership rights in Input and (b) own
  the Output. We hereby assign to you all our right, title, and interest, if
  any, in and to Output."
- Terms, summary of provider use: "We use Content to provide the Services,
  comply with the law, enforce our terms and keep the Services safe. On an
  unpaid account, we may also use it to develop and improve the Services."
- Terms, restrictions include: "Represent that the Output was human-generated
  when it was not;" and use that "uses Output to develop artificial
  intelligence models that compete with the Services or any Third Party
  Models;".
- Terms, third-party models: "If you use OpenCode with Third Party Models,
  then your Content will be subject to the data retention policies of the
  providers of such Third Party Models."
- Console models, DeepSeek: "DeepSeek V4.1 Flash Free is free on OpenCode for
  a limited time. Its provider follows a zero-retention policy and does not
  use your data for model training."
- Console models, Seaglass: "Seaglass Alpha Free is a stealth model that’s
  free on OpenCode for a limited time. The team is using this time to collect
  feedback and improve the model." and, under Privacy, "Seaglass Alpha Free:
  During its free period, collected data is retained and used to improve the
  model."

## Unknowns

- Account type (unpaid or paid) for each OpenCode use, and the terms revision
  in force on each date of use (2026-11-28 to 2026-12-03).
- The upstream host and terms for `deepseek-v4.1-flash-free` behind OpenCode.
  DeepSeek's own public terms are captured separately in
  [`../opencode-deepseek/INTAKE.md`](../opencode-deepseek/INTAKE.md) as
  candidates only; their applicability through OpenCode is unknown.
- The upstream host and model-specific terms for `opencode/hy4-flash-free`
  `opencode/nemotron-3.5-super-vl-free`, and `opencode/mimo-v2.6-flash-free`
  are unverified.
- The maker of Seaglass Alpha (a stealth model) and of Particle-1, and any
  terms of those makers.
- For `opencode-zai-glm` and `opencode-stepfun`, OpenCode is the harness; the
  model provider's own terms govern the model use (Z.ai and StepFun intakes).

## Status

**COMPATIBLE-WITH-CONDITIONS** for every route above under the owner's
2026-12-04 direction. Documents are captured; account applicability and legal
compatibility are not verified. No individual owner disposition is
outstanding, and actual notice/review gates remain (see
[`../../OPEN_ITEMS.md`](../../OPEN_ITEMS.md)).
