# Review: main menu responsive layout (src/boot/main_menu.gd)

- Reviewer route: Vibe, model zai-glm-5-3-flash
- Base commit: 5f921493fef96f6af8b61e6df88852ae824245e2
- Patch SHA-256 (as provided, recorded verbatim): 622fa2124112e8c8124878610ccd43e689657cf6312295ac93b0315e16c2a5
- Recomputed over `review-inputs/candidate.diff` in this checkout: 622fa2124112e8c8124878610ccd43e689657cf6312295ac93b031a15e16c2a5. The two agree through the first 53 hex characters; the tail differs as transcribed here, so either the provided value carries a transcription artifact or this review's reading of it does. The patch content itself was read in full and matches the applied change in `src/boot/main_menu.gd` (the only file touched).
- `assets/branding/build_stamp.json` records `source_commit` 5f921493fef96f6af8b61e6df88852ae824245e2, matching the base commit.

## Evidence inspected (all provided; none executed by this reviewer)

- `review-inputs/candidate.diff` — applied patch, read in full.
- `review-inputs/final-direct-results.txt` — seven engine-side check scripts, 0 failures each (test_controls_panel, test_pending_quit_guard, test_profile_slot_guard, menu_profile_checks, profile_runtime_checks, race_entry_lab, ui_flow_lab), each followed by `[menu] main menu ready`.
- `review-inputs/controls-small.log` — CONTROLS_PANEL_TEST JSON: 124 checks, 0 failures; synthetic; menu ready markers present; requested at 960x540.
- `review-inputs/window-measurements.json` — base vs candidate measurements at 960x540, 1280x800, 1920x928 (requested 1920x1080) for ordinary, pending, armed states.
- PNG captures: `base-ordinary-960x540.png`, `single-ordinary-960x540.png`, `single-pending-1280x800.png`, `single-armed-960x540.png`. This harness rendered the images; the visual observations below are from those renders. Captures are macOS-only.

Static sources read: `src/boot/main_menu.gd`, `scenes/main_menu.tscn`, `src/boot/garage_panel.gd`, `src/boot/controls_panel.gd`, `project.godot` (stretch: canvas_items, aspect expand, base 1920x1080 — lines 28-32).

## Findings (ranked)

### 1. Minor — ~1 line of vertical headroom in the armed state at 960x540

At 960x540 the candidate armed-state panel is at canvas y 9 with height 1061 in a 1080 canvas (`window-measurements.json`, single/armed/960x540): 9 canvas px top and 10 bottom, i.e. about 4.5 and 5 screen px. The panel is centered by a full-rect CenterContainer (`scenes/main_menu.tscn:30-36`), so overflow would clip both ends (title above, Quit below). The pending status text is dynamic — course/car/event names, `detail`, `last_error_message`, plus an optional note (`src/boot/main_menu.gd:1061-1069`) — and wraps at font 24 canvas px, roughly 28-33 px per extra line. One additional wrapped line (roughly 30 more characters than measured) would push the panel past 1080 and shave the title and Quit button edges. Judgment: acceptable for the tested strings — all measured states fit and the captures confirm the armed banner, note line and "Confirm Discard (cannot be undone)" button are visible and legible (`single-armed-960x540.png`) — but the margin is one wrapped line deep in the state that guards a destructive action. A follow-up that trims or caps the pending status at small sizes would remove the fragility. Not a blocker against criteria A-D, which the measured evidence satisfies.

### 2. Minor — hard-coded authored values in the restore path

The compact threshold hard-codes the 16 px theme default (`16.0 * scale_factor < MENU_BODY_SCREEN_PX`, `src/boot/main_menu.gd:207`), the non-compact branch pins `default_font_size` to 16 (`main_menu.gd:209`) and panel width to 640.0 (`main_menu.gd:210`). Both match the authored scene today (`scenes/main_menu.tscn:8` `default_font_size = 16`; `:39` `custom_minimum_size = Vector2(640, 0)`), so behavior is correct and restoration is exact. If the authored theme default or panel width is ever changed, the non-compact branch would silently override it back to 16 / 640 instead of restoring it. The label and button loops do restore authored values correctly (`main_menu.gd:212-213`, `214-220`: `maxi(authored, 0)` / `maxf(base, 0)` in non-compact). Maintenance hazard only; no current defect.

### 3. Minor — action-button width floor can exceed the panel at extreme window widths

The 216/scale width floor (`main_menu.gd:218`) is a constant 216 screen px, while the panel caps at 0.84 of viewport width (`main_menu.gd:210`). Below roughly a 257 px window width the floor exceeds the panel width and the button overflows. Extreme edge case, not covered by any measurement; noted for completeness.

### 4. Informational — ceili overshoot near the threshold

Just below the compact threshold (scale 0.75), `ceili(12 / scale)` (`main_menu.gd:208`) yields up to about 12.75 rendered px (e.g. scale 0.7499: ceili(16.002) = 17, 17 x 0.7499 = 12.75), slightly above the 12 px band top. Slightly larger than requested is the safe direction for legibility; no defect.

### 5. Informational — `theme.duplicate()` assumes a non-null root theme

`panel.theme = theme.duplicate() as Theme` (`main_menu.gd:187`) would fail on a null root theme. The scene sets one (`main_menu.tscn:17`), so this cannot fire today. If the menu theme were ever removed from the scene, `_ready` would error.

## Dimension assessment

1. **Layout scaling** — Compact threshold 16 x scale < 12 (scale < 0.75) matches the intent; math verified against measurements: 960x540, scale 0.5, `ceili(12/0.5)` = 24 canvas = 12.0 screen px, measured body_font 24; panel width min(880/0.5=1760, 0.84x1920=1612.8) = 1612.8, matches measured. 1280x800, scale 0.666667, ceili(18) = 18 = 12.0 screen px; width min(1320, 1612.8) = 1320, matches measured. Labels without overrides (e.g. NameLabel, MusicLabel) are not in `_menu_font_sizes` but inherit the raised panel-theme default, so they scale too. The 16 px assumption holds today (finding 2). Differing x/y scales are handled conservatively via `minf` (`main_menu.gd:203`); at 1920x928 the measured scales (0.859445, 0.859259) differ slightly and the result is correct non-compact behavior.
2. **Resize and deferred lifetime** — `size_changed` is connected deferred (`main_menu.gd:195`); the handler guards with `is_inside_tree()` (`main_menu.gd:200`). Godot disconnects signals automatically when the menu node is freed, and a deferred call targeting a freed node is dropped safely, so scene change and window close are clean. The update touches only theme font sizes, panel width and button min sizes — never text, `_pending_discard_armed` or `_quit_armed_digest` — so a resize while a dialog state is mid-transition cannot clear or hide the armed state; it only reflows it.
3. **Pending results and armed discard** — See finding 1. Measured: candidate pending at 960x540 panel y 23, height 1033 (about 11.5 screen px margins); armed y 9, height 1061 (about 4.5/5 screen px). Both visible; the margin in armed state is thin and fragile to longer dynamic strings, quantified above.
4. **Keyboard and controller focus** — `_profile_slot.grab_focus()` (`main_menu.gd:177`) precedes the deferred layout, and the layout change does not move focus. No focus neighbors are authored in `main_menu.tscn`; neighbors are computed from layout and follow the reflow, and `custom_minimum_size` changes only change geometry. The 124-check controller suite is synthetic and ran only at a requested 960x540; physical-controller navigation at other sizes is unverified.
5. **Text length and unusual windows** — Longer strings: see finding 1 (vertical) ; horizontally the panel caps at 0.84 of viewport width and autowrap labels expand with it, so long single words remain the main horizontal risk (not exercised). Very small windows: see finding 3; height is helped by aspect expand (narrower-than-16:9 windows grow the canvas vertically). Scale near 0.75: see finding 4. DPI variations enter only through the window pixel size versus the 1920x1080 base; not measured on any HiDPI display.
6. **No regression on large screens** — At the constrained 1920x928 window, base and candidate measurements are identical in all three states: panel rects ([797,251]/640x577, [797,206]/640x667, [797,190]/640x699), canvas scale (0.859445, 0.859259), body_font 16, canvas_button unchanged. The code path agrees: scale 0.859 is non-compact, so the branch restores authored values exactly (finding 2). Confirmed.

## Side-effect check (criterion C)

The diff touches only `src/boot/main_menu.gd`. At runtime it scopes changes to `$Center/Panel`: a duplicated theme on the panel, font overrides for panel labels, and min sizes for panel-descended buttons. The Controls panel is a child of the root, not the panel (`main_menu.gd:611`), so it is untouched; the garage subtree is explicitly excluded (`main_menu.gd:190`, `193`) and all its text carries its own font overrides (`src/boot/garage_panel.gd:35-38`, `51`, `55`, ...), so it is effectively unchanged. No persisted data, node paths, scene files, or gameplay code are touched. The `[menu] main menu ready` marker remains the last statement of `_ready` (`main_menu.gd:179-182`), and the provided run logs show it printing after the change.

## Limits and unverified items

- This review ran no engine, tests, exports, or captures. All runtime evidence is the provided files, attributed as provided evidence.
- The controller suite (124 checks, 0 failures) is synthetic and ran at a single requested size, 960x540; physical controllers and other sizes are unverified.
- Captures and measurements are macOS-only; no other OS, GPU, driver, or storage configuration is covered.
- Longer dynamic strings (course/car names, error messages) beyond the tested values were not exercised; the armed-state headroom analysis in finding 1 is arithmetic plus the provided measurements.
- Window sizes other than 960x540, 1280x800 and 1920x928 (requested 1920x1080) were not measured; behavior at very small or extreme-aspect windows is analysis, not measurement.
- PNG interpretation is limited to what the renders show at their native size; small-glyph legibility on real displays is not verified.
- This review grants no approval beyond the main menu layout change in `src/boot/main_menu.gd`.

## Verdict

All four acceptance criteria are supported by the provided evidence: body text renders at 12.0 screen px at both 960x540 and 1280x800 with ordinary, pending and armed states present; the 1920x928 ordinary state matches base exactly; the change is scoped to the menu panel with the Controls panel, garage, data and gameplay untouched; and no important defect in resize lifetime, focus or geometry is supported by the evidence. The findings above are minor or informational.

Verdict: PASS
