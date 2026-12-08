# Independent Read-Only Review: resume-checkpoint-timing-notices

**Route:** Pi/OpenRouter `nvidia/nemotron-3-ultra-550b-a55b:free`\
**Base commit:** `d7e83ee7b80261c56eb662cd9779c67dfda79ab3`\
**Patch A (candidate.diff):** SHA256 `2b5bb316a2f1c7d26debcbbb95b7566f628f49ac8582cdb15195d147b3766a96`\
**Patch B (license-lab.diff):** SHA256 `2dee98150970f2ffeb47ac0b2ab6f6029a0c006f575c36596b201ccfc122df98`

---

## Reviewed Scope

### Patch A — Jolt Forward-Witness Timing Gate
- Opt-in Jolt backend publishes forward witnesses **only after** `RaceState.advance_tick` emits `gate_accepted` events.
- Timed slice: one complete straight contact-free committed plan across cast substeps.
- Partial, bent, clamped, contact-limited, corrected, or commit-discrepant crossings publish with `crossing_time_us = -1`.
- Yaw-only zero-length correction segment does not disqualify timing.
- Stale witnesses cleared on every step entry, countdown, relocation, refusal, and shutdown.
- New passive accessor `forward_witnesses() -> Array[Dictionary]` (deep copy on read).
- New test `tests/handling/race_jolt_forward_timing.gd`: real Riviera tick 7 at 60 Hz, two cast substeps, interval `[116667,133333]` µs, published witness `123318` µs, refusal clears witness.

### Patch B — macOS Linked Component Notices (SDL, Zstandard, MiniUPnP)
- Three new macOS-only component notices copied verbatim from pinned `GODOT-COPYRIGHT-INVENTORY.txt`:
  - SDL — Zlib (inventory lines 2364–2380)
  - Zstandard — BSD-3-clause (lines 913–939)
  - MiniUPnP — BSD-3-clause (same paragraph as Zstandard, lines 913–939)
- Notice index: 69 → 72 records.
- macOS staging: 26 → 29 notices; Windows x86-64 and Linux x86-64 unchanged at 26 (conservative inclusion not made, no linkage claimed).
- Zlib notice ends with a blank line per existing inventory-copy convention.
- Index SHA-256 refreshed across all three platform selection manifests.
- Offline Licenses screen now covers 77 notice cards (72 indexed + 5 project).
- Reconciler's bounded 25-entry candidate set deliberately unchanged (M8.6/T15 residue).

---

## Inspected Evidence

| Artifact | Location | Outcome |
|----------|----------|---------|
| Jolt baseline run | `resume-jolt-timed-witness/REPORT.md` | Exit 1, fails on absent `forward_witnesses` accessor and witness publication (expected) |
| Jolt candidate run | `resume-jolt-timed-witness/REPORT.md` | Exit 0, 16 checks, 0 failures; witness `123318` µs in `[116667,133333]` |
| Direct timing check log | `checkpoint/direct-timing-check.log` | Confirms `JOLT_FORWARD_TIMING_EVIDENCE` and `JOLT_FORWARD_TIMING_TEST {"checks":16,"failures":[]}` |
| Component symbol audit | `resume-template-notice-audit/macos-defined-components.txt` | Both arm64 and x86_64 slices define `_SDL_Init`, `_ZSTD_decompress`, `_upnpDiscover` |
| Engine component notices report | `resume-engine-component-notices/REPORT.md` | All selection/stage/verify commands PASS; 16 export_notices tests, 31 pack_inventory, 70 release_package OK |
| License lab headless run | `checkpoint/direct-license-after.log` | `LICENSES_HEADLESS_SUMMARY {"checks":276,"checks_failed":0,"failures":[],"indexed_records":72.0,"pass":true}` |
| Negative control (stale counts) | `resume-engine-component-notices/REPORT.md` | Direct negative had 7 stale-count assertions; final `direct-license-after.log` passed all 276 |

---

## Ranked Actionable Findings

### Patch A — Jolt Timing

| # | Finding | Severity | Rationale |
|---|---------|----------|-----------|
| A1 | **Hot-path allocation**: `_last_forward_witnesses.duplicate(true)` on every `forward_witnesses()` call allocates a new array and dictionaries. Accessor is passive but could be called frequently by future consumers. | Low | Current test shows no consumer yet. Mitigation: document expected call frequency or switch to read-only view if GDScript supports it. Not a blocker for this slice. |
| A2 | **Car-contact conservatism**: Any car contact anywhere in the shared tick withholds timing for **all** witnesses in that tick (`has_car_contact` gate). Per-car contact attribution is not implemented. | Medium | Documented as intentional conservative behavior. Future work may refine, but the current semantics are clear and tested. |
| A3 | **Zero-length yaw correction eligibility**: A zero-length CORRECTION segment (yaw-only postphase) does not disqualify timing; non-zero correction does. The code checks `length > MIN_SEGMENT_LENGTH_M` to reject. | Low | Correct and tested. No action needed. |
| A4 | **Stale-witness clearing on refusal**: Verified by test — a refused non-advancing tick clears `_last_forward_witnesses`. The `_refuse` path and `_step_countdown` both clear. | Verified | No finding. |
| A5 | **Gate event/state boundary**: Witnesses published only while iterating actual `gate_accepted` events from `advanced["events"]` after `advance_tick` returns `ok=true`. Requested gate indices or geometric crossings without accepted event publish nothing. | Verified | Correct boundary enforcement. |

### Patch B — macOS Component Notices

| # | Finding | Severity | Rationale |
|---|---------|----------|-----------|
| B1 | **Verbatim copy with trailing newline**: Zlib notice ends with a blank line, matching the existing inventory-copy convention (libpng/libtheora copies). SHA-256 in `index.json` matches the staged file. | Verified | Correct. |
| B2 | **MiniUPnP and Zstandard share the same BSD-3-clause paragraph** (inventory lines 913–939). Both notice files are byte-identical (SHA-256 `d2f6e69329c7a047fc0f23e5e6e1407f73d1439fcee9b8d7203ee3cbb7fd42c2`). `index.json` records each with the same `legal_text_sources` SHA-256. | Verified | Correct per inventory; both components reference the same license text paragraph. |
| B3 | **macOS-only linkage claim**: Both released Mach-O slices (arm64, x86_64) define the three symbols. Windows/Linux slices not audited here; conservative inclusion explicitly not made and documented in `README.md`. | Verified | Scope correctly bounded. |
| B4 | **Reconciler candidate set unchanged**: The three new components are not in `reconcile.py`'s 25-entry `COMPONENTS` list. They are covered by `select.py` index-hash verification and staged SHA verification instead. `reconcile --require-complete` still passes. | Verified | Documented M8.6/T15 residue; no regression. |
| B5 | **Index count assertions updated**: `test_reconcile.py` 69→72, `test_select.py` platform-aware (macOS 29, others 26). All 16 export_notices tests pass. | Verified | Correct. |
| B6 | **Offline Licenses screen count**: 72 indexed + 5 project = 77 cards. `licenses_checks.gd` constants updated (`EXPECTED_INDEXED_NOTICES=72`, `EXPECTED_VISIBLE_NOTICES=77`). Headless run: 276 checks, 0 failures. | Verified | Correct. |

---

## Testing Limits

- **Patch A**: Only the single focused test `race_jolt_forward_timing` was executed in the candidate run. Broader handling suites, multi-car scenarios, split-screen, save/load, and mode activation were intentionally out of scope. The 30-ObjectDB leak warning at fixture teardown appears on both baseline and candidate (non-regression).
- **Patch B**: All automated checks pass (export_notices 16, pack_inventory 31, release_package 70, license_lab 276). No runtime launch, code-signing, notarization, or target-device verification was performed — the notice staging is outside Godot's `.pck` and does not verify target launch.
- **No builds, exports, or network calls** were executed by this review; coordinator ran the cited commands in isolated scratch copies.

---

## Verdict

**Patch A (Jolt timing):** The implementation correctly gates witness publication on `RaceState` accepted events, times complete collinear contact-free travel across cast substeps using cumulative distance fraction, withholds timing for all disqualifying conditions, clears stale witnesses on every boundary (step, countdown, relocation, refusal, shutdown), and exposes a passive deep-copy accessor. The focused production test passes with independently recomputed witness time `123318` µs inside the tick-7 interval `[116667,133333]` µs. No blocker.

**Patch B (macOS notices):** Three verbatim component notices added for macOS only, matching the two released Mach-O slices' defined symbols. Index, staging manifests, README, and test assertions updated consistently. All 276 license-lab checks pass. No release flags or packages changed. No blocker.

**VERDICT: PASS**
