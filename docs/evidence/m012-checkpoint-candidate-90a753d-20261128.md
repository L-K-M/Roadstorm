# M0/M1/M2 interim checkpoint candidate: exact `90a753d`

Date: 2026-11-28 UTC. Exact combined source: `90a753dfe84967c2575d0a855bdaa6ee3ad7e6d5`.

This candidate carries every landed disposition of the exact-`b49c10c` dual
review ([Opus 5.5](../review/implementation/m012-five-slice-opus-5-5-b49c10c.md),
[GPT-6.2 Sol](../review/implementation/m012-five-slice-gpt-6-2-sol-b49c10c.md))
plus the M2.1 collision-seam remedy. Nothing here closes a whole milestone.

## Commits since `b49c10c`

| Commit | Scope | Coordinator frozen evidence |
| --- | --- | --- |
| `89e72ec` | Bounded collision-only seam slivers in `RoadStripBaker` | unchanged five-ray diagnostic on frozen source: k=1 `center_miss_count=0`, `ungrounded_count=0` of 230 poses (was 26 and 11), k=1024 still 0/0; road-strip lab **3 cases/140 checks** (was 108); deliberate failure rc 3; visual mesh, UVs, metadata and bake counts bit-identical |
| `c67ad8f` | Seam lab gates its measurements; seam-specific failure probe | frozen run **5 cases/22 checks**, 690 poses, 3,450 rays, all configurations 0/0; negative control over the uncorrected baker fails exactly the two zero-miss gates; probe exits 3 with one deliberate failure and, on the uncorrected baker, also fails its "real chunk stage supports every shared-row pose" check (26 misses) |
| `ccdd232` | Hairpin runner cancellation, PID identity and scratch root; cosmetic runner scratch root | fake-engine cancellation test exits `143` with the shim and its children reaped and no leftover staging directory; unchanged normal run 47 checks, deliberate failure rc 3, clean error gate |
| `a73c3f2` | Wall coalesced-onset record keeps the retry path honest | DriveLab **17 cases/5,440 checks**, bad-config 99/99, deliberate failure rc 3; negative control over the uncorrected source fails exactly the two new checks |
| `36f9adf` | Drive-lab runner lock, scratch root, private environment and cancellation | three fake-engine cancellation tests exit `143` with no leftover process or staging directory; normal run **17 cases/5,440 checks**, bad-config 99/99, deliberate failure rc 3 |
| `90a753d` | Documentation of the bounded-retention trade and the review repairs | docs only |

Earlier validated batches on this line, unchanged since `b49c10c`: practice flow
36 checks plus mutation control and boot smoke, cosmetic reducer 15 cases/120
checks with a 4-check negative control, DriveLab wall retry regression, hairpin
one-tick proof 47 checks.

## Still open

Whole M0 to M9 milestones, including M4B. The seam remedy covers fixed sample
poses on the banked-bend fixture at 2 m spacing only: swept traversal, tight
curvature, rapid grade, closed-loop seams, scene integration and car drivability
are unmeasured, so M2.1 stays open. The one committed tick does not close M1.7.
The wall and cosmetic scoped passes do not close M1.8 or M5.9. The practice
checks do not close M0.2 or M5. OI-02 and OI-03 remain open for release rights.
Rendered GUI, audio output, real devices, sustained calibration and
target-platform exports were outside every run.

## Reviewer routes

The previously named exact-candidate reviewers were Opus 5.5 and GPT-6.2 Sol.
The owner's standing note of 2026-11-28 forbids Anthropic models on the Venice
account and asks agents to stop using OpenAI models for subagents, so this
checkpoint uses two independent approved helpers instead, each on its own
immutable archive of the exact SHA: LongCat 2.5 through Pi and GLM 5.4 through
Pi. Both were told the candidate, the scope and the limits above, and neither
may read the other's report.
