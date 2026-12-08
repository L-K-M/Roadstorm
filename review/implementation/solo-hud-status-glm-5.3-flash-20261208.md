# glm-5.3-flash review of race status work

Review complete. Findings:

**Accessor purity (src/race/race_state.gd)**
- `countdown_ticks_remaining` (line 477) is a getter returning `_countdown_ticks_remaining` (int) directly; `snapshot()` (line 1037) embeds the same field as `"countdown_ticks_remaining": _countdown_ticks_remaining`. Same value, same type; `maxi(0, int(snap[...]))` vs `maxi(0, <int getter>)` is equivalent.
- `snapshot()` only reads state and builds fresh dictionaries/duplicates (`grid_order.duplicate()`, gate/participant dicts) — no mutation.
- `ranking()` → `_ranked_participants()` (line 1286) duplicates `_participants` and sorts the copy with a read-only comparator. Pure.
- `participant()` → `_find_participant()` (line 1419): linear search, no mutation.
- `_host_participant()` (race_world.gd:1716): dictionary/roster lookups only, no mutation.

**Usage in `_update_status` (old body, race_world.gd 2889–3041)**
- `snap`: declared and read only for the countdown value; the RESULTS, paused, arcade-rush and run-up branches all return before it was used. Removing it is behavior-neutral.
- `runtime`: declared once, never referenced — genuinely dead; removal correct.
- `host_id`/`participant`: used only in the RUNNING branch (practice text, POS text, `style_points`). Moving them inside RUNNING preserves values since the accessors are pure.
- `rank`: used only in the RUNNING non-practice POS line. Computing it after the Practice return is display-equivalent; skipping it in COUNTDOWN/practice changes nothing observable.
- COUNTDOWN text computation (`ceili(float(countdown)/60.0)`) unchanged; `find(host_id) + 1` semantics (including the -1 → 0 edge) unchanged.

**Evidence**: the seven passing labs in isolated-results.txt with byte-identical status text are consistent with the purity analysis. No timing-budget claim is made, and none is implied. Diff context matches the current checkout's old code exactly.

No regressions found.

VERDICT: PASS
