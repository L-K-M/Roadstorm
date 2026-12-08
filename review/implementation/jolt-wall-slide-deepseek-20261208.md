# DeepSeek v4 pro review rounds, Jolt wall slide (2026-12-08)

## Round 1

Findings first. No important findings; all below are minor.

- **minor** `src/race/race_motion_tick.gd:761-766` — the hold rule computes
  `proposed_motion_m - accepted` where `accepted` sums `initial.accepted_motion_m`
  plus `slide.accepted_motion_m`, two vectors in different directions. It is
  dimensionally loose but harmless: the `accepted.length() <= 1 mm` gate runs
  first, so the slide contribution is ~0 whenever the subtraction matters.
- **minor** `src/race/race_impact_feed.gd:270-271` — a slide that meets a second
  wall adds a second wall witness, so `_wall_candidates` refuses "multiple wall
  witnesses" and drops that tick's wall impact event (fail-closed). The rule is
  pre-existing; the slide raises how often it fires (wall-witness ticks
  6,554 -> 8,790). No crash, no wrong event.
- **minor** `src/race/race_motion_tick.gd:438-452` with `574-579` — the slide is
  a proposal input only; the final phase replans a straight line from tick start
  to the resolver endpoint, which can part from initial+slide at a bend and
  refuse the tick (seed 1: 5 final-travel refusals >5 cm vs 1 on base). Disclosed
  in the evidence's Limits; it fails closed to a yaw retry / recovery.
- **minor** `jolt_contact_wall` (head-on stop) — any non-into-wall remainder
  longer than `MIN_SEGMENT_LENGTH_M` (1e-9 m) now slides, so a head-on stop ends
  0.25 mm further from the wall. Cosmetic; the lab passes with an identical
  ledger event, and it is disclosed.

Correctness and determinism: verified sound.

- Slide geometry is right: `_plan_initial_slide` uses `proposed_motion_m -
  accepted_motion_m` as the remainder, removes the into-wall component via
  `_without_into_wall` (road-plane projection), adds `ENDPOINT_BACKOFF_CLEARANCE_M`
  along the wall normal's projection, and replans from `accepted_transform.origin`
  with the tick-start basis and the proposed basis at the endpoint, mirroring
  `plan()`. `away.normalized()` is safe because `has_wall_contact` implies
  `|dot(UP)| <= 0.5`.
- No tunneling or off-course: the slide is planned by cast_motion plus an
  endpoint overlap check, and the committed path is replanned by the final phase
  and committed through `move_and_collide` with the discrepancy rollback. A
  slide into a second wall or a bend stops at that contact.
- Deterministic: the slide depends only on the initial plan and its wall normal;
  the cache is byte-keyed and the witness/plan iteration order is fixed. No
  order or float nondeterminism introduced.
- Hold rule is sound. It requires a wall contact, no full slide, <=1 mm of a
  >1 mm proposal, so a car whose slide plans in full is never held however
  short its move; start-from-rest, grazing, and corners behave correctly.
- Kinematic backend untouched: `RaceMotionTick` is reached only via
  `RaceJoltBackend` and the training bridge; the evidence's kinematic digests and
  trace chains are all identical.
- The static_clip pin (391 -> 496) is a genuine re-pin of the same backoff
  refusal, still pinned to an exact tick and car, with extra slide/speed checks
  added. Not a loosening.
- The 82-degree creep (0.5-1.5 m/s, stuck recovery 7.4 s vs 3.1 s) is real
  along-wall motion; the stuck rule is unchanged and outside this diff. Correct,
  not a blocker: the old 3.1 s fired on a car the wall held still, which is the
  defect being fixed. Disclosed as a gameplay decision.
- Test quality: the lab fails 10 of 19 on base (glue + speed reading + refused
  far slide + corners), passes with the change, and per-part removals fail
  (clearance 2, held rule 1, no velocity rule 2). Typed, private members,
  constants; no dead code (`_initial_plan` is still exercised by
  `final_reuse_lab.gd`). The labs.list marker reuses a working pattern.
- Evidence is accurate and does not overclaim: it states the production backend
  stays kinematic and marks tick cost as a shared-host measurement that the host
  cannot resolve.

VERDICT: PASS
