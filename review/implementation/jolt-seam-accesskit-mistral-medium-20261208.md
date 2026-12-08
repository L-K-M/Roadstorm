# Independent Review: Roadstorm Racer! Acceptance Checkpoint

Reviewer route is Mistral Medium 3.5 via Vibe.

## Review Scope
- **Base SHA:** `0bee22d8f20057312a77112e22751dcb7b29f5bc`
- **Candidate SHA:** `c02b1ee176b564115d90f2cbd53d50549c961dc2a0df6a53a7d766e088611631`
- **Diff:** `REVIEW_CANDIDATE.diff` (582 lines)
- **Evidence:** `REVIEW_EVIDENCE/` (7 files)

## Scope A: Passive Jolt Initial Launch-Line Witness

### Changes Summary
The candidate adds an opt-in, mode-only witness for the initial station-zero seam via:
- New member `_forward_start_seam_committed_tick: int` in `RaceJoltBackend`
- New method `forward_start_seam_witness(id, previous_station_m, tick_index)`
- Static helper `_accepted_segments(result)` for consistency with existing witness logic
- Lifecycle management: marker cleared in `step()`, `_clear_last_tick_state()`, `_attempt_running()`, `_step_running()`, `place_on_route()`, `_step_countdown()`, `_refuse()`; set to `sim.state.race_ticks - 1` after successful `advance_tick`
- Test file `tests/handling/race_jolt_start_seam_timing.gd` (21 assertions)

### Lifecycle/Marker Analysis
- **Marker semantics:** `_forward_start_seam_committed_tick` stores the pre-increment tick index of the last successful running commit. Value `-1` means no committed tick.
- **Commit point:** Set at line 878 in `_step_running()` immediately after `sim.state.advance_tick()` succeeds, before witness publication.
- **Refusal handling:** On refusal, `_attempt_running()` restores `last_result` but does NOT restore the marker (per design: "A refusal restores last_result but cannot restore this marker"). The marker was already cleared at the start of `_attempt_running()`, so refusal leaves it at `-1`.
- **Relocation handling:** `place_on_route()` explicitly clears the marker, invalidating any stale witness.
- **Redundant clears:** Both `step()` and `_attempt_running()` clear the marker. This is redundant but harmless - the final state is correct.

### Witness Function Analysis
- **Entry guards:** Rejects if `previous_station_m >= 0.0` (requires negative start), `tick_index < 0`, or `tick_index != committed_tick`. Also rejects if not RUNNING phase, `race_ticks != tick_index + 1`, or missing route/last_result.
- **Participant guards:** Requires ACTIVE status, human, lap 0, next_gate_index 1, valid projection, finite non-negative distance.
- **Geometry check:** Verifies body position matches result final transform within `MIN_SEGMENT_LENGTH_M`.
- **Sweep logic:** Uses `route.sweep(previous_station_m, _accepted_segments(result), lap_index, 0)` to detect exactly one crossing of gate 0.
- **Timing:** Computes crossing time via `_crossing_time_us()` with same parameters as regular witnesses; expected value 123318us for -0.12m at 60Hz across two casts.
- **Passive guarantee:** Does NOT mutate RaceState, does NOT publish to normal witnesses.

### Test Evidence
- **Baseline:** 11 checks, 2 failures (API absent - graceful failure per scope)
- **Candidate prior:** JOLT_FORWARD_TIMING_TEST passes 16 assertions
- **Final:** JOLT_START_SEAM_TEST passes 21 assertions with 0 failures
- **Observed crossing:** -0.12m at 60Hz, two committed cast substeps, timing 123318us

### Findings: Scope A
**No correctness bugs identified.**

The marker lifecycle correctly implements the "pre-increment committed tick" contract. All refusal/relocation paths properly clear the marker. The witness function's multi-layer validation (marker match, race state, participant state, geometric sweep) is sound. The test evidence confirms correct behavior at the observed -0.12m seam with the expected 123318us timing. The absent API in baseline fails gracefully as required.

## Scope B: macOS-Only Standalone AccessKit Expat Notice

### Changes Summary
- Added `licenses/notices/macos/component-accesskit-expat.txt` with inventory attribution prefix and verbatim Expat grant
- Updated `licenses/notices/README.md`: record count 72→73, macOS count 26→27, documented AccessKit inclusion
- Updated `licenses/notices/index.json`: record_count 72→73, added AccessKit record with `inventory_attribution_source` metadata
- Updated platform selection manifests: macOS 29→30 notices, Windows/Linux unchanged at 26
- Added evidence file `docs/evidence/macos-accesskit-notice-20261208.md`
- Updated test suites: `test_reconcile.py` (18 tests), `test_select.py` (70 tests), `licenses_checks.gd` (279 assertions)

### Provenance Verification
- **Byte provenance:** Published dev.2 ZIP SHA-256 `5ed16c4dea08f46042adbda06331aeb6e93c5aeb6fee8c6917fa948cf7590544`
- **Symbol evidence:** Both arm64 (`0x100005944`) and x86_64 (`0x1000038f7`) slices define `_accesskit_affine_determinant`
- **Packed inventory:** PCK verifier confirmed 885 entries match; packed `GODOT-COPYRIGHT-INVENTORY.txt` SHA-256 `cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d` matches pinned source
- **Attribution:** Standalone notice includes inventory lines 189-192 SHA-256 `7e3fc01693fe5596a344864a15913a00e53032bc5ef1ba43fed6787b31bece79` as prefix, plus Expat grant lines 1393-1411 SHA-256 `505d2eb81c65005ef8d1995b757a001e4001cf76b900e779a4866e7025a7f024`
- **Notice SHA-256:** `5e534ae726e14ecc72fad26b0b50ac943a0d9015c884b5d940651790086e11bd`
- **No duplicate Expat:** Standalone AccessKit Expat is distinct from shared engine Expat file

### Stage Traversal
- **Current stage:** The AccessKit notice is a single macOS-only standalone record with verified attribution
- **Index binding:** The record references two separate inventory line ranges (attribution + license text) with independent SHA-256 hashes
- **Selection:** macOS selection contains 30 notices (27 platform-specific + 3 shared); Windows/Linux unchanged at 26 each
- **No global claim:** README explicitly states platform counts without asserting package completeness
- **No local proof dependency:** Test evidence uses committed index and published ZIP, not local untracked files

### Findings: Scope B
**No correctness bugs identified.**

The AccessKit notice addition follows the established pattern: inventory attribution prefix, verbatim Expat grant, separate SHA-256 for the composed notice, index record with `inventory_attribution_source` metadata. The symbol evidence from the published dev.2 ZIP confirms the component is linked. Platform counts are accurate (macOS 27 records, total 73). The candidate does not claim global package completeness. All 18 notice tests and 70 release-package tests pass, with 279 offline Godot assertions verified.

## Test Evidence Verification

| Source | Checks | Result |
|--------|--------|--------|
| Baseline test (API absent) | 11 | 2 graceful failures (no API) |
| Candidate forward timing | 16 | PASS |
| Final start seam | 21 | PASS |
| Coordinator licenses lab | 279 | PASS (0 failed) |
| Python notice tests | 18 | PASS (OK) |
| Python release-package tests | 70 | PASS (OK) |

## Results

- **Base:** `0bee22d8f20057312a77112e22751dcb7b29f5bc`
- **Patch:** `c02b1ee176b564115d90f2cbd53d50549c961dc2a0df6a53a7d766e088611631`

### Scope A: Jolt Start Seam Witness
- **Lifecycle markers:** Correct - cleared on step, attempt, countdown, refusal, relocation; set after commit
- **Refusal behavior:** Correct - marker not restored (by design), remains cleared
- **Relocation behavior:** Correct - `place_on_route()` clears marker
- **Signed route cursor:** Correct - negative `previous_station_m` required, sweep from -0.12m crosses gate 0
- **RaceState behavior:** Correct - witness is passive, does not mutate state
- **Witness/trace behavior:** Correct - timing, lateral, fraction all validated; 21 assertions pass

### Scope B: AccessKit Notice
- **Byte provenance:** Verified - symbols in published dev.2 ZIP, packed inventory matches
- **Attribution:** Verified - inventory lines 189-192 and 1393-1411 with separate SHA-256
- **Stage traversal:** Complete - single macOS-only record with standalone Expat grant
- **Platform counts:** Verified - macOS 27 records/30 notices, others 26
- **No global claim:** Confirmed - README states counts without completeness assertion

## VERDICT

**ACCEPT**

After independent analysis of the diff, evidence, and source code, **no correctness bugs were identified** in either Scope A or Scope B. The Jolt start seam witness correctly implements the passive, mode-only, pre-increment-committed-tick contract with proper lifecycle management and geometric validation. The AccessKit notice addition follows established provenance patterns with verified byte-level attribution. All test evidence (18 + 70 Python, 279 Godot, 21 + 16 GDScript) passes independently.
