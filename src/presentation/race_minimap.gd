class_name RaceMinimap
extends Control
## Presentation-only race minimap with shaped, numbered player markers.
##
## PLAN.md M5.5 slice (roadmap job J31). This is one small reusable 2D
## `Control`, not an integrated race HUD: it has no race, input, audio,
## camera or split-screen knowledge and it is never an autoload. RaceWorld
## integration (J32) and split-screen placement (J47) are later jobs. Several
## independent instances may coexist, for example one per player panel and one
## in the three-player spare quadrant.
##
## API:
##   * `set_course(progress_samples)` takes the ordered
##     `CourseProgress.ProgressSample` list from `Progress.progress_samples`.
##     It copies each sample's station and planar world position and keeps no
##     reference to the samples. Closed versus open is read from the committed
##     `sample_role` contract (`closed_seam_start`/`closed_seam_end` or
##     `open_start`/`open_end`). Setting a course clears the car markers.
##   * `update(cars)` takes an Array of at most `MAX_CARS` Dictionaries with
##     exactly these keys:
##       - `participant_id`: non-empty String or StringName, unique;
##       - exactly one of `station_m` (finite number, metres along the course)
##         or `world_position` (finite Vector3);
##       - `is_human`: bool;
##       - `slot`: int local player slot `0..3` for a human (unique among
##         humans) and `NO_SLOT` (-1) for every other car;
##       - `position_rank`: int race position `1..MAX_CARS`, unique.
##     The leader is the car whose `position_rank` is 1. When no supplied car
##     has rank 1 no leader is shown; the widget never promotes another rank.
##   * `set_hud_scale(scale)` accepts the documented accessibility range
##     `[HUD_SCALE_MIN, HUD_SCALE_MAX]` (100% to 150%), matching `SpeedHud` and
##     `ViewportLayout`. Marker, line and label sizes scale; the widget's own
##     rect is owned by the integrator.
##   * `set_label_mode(mode)` selects `LabelMode.COMPACT` (default, for a
##     quarter-panel corner map) or `LabelMode.STANDINGS` (for a large map such
##     as the three-player spare quadrant). See Markers.
## Every entry point validates before it mutates anything: a refused call
## returns false, sets `get_last_error()` and leaves the previous display
## untouched.
##
## Simulation boundary. The widget reads sample getters and the plain values
## passed to `update()`. It never holds a simulation object, never writes
## progress, ranking or car state, and owns no clock or random source. The
## minimap lab checks that a race stepped with the widget attached produces
## the same simulation digests as one stepped without it.
##
## Map. The view is top-down with world +X to the right and world +Z down,
## so world -Z points up. The course is scaled uniformly to fit the widget
## minus `BASE_PADDING` and the largest marker extent, and centred. Stations
## on a closed course wrap modulo the lap length; on an open course a station
## before the start or after the end extrapolates along the end direction,
## matching how `CourseProgress` places an open start grid. Marker centres are
## clamped into the map area so a marker is never clipped by the widget rect.
##
## Markers. Meaning never depends on color alone (docs/GAME_DESIGN.md):
##   * a local player is a large slot shape (P1 circle, P2 square,
##     P3 triangle, P4 diamond) with a dark halo, a white outline, its slot
##     color and a text tag with its player number;
##   * every other car is a small grey dot;
##   * the leader (rank 1) gets a white ring around its marker;
##   * the start/finish line is a checkered tick across the road at
##     station 0.
## Number tags depend on the label mode. In `COMPACT` a player's tag is
## `P1`..`P4`, the leader gets a separate `1st` tag and other cars stay
## untagged, so a quarter-panel map stays legible when the field is bunched
## (docs/GAME_DESIGN.md: "the shared map can simplify when space is limited").
## In `STANDINGS` every car carries its race position: players read
## `P1 3rd`, other cars `5th`, and a non-player leader `1st`.
## Tags are `Label` children created once; updates only change their text,
## visibility, size and position. Tags are placed players first (by slot),
## then the leader, then other cars (by rank), each at the first candidate
## around its marker (above, below, right, left, then diagonals) that overlaps
## no marker and no earlier tag, else at the least-overlapping candidate, and
## always clamped inside the widget. Labels use the inherited theme font so
## the integrator chooses the typeface; their size is an explicit override.
##
## Provisional authored values (subject to later visual/contrast review):
## `BASE_PANEL_MAP_SIZE` (240x160) is the suggested corner map for one 960x540
## player panel; at 150% it still clears the 150% `SpeedHud` safe area when
## anchored bottom-right with a 16 px margin. Tags are 20 px text at 100%,
## i.e. 20 px at 1080p-equivalent in a 960x540 quadrant.
##
## Explicitly unimplemented: RaceWorld wiring, a per-panel emphasis of the
## panel owner's marker, a standings list beside the spare-quadrant map,
## localization tables, high-contrast settings and visual approval.

## Marker shapes. Slots map to the first four; `DOT` is every other car.
enum MarkerShape {
	CIRCLE = 0,
	SQUARE = 1,
	TRIANGLE = 2,
	DIAMOND = 3,
	DOT = 4,
}

## Which cars carry a number tag. See the class documentation.
enum LabelMode {
	## Players `P1`..`P4`, the leader `1st`, other cars untagged.
	COMPACT = 0,
	## Every car carries its race position.
	STANDINGS = 1,
}

## Largest field the widget draws; the committed start grid has eight slots.
const MAX_CARS := 8
## Highlighted local players, one per `ViewportLayout` slot.
const MAX_LOCAL_PLAYERS := 4
## `slot` value for every car that is not a local player.
const NO_SLOT := -1
## Rank that marks the leader.
const LEADER_RANK := 1
const MIN_SAMPLES := 2
## Upper bound on accepted samples; Riviera at the game's 8 m spacing has 451.
const MAX_SAMPLES := 65536
## Documented accessibility range of the HUD scale (100% to 150%).
const HUD_SCALE_MIN := 1.0
const HUD_SCALE_MAX := 1.5
## Smallest course extent used for fitting, so a straight route still scales.
const MIN_FIT_EXTENT_M := 1.0

const KEY_PARTICIPANT_ID := "participant_id"
const KEY_STATION_M := "station_m"
const KEY_WORLD_POSITION := "world_position"
const KEY_IS_HUMAN := "is_human"
const KEY_SLOT := "slot"
const KEY_POSITION_RANK := "position_rank"
const CAR_KEYS: Array[String] = [
	KEY_PARTICIPANT_ID,
	KEY_STATION_M,
	KEY_WORLD_POSITION,
	KEY_IS_HUMAN,
	KEY_SLOT,
	KEY_POSITION_RANK,
]

## `CourseProgress` sample roles (road_transport_frame.gd sample contract).
const ROLE_CLOSED_START := "closed_seam_start"
const ROLE_CLOSED_END := "closed_seam_end"
const ROLE_OPEN_START := "open_start"
const ROLE_OPEN_END := "open_end"

const SHAPE_NAMES: Array[String] = ["circle", "square", "triangle", "diamond", "dot"]
const SLOT_SHAPES: Array[int] = [
	MarkerShape.CIRCLE,
	MarkerShape.SQUARE,
	MarkerShape.TRIANGLE,
	MarkerShape.DIAMOND,
]
## Saturated slot colors. Shape and the `P#` tag carry identity; color is a
## redundant cue.
const SLOT_COLORS: Array[Color] = [
	Color(0.24, 0.6, 1.0, 1.0), # P1 blue
	Color(1.0, 0.33, 0.3, 1.0), # P2 red
	Color(0.3, 0.86, 0.38, 1.0), # P3 green
	Color(1.0, 0.8, 0.12, 1.0), # P4 yellow
]
const LABEL_MODE_NAMES: Array[String] = ["compact", "standings"]
const PLAYER_TAG_FORMAT := "P%d"
const STANDINGS_PLAYER_TAG_FORMAT := "P%d %s"
const LEADER_TAG_TEXT := "1st"
const PLAYER_TAG_NAME_FORMAT := "PlayerTag%d"
const OTHER_TAG_NAME_FORMAT := "OtherTag%d"
const LEADER_TAG_NAME := "LeaderTag"

# Provisional base geometry at 100% scale, in 1080p-equivalent pixels. Every
# value is multiplied by the active HUD scale.
## Suggested corner map size inside one 960x540 player panel.
const BASE_PANEL_MAP_SIZE := Vector2(240.0, 160.0)
const BASE_LABEL_FONT_SIZE := 20
const BASE_PADDING := 6.0
const BASE_TRACK_WIDTH := 4.0
const BASE_TRACK_OUTLINE_WIDTH := 9.0
const BASE_START_TICK_HALF_LENGTH := 14.0
const BASE_START_TICK_WIDTH := 5.0
const START_TICK_SEGMENTS := 4
const BASE_AI_RADIUS := 5.0
const BASE_AI_OUTLINE := 1.5
const BASE_HUMAN_RADIUS := 10.0
const BASE_HUMAN_OUTLINE := 2.5
## Dark disc behind a local player's shape; covers the largest slot shape.
const BASE_HALO_RADIUS := 15.5
const BASE_LEADER_RING_GAP := 2.5
const BASE_LEADER_RING_WIDTH := 3.0
const BASE_LEADER_RING_OUTLINE := 1.0
const BASE_TAG_GAP := 3.0
const BASE_TAG_EDGE_INSET := 2.0
const BASE_TAG_BORDER := 2.0
const BASE_TAG_CORNER := 4.0
const BASE_TAG_MARGIN_H := 6.0
const BASE_TAG_MARGIN_V := 1.0
const BASE_PANEL_CORNER := 8.0
const CIRCLE_SEGMENTS := 32
## Slot shape proportions relative to `BASE_HUMAN_RADIUS`, chosen so the four
## shapes read at a similar visual weight and all fit inside the halo.
const SQUARE_HALF_FACTOR := 0.9
const TRIANGLE_RADIUS_FACTOR := 1.25
const DIAMOND_RADIUS_FACTOR := 1.2

const PANEL_BG_COLOR := Color(0.035, 0.05, 0.075, 0.6)
const PANEL_BORDER_COLOR := Color(1.0, 1.0, 1.0, 0.12)
const TRACK_COLOR := Color(0.9, 0.92, 0.95, 1.0)
const TRACK_OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.7)
const START_LIGHT_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const START_DARK_COLOR := Color(0.05, 0.05, 0.06, 1.0)
const AI_COLOR := Color(0.7, 0.72, 0.76, 1.0)
const AI_OUTLINE_COLOR := Color(0.06, 0.07, 0.09, 1.0)
const HALO_COLOR := Color(0.02, 0.025, 0.035, 0.82)
const HUMAN_OUTLINE_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const LEADER_RING_COLOR := Color(0.98, 0.98, 1.0, 1.0)
const LEADER_RING_OUTLINE_COLOR := Color(0.02, 0.025, 0.035, 1.0)
const TAG_BG_COLOR := Color(0.02, 0.03, 0.05, 0.9)
const TAG_TEXT_COLOR := Color(0.98, 0.98, 1.0, 1.0)


## One drawn car marker. Plain presentation data derived from `update()`.
class MarkerRecord extends RefCounted:
	var participant_id := ""
	var is_human := false
	var slot := NO_SLOT
	var rank := 0
	var shape: int = MarkerShape.DOT
	var leader := false
	## Planar course-space point (world x, world z).
	var course_point := Vector2.ZERO
	## Widget-local centre after fitting and clamping.
	var center := Vector2.ZERO
	## Radius of the marker body (halo for a player, outlined dot otherwise).
	var body_extent := 0.0
	## Radius including the leader ring when present.
	var extent := 0.0


var _has_course := false
var _closed := false
var _lap_length_m := 0.0
var _stations := PackedFloat64Array()
var _course_points := PackedVector2Array()
var _bounds := Rect2()
var _start_across := Vector2.RIGHT
var _start_direction := Vector2.UP
var _end_direction := Vector2.UP
var _markers: Array[MarkerRecord] = []
var _hud_scale := 1.0
var _label_mode: int = LabelMode.COMPACT
var _last_error := ""
var _update_count := 0

var _map_rect := Rect2()
var _map_scale := 0.0
var _map_origin := Vector2.ZERO
var _screen_points := PackedVector2Array()
var _player_tags: Array[Label] = []
var _other_tags: Array[Label] = []
var _leader_tag: Label = null
var _background := StyleBoxFlat.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for index in range(MAX_LOCAL_PLAYERS):
		_player_tags.append(_make_tag(PLAYER_TAG_NAME_FORMAT % (index + 1), PLAYER_TAG_FORMAT % (index + 1)))
	_leader_tag = _make_tag(LEADER_TAG_NAME, LEADER_TAG_TEXT)
	for index in range(MAX_CARS):
		_other_tags.append(_make_tag(OTHER_TAG_NAME_FORMAT % (index + 1), ordinal(index + 1)))
	_apply_scale_styles()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_THEME_CHANGED:
		_relayout()


# --- Public API --------------------------------------------------------------


## Shape used for local player `p_slot` (`0..MAX_LOCAL_PLAYERS - 1`), or
## `MarkerShape.DOT` for any other value. Panel player markers can reuse it.
static func slot_shape(p_slot: int) -> int:
	if p_slot < 0 or p_slot >= SLOT_SHAPES.size():
		return MarkerShape.DOT
	return SLOT_SHAPES[p_slot]


## Redundant slot color for local player `p_slot`, or `AI_COLOR`.
static func slot_color(p_slot: int) -> Color:
	if p_slot < 0 or p_slot >= SLOT_COLORS.size():
		return AI_COLOR
	return SLOT_COLORS[p_slot]


## Stable lowercase name of a `MarkerShape` value, or "unknown".
static func shape_name(p_shape: int) -> String:
	if p_shape < 0 or p_shape >= SHAPE_NAMES.size():
		return "unknown"
	return SHAPE_NAMES[p_shape]


## English ordinal for a race position: 1st, 2nd, 3rd, 4th ... 11th, 21st.
static func ordinal(p_rank: int) -> String:
	var suffix := "th"
	var tens := p_rank % 100
	if tens < 11 or tens > 13:
		match p_rank % 10:
			1:
				suffix = "st"
			2:
				suffix = "nd"
			3:
				suffix = "rd"
	return "%d%s" % [p_rank, suffix]


## Outline polygon of `p_shape` centred on the origin, used for drawing.
## `p_radius` is the nominal marker radius; see the shape factors.
static func marker_polygon(p_shape: int, p_radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	match p_shape:
		MarkerShape.SQUARE:
			var half := p_radius * SQUARE_HALF_FACTOR
			points.append(Vector2(-half, -half))
			points.append(Vector2(half, -half))
			points.append(Vector2(half, half))
			points.append(Vector2(-half, half))
		MarkerShape.TRIANGLE:
			# Apex up, centroid on the origin.
			var radius := p_radius * TRIANGLE_RADIUS_FACTOR
			for index in range(3):
				var angle := -PI * 0.5 + TAU * float(index) / 3.0
				points.append(Vector2(cos(angle), sin(angle)) * radius)
		MarkerShape.DIAMOND:
			var radius := p_radius * DIAMOND_RADIUS_FACTOR
			points.append(Vector2(0.0, -radius))
			points.append(Vector2(radius, 0.0))
			points.append(Vector2(0.0, radius))
			points.append(Vector2(-radius, 0.0))
		_:
			for index in range(CIRCLE_SEGMENTS):
				var angle := TAU * float(index) / float(CIRCLE_SEGMENTS)
				points.append(Vector2(cos(angle), sin(angle)) * p_radius)
	return points


func get_last_error() -> String:
	return _last_error


func get_hud_scale() -> float:
	return _hud_scale


func has_course() -> bool:
	return _has_course


func get_label_mode() -> int:
	return _label_mode


## Select which cars carry a number tag (`LabelMode`).
func set_label_mode(p_mode: int) -> bool:
	if p_mode < 0 or p_mode >= LABEL_MODE_NAMES.size():
		return _reject("label mode must be a LabelMode value, got %d" % p_mode)
	_label_mode = p_mode
	_last_error = ""
	_layout_markers()
	return true


## Set the course from `CourseProgress.Progress.progress_samples`.
func set_course(p_samples: Array) -> bool:
	var count := p_samples.size()
	if count < MIN_SAMPLES or count > MAX_SAMPLES:
		return _reject("progress_samples must contain %d..%d samples, got %d" % [MIN_SAMPLES, MAX_SAMPLES, count])
	var stations := PackedFloat64Array()
	var points := PackedVector2Array()
	stations.resize(count)
	points.resize(count)
	var first_role := ""
	var last_role := ""
	var start_forward := Vector3.ZERO
	var start_right := Vector3.ZERO
	var end_forward := Vector3.ZERO
	for index in range(count):
		var raw: Variant = p_samples[index]
		if not (raw is CourseProgress.ProgressSample):
			return _reject("progress_samples[%d] is not a CourseProgress.ProgressSample" % index)
		var sample: CourseProgress.ProgressSample = raw
		var station := sample.station_s
		var sample_position := sample.position
		if not is_finite(station) or not sample_position.is_finite():
			return _reject("progress_samples[%d] has a nonfinite station or position" % index)
		if index == 0 and station != 0.0:
			return _reject("progress_samples[0] must start at station 0, got %s" % station)
		if index > 0 and station <= stations[index - 1]:
			return _reject("progress_samples[%d] station is not strictly increasing" % index)
		stations[index] = station
		points[index] = Vector2(sample_position.x, sample_position.z)
		if index == 0:
			first_role = sample.sample_role
			start_forward = sample.forward
			start_right = sample.right
		if index == count - 1:
			last_role = sample.sample_role
			end_forward = sample.forward
	var closed := false
	if first_role == ROLE_CLOSED_START and last_role == ROLE_CLOSED_END:
		closed = true
	elif first_role != ROLE_OPEN_START or last_role != ROLE_OPEN_END:
		return _reject("sample roles '%s'..'%s' are neither a closed seam nor an open route" % [first_role, last_role])
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	if bounds.size.x <= 0.0 and bounds.size.y <= 0.0:
		return _reject("progress_samples have no planar extent")

	_has_course = true
	_closed = closed
	_lap_length_m = stations[count - 1]
	_stations = stations
	_course_points = points
	_bounds = bounds
	_start_direction = _planar_direction(start_forward, points[1] - points[0])
	_end_direction = _planar_direction(end_forward, points[count - 1] - points[count - 2])
	_start_across = _planar_direction(start_right, _start_direction.orthogonal())
	_markers.clear()
	_last_error = ""
	_relayout()
	return true


## Replace the drawn cars. See the class documentation for the record shape.
func update(p_cars: Array) -> bool:
	if not _has_course:
		return _reject("set_course must succeed before update")
	if p_cars.size() > MAX_CARS:
		return _reject("at most %d cars are drawn, got %d" % [MAX_CARS, p_cars.size()])
	var markers: Array[MarkerRecord] = []
	var seen_ids := {}
	var seen_ranks := {}
	var seen_slots := {}
	for index in range(p_cars.size()):
		var raw: Variant = p_cars[index]
		if typeof(raw) != TYPE_DICTIONARY:
			return _reject("cars[%d] must be a Dictionary" % index)
		var record: Dictionary = raw
		for key: Variant in record:
			if typeof(key) != TYPE_STRING or not CAR_KEYS.has(key):
				return _reject("cars[%d] has unknown key '%s'" % [index, str(key)])
		for key in [KEY_PARTICIPANT_ID, KEY_IS_HUMAN, KEY_SLOT, KEY_POSITION_RANK]:
			if not record.has(key):
				return _reject("cars[%d] is missing '%s'" % [index, key])

		var id_value: Variant = record[KEY_PARTICIPANT_ID]
		if typeof(id_value) != TYPE_STRING and typeof(id_value) != TYPE_STRING_NAME:
			return _reject("cars[%d].participant_id must be a String" % index)
		var participant_id := str(id_value)
		if participant_id.strip_edges().is_empty():
			return _reject("cars[%d].participant_id is empty" % index)
		if seen_ids.has(participant_id):
			return _reject("cars[%d].participant_id '%s' is duplicated" % [index, participant_id])
		seen_ids[participant_id] = true

		if typeof(record[KEY_IS_HUMAN]) != TYPE_BOOL:
			return _reject("cars[%d].is_human must be a bool" % index)
		var is_human: bool = record[KEY_IS_HUMAN]

		if typeof(record[KEY_SLOT]) != TYPE_INT:
			return _reject("cars[%d].slot must be an int" % index)
		var slot: int = record[KEY_SLOT]
		if is_human:
			if slot < 0 or slot >= MAX_LOCAL_PLAYERS:
				return _reject("cars[%d].slot %d is outside the local player slots 0..%d" % [index, slot, MAX_LOCAL_PLAYERS - 1])
			if seen_slots.has(slot):
				return _reject("cars[%d].slot %d is duplicated" % [index, slot])
			seen_slots[slot] = true
		elif slot != NO_SLOT:
			return _reject("cars[%d] is not human, so slot must be %d, got %d" % [index, NO_SLOT, slot])

		if typeof(record[KEY_POSITION_RANK]) != TYPE_INT:
			return _reject("cars[%d].position_rank must be an int" % index)
		var rank: int = record[KEY_POSITION_RANK]
		if rank < 1 or rank > MAX_CARS:
			return _reject("cars[%d].position_rank %d is outside 1..%d" % [index, rank, MAX_CARS])
		if seen_ranks.has(rank):
			return _reject("cars[%d].position_rank %d is duplicated" % [index, rank])
		seen_ranks[rank] = true

		var has_station := record.has(KEY_STATION_M)
		var has_world := record.has(KEY_WORLD_POSITION)
		if has_station == has_world:
			return _reject("cars[%d] needs exactly one of station_m or world_position" % index)
		var course_point := Vector2.ZERO
		if has_station:
			var station_value: Variant = record[KEY_STATION_M]
			if typeof(station_value) != TYPE_FLOAT and typeof(station_value) != TYPE_INT:
				return _reject("cars[%d].station_m must be a number" % index)
			var station := float(station_value)
			if not is_finite(station):
				return _reject("cars[%d].station_m is not finite" % index)
			course_point = _course_point_at_station(station)
		else:
			var world_value: Variant = record[KEY_WORLD_POSITION]
			if typeof(world_value) != TYPE_VECTOR3:
				return _reject("cars[%d].world_position must be a Vector3" % index)
			var world: Vector3 = world_value
			if not world.is_finite():
				return _reject("cars[%d].world_position is not finite" % index)
			course_point = Vector2(world.x, world.z)

		var marker := MarkerRecord.new()
		marker.participant_id = participant_id
		marker.is_human = is_human
		marker.slot = slot
		marker.rank = rank
		marker.shape = slot_shape(slot) if is_human else MarkerShape.DOT
		marker.leader = rank == LEADER_RANK
		marker.course_point = course_point
		markers.append(marker)

	_markers = markers
	_update_count += 1
	_last_error = ""
	_layout_markers()
	return true


## Set the HUD scale within `[HUD_SCALE_MIN, HUD_SCALE_MAX]`.
func set_hud_scale(p_scale: float) -> bool:
	if not is_finite(p_scale) or p_scale < HUD_SCALE_MIN or p_scale > HUD_SCALE_MAX:
		return _reject("hud scale must be finite and within [%s, %s], got %s" % [HUD_SCALE_MIN, HUD_SCALE_MAX, p_scale])
	_hud_scale = p_scale
	_last_error = ""
	_apply_scale_styles()
	_relayout()
	return true


## Deterministic description of the current layout for labs and integrators.
## Rects are widget-local `[x, y, w, h]`; points are `[x, y]`.
func snapshot() -> Dictionary:
	var markers: Array = []
	var leader_id := ""
	for marker in _markers:
		if marker.leader:
			leader_id = marker.participant_id
		markers.append({
			"participant_id": marker.participant_id,
			"is_human": marker.is_human,
			"slot": marker.slot,
			"rank": marker.rank,
			"shape": shape_name(marker.shape),
			"leader": marker.leader,
			"highlighted": marker.is_human,
			"center": [marker.center.x, marker.center.y],
			"body_extent": marker.body_extent,
			"extent": marker.extent,
		})
	var labels: Array = []
	for label in _all_tags():
		var minimum := label.get_minimum_size()
		labels.append({
			"name": String(label.name),
			"text": label.text,
			"visible": label.visible,
			"rect": _rect_array(label.get_rect()),
			"font_size": label.get_theme_font_size("font_size"),
			"minimum_size": [minimum.x, minimum.y],
		})
	var tick := _start_tick_endpoints()
	return {
		"schema": "roadstorm.race_minimap.snapshot.v1",
		"has_course": _has_course,
		"closed": _closed,
		"sample_count": _stations.size(),
		"lap_length_m": _lap_length_m,
		"hud_scale": _hud_scale,
		"label_mode": LABEL_MODE_NAMES[_label_mode],
		"size": [size.x, size.y],
		"map_rect": _rect_array(_map_rect),
		"map_scale_px_per_m": _map_scale,
		"start_finish": {
			"a": [tick[0].x, tick[0].y],
			"b": [tick[1].x, tick[1].y],
			"half_width": _start_tick_outline_width() * 0.5,
		},
		"leader_id": leader_id,
		"markers": markers,
		"labels": labels,
		"update_count": _update_count,
	}


# --- Course mapping ----------------------------------------------------------


func _course_point_at_station(p_station: float) -> Vector2:
	var count := _stations.size()
	var station := p_station
	if _closed:
		station = fposmod(p_station, _lap_length_m)
	elif p_station <= 0.0:
		return _course_points[0] + _start_direction * p_station
	elif p_station >= _lap_length_m:
		return _course_points[count - 1] + _end_direction * (p_station - _lap_length_m)
	# Upper bound: stations[index - 1] <= station < stations[index].
	var index := clampi(_stations.bsearch(station, false), 1, count - 1)
	var start := _stations[index - 1]
	var span := _stations[index] - start
	var weight := clampf((station - start) / span, 0.0, 1.0)
	return _course_points[index - 1].lerp(_course_points[index], weight)


static func _planar_direction(p_vector: Vector3, p_fallback: Vector2) -> Vector2:
	var planar := Vector2(p_vector.x, p_vector.z)
	if planar.length() > 1.0e-6:
		return planar.normalized()
	if p_fallback.length() > 1.0e-6:
		return p_fallback.normalized()
	return Vector2.UP


func _to_screen(p_course_point: Vector2) -> Vector2:
	return _map_origin + p_course_point * _map_scale


# --- Layout ------------------------------------------------------------------


## Full layout: refit the course to the widget, then place markers and tags.
## Runs on course, scale, size and theme changes.
func _relayout() -> void:
	_fit_map()
	_layout_markers()


func _fit_map() -> void:
	var ui_scale := _hud_scale
	var inset := BASE_PADDING * ui_scale + _largest_marker_extent()
	_map_rect = Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0)
	var available := Vector2(maxf(_map_rect.size.x, 1.0), maxf(_map_rect.size.y, 1.0))
	_screen_points = PackedVector2Array()
	if _has_course:
		var extent := Vector2(maxf(_bounds.size.x, MIN_FIT_EXTENT_M), maxf(_bounds.size.y, MIN_FIT_EXTENT_M))
		_map_scale = minf(available.x / extent.x, available.y / extent.y)
		var drawn := _bounds.size * _map_scale
		_map_origin = _map_rect.position + (available - drawn) * 0.5 - _bounds.position * _map_scale
		_screen_points.resize(_course_points.size())
		for index in range(_course_points.size()):
			_screen_points[index] = _to_screen(_course_points[index])
	else:
		_map_scale = 0.0
		_map_origin = _map_rect.position


## Marker and tag placement only; `update()` and label-mode changes use this
## so a per-tick update does not refit every course point.
func _layout_markers() -> void:
	var available := Vector2(maxf(_map_rect.size.x, 1.0), maxf(_map_rect.size.y, 1.0))
	var clamp_rect := Rect2(_map_rect.position, available)
	for marker in _markers:
		var center := _to_screen(marker.course_point)
		marker.center = Vector2(
			clampf(center.x, clamp_rect.position.x, clamp_rect.end.x),
			clampf(center.y, clamp_rect.position.y, clamp_rect.end.y)
		)
		marker.body_extent = _body_extent(marker.is_human)
		marker.extent = _leader_extent(marker.is_human) if marker.leader else marker.body_extent
	_place_tags()
	queue_redraw()


func _body_extent(p_is_human: bool) -> float:
	if p_is_human:
		return BASE_HALO_RADIUS * _hud_scale
	return (BASE_AI_RADIUS + BASE_AI_OUTLINE) * _hud_scale


func _leader_ring_radius(p_is_human: bool) -> float:
	return _body_extent(p_is_human) + (BASE_LEADER_RING_GAP + BASE_LEADER_RING_WIDTH * 0.5) * _hud_scale


func _leader_extent(p_is_human: bool) -> float:
	return _leader_ring_radius(p_is_human) + (BASE_LEADER_RING_WIDTH * 0.5 + BASE_LEADER_RING_OUTLINE) * _hud_scale


func _largest_marker_extent() -> float:
	return maxf(_leader_extent(true), BASE_START_TICK_HALF_LENGTH * _hud_scale)


func _place_tags() -> void:
	for tag in _all_tags():
		tag.visible = false
	var obstacles: Array[Rect2] = []
	var players: Array[MarkerRecord] = []
	var others: Array[MarkerRecord] = []
	var leader: MarkerRecord = null
	for marker in _markers:
		obstacles.append(_marker_rect(marker))
		if marker.is_human:
			players.append(marker)
		elif not marker.leader:
			others.append(marker)
		if marker.leader:
			leader = marker
	players.sort_custom(func(first: MarkerRecord, second: MarkerRecord) -> bool: return first.slot < second.slot)
	others.sort_custom(func(first: MarkerRecord, second: MarkerRecord) -> bool: return first.rank < second.rank)
	var standings := _label_mode == LabelMode.STANDINGS
	for marker in players:
		var tag := _player_tags[marker.slot]
		if standings:
			tag.text = STANDINGS_PLAYER_TAG_FORMAT % [marker.slot + 1, ordinal(marker.rank)]
		else:
			tag.text = PLAYER_TAG_FORMAT % (marker.slot + 1)
		_place_tag(tag, marker, obstacles)
	# A player leader already reads "P# 1st" in standings mode.
	if leader != null and not (standings and leader.is_human):
		_place_tag(_leader_tag, leader, obstacles)
	if not standings:
		return
	for index in range(others.size()):
		var tag := _other_tags[index]
		tag.text = ordinal(others[index].rank)
		_place_tag(tag, others[index], obstacles)


func _place_tag(p_tag: Label, p_marker: MarkerRecord, p_obstacles: Array[Rect2]) -> void:
	p_tag.reset_size()
	var tag_size := p_tag.size
	var gap := BASE_TAG_GAP * _hud_scale
	var reach := p_marker.extent + gap
	var center := p_marker.center
	var half := tag_size * 0.5
	var candidates: Array[Vector2] = [
		Vector2(center.x - half.x, center.y - reach - tag_size.y),
		Vector2(center.x - half.x, center.y + reach),
		Vector2(center.x + reach, center.y - half.y),
		Vector2(center.x - reach - tag_size.x, center.y - half.y),
		Vector2(center.x + reach, center.y - reach - tag_size.y),
		Vector2(center.x - reach - tag_size.x, center.y - reach - tag_size.y),
		Vector2(center.x + reach, center.y + reach),
		Vector2(center.x - reach - tag_size.x, center.y + reach),
	]
	var inset := BASE_TAG_EDGE_INSET * _hud_scale
	var best := Rect2()
	var best_overlap := INF
	for candidate in candidates:
		var tag_position := Vector2(
			clampf(candidate.x, inset, maxf(inset, size.x - inset - tag_size.x)),
			clampf(candidate.y, inset, maxf(inset, size.y - inset - tag_size.y))
		)
		var rect := Rect2(tag_position, tag_size)
		var overlap := 0.0
		for obstacle in p_obstacles:
			overlap += rect.intersection(obstacle).get_area()
		if overlap < best_overlap:
			best = rect
			best_overlap = overlap
		if overlap <= 0.0:
			break
	p_tag.position = best.position
	p_tag.visible = true
	p_obstacles.append(best)


func _marker_rect(p_marker: MarkerRecord) -> Rect2:
	var extent := Vector2(p_marker.extent, p_marker.extent)
	return Rect2(p_marker.center - extent, extent * 2.0)


func _make_tag(p_name: String, p_text: String) -> Label:
	var tag := Label.new()
	tag.name = p_name
	tag.text = p_text
	tag.visible = false
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.clip_text = false
	tag.add_theme_color_override("font_color", TAG_TEXT_COLOR)
	add_child(tag)
	return tag


func _all_tags() -> Array[Label]:
	var tags: Array[Label] = []
	tags.append_array(_player_tags)
	tags.append(_leader_tag)
	tags.append_array(_other_tags)
	return tags


func _apply_scale_styles() -> void:
	var ui_scale := _hud_scale
	var font_size := roundi(float(BASE_LABEL_FONT_SIZE) * ui_scale)
	for index in range(_player_tags.size()):
		_style_tag(_player_tags[index], SLOT_COLORS[index], font_size)
	_style_tag(_leader_tag, LEADER_RING_COLOR, font_size)
	for tag in _other_tags:
		_style_tag(tag, AI_COLOR, font_size)
	_background = StyleBoxFlat.new()
	_background.bg_color = PANEL_BG_COLOR
	_background.border_color = PANEL_BORDER_COLOR
	_background.set_border_width_all(1)
	_background.set_corner_radius_all(roundi(BASE_PANEL_CORNER * ui_scale))


func _style_tag(p_tag: Label, p_border: Color, p_font_size: int) -> void:
	var ui_scale := _hud_scale
	var style := StyleBoxFlat.new()
	style.bg_color = TAG_BG_COLOR
	style.border_color = p_border
	style.set_border_width_all(maxi(1, roundi(BASE_TAG_BORDER * ui_scale)))
	style.set_corner_radius_all(roundi(BASE_TAG_CORNER * ui_scale))
	style.content_margin_left = roundf(BASE_TAG_MARGIN_H * ui_scale)
	style.content_margin_right = roundf(BASE_TAG_MARGIN_H * ui_scale)
	style.content_margin_top = roundf(BASE_TAG_MARGIN_V * ui_scale)
	style.content_margin_bottom = roundf(BASE_TAG_MARGIN_V * ui_scale)
	p_tag.add_theme_stylebox_override("normal", style)
	p_tag.add_theme_font_size_override("font_size", p_font_size)


# --- Drawing -----------------------------------------------------------------


func _draw() -> void:
	if size.x < 1.0 or size.y < 1.0:
		return
	draw_style_box(_background, Rect2(Vector2.ZERO, size))
	if not _has_course or _screen_points.size() < MIN_SAMPLES:
		return
	var ui_scale := _hud_scale
	draw_polyline(_screen_points, TRACK_OUTLINE_COLOR, BASE_TRACK_OUTLINE_WIDTH * ui_scale, true)
	draw_polyline(_screen_points, TRACK_COLOR, BASE_TRACK_WIDTH * ui_scale, true)
	_draw_start_tick()
	for marker in _draw_order():
		_draw_marker(marker)


func _start_tick_endpoints() -> Array[Vector2]:
	if not _has_course or _screen_points.is_empty():
		return [Vector2.ZERO, Vector2.ZERO]
	var half := BASE_START_TICK_HALF_LENGTH * _hud_scale
	var center := _screen_points[0]
	return [center - _start_across * half, center + _start_across * half]


func _start_tick_outline_width() -> float:
	return (BASE_START_TICK_WIDTH + 2.0) * _hud_scale


func _draw_start_tick() -> void:
	var ends := _start_tick_endpoints()
	var ui_scale := _hud_scale
	draw_line(ends[0], ends[1], START_DARK_COLOR, _start_tick_outline_width(), true)
	for index in range(START_TICK_SEGMENTS):
		var from := ends[0].lerp(ends[1], float(index) / float(START_TICK_SEGMENTS))
		var to := ends[0].lerp(ends[1], float(index + 1) / float(START_TICK_SEGMENTS))
		var color := START_LIGHT_COLOR if index % 2 == 0 else START_DARK_COLOR
		draw_line(from, to, color, BASE_START_TICK_WIDTH * ui_scale, false)


## Other cars first, then players; within each group the better-placed car is
## drawn last so it stays on top.
func _draw_order() -> Array[MarkerRecord]:
	var ordered: Array[MarkerRecord] = []
	ordered.append_array(_markers)
	ordered.sort_custom(func(first: MarkerRecord, second: MarkerRecord) -> bool:
		if first.is_human != second.is_human:
			return not first.is_human
		return first.rank > second.rank
	)
	return ordered


func _draw_marker(p_marker: MarkerRecord) -> void:
	var ui_scale := _hud_scale
	var center := p_marker.center
	if p_marker.is_human:
		draw_circle(center, BASE_HALO_RADIUS * ui_scale, HALO_COLOR, true, -1.0, true)
		var polygon := marker_polygon(p_marker.shape, BASE_HUMAN_RADIUS * ui_scale)
		for index in range(polygon.size()):
			polygon[index] += center
		draw_colored_polygon(polygon, slot_color(p_marker.slot))
		var outline := polygon.duplicate()
		outline.append(polygon[0])
		draw_polyline(outline, HUMAN_OUTLINE_COLOR, BASE_HUMAN_OUTLINE * ui_scale, true)
	else:
		draw_circle(center, (BASE_AI_RADIUS + BASE_AI_OUTLINE) * ui_scale, AI_OUTLINE_COLOR, true, -1.0, true)
		draw_circle(center, BASE_AI_RADIUS * ui_scale, AI_COLOR, true, -1.0, true)
	if p_marker.leader:
		var radius := _leader_ring_radius(p_marker.is_human)
		draw_arc(center, radius, 0.0, TAU, CIRCLE_SEGMENTS * 2, LEADER_RING_OUTLINE_COLOR, (BASE_LEADER_RING_WIDTH + BASE_LEADER_RING_OUTLINE * 2.0) * ui_scale, true)
		draw_arc(center, radius, 0.0, TAU, CIRCLE_SEGMENTS * 2, LEADER_RING_COLOR, BASE_LEADER_RING_WIDTH * ui_scale, true)


# --- Helpers -----------------------------------------------------------------


func _reject(p_error: String) -> bool:
	_last_error = p_error
	return false


static func _rect_array(p_rect: Rect2) -> Array:
	return [p_rect.position.x, p_rect.position.y, p_rect.size.x, p_rect.size.y]
