# mistral-large-4 review of scaled solo race HUD layout

All checks complete. I have everything needed for the verdict.

## Review: solo HUD layout change (base 60c5033)

**Files reviewed:** `work/agents/solo-hud-layout/fix.patch`, `REPORT.md`, and the exact final sources in `verified/` (diffed against `git show 60c5033:...` — verified `race_world.gd`/`speed_hud.gd` match the patch plus the coordinator's two follow-ups: `_apply_layout` now consumes `get_contents_rect()` at `speed_hud.gd:431-433`, and the clarified solo-vs-local docstring at `race_world.gd:1286-1289`; the test is byte-identical to the patch).

**Overlap fixes — correct.** `_layout_solo_overlays()` (`race_world.gd:1290-1295`) places status/results/confirm at `hud_edge.x + 44` and buttons at `hud_edge.y + 32`. Base math checks out: content edge x = 16+360 = 376, +44 = 420 (old status x); bottom y = 16+172 = 188, +32 = 220 (old buttons y). At 1.5 the rect is (24,24,540x258), edge (564,282); overlays land at x=608, y=314 — clear with the original gaps. The four hardcoded positions are deleted and `_layout_solo_overlays` is the only writer (grep confirms lines 1291-1294 are the sole assignments).

**Initialization ordering — sound.** `_initialize_hud()` (called at `race_world.gd:647`) creates all four overlays then calls `_layout_solo_overlays()` at its end (line 1279) at the default scale 1.0; `_apply_solo_settings()` runs only afterward, guarded by `if local_config == null:` (line 651), and calls `set_hud_scale()` then `_layout_solo_overlays()` (lines 866-867). `_solo_settings` is assigned in `_initialize()` (line 320) before setup, and `bind_solo_profile` (line 2423) sets `_solo_profile` before that. `get_contents_rect()` is pure over `_hud_scale` (default 1.0, `speed_hud.gd:231`), safe pre-`_ready`. No null-access path.

**Coordinate spaces — consistent.** `_hud_layer` is a plain CanvasLayer with no custom transform (`race_world.gd:1235`); the SpeedHud root is full-rect anchored with zero offsets (`scenes/ui/speed_hud.tscn`, `anchors_preset = 15`), so its local coordinates coincide with hud-layer coordinates, where the four overlays are siblings. `get_contents_rect()` (`speed_hud.gd:314-315`) returns exactly what `_apply_layout` assigns to `$Contents` (lines 431-433) — the coordinator's reuse eliminates the drift risk the report itself flagged.

**Viewport behavior at 1.5 — invariant.** `project.godot:31-32` uses `canvas_items` stretch with `expand` at base 1920x1080, so the whole layer gets one uniform canvas scale; the widget/overlay relative geometry cannot change with window size. At 1.5, x=608 stays well left of the top-right minimap (left edge 1664 at base width).

**Split-screen and 1.0 — untouched.** Local path hides the solo widget (`race_world.gd:841`) and uses LocalRacePresentation's per-SubViewport HUDs (`local_race_presentation.gd:438-492`, own fit-scaled `set_hud_scale`); `_apply_solo_settings` never runs when `local_config != null`. In local mode `_initialize_hud` still lays out at 1.0, reproducing (420,18)/(420,90)/(420,200)/(20,220) bit-for-bit. The only `speed_hud.set_hud_scale` caller in solo is line 866.

**Test vs claims — covers them.** 20 checks as reported (3 init + 6 solo-1.0 + 6 solo-1.5 + 5 local). It pins exact 1.0 and local positions, the scaled rect at 1.5, and behavioral clearance at 1.5; the `has_method` guard skips only the two rect assertions on an unmodified tree while the four clearance checks still fail — consistent with the reported fail-before.

**Minor findings (none blocking):**
- Test asserts 1.5 clearance with `>=` only; the exact 608/314 positions and the 44/32 gap are not pinned (report's geometry print covers them, the test doesn't).
- Scale 1.3 is not covered by the new test (report relies on `test_race_world_seat_settings.gd`); headless geometry only, no rendered-readability or live-resize proof — both disclosed in REPORT.md.
- Pre-existing doc wording in `set_hud_scale` ("1.0 is the 960x540 base layout", `speed_hud.gd:293-294`) vs the 1920x1080 base viewport — untouched by this change, out of scope.

**VERDICT: PASS** — no important findings. The change is minimal, correctly ordered, in matching coordinate spaces, preserves 1.0 and split-screen positions exactly, and the test substantiates its claims within the disclosed headless limits. Static review only; nothing executed or written.
