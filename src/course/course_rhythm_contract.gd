class_name CourseRhythmContract
extends RefCounted

## Course rhythm and feature-tag contract (PLAN M2.7 rhythm slice, T09).
##
## A pure measurement and verdict component. It consumes one validated
## `roadstorm.road_source.v1` document through the public `RoadSourceDocument`
## API, samples it with `RoadArcSampler.build_uniform_table`, and measures
## every authored section:
##
##   * plan geometry: windowed minimum plan radius and its station, exact signed
##     turning (from the authored end tangents), the turns whose apex lies in
##     the section, direction alternations and the longest straight run;
##   * width: authored start/end width and the width delta;
##   * profile: start/end elevation, net climb, mean/min/max grade, the largest
##     grade rise and drop, and the crests/compressions whose apex lies in the
##     section;
##   * the start-grid zone that `CourseProgress` occupies behind the closed
##     start/finish line, plus a launch zone ahead of it.
##
## Each geometric feature tag is then checked against a provisional threshold
## derived from GAME_DESIGN "Course acceptance contract" and the BENCHMARKS
## handling fixtures (hairpin 30 m, esses 65 m, sweeper 120 m radius), and the
## seven contract requirements are counted from verified features only.
##
## Verdict policy. A course passes when no finding has severity `failure`:
##   * every contract requirement is met by geometrically verified features;
##   * the grid zone is straight, wide enough, and tagged `start_grid`;
##   * every plan-geometry tag (corner classes, tight/medium sequences and the
##     acceleration straight) is true. These tags define the signed turn zones
##     that drift scoring and course-aware driving consume, so a false one
##     changes gameplay.
## Profile and descriptive tags (width, climb, crest/compression, squeeze,
## speed straight) that the geometry does not support are reported as
## `advisory` findings with the same per-section detail. They count toward a
## requirement only when verified; a surplus false profile tag does not fail
## the course because no runtime rule consumes it today. Tags that describe
## scenery, landmarks, surfaces or metadata are listed as unchecked.
##
## Thresholds are provisional authoring targets, not handling validation: they
## have not been tuned against measured car pace. They are exposed as options
## so a later handling pass can tighten them without editing the measurement.
##
## Purity. `evaluate` performs no file, scene, physics, clock or RNG access;
## the same document and options always produce the same report. The report is
## fresh plain data owned by the caller; floats are rounded for stable output.
##
## Output policy. Success returns `{"ok":true,"code":0,"code_name":"none",
## "error":"","diagnostic":{},"report":{...}}`. Every refusal returns a stable
## `code`, `code_name`, a readable `error`, a machine-readable `diagnostic`
## and `report:null`; no partial report is returned.

const _RoadSource := preload("res://src/course/road_source.gd")
const _ArcSampler := preload("res://src/course/road_arc_sampler.gd")

const RESULT_SCHEMA := "roadstorm.course_rhythm_contract.v1"
const THRESHOLD_REVISION := "rhythm_thresholds.provisional.v1"

enum Refusal {
	NONE = 0,
	BAD_DOCUMENT,
	OPEN_ROUTE_UNSUPPORTED,
	BAD_OPTIONS,
	SAMPLING_FAILED,
	DEGENERATE_PLAN_TANGENT,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_DOCUMENT: "bad_document",
	Refusal.OPEN_ROUTE_UNSUPPORTED: "open_route_unsupported",
	Refusal.BAD_OPTIONS: "bad_options",
	Refusal.SAMPLING_FAILED: "sampling_failed",
	Refusal.DEGENERATE_PLAN_TANGENT: "degenerate_plan_tangent",
}

const SEVERITY_FAILURE := "failure"
const SEVERITY_ADVISORY := "advisory"

const VERDICT_PASS := "pass"
const VERDICT_FAIL := "fail"

# --- Tags ---------------------------------------------------------------------

const TAG_TIGHT_CORNER := "tight_corner"
const TAG_MEDIUM_CORNER := "medium_corner"
const TAG_BROAD_SWEEPER := "broad_sweeper"
const TAG_TIGHT_MEDIUM_SEQUENCE := "tight_medium_sequence"
const TAG_ACCELERATION_STRAIGHT := "acceleration_straight"
const TAG_WIDTH_TRANSITION := "width_transition"
const TAG_SUSTAINED_CLIMB := "sustained_climb"
const TAG_SUSTAINED_DESCENT := "sustained_descent"
const TAG_CREST := "crest"
const TAG_COMPRESSION := "compression"
const TAG_SPEED_STRAIGHT := "speed_straight"
const TAG_SQUEEZE := "squeeze"
const TAG_CLIMB := "climb"
const TAG_DOWNHILL := "downhill"
const TAG_START_GRID := "start_grid"

const TAG_CLASS_PLAN := "plan"
const TAG_CLASS_PROFILE := "profile"
const TAG_CLASS_DESCRIPTIVE := "descriptive"
const TAG_CLASS_GRID := "grid"

## Plan-geometry tags: a false one is a failure.
const PLAN_TAGS: Array[String] = [
	TAG_TIGHT_CORNER,
	TAG_MEDIUM_CORNER,
	TAG_BROAD_SWEEPER,
	TAG_TIGHT_MEDIUM_SEQUENCE,
	TAG_ACCELERATION_STRAIGHT,
]
## Contract profile tags: verified ones count toward a requirement; a false
## one is advisory.
const PROFILE_TAGS: Array[String] = [
	TAG_WIDTH_TRANSITION,
	TAG_SUSTAINED_CLIMB,
	TAG_SUSTAINED_DESCENT,
	TAG_CREST,
	TAG_COMPRESSION,
]
## Descriptive geometric tags outside the contract counts: advisory only.
const DESCRIPTIVE_TAGS: Array[String] = [
	TAG_SPEED_STRAIGHT,
	TAG_SQUEEZE,
	TAG_CLIMB,
	TAG_DOWNHILL,
]
## Sections in one maximal run carrying any of these tags form one candidate
## tight/medium turning sequence.
const SEQUENCE_RUN_TAGS: Array[String] = [
	TAG_TIGHT_CORNER,
	TAG_MEDIUM_CORNER,
	TAG_TIGHT_MEDIUM_SEQUENCE,
]

# --- Requirements -------------------------------------------------------------

const REQ_BROAD_SWEEPERS := "broad_sweepers"
const REQ_TIGHT_MEDIUM_SEQUENCES := "tight_medium_sequences"
const REQ_ACCELERATION_STRAIGHT := "acceleration_straight"
const REQ_WIDTH_TRANSITIONS := "width_transitions"
const REQ_SUSTAINED_CLIMB_OR_DESCENT := "sustained_climb_or_descent"
const REQ_CREST_OR_COMPRESSION := "crest_or_compression"
const REQ_START_GRID_ON_STRAIGHT := "start_grid_on_straight"
const REQUIREMENT_IDS: Array[String] = [
	REQ_BROAD_SWEEPERS,
	REQ_TIGHT_MEDIUM_SEQUENCES,
	REQ_ACCELERATION_STRAIGHT,
	REQ_WIDTH_TRANSITIONS,
	REQ_SUSTAINED_CLIMB_OR_DESCENT,
	REQ_CREST_OR_COMPRESSION,
	REQ_START_GRID_ON_STRAIGHT,
]

# --- Finding codes --------------------------------------------------------------

const FINDING_REQUIREMENT_UNMET := "requirement_unmet"
const FINDING_PLAN_TAG_UNSUPPORTED := "plan_tag_unsupported"
const FINDING_PROFILE_TAG_UNSUPPORTED := "profile_tag_unsupported"
const FINDING_GRID_DOES_NOT_FIT := "grid_does_not_fit"
const FINDING_GRID_ZONE_NOT_STRAIGHT := "grid_zone_not_straight"
const FINDING_GRID_ZONE_NARROW := "grid_zone_narrow"
const FINDING_GRID_ZONE_UNTAGGED := "grid_zone_untagged"
const FINDING_GRID_TAG_OUTSIDE_ZONE := "grid_tag_outside_zone"

# --- Provisional thresholds ---------------------------------------------------

## Every key may be overridden through `evaluate` options. Integer keys must
## be whole numbers. See THRESHOLD_SOURCES for the reasoning behind each value.
const DEFAULT_THRESHOLDS := {
	"sample_spacing_m": 1.0,
	"curvature_window_m": 10.0,
	"straight_min_radius_m": 400.0,
	"tight_max_radius_m": 47.5,
	"medium_max_radius_m": 92.5,
	"sweeper_max_radius_m": 400.0,
	"corner_min_turn_deg": 30.0,
	"significant_turn_deg": 8.0,
	"sequence_min_corners": 2,
	"sequence_min_alternations": 1,
	"acceleration_straight_min_m": 250.0,
	"speed_straight_min_m": 100.0,
	"width_transition_min_m": 2.0,
	"squeeze_max_width_m": 12.0,
	"vertical_curve_max_radius_m": 2000.0,
	"vertical_curve_min_grade_change_pct": 4.0,
	"sustained_min_elevation_change_m": 10.0,
	"sustained_min_mean_grade_pct": 3.0,
	"climb_min_elevation_change_m": 1.0,
	"grid_columns": 2,
	"grid_rows": 4,
	"grid_column_spacing_m": 3.2,
	"grid_row_spacing_m": 7.0,
	"car_length_m": 4.8,
	"car_width_m": 2.2,
	"grid_edge_margin_m": 1.0,
	"launch_zone_m": 50.0,
	"grid_min_radius_m": 400.0,
	"grid_max_heading_change_deg": 5.0,
	"required_broad_sweepers": 2,
	"required_tight_medium_sequences": 2,
	"required_acceleration_straights": 1,
	"required_width_transitions": 2,
	"required_sustained_climbs_or_descents": 1,
	"required_crests_or_compressions": 1,
}

const INTEGER_THRESHOLD_KEYS: Array[String] = [
	"sequence_min_corners",
	"sequence_min_alternations",
	"grid_columns",
	"grid_rows",
	"required_broad_sweepers",
	"required_tight_medium_sequences",
	"required_acceleration_straights",
	"required_width_transitions",
	"required_sustained_climbs_or_descents",
	"required_crests_or_compressions",
]

## Integer keys that may legitimately be zero (a requirement may be waived by
## an explicit caller option, never by default).
const ZERO_ALLOWED_THRESHOLD_KEYS: Array[String] = [
	"sequence_min_alternations",
	"required_broad_sweepers",
	"required_tight_medium_sequences",
	"required_acceleration_straights",
	"required_width_transitions",
	"required_sustained_climbs_or_descents",
	"required_crests_or_compressions",
]

const THRESHOLD_SOURCES := {
	"plan_radius": (
		"windowed plan radius: heading change over curvature_window_m of "
		+ "horizontal arc. Corner classes take the nearest BENCHMARKS fixture "
		+ "radius (hairpin 30 m, esses 65 m, sweeper 120 m; GAME_DESIGN hairpins "
		+ "around 28 m, sweepers around 100 m): tight <= 47.5 m, medium <= "
		+ "92.5 m, broad sweeper <= 400 m; plan radius >= 400 m counts as straight"
	),
	"corner_turn": (
		"a tagged corner must turn at least corner_min_turn_deg (half an esses "
		+ "arc), either as a whole turn whose apex lies in the section or as the "
		+ "part of one turn inside the section; a significant turn for "
		+ "alternation counting is at least 8 degrees, the GAME_DESIGN drift-zone "
		+ "heading minimum"
	),
	"sequence": (
		"a tight/medium turning sequence is a maximal run of sections tagged "
		+ "tight_corner, medium_corner or tight_medium_sequence holding at "
		+ "least two tight/medium corners with at least one direction "
		+ "alternation (esses or switchbacks)"
	),
	"acceleration_straight": "a straight run (radius >= 400 m) of at least 250 m",
	"width_transition": "authored width changes by at least 2 m across the section",
	"vertical_curve": (
		"crest/compression: a convex/concave vertical curve whose apex lies in "
		+ "the section, vertical radius <= 2000 m and grade change >= 4 points"
	),
	"sustained": "net elevation change >= 10 m at a mean grade >= 3% over the tagged run",
	"grid": (
		"CourseProgress default 2x4 grid, 3.2 m columns, 7 m rows, 4.8 m car: "
		+ "the 30.4 m occupied behind the line plus a 50 m launch zone must be "
		+ "straight (radius >= 400 m, heading change <= 5 degrees) and fit two "
		+ "cars plus 1 m edge margins"
	),
}

## Radii at or above this value are reported as this value (effectively straight).
const RADIUS_REPORT_CAP_M := 100000.0
const MIN_PLAN_TANGENT_LENGTH := 1.0e-6
const MIN_CONTROL_HORIZONTAL_LENGTH := 1.0e-9
## In-section turn segments below this heading change are curvature-window
## bleed from a neighbouring section's corner, not turns of their own.
const MIN_SEGMENT_TURN_DEG := 1.0


# --- Public API ---------------------------------------------------------------


## Measures one validated closed road source and returns the rhythm report.
static func evaluate(p_document: Variant, p_options: Variant = {}) -> Dictionary:
	if typeof(p_document) != TYPE_OBJECT or not (p_document is _RoadSource):
		return _refuse(
			Refusal.BAD_DOCUMENT,
			"document must be a validated RoadSourceDocument",
			{"received_type": type_string(typeof(p_document))}
		)
	var document: _RoadSource = p_document
	if not document.closed:
		return _refuse(
			Refusal.OPEN_ROUTE_UNSUPPORTED,
			"the rhythm contract applies to closed race routes; '%s' is open" % document.course_id,
			{"course_id": document.course_id}
		)

	var resolved := _resolve_thresholds(p_options)
	if not bool(resolved["ok"]):
		return resolved["refusal"]
	var thresholds: Dictionary = resolved["thresholds"]

	var built := _ArcSampler.build_uniform_table(document, float(thresholds["sample_spacing_m"]))
	if not bool(built["ok"]):
		return _refuse(
			Refusal.SAMPLING_FAILED,
			"arc sampling refused the document: %s" % str(built["error"]),
			{
				"sampler_code_name": str(built["code_name"]),
				"sampler_diagnostic": (built["diagnostic"] as Dictionary).duplicate(true),
			}
		)

	var profile := _build_profile(built["table"], thresholds)
	if not bool(profile["ok"]):
		return profile["refusal"]

	var report := _build_report(document, profile, thresholds)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {},
		"report": report,
	}


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


## Every checked geometric tag and its class.
static func tag_class(p_tag: String) -> String:
	if PLAN_TAGS.has(p_tag):
		return TAG_CLASS_PLAN
	if PROFILE_TAGS.has(p_tag):
		return TAG_CLASS_PROFILE
	if DESCRIPTIVE_TAGS.has(p_tag):
		return TAG_CLASS_DESCRIPTIVE
	if p_tag == TAG_START_GRID:
		return TAG_CLASS_GRID
	return ""


# --- Options ------------------------------------------------------------------


static func _resolve_thresholds(p_options: Variant) -> Dictionary:
	if typeof(p_options) != TYPE_DICTIONARY:
		return {"ok": false, "refusal": _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary",
			{"received_type": type_string(typeof(p_options))}
		)}
	var options: Dictionary = p_options
	var thresholds := DEFAULT_THRESHOLDS.duplicate(true)
	var keys := options.keys()
	keys.sort()
	for key in keys:
		if typeof(key) != TYPE_STRING or not DEFAULT_THRESHOLDS.has(key):
			return {"ok": false, "refusal": _refuse(
				Refusal.BAD_OPTIONS,
				"unknown option '%s'" % str(key),
				{"option": str(key), "known": DEFAULT_THRESHOLDS.keys()}
			)}
		var value: Variant = options[key]
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return {"ok": false, "refusal": _refuse(
				Refusal.BAD_OPTIONS,
				"option '%s' must be a number" % str(key),
				{"option": str(key), "received_type": type_string(typeof(value))}
			)}
		var number := float(value)
		var zero_allowed := ZERO_ALLOWED_THRESHOLD_KEYS.has(key)
		if not is_finite(number) or number < 0.0 or (number == 0.0 and not zero_allowed):
			return {"ok": false, "refusal": _refuse(
				Refusal.BAD_OPTIONS,
				"option '%s' must be finite and %s" % [str(key), "non-negative" if zero_allowed else "positive"],
				{"option": str(key), "value": number}
			)}
		if INTEGER_THRESHOLD_KEYS.has(key):
			if number != floorf(number):
				return {"ok": false, "refusal": _refuse(
					Refusal.BAD_OPTIONS,
					"option '%s' must be a whole number" % str(key),
					{"option": str(key), "value": number}
				)}
			thresholds[key] = int(number)
		else:
			thresholds[key] = number

	var ordering_error := ""
	if float(thresholds["tight_max_radius_m"]) >= float(thresholds["medium_max_radius_m"]):
		ordering_error = "tight_max_radius_m must be below medium_max_radius_m"
	elif float(thresholds["medium_max_radius_m"]) >= float(thresholds["sweeper_max_radius_m"]):
		ordering_error = "medium_max_radius_m must be below sweeper_max_radius_m"
	elif float(thresholds["sample_spacing_m"]) * 2.0 > float(thresholds["curvature_window_m"]):
		ordering_error = "curvature_window_m must cover at least two sample intervals"
	if not ordering_error.is_empty():
		return {"ok": false, "refusal": _refuse(Refusal.BAD_OPTIONS, ordering_error, {})}
	return {"ok": true, "thresholds": thresholds}


# --- Sampled profile ------------------------------------------------------------


## Builds the cyclic sampled profile of a closed course. Indices 0..m-1 are
## the distinct samples; sample m (= n-1) is the closing seam duplicate at
## s = total length and is kept only as the end of the cumulative arrays.
static func _build_profile(p_table: Variant, p_thresholds: Dictionary) -> Dictionary:
	var samples: Array = p_table.samples
	var n := samples.size()
	var total_length := float(p_table.total_length_m)
	var span_bounds: Array = []
	for index in range(int(p_table.span_count)):
		var record: Dictionary = p_table.span_table(index)
		span_bounds.append({
			"start_s": float(record["start_s"]),
			"end_s": float(record["end_s"]),
			"length_m": float(record["length_m"]),
		})
	var s := PackedFloat64Array()
	var heading := PackedFloat64Array()
	var cum_heading := PackedFloat64Array()
	var cum_plan := PackedFloat64Array()
	var grade := PackedFloat64Array()
	var width := PackedFloat64Array()
	var span_of := PackedInt32Array()
	s.resize(n)
	heading.resize(n)
	cum_heading.resize(n)
	cum_plan.resize(n)
	grade.resize(n)
	width.resize(n)
	span_of.resize(n)

	var previous_position := Vector3.ZERO
	for index in range(n):
		var sample: Dictionary = samples[index]
		var tangent: Vector3 = sample["forward_tangent"]
		var plan_length := sqrt(tangent.x * tangent.x + tangent.z * tangent.z)
		if not is_finite(plan_length) or plan_length < MIN_PLAN_TANGENT_LENGTH:
			return {"ok": false, "refusal": _refuse(
				Refusal.DEGENERATE_PLAN_TANGENT,
				"sample %d has no horizontal heading" % index,
				{"sample_index": index, "station_s": float(sample["s"])}
			)}
		var position: Vector3 = sample["position"]
		s[index] = float(sample["s"])
		heading[index] = _plan_heading(tangent)
		grade[index] = float(sample["grade_dy_ds"])
		width[index] = float(sample["width_m"])
		span_of[index] = int(sample["span_index"])
		if index == 0:
			cum_heading[index] = 0.0
			cum_plan[index] = 0.0
		else:
			cum_heading[index] = cum_heading[index - 1] + wrapf(heading[index] - heading[index - 1], -PI, PI)
			var dx := float(position.x) - float(previous_position.x)
			var dz := float(position.z) - float(previous_position.z)
			cum_plan[index] = cum_plan[index - 1] + sqrt(dx * dx + dz * dz)
		previous_position = position

	var m := n - 1
	var spacing := float(p_thresholds["sample_spacing_m"])
	var half_window := maxi(1, int(round(float(p_thresholds["curvature_window_m"]) / (2.0 * spacing))))
	half_window = mini(half_window, maxi(1, (m - 1) / 2))
	var profile := {
		"ok": true,
		"n": n,
		"m": m,
		"total_length_m": total_length,
		"s": s,
		"heading": heading,
		"cum_heading": cum_heading,
		"cum_plan": cum_plan,
		"grade": grade,
		"width": width,
		"span_of": span_of,
		"span_bounds": span_bounds,
		"half_window": half_window,
	}

	var kappa := PackedFloat64Array()
	var kappa_v := PackedFloat64Array()
	kappa.resize(m)
	kappa_v.resize(m)
	for index in range(m):
		var lo := index - half_window
		var hi := index + half_window
		var plan_run := _cyclic_cumulative(profile, "cum_plan", hi) - _cyclic_cumulative(profile, "cum_plan", lo)
		var turned := _cyclic_cumulative(profile, "cum_heading", hi) - _cyclic_cumulative(profile, "cum_heading", lo)
		kappa[index] = turned / plan_run if plan_run > 0.0 else 0.0
		var arc_run := _cyclic_station(profile, hi) - _cyclic_station(profile, lo)
		var grade_change := grade[_cyclic_index(m, hi)] - grade[_cyclic_index(m, lo)]
		kappa_v[index] = grade_change / arc_run if arc_run > 0.0 else 0.0
	profile["kappa"] = kappa
	profile["kappa_v"] = kappa_v

	var straight_kappa := 1.0 / float(p_thresholds["straight_min_radius_m"])
	var plan_classes := PackedInt32Array()
	plan_classes.resize(m)
	for index in range(m):
		plan_classes[index] = _sign_class(kappa[index], straight_kappa)
	var vertical_kappa := 1.0 / float(p_thresholds["vertical_curve_max_radius_m"])
	var vertical_classes := PackedInt32Array()
	vertical_classes.resize(m)
	for index in range(m):
		vertical_classes[index] = _sign_class(kappa_v[index], vertical_kappa)

	profile["plan_classes"] = plan_classes
	profile["plan_runs"] = _cyclic_runs(profile, plan_classes, kappa, "cum_heading")
	profile["vertical_runs"] = _cyclic_runs(profile, vertical_classes, kappa_v, "")
	return profile


## Heading in radians about +Y: 0 faces -Z, positive turns left (+Y right hand).
static func _plan_heading(p_direction: Vector3) -> float:
	return atan2(-float(p_direction.x), -float(p_direction.z))


static func _sign_class(p_value: float, p_threshold: float) -> int:
	if p_value >= p_threshold:
		return 1
	if p_value <= -p_threshold:
		return -1
	return 0


static func _cyclic_index(p_m: int, p_index: int) -> int:
	return posmod(p_index, p_m)


## Cumulative value at an unbounded cyclic index; each lap adds the lap total.
static func _cyclic_cumulative(p_profile: Dictionary, p_key: String, p_index: int) -> float:
	var m := int(p_profile["m"])
	var values: PackedFloat64Array = p_profile[p_key]
	var lap := floori(float(p_index) / float(m))
	var remainder := p_index - lap * m
	return values[remainder] + float(lap) * (values[m] - values[0])


static func _cyclic_station(p_profile: Dictionary, p_index: int) -> float:
	var m := int(p_profile["m"])
	var stations: PackedFloat64Array = p_profile["s"]
	var lap := floori(float(p_index) / float(m))
	var remainder := p_index - lap * m
	return stations[remainder] + float(lap) * float(p_profile["total_length_m"])


## Maximal runs of equal class over the cyclic samples. Each run owns samples
## start..start+count-1 and the intervals following them, so runs partition
## the lap. `p_accumulate_key` names a cumulative array whose change over the
## run is reported as `change`; an empty key reports the grade change instead.
static func _cyclic_runs(
	p_profile: Dictionary,
	p_classes: PackedInt32Array,
	p_strength: PackedFloat64Array,
	p_accumulate_key: String
) -> Array:
	var m := int(p_profile["m"])
	var start := -1
	for index in range(m):
		if p_classes[index] != p_classes[posmod(index - 1, m)]:
			start = index
			break
	var runs: Array = []
	if start < 0:
		runs.append(_run_record(p_profile, p_classes[0], 0, m, p_strength, p_accumulate_key))
		return runs
	var cursor := 0
	while cursor < m:
		var first := start + cursor
		var value := p_classes[_cyclic_index(m, first)]
		var count := 1
		while cursor + count < m and p_classes[_cyclic_index(m, first + count)] == value:
			count += 1
		runs.append(_run_record(p_profile, value, first, count, p_strength, p_accumulate_key))
		cursor += count
	# Route order from the start line keeps the report readable and stable.
	runs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["start_s"]) < float(b["start_s"])
	)
	return runs


static func _run_record(
	p_profile: Dictionary,
	p_value: int,
	p_first: int,
	p_count: int,
	p_strength: PackedFloat64Array,
	p_accumulate_key: String
) -> Dictionary:
	var m := int(p_profile["m"])
	var total_length := float(p_profile["total_length_m"])
	var grade: PackedFloat64Array = p_profile["grade"]
	var span_of: PackedInt32Array = p_profile["span_of"]
	var apex := _cyclic_index(m, p_first)
	var apex_strength := 0.0
	for offset in range(p_count):
		var index := _cyclic_index(m, p_first + offset)
		if absf(p_strength[index]) > apex_strength:
			apex_strength = absf(p_strength[index])
			apex = index
	var start_s := _cyclic_station(p_profile, p_first)
	var end_s := _cyclic_station(p_profile, p_first + p_count)
	var change := 0.0
	if p_accumulate_key.is_empty():
		change = grade[_cyclic_index(m, p_first + p_count)] - grade[_cyclic_index(m, p_first)]
	else:
		change = (
			_cyclic_cumulative(p_profile, p_accumulate_key, p_first + p_count)
			- _cyclic_cumulative(p_profile, p_accumulate_key, p_first)
		)
	return {
		"sign": p_value,
		"first": p_first,
		"count": p_count,
		"start_s": fposmod(start_s, total_length),
		"length_m": end_s - start_s,
		"change": change,
		"apex_index": apex,
		"apex_s": (p_profile["s"] as PackedFloat64Array)[apex],
		"apex_strength": apex_strength,
		"apex_span": span_of[apex],
	}


# --- Report -------------------------------------------------------------------


static func _build_report(p_document: _RoadSource, p_profile: Dictionary, p_thresholds: Dictionary) -> Dictionary:
	var spans: Array = p_document.spans
	var total_length := float(p_profile["total_length_m"])
	var section_ranges := _section_sample_ranges(p_profile, spans.size())
	var sections: Array = []
	for index in range(spans.size()):
		sections.append(_measure_section(p_profile, spans[index], section_ranges[index]))
	_attach_runs(p_profile, sections, p_thresholds)

	var grid := _measure_grid(p_profile, sections, p_thresholds)
	var sequence_runs := _tag_runs(sections, SEQUENCE_RUN_TAGS)
	var acceleration_runs := _tag_runs(sections, [TAG_ACCELERATION_STRAIGHT])
	var climb_runs := _tag_runs(sections, [TAG_SUSTAINED_CLIMB])
	var descent_runs := _tag_runs(sections, [TAG_SUSTAINED_DESCENT])

	var sequence_results: Array = []
	for run in sequence_runs:
		sequence_results.append(_check_sequence_run(sections, run, p_thresholds))
	var acceleration_results: Array = []
	for run in acceleration_runs:
		acceleration_results.append(_check_acceleration_run(p_profile, sections, run, p_thresholds))
	var sustained_results: Array = []
	for run in climb_runs:
		sustained_results.append(_check_sustained_run(sections, run, 1, p_thresholds))
	for run in descent_runs:
		sustained_results.append(_check_sustained_run(sections, run, -1, p_thresholds))

	for section in sections:
		_check_section_tags(section, sequence_results, acceleration_results, sustained_results, grid, p_thresholds)

	var findings: Array = []
	for section in sections:
		for check in section["tag_checks"]:
			if bool(check["verified"]):
				continue
			var tag := str(check["tag"])
			var klass := tag_class(tag)
			if klass == TAG_CLASS_GRID:
				continue
			findings.append(_finding(
				FINDING_PLAN_TAG_UNSUPPORTED if klass == TAG_CLASS_PLAN else FINDING_PROFILE_TAG_UNSUPPORTED,
				SEVERITY_FAILURE if klass == TAG_CLASS_PLAN else SEVERITY_ADVISORY,
				str(check["requirement"]),
				[str(section["section_id"])],
				tag,
				check["measured"],
				check["required"],
				str(check["hint"])
			))
	findings.append_array(grid["findings"])

	var requirements := _evaluate_requirements(
		sections, sequence_results, acceleration_results, sustained_results, grid, p_thresholds
	)
	for requirement in requirements:
		# The grid requirement's own findings already carry the zone detail.
		if bool(requirement["met"]) or str(requirement["id"]) == REQ_START_GRID_ON_STRAIGHT:
			continue
		findings.append(_finding(
			FINDING_REQUIREMENT_UNMET,
			SEVERITY_FAILURE,
			str(requirement["id"]),
			requirement["tagged_instances"],
			"",
			{"verified_count": requirement["verified_count"]},
			{"count": requirement["required"]},
			str(requirement["hint"])
		))

	var failure_count := 0
	var advisory_count := 0
	for finding in findings:
		if str(finding["severity"]) == SEVERITY_FAILURE:
			failure_count += 1
		else:
			advisory_count += 1

	var public_sections: Array = []
	for section in sections:
		public_sections.append(_public_section(section))

	return {
		"schema": RESULT_SCHEMA,
		"threshold_revision": THRESHOLD_REVISION,
		"course_id": p_document.course_id,
		"revision": p_document.revision,
		"closed": p_document.closed,
		"total_length_m": _round_m(total_length),
		"section_count": spans.size(),
		"thresholds": p_thresholds.duplicate(true),
		"threshold_sources": THRESHOLD_SOURCES.duplicate(true),
		"plan_overview": _plan_overview(p_profile, p_thresholds),
		"requirements": requirements,
		"grid": grid["public"],
		"sequence_runs": _public_runs(sequence_results),
		"sections": public_sections,
		"findings": findings,
		"failure_count": failure_count,
		"advisory_count": advisory_count,
		"verdict": VERDICT_PASS if failure_count == 0 else VERDICT_FAIL,
	}


static func _section_sample_ranges(p_profile: Dictionary, p_span_count: int) -> Array:
	var m := int(p_profile["m"])
	var span_of: PackedInt32Array = p_profile["span_of"]
	var ranges: Array = []
	for _index in range(p_span_count):
		ranges.append({"first": -1, "last": -1})
	for index in range(m):
		var span := span_of[index]
		var entry: Dictionary = ranges[span]
		if int(entry["first"]) < 0:
			entry["first"] = index
		entry["last"] = index
	return ranges


static func _measure_section(
	p_profile: Dictionary,
	p_span: _RoadSource.Span,
	p_range: Dictionary
) -> Dictionary:
	var section: _RoadSource.Section = p_span.section
	var control_points := p_span.control_points()
	var heading: PackedFloat64Array = p_profile["heading"]
	var cum_heading: PackedFloat64Array = p_profile["cum_heading"]
	var kappa: PackedFloat64Array = p_profile["kappa"]
	var grade: PackedFloat64Array = p_profile["grade"]
	var stations: PackedFloat64Array = p_profile["s"]
	var first := int(p_range["first"])
	var last := int(p_range["last"])
	var bounds: Dictionary = (p_profile["span_bounds"] as Array)[p_span.index]
	var start_s := float(bounds["start_s"])
	var start_knot: _RoadSource.Knot = p_span.start_knot
	var end_knot: _RoadSource.Knot = p_span.end_knot

	# Exact signed turning: authored start tangent, sampled interior, authored
	# end tangent. Every step is far below pi, so wrapping is unambiguous.
	var signed_turn := 0.0
	var max_kappa := 0.0
	var max_kappa_s := start_s
	var min_grade := INF
	var max_grade := -INF
	var max_rise := 0.0
	var max_drop := 0.0
	var running_min_grade := INF
	var running_max_grade := -INF
	if first < 0:
		# A section shorter than the sample spacing holds no sample; its
		# turning still telescopes over the authored end tangents.
		signed_turn = wrapf(
			_control_heading(control_points[3] - control_points[2], 0.0)
			- _control_heading(control_points[1] - control_points[0], 0.0),
			-PI, PI
		)
	else:
		var start_heading := _control_heading(control_points[1] - control_points[0], heading[first])
		var end_heading := _control_heading(control_points[3] - control_points[2], heading[last])
		signed_turn = (
			wrapf(heading[first] - start_heading, -PI, PI)
			+ (cum_heading[last] - cum_heading[first])
			+ wrapf(end_heading - heading[last], -PI, PI)
		)
		for index in range(first, last + 1):
			if absf(kappa[index]) > max_kappa:
				max_kappa = absf(kappa[index])
				max_kappa_s = stations[index]
			var g := grade[index]
			min_grade = minf(min_grade, g)
			max_grade = maxf(max_grade, g)
			if running_min_grade < INF:
				max_rise = maxf(max_rise, g - running_min_grade)
				max_drop = maxf(max_drop, running_max_grade - g)
			running_min_grade = minf(running_min_grade, g)
			running_max_grade = maxf(running_max_grade, g)

	var length := float(bounds["length_m"])
	var record := {
		"index": p_span.index,
		"section_id": section.section_id,
		"surface_id": section.surface_id,
		"feature_tags": section.feature_tags,
		"first": first,
		"last": last,
		"start_s": start_s,
		"end_s": float(bounds["end_s"]),
		"length_m": length,
		"signed_turn_deg": rad_to_deg(signed_turn),
		"min_radius_m": _radius(max_kappa),
		"min_radius_s": max_kappa_s,
		"width_start_m": start_knot.width_m,
		"width_end_m": end_knot.width_m,
		"start_y_m": float(start_knot.anchor.y),
		"end_y_m": float(end_knot.anchor.y),
		"net_rise_m": float(end_knot.anchor.y) - float(start_knot.anchor.y),
		"mean_grade": (float(end_knot.anchor.y) - float(start_knot.anchor.y)) / length,
		"grade_first": _control_grade(control_points[1] - control_points[0]),
		"grade_last": _control_grade(control_points[3] - control_points[2]),
		"min_grade": min_grade if min_grade < INF else 0.0,
		"max_grade": max_grade if max_grade > -INF else 0.0,
		"max_grade_rise": max_rise,
		"max_grade_drop": max_drop,
		"turns": [],
		"segments": _section_segments(p_profile, first, last),
		"vertical_curves": [],
		"longest_straight_m": 0.0,
		"direction_alternations": 0,
	}
	return record


## The parts of plan turns that lie inside one section: maximal stretches of
## its samples with one nonzero curvature class. A turn that straddles a knot
## therefore contributes a segment to each section it crosses.
static func _section_segments(p_profile: Dictionary, p_first: int, p_last: int) -> Array:
	var segments: Array = []
	if p_first < 0:
		return segments
	var classes: PackedInt32Array = p_profile["plan_classes"]
	var kappa: PackedFloat64Array = p_profile["kappa"]
	var stations: PackedFloat64Array = p_profile["s"]
	var cum_heading: PackedFloat64Array = p_profile["cum_heading"]
	var index := p_first
	while index <= p_last:
		var value := classes[index]
		var end := index
		while end + 1 <= p_last and classes[end + 1] == value:
			end += 1
		if value != 0:
			var strongest := 0.0
			var apex_s := stations[index]
			for sample in range(index, end + 1):
				if absf(kappa[sample]) > strongest:
					strongest = absf(kappa[sample])
					apex_s = stations[sample]
			var turned := _cyclic_cumulative(p_profile, "cum_heading", end + 1) - cum_heading[index]
			if absf(rad_to_deg(turned)) < MIN_SEGMENT_TURN_DEG:
				index = end + 1
				continue
			segments.append({
				"direction": "left" if turned > 0.0 else "right",
				"turn_deg": rad_to_deg(turned),
				"min_radius_m": _radius(strongest),
				"apex_s": apex_s,
				"start_s": stations[index],
				"length_m": _cyclic_station(p_profile, end + 1) - stations[index],
			})
		index = end + 1
	return segments


## Grade dy/ds of an authored control-point difference, matching the sampler's
## `grade_dy_ds` (the vertical component of the unit tangent).
static func _control_grade(p_direction: Vector3) -> float:
	var length := p_direction.length()
	if length <= 0.0:
		return 0.0
	return float(p_direction.y) / length


## Heading of an authored control-point difference; falls back to the sampled
## heading when the handle is (almost) vertical in plan.
static func _control_heading(p_direction: Vector3, p_fallback: float) -> float:
	var plan := sqrt(float(p_direction.x) * float(p_direction.x) + float(p_direction.z) * float(p_direction.z))
	if plan < MIN_CONTROL_HORIZONTAL_LENGTH:
		return p_fallback
	return _plan_heading(p_direction)


static func _radius(p_kappa: float) -> float:
	if absf(p_kappa) <= 1.0 / RADIUS_REPORT_CAP_M:
		return RADIUS_REPORT_CAP_M
	return 1.0 / absf(p_kappa)


## Fills section end stations and lengths, attributes plan turns and vertical
## curves to the section holding their apex, and clips straight runs.
static func _attach_runs(p_profile: Dictionary, p_sections: Array, p_thresholds: Dictionary) -> void:
	var total_length := float(p_profile["total_length_m"])
	var significant := deg_to_rad(float(p_thresholds["significant_turn_deg"]))
	for run in p_profile["plan_runs"]:
		var plan_run: Dictionary = run
		if int(plan_run["sign"]) == 0:
			continue
		var section: Dictionary = p_sections[int(plan_run["apex_span"])]
		var turn_rad := float(plan_run["change"])
		var radius := _radius(float(plan_run["apex_strength"]))
		(section["turns"] as Array).append({
			"direction": "left" if turn_rad > 0.0 else "right",
			"turn_deg": rad_to_deg(turn_rad),
			"min_radius_m": radius,
			"apex_s": float(plan_run["apex_s"]),
			"start_s": float(plan_run["start_s"]),
			"length_m": float(plan_run["length_m"]),
			"corner_class": _corner_class(radius, p_thresholds),
			"significant": absf(turn_rad) >= significant,
		})
	for run in p_profile["vertical_runs"]:
		var vertical_run: Dictionary = run
		var curvature_sign := int(vertical_run["sign"])
		if curvature_sign == 0:
			continue
		var section: Dictionary = p_sections[int(vertical_run["apex_span"])]
		(section["vertical_curves"] as Array).append({
			"kind": TAG_COMPRESSION if curvature_sign > 0 else TAG_CREST,
			"grade_change": float(vertical_run["change"]),
			"min_vertical_radius_m": _radius(float(vertical_run["apex_strength"])),
			"apex_s": float(vertical_run["apex_s"]),
			"start_s": float(vertical_run["start_s"]),
			"length_m": float(vertical_run["length_m"]),
		})

	for section in p_sections:
		for segment in section["segments"]:
			segment["corner_class"] = _corner_class(float(segment["min_radius_m"]), p_thresholds)
		var longest := 0.0
		for run in p_profile["plan_runs"]:
			if int((run as Dictionary)["sign"]) != 0:
				continue
			longest = maxf(longest, _cyclic_overlap(
				float(section["start_s"]), float(section["end_s"]),
				float(run["start_s"]), float(run["length_m"]), total_length
			))
		section["longest_straight_m"] = longest
		var alternations := 0
		var previous_sign := 0
		for turn in section["turns"]:
			if not bool(turn["significant"]):
				continue
			var turn_sign := 1 if float(turn["turn_deg"]) > 0.0 else -1
			if previous_sign != 0 and turn_sign != previous_sign:
				alternations += 1
			previous_sign = turn_sign
		section["direction_alternations"] = alternations


static func _corner_class(p_radius: float, p_thresholds: Dictionary) -> String:
	if p_radius <= float(p_thresholds["tight_max_radius_m"]):
		return "tight"
	if p_radius <= float(p_thresholds["medium_max_radius_m"]):
		return "medium"
	if p_radius <= float(p_thresholds["sweeper_max_radius_m"]):
		return "sweeper"
	return "gentle"


## Length of the overlap between [a, b) and the cyclic interval of `length`
## starting at `start` on a lap of `total`. A section interval never wraps.
static func _cyclic_overlap(p_a: float, p_b: float, p_start: float, p_length: float, p_total: float) -> float:
	var best := 0.0
	for lap in [-1, 0, 1]:
		var lo := p_start + float(lap) * p_total
		var hi := lo + p_length
		best = maxf(best, minf(p_b, hi) - maxf(p_a, lo))
	return maxf(best, 0.0)


## Maximal runs of consecutive sections carrying any tag of `p_tags`. Runs
## wrap across the closed seam; a run covering every section has no seam.
static func _tag_runs(p_sections: Array, p_tags: Array) -> Array:
	var count := p_sections.size()
	var flags: Array[bool] = []
	for section in p_sections:
		var tagged := false
		for tag in section["feature_tags"]:
			if p_tags.has(tag):
				tagged = true
				break
		flags.append(tagged)
	var runs: Array = []
	if not flags.has(true):
		return runs
	if not flags.has(false):
		var all_indices: Array = []
		for index in range(count):
			all_indices.append(index)
		runs.append(all_indices)
		return runs
	# Begin the scan just after an untagged section so no run is split by the seam.
	var origin := 0
	for index in range(count):
		if not flags[index]:
			origin = index
			break
	var current: Array = []
	for offset in range(1, count + 1):
		var index := posmod(origin + offset, count)
		if flags[index]:
			current.append(index)
		elif not current.is_empty():
			runs.append(current)
			current = []
	if not current.is_empty():
		runs.append(current)
	runs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	return runs


static func _section_ids(p_sections: Array, p_run: Array) -> Array:
	var ids: Array = []
	for index in p_run:
		ids.append(str((p_sections[index] as Dictionary)["section_id"]))
	return ids


static func _run_has_tag(p_sections: Array, p_run: Array, p_tag: String) -> bool:
	for index in p_run:
		if ((p_sections[index] as Dictionary)["feature_tags"] as Array).has(p_tag):
			return true
	return false


static func _check_sequence_run(p_sections: Array, p_run: Array, p_thresholds: Dictionary) -> Dictionary:
	var min_turn := float(p_thresholds["corner_min_turn_deg"])
	var corners: Array = []
	for index in p_run:
		for turn in (p_sections[index] as Dictionary)["turns"]:
			var corner_class := str(turn["corner_class"])
			if (corner_class == "tight" or corner_class == "medium") and absf(float(turn["turn_deg"])) >= min_turn:
				corners.append(turn)
	var alternations := 0
	for index in range(1, corners.size()):
		if signf(float(corners[index]["turn_deg"])) != signf(float(corners[index - 1]["turn_deg"])):
			alternations += 1
	var all_turns: Array = []
	for index in p_run:
		for turn in (p_sections[index] as Dictionary)["turns"]:
			if bool(turn["significant"]):
				all_turns.append(_turn_label(turn))
	var required_corners := int(p_thresholds["sequence_min_corners"])
	var required_alternations := int(p_thresholds["sequence_min_alternations"])
	var verified := corners.size() >= required_corners and alternations >= required_alternations
	var ids := _section_ids(p_sections, p_run)
	var hint := ""
	if not verified:
		hint = (
			"run %s holds %d tight/medium corner(s) of at least %.0f degrees with %d direction "
			+ "alternation(s); significant turns: %s. A tight/medium sequence needs at least %d such "
			+ "corners (radius <= %.1f m) with at least %d alternation: add an opposite-direction "
			+ "corner at radius <= %.1f m or drop the sequence tags"
		) % [
			"+".join(ids), corners.size(), min_turn, alternations,
			", ".join(all_turns) if not all_turns.is_empty() else "none",
			required_corners, float(p_thresholds["medium_max_radius_m"]), required_alternations,
			float(p_thresholds["medium_max_radius_m"]),
		]
	return {
		"kind": "tight_medium_sequence",
		"sections": p_run.duplicate(),
		"section_ids": ids,
		"explicitly_tagged": _run_has_tag(p_sections, p_run, TAG_TIGHT_MEDIUM_SEQUENCE),
		"verified": verified,
		"measured": {
			"tight_medium_corners": corners.size(),
			"direction_alternations": alternations,
			"significant_turns": all_turns,
		},
		"required": {
			"tight_medium_corners": required_corners,
			"direction_alternations": required_alternations,
			"corner_max_radius_m": float(p_thresholds["medium_max_radius_m"]),
			"corner_min_turn_deg": min_turn,
		},
		"hint": hint,
	}


static func _check_acceleration_run(
	p_profile: Dictionary,
	p_sections: Array,
	p_run: Array,
	p_thresholds: Dictionary
) -> Dictionary:
	var total_length := float(p_profile["total_length_m"])
	var first: Dictionary = p_sections[p_run[0]]
	var last: Dictionary = p_sections[p_run[p_run.size() - 1]]
	var a := float(first["start_s"])
	var b := float(last["end_s"])
	if b <= a:
		b += total_length
	var longest := 0.0
	for run in p_profile["plan_runs"]:
		if int((run as Dictionary)["sign"]) != 0:
			continue
		longest = maxf(longest, _cyclic_overlap(a, b, float(run["start_s"]), float(run["length_m"]), total_length))
	var required := float(p_thresholds["acceleration_straight_min_m"])
	var verified := longest >= required
	var ids := _section_ids(p_sections, p_run)
	var hint := ""
	if not verified:
		hint = (
			"longest straight (plan radius >= %.0f m) inside %s is %.1f m; an acceleration straight "
			+ "needs %.0f m: straighten the run or move the tag to a straight of that length"
		) % [float(p_thresholds["straight_min_radius_m"]), "+".join(ids), longest, required]
	return {
		"kind": TAG_ACCELERATION_STRAIGHT,
		"sections": p_run.duplicate(),
		"section_ids": ids,
		"verified": verified,
		"measured": {"longest_straight_m": _round_m(longest), "run_length_m": _round_m(b - a)},
		"required": {"longest_straight_m": required, "straight_min_radius_m": float(p_thresholds["straight_min_radius_m"])},
		"hint": hint,
	}


static func _check_sustained_run(p_sections: Array, p_run: Array, p_direction: int, p_thresholds: Dictionary) -> Dictionary:
	var first: Dictionary = p_sections[p_run[0]]
	var last: Dictionary = p_sections[p_run[p_run.size() - 1]]
	var rise := float(last["end_y_m"]) - float(first["start_y_m"])
	var length := 0.0
	for index in p_run:
		length += float((p_sections[index] as Dictionary)["length_m"])
	var mean_grade_pct := 100.0 * rise / length
	var required_change := float(p_thresholds["sustained_min_elevation_change_m"])
	var required_grade := float(p_thresholds["sustained_min_mean_grade_pct"])
	var signed_rise := rise * float(p_direction)
	var signed_grade := mean_grade_pct * float(p_direction)
	var verified := signed_rise >= required_change and signed_grade >= required_grade
	var ids := _section_ids(p_sections, p_run)
	var word := "climb" if p_direction > 0 else "descent"
	var hint := ""
	if not verified:
		hint = (
			"%s changes elevation by %+.2f m over %.1f m (mean grade %+.2f%%); a sustained %s needs "
			+ "%s%.0f m at a mean grade of %s%.1f%% or steeper: steepen or lengthen the %s, or drop the tag"
		) % [
			"+".join(ids), rise, length, mean_grade_pct, word,
			"+" if p_direction > 0 else "-", required_change,
			"+" if p_direction > 0 else "-", required_grade, word,
		]
	return {
		"kind": TAG_SUSTAINED_CLIMB if p_direction > 0 else TAG_SUSTAINED_DESCENT,
		"sections": p_run.duplicate(),
		"section_ids": ids,
		"verified": verified,
		"measured": {
			"elevation_change_m": _round_m(rise),
			"length_m": _round_m(length),
			"mean_grade_pct": _round_pct(mean_grade_pct),
		},
		"required": {
			"elevation_change_m": required_change * float(p_direction),
			"mean_grade_pct": required_grade * float(p_direction),
		},
		"hint": hint,
	}


static func _turn_label(p_turn: Dictionary) -> String:
	return "%s %.1f deg R%.1f m @%.0f" % [
		str(p_turn["direction"]), absf(float(p_turn["turn_deg"])),
		float(p_turn["min_radius_m"]), float(p_turn["apex_s"]),
	]


## Largest qualifying corner of a class: a whole turn whose apex lies in the
## section, or the part of one turn inside the section.
static func _best_turn(p_section: Dictionary, p_class: String, p_thresholds: Dictionary) -> Dictionary:
	var min_turn := float(p_thresholds["corner_min_turn_deg"])
	var best: Dictionary = {}
	for key in ["turns", "segments"]:
		for turn in p_section[key]:
			if str(turn["corner_class"]) == p_class and absf(float(turn["turn_deg"])) >= min_turn:
				if best.is_empty() or absf(float(turn["turn_deg"])) > absf(float(best["turn_deg"])):
					best = turn
	return best


static func _largest_turn(p_section: Dictionary, p_key: String) -> Dictionary:
	var best: Dictionary = {}
	for turn in p_section[p_key]:
		if best.is_empty() or absf(float(turn["turn_deg"])) > absf(float(best["turn_deg"])):
			best = turn
	return best


static func _best_vertical(p_section: Dictionary, p_kind: String) -> Dictionary:
	var best: Dictionary = {}
	for curve in p_section["vertical_curves"]:
		if str(curve["kind"]) != p_kind:
			continue
		if best.is_empty() or absf(float(curve["grade_change"])) > absf(float(best["grade_change"])):
			best = curve
	return best


## Which checkable tags the section's own geometry supports, independent of
## its authored tags. Run-level tags are judged on the section alone.
static func _supported_tags(p_section: Dictionary, p_thresholds: Dictionary) -> Array:
	var supported: Array = []
	if not _best_turn(p_section, "tight", p_thresholds).is_empty():
		supported.append(TAG_TIGHT_CORNER)
	if not _best_turn(p_section, "medium", p_thresholds).is_empty():
		supported.append(TAG_MEDIUM_CORNER)
	if not _best_turn(p_section, "sweeper", p_thresholds).is_empty():
		supported.append(TAG_BROAD_SWEEPER)
	var corners: Array = []
	var min_turn := float(p_thresholds["corner_min_turn_deg"])
	for turn in p_section["turns"]:
		var corner_class := str(turn["corner_class"])
		if (corner_class == "tight" or corner_class == "medium") and absf(float(turn["turn_deg"])) >= min_turn:
			corners.append(turn)
	var alternations := 0
	for index in range(1, corners.size()):
		if signf(float(corners[index]["turn_deg"])) != signf(float(corners[index - 1]["turn_deg"])):
			alternations += 1
	if corners.size() >= int(p_thresholds["sequence_min_corners"]) and alternations >= int(p_thresholds["sequence_min_alternations"]):
		supported.append(TAG_TIGHT_MEDIUM_SEQUENCE)
	if float(p_section["longest_straight_m"]) >= float(p_thresholds["acceleration_straight_min_m"]):
		supported.append(TAG_ACCELERATION_STRAIGHT)
	if absf(float(p_section["width_end_m"]) - float(p_section["width_start_m"])) >= float(p_thresholds["width_transition_min_m"]):
		supported.append(TAG_WIDTH_TRANSITION)
	var rise := float(p_section["net_rise_m"])
	var grade_pct := 100.0 * float(p_section["mean_grade"])
	var sustained_change := float(p_thresholds["sustained_min_elevation_change_m"])
	var sustained_grade := float(p_thresholds["sustained_min_mean_grade_pct"])
	if rise >= sustained_change and grade_pct >= sustained_grade:
		supported.append(TAG_SUSTAINED_CLIMB)
	if -rise >= sustained_change and -grade_pct >= sustained_grade:
		supported.append(TAG_SUSTAINED_DESCENT)
	var min_change := float(p_thresholds["vertical_curve_min_grade_change_pct"]) / 100.0
	var crest := _best_vertical(p_section, TAG_CREST)
	if not crest.is_empty() and absf(float(crest["grade_change"])) >= min_change:
		supported.append(TAG_CREST)
	var compression := _best_vertical(p_section, TAG_COMPRESSION)
	if not compression.is_empty() and absf(float(compression["grade_change"])) >= min_change:
		supported.append(TAG_COMPRESSION)
	if float(p_section["longest_straight_m"]) >= float(p_thresholds["speed_straight_min_m"]):
		supported.append(TAG_SPEED_STRAIGHT)
	if minf(float(p_section["width_start_m"]), float(p_section["width_end_m"])) <= float(p_thresholds["squeeze_max_width_m"]):
		supported.append(TAG_SQUEEZE)
	var climb_change := float(p_thresholds["climb_min_elevation_change_m"])
	if rise >= climb_change:
		supported.append(TAG_CLIMB)
	if -rise >= climb_change:
		supported.append(TAG_DOWNHILL)
	return supported


static func _find_run_result(p_results: Array, p_section_index: int, p_kind: String) -> Dictionary:
	for result in p_results:
		if str(result["kind"]) == p_kind and (result["sections"] as Array).has(p_section_index):
			return result
	return {}


static func _check_section_tags(
	p_section: Dictionary,
	p_sequence_results: Array,
	p_acceleration_results: Array,
	p_sustained_results: Array,
	p_grid: Dictionary,
	p_thresholds: Dictionary
) -> void:
	var supported := _supported_tags(p_section, p_thresholds)
	p_section["supported_tags"] = supported
	var checks: Array = []
	var unchecked: Array = []
	var index := int(p_section["index"])
	var tags: Array = p_section["feature_tags"]
	for tag_value in tags:
		var tag := str(tag_value)
		if tag_class(tag).is_empty():
			unchecked.append(tag)
			continue
		match tag:
			TAG_TIGHT_CORNER, TAG_MEDIUM_CORNER, TAG_BROAD_SWEEPER:
				checks.append(_check_corner_tag(p_section, tag, supported, p_thresholds))
			TAG_TIGHT_MEDIUM_SEQUENCE:
				checks.append(_run_tag_check(
					tag, REQ_TIGHT_MEDIUM_SEQUENCES,
					_find_run_result(p_sequence_results, index, "tight_medium_sequence")
				))
			TAG_ACCELERATION_STRAIGHT:
				checks.append(_run_tag_check(
					tag, REQ_ACCELERATION_STRAIGHT,
					_find_run_result(p_acceleration_results, index, TAG_ACCELERATION_STRAIGHT)
				))
			TAG_SUSTAINED_CLIMB, TAG_SUSTAINED_DESCENT:
				checks.append(_run_tag_check(
					tag, REQ_SUSTAINED_CLIMB_OR_DESCENT,
					_find_run_result(p_sustained_results, index, tag)
				))
			TAG_WIDTH_TRANSITION:
				checks.append(_check_width_tag(p_section, supported, p_thresholds))
			TAG_CREST, TAG_COMPRESSION:
				checks.append(_check_vertical_tag(p_section, tag, supported, p_thresholds))
			TAG_START_GRID:
				var in_zone := (p_grid["overlapping_sections"] as Array).has(index)
				checks.append({
					"tag": tag,
					"requirement": REQ_START_GRID_ON_STRAIGHT,
					"verified": in_zone,
					"measured": {"overlaps_grid_zone": in_zone},
					"required": {"overlaps_grid_zone": true},
					"hint": "" if in_zone else "section does not overlap the grid zone; move the tag to the sections around the start/finish line",
				})
			_:
				checks.append(_check_descriptive_tag(p_section, tag, supported, p_thresholds))
	p_section["tag_checks"] = checks
	p_section["unchecked_tags"] = unchecked


static func _run_tag_check(p_tag: String, p_requirement: String, p_result: Dictionary) -> Dictionary:
	return {
		"tag": p_tag,
		"requirement": p_requirement,
		"verified": bool(p_result.get("verified", false)),
		"measured": (p_result.get("measured", {}) as Dictionary).duplicate(true),
		"required": (p_result.get("required", {}) as Dictionary).duplicate(true),
		"hint": str(p_result.get("hint", "")),
	}


static func _retag_suggestion(p_supported: Array) -> String:
	var plan: Array = []
	for tag in [TAG_TIGHT_CORNER, TAG_MEDIUM_CORNER, TAG_BROAD_SWEEPER, TAG_ACCELERATION_STRAIGHT, TAG_SPEED_STRAIGHT]:
		if p_supported.has(tag):
			plan.append(tag)
	if plan.is_empty():
		return "the geometry supports no corner or straight class here"
	return "the geometry supports %s" % ", ".join(plan)


static func _check_corner_tag(
	p_section: Dictionary,
	p_tag: String,
	p_supported: Array,
	p_thresholds: Dictionary
) -> Dictionary:
	var corner_class := "tight"
	if p_tag == TAG_MEDIUM_CORNER:
		corner_class = "medium"
	elif p_tag == TAG_BROAD_SWEEPER:
		corner_class = "sweeper"
	var low := 0.0
	var high := float(p_thresholds["tight_max_radius_m"])
	if corner_class == "medium":
		low = float(p_thresholds["tight_max_radius_m"])
		high = float(p_thresholds["medium_max_radius_m"])
	elif corner_class == "sweeper":
		low = float(p_thresholds["medium_max_radius_m"])
		high = float(p_thresholds["sweeper_max_radius_m"])
	var min_turn := float(p_thresholds["corner_min_turn_deg"])
	var best := _best_turn(p_section, corner_class, p_thresholds)
	var verified := not best.is_empty()
	var measured := {
		"section_signed_turn_deg": _round_deg(float(p_section["signed_turn_deg"])),
		"section_min_radius_m": _round_m(float(p_section["min_radius_m"])),
		"turns": _public_turns(p_section["turns"]),
		"segments": _public_turns(p_section["segments"]),
	}
	var hint := ""
	if not verified:
		var observed := "the road inside this section never turns tighter than %.0f m radius (net %+.1f degrees)" % [
			float(p_thresholds["straight_min_radius_m"]), float(p_section["signed_turn_deg"]),
		]
		var segment := _largest_turn(p_section, "segments")
		if not segment.is_empty():
			observed = "the largest turn inside this section is %s (%s class)" % [
				_turn_label(segment), str(segment["corner_class"]),
			]
		var apex_turn := _largest_turn(p_section, "turns")
		var same_turn := (
			not segment.is_empty() and not apex_turn.is_empty()
			and is_equal_approx(float(segment["apex_s"]), float(apex_turn["apex_s"]))
			and absf(float(segment["turn_deg"]) - float(apex_turn["turn_deg"])) < 0.5
		)
		if not apex_turn.is_empty() and not same_turn:
			observed += "; the largest whole turn with its apex here is %s (%s class)" % [
				_turn_label(apex_turn), str(apex_turn["corner_class"]),
			]
		hint = (
			"%s; %s needs a turn of at least %.0f degrees with minimum plan radius in (%.1f, %.1f] m. "
			+ "Reshape the corner or retag: %s"
		) % [observed, p_tag, min_turn, low, high, _retag_suggestion(p_supported)]
	return {
		"tag": p_tag,
		"requirement": REQ_BROAD_SWEEPERS if p_tag == TAG_BROAD_SWEEPER else REQ_TIGHT_MEDIUM_SEQUENCES,
		"verified": verified,
		"measured": measured,
		"required": {"min_radius_above_m": low, "min_radius_at_most_m": high, "min_turn_deg": min_turn},
		"hint": hint,
	}


static func _check_width_tag(p_section: Dictionary, p_supported: Array, p_thresholds: Dictionary) -> Dictionary:
	var delta := float(p_section["width_end_m"]) - float(p_section["width_start_m"])
	var required := float(p_thresholds["width_transition_min_m"])
	var verified := p_supported.has(TAG_WIDTH_TRANSITION)
	var hint := ""
	if not verified:
		hint = "authored width goes %.1f -> %.1f m (%+.1f m); a width transition needs at least %.1f m of change across the section" % [
			float(p_section["width_start_m"]), float(p_section["width_end_m"]), delta, required,
		]
	return {
		"tag": TAG_WIDTH_TRANSITION,
		"requirement": REQ_WIDTH_TRANSITIONS,
		"verified": verified,
		"measured": {
			"width_start_m": _round_m(float(p_section["width_start_m"])),
			"width_end_m": _round_m(float(p_section["width_end_m"])),
			"width_delta_m": _round_m(delta),
		},
		"required": {"abs_width_delta_m": required},
		"hint": hint,
	}


static func _check_vertical_tag(
	p_section: Dictionary,
	p_tag: String,
	p_supported: Array,
	p_thresholds: Dictionary
) -> Dictionary:
	var verified := p_supported.has(p_tag)
	var best := _best_vertical(p_section, p_tag)
	var required_change := float(p_thresholds["vertical_curve_min_grade_change_pct"])
	var max_radius := float(p_thresholds["vertical_curve_max_radius_m"])
	var measured := {
		"grade_start_to_end_pct": [_round_pct(100.0 * _first_grade(p_section)), _round_pct(100.0 * _last_grade(p_section))],
		"max_grade_rise_pct": _round_pct(100.0 * float(p_section["max_grade_rise"])),
		"max_grade_drop_pct": _round_pct(100.0 * float(p_section["max_grade_drop"])),
		"vertical_curves": _public_vertical(p_section["vertical_curves"]),
	}
	var hint := ""
	if not verified:
		var observed := ""
		if best.is_empty():
			observed = "no %s curve sharper than %.0f m vertical radius has its apex here (largest grade %s within the section %.2f points)" % [
				"convex" if p_tag == TAG_CREST else "concave", max_radius,
				"drop" if p_tag == TAG_CREST else "rise",
				100.0 * float(p_section["max_grade_drop"] if p_tag == TAG_CREST else p_section["max_grade_rise"]),
			]
		else:
			observed = "the strongest %s here changes grade by %.2f points (vertical radius %.0f m)" % [
				p_tag, 100.0 * absf(float(best["grade_change"])), float(best["min_vertical_radius_m"]),
			]
		hint = "%s; a %s needs a grade %s of at least %.1f points at a vertical radius <= %.0f m: reshape the profile or drop the tag" % [
			observed, p_tag, "drop" if p_tag == TAG_CREST else "rise", required_change, max_radius,
		]
	return {
		"tag": p_tag,
		"requirement": REQ_CREST_OR_COMPRESSION,
		"verified": verified,
		"measured": measured,
		"required": {"grade_change_pct": required_change, "max_vertical_radius_m": max_radius},
		"hint": hint,
	}


static func _first_grade(p_section: Dictionary) -> float:
	return float(p_section.get("grade_first", 0.0))


static func _last_grade(p_section: Dictionary) -> float:
	return float(p_section.get("grade_last", 0.0))


static func _check_descriptive_tag(
	p_section: Dictionary,
	p_tag: String,
	p_supported: Array,
	p_thresholds: Dictionary
) -> Dictionary:
	var verified := p_supported.has(p_tag)
	var measured := {}
	var required := {}
	var hint := ""
	match p_tag:
		TAG_SPEED_STRAIGHT:
			measured = {"longest_straight_m": _round_m(float(p_section["longest_straight_m"]))}
			required = {"longest_straight_m": float(p_thresholds["speed_straight_min_m"])}
			if not verified:
				hint = "longest straight in the section is %.1f m (minimum plan radius %.1f m); a speed straight needs %.0f m at radius >= %.0f m" % [
					float(p_section["longest_straight_m"]), float(p_section["min_radius_m"]),
					float(p_thresholds["speed_straight_min_m"]), float(p_thresholds["straight_min_radius_m"]),
				]
		TAG_SQUEEZE:
			var narrowest := minf(float(p_section["width_start_m"]), float(p_section["width_end_m"]))
			measured = {"min_width_m": _round_m(narrowest)}
			required = {"min_width_at_most_m": float(p_thresholds["squeeze_max_width_m"])}
			if not verified:
				hint = "narrowest authored width is %.1f m; a squeeze narrows to %.1f m or less" % [
					narrowest, float(p_thresholds["squeeze_max_width_m"]),
				]
		TAG_CLIMB, TAG_DOWNHILL:
			var direction := 1.0 if p_tag == TAG_CLIMB else -1.0
			measured = {"elevation_change_m": _round_m(float(p_section["net_rise_m"]))}
			required = {"elevation_change_m": direction * float(p_thresholds["climb_min_elevation_change_m"])}
			if not verified:
				hint = "elevation changes by %+.2f m across the section; %s needs %s%.1f m" % [
					float(p_section["net_rise_m"]), p_tag, "+" if direction > 0.0 else "-",
					float(p_thresholds["climb_min_elevation_change_m"]),
				]
	return {
		"tag": p_tag,
		"requirement": "",
		"verified": verified,
		"measured": measured,
		"required": required,
		"hint": hint,
	}


# --- Grid ---------------------------------------------------------------------


static func _measure_grid(p_profile: Dictionary, p_sections: Array, p_thresholds: Dictionary) -> Dictionary:
	var total_length := float(p_profile["total_length_m"])
	var m := int(p_profile["m"])
	var stations: PackedFloat64Array = p_profile["s"]
	var kappa: PackedFloat64Array = p_profile["kappa"]
	var widths: PackedFloat64Array = p_profile["width"]
	var grade: PackedFloat64Array = p_profile["grade"]
	var span_of: PackedInt32Array = p_profile["span_of"]
	var rows := int(p_thresholds["grid_rows"])
	var columns := int(p_thresholds["grid_columns"])
	var row_spacing := float(p_thresholds["grid_row_spacing_m"])
	var depth := float(rows) * row_spacing + 0.5 * float(p_thresholds["car_length_m"])
	var launch := float(p_thresholds["launch_zone_m"])
	var required_width := (
		float(columns - 1) * float(p_thresholds["grid_column_spacing_m"])
		+ float(p_thresholds["car_width_m"])
		+ 2.0 * float(p_thresholds["grid_edge_margin_m"])
	)
	var zone_start := total_length - depth
	var findings: Array = []
	var slot_rows: Array = []
	for row in range(rows):
		slot_rows.append(_round_m(total_length - float(row + 1) * row_spacing))

	if depth + launch >= total_length:
		findings.append(_finding(
			FINDING_GRID_DOES_NOT_FIT, SEVERITY_FAILURE, REQ_START_GRID_ON_STRAIGHT, [], TAG_START_GRID,
			{"lap_length_m": _round_m(total_length)}, {"grid_and_launch_m": _round_m(depth + launch)},
			"the lap is shorter than the grid depth plus the launch zone"
		))
		return {
			"findings": findings,
			"overlapping_sections": [],
			"public": {"fits": false, "zone_start_s": _round_m(zone_start), "launch_end_s": _round_m(launch)},
		}

	var zone_indices: Array[int] = []
	for index in range(m):
		if stations[index] >= zone_start:
			zone_indices.append(index)
	for index in range(m):
		if stations[index] <= launch:
			zone_indices.append(index)
	var max_kappa := 0.0
	var apex_s := zone_start
	var apex_span := span_of[zone_indices[0]]
	var min_width := INF
	var max_abs_grade := 0.0
	var overlapping: Array = []
	for index in zone_indices:
		if absf(kappa[index]) > max_kappa:
			max_kappa = absf(kappa[index])
			apex_s = stations[index]
			apex_span = span_of[index]
		min_width = minf(min_width, widths[index])
		max_abs_grade = maxf(max_abs_grade, absf(grade[index]))
		if not overlapping.has(span_of[index]):
			overlapping.append(span_of[index])
	var first_index: int = zone_indices[0]
	var last_index: int = zone_indices[zone_indices.size() - 1] + m
	var heading_change := rad_to_deg(
		_cyclic_cumulative(p_profile, "cum_heading", last_index)
		- _cyclic_cumulative(p_profile, "cum_heading", first_index)
	)
	var min_radius := _radius(max_kappa)
	var overlapping_ids: Array = []
	for span in overlapping:
		overlapping_ids.append(str((p_sections[span] as Dictionary)["section_id"]))

	var min_radius_required := float(p_thresholds["grid_min_radius_m"])
	var heading_allowed := float(p_thresholds["grid_max_heading_change_deg"])
	var straight := min_radius >= min_radius_required and absf(heading_change) <= heading_allowed
	if not straight:
		findings.append(_finding(
			FINDING_GRID_ZONE_NOT_STRAIGHT, SEVERITY_FAILURE, REQ_START_GRID_ON_STRAIGHT, overlapping_ids, TAG_START_GRID,
			{
				"min_radius_m": _round_m(min_radius),
				"min_radius_s": _round_m(apex_s),
				"min_radius_section_id": str((p_sections[apex_span] as Dictionary)["section_id"]),
				"heading_change_deg": _round_deg(heading_change),
			},
			{"min_radius_m": min_radius_required, "max_abs_heading_change_deg": heading_allowed},
			(
				"the grid zone (s %.1f -> line -> s %.1f; rows at %s) bends: minimum plan radius %.1f m at s=%.1f "
				+ "in %s, heading change %+.1f degrees. Move the start/finish line onto a straight of at least "
				+ "%.1f m (radius >= %.0f m) or straighten the road around it"
			) % [
				zone_start, launch, str(slot_rows), min_radius, apex_s,
				str((p_sections[apex_span] as Dictionary)["section_id"]), heading_change,
				depth + launch, min_radius_required,
			]
		))
	if min_width < required_width:
		findings.append(_finding(
			FINDING_GRID_ZONE_NARROW, SEVERITY_FAILURE, REQ_START_GRID_ON_STRAIGHT, overlapping_ids, TAG_START_GRID,
			{"min_width_m": _round_m(min_width)}, {"min_width_m": _round_m(required_width)},
			"the grid zone narrows to %.1f m; %d columns need %.1f m" % [min_width, columns, required_width]
		))
	var untagged: Array = []
	for span in overlapping:
		if not ((p_sections[span] as Dictionary)["feature_tags"] as Array).has(TAG_START_GRID):
			untagged.append(str((p_sections[span] as Dictionary)["section_id"]))
	if not untagged.is_empty():
		findings.append(_finding(
			FINDING_GRID_ZONE_UNTAGGED, SEVERITY_FAILURE, REQ_START_GRID_ON_STRAIGHT, untagged, TAG_START_GRID,
			{"untagged_sections": untagged}, {"tag": TAG_START_GRID},
			"sections under the grid or launch zone lack start_grid: %s" % ", ".join(untagged)
		))
	var outside: Array = []
	for section in p_sections:
		if (section["feature_tags"] as Array).has(TAG_START_GRID) and not overlapping.has(int(section["index"])):
			outside.append(str(section["section_id"]))
	if not outside.is_empty():
		findings.append(_finding(
			FINDING_GRID_TAG_OUTSIDE_ZONE, SEVERITY_FAILURE, REQ_START_GRID_ON_STRAIGHT, outside, TAG_START_GRID,
			{"sections": outside}, {"overlaps_grid_zone": true},
			"start_grid is tagged on sections away from the grid zone: %s" % ", ".join(outside)
		))

	return {
		"findings": findings,
		"overlapping_sections": overlapping,
		"public": {
			"fits": true,
			"zone_start_s": _round_m(zone_start),
			"grid_line_s": _round_m(total_length),
			"launch_end_s": _round_m(launch),
			"grid_depth_m": _round_m(depth),
			"slot_row_stations_s": slot_rows,
			"min_radius_m": _round_m(min_radius),
			"min_radius_s": _round_m(apex_s),
			"heading_change_deg": _round_deg(heading_change),
			"min_width_m": _round_m(min_width),
			"required_width_m": _round_m(required_width),
			"max_abs_grade_pct": _round_pct(100.0 * max_abs_grade),
			"section_ids": overlapping_ids,
			"straight": straight,
		},
	}


# --- Requirements -------------------------------------------------------------


static func _evaluate_requirements(
	p_sections: Array,
	p_sequence_results: Array,
	p_acceleration_results: Array,
	p_sustained_results: Array,
	p_grid: Dictionary,
	p_thresholds: Dictionary
) -> Array:
	var requirements: Array = []

	var sweeper_tagged: Array = []
	var sweeper_verified: Array = []
	var sweeper_candidates: Array = []
	var width_tagged: Array = []
	var width_verified: Array = []
	var width_candidates: Array = []
	var vertical_tagged: Array = []
	var vertical_verified: Array = []
	var vertical_candidates: Array = []
	var corner_candidates: Array = []
	var straight_candidates: Array = []
	var sustained_candidates: Array = []
	for section in p_sections:
		var id := str(section["section_id"])
		var tags: Array = section["feature_tags"]
		var supported: Array = section["supported_tags"]
		var verified_tags: Array = []
		for check in section["tag_checks"]:
			if bool(check["verified"]):
				verified_tags.append(str(check["tag"]))
		if tags.has(TAG_BROAD_SWEEPER):
			sweeper_tagged.append(id)
			if verified_tags.has(TAG_BROAD_SWEEPER):
				sweeper_verified.append(id)
		elif supported.has(TAG_BROAD_SWEEPER):
			sweeper_candidates.append(id)
		if tags.has(TAG_WIDTH_TRANSITION):
			width_tagged.append(id)
			if verified_tags.has(TAG_WIDTH_TRANSITION):
				width_verified.append(id)
		elif supported.has(TAG_WIDTH_TRANSITION):
			width_candidates.append(id)
		if tags.has(TAG_CREST) or tags.has(TAG_COMPRESSION):
			vertical_tagged.append(id)
			if verified_tags.has(TAG_CREST) or verified_tags.has(TAG_COMPRESSION):
				vertical_verified.append(id)
		elif supported.has(TAG_CREST) or supported.has(TAG_COMPRESSION):
			vertical_candidates.append(id)
		var has_sequence_tag := false
		for tag in SEQUENCE_RUN_TAGS:
			if tags.has(tag):
				has_sequence_tag = true
		if not has_sequence_tag and (supported.has(TAG_TIGHT_CORNER) or supported.has(TAG_MEDIUM_CORNER)):
			corner_candidates.append(id)
		if not tags.has(TAG_ACCELERATION_STRAIGHT) and supported.has(TAG_ACCELERATION_STRAIGHT):
			straight_candidates.append(id)
		if not tags.has(TAG_SUSTAINED_CLIMB) and not tags.has(TAG_SUSTAINED_DESCENT):
			if supported.has(TAG_SUSTAINED_CLIMB) or supported.has(TAG_SUSTAINED_DESCENT):
				sustained_candidates.append(id)

	requirements.append(_requirement(
		REQ_BROAD_SWEEPERS, int(p_thresholds["required_broad_sweepers"]),
		sweeper_tagged, sweeper_verified, sweeper_candidates, "broad sweepers"
	))
	var sequence_tagged: Array = []
	var sequence_verified: Array = []
	for result in p_sequence_results:
		var label := "+".join(result["section_ids"])
		sequence_tagged.append(label)
		if bool(result["verified"]):
			sequence_verified.append(label)
	requirements.append(_requirement(
		REQ_TIGHT_MEDIUM_SEQUENCES, int(p_thresholds["required_tight_medium_sequences"]),
		sequence_tagged, sequence_verified, corner_candidates, "tight/medium turning sequences"
	))
	var straight_tagged: Array = []
	var straight_verified: Array = []
	for result in p_acceleration_results:
		var label := "+".join(result["section_ids"])
		straight_tagged.append(label)
		if bool(result["verified"]):
			straight_verified.append(label)
	requirements.append(_requirement(
		REQ_ACCELERATION_STRAIGHT, int(p_thresholds["required_acceleration_straights"]),
		straight_tagged, straight_verified, straight_candidates, "acceleration straights"
	))
	requirements.append(_requirement(
		REQ_WIDTH_TRANSITIONS, int(p_thresholds["required_width_transitions"]),
		width_tagged, width_verified, width_candidates, "width transitions"
	))
	var sustained_tagged: Array = []
	var sustained_verified: Array = []
	for result in p_sustained_results:
		var label := "+".join(result["section_ids"])
		sustained_tagged.append(label)
		if bool(result["verified"]):
			sustained_verified.append(label)
	requirements.append(_requirement(
		REQ_SUSTAINED_CLIMB_OR_DESCENT, int(p_thresholds["required_sustained_climbs_or_descents"]),
		sustained_tagged, sustained_verified, sustained_candidates, "sustained climbs or descents"
	))
	requirements.append(_requirement(
		REQ_CREST_OR_COMPRESSION, int(p_thresholds["required_crests_or_compressions"]),
		vertical_tagged, vertical_verified, vertical_candidates, "crests or compressions"
	))

	var grid_public: Dictionary = p_grid["public"]
	var grid_ok := (p_grid["findings"] as Array).is_empty()
	requirements.append({
		"id": REQ_START_GRID_ON_STRAIGHT,
		"required": 1,
		"verified_count": 1 if grid_ok else 0,
		"met": grid_ok,
		"tagged_instances": (grid_public.get("section_ids", []) as Array).duplicate(),
		"verified_instances": (grid_public.get("section_ids", []) as Array).duplicate() if grid_ok else [],
		"untagged_candidates": [],
		"hint": "" if grid_ok else "see the grid findings for the zone geometry",
	})
	return requirements


static func _requirement(
	p_id: String,
	p_required: int,
	p_tagged: Array,
	p_verified: Array,
	p_candidates: Array,
	p_label: String
) -> Dictionary:
	var met := p_verified.size() >= p_required
	var hint := ""
	if not met:
		hint = "%d of %d required %s verified (tagged: %s)" % [
			p_verified.size(), p_required, p_label,
			", ".join(p_tagged) if not p_tagged.is_empty() else "none",
		]
		if not p_candidates.is_empty():
			hint += "; untagged sections whose geometry qualifies: %s" % ", ".join(p_candidates)
		else:
			hint += "; no untagged section qualifies, so the layout needs reshaping"
	return {
		"id": p_id,
		"required": p_required,
		"verified_count": p_verified.size(),
		"met": met,
		"tagged_instances": p_tagged.duplicate(),
		"verified_instances": p_verified.duplicate(),
		"untagged_candidates": p_candidates.duplicate(),
		"hint": hint,
	}


# --- Overview and public projection ---------------------------------------------


static func _plan_overview(p_profile: Dictionary, p_thresholds: Dictionary) -> Dictionary:
	var significant := deg_to_rad(float(p_thresholds["significant_turn_deg"]))
	var left := 0
	var right := 0
	var alternations := 0
	var previous := 0
	var first_sign := 0
	var classes := {"tight": 0, "medium": 0, "sweeper": 0, "gentle": 0}
	var min_radius := RADIUS_REPORT_CAP_M
	for run in p_profile["plan_runs"]:
		if int(run["sign"]) == 0 or absf(float(run["change"])) < significant:
			continue
		var turn_sign := 1 if float(run["change"]) > 0.0 else -1
		if turn_sign > 0:
			left += 1
		else:
			right += 1
		if previous != 0 and turn_sign != previous:
			alternations += 1
		if first_sign == 0:
			first_sign = turn_sign
		previous = turn_sign
		var radius := _radius(float(run["apex_strength"]))
		min_radius = minf(min_radius, radius)
		classes[_corner_class(radius, p_thresholds)] = int(classes[_corner_class(radius, p_thresholds)]) + 1
	# On a closed lap the last turn also meets the first one.
	if previous != 0 and first_sign != 0 and previous != first_sign and left + right > 1:
		alternations += 1
	var cum_heading: PackedFloat64Array = p_profile["cum_heading"]
	var m := int(p_profile["m"])
	return {
		"significant_turns": left + right,
		"left_turns": left,
		"right_turns": right,
		"direction_alternations": alternations,
		"single_direction_loop": alternations == 0,
		"turns_by_class": classes,
		"min_turn_radius_m": _round_m(min_radius),
		"net_heading_change_deg": _round_deg(rad_to_deg(cum_heading[m] - cum_heading[0])),
	}


static func _public_turns(p_turns: Array) -> Array:
	var out: Array = []
	for turn in p_turns:
		out.append({
			"direction": str(turn["direction"]),
			"turn_deg": _round_deg(float(turn["turn_deg"])),
			"min_radius_m": _round_m(float(turn["min_radius_m"])),
			"apex_s": _round_m(float(turn["apex_s"])),
			"start_s": _round_m(float(turn["start_s"])),
			"length_m": _round_m(float(turn["length_m"])),
			"corner_class": str(turn["corner_class"]),
		})
	return out


static func _public_vertical(p_curves: Array) -> Array:
	var out: Array = []
	for curve in p_curves:
		out.append({
			"kind": str(curve["kind"]),
			"grade_change_pct": _round_pct(100.0 * float(curve["grade_change"])),
			"min_vertical_radius_m": _round_m(float(curve["min_vertical_radius_m"])),
			"apex_s": _round_m(float(curve["apex_s"])),
			"start_s": _round_m(float(curve["start_s"])),
			"length_m": _round_m(float(curve["length_m"])),
		})
	return out


static func _public_runs(p_results: Array) -> Array:
	var out: Array = []
	for result in p_results:
		out.append({
			"section_ids": (result["section_ids"] as Array).duplicate(),
			"explicitly_tagged": bool(result.get("explicitly_tagged", false)),
			"verified": bool(result["verified"]),
			"measured": (result["measured"] as Dictionary).duplicate(true),
			"required": (result["required"] as Dictionary).duplicate(true),
			"hint": str(result["hint"]),
		})
	return out


static func _public_section(p_section: Dictionary) -> Dictionary:
	var tags: Array = []
	for tag in p_section["feature_tags"]:
		tags.append(str(tag))
	var checks: Array = []
	for check in p_section["tag_checks"]:
		checks.append({
			"tag": str(check["tag"]),
			"tag_class": tag_class(str(check["tag"])),
			"verified": bool(check["verified"]),
			"measured": (check["measured"] as Dictionary).duplicate(true),
			"required": (check["required"] as Dictionary).duplicate(true),
			"hint": str(check["hint"]),
		})
	return {
		"index": int(p_section["index"]),
		"section_id": str(p_section["section_id"]),
		"surface_id": str(p_section["surface_id"]),
		"feature_tags": tags,
		"start_s": _round_m(float(p_section["start_s"])),
		"end_s": _round_m(float(p_section["end_s"])),
		"length_m": _round_m(float(p_section["length_m"])),
		"plan": {
			"signed_turn_deg": _round_deg(float(p_section["signed_turn_deg"])),
			"min_radius_m": _round_m(float(p_section["min_radius_m"])),
			"min_radius_s": _round_m(float(p_section["min_radius_s"])),
			"longest_straight_m": _round_m(float(p_section["longest_straight_m"])),
			"direction_alternations": int(p_section["direction_alternations"]),
			"turns": _public_turns(p_section["turns"]),
			"segments": _public_turns(p_section["segments"]),
		},
		"width": {
			"start_m": _round_m(float(p_section["width_start_m"])),
			"end_m": _round_m(float(p_section["width_end_m"])),
			"delta_m": _round_m(float(p_section["width_end_m"]) - float(p_section["width_start_m"])),
		},
		"profile": {
			"start_y_m": _round_m(float(p_section["start_y_m"])),
			"end_y_m": _round_m(float(p_section["end_y_m"])),
			"net_rise_m": _round_m(float(p_section["net_rise_m"])),
			"mean_grade_pct": _round_pct(100.0 * float(p_section["mean_grade"])),
			"min_grade_pct": _round_pct(100.0 * float(p_section["min_grade"])),
			"max_grade_pct": _round_pct(100.0 * float(p_section["max_grade"])),
			"max_grade_rise_pct": _round_pct(100.0 * float(p_section["max_grade_rise"])),
			"max_grade_drop_pct": _round_pct(100.0 * float(p_section["max_grade_drop"])),
			"vertical_curves": _public_vertical(p_section["vertical_curves"]),
		},
		"supported_tags": (p_section["supported_tags"] as Array).duplicate(),
		"tag_checks": checks,
		"unchecked_tags": (p_section["unchecked_tags"] as Array).duplicate(),
	}


# --- Small helpers ------------------------------------------------------------


static func _finding(
	p_code: String,
	p_severity: String,
	p_requirement: String,
	p_section_ids: Array,
	p_tag: String,
	p_measured: Dictionary,
	p_required: Dictionary,
	p_hint: String
) -> Dictionary:
	return {
		"code": p_code,
		"severity": p_severity,
		"requirement": p_requirement,
		"section_ids": p_section_ids.duplicate(),
		"tag": p_tag,
		"measured": p_measured.duplicate(true),
		"required": p_required.duplicate(true),
		"hint": p_hint,
	}


static func _round_m(p_value: float) -> float:
	return snappedf(p_value, 0.001)


static func _round_deg(p_value: float) -> float:
	return snappedf(p_value, 0.01)


static func _round_pct(p_value: float) -> float:
	return snappedf(p_value, 0.01)


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"report": null,
	}
