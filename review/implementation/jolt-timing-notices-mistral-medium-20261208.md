# Independent Checkpoint Review - Second Review

**Route:** Mistral Medium 3.5 via Vibe
**Base SHA-256:** `d7e83ee7b80261c56eb662cd9779c67dfda79ab3`
**Candidate SHA-256:** `2b5bb316a2f1c7d26debcbbb95b7566f628f49ac8582cdb15195d147b3766a96`
**Lab SHA-256:** `2dee98150970f2ffeb47ac0b2ab6f6029a0c006f575c36596b201ccfc122df98`

---

## Scope 1: Jolt Opt-in Forward Witness

### Substantive Correctness Findings

**PASS - No blocking issues identified**

The candidate implements a passive read-only `forward_witnesses()` accessor that publishes timing information only for `RaceState.gate_accepted` events after successful commit. Key safety properties verified:

1. **Publication boundary**: Witnesses are computed and published only in `step()` after `RaceState.advance_tick()` succeeds and only while iterating actual `gate_accepted` events. No geometric crossings or requested gate indices publish without an accepted event.

2. **Stale data prevention**: `_last_forward_witnesses.clear()` is called at:
   - Start of every `step()` call
   - `place_on_route()` (public relocation/recovery)
   - `_step_countdown()`
   - `_refuse()`
   - `init()`

   This ensures refusal/countdown/finish cannot expose stale time.

3. **Timing safety**: `_crossing_time_us()` conservatively withholds timing (`-1`) for:
   - Partial segments (`segment.fraction < 1.0`)
   - Bent/reversed paths (direction comparison rejects non-straight)
   - Wall contact (`not result.wall_witnesses.is_empty()`)
   - Car contact anywhere in shared tick (`has_car_contact`)
   - Positional correction non-finite/invalid evidence
   - Prediction/commit discrepancy beyond `RaceWorldPhysics.MAX_COMMIT_DISCREPANCY_M`
   - Zero-length correction from yaw-only postphase is explicitly allowed

4. **Tick semantics**: Uses pre-increment tick from the event. At 60 Hz, tick 7 interval is `[116667, 133333]` microseconds. Cumulative linear-travel fraction across multiple cast substeps correctly computes crossing time.

5. **Hot-path work**: `_committed_forward_witnesses()` runs only after `sweep()` found a crossing, never eagerly. The accessor returns a deep copy (`duplicate(true)`) preventing external mutation.

### Evidence Checked

- **Test**: `tests/handling/race_jolt_forward_timing.gd` - 16 checks, all passing
- **Direct evidence**: `direct-timing-check.log` shows real Riviera tick 7, 2 cast substeps, witness at `crossing_time_us: 123318` within `[116667,133333]`, `accepted_travel_m: 0.300708025693893`
- **Author report**: `timing-author.md` - comprehensive semantics inspection, baseline failure mode confirmed (absent accessor, not parse error), final candidate passes
- **Source inspection**: All clearing points verified in `race_jolt_backend.gd`

### Non-blocking Risks

- **Scope**: No mode/default/identity/save changes made (as required). Implementation is isolated to Jolt backend.
- **Conservative timing model**: Per-car contact attribution not implemented; any car contact in shared tick withholds timing for all witnesses. This is explicitly documented as a conservative choice.
- **Limited consumption**: No mode consumes the accessor yet. Broader timing models and long extra suites were intentionally out of scope per author report.

---

## Scope 2: Mac-only Positive Linked Component Notices

### Substantive Correctness Findings

**PASS - No blocking issues identified**

The candidate adds three macOS-only component notices with bounded legal reconciliation:

1. **Component selection**: SDL (Zlib license), Zstandard (BSD-3-clause), MiniUPnP (BSD-3-clause)
2. **Linkage evidence**: `macos-defined-components.txt` confirms both released macOS Mach-O slices (arm64, x86_64) define `_SDL_Init`, `_ZSTD_decompress`, and `_upnpDiscover` symbols
3. **Verbatim copying**: Legal text paragraphs copied exactly from pinned inventory (lines 2364-2380 for Zlib, lines 913-939 for BSD-3-clause)
4. **Index consistency**: `index.json` updated from 69 to 72 records with correct SHA-256 hashes for each new notice file

### Evidence Checked

- **Direct evidence**: `direct-license-after.log` shows `LICENSES_HEADLESS_SUMMARY` with `checks: 276`, `checks_failed: 0`, `indexed_records: 72`, `pass: true`
- **Author report**: `notices-author.md` - comprehensive proof read, all commands and results documented
- **Selection manifests**: All three platform selections regenerated and verified
  - macOS: 26→29 notices, index SHA `15cda363fef9cf19e25eb01dbf1a973697b391b96d1f8d71f2c5534cf61479f2`
  - Windows x86_64: 26 notices, same index SHA
  - Linux x86_64: 26 notices, same index SHA
- **Test suite**: All 16 `test_reconcile.py` tests pass, all 16 `test_select.py` tests pass

### Non-blocking Risks

- **Platform scope**: Component evidence is explicitly macOS-only. Copies on Windows x86-64 and Linux x86-64 would be conservative inclusion and are not shipped; no linkage claimed for those platforms. This is clearly documented in README.md.
- **Bounded reconciliation**: `reconcile.py` uses a bounded 25-entry candidate set; the three new components are not added to it. They are covered by `select.py` index hash verification and staged SHA verification instead. The reconciler's reported state (zero missing on bounded set) is unchanged.
- **No final audit claim**: README.md explicitly states "Exact per-package component and font/mark selection remains M8.6/T15 work" and "the offline Licenses screen remains M9.1 work."

---

## Testing Limits

- **Execution**: No independent test execution performed per review constraints. Evidence reviewed from provided logs and author reports only.
- **Coverage**: Jolt timing test covers one focused production scenario (Riviera tick 7). License tests cover offline screen integration and selection/reconciliation tooling.
- **No regression suite**: No evidence of broader Jolt backend regression testing in this checkpoint scope.

---

## Verdict

**VERDICT: PASS**

Both scopes demonstrate substantive correctness with no verified blocking issues. All evidence checked aligns with the stated constraints. Non-blocking risks are properly scoped and documented. The changes are minimal, focused, and meet the checkpoint requirements.
