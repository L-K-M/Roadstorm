# Cosmetic race integration review

Reviewer: Command Code `stealth/glyph-cluster:free`

**Scope (read-only)**
- Inspected candidate patch/source: `work/agents/resume-cosmetic-race-repair/cosmetic-race-integration-repair.patch` (SHA `fa469ff...a5b0` as provided; not re-hashed because shell execution is permission-blocked here), `work/agents/resume-cosmetic-race-repair/source/src/presentation/race_world.gd`, `.../source/src/presentation/cosmetic_damage_controller.gd`, `.../source/tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd`, `.../source/tools/cosmetic_race_integration_lab/run_validation.sh`.
- Prior context read: `work/agents/resume-cosmetic-race-integration/COORDINATOR_NOTES.md`, `work/agents/resume-race-cosmetic-review-glyph/output.log`, `work/agents/resume-race-cosmetic-review-mistral/output.log`.
- No edits, no tests run, no agents, no Git mutations.

**Requested focus checks**

- Real tick fix: present. `RaceWorld._consume_committed_cosmetic_impacts()` keys on `backend.last_result.tick_index` and requires committed/non-rolled-back `RaceMotionTick.Status.COMMITTED` before consuming; events are accepted only when committed, same tick as `last_result.tick_index`, deduped per tick by `event_id`, and present in the retained feed ledger with matching payload (`race_world.gd:1498-1528`). This addresses the prior post-advance `state.race_ticks` off-by-one.
- Conservative frustum intersection: present. `_cosmetic_bounds_visible()` uses frustum planes and rejects only when the AABB’s negative corner (relative to plane normal) is outside a plane; invalid camera/non-finite bounds/empty frustum return visible (`race_world.gd:1591-1609`). This is conservative for the reported “frustum inside large AABB / edge intersection” case.
- Missing-camera expiration: fixed in the integration path. `_update_cosmetic_visibility()` records failure and submits `update_debris_visibility(0, {})` for empty/oversized camera batches (`race_world.gd:1566-1588`); controller marks debris conservatively visible/stale on invalid batch (`cosmetic_damage_controller.gd:266-288,635-648`); `_advance_cosmetic_damage()` still advances visuals after the visibility update when delta is finite/positive (`race_world.gd:1612-1618`), and `advance_visuals()` ages/moves debris even on stale visibility (`cosmetic_damage_controller.gd:302-337`). The lab covers this with age progression and stale/conservative visibility (`validate_cosmetic_race_integration.gd:647-679`).
- Isolated runner cleanup: good. Runner stages a scratch copy under a temp run dir, excludes `.godot`/work/build/caches, uses isolated TMP/XDG dirs, runs Godot only with `--path "$STAGE"`, checks engine/leak markers, cleans stage/tmp/data/config/cache on exit, removes stage, and asserts main checkout `.godot` cache presence unchanged (`run_validation.sh:18-144`).
- Replay/pause: pause gates both fixed tick and cosmetic advance (`race_world.gd:1228-1230,1612-1615`); pause case asserts frozen race tick/ages/transforms and resumed aging (`validate_cosmetic_race_integration.gd:547-569`). Recovery resets only cars whose committed recovery count increased and preserves debris (`race_world.gd:1539-1547`; test `validate...:508-522`). Teardown clears controller/debris and still tears down backend (`race_world.gd:1455-1467,2472-2476`; test `validate...:681-701`).

**Concrete findings**

1. **High (unproven real cosmetic response / mapping gap remains blocking by coordinator criteria):** the new live-race checks prove feed consumption/tick alignment but do not prove a real committed Jolt contact produces cosmetic damage. `_live_jolt_feed_event_case()` asserts published==consumed, rejected==0, and tick evidence, but only records `damage_before/after` and `debris_before/after` as measurements with no assertion (`validate_cosmetic_race_integration.gd:243-263`). The companion `_live_jolt_wall_mapping_case()` shows a real high-severity wall contact is consumed (`severity > 5.0`) yet the local contact point is outside the prepared Sparrow bumper region and damage/debris do not change; the test asserts that no-damage outcome (`validate_cosmetic_race_integration.gd:266-376`, especially `355-362`). This discloses the mapping gap, but it also means “real impact actually changes visuals” is still not demonstrated by this candidate (consistent with coordinator notes 9-12).

**Minor notes / no other concrete regression found**
- `race_world.gd:1505-1511`: non-committed/invalid result or missing feed rejects `report.published.size()` without dedupe/ID tracking; repeated delivery of the same rejected report could inflate `_cosmetic_impact_events_rejected` (diagnostic-only, defensive path).
- `race_world.gd:1444-1452`: attempt reset clears dedupe/visibility counters but not cumulative consumed/rejected/reset/visibility-update counters; reports are cumulative across attempts (diagnostic-only).
- Missing-camera handling is conservative but also prevents offscreen-fade recycling while cameras are absent (`controller` recycles only valid offscreen records, `cosmetic_damage_controller.gd:664-671`); lifetime expiry still advances, so debris does not freeze.

**Limitations**
- Could not independently verify patch SHA-256 or run Godot/validation (shell/tool execution unavailable in this session). No runtime confirmation of the fixed tick path, frustum behavior, missing-camera path, or runner cleanup beyond static inspection. I also did not inspect the full cosmetic reducer/impact-feed implementation outside the referenced integration points.
