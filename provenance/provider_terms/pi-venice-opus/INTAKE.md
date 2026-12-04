# Provider-terms intake: `pi-venice-opus`

Route: Claude Opus 5.5 (`claude-opus-5-5`) through the Venice API (Pi
provider `venice`). Recorded use: 13 checkpoint and recheck reports between
2026-11-26 and 2026-11-28 (attributed by
[`../../tools/check_route_register.py`](../../tools/check_route_register.py)).
Several reports note that Venice forwards requests to a third-party host. The
owner's standing note of 2026-11-28 (recorded in
[`m012-checkpoint-candidate-90a753d-20261128.md`](../../../docs/evidence/m012-checkpoint-candidate-90a753d-20261128.md))
forbids Anthropic models on the Venice account, so this route is closed for
new work.

Prepared 2026-12-03 by job J30 from source `d508477`. No account, balance or
credential was inspected.

## Retrieval evidence

Values repeated in [`CAPTURES.json`](CAPTURES.json).

| Final URL | Retrieved (UTC) | HTTP / bytes | Server headers | Raw snapshot, SHA-256 | Derived text, SHA-256 |
| --- | --- | --- | --- | --- | --- |
| https://venice.ai/legal/tos | 20261203T155621Z | 200 / 216381 | Thu, 03 Dec 2026 15:56:21 GMT; no ETag or Last-Modified sent | `tos.20261203T155621Z.html` `68e16ad82a18cd18bd9312f5ee2af601e9d210198a3a0d25b00c3eed4507ffb7` | `tos.20261203T155621Z.txt` `f6f461409897bb774375869a789646f5d5ba2d623ade43cead069e3bc929fd9f` |

## Document identity (as printed)

- **Venice Terms of Service**: "Last updated: November 15, 2026". This is a
  later revision than any date on which the route was used; the revision in
  force on 2026-11-26 to 2026-11-28 was not captured.

## Clauses noted (verbatim)

- "Output is generated and provided by the third-party providers of the
  applicable AI model, and not Venice.ai, and Venice.ai shall have no
  responsibility for any Inputs or Outputs, whether or not submitted,
  generated, provided, offered, or otherwise made available via the Service."
- "10.3 You agree to ensure that your use of the Service, including Inputs and
  implementation of Outputs, will not breach or violate any applicable
  Third-Party LLM Provider terms and policies, including without limitation
  the policies of the Third-Party LLM Providers listed at
  https://venice.ai/models (as updated from time to time)."

Because the model is Anthropic's, Anthropic's policies are among the
third-party provider terms this clause points to; the Anthropic captures are
in [`../claude-code-owner-personal/`](../claude-code-owner-personal/INTAKE.md).

## Status

**COMPATIBLE-WITH-CONDITIONS** under the owner's 2026-12-04 direction. The
route's output remains review evidence, not candidate approval (OI-12). The
Venice terms revision in force at the time of use is unknown. The earlier
closure for new Anthropic-on-Venice work is unchanged.
