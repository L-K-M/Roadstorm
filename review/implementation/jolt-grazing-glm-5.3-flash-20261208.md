# glm-5.3-flash review of Jolt grazing endpoint backoff

## Review: jolt-prefix-fix candidate (base 60c5033)

Diff applies cleanly to base; `candidate.gd` matches the diff exactly. Static review plus provided logs only; no engines run, nothing written (one scratch copy in /tmp was created for reading base source and has been deleted).

**1. Existing successful paths stay identical — verified.**
The retry loop runs only when `_hull_overlaps(witness.to_transform)` is true after the 0.25 mm rewind — exactly the state where base refused (`candidate.gd:434-448`, base `src/race/race_world_physics.gd:434`). When the original endpoint is clear, the loop is skipped and the query sequence, arithmetic (`plan.accepted_motion_m += last.motion_m * (witness.fraction - last.fraction)` with `witness.fraction == low`), and all downstream mutations are byte-identical to base. Evidence: race A/B seed 1 shows identical digests for riviera (`88d151…`), metro (`ff0507…`), canyon (`86d504…`); all 31 static-clip checks pass including the untouched positive fixture.

**2. Declined geometry remains fail-closed — verified.**
The loop mutates only the local `witness` (`candidate.gd:439-443`); `plan` is touched only after `_bind_backoff_contact` succeeds, as in base. Every loop exit is either a refusal identical to base or a strictly shorter acceptance that still passes endpoint-overlap check, full `_backoff_path_is_clear` sweep, and opposing-wall witness bind on the same collider/shape. If a shortened prefix drops to/below `ENDPOINT_BACKOFF_CLEARANCE_M` (`:440`), it refuses — matching base's minimum-retreat policy, and since scales are tried in decreasing order, early return is sound. Exhausting all four scales keeps `overlaps` true and refuses (`:447`). Acceptance cannot occur for anything base would have refused without all three original guards passing.

**3. Minimum positive travel and sweep/witness checks — sound.**
Every accepted prefix has travel > 0.25 mm (`:426` unchanged, `:440` per scale). A shortened endpoint cannot tunnel past thin geometry: `_backoff_path_is_clear` sweeps the whole shortened leg, and `_bind_backoff_contact`'s ±2 cm probe is adequate for the trigger case (Riviera clear interval ≈ 39–42 mm; first scale 0.9375 leaves the wall ≈ 2.7 mm ahead of the endpoint). If a genuinely non-monotonic case puts the wall farther ahead, bind fails → refuse → existing recovery, i.e. the base failure mode, not an unsafe acceptance. Probe log confirms: `BACKOFF_CANDIDATE` prefixes ≥ 22 mm show `contact:true, overlap:false, sweep:true` at tick 496.

**4. Test exercises the real issue; negative fixtures intact — verified.**
The flipped assertion (`tools/static_clip_lab/validate_static_clip.gd:107` in the patched file) is the intended outcome change. Anchors that prevent vacuity are retained: `first_wall_tick == 387`, `slide_ticks >= 100`, `short_slides == 0`, `speed_gaps == 0`, `race_ticks >= 520`, and the `distance > contact + 3.0` progress check. `static-clip-before.log` shows the new assertion failing on base exactly at recovery 496; `after` passes with no recovery, slide_ticks 132. All synthetic refusal fixtures (blind, blocked path, mismatched/offset shape, wrong collider, near-zero clearance, non-monotonic, unsafe negative control, ambiguous multi-shape ×2, overlapping start) are unmodified and pass — none of their geometries reaches the loop, since their witnesses are clear at `low` or refused before witness creation.

**Findings**

- **[Pending verification] A/B incomplete, with an unexplained alpine divergence.** Seed 1 alpine: digest `b2eb8b6a` (base) vs `d6172584` (candidate), recoveries 19→20, human place 3→8, slides 888→997. The code change can only alter ticks where the rewound endpoint overlapped (previously refused), so alpine contains at least one other grazing contact the candidate now accepts instead of recovering. That is the mechanism working as designed, but it is a behavior change outside the target scenario and is not yet attributed to a specific car/tick or judged benign. Emerald base completed (`d44df4ac…`, 7 recoveries) but `source-emerald_rally-1.log` has no result yet, and stormpeak plus seeds 2–3 are outstanding. Merge should remain gated on the completed six-course A/B; if alpine's delta persists, trace which tick took the new acceptance before accepting the claim "only Riviera tick 496 changes".
- **[Minor, no action required] No synthetic fixture covers the two new loop outcomes** (retry-accept, retry-exhaust-refusal) in `validate_static_clip.gd`. Retry-accept is covered end-to-end by the Riviera lab; retry-exhaust is structurally the same `return false` as base. Acceptable as-is; a `NonmonotonicSession`-style variant with overlap at the rewound witness only would close the gap later.
- Comment at `candidate.gd:436-437` is accurate and non-narrating; GDScript (typed loop variable over literal array) is valid for 4.7.

VERDICT: PASS
