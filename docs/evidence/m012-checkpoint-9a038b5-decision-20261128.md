# Checkpoint decision: exact `9a038b5`

Date: 2026-11-28 UTC. Reviewed source: `90a753dfe84967c2575d0a855bdaa6ee3ad7e6d5`; the reviewed commit `9a038b5` adds only the candidate evidence document. [Candidate evidence](m012-checkpoint-candidate-90a753d-20261128.md).

Two independent reviewers worked from their own immutable clones of the exact SHA with pinned Godot 4.7.2, private `HOME`/`TMPDIR`/XDG, the shared engine lock and `timeout -k 5` bounds: [LongCat 2.5 via Pi](m012-checkpoint-longcat-2-5-9a038b5.md) and [GLM 5.4 via Pi](m012-checkpoint-glm-5-4-9a038b5.md). Neither read the other's report. The previously named routes (Opus 5.5 through Venice, GPT-6.2 Sol through Codex) were not used: the owner's standing note of 2026-11-28 forbids Anthropic models on the Venice account and asks agents to stop using OpenAI models for subagents, so the dual-review requirement is met by two independent approved helpers instead.

## Verdicts

| Commit | LongCat 2.5 | GLM 5.4 |
| --- | --- | --- |
| `89e72ec` seam slivers | Pass at stated bounded scope | Pass at scope |
| `c67ad8f` seam lab gates and probe | Pass, one documentation defect | Pass, one important finding |
| `ccdd232` hairpin cancellation and scratch | Pass, one theoretical PID-reuse race | Pass |
| `a73c3f2` coalesced-onset wall record | Pass | Pass |
| `36f9adf` drive-lab runner hygiene | Pass with one confirmed minor defect | Pass with minor findings |
| `90a753d` docs | Pass | Pass |

Both reviewers reproduced every coordinator number exactly: seam lab 5 cases/22 checks over 690 poses and 3,450 rays with 0 misses and 0 ungrounded poses in all three configurations, road-strip lab 3 cases (140 checks at review time), DriveLab 17 cases/5,440 checks plus bad-config 99/99, cosmetic 15 cases/120 checks, hairpin 47 checks, practice flow 36 checks, boot smoke pass. Both reproduced the cancellation behaviour as `143` with the engine tree reaped and no leftover staging directory. Both engine error gates were clean.

## Findings and dispositions

| # | Severity | Finding | Disposition |
| --- | --- | --- | --- |
| 1 | Minor | Seam-lab README documents the failure probe with `--quit-after 1`, under which the awaiting probe prints nothing and exits 0 — a silent green | Fixed: the README command drops the flag and states why. Coordinator reproduced rc 0 under the old command and rc 3 under the corrected one. Landed in `0ef3cf1`. |
| 2 | Minor | A relative `--project` made the private `HOME` and staging path relative, which Godot resolved as `res://` paths and the import failed | Fixed: the project root is canonicalized with `pwd -P` before use. Coordinator reproduced rc 1 before and rc 0 after. Landed in `0ef3cf1`. |
| 3 | Minor | The hairpin runner signalled its supervisor on liveness alone, leaving a theoretical PID-reuse window | Fixed: the supervisor is verified as alive, a direct child of this shell, and still running the recorded command line before it is signalled. Cancellation still exits 143 with the tree reaped. Landed in `0ef3cf1`. |
| 4 | Minor | `pgrep` and `timeout` were used without an availability check in the drive-lab runner | Fixed: both are required and fail with exit 2 when absent. Landed in `0ef3cf1`. |
| 5 | Minor | The drive-lab runner's scratch fallback to `${TMPDIR:-/tmp}` contradicted its README | Fixed: the fallback is removed; an unusable ignored `work` root now fails with exit 2. Landed in `0ef3cf1`. |
| 6 | Minor | The drive-lab runner used a 240 s home-grown watchdog rather than `timeout -k 5` | Fixed: every engine call runs under `timeout -k 5`, `--timeout` is clamped to 120 s and the default is 120 s. Landed in `0ef3cf1`. |
| 7 | Coverage | The 25% cap and 0.1 mm floor of the seam sliver were unasserted | Partly closed: the lab now asserts each sliver displacement is inside `min(1 mm, 25% of this chunk's own adjacent chord)` and at or above the floor. A floor mutant that stops the slivers fails 4 checks. The 1 mm constant itself stays bounded only by the band check, because the cap is expressed in the same constant the baker reads; this is documented in the lab README. Landed in `0ef3cf1`. |
| 8 | Residual risk | A contact-generating body straddling the seam band can receive contacts from two near-coincident surfaces | Documented in `COLLISION_SEAM_POLICY` and the lab README; not a code change. Landed in `0ef3cf1`. |

## Validation of the fixes

Road-strip lab 3 cases/146 checks (the six new assertions), seam lab 22 checks, seam failure probe rc 3 under the corrected command, DriveLab 17 cases/5,440 checks plus bad-config 99/99 and deliberate failure rc 3, practice flow 36 checks plus its deliberate control, hairpin 47 checks plus deliberate failure rc 3, drive-lab and hairpin cancellation rc 143 with the engine tree reaped and no leftover staging directory, and a relative `--project` run passing. Engine error gates were clean in every run.

## Still open

Whole M0 to M9 milestones, including M4B. The seam remedy covers fixed sample poses on the banked-bend fixture at 2 m spacing only: swept traversal, tight curvature, rapid grade, closed-loop seams, scene integration and car drivability are unmeasured, so M2.1 stays open. The one committed tick does not close M1.7. The wall and cosmetic scoped passes do not close M1.8 or M5.9. The practice checks do not close M0.2 or M5. OI-02 and OI-03 remain open for release rights. The float32 sliver collapse and pathological-chord paths were argued by both reviewers, not reproduced. Rendered GUI, audio output, real devices, sustained calibration and target-platform exports were outside every run.
