# Roadstorm scoped acceptance checkpoint review

- Review ID: 7c1e2f0a-9b4d-4c3e-8a51-2d6e9f0b3c7d
- Reviewer/model: opencode, `zai-coding-plan/glm-5.4`
- Date: 2026-12-08
- Base SHA: `0bee22d8f20057312a77112e22751dcb7b29f5bc`
- Candidate patch SHA-256 (`REVIEW_CANDIDATE.diff`): `c02b1ee176b564115d90f2cbd53d50549c961dc2a0df6a53a7d766e088611631` (recomputed, equal to `REVIEW_CANDIDATE_SHA`)
- Scope A: passive Jolt initial launch-line witness (`src/race/race_jolt_backend.gd`, `tests/handling/race_jolt_start_seam_timing.gd`)
- Scope B: macOS-only standalone AccessKit Expat notice (`licenses/notices/*`, `tools/export_notices/*`, `tools/licenses_lab/*`, `docs/evidence/macos-accesskit-notice-20261208.md`)
- Limits: read-only archive, no Git, network, builds, Godot runs or agents. Only `REVIEW.md` was written.

## VERDICT

**ACCEPT.** No correctness bug found in either scope. No blocker or important
finding. Four minor, non-blocking notes below.

## Findings by impact

### Blocker

None.

### Important

None.

### Minor

1. **Vacuous guard check in the new test** (`tests/handling/race_jolt_start_seam_timing.gd:76`).
   The check "future tick cannot borrow last_result" runs after the refused
   tick has already cleared the marker, so it passes regardless of whether the
   tick-index guard works. No check calls the accessor with a wrong tick while
   a marker is live, and the non-negative-cursor guard is not exercised either.
   The guards themselves read correctly. Suggest calling with
   `second_tick - 1` and `second_tick + 1` right after the fresh witness.

2. **Very tight position tolerance** (`src/race/race_jolt_backend.gd:929`).
   The accessor rejects when the body differs from the committed
   `final_transform` by more than `MIN_SEGMENT_LENGTH_M` (1e-9 m,
   `src/race/race_world_physics.gd:18`). That constant is meant for zero-length
   segments, not float32 world-space identity. Any readback rounding would
   make the witness silently empty. It fails closed, never wrong, and passed on
   the tested host. Suggest a float32-appropriate tolerance.

3. **Relocation outside `place_on_route` does not clear the marker**
   (`src/race/race_jolt_backend.gd:233-249`). `install_bodies` and `_place_all`
   move bodies without resetting it. This is a setup path and the position
   check above rejects a stale witness, so it is only a hardening gap.

4. **Evidence points at untracked paths and one stale sibling doc.**
   - `docs/evidence/macos-accesskit-notice-20261208.md:22-23` cites
     `work/agents/resume-accesskit-notice/` and
     `work/agents/resume-template-notice-audit/`. `/work/` is git-ignored and
     absent from the archive, so the PCK result and symbol lines are not
     reproducible from the repository. No test depends on them (checked below).
   - `docs/evidence/jolt-timing-notices-20261208.md:31` still says 72 records
     and 29 macOS notices. A "superseded by" note would avoid confusion.

## Scope A: lifecycle analysis

Checked by reading `race_jolt_backend.gd` lines 148-449, 736-1055 and 1335-1338.

- The marker is set in exactly one place, after a successful
  `state.advance_tick` (line 878). Nothing after it can fail.
- Every entry into `step()` resets it (line 385), as do `_attempt_running`
  (412), `_refuse` (1337), `place_on_route` (256), `_step_countdown` (1036)
  and `shutdown` (161).
- The stuck-after-motion return (843), the rules failure (837) and the
  advance failure (877) all return before the marker is set.
- A restored `last_result` after a refusal therefore cannot yield a witness.
- The accessor re-validates phase, `race_ticks == tick_index + 1`, ACTIVE human
  participant, lap 0, gate 1, valid projection, non-negative `distance_m`,
  and requires exactly one crossing of gate 0. Every failure returns `{}`.
- `previous_station_m` is caller supplied and only bounds whether a crossing is
  found. The crossing fraction and time come from the committed segments, so
  the value cannot move the reported time.
- `lateral_m` on published witnesses is additive. `GateCrossing.lateral_m`
  exists (`src/race/race_route_motion.gd:119`), no schema or other consumer
  reads the witness dictionary, and the existing timing test uses key lookups.
- `_accepted_segments` is a byte-equivalent extraction of the former inline loop.
- No Time Attack wiring or production backend flip is in the diff. The only
  `backend_mode` line is the test's own Jolt selection.

## Scope B: provenance and staging

- The notice is exactly inventory lines 189-192, one blank line, inventory
  lines 1393-1411, and a trailing newline. Both ranges hash to the values in
  `index.json`, and the file hashes to
  `5e534ae726e14ecc72fad26b0b50ac943a0d9015c884b5d940651790086e11bd`.
- It is the only record with an attribution prefix, and the only `accesskit`
  record. Kind component, platform macOS, license Expat.
- No paraphrase or truncation: all 73 destinations equal their indexed source
  ranges and SHA-256.
- The packed-inventory hash in the proof (`cb1980c8…6d6d`) equals the source
  inventory hash, so dev.2 already ships the AccessKit attribution inside the
  PCK. Only the standalone Expat grant copy is new.
- The docs make no global completeness claim. `licenses/notices/README.md`
  keeps OI-04 and OI-10 open, and the evidence doc leaves full linked-component
  reconciliation open.

## Results independently checked

Standard-library Python from the archive, scratch under the Lexar only. No
`__pycache__` was left in the archive.

| Check | Result |
| --- | --- |
| Patch hash equals SHA-256 of the diff | Pass |
| Diff matches the archive (16 hunks across 12 files, 3 new files) | Pass |
| `index.json` SHA-256 equals `c3c50f5e…283` in all three selections | Pass |
| Inventory SHA-256 equals `cb1980c8…d6d` | Pass |
| `record_count` 73, 27 macOS / 23 Windows / 23 Linux | Pass |
| All 73 records verbatim and indexed | Pass, 0 mismatches |
| Attribution and grant line-range hashes | Pass |
| Selections: macOS 30 entries, others 26; AccessKit only on macOS | Pass |
| Every selection source hash and package copy | Pass |
| 18 notice tests (`test_reconcile` 13, `test_select` 5) | Pass, 0.091 s, with no `work/` directory present |
| Stale 72/29 counts or old index hash in `tools/export_notices` | None |
| Baseline log: 11 checks, 2 failures | Matches my static count of the no-API path |
| Final log: 21 checks | Matches my static count |
| 123318 us | Recomputed: 116667 + round(16666 x 0.12 / 0.300708) |

Not rerun, taken from `REVIEW_EVIDENCE/` and cross-checked for consistency
only: Godot runs (seam 21, forward timing 16, licenses lab 279, macOS 30,
others 26), the 70 `tools/release_package/test_assemble.py` tests (file count
matches 70), the dev.2 ZIP (SHA-256, 885 PCK entries, no standalone AccessKit
notice) and the Mach-O symbol addresses. The symbol addresses in the evidence
doc match `macos-defined-components.txt`.

The forward-timing log is labelled "candidate-prior". Its witness already
carries `lateral_m`, so it predates no part of the published-witness change.
Whether it is the final revision cannot be determined from the archive.
