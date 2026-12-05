# Opt-in terrain-aware cosmetic debris

The development-only RaceWorld cosmetic controller can use the bounded static
Jolt surface sampler from physics ticks. Both the existing cosmetic damage
flag and a separate terrain flag must be enabled; both default to false. No
debris body, authoritative collision response, race rule or reward is added.

On an accepted hit the visual aligns to the static support normal, measures
its support extent in the final orientation, applies bounded bounce and
support-plane friction, and uses the accepted contact point for sliding-spark
origins. A no-hit continues ballistic motion; a refused query freezes motion
for that tick without accumulating hidden gravity. Queries are bounded, and
dynamic, animated and unsupported surfaces do not become a guessed floor. The
ray-only sampler cannot find a static surface behind a rejected hit. Spark
direction in this candidate used a world-horizontal approximation on banks;
the subsequent [banked-spark slice](banked-sparks-20261204.md) changes that
direction while leaving visual acceptance open.

## Validation

On a private archive of `e28932f` with final patch SHA-256
`12354ef89d35f88a267c72f8830dc9718df899599a09dd4b6ce879cc1ecccd58`, the
coordinator ran the pinned Godot editor and reproduced:

- The terrain lab with Jolt explicitly configured: 14 cases, 45 checks and
  zero failures. It covers inverted and tilted first landings, repeated banked
  contacts, support-plane friction, elevated roads, overpass transfer,
  refusal, pause and lifetime. The tested first-landing corner gap was about
  0.000000142 m. Earlier focused regressions exposed compounded slope rotation,
  world-axis friction and a 0.256 m first-landing gap before correction.
- The focused RaceWorld check: eight checks passed using a synthetic injected
  impact. It exercised 90 fixed ticks and sampled the baked static road. It
  is not, by itself, evidence of an organic collision.
- A separate coordinator fixture drove a Jolt car into a temporary wall,
  observed the front impact published and consumed, and followed the detached
  fragment to Riviera's baked `Road/Chunk_000/Collision_road` collider. The
  maintained fixture now passes nine checks and correlates the exact published
  event ID with consumption and detachment in the same tick. Disabling the wall
  produces the expected missing-impact and missing-debris failures, and clearing
  the event ID produces the expected correlation failure, without script errors.
  This is one controlled organic contact scenario, not general contact or gameplay acceptance.
- The existing headless cosmetic and spark labs passed 808 and 131 checks.
  A runner regression demonstrated that the previous terrain runner accepted
  a fake wrong-version engine; the corrected runner rejects it before scratch
  allocation. The version check does not replace publisher-digest validation.
- `scripts/build.sh -- --strict-warnings` passed from the fresh patched
  archive, including the engine checks and failure-exit controls. The private
  full-project import used for the separate RaceWorld fixture emitted two
  NUL-character parsing notices and a nested-project warning; the focused
  engine run itself reported no script errors.

## Reviews and limits

The [initial Mistral review](../../review/implementation/terrain-initial-mistral-20261204.md)
found the original focused lab did not explicitly select Jolt. A new assertion
failed on that stage and passed after the dedicated Jolt template was added.
Its claim that the spark pool advanced once per debris was rejected: the call
is outside the debris loop. The [GLM recheck](../../review/implementation/terrain-final-glm-20261204.md)
and [Mistral recheck](../../review/implementation/terrain-final-mistral-20261204.md)
both passed the corrected patch by static inspection and retained evidence;
neither independently reran the engine. The GLM report misidentified its model;
the recorded invocation and local session metadata identify the configured
`zai-glm-5-3-flash` route.

The maintained organic-contact fixture covers only one front-wall impact. Its
[original](../../review/implementation/organic-terrain-initial-mistral-20261205.md)
and [final](../../review/implementation/organic-terrain-final-mistral-20261205.md)
Mistral reviews were static; the coordinator added same-event correlation and
explicit Jolt checks after the original review. Independent GLM and Iceman
review attempts timed out without verdicts, and the user waived the unavailable
second review after alternative routes failed. The fixture and its fake-engine
controls passed on a fresh archive combining the final patch with `dc712c6`;
the no-wall, missing-ID and default-backend controls failed as intended. The
runner checks the engine version but does not verify the publisher digest.
No complete driven lap, rendered damage review,
audio, physical controllers, four-view readability, 24-piece performance,
cross-platform determinism or release acceptance is claimed. Assets remain
release-excluded. The production 4 ms eight-car physics gate remains open.

The preceding sampler and scrape commit `e28932f` passed hosted CI run
`47439023436`, including Ubuntu and Windows native headless launches.
The coordinator also registered the actual `step-5` Pi model used for this
development work and the existing Iceman review family. The previously
ambiguous surface-review GLM route was confirmed from its local OpenCode
session metadata. The provenance register passed its 24 tests after these
corrections; provider/account limitations remain as recorded in the register.

## 2026-12-05 committed-source recheck

A fresh archive of `38ba22b` passed the maintained organic terrain runner:
nine positive checks, with the no-wall and missing-event-ID controls failing
as intended. Its import emitted no unexpected-NUL notices after the license
decoder correction. This remains one controlled front-wall contact.
