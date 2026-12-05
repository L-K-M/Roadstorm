Reviewer route: Mistral Large 4 via Pi.

Final backend SHA-256 729358700e1a4a4cdd1af7072d303f7aed8a66b0b00e0deb19dd5bbc71a4c8d7; lab SHA-256 647e9d04190f2e0863c13d060aa37a799f640c148c8f8a44671f395abe5d565b.

I have everything needed. Report below.

## Scoped recheck: resume-recovery-hold (read-only)

Files inspected: `work/agents/resume-recovery-hold/source/src/race/race_jolt_backend.gd`, `.../source/tools/jolt_recovery_hold_lab/validate_hold.gd`, both prior reviews (`resume-hold-review-step/output.log`, `resume-hold-review-mistral/output.log`), and all evidence logs under `work/agents/resume-recovery-hold/evidence/`. No files changed, no commands run.

### 1. Failed held-body re-anchor restores pre-attempt state — confirmed by code and evidence

The hold branch (`race_jolt_backend.gd:257-272`) now does, on displaced held body: `_recover_invalid_world(id)` → on error, `item.body.global_transform = start` (line 265, restoring the exact pre-attempt pose) → `_refuse("Jolt held-body recovery refused: ...")`. Counter integrity holds because `_recover_invalid_world` (lines ~588-601) returns the `place_on_route` error *before* any mutation: `recovery_count`, `recovery_hold_ticks`, `last_safe_transform`, and race tick are untouched on refusal. The refusal happens before `state.advance_tick`, so the tick counter cannot advance.

Evidence: `rollback-before.log` fails exactly one check ("failed held recovery restores the pre-attempt body pose", 19 checks/1 fail); `rollback-after.log` passes 19/19. `validate_hold.gd`'s `_failure_case()` (lines 87-114) is a genuine negative control: a `FailingHoldBackend` subclass injects anchor-validation failure and asserts refusal text, pose restoration, preserved anchor/hold (12→2 stays 2), and unchanged tick/recovery count. This directly answers the step review's Finding 1 (non-transactional recovery): the held path is now transactional; the non-held projection/retry paths still lack rollback, but that is inherited and out of this change's scope.

### 2. Successful re-anchor and progress preservation — confirmed

On success the branch records `last_invalid_world_recoveries` +1, `invalid_world_recoveries` +1, re-reads `start`, decrements hold (12→11 after a reset, asserted by the test), sets `recovered[id] = true`, and submits a zero-motion immune proposal. Post-commit, recovered cars get `crossings_by_id[id] = []`, `result = null`, unchanged `distance_m`/`station_m`, and participant progress/lap/next-gate are only advanced via `tick_inputs` with empty gate indices. The final test asserts exact equality of distance, station, progress_m, lap_index, next_gate_index — stronger than the one-sided `<=` check the step review criticized. `after-final.log`: 13/13 pass. `runtime-hold.log` and `runtime-stagger.log`: 54/54 pass, `max_recovery_gain_m: 0.0`.

### 3. Prior reviews vs. current artifacts

- Step review Finding 2 (overlap case "would also pass on baseline") is **contradicted by the evidence**: `before-final.log` demonstrably fails on baseline — "static overlap during hold is recovered before tick commit: Jolt tick refused: sparrow.human: accepted endpoint hull overlaps static geometry" (5/11 fail), plus the two displacement checks. The user's note is correct; the overlap case *is* discriminating against the original baseline.
- Step review Finding 3 (global-counter assertions) and Mistral Finding 9 are **addressed** in the final test: all recovery assertions use per-car `sim.cars[HUMAN_ID].recovery_count` and `backend.last_invalid_world_recoveries.count(HUMAN_ID)`.
- Step Finding 4 (hold-reset indistinguishable): addressed — the small-shift case sets hold=2 and asserts 11 afterward.
- Step Finding 5 (weak overlap target): partially addressed — non-finite target now aborts that case cleanly; `_overlap_target` itself is unchanged and still weakly established.
- Step Finding 6 (freed-body read at line 256 before validity check): still present, low severity, pre-existing; not introduced here.
- Mistral Finding 5 (whether the pair resolver can displace a `respawn_immune` zero-motion held car, causing repeated recoveries): **not resolved by code reading**; remains an open unverified risk.

### 4. Concrete important defects

None found in the changed code. The one ambiguity: the sha256 manifests don't cleanly map to runs — `source-before.sha256` and `source-final.sha256` list the *same* backend hash (`30f96066...`) but different `validate_hold.gd` hashes, while `rollback-source.sha256` has a different backend hash (`72935870...`). So the manifests alone cannot prove which backend produced `before-final.log`; the log's own content is the evidence for the baseline overlap failure.

### What I did not independently test

- Ran nothing: no Godot execution, no hash recomputation, no lab runs; all "passes" are readings of the supplied logs plus code inspection.
- Did not trace `race_motion_tick.gd`'s resolver behavior toward immune zero-motion held cars under sustained contact (Mistral Finding 5).
- Did not verify the 181-tick warmup determinism, Jolt sync timing behind deferred `_place_all`, or the actual overlap of `_overlap_target` with the hull.
- Did not read `trace.json` in full (single 59 KB line; only the `trace.log` summary: ok, 120 ticks, 1 invalid-world recovery).
- Did not assess rotated/elevated/banked/fallback-anchor held states or multiple simultaneously held racers.
