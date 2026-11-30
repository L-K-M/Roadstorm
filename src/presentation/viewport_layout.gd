class_name ViewportLayout
extends RefCounted
## Pure split-viewport layout for one to four local players (M3.2 slice).
##
## This component turns a window size and a local player count into the rects
## used to place one shared world's `SubViewport`s, plus the per-viewport HUD
## overlay anchors. It is the layout half of docs/TECHNICAL_DESIGN.md's
## split-screen seam ("One `World3D` contains the simulation. Each local player
## gets a `SubViewport`, `Camera3D`, and panel-specific HUD state.") and of
## PLAN.md M3.2. It owns no scene, no `SubViewport`, no camera, no clock, no
## random source and no engine global state: the caller supplies the window
## size and receives plain data.
##
## Layouts. Player slots are numbered 0..`MAX_PLAYERS` - 1 and receive cells in
## reading order (left-to-right, then top-to-bottom):
##   * one player: the full window;
##   * two players: side by side in a landscape window (`width >= height`),
##     stacked top/bottom in a portrait window;
##   * three players: a 2x2 grid; slot 3 (bottom-right) is the nonrendered
##     spare quadrant, so the rendered cells are top-left, top-right and
##     bottom-left;
##   * four players: a 2x2 grid.
## A square window counts as landscape. Cell sizes are whole pixels; an odd
## remainder goes to the last cell in each axis, so the cells always tile the
## window with no gap or overlap.
##
## Minimum size. Every rendered viewport is at least `MIN_VIEWPORT_SIZE`
## (480x270, a quarter of the 960x540 authored HUD panel). A window that cannot
## give every rendered cell that size is refused as `WINDOW_TOO_SMALL`; the
## spare quadrant is nonrendered and is not itself a minimum-size consumer, but
## it shares the grid cell size. 480x270 is the smallest window for which a
## 150% HUD request still fits with an effective scale of at least 1.27, so
## speed numerals stay above 51 px and essential labels above 25 px.
##
## HUD anchors. The authored HUD base is `BASE_PANEL_SIZE` (960x540) with a
## `BASE_HUD_CONTENT_SIZE` (360x172) panel inset by `BASE_HUD_MARGIN` (16), the
## provisional `SpeedHud` values. The requested `hud_scale` is clamped to the
## documented accessibility range [`HUD_SCALE_MIN`, `HUD_SCALE_MAX`] (1.0..1.5)
## and then to the viewport fit limit, so the panel always stays inside every
## viewport. `Plan.hud_scale` reports the effective scale actually used.
## `Plan.hud_safe_area` is the viewport-relative panel rect at that scale; at
## 150% in a 960x540 viewport it is exactly `HUD_SAFE_AREA_150`
## (Rect2(24, 24, 540, 258)). `Plan.hud_anchors` are the per-viewport top-left
## panel positions and `Plan.hud_rects` the matching global rects.
##
## Stretch policy. The project uses `canvas_items` stretch with the `expand`
## aspect (see `PROJECT_STRETCH_MODE`/`PROJECT_STRETCH_ASPECT`): the window's
## full pixel area is the layout area and there is no letterbox inset. The
## caller passes the actual window size; this component does not read
## `ProjectSettings` or `DisplayServer`.
##
## Refusals. `layout()` always returns a `Plan`. `Plan.is_ok()` is false and
## `Plan.refusal` names the reason when the window size, player count or HUD
## scale is invalid or the window is too small. A refused plan carries no
## viewports or anchors. `refusal_name()` exposes stable names.
##
## Scope limits: no `SubViewport`/camera/scene wiring, no rendering, no pixel
## or readability measurement, no rear-view reorientation, and no M3.2/M3
## acceptance claim. Device verification and integrated scene wiring are
## separate.

## Window orientation. A square window is landscape.
enum Orientation {
	LANDSCAPE = 0,
	PORTRAIT = 1,
}

## Stable refusal codes returned by `layout()`.
enum Refusal {
	NONE = 0,
	## The window size is nonpositive, nonfinite or otherwise unusable.
	INVALID_WINDOW_SIZE,
	## The player count is outside 1..`MAX_PLAYERS`.
	INVALID_PLAYER_COUNT,
	## The requested HUD scale is nonpositive or nonfinite.
	INVALID_HUD_SCALE,
	## At least one rendered cell would be smaller than `MIN_VIEWPORT_SIZE`.
	WINDOW_TOO_SMALL,
}

## Maximum number of local player slots.
const MAX_PLAYERS := 4
## Authored HUD base panel, matching the provisional `SpeedHud` layout.
const BASE_PANEL_SIZE := Vector2(960.0, 540.0)
## Authored HUD contents size at 100% scale, matching `SpeedHud`.
const BASE_HUD_CONTENT_SIZE := Vector2(360.0, 172.0)
## Authored HUD top-left inset at 100% scale, matching `SpeedHud`.
const BASE_HUD_MARGIN := 16.0
## Documented lower bound of the HUD accessibility scale.
const HUD_SCALE_MIN := 1.0
## Documented upper bound of the HUD accessibility scale (150%).
const HUD_SCALE_MAX := 1.5
## Smallest rendered viewport the layout will produce.
const MIN_VIEWPORT_SIZE := Vector2(480.0, 270.0)
## Reading-order cell index of the nonrendered spare quadrant (bottom-right).
const SPARE_QUADRANT := 3
## Project stretch mode this layout assumes (`canvas_items`).
const PROJECT_STRETCH_MODE := "canvas_items"
## Project stretch aspect this layout assumes (`expand`).
const PROJECT_STRETCH_ASPECT := "expand"
## The 150%-scaled HUD panel rect inside a base 960x540 panel.
const HUD_SAFE_AREA_150 := Rect2(24.0, 24.0, 540.0, 258.0)

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.INVALID_WINDOW_SIZE: "invalid_window_size",
	Refusal.INVALID_PLAYER_COUNT: "invalid_player_count",
	Refusal.INVALID_HUD_SCALE: "invalid_hud_scale",
	Refusal.WINDOW_TOO_SMALL: "window_too_small",
}


## Immutable result of one `layout()` call.
##
## All rects are in window pixels. A refused plan has `refusal != 0`, no
## viewports and no anchors; `snapshot()` still serializes it deterministically.
class Plan extends RefCounted:
	## One of `ViewportLayout.Refusal`.
	var refusal: int = 0
	## The window size the plan was computed for.
	var window_size: Vector2 = Vector2.ZERO
	## The requested player count (1..`MAX_PLAYERS`).
	var player_count: int = 0
	## `Orientation` value.
	var orientation: int = Orientation.LANDSCAPE
	## Grid columns and rows used for the layout.
	var columns: int = 1
	var rows: int = 1
	## Rendered viewport rects in player-slot order.
	var viewports: Array[Rect2] = []
	## Nonrendered spare quadrant; valid only when `has_spare` is true.
	var spare: Rect2 = Rect2()
	## True exactly for the three-player layout.
	var has_spare: bool = false
	## Effective HUD scale after clamping to the range and the fit limit.
	var hud_scale: float = 1.0
	## Viewport-relative HUD panel rect at `hud_scale`.
	var hud_safe_area: Rect2 = Rect2()
	## Per-viewport HUD panel top-left positions.
	var hud_anchors: Array[Vector2] = []
	## Per-viewport global HUD panel rects.
	var hud_rects: Array[Rect2] = []


	func is_ok() -> bool:
		return refusal == 0


	func orientation_name() -> String:
		return "portrait" if orientation == Orientation.PORTRAIT else "landscape"


	## Deterministic serialization used by the lab and by callers that record a
	## layout. Rects become `[x, y, w, h]` arrays and vectors `[x, y]` arrays.
	func snapshot() -> Dictionary:
		return {
			"refusal": refusal,
			"window_size": [window_size.x, window_size.y],
			"player_count": player_count,
			"orientation": orientation_name(),
			"columns": columns,
			"rows": rows,
			"viewports": _rects_to_arrays(viewports),
			"spare": _rect_to_array(spare),
			"has_spare": has_spare,
			"hud_scale": hud_scale,
			"hud_safe_area": _rect_to_array(hud_safe_area),
			"hud_anchors": _vectors_to_arrays(hud_anchors),
			"hud_rects": _rects_to_arrays(hud_rects),
		}


	static func _rect_to_array(p_rect: Rect2) -> Array:
		return [p_rect.position.x, p_rect.position.y, p_rect.size.x, p_rect.size.y]


	static func _rects_to_arrays(p_rects: Array[Rect2]) -> Array:
		var out: Array = []
		for rect in p_rects:
			out.append(_rect_to_array(rect))
		return out


	static func _vectors_to_arrays(p_vectors: Array[Vector2]) -> Array:
		var out: Array = []
		for vector in p_vectors:
			out.append([vector.x, vector.y])
		return out


## Stable snake-case name for a `Refusal` code.
static func refusal_name(p_refusal: int) -> String:
	return String(REFUSAL_NAMES.get(p_refusal, "unknown"))


## Compute the split-viewport layout for `p_player_count` players in a
## `p_window_size` window at the requested `p_hud_scale`.
##
## The window size is the full pixel area supplied by the project's `expand`
## stretch policy. The returned `Plan` is plain data; the caller attaches
## `SubViewport`s, cameras and HUD overlays. See the class documentation for the
## layout, minimum-size and HUD-anchor rules.
func layout(p_window_size: Vector2, p_player_count: int, p_hud_scale: float = 1.0) -> Plan:
	var plan := Plan.new()
	plan.window_size = p_window_size
	plan.player_count = p_player_count

	if not _valid_window(p_window_size):
		plan.refusal = Refusal.INVALID_WINDOW_SIZE
		return plan
	if p_player_count < 1 or p_player_count > MAX_PLAYERS:
		plan.refusal = Refusal.INVALID_PLAYER_COUNT
		return plan
	if not is_finite(p_hud_scale) or p_hud_scale <= 0.0:
		plan.refusal = Refusal.INVALID_HUD_SCALE
		return plan

	var landscape := p_window_size.x >= p_window_size.y
	plan.orientation = Orientation.LANDSCAPE if landscape else Orientation.PORTRAIT
	var grid := _grid_for(p_player_count, landscape)
	plan.columns = grid.x
	plan.rows = grid.y

	var cells := _cell_rects(p_window_size, grid.x, grid.y)
	var viewports: Array[Rect2] = []
	for index in p_player_count:
		viewports.append(cells[index])
	plan.viewports = viewports
	if p_player_count == 3:
		plan.spare = cells[SPARE_QUADRANT]
		plan.has_spare = true

	for viewport in plan.viewports:
		if (
			viewport.size.x < MIN_VIEWPORT_SIZE.x
			or viewport.size.y < MIN_VIEWPORT_SIZE.y
		):
			plan.refusal = Refusal.WINDOW_TOO_SMALL
			plan.viewports = []
			plan.spare = Rect2()
			plan.has_spare = false
			return plan

	var smallest_width := INF
	var smallest_height := INF
	for viewport in plan.viewports:
		smallest_width = minf(smallest_width, viewport.size.x)
		smallest_height = minf(smallest_height, viewport.size.y)
	var fit := minf(
		smallest_width / (BASE_HUD_CONTENT_SIZE.x + BASE_HUD_MARGIN),
		smallest_height / (BASE_HUD_CONTENT_SIZE.y + BASE_HUD_MARGIN)
	)
	var requested := clampf(p_hud_scale, HUD_SCALE_MIN, HUD_SCALE_MAX)
	plan.hud_scale = minf(requested, fit)
	plan.hud_safe_area = Rect2(
		Vector2(BASE_HUD_MARGIN, BASE_HUD_MARGIN) * plan.hud_scale,
		BASE_HUD_CONTENT_SIZE * plan.hud_scale
	)
	for viewport in plan.viewports:
		var anchor := viewport.position + plan.hud_safe_area.position
		plan.hud_anchors.append(anchor)
		plan.hud_rects.append(Rect2(anchor, plan.hud_safe_area.size))
	return plan


static func _valid_window(p_window_size: Vector2) -> bool:
	return (
		is_finite(p_window_size.x)
		and is_finite(p_window_size.y)
		and p_window_size.x > 0.0
		and p_window_size.y > 0.0
	)


static func _grid_for(p_player_count: int, p_landscape: bool) -> Vector2i:
	match p_player_count:
		1:
			return Vector2i(1, 1)
		2:
			return Vector2i(2, 1) if p_landscape else Vector2i(1, 2)
		_:
			return Vector2i(2, 2)


## Split `p_total` whole pixels into `p_count` cell lengths. The final cell
## absorbs the remainder so the lengths always sum to `p_total`.
static func _split_lengths(p_total: int, p_count: int) -> Array[int]:
	var lengths: Array[int] = []
	if p_count <= 0:
		return lengths
	var base := p_total / p_count
	var remainder := p_total % p_count
	for index in p_count:
		lengths.append(base + (remainder if index == p_count - 1 else 0))
	return lengths


## Row-major cell rects for a `p_columns` x `p_rows` grid over the window.
static func _cell_rects(p_window_size: Vector2, p_columns: int, p_rows: int) -> Array[Rect2]:
	var widths := _split_lengths(roundi(p_window_size.x), p_columns)
	var heights := _split_lengths(roundi(p_window_size.y), p_rows)
	var rects: Array[Rect2] = []
	var y := 0.0
	for row in p_rows:
		var x := 0.0
		for column in p_columns:
			rects.append(Rect2(x, y, float(widths[column]), float(heights[row])))
			x += float(widths[column])
		y += float(heights[row])
	return rects
