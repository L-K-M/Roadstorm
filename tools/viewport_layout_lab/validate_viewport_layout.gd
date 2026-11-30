extends SceneTree
## Headless viewport-layout laboratory for the M3.2 split-screen slice.
##
## Run from an isolated project copy after importing resources:
##   godot --headless --fixed-fps 60 --path <project> \
##       --script res://tools/viewport_layout_lab/validate_viewport_layout.gd
##   godot ... -- --expect-failure
##
## Exercises `src/presentation/viewport_layout.gd`:
##   * structure: pure `RefCounted`, documented constants, stable refusal names;
##   * project policy: the `canvas_items`/`expand` stretch policy and the
##     1920x1080 base window;
##   * layouts: one full frame, two players side by side (landscape) and
##     stacked (portrait), three players with the bottom-right spare quadrant,
##     four players in a 2x2 grid, with exact rects at 1920x1080 and
##     1080x1920 and tiling/overlap invariants for odd window sizes;
##   * minimum size: every rendered cell is at least 480x270, boundary windows
##     pass and one-pixel-smaller windows are refused as `WINDOW_TOO_SMALL`;
##   * refusals: invalid window size, player count and HUD scale are refused
##     atomically with no viewports or anchors;
##   * HUD anchors: the per-viewport panel rect, its top-left anchor, the
##     effective scale after range and fit clamping, and the documented 150%
##     safe area;
##   * four-view readability at 1920x1080 and 150% HUD scale: four 960x540
##     cells, 60 px speed numerals, 30 px essential labels, every HUD panel
##     inside its cell and nonoverlapping;
##   * determinism: repeated calls and fresh instances produce equal
##     snapshots.
##
## `--expect-failure` deliberately records a failure so the nonzero exit path
## is observable. The bounded wrapper
## tools/viewport_layout_lab/run_viewport_layout_lab.sh runs the pass case and
## this proof.
##
## Scope: pure headless layout/anchor checks only. No rendering, no pixel or
## contrast measurement, no `SubViewport`/camera/scene wiring, no rear-view
## reorientation and no M3.2/M3 acceptance claim.

const LAYOUT_SCRIPT_PATH := "res://src/presentation/viewport_layout.gd"
const LayoutScript := preload("res://src/presentation/viewport_layout.gd")

const EXPECTED_MAJOR := 4
const EXPECTED_MINOR := 7
const EXPECTED_PATCH := 2
const EXPECTED_STATUS := "stable"
const EXPECTED_BUILD := "official"
const EXPECTED_COMMIT_PREFIX := "ed1daf0bf"

## Independent oracle for the authored HUD base (provisional `SpeedHud` values).
const BASE_HUD_CONTENT_SIZE := Vector2(360.0, 172.0)
const BASE_HUD_MARGIN := 16.0
const BASE_SPEED_FONT := 40.0
const BASE_ESSENTIAL_FONT := 20.0
## docs/GAME_DESIGN.md: at 1080p target at least 20 px essential labels and
## 32 px speed numerals within each quadrant.
const MIN_ESSENTIAL_PX := 20.0
const MIN_SPEED_PX := 32.0

const TOLERANCE := 0.01
const LANDSCAPE_WINDOW := Vector2(1920.0, 1080.0)
const PORTRAIT_WINDOW := Vector2(1080.0, 1920.0)

var _checks := 0
var _failures: Array[String] = []
var _measured: Dictionary = {}
var _finished := false


func _initialize() -> void:
	print("[viewport-layout-lab] engine ", Engine.get_version_info()["string"])
	_check_engine()

	if not ResourceLoader.exists(LAYOUT_SCRIPT_PATH):
		_record_failure("resource.exists", "missing %s" % LAYOUT_SCRIPT_PATH)
		_finish()
		return

	_run_checks()
	_finish()


# --- Check groups -----------------------------------------------------------


func _run_checks() -> void:
	_check_structure()
	_check_project_policy()
	_check_single_layout()
	_check_two_player_layouts()
	_check_three_player_layouts()
	_check_four_player_layouts()
	_check_tiling_invariants()
	_check_minimum_size_rule()
	_check_refusals()
	_check_hud_anchors()
	_check_four_view_readability()
	_check_determinism()

	if _has_user_flag("--expect-failure"):
		_check(
			false,
			"expect_failure.deliberate",
			"--expect-failure requested: proving a failing check exits nonzero"
		)


func _check_structure() -> void:
	var layout := ViewportLayout.new()
	var as_object: Object = layout
	_check(as_object is RefCounted and not (as_object is Node), "structure.refcounted_not_node", str(layout))
	_check(layout.get_script() == LayoutScript, "structure.script_attached", str(layout.get_script()))
	_check(ViewportLayout.MAX_PLAYERS == 4, "structure.max_players", str(ViewportLayout.MAX_PLAYERS))
	_check(
		_vec_close(ViewportLayout.BASE_PANEL_SIZE, Vector2(960.0, 540.0), TOLERANCE),
		"structure.base_panel_size",
		str(ViewportLayout.BASE_PANEL_SIZE)
	)
	_check(
		_vec_close(ViewportLayout.BASE_HUD_CONTENT_SIZE, BASE_HUD_CONTENT_SIZE, TOLERANCE),
		"structure.base_hud_content_size",
		str(ViewportLayout.BASE_HUD_CONTENT_SIZE)
	)
	_check(
		_near(ViewportLayout.BASE_HUD_MARGIN, BASE_HUD_MARGIN),
		"structure.base_hud_margin",
		str(ViewportLayout.BASE_HUD_MARGIN)
	)
	_check(
		_near(ViewportLayout.HUD_SCALE_MIN, 1.0),
		"structure.hud_scale_min",
		str(ViewportLayout.HUD_SCALE_MIN)
	)
	_check(
		_near(ViewportLayout.HUD_SCALE_MAX, 1.5),
		"structure.hud_scale_max",
		str(ViewportLayout.HUD_SCALE_MAX)
	)
	_check(
		_vec_close(ViewportLayout.MIN_VIEWPORT_SIZE, Vector2(480.0, 270.0), TOLERANCE),
		"structure.min_viewport_size",
		str(ViewportLayout.MIN_VIEWPORT_SIZE)
	)
	_check(
		ViewportLayout.SPARE_QUADRANT == 3,
		"structure.spare_quadrant",
		str(ViewportLayout.SPARE_QUADRANT)
	)
	_check(
		_rect_close(ViewportLayout.HUD_SAFE_AREA_150, Rect2(24.0, 24.0, 540.0, 258.0), TOLERANCE),
		"structure.hud_safe_area_150",
		str(ViewportLayout.HUD_SAFE_AREA_150)
	)
	_check(
		ViewportLayout.PROJECT_STRETCH_MODE == "canvas_items",
		"structure.project_stretch_mode_constant",
		ViewportLayout.PROJECT_STRETCH_MODE
	)
	_check(
		ViewportLayout.PROJECT_STRETCH_ASPECT == "expand",
		"structure.project_stretch_aspect_constant",
		ViewportLayout.PROJECT_STRETCH_ASPECT
	)
	_check(
		ViewportLayout.refusal_name(ViewportLayout.Refusal.NONE) == "none",
		"structure.refusal_name_none",
		ViewportLayout.refusal_name(ViewportLayout.Refusal.NONE)
	)
	_check(
		ViewportLayout.refusal_name(ViewportLayout.Refusal.INVALID_WINDOW_SIZE) == "invalid_window_size",
		"structure.refusal_name_invalid_window",
		ViewportLayout.refusal_name(ViewportLayout.Refusal.INVALID_WINDOW_SIZE)
	)
	_check(
		ViewportLayout.refusal_name(ViewportLayout.Refusal.INVALID_PLAYER_COUNT) == "invalid_player_count",
		"structure.refusal_name_invalid_player_count",
		ViewportLayout.refusal_name(ViewportLayout.Refusal.INVALID_PLAYER_COUNT)
	)
	_check(
		ViewportLayout.refusal_name(ViewportLayout.Refusal.INVALID_HUD_SCALE) == "invalid_hud_scale",
		"structure.refusal_name_invalid_hud_scale",
		ViewportLayout.refusal_name(ViewportLayout.Refusal.INVALID_HUD_SCALE)
	)
	_check(
		ViewportLayout.refusal_name(ViewportLayout.Refusal.WINDOW_TOO_SMALL) == "window_too_small",
		"structure.refusal_name_window_too_small",
		ViewportLayout.refusal_name(ViewportLayout.Refusal.WINDOW_TOO_SMALL)
	)
	_check(
		ViewportLayout.refusal_name(999) == "unknown",
		"structure.refusal_name_unknown",
		ViewportLayout.refusal_name(999)
	)


func _check_project_policy() -> void:
	var stretch_mode := str(ProjectSettings.get_setting("display/window/stretch/mode", ""))
	var stretch_aspect := str(ProjectSettings.get_setting("display/window/stretch/aspect", ""))
	var base_width := int(ProjectSettings.get_setting("display/window/size/viewport_width", 0))
	var base_height := int(ProjectSettings.get_setting("display/window/size/viewport_height", 0))
	_check(stretch_mode == ViewportLayout.PROJECT_STRETCH_MODE, "policy.stretch_mode", stretch_mode)
	_check(stretch_aspect == ViewportLayout.PROJECT_STRETCH_ASPECT, "policy.stretch_aspect", stretch_aspect)
	_check(base_width == 1920, "policy.base_width", str(base_width))
	_check(base_height == 1080, "policy.base_height", str(base_height))
	# `expand` gives the layout the full window area with no letterbox inset.
	var plan := _layout(Vector2(1600.0, 900.0), 1)
	_check(plan.is_ok(), "policy.expand_full_window_ok", str(plan.refusal))
	_check(
		_rect_close(plan.viewports[0], Rect2(0.0, 0.0, 1600.0, 900.0), TOLERANCE),
		"policy.expand_full_window",
		str(plan.viewports[0])
	)


func _check_single_layout() -> void:
	var landscape := _layout(LANDSCAPE_WINDOW, 1)
	_check(landscape.is_ok(), "single.landscape_ok", str(landscape.refusal))
	_check(landscape.viewports.size() == 1, "single.landscape_count", str(landscape.viewports.size()))
	_check(
		_rect_close(landscape.viewports[0], Rect2(0.0, 0.0, 1920.0, 1080.0), TOLERANCE),
		"single.landscape_rect",
		str(landscape.viewports[0])
	)
	_check(not landscape.has_spare, "single.landscape_no_spare", str(landscape.has_spare))
	_check(landscape.orientation_name() == "landscape", "single.landscape_orientation", landscape.orientation_name())
	_check(landscape.columns == 1 and landscape.rows == 1, "single.landscape_grid", "%dx%d" % [landscape.columns, landscape.rows])

	var portrait := _layout(PORTRAIT_WINDOW, 1)
	_check(portrait.is_ok(), "single.portrait_ok", str(portrait.refusal))
	_check(
		_rect_close(portrait.viewports[0], Rect2(0.0, 0.0, 1080.0, 1920.0), TOLERANCE),
		"single.portrait_rect",
		str(portrait.viewports[0])
	)
	_check(portrait.orientation_name() == "portrait", "single.portrait_orientation", portrait.orientation_name())

	# A square window counts as landscape.
	var square := _layout(Vector2(1000.0, 1000.0), 1)
	_check(square.is_ok() and square.orientation_name() == "landscape", "single.square_is_landscape", square.orientation_name())


func _check_two_player_layouts() -> void:
	var landscape := _layout(LANDSCAPE_WINDOW, 2)
	_check(landscape.is_ok(), "two.landscape_ok", str(landscape.refusal))
	_check(landscape.viewports.size() == 2, "two.landscape_count", str(landscape.viewports.size()))
	_check(
		_rect_close(landscape.viewports[0], Rect2(0.0, 0.0, 960.0, 1080.0), TOLERANCE),
		"two.landscape_left",
		str(landscape.viewports[0])
	)
	_check(
		_rect_close(landscape.viewports[1], Rect2(960.0, 0.0, 960.0, 1080.0), TOLERANCE),
		"two.landscape_right",
		str(landscape.viewports[1])
	)
	_check(not landscape.has_spare, "two.landscape_no_spare", str(landscape.has_spare))
	_check(landscape.columns == 2 and landscape.rows == 1, "two.landscape_grid", "%dx%d" % [landscape.columns, landscape.rows])

	var portrait := _layout(PORTRAIT_WINDOW, 2)
	_check(portrait.is_ok(), "two.portrait_ok", str(portrait.refusal))
	_check(portrait.viewports.size() == 2, "two.portrait_count", str(portrait.viewports.size()))
	_check(
		_rect_close(portrait.viewports[0], Rect2(0.0, 0.0, 1080.0, 960.0), TOLERANCE),
		"two.portrait_top",
		str(portrait.viewports[0])
	)
	_check(
		_rect_close(portrait.viewports[1], Rect2(0.0, 960.0, 1080.0, 960.0), TOLERANCE),
		"two.portrait_bottom",
		str(portrait.viewports[1])
	)
	_check(portrait.columns == 1 and portrait.rows == 2, "two.portrait_grid", "%dx%d" % [portrait.columns, portrait.rows])


func _check_three_player_layouts() -> void:
	var landscape := _layout(LANDSCAPE_WINDOW, 3)
	_check(landscape.is_ok(), "three.landscape_ok", str(landscape.refusal))
	_check(landscape.viewports.size() == 3, "three.landscape_count", str(landscape.viewports.size()))
	_check(
		_rect_close(landscape.viewports[0], Rect2(0.0, 0.0, 960.0, 540.0), TOLERANCE),
		"three.landscape_top_left",
		str(landscape.viewports[0])
	)
	_check(
		_rect_close(landscape.viewports[1], Rect2(960.0, 0.0, 960.0, 540.0), TOLERANCE),
		"three.landscape_top_right",
		str(landscape.viewports[1])
	)
	_check(
		_rect_close(landscape.viewports[2], Rect2(0.0, 540.0, 960.0, 540.0), TOLERANCE),
		"three.landscape_bottom_left",
		str(landscape.viewports[2])
	)
	_check(landscape.has_spare, "three.landscape_has_spare", str(landscape.has_spare))
	_check(
		_rect_close(landscape.spare, Rect2(960.0, 540.0, 960.0, 540.0), TOLERANCE),
		"three.landscape_spare_bottom_right",
		str(landscape.spare)
	)
	_check(_spare_not_rendered(landscape), "three.landscape_spare_not_in_viewports", str(landscape.spare))
	_check(
		_rects_cover(landscape.viewports + [landscape.spare], Rect2(Vector2.ZERO, LANDSCAPE_WINDOW)),
		"three.landscape_union_covers_window",
		""
	)

	var portrait := _layout(PORTRAIT_WINDOW, 3)
	_check(portrait.is_ok(), "three.portrait_ok", str(portrait.refusal))
	_check(portrait.viewports.size() == 3, "three.portrait_count", str(portrait.viewports.size()))
	_check(
		_rect_close(portrait.viewports[0], Rect2(0.0, 0.0, 540.0, 960.0), TOLERANCE),
		"three.portrait_top_left",
		str(portrait.viewports[0])
	)
	_check(
		_rect_close(portrait.viewports[1], Rect2(540.0, 0.0, 540.0, 960.0), TOLERANCE),
		"three.portrait_top_right",
		str(portrait.viewports[1])
	)
	_check(
		_rect_close(portrait.viewports[2], Rect2(0.0, 960.0, 540.0, 960.0), TOLERANCE),
		"three.portrait_bottom_left",
		str(portrait.viewports[2])
	)
	_check(
		_rect_close(portrait.spare, Rect2(540.0, 960.0, 540.0, 960.0), TOLERANCE),
		"three.portrait_spare_bottom_right",
		str(portrait.spare)
	)
	_check(_spare_not_rendered(portrait), "three.portrait_spare_not_in_viewports", str(portrait.spare))
	_check(
		_rects_cover(portrait.viewports + [portrait.spare], Rect2(Vector2.ZERO, PORTRAIT_WINDOW)),
		"three.portrait_union_covers_window",
		""
	)


func _check_four_player_layouts() -> void:
	var landscape := _layout(LANDSCAPE_WINDOW, 4)
	_check(landscape.is_ok(), "four.landscape_ok", str(landscape.refusal))
	_check(landscape.viewports.size() == 4, "four.landscape_count", str(landscape.viewports.size()))
	var expected_landscape := [
		Rect2(0.0, 0.0, 960.0, 540.0),
		Rect2(960.0, 0.0, 960.0, 540.0),
		Rect2(0.0, 540.0, 960.0, 540.0),
		Rect2(960.0, 540.0, 960.0, 540.0),
	]
	for index in expected_landscape.size():
		_check(
			_rect_close(landscape.viewports[index], expected_landscape[index], TOLERANCE),
			"four.landscape_cell_%d" % index,
			str(landscape.viewports[index])
		)
	_check(not landscape.has_spare, "four.landscape_no_spare", str(landscape.has_spare))
	_check(landscape.columns == 2 and landscape.rows == 2, "four.landscape_grid", "%dx%d" % [landscape.columns, landscape.rows])
	_check(
		_rects_cover(landscape.viewports, Rect2(Vector2.ZERO, LANDSCAPE_WINDOW)),
		"four.landscape_union_covers_window",
		""
	)

	var portrait := _layout(PORTRAIT_WINDOW, 4)
	_check(portrait.is_ok(), "four.portrait_ok", str(portrait.refusal))
	_check(portrait.viewports.size() == 4, "four.portrait_count", str(portrait.viewports.size()))
	var expected_portrait := [
		Rect2(0.0, 0.0, 540.0, 960.0),
		Rect2(540.0, 0.0, 540.0, 960.0),
		Rect2(0.0, 960.0, 540.0, 960.0),
		Rect2(540.0, 960.0, 540.0, 960.0),
	]
	for index in expected_portrait.size():
		_check(
			_rect_close(portrait.viewports[index], expected_portrait[index], TOLERANCE),
			"four.portrait_cell_%d" % index,
			str(portrait.viewports[index])
		)
	_check(
		_rects_cover(portrait.viewports, Rect2(Vector2.ZERO, PORTRAIT_WINDOW)),
		"four.portrait_union_covers_window",
		""
	)


func _check_tiling_invariants() -> void:
	# Odd window sizes: whole-pixel cells, remainder to the last cell, no gap
	# or overlap, full coverage.
	var cases: Array[Dictionary] = [
		{"window": Vector2(1921.0, 1081.0), "count": 2},
		{"window": Vector2(1921.0, 1081.0), "count": 3},
		{"window": Vector2(1921.0, 1081.0), "count": 4},
		{"window": Vector2(1081.0, 1921.0), "count": 2},
		{"window": Vector2(1081.0, 1921.0), "count": 3},
		{"window": Vector2(1081.0, 1921.0), "count": 4},
	]
	for index in cases.size():
		var case: Dictionary = cases[index]
		var plan: ViewportLayout.Plan = _layout(case["window"], case["count"])
		var prefix := "tiling.case_%d" % index
		_check(plan.is_ok(), prefix + ".ok", str(plan.refusal))
		var rects: Array[Rect2] = plan.viewports.duplicate()
		if plan.has_spare:
			rects.append(plan.spare)
		_check(
			_rects_cover(rects, Rect2(Vector2.ZERO, case["window"])),
			prefix + ".covers_window",
			str(case["window"])
		)
		_check(
			_cell_sizes_whole_pixels(plan),
			prefix + ".whole_pixel_cells",
			""
		)

	# The odd remainder goes to the last cell in each axis.
	var odd := _layout(Vector2(1921.0, 1081.0), 4)
	_check(_near(odd.viewports[1].size.x, 961.0), "tiling.odd_width_last_cell", str(odd.viewports[1].size.x))
	_check(_near(odd.viewports[2].size.y, 541.0), "tiling.odd_height_last_cell", str(odd.viewports[2].size.y))
	_check(_near(odd.viewports[0].size.x, 960.0), "tiling.odd_width_first_cell", str(odd.viewports[0].size.x))
	_check(_near(odd.viewports[0].size.y, 540.0), "tiling.odd_height_first_cell", str(odd.viewports[0].size.y))


func _check_minimum_size_rule() -> void:
	# Every rendered cell meets the documented minimum.
	var supported: Array[Dictionary] = [
		{"window": Vector2(1920.0, 1080.0), "count": 1},
		{"window": Vector2(1920.0, 1080.0), "count": 2},
		{"window": Vector2(1920.0, 1080.0), "count": 3},
		{"window": Vector2(1920.0, 1080.0), "count": 4},
		{"window": Vector2(1080.0, 1920.0), "count": 1},
		{"window": Vector2(1080.0, 1920.0), "count": 2},
		{"window": Vector2(1080.0, 1920.0), "count": 3},
		{"window": Vector2(1080.0, 1920.0), "count": 4},
		{"window": Vector2(960.0, 540.0), "count": 4},
		{"window": Vector2(480.0, 270.0), "count": 1},
	]
	for index in supported.size():
		var case: Dictionary = supported[index]
		var plan: ViewportLayout.Plan = _layout(case["window"], case["count"])
		var prefix := "minimum.supported_%d" % index
		_check(plan.is_ok(), prefix + ".ok", str(plan.refusal))
		for cell in plan.viewports.size():
			_check(
				plan.viewports[cell].size.x >= ViewportLayout.MIN_VIEWPORT_SIZE.x - TOLERANCE
				and plan.viewports[cell].size.y >= ViewportLayout.MIN_VIEWPORT_SIZE.y - TOLERANCE,
				prefix + ".cell_%d_min" % cell,
				str(plan.viewports[cell].size)
			)

	# Exact boundary: a 480x270 cell passes.
	var boundary := _layout(Vector2(960.0, 540.0), 4)
	_check(boundary.is_ok(), "minimum.boundary_exact_ok", str(boundary.refusal))
	_check(
		_vec_close(boundary.viewports[0].size, ViewportLayout.MIN_VIEWPORT_SIZE, TOLERANCE),
		"minimum.boundary_exact_size",
		str(boundary.viewports[0].size)
	)

	# One pixel below the minimum in the relevant axis is refused.
	var too_small: Array[Dictionary] = [
		{"window": Vector2(479.0, 270.0), "count": 1, "label": "one_player_width"},
		{"window": Vector2(480.0, 269.0), "count": 1, "label": "one_player_height"},
		{"window": Vector2(959.0, 270.0), "count": 2, "label": "two_landscape_width"},
		{"window": Vector2(960.0, 269.0), "count": 2, "label": "two_landscape_height"},
		{"window": Vector2(480.0, 539.0), "count": 2, "label": "two_portrait_height"},
		{"window": Vector2(959.0, 540.0), "count": 3, "label": "three_width"},
		{"window": Vector2(960.0, 539.0), "count": 3, "label": "three_height"},
		{"window": Vector2(959.0, 540.0), "count": 4, "label": "four_width"},
		{"window": Vector2(960.0, 539.0), "count": 4, "label": "four_height"},
	]
	for index in too_small.size():
		var case: Dictionary = too_small[index]
		var plan: ViewportLayout.Plan = _layout(case["window"], case["count"])
		_check(not plan.is_ok(), "minimum.too_small_%s.refused" % case["label"], str(plan.refusal))
		_check(
			plan.refusal == ViewportLayout.Refusal.WINDOW_TOO_SMALL,
			"minimum.too_small_%s.code" % case["label"],
			ViewportLayout.refusal_name(plan.refusal)
		)
		_check(plan.viewports.is_empty(), "minimum.too_small_%s.no_viewports" % case["label"], str(plan.viewports.size()))
		_check(plan.hud_rects.is_empty(), "minimum.too_small_%s.no_anchors" % case["label"], str(plan.hud_rects.size()))


func _check_refusals() -> void:
	var invalid_windows: Array[Dictionary] = [
		{"size": Vector2(0.0, 1080.0), "label": "zero_width"},
		{"size": Vector2(1920.0, 0.0), "label": "zero_height"},
		{"size": Vector2(-1.0, 1080.0), "label": "negative_width"},
		{"size": Vector2(1920.0, -1.0), "label": "negative_height"},
		{"size": Vector2(NAN, 1080.0), "label": "nan_width"},
		{"size": Vector2(1920.0, INF), "label": "inf_height"},
	]
	for index in invalid_windows.size():
		var case: Dictionary = invalid_windows[index]
		var plan: ViewportLayout.Plan = _layout(case["size"], 1)
		_check(not plan.is_ok(), "refusal.%s.refused" % case["label"], str(plan.refusal))
		_check(
			plan.refusal == ViewportLayout.Refusal.INVALID_WINDOW_SIZE,
			"refusal.%s.code" % case["label"],
			ViewportLayout.refusal_name(plan.refusal)
		)

	var invalid_counts: Array[int] = [0, 5, -1, 99]
	for index in invalid_counts.size():
		var plan: ViewportLayout.Plan = _layout(LANDSCAPE_WINDOW, invalid_counts[index])
		_check(not plan.is_ok(), "refusal.count_%d.refused" % invalid_counts[index], str(plan.refusal))
		_check(
			plan.refusal == ViewportLayout.Refusal.INVALID_PLAYER_COUNT,
			"refusal.count_%d.code" % invalid_counts[index],
			ViewportLayout.refusal_name(plan.refusal)
		)

	var invalid_scales: Array[Dictionary] = [
		{"scale": 0.0, "label": "zero"},
		{"scale": -1.0, "label": "negative"},
		{"scale": NAN, "label": "nan"},
		{"scale": INF, "label": "inf"},
	]
	for index in invalid_scales.size():
		var case: Dictionary = invalid_scales[index]
		var plan: ViewportLayout.Plan = _layout(LANDSCAPE_WINDOW, 2, case["scale"])
		_check(not plan.is_ok(), "refusal.scale_%s.refused" % case["label"], str(plan.refusal))
		_check(
			plan.refusal == ViewportLayout.Refusal.INVALID_HUD_SCALE,
			"refusal.scale_%s.code" % case["label"],
			ViewportLayout.refusal_name(plan.refusal)
		)


func _check_hud_anchors() -> void:
	# 100% and 150% in the canonical four-view layout.
	var plan100 := _layout(LANDSCAPE_WINDOW, 4, 1.0)
	_check_hud_plan(plan100, 1.0, "hud.four_100")
	var plan150 := _layout(LANDSCAPE_WINDOW, 4, 1.5)
	_check_hud_plan(plan150, 1.5, "hud.four_150")

	# A larger window does not grow the HUD beyond the requested scale.
	var large := _layout(LANDSCAPE_WINDOW, 1, 1.5)
	_check_hud_plan(large, 1.5, "hud.single_large_150")

	# A viewport smaller than the base clamps the effective scale to fit.
	var small := _layout(Vector2(480.0, 270.0), 1, 1.5)
	var small_scale := _expected_scale(1.5, 480.0, 270.0)
	_check(_near(small.hud_scale, small_scale), "hud.small_fit_scale", "%s vs %s" % [small.hud_scale, small_scale])
	_check(small.hud_scale < 1.5, "hud.small_fit_below_requested", str(small.hud_scale))
	_check_hud_plan(small, small_scale, "hud.small_fit")

	# A 640x360 viewport still fits the full 150%.
	var medium := _layout(Vector2(640.0, 360.0), 1, 1.5)
	_check_hud_plan(medium, 1.5, "hud.medium_150")

	# Portrait three-player fit.
	var portrait := _layout(PORTRAIT_WINDOW, 3, 1.5)
	var portrait_scale := _expected_scale(1.5, 540.0, 960.0)
	_check(_near(portrait.hud_scale, portrait_scale), "hud.portrait_fit_scale", "%s vs %s" % [portrait.hud_scale, portrait_scale])
	_check_hud_plan(portrait, portrait_scale, "hud.portrait_fit")

	# Range clamping.
	var clamped_high := _layout(LANDSCAPE_WINDOW, 4, 2.0)
	_check(_near(clamped_high.hud_scale, 1.5), "hud.clamp_high", str(clamped_high.hud_scale))
	var clamped_low := _layout(LANDSCAPE_WINDOW, 4, 0.5)
	_check(_near(clamped_low.hud_scale, 1.0), "hud.clamp_low", str(clamped_low.hud_scale))
	var quarter := _layout(LANDSCAPE_WINDOW, 4, 1.25)
	_check(_near(quarter.hud_scale, 1.25), "hud.requested_125", str(quarter.hud_scale))

	# The documented 150% safe area is the base-panel rect.
	_check(
		_rect_close(plan150.hud_safe_area, ViewportLayout.HUD_SAFE_AREA_150, TOLERANCE),
		"hud.safe_area_matches_constant",
		str(plan150.hud_safe_area)
	)
	_check(
		_rect_close(plan150.hud_safe_area, Rect2(24.0, 24.0, 540.0, 258.0), TOLERANCE),
		"hud.safe_area_150_value",
		str(plan150.hud_safe_area)
	)


func _check_hud_plan(p_plan: ViewportLayout.Plan, p_expected_scale: float, p_prefix: String) -> void:
	_check(p_plan.is_ok(), p_prefix + ".ok", str(p_plan.refusal))
	_check(
		_near(p_plan.hud_scale, p_expected_scale),
		p_prefix + ".effective_scale",
		"%s vs %s" % [p_plan.hud_scale, p_expected_scale]
	)
	var expected_area := _expected_safe_area(p_expected_scale)
	_check(
		_rect_close(p_plan.hud_safe_area, expected_area, TOLERANCE),
		p_prefix + ".safe_area",
		"%s vs %s" % [p_plan.hud_safe_area, expected_area]
	)
	_check(
		p_plan.hud_anchors.size() == p_plan.viewports.size(),
		p_prefix + ".anchor_count",
		"%d vs %d" % [p_plan.hud_anchors.size(), p_plan.viewports.size()]
	)
	_check(
		p_plan.hud_rects.size() == p_plan.viewports.size(),
		p_prefix + ".rect_count",
		"%d vs %d" % [p_plan.hud_rects.size(), p_plan.viewports.size()]
	)
	for index in p_plan.viewports.size():
		var expected_anchor: Vector2 = p_plan.viewports[index].position + p_plan.hud_safe_area.position
		_check(
			_vec_close(p_plan.hud_anchors[index], expected_anchor, TOLERANCE),
			p_prefix + ".anchor_%d" % index,
			"%s vs %s" % [p_plan.hud_anchors[index], expected_anchor]
		)
		var expected_rect := Rect2(p_plan.hud_anchors[index], p_plan.hud_safe_area.size)
		_check(
			_rect_close(p_plan.hud_rects[index], expected_rect, TOLERANCE),
			p_prefix + ".rect_%d" % index,
			"%s vs %s" % [p_plan.hud_rects[index], expected_rect]
		)
		_check(
			_rect_within(p_plan.hud_rects[index], p_plan.viewports[index]),
			p_prefix + ".rect_%d_inside_viewport" % index,
			"%s in %s" % [p_plan.hud_rects[index], p_plan.viewports[index]]
		)
		_check(
			p_plan.hud_anchors[index].x >= p_plan.viewports[index].position.x - TOLERANCE
			and p_plan.hud_anchors[index].y >= p_plan.viewports[index].position.y - TOLERANCE,
			p_prefix + ".anchor_%d_inside_viewport" % index,
			str(p_plan.hud_anchors[index])
		)
	for first in p_plan.hud_rects.size():
		for second in range(first + 1, p_plan.hud_rects.size()):
			_check(
				not _rects_intersect(p_plan.hud_rects[first], p_plan.hud_rects[second]),
				p_prefix + ".hud_no_overlap_%d_%d" % [first, second],
				"%s vs %s" % [p_plan.hud_rects[first], p_plan.hud_rects[second]]
			)


func _check_four_view_readability() -> void:
	# The M3.2/BENCHMARKS four-view readability assertion: 1920x1080, four
	# 960x540 cells, 150% HUD scale, readable essential text, every panel
	# inside its cell and nonoverlapping.
	var plan := _layout(LANDSCAPE_WINDOW, 4, 1.5)
	_check(plan.is_ok(), "readability.ok", str(plan.refusal))
	_check(plan.viewports.size() == 4, "readability.count", str(plan.viewports.size()))
	_check(_near(plan.hud_scale, 1.5), "readability.hud_scale", str(plan.hud_scale))
	_check(
		_rect_close(plan.hud_safe_area, ViewportLayout.HUD_SAFE_AREA_150, TOLERANCE),
		"readability.safe_area",
		str(plan.hud_safe_area)
	)
	var speed_font := int(round(BASE_SPEED_FONT * plan.hud_scale))
	var essential_font := int(round(BASE_ESSENTIAL_FONT * plan.hud_scale))
	_check(speed_font >= int(MIN_SPEED_PX), "readability.speed_font_minimum", str(speed_font))
	_check(essential_font >= int(MIN_ESSENTIAL_PX), "readability.essential_font_minimum", str(essential_font))
	_measured["readability_speed_font"] = speed_font
	_measured["readability_essential_font"] = essential_font

	for index in plan.viewports.size():
		_check(
			_vec_close(plan.viewports[index].size, Vector2(960.0, 540.0), TOLERANCE),
			"readability.cell_%d_base_panel_size" % index,
			str(plan.viewports[index].size)
		)
		_check(
			_rect_within(plan.hud_rects[index], plan.viewports[index]),
			"readability.hud_inside_%d" % index,
			"%s in %s" % [plan.hud_rects[index], plan.viewports[index]]
		)
		_check(
			_rect_close(
				plan.hud_rects[index],
				Rect2(
					plan.viewports[index].position + ViewportLayout.HUD_SAFE_AREA_150.position,
					ViewportLayout.HUD_SAFE_AREA_150.size
				),
				TOLERANCE
			),
			"readability.hud_anchor_150_%d" % index,
			str(plan.hud_rects[index])
		)
		var uncovered := (
			plan.viewports[index].size.x * plan.viewports[index].size.y
			- plan.hud_rects[index].size.x * plan.hud_rects[index].size.y
		)
		_check(uncovered > 0.0, "readability.uncovered_area_%d" % index, str(uncovered))
	for first in plan.hud_rects.size():
		for second in range(first + 1, plan.hud_rects.size()):
			_check(
				not _rects_intersect(plan.hud_rects[first], plan.hud_rects[second]),
				"readability.hud_no_overlap_%d_%d" % [first, second],
				""
			)

	# The same four cells at 100% keep the documented minimum text sizes.
	var plan100 := _layout(LANDSCAPE_WINDOW, 4, 1.0)
	_check(_near(plan100.hud_scale, 1.0), "readability.hud_scale_100", str(plan100.hud_scale))
	_check(
		int(round(BASE_SPEED_FONT * plan100.hud_scale)) >= int(MIN_SPEED_PX),
		"readability.speed_font_minimum_100",
		str(int(round(BASE_SPEED_FONT * plan100.hud_scale)))
	)
	_check(
		int(round(BASE_ESSENTIAL_FONT * plan100.hud_scale)) >= int(MIN_ESSENTIAL_PX),
		"readability.essential_font_minimum_100",
		str(int(round(BASE_ESSENTIAL_FONT * plan100.hud_scale)))
	)


func _check_determinism() -> void:
	var first := _layout(LANDSCAPE_WINDOW, 3, 1.5)
	var second := _layout(LANDSCAPE_WINDOW, 3, 1.5)
	_check(first.snapshot() == second.snapshot(), "determinism.repeated_call", "")

	var layout_a := ViewportLayout.new()
	var layout_b := ViewportLayout.new()
	var plan_a: ViewportLayout.Plan = layout_a.layout(PORTRAIT_WINDOW, 4, 1.25)
	var plan_b: ViewportLayout.Plan = layout_b.layout(PORTRAIT_WINDOW, 4, 1.25)
	_check(plan_a.snapshot() == plan_b.snapshot(), "determinism.instance_independence", "")

	var refused_a: ViewportLayout.Plan = layout_a.layout(Vector2(100.0, 100.0), 4)
	var refused_b: ViewportLayout.Plan = layout_b.layout(Vector2(100.0, 100.0), 4)
	_check(refused_a.snapshot() == refused_b.snapshot(), "determinism.refused_snapshot", "")


# --- Helpers ---------------------------------------------------------------


func _layout(p_window: Vector2, p_count: int, p_scale: float = 1.0) -> ViewportLayout.Plan:
	var layout := ViewportLayout.new()
	return layout.layout(p_window, p_count, p_scale)


func _expected_scale(p_requested: float, p_width: float, p_height: float) -> float:
	var fit := minf(
		p_width / (BASE_HUD_CONTENT_SIZE.x + BASE_HUD_MARGIN),
		p_height / (BASE_HUD_CONTENT_SIZE.y + BASE_HUD_MARGIN)
	)
	return minf(clampf(p_requested, 1.0, 1.5), fit)


func _expected_safe_area(p_scale: float) -> Rect2:
	return Rect2(
		Vector2(BASE_HUD_MARGIN, BASE_HUD_MARGIN) * p_scale,
		BASE_HUD_CONTENT_SIZE * p_scale
	)


func _spare_not_rendered(p_plan: ViewportLayout.Plan) -> bool:
	if not p_plan.has_spare:
		return false
	for viewport in p_plan.viewports:
		if _rect_close(viewport, p_plan.spare, TOLERANCE):
			return false
	return true


func _rects_cover(p_rects: Array, p_window: Rect2) -> bool:
	var area := 0.0
	for index in p_rects.size():
		var rect: Rect2 = p_rects[index]
		if not _rect_within(rect, p_window):
			return false
		for other_index in range(index + 1, p_rects.size()):
			if _rects_intersect(rect, p_rects[other_index]):
				return false
		area += rect.size.x * rect.size.y
	return absf(area - p_window.size.x * p_window.size.y) <= TOLERANCE


func _cell_sizes_whole_pixels(p_plan: ViewportLayout.Plan) -> bool:
	for rect in p_plan.viewports:
		if not _near(rect.size.x, round(rect.size.x)) or not _near(rect.size.y, round(rect.size.y)):
			return false
	return true


func _rect_within(p_inner: Rect2, p_outer: Rect2) -> bool:
	return (
		p_inner.position.x >= p_outer.position.x - TOLERANCE
		and p_inner.position.y >= p_outer.position.y - TOLERANCE
		and p_inner.end.x <= p_outer.end.x + TOLERANCE
		and p_inner.end.y <= p_outer.end.y + TOLERANCE
	)


func _rects_intersect(p_a: Rect2, p_b: Rect2) -> bool:
	var epsilon := 0.001
	return (
		p_a.position.x < p_b.end.x - epsilon
		and p_b.position.x < p_a.end.x - epsilon
		and p_a.position.y < p_b.end.y - epsilon
		and p_b.position.y < p_a.end.y - epsilon
	)


func _rect_close(p_a: Rect2, p_b: Rect2, p_tolerance: float) -> bool:
	return (
		absf(p_a.position.x - p_b.position.x) <= p_tolerance
		and absf(p_a.position.y - p_b.position.y) <= p_tolerance
		and absf(p_a.size.x - p_b.size.x) <= p_tolerance
		and absf(p_a.size.y - p_b.size.y) <= p_tolerance
	)


func _vec_close(p_a: Vector2, p_b: Vector2, p_tolerance: float) -> bool:
	return absf(p_a.x - p_b.x) <= p_tolerance and absf(p_a.y - p_b.y) <= p_tolerance


func _near(p_a: float, p_b: float, p_tolerance: float = TOLERANCE) -> bool:
	return absf(p_a - p_b) <= p_tolerance


func _has_user_flag(p_flag: String) -> bool:
	return p_flag in OS.get_cmdline_user_args()


func _check(p_ok: bool, p_label: String, p_detail: String = "") -> void:
	_checks += 1
	if not p_ok:
		if p_detail.is_empty():
			_failures.append(p_label)
		else:
			_failures.append("%s (%s)" % [p_label, p_detail])
		printerr("[viewport-layout-lab] FAIL: ", p_label, " ", p_detail)


func _record_failure(p_label: String, p_detail: String) -> void:
	_check(false, p_label, p_detail)


func _check_engine() -> void:
	var version: Dictionary = Engine.get_version_info()
	_check(version["major"] == EXPECTED_MAJOR, "engine.major", str(version["major"]))
	_check(version["minor"] == EXPECTED_MINOR, "engine.minor", str(version["minor"]))
	_check(version["patch"] == EXPECTED_PATCH, "engine.patch", str(version["patch"]))
	_check(version["status"] == EXPECTED_STATUS, "engine.status", str(version["status"]))
	_check(version["build"] == EXPECTED_BUILD, "engine.build", str(version["build"]))
	_check(
		String(version["hash"]).begins_with(EXPECTED_COMMIT_PREFIX),
		"engine.commit",
		str(version["hash"])
	)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	var report := {
		"schema": "roadstorm.viewport_layout_lab.validation.v1",
		"component": LAYOUT_SCRIPT_PATH,
		"engine_version": Engine.get_version_info(),
		"landscape_window": [LANDSCAPE_WINDOW.x, LANDSCAPE_WINDOW.y],
		"portrait_window": [PORTRAIT_WINDOW.x, PORTRAIT_WINDOW.y],
		"min_viewport_size": [ViewportLayout.MIN_VIEWPORT_SIZE.x, ViewportLayout.MIN_VIEWPORT_SIZE.y],
		"hud_scale_range": [ViewportLayout.HUD_SCALE_MIN, ViewportLayout.HUD_SCALE_MAX],
		"hud_safe_area_150": [
			ViewportLayout.HUD_SAFE_AREA_150.position.x,
			ViewportLayout.HUD_SAFE_AREA_150.position.y,
			ViewportLayout.HUD_SAFE_AREA_150.size.x,
			ViewportLayout.HUD_SAFE_AREA_150.size.y,
		],
		"checks_total": _checks,
		"checks_failed": _failures.size(),
		"failures": _failures,
		"measured": _measured,
		"limitations": [
			"Pure headless layout/anchor checks only; no rendering, pixel, contrast or visual readability measurement.",
			"No SubViewport, Camera3D or scene wiring; the caller attaches the rects.",
			"No rear-view reorientation, no held-input or device verification.",
			"HUD sizes mirror the provisional SpeedHud authored values; visual/contrast review is separate.",
			"The deliberate-failure case proves only that a failing check exits nonzero.",
			"No M3.2 or M3 acceptance claim; the coordinator independently verifies and integrates the slice.",
		],
	}
	print("VIEWPORT_LAYOUT_RESULT ", JSON.stringify(report))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(1 if not _failures.is_empty() else 0)
