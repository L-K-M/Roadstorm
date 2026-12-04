# Provider-terms intake: Devin (Cognition) routes

| Route | What it did | Model | Evidence |
| --- | --- | --- | --- |
| `devin-cli` | Plan review; bounded implementation workers on 2026-11-28 (calibration physics bridge, frame repairs, road-source repairs, sweeper follow-ups), several integrated after timeouts | `swe-2-1-max` (review); "Devin SWE-2.1 Max" (workers) | `review/973757bc-…`; `docs/IMPLEMENTATION_LOG.md` 2026-11-28 entries, for example the frame repair pushed as `ee44a11` |
| `devin-github-pr` | Authored PR #1 ("Add standard repository entry points"), merged as `414a7d3`, which added `AGENTS.md`, `CLAUDE.md`, `.github/workflows/zai-code-review.yml`, `scripts/build.sh` and related files | not recorded | Commit message "Generated with [Devin](https://devin.ai)" and a `devin-ai-integration[bot]` co-author trailer |

Prepared 2026-12-03 by job J30 from source `d508477`. No Devin or Cognition
account, plan or credential was inspected. Whether the CLI and the PR route
used the same account, and which plan, is **not recorded**.

## Retrieval evidence

Values repeated in [`CAPTURES.json`](CAPTURES.json). `https://devin.ai/terms-of-service`
returned HTTP 404 on 2026-12-03; `https://cognition.ai/terms-of-service`
redirected to the platform terms captured below.

| Final URL | Retrieved (UTC) | HTTP / bytes | Server headers | Raw snapshot, SHA-256 | Derived text, SHA-256 |
| --- | --- | --- | --- | --- | --- |
| https://cognition.com/legal/platform-terms-of-service | 20261203T155621Z | 200 / 203635 | Thu, 03 Dec 2026 15:56:21 GMT; ETag `"f0e2b4e1c8d635d5dd15788f535d26d8"` | `platform-terms-of-service.20261203T155621Z.html` `e80651a752e18c590fa58562fe9a37034213e11520dd8195bde11ebaf26e598b` | `platform-terms-of-service.20261203T155621Z.txt` `d85e5655b24d9e4cc1dd545fa9c63d3ff0c42e2b55c5629ba39b563afa13dc65` |
| https://cognition.com/legal/acceptable-use-policy | 20261203T155621Z | 200 / 141541 | Thu, 03 Dec 2026 15:56:21 GMT; ETag `"125470345be146e0376a6bf4fec22226"` | `acceptable-use-policy.20261203T155621Z.html` `3729ce4d245881b33ef3f157034ed9f07beb10ef8b88b838ab868da329df8477` | `acceptable-use-policy.20261203T155621Z.txt` `5ef0fc422ef5a6e4b8eecbbcc883c2b5bfe3adabfddfa0049c8e4cfbfcf8ee0d` |

## Document identity (as printed)

- **Platform Terms of Service**: "Last updated: November 16, 2026"; the page
  links a previous version. The revision in force on 2026-11-27/28 was not
  captured.
- **Acceptable Use Policy**: "Last updated: June 30, 2026".
- The legal index also lists separate enterprise terms, which were not
  captured.

## Clause noted (verbatim, platform terms 3.1)

"Cognition assigns to you all right, title, and interest in Output. You own
all right, title, and interest, including all intellectual property rights,
in and to Customer Data, including Outputs to the fullest extent permitted by
applicable law."

## Status

**COMPATIBLE-WITH-CONDITIONS** for both routes under the owner's 2026-12-04
direction. Both authored committed material (implementation code, repository
entry points and workflow files). Account and terms facts remain unverified;
no individual approval is outstanding (OI-13).
