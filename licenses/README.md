# Roadstorm Racer! license scope and notices

Initial M0.3 inventory, prepared 2026-11-26 from input revision
`0ea596a4fa85ade19375e130313f020ed6010619`; revised 2026-11-26 by audit job
`a67680d9-2923-4992-a350-5804f0fcc193` (StepFun `step-5-preview` through Pi),
which aligned the authority-basis statements with the plan's standing-record
requirement. Reconciled 2026-11-27 by job
`42e44973-c074-4141-aac7-9e7f0524a9e1` (StepFun 5 Preview through Pi): the
external-input scope wording is aligned to the open CC0-boundary policy
question (OI-07), and the CC0 legal-code evidence gap is noted. Reconciled
2026-11-28 by the OI-02/OI-03 disposition (work item
`oi-02-03-resolution-stepfun-20261128`): both LLM authoring routes are
`COMPATIBLE-WITH-CONDITIONS` in the provider-terms register, and the
AI-labeling duties those terms impose are fulfilled by the notices recorded in
this file
([evidence record](../docs/evidence/oi-02-03-resolution-20261128.md)).
Reconciled 2026-12-03 by job J30 (Claude Code, `claude-opus-5-5`, owner's
personal Claude account): further authoring routes were registered, the notice
status below reflects the per-platform selection work and its residue (OI-04,
OI-10), and the learning and font tooling are recorded in the dependency
inventory ([evidence](../docs/evidence/wave1-j30-20261203.md)). Reconciled
2026-12-04 after owner direction: all 24 identified routes are
`COMPATIBLE-WITH-CONDITIONS`, with no individual route approvals outstanding.
This is a project rights document, not legal advice. Actual third-party notice
duties and all review, visual, audio and release gates remain unchanged. Open
and unverified items are consolidated in
[`provenance/OPEN_ITEMS.md`](../provenance/OPEN_ITEMS.md).

## Scope rule

License by **material purpose** with explicit manifest scope, never by a
blanket folder rule and never by describing an exported executable as wholly
public domain. Third-party material keeps its own terms wherever it is located.

| Material | Treatment |
| --- | --- |
| Original code, tools, tests, text definitions, documentation | Unlicense, retaining the existing root [`LICENSE`](../LICENSE) verbatim |
| Original meshes, materials, textures, UI art, font glyphs, music, effects | CC0-1.0, with editable sources/recipes retained |
| Original learned rival weights and authored training datasets | CC0-1.0 to the extent applicable rights exist, with model/data provenance |
| Godot runtime and bundled components | Their original MIT/Expat and component licenses; exact required notices retained |
| Development tools/libraries | Their original licenses, recorded separately; notices included when redistributing relevant code/binaries |
| Exceptional external creative input | Only verified item-level CC0 is stated as compatible by the asset policy; whether any other terms can be admitted via an explicit scope decision is an unresolved policy question (OI-07) |

### Explicit overrides

These resolve ambiguities between executable and creative material:

- Executable generators, tests, schemas, and game/event definitions remain
  **Unlicense** even when they live beside creative assets.
- Original editable scores, glyph/mesh artwork sources, their creative
  outputs, trained weights, and authored datasets use **CC0-1.0**.
- Third-party notices and marks retain their own terms wherever located. They
  are not re-licensed by this document or by the project's Unlicense/CC0
  dedications.

## Unlicense preservation

The root [`LICENSE`](../LICENSE) is retained unchanged and continues to govern
original software, scripts, structured definitions, and documentation. Its
SHA-256 at preparation was:

```text
6b0382b16279f26ff69014300541967a356a666eb0b91b422f6862f6b7dad17e  LICENSE
```

Do not replace, edit, or supersede it. `git diff -- LICENSE` is empty relative
to input revision `0ea596a4`. It is the project's software public-domain
dedication for material a contributor is authorized to dedicate; it is not a
grant of third-party component rights and it is not itself the dedication
authority record for agent-produced output. That standing owner/operator basis
is recorded in
[`provenance/OWNER_AUTHORITY.md`](../provenance/OWNER_AUTHORITY.md).

## CC0 asset notice

For original Roadstorm Racer! game art, audio, learned model weights, and
authored datasets, the intended treatment is:

> To the extent that applicable rights exist and can be waived, the
> contributor(s) who control them dedicate the original game art, audio,
> learned model artifacts, and authored datasets to the public domain under
> the Creative Commons CC0 1.0 Universal Public Domain Dedication,
> <https://creativecommons.org/publicdomain/zero/1.0/>. This dedication covers
> only rights the dedicator controls. It is not a warranty of originality or
> freedom from third-party claims, and it does not resolve trademark, privacy,
> or publicity rights.

A verbatim copy of the official CC0 1.0 legal code retrieved 2026-11-26 is
stored at [`licenses/CC0-1.0-legalcode.txt`](CC0-1.0-legalcode.txt):

```text
a2010f343487d3f7618affe54f789f5487602331c0a8d03f49e9a7c547cf0499  licenses/CC0-1.0-legalcode.txt
```

Evidence note: the retrieval date and SHA-256 are recorded (the M0.3 task
record logs a `curl` of the official CC0 legal-code text on 2026-11-26), but
unlike the provider-terms snapshots this file retains no URL, HTTP status,
byte count, or `ETag`/`Date` metadata. That evidence-completeness gap is noted
here rather than back-filled; no network retrieval was performed during this
reconciliation.

The full deed is <https://creativecommons.org/publicdomain/zero/1.0/deed>.
CC0 dedication requires an authorized affirmer/contributor; AI generation
alone does not establish copyrightability, originality, or dedication
authority. Where no copyright arises, record that legal-basis assessment
without inventing ownership.

## AI-generated content labeling

The provider terms for the two observed LLM authoring routes impose
AI-labeling duties when generated content is distributed. Those duties are
fulfilled in this project's shipped notices as follows.

Explicit labeling: the root [`README.md`](../README.md) carries the standing
disclosure at the top of the file:

> LLM disclosure: This codebase was written with substantial help from large
> language models: AI coding agents working from the [`AGENTS.md`](AGENTS.md)
> brief in this repo.

Implicit labeling: any explicit or implicit identifiers (metadata identifiers,
digital watermarks) embedded in generated content by a provider are kept
intact in project material and notices; they are not altered, removed, erased,
or covered.

The exact provider clauses, quoted verbatim from the captured snapshots
([`provenance/provider_terms/pi-longcat/`](../provenance/provider_terms/pi-longcat/)
and
[`provenance/provider_terms/pi-stepfun/`](../provenance/provider_terms/pi-stepfun/)),
are:

- LongCat AI Platform Terms of Use §3.3 (AI Content Labeling Obligations),
  captured 2026-11-26. The clause requires the developer to comply with
  AI-generated-content laws "including but not limited to":

  > Implementing appropriate labeling of AI-generated content when distributing
  > or disseminating it externally;
  >
  > Not altering, removing, erasing, or covering any explicit or implicit
  > identifiers (including metadata identifiers and digital watermarks)
  > embedded in AI-generated content by the Platform;
  >
  > Requiring your end users not to alter or conceal labeling information.

- StepFun开放平台用户协议 (Open Platform User Agreement) §2.2.4, stated
  effective 2026-04-08, captured 2026-11-26:

  > 我们会根据《人工智能生成合成内容标识办法》及配套标准等监管规定，对AI生成合成的内容添加显式标识，并在生成合成内容的文件元数据中添加隐式标识。标识的具体样式和添加方式，根据产品场景有所不同。其中，显式标识的具体标识方法和样式例如在产品交互场景界面底部等适当位置或展示内容附近显示“AI生成”或类似提示文字。用户通过互联网传播相关内容时，应保持标识的准确性、完整性，任何组织和个人不得恶意删除、篡改、伪造、隐匿相关内容标识。

  The user-facing duty is the final sentence: when disseminating related
  content via the internet, keep the labels accurate and complete, and do not
  maliciously delete, alter, forge, or conceal the content labels. That
  sentence is quoted above verbatim; the gloss is the recorder's paraphrase,
  not an official translation.

- StepFun《开放平台管理规则及公约》(Open Platform Management Rules and
  Convention, incorporated by the user agreement), captured 2026-11-27:

  > （二）您在使用本服务过程中，不得采用任何技术手段删除、篡改、隐匿生成内容中的标识。

  Gloss (recorder's paraphrase, not an official translation): when using the
  service you must not use any technical means to delete, alter, or conceal
  the labels in generated content.

This note records fulfillment of the labeling duty under the 2026-11-28
`COMPATIBLE-WITH-CONDITIONS` disposition of OI-02/OI-03
([evidence record](../docs/evidence/oi-02-03-resolution-20261128.md)). It is
not a provider waiver and not a legal determination that the provider-term
restrictions do not apply.

The quoted fulfillment record covers `pi-longcat` and `pi-stepfun`. Other
identified routes are `COMPATIBLE-WITH-CONDITIONS` under the owner's
2026-12-04 direction, which does not require individual approvals and does not
waive actual notice duties. Their captured labeling clauses remain applicable
evidence where established, and this reconciliation does not certify legal
sufficiency for every route. One example: the captured Z.ai Terms of Use say
"AI-generated Outputs shall be prominently marked at reasonable locations to
indicate that it is generated by AI" and forbid removing AI identifiers added
by Z.ai ([intake](../provenance/provider_terms/zai/INTAKE.md)). Keep the standing
disclosure and provider-embedded identifiers intact; assess an actual
applicable duty on its evidence rather than inventing a new consent gate.

## Third-party notices

### Godot Engine and export templates

The project pins Godot 4.7.2 Standard in PLAN M0.1. The observed host runtime
is:

- `godot --version`: `4.7.2.stable.official.ed1daf0bf`
- Matching upstream tag commit:
  `ed1daf0bf001b61586d9930840f2f1394092c079` (`refs/tags/4.7.2-stable`)
- Editor binary SHA-256:
  `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`
- Export templates present locally: `4.7.2.stable` (macOS `.zip`, Windows
  x86-64 `.exe`, Linux x86-64, plus debug variants)

Extracted at that pinned commit and stored here:

- [`GODOT-LICENSE-MIT.txt`](GODOT-LICENSE-MIT.txt) — engine MIT/Expat license;
  SHA-256 `b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80`.
- [`GODOT-COPYRIGHT-INVENTORY.txt`](GODOT-COPYRIGHT-INVENTORY.txt) — the
  engine's exhaustive copyright/license inventory and bundled license texts;
  SHA-256 `cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d`.

Status: **initial extraction complete; separate notice-copy residue closed;
per-build/package selection remains open.** The 69 component/font/mark records
that lacked a separate copy now have verbatim legal-text files under
[`licenses/notices/`](notices/), with source line ranges and hashes in
[`licenses/notices/index.json`](notices/index.json). The existing
[`GODOT-LICENSE-MIT.txt`](GODOT-LICENSE-MIT.txt) remains the Expat notice.
This closes the missing-copy residue only. The inventory documents the source
tree at the pinned commit, including components that may be excluded from a
particular export template or platform. M8.6/T15 must still reconcile the exact
contents and notice selection of each shipped package; M9.1 must still build
the offline Licenses screen. OI-04 and OI-10 are therefore not fully closed.

Update 2026-12-03: `tools/export_notices/` now selects 26 notice files per
platform (all 23 platform records, the engine Expat text, and the project
Unlicense and CC0 texts) and stages them beside each exported artifact
([evidence](../docs/evidence/export-notice-selection-20261203.md)). The staged
files are outside the `.pck`. As a result the in-game Licenses screen would
show its documents as missing in an exported build, and hosted CI export
artifacts carry no notices
([state review](../docs/evidence/state-review-20261203.md)). Which components
and embedded fonts each template actually links or ships is still not
established from package contents. The current residues are listed under
OI-04 and OI-10 in [`provenance/OPEN_ITEMS.md`](../provenance/OPEN_ITEMS.md).

Notable inventory entries that affect release handling:

- Godot's `misc/logo/*` marks are **CC-BY-4.0**, not CC0 and not part of the
  original-asset claim. Do not ship or display a Godot logo unless the press-kit
  use and attribution evidence is recorded.
- Engine-bundled fonts include Apache-2.0 (`Droid Sans`) and OFL-1.1 (`Inter`,
  `JetBrains Mono`, `Noto Sans`, `Open Sans`, `Vazirmatn`). An original UI font
  does not remove engine-bundled font data; applicable font notices must ship
  if that data is exported.

### Development tools

Python, Git, ffmpeg, the host compiler, the development-only learning
toolchain (PyTorch, Stable Baselines3, Gymnasium, NumPy and their locked
dependencies) and the font tooling (fontTools, Pillow) are development/test
infrastructure, not original project material and not distribution
dependencies.
Their versions, license classifications, notice locations, and open gaps are
in [`provenance/DEPENDENCIES.md`](../provenance/DEPENDENCIES.md).

### External creative inputs

None are currently selected. The candidate sources listed in
[`docs/ASSET_PRODUCTION.md`](../docs/ASSET_PRODUCTION.md) are candidates only,
not adopted dependencies. Any future external creative input requires verified
item-level CC0 evidence and a manifest record before inclusion; whether the
asset policy can ever admit non-CC0 terms via an explicit scope decision is an
unresolved policy question (OI-07), not settled here.

## Evidence requirements

Every project-authored work item must carry enough provenance to connect the
output to its source recipe, authoring route, and rights basis. Required fields
and record conventions are in
[`provenance/MANIFEST_CONTRACT.md`](../provenance/MANIFEST_CONTRACT.md).

Never set missing facts to an invented author, model, rights holder, or
signature. Unknown legal origin blocks shipping affected material even when
nonlegal authoring metadata is incomplete. Provider/account terms and the
standing owner/contributor authority basis are registered separately in
[`provenance/PROVIDER_TERMS.md`](../provenance/PROVIDER_TERMS.md) and
[`provenance/OWNER_AUTHORITY.md`](../provenance/OWNER_AUTHORITY.md); the
standing authority basis is recorded, and all 24 identified routes are
`COMPATIBLE-WITH-CONDITIONS` under the 2026-12-04 owner direction. OI-02/OI-03
retain their 2026-11-28 conditions. Exact account and accepted-revision facts
remain unverified (OI-01 residue); this is not a pending route-approval gate.

## Release description

Use this statement and do not expand it:

> “Original Roadstorm Racer! source is released under the Unlicense. Original
> game art, audio, and learned model artifacts are dedicated under CC0. Engine
> and dependency notices are included separately.”

## Offline Licenses screen

The later in-game Licenses screen (M6.5/M9.1) must work offline and include the
original-project statement, the CC0 notice, the pinned Godot notice, and the
relevant dependency texts. That screen is not built yet; these files are the
source material for it.

## Status

Initial M0.3 inventory: original scope documented, Godot notices extracted,
Unlicense preserved. This is not license acceptance or closing of M0.3. See
[`provenance/OPEN_ITEMS.md`](../provenance/OPEN_ITEMS.md) for the remaining
open items: OI-02/OI-03 retain their `COMPATIBLE-WITH-CONDITIONS` record
(2026-11-28), and all identified routes are accepted with conditions under the
2026-12-04 owner direction. OI-12 and OI-13 route acceptance are closed;
unknown-route attribution and account/legal evidence remain unverified.
Per-build notices, tool notices, training-stack evidence, screening and all
review/quality gates remain open as recorded.
