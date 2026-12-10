# Roadstorm Racer! licenses and notices

This is a project rights summary, not legal advice.

## Original work

| Material | License |
| --- | --- |
| Code, scripts, tests, tools, game data and documentation | Unlicense ([`../LICENSE`](../LICENSE)) |
| Art, audio, the UI font (`assets/fonts/roadstorm_ui.ttf`) and the icon | CC0-1.0 ([`CC0-1.0-legalcode.txt`](CC0-1.0-legalcode.txt)) |

All geometry is generated in code; the scenery, cars and roads have no
external art. Music and engine loops in `assets/audio` and the UI font were
produced by project scripts; effects are synthesised at runtime
(`src/audio/synth.gd`). No third-party creative assets are included.

To the extent that applicable rights exist and can be waived, the
contributors who control them dedicate the original art, audio and font to
the public domain under CC0-1.0.

## Third-party notices

Godot and its bundled components keep their own licenses:

- [`GODOT-LICENSE-MIT.txt`](GODOT-LICENSE-MIT.txt): the engine license.
- [`GODOT-COPYRIGHT-INVENTORY.txt`](GODOT-COPYRIGHT-INVENTORY.txt): the
  engine's copyright inventory for 4.7.2.
- [`notices/`](notices/): per-platform copies of the component, font and
  mark notices for macOS, Windows x86-64 and Linux x86-64
  ([index](notices/index.json)).

The export presets pack `LICENSE` and these files into every package, and
CI copies `licenses/` next to the packages it builds. The selection of
notices per package was reconciled against a bounded candidate set; it is
not a proof that every listed component is linked into every package.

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

The exact provider clauses, quoted verbatim from snapshots captured during
earlier development (kept in the repository history before commit
`1427c33` under `provenance/provider_terms/`), are:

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

This rebuild was written with Claude Code (Anthropic) and one helper route,
Devin SWE-2.1 (Cognition), which drafted `src/track/props_extra.gd`. Keep
the standing disclosure and any provider-embedded identifiers intact.
