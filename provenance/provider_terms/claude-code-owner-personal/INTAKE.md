# Provider-terms intake: `claude-code-owner-personal`

Route: Claude Code sessions and Claude Code workflow subagents, model
`claude-opus-5-5`, running on the owner's personal Claude account. Recorded
use from 2026-12-03: the coordinator lease since 14:36 UTC (run `ab3613a4`),
the M4B v2 recheck review
[`m4b-v2-recheck-claude-opus-5-5-cdfa93f.md`](../../../review/implementation/m4b-v2-recheck-claude-opus-5-5-cdfa93f.md),
the coordinator commits `cdfa93f`, `3e3061f` and `d508477` (each carries a
`Co-Authored-By: Claude Opus 5.5` trailer; `cdfa93f` integrates repairs by
M4B workers `8a2f6e6e`, `ebf1efff` and `3d66ea1e`, whose own route is not
recorded in the repository), and the wave-1 implementation workers named in
the [`docs/STATUS.md`](../../../docs/STATUS.md) 2026-12-03 takeover entry
(including job J30, which wrote this file).

Prepared 2026-12-03 by job J30 from source `d508477`. The account
description ("owner's personal Claude account") comes from the coordinator's
ruling in `docs/STATUS.md` and the J30 task text. No credential, account
setting, plan page or private identifier was inspected. The plan tier and
region of that account are **not recorded** anywhere in the repository.

## Retrieval evidence

Plain HTTPS GET (`curl -sS -L --max-time 120`, generic user agent, no
cookies). Machine-readable log with the same values:
[`CAPTURES.json`](CAPTURES.json). Derived text comes from
[`../../tools/html_to_text.py`](../../tools/html_to_text.py) and is a
convenience copy; the raw file and its SHA-256 are the captured artifact.

| Final URL | Retrieved (UTC) | HTTP / bytes | Server headers | Raw snapshot, SHA-256 | Derived text, SHA-256 |
| --- | --- | --- | --- | --- | --- |
| https://www.anthropic.com/legal/consumer-terms | 20261203T155617Z | 200 / 601010 | Thu, 03 Dec 2026 15:56:17 GMT; no ETag or Last-Modified sent | `consumer-terms.20261203T155617Z.html` `7165c01043d4c133737a0c81184c4ccbab1f70242a89b9f4e78c59fcdffcbc4d` | `consumer-terms.20261203T155617Z.txt` `fd6b1ecc84f2aff31a82a3bfffc705e99c2daab3379e37d452f812f0ad815d4a` |
| https://www.anthropic.com/legal/aup | 20261203T155617Z | 200 / 991984 | Thu, 03 Dec 2026 15:56:18 GMT; no ETag or Last-Modified sent | `aup.20261203T155617Z.html` `5e2f6c077a91a1e07b298d84dd942f563fce351d18a98c1183fa9e14738d159c` | `aup.20261203T155617Z.txt` `899eb6214af62387ffe8e44dfa86c05e134f8da3a87a0762f4a136a209e6ddfc` |
| https://code.claude.com/docs/en/legal-and-compliance.md | 20261203T155618Z | 200 / 7142 | Thu, 03 Dec 2026 15:56:18 GMT; Last-Modified Thu, 03 Dec 2026 13:46:37 GMT | `code-legal-and-compliance.20261203T155618Z.md` `1a7c59468a71304f19e6ce74c8d23b7d71382b81daa5d1c7afe524cc644d6e16` | n/a (official Markdown) |

Comparison with the 2026-11-27 captures in
[`../claude-code-opus/`](../claude-code-opus/INTAKE.md): the raw HTML bytes
differ, but `html_to_text.py` applied to both the 2026-11-27 and 2026-12-03
raw Consumer Terms and Usage Policy files gives byte-identical text
(SHA-256 `fd6b1ecc…` and `899eb621…`). The Claude Code legal page Markdown is
byte-identical to the 2026-11-27 copy. The page wording therefore did not
change between the two captures; the clause analysis in the
`claude-code-opus` intake applies to these captures too.

## Document identity (as printed)

- **Consumer Terms of Service**: "Effective Oct 8, 2025", Type "Terms",
  Audience "Individual". It states: "These Terms apply to you if you are a
  consumer who is resident in the European Economic Area or Switzerland."
- **Usage Policy**: "Effective Nov 12, 2026", Type "Policy".
- **Claude Code Docs, Legal and compliance**: maps Claude Code use to the
  "Commercial Terms of Service - for Team, Enterprise, and Claude API users"
  and the "Consumer Terms of Service - for Free, Pro, Max, and Ultra users".

## Clauses that bear on this route (verbatim)

- Consumer Terms, Inputs and Outputs: "As between you and Anthropic, and to
  the extent permitted by applicable law, you retain any right, title, and
  interest that you have in such Inputs. Subject to your compliance with our
  Terms, we assign to you all our right, title, and interest (if any) in
  Outputs."
- Consumer Terms: "Non-commercial use only. You agree that you will not use
  our Services for any commercial or business purposes and we and our
  Providers have no liability to you for any loss of profit, loss of business,
  business interruption, or loss of business opportunity."
- Claude Code legal page: "Claude Code usage is subject to the Anthropic
  Usage Policy. Advertised usage limits for Pro, Max, and Ultra plans assume
  ordinary, individual usage of Claude Code and the Agent SDK."

The training/improvement default, the opt-out and its carve-outs, and the
context-specific AI-disclosure duties are quoted in the `claude-code-opus`
intake and were unchanged at this capture.

## Unknowns

- **Plan tier and region.** "Personal account" does not say whether the plan
  is Free, Pro, Max or Ultra (Consumer Terms) or an organization plan
  (Commercial Terms), nor whether the account holder is covered by the
  EEA/Switzerland consumer version captured here. No other regional consumer
  terms page was located.
- **Commercial-use condition.** Whether the consumer non-commercial clause
  applies to work on this public-domain-intended project is an owner/legal
  question. This record does not answer it.
- **Workflow-subagent usage.** Whether parallel workflow subagents count as
  "ordinary, individual usage" under the plan's advertised limits is not
  determined here.
- **Relationship to `claude-code-opus`.** The 2026-11-27/28 first-party Claude
  Code reviews did not record their account. Whether they used the same
  account is unknown, so the two routes stay separate.
- **Model version.** `claude-opus-5-5` is the runtime-reported model ID.

## Status

**UNKNOWN/BLOCKING.** Public terms are captured; account applicability and
dedication compatibility are not resolved. Material authored through this
route (including this file and the rest of job J30) must not ship as cleared
project material until the owner records a disposition (see
[`../../OPEN_ITEMS.md`](../../OPEN_ITEMS.md) OI-13 and the owner questions
there).
