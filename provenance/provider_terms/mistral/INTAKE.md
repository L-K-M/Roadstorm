# Provider-terms intake: Mistral routes

| Route | Harness | Model | Recorded use |
| --- | --- | --- | --- |
| `pi-mistral` | Pi (exact Pi provider ID not recorded) | `mistral-large-4` | Plan review `84f146b5` (2026-11-26) |
| `vibe-mistral` | Mistral Vibe CLI | `mistral-large-4`; one recheck reports `mistral-large-4-0-3` | Four checkpoint reviews (2026-12-01 and 2026-12-03) |
| `vibe-zai-glm` | Mistral Vibe CLI through the Mistral allocation | `zai-glm-5-3-flash` | Impact runner and response-witness rechecks (2026-12-04); account facts unverified |

No Mistral route is recorded as authoring committed implementation code or
assets. Prepared 2026-12-03 by job J30 from source `d508477`. No account,
plan or credential was inspected; whether the Vibe sessions used a consumer
or commercial account is **not recorded**.

## Retrieval evidence

Values repeated in [`CAPTURES.json`](CAPTURES.json). The legal center also
lists data-processing, connectors, partner and switching terms, which were not
captured.

| Final URL | Retrieved (UTC) | HTTP / bytes | Server headers | Raw snapshot, SHA-256 | Derived text, SHA-256 |
| --- | --- | --- | --- | --- | --- |
| https://legal.mistral.ai/terms/commercial-terms-of-service/ | 20261203T155619Z | 200 / 240521 | Thu, 03 Dec 2026 15:56:19 GMT; ETag `"117aad626b7a56294a7c5a119a345292-ssl"` | `commercial-terms-of-service.20261203T155619Z.html` `23e242769e8bc1cfe2cfbe6b482455794194065c9603bfdd48f58d8fe7ea621c` | `commercial-terms-of-service.20261203T155619Z.txt` `e6a51854c0b8fac896aa118aa2feadb91f3d1025544198f85994d737d070a8dc` |
| https://legal.mistral.ai/terms/eu-consumers-terms-of-service/ | 20261203T155619Z | 200 / 1537678 | Thu, 03 Dec 2026 15:56:20 GMT; ETag `"2e5cfb7bf32511447ef5fa5f28f71ae8-ssl"` | `eu-consumers-terms-of-service.20261203T155619Z.html` `b7ac423c4ad7825722704d0f2ee6872440362a9638767db36652b07a911628eb` | `eu-consumers-terms-of-service.20261203T155619Z.txt` `bf7c6483470e86ce2b21068dcda000093c192916c0c834c940ee458d211e5649` |
| https://legal.mistral.ai/terms/row-consumer-terms/ | 20261203T155620Z | 200 / 247330 | Thu, 03 Dec 2026 15:56:20 GMT; ETag `"c0e4ec280553c509cb8affe8ac5f483c-ssl"` | `row-consumer-terms.20261203T155620Z.html` `b3cd464ceb6b5400dc4d493207b6cf078e84f6637b4dbf788adf1c062e01891e` | `row-consumer-terms.20261203T155620Z.txt` `b2b295e142e173594760946e7337753d4d1827a73e33c199754b04c8ab8f548a` |
| https://legal.mistral.ai/terms/usage-policy/ | 20261203T155621Z | 200 / 383257 | Thu, 03 Dec 2026 15:56:21 GMT; ETag `"4fa0e63f2feb4079034155b7b9dc2837-ssl"` | `usage-policy.20261203T155621Z.html` `8065398196f3ccc00a8da2f15a1f38f17734ec92cb43675232dd725285473565` | `usage-policy.20261203T155621Z.txt` `be43cd43fd5a24a1306e5206d1b3fc1d0b954a7a36a7edbef7cd2608b1e3e724` |

## Document identity (as printed)

- **Commercial Terms of Service**: "Effective: September 25, 2026"; states it
  governs "Mistral AI Studio, Vibe, and the other websites, products,
  software, services, and technologies" used by an organization.
- **Terms of Service for consumers in the European Economic Area**:
  "Effective: October 8, 2026".
- **Terms of Service for consumers outside of the European Economic Area**:
  "Effective: October 12, 2026".
- **Usage Policy**: "Effective: June 11, 2026".

## Clause noted (verbatim, both consumer versions)

"As between you and Mistral AI, you own all rights to your Outputs, but
please be aware that they may sometimes be inaccurate. Always check
information before using your Outputs."

The commercial terms' output and data clauses were captured but not
summarized here.

## Unknowns

- Account type (consumer EEA, consumer outside the EEA, or commercial) for the
  Vibe and Pi sessions, and the exact Pi provider behind `pi-mistral`.
- The terms revision in force on each date of use.

## Status

**COMPATIBLE-WITH-CONDITIONS** for both routes under the owner's 2026-12-04
direction. Their output remains review evidence, not candidate approval or an
expanded public-domain claim (OI-12). Account and terms facts remain unverified.

On 2026-12-08 the coordinator used `mistral-medium-3.5` through Vibe
for an independent checkpoint review. The account and agreement facts
listed above remain open.
[Checkpoint record](../../../docs/evidence/jolt-timing-notices-20261208.md).
