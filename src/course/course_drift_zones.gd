class_name CourseDriftZones
extends RefCounted
## Read-only authored drift-turn policy resolved against a validated road table.
## This module never changes the road source, progress, physics or learning data.

const SCHEMA := "roadstorm.drift_zones.v1"
const Surge := preload("res://src/simulation/surge_policy.gd")
const MIN_ABS_HEADING_DELTA_DEG := Surge.MIN_HEADING_CHANGE
const MIN_LENGTH_M := Surge.MIN_PROGRESS
const EPSILON := 1e-6

enum Refusal {
	BAD_CONFIG,
	BAD_ROAD,
	BAD_TABLE,
	COURSE_MISMATCH,
	REVISION_MISMATCH,
	OPEN_COURSE,
	BAD_ZONE,
	BAD_SIGN,
	BAD_FRACTIONS,
	UNKNOWN_SECTION,
	MAPPING_MISMATCH,
	MIXED_SIGN,
	MOSTLY_STRAIGHT,
	TOO_SHORT,
	OVERLAPPING_ZONES,
}

const REFUSAL_NAMES := {
	Refusal.BAD_CONFIG: "bad_config",
	Refusal.BAD_ROAD: "bad_road",
	Refusal.BAD_TABLE: "bad_table",
	Refusal.COURSE_MISMATCH: "course_mismatch",
	Refusal.REVISION_MISMATCH: "revision_mismatch",
	Refusal.OPEN_COURSE: "open_course",
	Refusal.BAD_ZONE: "bad_zone",
	Refusal.BAD_SIGN: "bad_sign",
	Refusal.BAD_FRACTIONS: "bad_fractions",
	Refusal.UNKNOWN_SECTION: "unknown_section",
	Refusal.MAPPING_MISMATCH: "mapping_mismatch",
	Refusal.MIXED_SIGN: "mixed_sign",
	Refusal.MOSTLY_STRAIGHT: "mostly_straight",
	Refusal.TOO_SHORT: "too_short",
	Refusal.OVERLAPPING_ZONES: "overlapping_zones",
}

class Zone extends RefCounted:
	var _turn_id: String
	var _section_id: String
	var _turn_sign: int
	var _start_s: float
	var _end_s: float
	var _heading_delta_deg: float

	func _init(
		p_turn_id: String, p_section_id: String, p_turn_sign: int,
		p_start_s: float, p_end_s: float, p_heading_delta_deg: float
	) -> void:
		_turn_id = p_turn_id
		_section_id = p_section_id
		_turn_sign = p_turn_sign
		_start_s = p_start_s
		_end_s = p_end_s
		_heading_delta_deg = p_heading_delta_deg

	var turn_id: String: get = _get_turn_id
	var section_id: String: get = _get_section_id
	var turn_sign: int: get = _get_turn_sign
	var start_s: float: get = _get_start_s
	var end_s: float: get = _get_end_s
	var heading_delta_deg: float: get = _get_heading_delta_deg

	func _get_turn_id() -> String: return _turn_id
	func _get_section_id() -> String: return _section_id
	func _get_turn_sign() -> int: return _turn_sign
	func _get_start_s() -> float: return _start_s
	func _get_end_s() -> float: return _end_s
	func _get_heading_delta_deg() -> float: return _heading_delta_deg

	func to_dictionary() -> Dictionary:
		return {
			"turn_id": _turn_id, "section_id": _section_id, "turn_sign": _turn_sign,
			"start_s": _start_s, "end_s": _end_s, "heading_delta_deg": _heading_delta_deg,
		}

var _zones: Array[Zone] = []

## Success includes the resolved policy and its authored zones.
## Failure: {"ok":false,"code":Refusal,"error":"...","zones":[]}.
static func resolve(p_road: Variant, p_table: Variant, p_config: Variant) -> Dictionary:
	if not (p_road is RoadSourceDocument):
		return _refuse(Refusal.BAD_ROAD, "road must be a validated RoadSourceDocument")
	if not (p_table is RoadArcSampler.Table):
		return _refuse(Refusal.BAD_TABLE, "table must be a validated RoadArcSampler.Table")
	var road: RoadSourceDocument = p_road
	var table: RoadArcSampler.Table = p_table
	var config: Dictionary
	var parsed := _parse_config(p_config)
	if not bool(parsed["ok"]):
		return parsed
	config = parsed["config"]
	if str(config["course_id"]) != road.course_id or str(config["course_id"]) != table.course_id:
		return _refuse(Refusal.COURSE_MISMATCH, "drift policy course_id does not match road and table")
	if str(config["road_revision"]) != road.revision or str(config["road_revision"]) != table.revision:
		return _refuse(Refusal.REVISION_MISMATCH, "drift policy road_revision does not match road and table")
	if not road.closed or not table.closed:
		return _refuse(Refusal.OPEN_COURSE, "drift turn policy requires a closed canonical course")
	var span_tables := table.span_tables
	if span_tables.size() != road.span_count or road.span_count == 0:
		return _refuse(Refusal.MAPPING_MISMATCH, "table and road span counts differ")
	for index in range(road.span_count):
		var span_record: Dictionary = span_tables[index]
		if str(span_record["section_id"]) != road.span(index).section.section_id:
			return _refuse(Refusal.MAPPING_MISMATCH, "table section order differs from authoritative road spans")
	var samples := table.samples
	if samples.size() < 2:
		return _refuse(Refusal.BAD_TABLE, "table needs at least two samples")
	var zones: Array[Zone] = []
	var turn_ids := {}
	var authored: Array = config["zones"]
	for index in range(authored.size()):
		var entry: Variant = authored[index]
		var error_text := "zones[%d]" % index
		if typeof(entry) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_ZONE, error_text + " must be an object")
		var zone: Dictionary = entry
		if zone.size() != 5:
			return _refuse(Refusal.BAD_ZONE, error_text + " must contain exactly turn_id, section_id, turn_sign, start_fraction, end_fraction")
		for key in ["turn_id", "section_id", "turn_sign", "start_fraction", "end_fraction"]:
			if not zone.has(key):
				return _refuse(Refusal.BAD_ZONE, error_text + " missing " + key)
		if typeof(zone["turn_id"]) != TYPE_STRING or str(zone["turn_id"]).strip_edges().is_empty():
			return _refuse(Refusal.BAD_ZONE, error_text + ".turn_id must be a non-empty string")
		if turn_ids.has(str(zone["turn_id"])):
			return _refuse(Refusal.BAD_ZONE, error_text + ".turn_id repeats")
		turn_ids[str(zone["turn_id"])] = true
		if typeof(zone["section_id"]) != TYPE_STRING or str(zone["section_id"]).strip_edges().is_empty():
			return _refuse(Refusal.BAD_ZONE, error_text + ".section_id must be a non-empty string")
		var raw_sign: Variant = zone["turn_sign"]
		if (typeof(raw_sign) != TYPE_INT and typeof(raw_sign) != TYPE_FLOAT) or not is_finite(float(raw_sign)) or not is_equal_approx(float(raw_sign), round(float(raw_sign))):
			return _refuse(Refusal.BAD_SIGN, error_text + ".turn_sign must be integer -1 or 1")
		var turn_sign := int(round(float(raw_sign)))
		if turn_sign != -1 and turn_sign != 1:
			return _refuse(Refusal.BAD_SIGN, error_text + ".turn_sign must be integer -1 or 1")
		var start_fraction := _fraction(zone["start_fraction"])
		var end_fraction := _fraction(zone["end_fraction"])
		if start_fraction < 0.0 or end_fraction < 0.0 or start_fraction >= end_fraction or end_fraction > 1.0:
			return _refuse(Refusal.BAD_FRACTIONS, error_text + " requires finite 0 <= start_fraction < end_fraction <= 1")
		var section_index := _section_index(road, str(zone["section_id"]))
		if section_index < 0:
			return _refuse(Refusal.UNKNOWN_SECTION, error_text + ".section_id does not exist")
		var record: Dictionary = span_tables[section_index]
		var start_s := float(record["start_s"]) + start_fraction * (float(record["end_s"]) - float(record["start_s"]))
		var end_s := float(record["start_s"]) + end_fraction * (float(record["end_s"]) - float(record["start_s"]))
		if end_s - start_s < MIN_LENGTH_M:
			return _refuse(Refusal.TOO_SHORT, error_text + " is shorter than 10 metres")
		for prior: Zone in zones:
			if start_s < prior.end_s and end_s > prior.start_s:
				return _refuse(Refusal.OVERLAPPING_ZONES, error_text + " overlaps " + prior.turn_id)
		var measurement := _measure(samples, start_s, end_s)
		if not bool(measurement["ok"]):
			return measurement
		var delta := float(measurement["delta_rad"])
		if bool(measurement["mixed"]):
			return _refuse(Refusal.MIXED_SIGN, error_text + " sampled heading contains an opposite-sign segment")
		if delta * float(turn_sign) < deg_to_rad(MIN_ABS_HEADING_DELTA_DEG):
			return _refuse(Refusal.MOSTLY_STRAIGHT, error_text + " signed heading change is below %.0f degrees" % MIN_ABS_HEADING_DELTA_DEG)
		zones.append(Zone.new(str(zone["turn_id"]), str(zone["section_id"]), turn_sign, start_s, end_s, rad_to_deg(delta)))
	zones.make_read_only()
	var policy := CourseDriftZones.new()
	policy._zones.assign(zones)
	policy._domain_length = table.total_length_m
	policy._course_id = road.course_id
	policy._road_revision = road.revision
	return {"ok": true, "code": 0, "error": "", "zones": zones, "policy": policy}

## Half-open [start_s,end_s). Closed stations wrap modulo total_length_m.
## Invalid/nonfinite stations and open/nonpositive-length policies return null.
func lookup(p_station: float) -> Zone:
	if not is_finite(p_station):
		return null
	# The first successfully resolved zone owns this table's station domain.
	# This sentinel is set only through the static constructor below.
	if _zones.is_empty() or _domain_length <= 0.0:
		return null
	var station := fposmod(p_station, _domain_length)
	for zone in _zones:
		if station >= zone.start_s and station < zone.end_s:
			return zone
	return null

var _domain_length := 0.0
var _course_id := ""
var _road_revision := ""

## Identity of the validated road and table that produced this policy.
func course_id() -> String: return _course_id
func road_revision() -> String: return _road_revision

## Fresh mutable array; Zone records expose read-only scalar properties.
func zones() -> Array:
	var out: Array = []
	out.assign(_zones)
	return out

static func _parse_config(p_config: Variant) -> Dictionary:
	if typeof(p_config) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_CONFIG, "drift policy must be a JSON object")
	var config: Dictionary = p_config
	var keys := ["schema", "course_id", "road_revision", "zones"]
	if config.size() != keys.size():
		return _refuse(Refusal.BAD_CONFIG, "drift policy must contain exactly schema, course_id, road_revision, zones")
	for key in keys:
		if not config.has(key):
			return _refuse(Refusal.BAD_CONFIG, "drift policy missing " + key)
	if typeof(config["schema"]) != TYPE_STRING or str(config["schema"]) != SCHEMA:
		return _refuse(Refusal.BAD_CONFIG, "unsupported drift policy schema")
	if typeof(config["course_id"]) != TYPE_STRING or str(config["course_id"]).strip_edges().is_empty():
		return _refuse(Refusal.BAD_CONFIG, "course_id must be a non-empty string")
	if typeof(config["road_revision"]) != TYPE_STRING or str(config["road_revision"]).strip_edges().is_empty():
		return _refuse(Refusal.BAD_CONFIG, "road_revision must be a non-empty string")
	if typeof(config["zones"]) != TYPE_ARRAY or (config["zones"] as Array).is_empty() or (config["zones"] as Array).size() > 16:
		return _refuse(Refusal.BAD_CONFIG, "zones must be a non-empty array of at most 16 records")
	return {"ok": true, "config": config}

static func _section_index(p_road: RoadSourceDocument, p_id: String) -> int:
	for index in range(p_road.section_count):
		if p_road.section(index).section_id == p_id:
			return index
	return -1

static func _fraction(p_value: Variant) -> float:
	if typeof(p_value) != TYPE_INT and typeof(p_value) != TYPE_FLOAT:
		return -1.0
	var value := float(p_value)
	return value if is_finite(value) else -1.0

static func _measure(p_samples: Array, p_start_s: float, p_end_s: float) -> Dictionary:
	var previous_heading := 0.0
	var delta := 0.0
	var max_positive := 0.0
	var max_negative := 0.0
	var found := false
	for sample in p_samples:
		var station := float(sample["s"])
		if station < p_start_s - EPSILON or station > p_end_s + EPSILON:
			continue
		var tangent: Vector3 = sample["forward_tangent"]
		var heading := heading_for_tangent(tangent)
		if found:
			var step := wrapf(heading - previous_heading, -PI, PI)
			delta += step
			max_positive = maxf(max_positive, step)
			max_negative = minf(max_negative, step)
		previous_heading = heading
		found = true
	if not found:
		return _refuse(Refusal.BAD_TABLE, "zone contains no sampled frames")
	var max_opposite := absf(max_negative) if delta >= 0.0 else max_positive
	if max_opposite >= deg_to_rad(1.0):
		return {"ok": true, "delta_rad": delta, "max_opposite_rad": max_opposite, "mixed": true}
	return {"ok": true, "delta_rad": delta, "max_opposite_rad": max_opposite, "mixed": false}

## Positive heading change turns toward the right, like DriverCommand.steer.
static func heading_for_tangent(p_tangent: Vector3) -> float:
	return atan2(p_tangent.x, -p_tangent.z)

static func _refuse(p_code: int, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "code_name": REFUSAL_NAMES[p_code], "error": p_error, "zones": []}
