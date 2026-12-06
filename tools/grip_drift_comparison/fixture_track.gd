extends RefCounted
## Immutable sampled road geometry for the J39 grip/drift comparison.
##
## A track is built once from the authored segment list of a committed handling
## fixture (`fixtures/handling/<id>.json`) or from the lab-owned mixed chain,
## which concatenates those same authored segment lists. Nothing here reads a
## car coefficient. Every array is written by `build()` and only read afterwards.
##
## Frame: the `CarState` road plane. +Y is the fixture forward (-Z world), +X is
## right, heading 0 points along +Y and a positive heading turns the nose right.
## The fixture start is the local origin with heading 0, matching the fixture
## `start_reference`. A left arc decreases the heading.
##
## After the authored geometry the lab appends one straight asphalt runoff of
## `RUNOFF_LENGTH_M` along the final tangent. It is lab scaffolding that carries
## the BENCHMARKS exit-speed and next-100 m records past the authored finish.
## Elapsed fixture time always stops at the authored finish station.

const SAMPLE_STEP_M := 1.0
const RUNOFF_LENGTH_M := 150.0
## J07 section 6 provisional transition zone. A surface boundary blends the
## lateral-grip multiplier and rolling-drag addition linearly across it.
const SURFACE_TRANSITION_M := 2.0
const WINDOW_BACK := 6
const WINDOW_AHEAD := 24

var track_id := ""
var fixture_ids: Array = []
var source_paths: Array = []
var entry_speed_m_s := 0.0
## Station of the authored finish (end of the last authored segment).
var finish_s_m := 0.0
var total_s_m := 0.0

var s := PackedFloat64Array()
var px := PackedFloat64Array()
var py := PackedFloat64Array()
var heading := PackedFloat64Array()
var curvature := PackedFloat64Array()
var half_width := PackedFloat64Array()
var surface: Array[StringName] = []
## Surface boundaries as `{s_m, from, to}`.
var surface_boundaries: Array = []
## Corners: one entry per maximal run of same-direction arcs. Keys: `id`,
## `sign` (+1 right, -1 left), `entry_s_m`, `exit_s_m`, `entry_heading_rad`,
## `exit_heading_rad`, `turn_deg`, `min_radius_m`, `fixture_id`.
var corners: Array = []
## Authored segment records for reporting.
var segments: Array = []


## Build from authored segment dictionaries (fixture JSON shape). Returns an
## empty string or an error.
func build(
	p_track_id: String, p_segments: Array, p_entry_speed_m_s: float,
	p_fixture_ids: Array, p_source_paths: Array, p_corner_fixture_ids: Array = []
) -> String:
	track_id = p_track_id
	fixture_ids = p_fixture_ids.duplicate()
	source_paths = p_source_paths.duplicate()
	entry_speed_m_s = p_entry_speed_m_s
	if p_segments.is_empty():
		return "no segments"
	var x := 0.0
	var y := 0.0
	var h := 0.0
	var station := 0.0
	_append(station, x, y, h, 0.0, float(p_segments[0]["width_m"]) * 0.5, StringName(p_segments[0]["surface_id"]))
	var corner_open := false
	var corner: Dictionary = {}
	var arc_count := 0
	for index in p_segments.size():
		var seg: Dictionary = p_segments[index]
		var kind := String(seg.get("type", ""))
		var width := float(seg.get("width_m", NAN))
		var surf := StringName(String(seg.get("surface_id", "")))
		if not is_finite(width) or width <= 0.0 or String(surf).is_empty():
			return "segment %d has no width or surface" % index
		var length := 0.0
		var sign := 0.0
		var radius := INF
		if kind == "straight":
			length = float(seg.get("length_m", NAN))
		elif kind == "arc":
			radius = float(seg.get("radius_m", NAN))
			var angle := deg_to_rad(float(seg.get("angle_deg", NAN)))
			var direction := String(seg.get("direction", ""))
			if direction == "right":
				sign = 1.0
			elif direction == "left":
				sign = -1.0
			else:
				return "segment %d has no arc direction" % index
			if not is_finite(radius) or radius <= 0.0 or not is_finite(angle) or angle <= 0.0:
				return "segment %d has an invalid arc" % index
			length = radius * angle
		else:
			return "segment %d has unknown type %s" % [index, kind]
		if not is_finite(length) or length <= 0.0:
			return "segment %d has an invalid length" % index
		segments.append({
			"index": index, "type": kind, "length_m": length,
			"radius_m": radius if kind == "arc" else null,
			"direction": String(seg.get("direction", "")) if kind == "arc" else null,
			"width_m": width, "surface_id": String(surf), "start_s_m": station,
		})
		# Corners merge consecutive arcs with the same direction.
		if kind == "arc":
			if corner_open and int(corner["sign"]) == int(sign):
				corner["min_radius_m"] = minf(float(corner["min_radius_m"]), radius)
			else:
				if corner_open:
					_close_corner(corner, station, h)
				corner_open = true
				arc_count += 1
				var fixture_tag := ""
				if arc_count - 1 < p_corner_fixture_ids.size():
					fixture_tag = String(p_corner_fixture_ids[arc_count - 1])
				corner = {
					"id": "%s.corner%d" % [track_id, corners.size() + 1],
					"sign": int(sign), "entry_s_m": station,
					"entry_heading_rad": h, "min_radius_m": radius,
					"fixture_id": fixture_tag,
				}
		elif corner_open:
			_close_corner(corner, station, h)
			corner_open = false
		var steps := int(ceil(length / SAMPLE_STEP_M - 1e-9))
		var ds := length / float(steps)
		var center := Vector2.ZERO
		var start_h := h
		var start_p := Vector2(x, y)
		if kind == "arc":
			center = start_p + sign * radius * Vector2(cos(start_h), -sin(start_h))
		for step in range(1, steps + 1):
			var travelled := ds * float(step)
			var p := Vector2.ZERO
			if kind == "straight":
				p = start_p + Vector2(sin(start_h), cos(start_h)) * travelled
				h = start_h
			else:
				h = start_h + sign * travelled / radius
				p = center - sign * radius * Vector2(cos(h), -sin(h))
			x = p.x
			y = p.y
			var sample_surface := surf
			_append(station + travelled, x, y, h, sign / radius if kind == "arc" else 0.0, width * 0.5, sample_surface)
		station += length
		# Surface boundary at the end of this segment.
		if index + 1 < p_segments.size():
			var next_surface := StringName(String(p_segments[index + 1].get("surface_id", "")))
			if next_surface != surf:
				surface_boundaries.append({"s_m": station, "from": String(surf), "to": String(next_surface)})
	if corner_open:
		_close_corner(corner, station, h)
	finish_s_m = station
	# Lab-owned runoff along the final tangent.
	var last_half := half_width[half_width.size() - 1]
	var runoff_steps := int(RUNOFF_LENGTH_M / SAMPLE_STEP_M)
	var start_runoff := Vector2(x, y)
	for step in range(1, runoff_steps + 1):
		var travelled := SAMPLE_STEP_M * float(step)
		var p := start_runoff + Vector2(sin(h), cos(h)) * travelled
		_append(station + travelled, p.x, p.y, h, 0.0, last_half, &"asphalt")
	total_s_m = station + RUNOFF_LENGTH_M
	return ""


func _append(p_s: float, p_x: float, p_y: float, p_h: float, p_k: float, p_half: float, p_surface: StringName) -> void:
	s.append(p_s)
	px.append(p_x)
	py.append(p_y)
	heading.append(p_h)
	curvature.append(p_k)
	half_width.append(p_half)
	surface.append(p_surface)


func _close_corner(corner: Dictionary, station: float, h: float) -> void:
	corner["exit_s_m"] = station
	corner["exit_heading_rad"] = h
	corner["turn_deg"] = rad_to_deg(absf(h - float(corner["entry_heading_rad"])))
	corners.append(corner.duplicate())


func count() -> int:
	return s.size()


func position(index: int) -> Vector2:
	return Vector2(px[index], py[index])


func tangent(index: int) -> Vector2:
	return Vector2(sin(heading[index]), cos(heading[index]))


func normal_right(index: int) -> Vector2:
	return Vector2(cos(heading[index]), -sin(heading[index]))


## Sample index at or below a station.
func index_at(p_s: float) -> int:
	var last := s.size() - 1
	if p_s <= s[0]:
		return 0
	if p_s >= s[last]:
		return last
	var i := int(p_s / SAMPLE_STEP_M)
	i = clampi(i, 0, last - 1)
	while i > 0 and s[i] > p_s:
		i -= 1
	while i < last - 1 and s[i + 1] <= p_s:
		i += 1
	return i


func heading_at(p_s: float) -> float:
	var i := index_at(p_s)
	if i >= s.size() - 1:
		return heading[i]
	var t := (p_s - s[i]) / maxf(s[i + 1] - s[i], 1e-9)
	return heading[i] + (heading[i + 1] - heading[i]) * t


func half_width_at(p_s: float) -> float:
	return half_width[index_at(p_s)]


## Surface multiplier pair `(lateral_grip_multiplier, rolling_drag_add_m_s2)`
## at a station, blending across each boundary over SURFACE_TRANSITION_M.
## `table` maps surface IDs to `Vector2(mu, a_add)`.
func surface_response(p_s: float, table: Dictionary) -> Vector2:
	var own: Vector2 = table.get(surface[index_at(p_s)], Vector2(1.0, 0.0))
	var half := SURFACE_TRANSITION_M * 0.5
	for boundary in surface_boundaries:
		var b_s := float(boundary["s_m"])
		if absf(p_s - b_s) < half:
			var from: Vector2 = table.get(StringName(boundary["from"]), Vector2(1.0, 0.0))
			var to: Vector2 = table.get(StringName(boundary["to"]), Vector2(1.0, 0.0))
			var t := clampf((p_s - (b_s - half)) / SURFACE_TRANSITION_M, 0.0, 1.0)
			return from.lerp(to, t)
	return own


## Ordered projection near `p_index`. Returns `[station, lateral, index,
## distance]`; lateral is positive to the right of the centerline.
func project(p: Vector2, p_index: int) -> Array:
	var best_d2 := INF
	var best_s := NAN
	var best_lat := NAN
	var best_i := p_index
	var lo := maxi(0, p_index - WINDOW_BACK)
	var hi := mini(s.size() - 2, p_index + WINDOW_AHEAD)
	for i in range(lo, hi + 1):
		var a := Vector2(px[i], py[i])
		var b := Vector2(px[i + 1], py[i + 1])
		var ab := b - a
		var len2 := ab.length_squared()
		var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0) if len2 > 0.0 else 0.0
		var q := a + ab * t
		var d2 := (p - q).length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best_i = i
			best_s = s[i] + (s[i + 1] - s[i]) * t
			var n := Vector2(ab.y, -ab.x).normalized()
			best_lat = (p - q).dot(n)
	return [best_s, best_lat, best_i, sqrt(best_d2)]


## Corner whose drift/qualification zone contains a station, or `{}`.
func corner_zone(p_s: float, lead_m: float, trail_m: float) -> Dictionary:
	for corner in corners:
		if p_s >= float(corner["entry_s_m"]) - lead_m and p_s <= float(corner["exit_s_m"]) + trail_m:
			return corner
	return {}


func describe() -> Dictionary:
	return {
		"track_id": track_id, "fixture_ids": fixture_ids.duplicate(),
		"source_paths": source_paths.duplicate(), "entry_speed_m_s": entry_speed_m_s,
		"finish_s_m": finish_s_m, "runoff_m": RUNOFF_LENGTH_M,
		"sample_step_m": SAMPLE_STEP_M, "segments": segments.duplicate(true),
		"corners": corners.duplicate(true),
		"surface_boundaries": surface_boundaries.duplicate(true),
	}
