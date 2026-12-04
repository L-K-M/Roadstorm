# Provider-terms intake: `opencode-deepseek` (candidate upstream documents)

Route: `opencode/deepseek-v4.1-flash-free` through OpenCode. Recorded use:

- authoring of the engine-family loop candidates (asset
  `audio.engine_family_loops_candidate_01`, job `ff26a92c`, commit `1c3b9a6`,
  evidence [`engine-family-loops-20261203.md`](../../../docs/evidence/engine-family-loops-20261203.md));
- the M5 checkpoint review
  [`m5-checkpoint-9b91df4-deepseek-eb250f44.md`](../../../review/implementation/m5-checkpoint-9b91df4-deepseek-eb250f44.md).

The service that actually served these requests is OpenCode; its terms are in
[`../opencode/INTAKE.md`](../opencode/INTAKE.md). The documents below are
DeepSeek's own public terms. They are captured as **candidates**: whether
they govern a DeepSeek model served through OpenCode's free tier is unknown.

Prepared 2026-12-03 by job J30 from source `d508477`. No account or
credential was inspected.

## Retrieval evidence

Values repeated in [`CAPTURES.json`](CAPTURES.json).

| Final URL | Retrieved (UTC) | HTTP / bytes | Server headers | Raw snapshot, SHA-256 | Derived text, SHA-256 |
| --- | --- | --- | --- | --- | --- |
| https://cdn.deepseek.com/policies/en-US/deepseek-open-platform-terms-of-service.html | 20261203T155618Z | 200 / 33904 | Thu, 03 Dec 2026 15:56:18 GMT; ETag `"a4e0bb69a28f8e3920d6e3698452aebe"`; Last-Modified Wed, 15 Jul 2026 07:30:02 GMT | `deepseek-open-platform-terms.20261203T155618Z.html` `2b433c53cbac75491959025eba5a27908f9f1886352dce0a05f3d5a936d87790` | `deepseek-open-platform-terms.20261203T155618Z.txt` `f2da2e541e5c4f36d6b84cfc8282e56d1c36ff0905e2e6ad7033cfd3d5554388` |
| https://cdn.deepseek.com/policies/en-US/deepseek-terms-of-use.html | 20261203T155618Z | 200 / 39095 | Thu, 03 Dec 2026 15:56:18 GMT; ETag `"db8f81fdc9d85673d13ba4edae657368"`; Last-Modified Wed, 15 Jul 2026 07:30:02 GMT | `deepseek-terms-of-use.20261203T155618Z.html` `e5c52c238ff59a6d274cd66c449f939ba6bd3183fe7927397b595df02887a76d` | `deepseek-terms-of-use.20261203T155618Z.txt` `ef9e57397772df9ec8c388ecc7c21edf0ee09ab19285dca8784ebfd71f3644dd` |

## Document identity (as printed)

- **DeepSeek Open Platform Terms of Service**: "Effective date: April 29,
  2026".
- **DeepSeek Terms of Use**: "Last Update: March 27, 2026".

## Clause noted (verbatim, open-platform terms 4.2)

"(1) You retain any rights, title, and interests—if any—in the Inputs you
submit; (2) We assign any rights, title, and interests—if any—in the Outputs
of the Services to you; (3) You may apply the Inputs and Outputs of the
Services to a wide range of use cases, including personal use, academic
research, derivative product development, training other models (such as
model distillation), etc."

This clause is quoted because the engine loops are creative material. It
applies to DeepSeek's own open platform; it is not evidence about the OpenCode
free-tier route.

## Unknowns

- Who hosted `deepseek-v4.1-flash-free` for OpenCode, and under which terms.
- The OpenCode account type and terms revision on 2026-12-03.
- Exact account type and accepted terms revision.

## Status

**COMPATIBLE-WITH-CONDITIONS** under the owner's 2026-12-04 direction, which
specifically retains the DeepSeek/OpenCode engine sounds. No individual
approval is outstanding. `release_inclusion: false` remains until the actual
audio-review and release gates pass (OI-13 in
[`../../OPEN_ITEMS.md`](../../OPEN_ITEMS.md)).
