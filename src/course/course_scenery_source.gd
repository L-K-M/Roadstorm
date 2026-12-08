class_name CourseScenerySource
extends RefCounted

## Strict loader for the per-course scenery sidecar `roadstorm.course_scenery.v1`.
##
## A scenery recipe lives beside its road source (`content/courses/scenery/<slug>.json`
## next to `content/courses/<slug>.json`) and declares what the course shows
## without touching road geometry: the palette reference, sky, fog and sun;
## generator option overrides per station range; the sign policy (braking
## warnings and chevrons before decision points); landmark and spectacle
## records; audio zones; camera hints; authored gate anchors and start-grid
## parameters; and exactly three major set pieces (GAME_DESIGN "Courses").
##
## Two pure stages (no file, clock, RNG, scene or physics access):
##   1. `parse_json` / `parse_document` validate the recipe on its own: exact
##      keys (unknown keys are refused), types, enumerations, numeric bounds,
##      record-ID uniqueness, references between records and the set-piece
##      rules. Success returns an immutable `Recipe` with a canonical hash.
##   2. `resolve` binds a `Recipe` to a validated `RoadSourceDocument` and the
##      `RoadArcSampler.Table` sampled from it (the course's sampled corridor).
##      It refuses stale section references (listing every one), out-of-range
##      stations, empty or backward ranges, landmark footprints intersecting
##      the driving corridor anywhere on the course, spectacles staged inside
##      it, overlapping zones, conflicting overrides, incomplete or
##      contradictory sign policy and an invalid grid or gate layout. Success
##      returns an immutable `Resolution` with its own canonical hash.
##
## Station references name a road section and a position inside it, so a
## reshape that keeps section IDs moves the reference with its section instead
## of silently pointing at a different piece of road:
##   {"section_id": "riviera.07_acceleration_straight", "fraction": 0.25}
##   {"section_id": "riviera.12_cliff_tunnel", "offset_m": 40.0}
## An absolute {"station_m": 812.0} is accepted where no section key fits; the
## resolution lists every such unkeyed reference. A reference to a section the
## road no longer has is stale and refused. A recipe records the road revision
## it was authored against; a different current revision is a warning, not a
## refusal, because keyed references re-resolve and every geometric check
## reruns on the new road. Ranges never wrap across the start line.
##
## Driving corridor. Every corridor sample is a plan-view box centred on the
## sampled road position, aligned with the horizontal forward tangent, half
## width `width_m/2 + CORRIDOR_MARGIN_M` and half length
## `sample_spacing_m/2 * CORRIDOR_SAMPLE_OVERLAP`. A left or right landmark
## footprint may not intersect any corridor box on the whole course. An
## overhead landmark must span the corridor, and its underside must clear the
## road surface by `MIN_OVERHEAD_CLEARANCE_M` at every box it overlaps.
##
## Canonical form and hash. `canonical_json` writes objects with sorted keys,
## no whitespace, strings escaping only quote, backslash and control
## characters, and numbers rounded to micro-units and printed as plain
## decimals without trailing zeros. The recipe hash covers the validated
## document; the resolution hash covers every resolved value. Recipe text is
## restricted to plain decimals with at most six fractional digits and fifteen
## digits in total, so the canonical numbers cannot hit a rounding tie.
##
## As with the sibling course slices, GDScript's `Object.set` private-member
## escape is a documented residual rather than part of the API.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const CourseCatalog := preload("res://src/course/course_catalog.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseTerrainGenerator := preload("res://src/course/generators/course_terrain_generator.gd")
const CourseTunnelGenerator := preload("res://src/course/generators/course_tunnel_generator.gd")
const CourseBarrierGenerator := preload("res://src/course/generators/course_barrier_generator.gd")
const CourseBridgeGenerator := preload("res://src/course/generators/course_bridge_generator.gd")
const CourseTreeGenerator := preload("res://src/course/generators/course_tree_generator.gd")
const CourseCliffGenerator := preload("res://src/course/generators/course_cliff_generator.gd")

const SCHEMA := "roadstorm.course_scenery.v1"
const RESOLUTION_SCHEMA := "roadstorm.course_scenery_resolution.v1"

const KEY_SCHEMA := "schema"
const KEY_COURSE_ID := "course_id"
const KEY_RECIPE_REVISION := "recipe_revision"
const KEY_STATUS := "status"
const KEY_AUTHORED_AGAINST := "authored_against"
const KEY_ENVIRONMENT := "environment"
const KEY_GENERATOR_OVERRIDES := "generator_overrides"
const KEY_SIGN_POLICY := "sign_policy"
const KEY_LANDMARKS := "landmarks"
const KEY_SPECTACLES := "spectacles"
const KEY_SET_PIECES := "set_pieces"
const KEY_AUDIO_ZONES := "audio_zones"
const KEY_CAMERA_HINTS := "camera_hints"
const KEY_RACE_LAYOUT := "race_layout"
const KEY_NOTES := "notes"
const DOCUMENT_KEYS: Array = [
	KEY_SCHEMA, KEY_COURSE_ID, KEY_RECIPE_REVISION, KEY_STATUS, KEY_AUTHORED_AGAINST,
	KEY_ENVIRONMENT, KEY_GENERATOR_OVERRIDES, KEY_SIGN_POLICY, KEY_LANDMARKS,
	KEY_SPECTACLES, KEY_SET_PIECES, KEY_AUDIO_ZONES, KEY_CAMERA_HINTS, KEY_RACE_LAYOUT,
]
const DOCUMENT_OPTIONAL_KEYS: Array = [KEY_NOTES]

const AUTHORED_AGAINST_KEYS: Array = ["road_revision"]
const ENVIRONMENT_KEYS: Array = [
	"palette_id", "palette_keywords", "time_of_day", "weather", "sky", "fog", "sun",
]
const SKY_KEYS: Array = ["zenith_color", "horizon_color"]
const FOG_KEYS: Array = ["color", "start_m", "end_m"]
const SUN_KEYS: Array = ["elevation_deg", "azimuth_deg", "color", "energy"]
const OVERRIDE_KEYS: Array = ["override_id", "generator", "range", "options"]
const SIGN_POLICY_KEYS: Array = ["chevron_spacing_m", "decision_points"]
const DECISION_POINT_KEYS: Array = [
	"decision_id", "at", "direction", "severity", "braking_warning_m", "chevron_count",
]
const LANDMARK_KEYS: Array = [
	"landmark_id", "kind", "range", "side", "lateral_offset_m", "footprint_m",
	"height_m", "lod_distances_m",
]
const LANDMARK_OVERHEAD_KEYS: Array = ["clearance_m"]
const FOOTPRINT_KEYS: Array = ["along_m", "across_m"]
const SPECTACLE_KEYS: Array = ["spectacle_id", "kind", "mode", "range", "placement"]
const PLACEMENT_KEYS: Array = ["side", "lateral_offset_m"]
const PLACEMENT_OVERHEAD_KEYS: Array = ["clearance_m"]
const SET_PIECE_KEYS: Array = ["set_piece_id", "design_text", "landmark_ids", "spectacle_ids"]
const AUDIO_ZONE_KEYS: Array = ["zone_id", "range", "ambience_id", "reverb"]
const CAMERA_HINT_KEYS: Array = ["hint_id", "kind", "range"]
const RACE_LAYOUT_KEYS: Array = ["grid", "gates"]
const GRID_KEYS: Array = ["section_id", "columns", "rows", "column_spacing_m", "row_spacing_m"]
const GATES_KEYS: Array = ["max_spacing_m", "anchors"]
const RANGE_KEYS: Array = ["from", "to"]

const REF_SECTION_ID := "section_id"
const REF_FRACTION := "fraction"
const REF_OFFSET_M := "offset_m"
const REF_STATION_M := "station_m"

const STATUS_VALUES: Array = ["stub", "provisional"]
const TIME_OF_DAY_VALUES: Array = ["morning", "midday", "afternoon", "sunset", "dusk"]
const WEATHER_VALUES: Array = ["clear", "haze", "overcast", "storm_light"]

const SIDE_LEFT := "left"
const SIDE_RIGHT := "right"
const SIDE_OVERHEAD := "overhead"
const SIDE_VALUES: Array = [SIDE_LEFT, SIDE_RIGHT, SIDE_OVERHEAD]
const DIRECTION_VALUES: Array = [SIDE_LEFT, SIDE_RIGHT]
const SEVERITY_VALUES: Array = ["medium", "tight", "hairpin"]
const REVERB_VALUES: Array = ["open", "tunnel", "canyon", "urban", "forest"]

## Landmark vocabulary for the six GAME_DESIGN courses. A new kind is a schema
## revision, so a misspelt kind is refused instead of silently accepted.
const LANDMARK_KINDS: Array = [
	"beach", "marina", "village", "harbor", "lighthouse", "tunnel_portal", "sea_vista",
	"waterfall", "viaduct", "snow_peaks", "cable_car_line", "lake", "timber_bridge",
	"forest_opening", "cascade", "wind_farm", "rail_bridge", "canyon_overlook", "rock_cut",
	"container_cranes", "container_port", "suspension_bridge", "skyline", "sign_gantry",
	"dam", "spillway", "storm_vista", "turbine_ridge", "summit",
]

## GAME_DESIGN "Courses": planes, helicopters, cable cars, trains, ships,
## turbines, waterfalls, flags and simple geometric spectators.
const SPECTACLE_KINDS: Array = [
	"aircraft", "helicopter", "cable_car", "train", "ship", "turbines", "waterfall",
	"flags", "spectators",
]
const MODE_CONTINUOUS := "continuous"
const MODE_ZONE_EVENT := "zone_event"
const MODE_TRACKING := "tracking"
const MODE_VALUES: Array = [MODE_CONTINUOUS, MODE_ZONE_EVENT, MODE_TRACKING]
## Extra keys each mode requires; keys of another mode are refused.
const MODE_KEYS := {
	MODE_CONTINUOUS: ["period_s"],
	MODE_ZONE_EVENT: ["trigger_zone", "cooldown_s", "duration_s"],
	MODE_TRACKING: ["trigger_zone", "cooldown_s"],
}
## Design interpretation of GAME_DESIGN: only the helicopter tracks the
## leading human in its zone; ambient subjects run on the race clock.
const SPECTACLE_KIND_MODES := {
	"aircraft": [MODE_ZONE_EVENT],
	"helicopter": [MODE_TRACKING, MODE_ZONE_EVENT],
	"cable_car": [MODE_CONTINUOUS, MODE_ZONE_EVENT],
	"train": [MODE_ZONE_EVENT, MODE_CONTINUOUS],
	"ship": [MODE_CONTINUOUS, MODE_ZONE_EVENT],
	"turbines": [MODE_CONTINUOUS],
	"waterfall": [MODE_CONTINUOUS],
	"flags": [MODE_CONTINUOUS],
	"spectators": [MODE_CONTINUOUS, MODE_ZONE_EVENT],
}

const CAMERA_LANDMARK_FRAMING := "landmark_framing"
const CAMERA_EXPOSURE_SHIFT := "exposure_shift"
const CAMERA_CREST_LIFT := "crest_lift"
const CAMERA_HINT_KIND_KEYS := {
	CAMERA_LANDMARK_FRAMING: ["target_id"],
	CAMERA_EXPOSURE_SHIFT: ["exposure_ev"],
	CAMERA_CREST_LIFT: ["lift_m"],
}

## Generators whose options a recipe may override per station range. The keys
## mirror `CourseSceneBaker` option keys. Road strip, progress, shoulder and
## sign options are excluded: the first three are road or race layout, and
## signs are owned by `sign_policy`.
const OVERRIDE_GENERATOR_OPTION_KEYS := {
	"terrain": CourseTerrainGenerator.OPTION_KEYS,
	"tunnel": CourseTunnelGenerator.OPTION_KEYS,
	"barrier": CourseBarrierGenerator.OPTION_KEYS,
	"bridge": CourseBridgeGenerator.OPTION_KEYS,
	"tree": CourseTreeGenerator.OPTION_KEYS,
	"cliff": CourseCliffGenerator.OPTION_KEYS,
}
## Section-selection lists and tree clearings: the override range already
## selects the stations. The bridge ground is derived by CourseSceneBaker.
const OVERRIDE_SELECTION_KEYS: Array = [
	CourseTunnelGenerator.OPTION_TUNNEL_SECTION_IDS,
	CourseBridgeGenerator.OPTION_BRIDGE_SECTION_IDS,
	CourseCliffGenerator.OPTION_CLIFF_SECTION_IDS,
	CourseTreeGenerator.OPTION_TREE_CLEARINGS,
	CourseTerrainGenerator.OPTION_BRIDGE_GROUND,
]

## GAME_DESIGN course acceptance: three major scenic set pieces per course.
const MAJOR_SET_PIECE_COUNT := 3
const PALETTE_KEYWORD_COUNT := 3
const COURSE_ID_PREFIX := "course."

## Section tags that make a decision point (braking warning plus chevrons)
## mandatory for the section.
const DECISION_REQUIRED_TAGS: Array = ["tight_corner", "hairpin"]
## Section tag the declared start-grid section must carry.
const GRID_SECTION_TAG := "start_grid"

## Plan margin beyond the road edge that no static landmark may enter: the 2 m
## derived shoulder ribbon plus the 1 m barrier edge offset (CourseSceneBaker
## and CourseBarrierGenerator defaults).
const CORRIDOR_MARGIN_M := 3.0
## Underside clearance above the road surface for anything spanning it: the
## tallest 1.8 m car envelope plus crest and landing allowance.
const MIN_OVERHEAD_CLEARANCE_M := 6.0
## The corridor must be sampled at least this densely; course validators use 2 m.
const MAX_CORRIDOR_SAMPLE_SPACING_M := 4.0
const DEFAULT_CORRIDOR_SAMPLE_SPACING_M := 2.0
## Corridor boxes overlap their neighbours by 10% of the spacing.
const CORRIDOR_SAMPLE_OVERLAP := 1.1
const STATION_TOLERANCE_M := 1.0e-6

## GAME_DESIGN: coalesce zone entries within two seconds and queue at most one
## replay. The cooldown can never be shorter than the coalescing window.
const SPECTACLE_COALESCE_WINDOW_S := 2.0
const SPECTACLE_MAX_QUEUED_REPLAYS := 1
const MIN_TRIGGER_ZONE_LENGTH_M := 20.0

const MIN_BRAKING_WARNING_M := 40.0
const MAX_BRAKING_WARNING_M := 400.0
const MIN_CHEVRON_SPACING_M := 4.0
const MAX_CHEVRON_SPACING_M := 30.0
const MAX_CHEVRON_COUNT := 12
## A decision direction that disagrees with the section's net heading change
## by at least this much is a contradiction; a smaller change is reported as
## weak geometry. Positive heading change is a left turn.
const DIRECTION_CONTRADICTION_MIN_DEG := 10.0

## TECHNICAL_DESIGN gate rule: checkpoint gates at most 100 m apart.
const MAX_GATE_SPACING_M := 100.0
const MIN_GATE_GAP_M := 10.0
## GAME_DESIGN: broad starts need room for eight cars.
const MIN_GRID_SLOTS := 8

const MAX_RECORDS := 64
const MAX_ID_LENGTH := 96
const MAX_TEXT_LENGTH := 160
const MAX_NOTES_LENGTH := 600
const MAX_FRACTION_DIGITS := 6
const MAX_SIGNIFICANT_DIGITS := 15
const MICRO_UNITS := 1000000

const TRIGGER_POLICY := (
	"zone_event and tracking spectacles start from valid route progress inside "
	+ "trigger_zone; any valid human entry may request one start per lap; entries "
	+ "within 2 s coalesce; at most one replay is queued after completion and "
	+ "cooldown; a tracking subject follows the leading human in its zone; "
	+ "continuous subjects run on the race clock; the simulation owns the state "
	+ "and every camera renders the same event"
)

## Checks this slice deliberately does not perform.
const UNCHECKED: Array = [
	"landmark sightlines to the next important turn are not checked",
	"spectacle motion paths are not defined; only staging side, lateral offset and overhead clearance are checked",
	"palette_id is format-checked only; resolving it against the course palettes belongs to the CourseLook owner",
	"generator override values are type-checked only; each generator range-checks its options when an integrator applies the override",
	"corridor boxes are sampled; small wedge gaps between neighbouring boxes on the outside of tight bends are not covered",
	"landmark footprints are plan rectangles; terrain, water level and landmark meshes are not modelled",
]

enum Refusal {
	NONE = 0,
	INVALID_JSON_TEXT,
	NOT_AN_OBJECT,
	UNKNOWN_KEY,
	MISSING_KEY,
	WRONG_SCHEMA,
	BAD_VALUE,
	DUPLICATE_ID,
	BAD_STATION_REF,
	OUT_OF_RANGE_STATION,
	BAD_STATION_RANGE,
	UNKNOWN_RECORD_REFERENCE,
	SET_PIECE_INVALID,
	BAD_INPUT,
	COURSE_MISMATCH,
	STALE_REFERENCE,
	LANDMARK_IN_CORRIDOR,
	SPECTACLE_IN_CORRIDOR,
	CONFLICTING_OVERRIDE,
	OVERLAPPING_ZONE,
	SIGN_POLICY_INVALID,
	RACE_LAYOUT_INVALID,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.INVALID_JSON_TEXT: "invalid_json_text",
	Refusal.NOT_AN_OBJECT: "not_an_object",
	Refusal.UNKNOWN_KEY: "unknown_key",
	Refusal.MISSING_KEY: "missing_key",
	Refusal.WRONG_SCHEMA: "wrong_schema",
	Refusal.BAD_VALUE: "bad_value",
	Refusal.DUPLICATE_ID: "duplicate_id",
	Refusal.BAD_STATION_REF: "bad_station_ref",
	Refusal.OUT_OF_RANGE_STATION: "out_of_range_station",
	Refusal.BAD_STATION_RANGE: "bad_station_range",
	Refusal.UNKNOWN_RECORD_REFERENCE: "unknown_record_reference",
	Refusal.SET_PIECE_INVALID: "set_piece_invalid",
	Refusal.BAD_INPUT: "bad_input",
	Refusal.COURSE_MISMATCH: "course_mismatch",
	Refusal.STALE_REFERENCE: "stale_reference",
	Refusal.LANDMARK_IN_CORRIDOR: "landmark_in_corridor",
	Refusal.SPECTACLE_IN_CORRIDOR: "spectacle_in_corridor",
	Refusal.CONFLICTING_OVERRIDE: "conflicting_override",
	Refusal.OVERLAPPING_ZONE: "overlapping_zone",
	Refusal.SIGN_POLICY_INVALID: "sign_policy_invalid",
	Refusal.RACE_LAYOUT_INVALID: "race_layout_invalid",
}

const WARNING_ROAD_REVISION_CHANGED := "road_revision_changed"
const WARNING_DECISION_GEOMETRY_WEAK := "decision_geometry_weak"


# --- Immutable results -----------------------------------------------------------


## A structurally validated recipe. Accessors hand out deep copies.
class Recipe extends RefCounted:
	var _document: Dictionary = {}
	var _canonical_text := ""
	var _canonical_sha256 := ""

	var course_id: String: get = _get_course_id
	var recipe_revision: String: get = _get_recipe_revision
	var status: String: get = _get_status
	var authored_against_road_revision: String: get = _get_authored_against_road_revision
	var canonical_sha256: String: get = _get_canonical_sha256

	static func make(p_document: Dictionary, p_text: String, p_sha256: String) -> Recipe:
		var recipe := Recipe.new()
		recipe._document = p_document.duplicate(true)
		recipe._document.make_read_only()
		recipe._canonical_text = p_text
		recipe._canonical_sha256 = p_sha256
		return recipe

	func _get_course_id() -> String:
		return str(_document["course_id"])

	func _get_recipe_revision() -> String:
		return str(_document["recipe_revision"])

	func _get_status() -> String:
		return str(_document["status"])

	func _get_authored_against_road_revision() -> String:
		return str((_document["authored_against"] as Dictionary)["road_revision"])

	func _get_canonical_sha256() -> String:
		return _canonical_sha256

	func canonical_text() -> String:
		return _canonical_text

	func to_dictionary() -> Dictionary:
		return _document.duplicate(true)

	## Design texts of the three major set pieces, in authored order.
	func set_piece_design_texts() -> Array[String]:
		var texts: Array[String] = []
		for set_piece in _document["set_pieces"]:
			texts.append(str((set_piece as Dictionary)["design_text"]))
		return texts


## A recipe bound to one road revision and its sampled corridor.
class Resolution extends RefCounted:
	var _data: Dictionary = {}
	var _canonical_sha256 := ""

	var course_id: String: get = _get_course_id
	var canonical_sha256: String: get = _get_canonical_sha256

	static func make(p_data: Dictionary, p_sha256: String) -> Resolution:
		var resolution := Resolution.new()
		resolution._data = p_data.duplicate(true)
		resolution._data.make_read_only()
		resolution._canonical_sha256 = p_sha256
		return resolution

	func _get_course_id() -> String:
		return str(_data["course_id"])

	func _get_canonical_sha256() -> String:
		return _canonical_sha256

	func to_dictionary() -> Dictionary:
		return _data.duplicate(true)

	func warnings() -> Array:
		return (_data["warnings"] as Array).duplicate(true)

	## Options for `CourseProgress.build_progress`: authored gate stations and
	## the start-grid parameters.
	func progress_options() -> Dictionary:
		return ((_data["race_layout"] as Dictionary)["progress_options"] as Dictionary).duplicate(true)

	## Ordered braking-warning and chevron placements for the sign generator.
	func sign_placements() -> Array:
		var placements: Array = []
		for sign in _data["signs"]:
			var record: Dictionary = sign
			placements.append({
				"kind": "braking_warning",
				"decision_id": record["decision_id"],
				"station_s": record["warning_s"],
				"side": record["outside_side"],
			})
			for chevron_station in record["chevron_stations_s"]:
				placements.append({
					"kind": "chevron",
					"decision_id": record["decision_id"],
					"station_s": chevron_station,
					"side": record["outside_side"],
				})
		return placements


# --- Structural reader ------------------------------------------------------------


## Fail-fast structural reader. The first failure wins; later calls are no-ops
## that return neutral values, so callers check `failed()` once per record.
class _Reader extends RefCounted:
	var code: int = Refusal.NONE
	var error := ""
	var diagnostic: Dictionary = {}
	var _ids: Dictionary = {}
	var _id_pattern := RegEx.create_from_string("^[a-z0-9]+(?:[._-][a-z0-9]+)*$")
	var _version_pattern := RegEx.create_from_string("^[0-9]+(?:\\.[0-9]+){2,}$")
	var _color_pattern := RegEx.create_from_string("^#[0-9a-f]{6}$")
	var _keyword_pattern := RegEx.create_from_string("^[a-z]+(?: [a-z]+)*$")
	var _token_pattern := RegEx.create_from_string("^[a-z0-9_]+$")

	func failed() -> bool:
		return code != Refusal.NONE

	func fail(p_code: int, p_path: String, p_message: String, p_extra: Dictionary = {}) -> void:
		if failed():
			return
		code = p_code
		error = "%s: %s" % [p_path, p_message]
		diagnostic = p_extra.duplicate(true)
		diagnostic["path"] = p_path

	func object(p_value: Variant, p_path: String, p_required: Array, p_optional: Array = []) -> Dictionary:
		if failed():
			return {}
		if typeof(p_value) != TYPE_DICTIONARY:
			fail(Refusal.BAD_VALUE, p_path, "must be a JSON object")
			return {}
		var record: Dictionary = p_value
		for key in record:
			if typeof(key) != TYPE_STRING or (not p_required.has(key) and not p_optional.has(key)):
				fail(
					Refusal.UNKNOWN_KEY, p_path,
					"unknown key '%s'; allowed keys are %s" % [str(key), str(p_required + p_optional)],
					{"key": str(key)}
				)
				return {}
		for key in p_required:
			if not record.has(key):
				fail(Refusal.MISSING_KEY, p_path, "missing required key '%s'" % str(key), {"key": str(key)})
				return {}
		return record

	func array(p_value: Variant, p_path: String, p_min: int, p_max: int, p_size_code: int = Refusal.BAD_VALUE) -> Array:
		if failed():
			return []
		if typeof(p_value) != TYPE_ARRAY:
			fail(Refusal.BAD_VALUE, p_path, "must be a JSON array")
			return []
		var items: Array = p_value
		if items.size() < p_min or items.size() > p_max:
			var expected := ("exactly %d" % p_min) if p_min == p_max else ("%d to %d" % [p_min, p_max])
			fail(
				p_size_code, p_path,
				"must have %s entries, got %d" % [expected, items.size()],
				{"count": items.size()}
			)
			return []
		return items

	func number(
		p_value: Variant, p_path: String, p_min: float, p_max: float,
		p_min_exclusive: bool = false, p_max_exclusive: bool = false,
		p_range_code: int = Refusal.BAD_VALUE
	) -> float:
		if failed():
			return 0.0
		var kind := typeof(p_value)
		if kind != TYPE_FLOAT and kind != TYPE_INT:
			fail(Refusal.BAD_VALUE, p_path, "must be a JSON number, got %s" % type_string(kind))
			return 0.0
		var value := float(p_value)
		if not is_finite(value):
			fail(Refusal.BAD_VALUE, p_path, "must be finite")
			return 0.0
		var below := value < p_min or (p_min_exclusive and value == p_min)
		var above := value > p_max or (p_max_exclusive and value == p_max)
		if below or above:
			fail(
				p_range_code, p_path,
				"must be in %s%s, %s%s, got %s" % [
					"(" if p_min_exclusive else "[", str(p_min), str(p_max),
					")" if p_max_exclusive else "]", str(value),
				],
				{"value": value}
			)
			return 0.0
		return value

	func integer(p_value: Variant, p_path: String, p_min: int, p_max: int, p_range_code: int = Refusal.BAD_VALUE) -> int:
		var value := number(p_value, p_path, float(p_min), float(p_max), false, false, p_range_code)
		if failed():
			return 0
		if value != floorf(value):
			fail(Refusal.BAD_VALUE, p_path, "must be an integer, got %s" % str(value))
			return 0
		return int(value)

	func identifier(p_value: Variant, p_path: String) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_STRING:
			fail(Refusal.BAD_VALUE, p_path, "must be a stable ID string")
			return ""
		var value: String = p_value
		if value.length() > MAX_ID_LENGTH or _id_pattern.search(value) == null:
			fail(
				Refusal.BAD_VALUE, p_path,
				"'%s' is not a stable ID (lowercase letters and digits joined by '.', '_' or '-')" % value
			)
			return ""
		return value

	func register(p_id: String, p_path: String) -> void:
		if failed():
			return
		if _ids.has(p_id):
			fail(
				Refusal.DUPLICATE_ID, p_path,
				"record ID '%s' is already used at %s; record IDs are unique across the recipe"
					% [p_id, str(_ids[p_id])],
				{"id": p_id, "first_path": str(_ids[p_id])}
			)
			return
		_ids[p_id] = p_path

	## Reads the key that selects a record variant before its key set is known.
	func discriminator(p_value: Variant, p_path: String, p_key: String, p_allowed: Array) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_DICTIONARY:
			fail(Refusal.BAD_VALUE, p_path, "must be a JSON object")
			return ""
		if not (p_value as Dictionary).has(p_key):
			fail(Refusal.MISSING_KEY, p_path, "missing required key '%s'" % p_key, {"key": p_key})
			return ""
		return choice((p_value as Dictionary)[p_key], p_path + "." + p_key, p_allowed)

	func choice(p_value: Variant, p_path: String, p_allowed: Array) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_STRING or not p_allowed.has(p_value):
			fail(Refusal.BAD_VALUE, p_path, "must be one of %s, got %s" % [str(p_allowed), str(p_value)])
			return ""
		return str(p_value)

	func literal(p_value: Variant, p_path: String, p_expected: String, p_code: int) -> void:
		if failed():
			return
		if typeof(p_value) != TYPE_STRING or str(p_value) != p_expected:
			fail(p_code, p_path, "must be '%s', got %s" % [p_expected, str(p_value)])

	func version(p_value: Variant, p_path: String) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_STRING or _version_pattern.search(str(p_value)) == null:
			fail(Refusal.BAD_VALUE, p_path, "must be a dotted numeric version such as 0.1.0")
			return ""
		return str(p_value)

	func color(p_value: Variant, p_path: String) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_STRING or _color_pattern.search(str(p_value)) == null:
			fail(Refusal.BAD_VALUE, p_path, "must be a lowercase #rrggbb colour")
			return ""
		return str(p_value)

	func keyword(p_value: Variant, p_path: String) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_STRING or str(p_value).length() > 40 \
				or _keyword_pattern.search(str(p_value)) == null:
			fail(Refusal.BAD_VALUE, p_path, "must be lowercase words separated by single spaces")
			return ""
		return str(p_value)

	func token(p_value: Variant, p_path: String) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_STRING or str(p_value).length() > 40 \
				or _token_pattern.search(str(p_value)) == null:
			fail(Refusal.BAD_VALUE, p_path, "must be a lowercase option token")
			return ""
		return str(p_value)

	func text(p_value: Variant, p_path: String, p_max_length: int) -> String:
		if failed():
			return ""
		if typeof(p_value) != TYPE_STRING:
			fail(Refusal.BAD_VALUE, p_path, "must be a string")
			return ""
		var value: String = p_value
		if value.is_empty() or value.length() > p_max_length or value.strip_edges() != value:
			fail(
				Refusal.BAD_VALUE, p_path,
				"must be 1 to %d characters without surrounding whitespace" % p_max_length
			)
			return ""
		for index in range(value.length()):
			var character := value.unicode_at(index)
			if character < 0x20 or character > 0x7e:
				fail(Refusal.BAD_VALUE, p_path, "must contain printable ASCII only")
				return ""
		return value

	## Station reference shape. Out-of-range fractions and negative stations or
	## offsets are refused here; bounds that need the road are checked later.
	func station_ref(p_value: Variant, p_path: String) -> void:
		if failed():
			return
		if typeof(p_value) != TYPE_DICTIONARY:
			fail(Refusal.BAD_STATION_REF, p_path, "a station reference must be a JSON object")
			return
		var ref: Dictionary = p_value
		if ref.has(REF_STATION_M):
			object(ref, p_path, [REF_STATION_M])
			number(ref.get(REF_STATION_M), p_path + "." + REF_STATION_M, 0.0, 1.0e6,
				false, false, Refusal.OUT_OF_RANGE_STATION)
			return
		if ref.has(REF_FRACTION):
			object(ref, p_path, [REF_SECTION_ID, REF_FRACTION])
			identifier(ref.get(REF_SECTION_ID), p_path + "." + REF_SECTION_ID)
			number(ref.get(REF_FRACTION), p_path + "." + REF_FRACTION, 0.0, 1.0,
				false, false, Refusal.OUT_OF_RANGE_STATION)
			return
		if ref.has(REF_OFFSET_M):
			object(ref, p_path, [REF_SECTION_ID, REF_OFFSET_M])
			identifier(ref.get(REF_SECTION_ID), p_path + "." + REF_SECTION_ID)
			number(ref.get(REF_OFFSET_M), p_path + "." + REF_OFFSET_M, 0.0, 1.0e6,
				false, false, Refusal.OUT_OF_RANGE_STATION)
			return
		fail(
			Refusal.BAD_STATION_REF, p_path,
			"a station reference needs station_m, or section_id with fraction or offset_m"
		)

	func station_range(p_value: Variant, p_path: String) -> void:
		var record := object(p_value, p_path, RANGE_KEYS)
		if failed():
			return
		station_ref(record["from"], p_path + ".from")
		station_ref(record["to"], p_path + ".to")


# --- Public entry points ------------------------------------------------------------


## Strict JSON text entry point: a duplicate key, nonfinite constant, exponent
## spelling, more than six fractional digits or more than fifteen digits is
## refused before the document is validated.
static func parse_json(p_text: Variant) -> Dictionary:
	if typeof(p_text) != TYPE_STRING:
		return _refuse(Refusal.INVALID_JSON_TEXT, "recipe text must be a string", {}, "recipe")
	var text: String = p_text
	var parser := CourseCatalog.StrictJson.new(text)
	var parsed: Variant = parser.parse()
	if not parser.failure.is_empty():
		return _refuse(
			Refusal.INVALID_JSON_TEXT, "recipe is not strict JSON: %s" % parser.failure, {}, "recipe"
		)
	var spelling := _number_spelling_error(text)
	if not spelling.is_empty():
		return _refuse(Refusal.INVALID_JSON_TEXT, spelling, {}, "recipe")
	return parse_document(parsed)


## Structural validation of an already decoded recipe. On success returns
## {ok:true, code:0, code_name:"none", error:"", diagnostic:{}, recipe:Recipe}.
static func parse_document(p_source: Variant) -> Dictionary:
	if typeof(p_source) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.NOT_AN_OBJECT,
			"a scenery recipe must be a JSON object, got %s" % type_string(typeof(p_source)),
			{}, "recipe"
		)
	var reader := _Reader.new()
	var root := reader.object(p_source, "$", DOCUMENT_KEYS, DOCUMENT_OPTIONAL_KEYS)
	reader.literal(root.get(KEY_SCHEMA), KEY_SCHEMA, SCHEMA, Refusal.WRONG_SCHEMA)
	var course_id := reader.identifier(root.get(KEY_COURSE_ID), KEY_COURSE_ID)
	if not reader.failed() and (not course_id.begins_with(COURSE_ID_PREFIX) or course_id.count(".") != 1):
		reader.fail(Refusal.BAD_VALUE, KEY_COURSE_ID, "must be 'course.<slug>'")
	reader.version(root.get(KEY_RECIPE_REVISION), KEY_RECIPE_REVISION)
	reader.choice(root.get(KEY_STATUS), KEY_STATUS, STATUS_VALUES)
	var authored := reader.object(root.get(KEY_AUTHORED_AGAINST), KEY_AUTHORED_AGAINST, AUTHORED_AGAINST_KEYS)
	reader.version(authored.get("road_revision"), KEY_AUTHORED_AGAINST + ".road_revision")
	if root.has(KEY_NOTES):
		reader.text(root.get(KEY_NOTES), KEY_NOTES, MAX_NOTES_LENGTH)
	_parse_environment(reader, root.get(KEY_ENVIRONMENT))
	_parse_overrides(reader, root.get(KEY_GENERATOR_OVERRIDES))
	_parse_sign_policy(reader, root.get(KEY_SIGN_POLICY))
	var landmark_ids := _parse_landmarks(reader, root.get(KEY_LANDMARKS))
	var spectacle_ids := _parse_spectacles(reader, root.get(KEY_SPECTACLES))
	_parse_set_pieces(reader, root.get(KEY_SET_PIECES), landmark_ids, spectacle_ids)
	_parse_audio_zones(reader, root.get(KEY_AUDIO_ZONES))
	_parse_camera_hints(reader, root.get(KEY_CAMERA_HINTS), landmark_ids, spectacle_ids)
	_parse_race_layout(reader, root.get(KEY_RACE_LAYOUT))
	if reader.failed():
		return _refuse(reader.code, reader.error, reader.diagnostic, "recipe")
	var document: Dictionary = (p_source as Dictionary).duplicate(true)
	var text := canonical_json(document)
	var recipe := Recipe.make(document, text, _sha256(text))
	return {"ok": true, "code": Refusal.NONE, "code_name": "none", "error": "", "diagnostic": {}, "recipe": recipe}


## Binds a recipe to a validated road source and the table sampled from it.
## On success returns {ok:true, ..., resolution:Resolution}; every refusal
## carries a stable code, a readable error, a diagnostic and resolution:null.
static func resolve(p_recipe: Variant, p_road: Variant, p_table: Variant) -> Dictionary:
	if typeof(p_recipe) != TYPE_OBJECT or not (p_recipe is Recipe):
		return _refuse(Refusal.BAD_INPUT, "recipe must be a CourseScenerySource.Recipe", {}, "resolution")
	if typeof(p_road) != TYPE_OBJECT or not (p_road is RoadSourceDocument):
		return _refuse(Refusal.BAD_INPUT, "road must be a validated RoadSourceDocument", {}, "resolution")
	if typeof(p_table) != TYPE_OBJECT or not (p_table is RoadArcSampler.Table):
		return _refuse(Refusal.BAD_INPUT, "table must be a RoadArcSampler.Table", {}, "resolution")
	var recipe: Recipe = p_recipe
	var road: RoadSourceDocument = p_road
	var table: RoadArcSampler.Table = p_table
	if table.course_id != road.course_id or table.revision != road.revision \
			or table.closed != road.closed or table.span_count != road.span_count:
		return _refuse(
			Refusal.BAD_INPUT, "the table was not sampled from this road source",
			{"table_course_id": table.course_id, "table_revision": table.revision}, "resolution"
		)
	if table.sample_spacing_m > MAX_CORRIDOR_SAMPLE_SPACING_M:
		return _refuse(
			Refusal.BAD_INPUT,
			"the corridor must be sampled at %s m or finer, got %s m"
				% [str(MAX_CORRIDOR_SAMPLE_SPACING_M), str(table.sample_spacing_m)],
			{"sample_spacing_m": table.sample_spacing_m}, "resolution"
		)
	if recipe.course_id != road.course_id:
		return _refuse(
			Refusal.COURSE_MISMATCH,
			"recipe course_id '%s' does not match road course_id '%s'" % [recipe.course_id, road.course_id],
			{"recipe_course_id": recipe.course_id, "road_course_id": road.course_id}, "resolution"
		)
	var course_result := _Course.build(road, table)
	if not bool(course_result["ok"]):
		return _refuse(Refusal.BAD_INPUT, str(course_result["error"]), {}, "resolution")
	var course: _Course = course_result["course"]
	var document := recipe.to_dictionary()

	var refs := _collect_refs(document)
	var stale: Array = []
	for entry in refs:
		var ref: Dictionary = entry[1]
		if ref.has(REF_SECTION_ID) and not course.sections.has(str(ref[REF_SECTION_ID])):
			stale.append({"path": entry[0], "section_id": str(ref[REF_SECTION_ID])})
	var grid_section_id := str((document[KEY_RACE_LAYOUT]["grid"] as Dictionary)["section_id"])
	if not course.sections.has(grid_section_id):
		stale.append({"path": "race_layout.grid.section_id", "section_id": grid_section_id})
	if not stale.is_empty():
		return _refuse(
			Refusal.STALE_REFERENCE,
			"%d reference(s) name sections that road revision %s does not have; re-key them to current sections"
				% [stale.size(), road.revision],
			{
				"stale_references": stale,
				"road_revision": road.revision,
				"authored_against_road_revision": recipe.authored_against_road_revision,
			},
			"resolution"
		)

	var stations := {}
	var unkeyed: Array = []
	for entry in refs:
		var resolved := _resolve_ref(course, str(entry[0]), entry[1])
		if not bool(resolved["ok"]):
			return resolved
		stations[entry[0]] = float(resolved["station"])
		if not bool(resolved["keyed"]):
			unkeyed.append(entry[0])

	var warnings: Array = []
	if recipe.authored_against_road_revision != road.revision:
		warnings.append({
			"code": WARNING_ROAD_REVISION_CHANGED,
			"path": KEY_AUTHORED_AGAINST + ".road_revision",
			"message": "recipe was authored against road revision %s; current road revision is %s; keyed references were re-resolved"
				% [recipe.authored_against_road_revision, road.revision],
		})

	var out := {
		"schema": RESOLUTION_SCHEMA,
		"course_id": road.course_id,
		"recipe_revision": recipe.recipe_revision,
		"recipe_sha256": recipe.canonical_sha256,
		"road_revision": road.revision,
		"authored_against_road_revision": recipe.authored_against_road_revision,
		"closed": road.closed,
		"total_length_m": course.total_length_m,
		"sample_spacing_m": course.spacing_m,
		"corridor_margin_m": CORRIDOR_MARGIN_M,
		"min_overhead_clearance_m": MIN_OVERHEAD_CLEARANCE_M,
		"unkeyed_station_refs": unkeyed,
		"trigger_policy": TRIGGER_POLICY,
		"unchecked": UNCHECKED.duplicate(),
	}
	var refusal := _resolve_landmarks(course, document, stations, out)
	if refusal.is_empty():
		refusal = _resolve_spectacles(course, document, stations, out)
	if refusal.is_empty():
		refusal = _resolve_set_pieces(document, out)
	if refusal.is_empty():
		refusal = _resolve_overrides(document, stations, out)
	if refusal.is_empty():
		refusal = _resolve_signs(course, document, stations, out, warnings)
	if refusal.is_empty():
		refusal = _resolve_zones(document, stations, out)
	if refusal.is_empty():
		refusal = _resolve_race_layout(course, document, stations, out)
	if not refusal.is_empty():
		return refusal
	out["warnings"] = warnings
	var resolution := Resolution.make(out, _sha256(canonical_json(out)))
	return {
		"ok": true, "code": Refusal.NONE, "code_name": "none", "error": "",
		"diagnostic": {"warning_count": warnings.size()}, "resolution": resolution,
	}


## Convenience pipeline over already loaded texts: strict recipe and road
## parsing, arc-length sampling at `p_spacing_m`, then `resolve`.
static func load_course(
	p_recipe_text: Variant, p_road_text: Variant,
	p_spacing_m: float = DEFAULT_CORRIDOR_SAMPLE_SPACING_M
) -> Dictionary:
	var parsed := parse_json(p_recipe_text)
	if not bool(parsed["ok"]):
		parsed["resolution"] = null
		return parsed
	var road_result := RoadSourceDocument.parse_json(p_road_text)
	if not bool(road_result["ok"]):
		return _refuse(
			Refusal.BAD_INPUT, "road source refused: %s" % str(road_result["error"]), {}, "resolution"
		)
	var sampled := RoadArcSampler.build_uniform_table(road_result["document"], p_spacing_m)
	if not bool(sampled["ok"]):
		return _refuse(
			Refusal.BAD_INPUT, "road sampling refused: %s" % str(sampled["error"]), {}, "resolution"
		)
	var resolved := resolve(parsed["recipe"], road_result["document"], sampled["table"])
	resolved["recipe"] = parsed["recipe"]
	return resolved


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


## Canonical JSON text used for both hashes. See the class comment.
static func canonical_json(p_value: Variant) -> String:
	match typeof(p_value):
		TYPE_DICTIONARY:
			var record: Dictionary = p_value
			var keys: Array = record.keys()
			keys.sort()
			var parts := PackedStringArray()
			for key in keys:
				parts.append(_canonical_string(str(key)) + ":" + canonical_json(record[key]))
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			var parts := PackedStringArray()
			for item in p_value:
				parts.append(canonical_json(item))
			return "[" + ",".join(parts) + "]"
		TYPE_STRING, TYPE_STRING_NAME:
			return _canonical_string(str(p_value))
		TYPE_BOOL:
			return "true" if bool(p_value) else "false"
		TYPE_INT, TYPE_FLOAT:
			return _canonical_number(float(p_value))
	assert(false, "canonical_json received an unsupported %s" % type_string(typeof(p_value)))
	return "null"


# --- Structural sections ------------------------------------------------------------


static func _parse_environment(p_reader: _Reader, p_value: Variant) -> void:
	var path := KEY_ENVIRONMENT
	var environment := p_reader.object(p_value, path, ENVIRONMENT_KEYS)
	# The CourseLook palette files name a palette by a bare stable ID.
	p_reader.identifier(environment.get("palette_id"), path + ".palette_id")
	var keywords := p_reader.array(
		environment.get("palette_keywords"), path + ".palette_keywords",
		PALETTE_KEYWORD_COUNT, PALETTE_KEYWORD_COUNT
	)
	var seen := {}
	for index in range(keywords.size()):
		var keyword := p_reader.keyword(keywords[index], "%s.palette_keywords[%d]" % [path, index])
		if not p_reader.failed() and seen.has(keyword):
			p_reader.fail(Refusal.BAD_VALUE, "%s.palette_keywords[%d]" % [path, index], "repeats '%s'" % keyword)
		seen[keyword] = true
	p_reader.choice(environment.get("time_of_day"), path + ".time_of_day", TIME_OF_DAY_VALUES)
	p_reader.choice(environment.get("weather"), path + ".weather", WEATHER_VALUES)
	var sky := p_reader.object(environment.get("sky"), path + ".sky", SKY_KEYS)
	p_reader.color(sky.get("zenith_color"), path + ".sky.zenith_color")
	p_reader.color(sky.get("horizon_color"), path + ".sky.horizon_color")
	var fog := p_reader.object(environment.get("fog"), path + ".fog", FOG_KEYS)
	p_reader.color(fog.get("color"), path + ".fog.color")
	var fog_start := p_reader.number(fog.get("start_m"), path + ".fog.start_m", 0.0, 20000.0, false, true)
	p_reader.number(fog.get("end_m"), path + ".fog.end_m", fog_start, 20000.0, true)
	var sun := p_reader.object(environment.get("sun"), path + ".sun", SUN_KEYS)
	p_reader.number(sun.get("elevation_deg"), path + ".sun.elevation_deg", 0.0, 90.0, true)
	p_reader.number(sun.get("azimuth_deg"), path + ".sun.azimuth_deg", 0.0, 360.0, false, true)
	p_reader.color(sun.get("color"), path + ".sun.color")
	p_reader.number(sun.get("energy"), path + ".sun.energy", 0.0, 8.0, true)


static func _parse_overrides(p_reader: _Reader, p_value: Variant) -> void:
	var items := p_reader.array(p_value, KEY_GENERATOR_OVERRIDES, 0, MAX_RECORDS)
	for index in range(items.size()):
		var path := "%s[%d]" % [KEY_GENERATOR_OVERRIDES, index]
		var record := p_reader.object(items[index], path, OVERRIDE_KEYS)
		p_reader.register(p_reader.identifier(record.get("override_id"), path + ".override_id"), path)
		var generator := p_reader.choice(
			record.get("generator"), path + ".generator", OVERRIDE_GENERATOR_OPTION_KEYS.keys()
		)
		p_reader.station_range(record.get("range"), path + ".range")
		if p_reader.failed():
			return
		var allowed: Array = []
		for key in OVERRIDE_GENERATOR_OPTION_KEYS[generator]:
			if not OVERRIDE_SELECTION_KEYS.has(key):
				allowed.append(key)
		var options := p_reader.object(record.get("options"), path + ".options", [], allowed)
		if not p_reader.failed() and options.is_empty():
			p_reader.fail(Refusal.BAD_VALUE, path + ".options", "must override at least one option")
		for key in options:
			var option_path := "%s.options.%s" % [path, str(key)]
			var value: Variant = options[key]
			match typeof(value):
				TYPE_INT, TYPE_FLOAT:
					p_reader.number(value, option_path, -1.0e6, 1.0e6)
				TYPE_BOOL:
					pass
				TYPE_STRING:
					p_reader.token(value, option_path)
				_:
					p_reader.fail(
						Refusal.BAD_VALUE, option_path,
						"override values must be numbers, booleans or option tokens"
					)
		if p_reader.failed():
			return


static func _parse_sign_policy(p_reader: _Reader, p_value: Variant) -> void:
	var path := KEY_SIGN_POLICY
	var policy := p_reader.object(p_value, path, SIGN_POLICY_KEYS)
	p_reader.number(
		policy.get("chevron_spacing_m"), path + ".chevron_spacing_m",
		MIN_CHEVRON_SPACING_M, MAX_CHEVRON_SPACING_M
	)
	var items := p_reader.array(policy.get("decision_points"), path + ".decision_points", 0, MAX_RECORDS)
	for index in range(items.size()):
		var item_path := "%s.decision_points[%d]" % [path, index]
		var record := p_reader.object(items[index], item_path, DECISION_POINT_KEYS)
		p_reader.register(p_reader.identifier(record.get("decision_id"), item_path + ".decision_id"), item_path)
		p_reader.station_ref(record.get("at"), item_path + ".at")
		p_reader.choice(record.get("direction"), item_path + ".direction", DIRECTION_VALUES)
		p_reader.choice(record.get("severity"), item_path + ".severity", SEVERITY_VALUES)
		p_reader.number(
			record.get("braking_warning_m"), item_path + ".braking_warning_m",
			MIN_BRAKING_WARNING_M, MAX_BRAKING_WARNING_M
		)
		p_reader.integer(record.get("chevron_count"), item_path + ".chevron_count", 1, MAX_CHEVRON_COUNT)
		if p_reader.failed():
			return


static func _parse_landmarks(p_reader: _Reader, p_value: Variant) -> Dictionary:
	var ids := {}
	var items := p_reader.array(p_value, KEY_LANDMARKS, 0, MAX_RECORDS)
	for index in range(items.size()):
		var path := "%s[%d]" % [KEY_LANDMARKS, index]
		var side_value: Variant = (items[index] as Dictionary).get("side") if typeof(items[index]) == TYPE_DICTIONARY else null
		var overhead := typeof(side_value) == TYPE_STRING and str(side_value) == SIDE_OVERHEAD
		var record := p_reader.object(
			items[index], path, LANDMARK_KEYS + (LANDMARK_OVERHEAD_KEYS if overhead else [])
		)
		var landmark_id := p_reader.identifier(record.get("landmark_id"), path + ".landmark_id")
		p_reader.register(landmark_id, path)
		p_reader.choice(record.get("kind"), path + ".kind", LANDMARK_KINDS)
		p_reader.station_range(record.get("range"), path + ".range")
		p_reader.choice(record.get("side"), path + ".side", SIDE_VALUES)
		if overhead:
			p_reader.number(record.get("lateral_offset_m"), path + ".lateral_offset_m", -500.0, 500.0)
			p_reader.number(record.get("clearance_m"), path + ".clearance_m", 0.0, 1000.0, true)
		else:
			p_reader.number(record.get("lateral_offset_m"), path + ".lateral_offset_m", 0.0, 5000.0)
		var footprint := p_reader.object(record.get("footprint_m"), path + ".footprint_m", FOOTPRINT_KEYS)
		p_reader.number(footprint.get("along_m"), path + ".footprint_m.along_m", 0.0, 3000.0, true)
		p_reader.number(footprint.get("across_m"), path + ".footprint_m.across_m", 0.0, 3000.0, true)
		p_reader.number(record.get("height_m"), path + ".height_m", 0.0, 2000.0, true)
		var lods := p_reader.array(record.get("lod_distances_m"), path + ".lod_distances_m", 3, 3)
		var previous := 0.0
		for lod_index in range(lods.size()):
			var lod_path := "%s.lod_distances_m[%d]" % [path, lod_index]
			var distance := p_reader.number(lods[lod_index], lod_path, 10.0, 20000.0)
			if not p_reader.failed() and distance <= previous:
				p_reader.fail(Refusal.BAD_VALUE, lod_path, "LOD distances must strictly increase")
			previous = distance
		if p_reader.failed():
			return ids
		ids[landmark_id] = true
	return ids


static func _parse_spectacles(p_reader: _Reader, p_value: Variant) -> Dictionary:
	var ids := {}
	var items := p_reader.array(p_value, KEY_SPECTACLES, 0, MAX_RECORDS)
	for index in range(items.size()):
		var path := "%s[%d]" % [KEY_SPECTACLES, index]
		var mode := p_reader.discriminator(items[index], path, "mode", MODE_VALUES)
		if p_reader.failed():
			return ids
		var record := p_reader.object(items[index], path, SPECTACLE_KEYS + (MODE_KEYS[mode] as Array))
		var spectacle_id := p_reader.identifier(record.get("spectacle_id"), path + ".spectacle_id")
		p_reader.register(spectacle_id, path)
		var kind := p_reader.choice(record.get("kind"), path + ".kind", SPECTACLE_KINDS)
		if not p_reader.failed() and not (SPECTACLE_KIND_MODES[kind] as Array).has(mode):
			p_reader.fail(
				Refusal.BAD_VALUE, path + ".mode",
				"spectacle kind '%s' supports %s, not %s" % [kind, str(SPECTACLE_KIND_MODES[kind]), mode]
			)
		p_reader.station_range(record.get("range"), path + ".range")
		var placement_value: Variant = record.get("placement")
		var placement_side: Variant = (placement_value as Dictionary).get("side") if typeof(placement_value) == TYPE_DICTIONARY else null
		var overhead := typeof(placement_side) == TYPE_STRING and str(placement_side) == SIDE_OVERHEAD
		var placement := p_reader.object(
			placement_value, path + ".placement",
			PLACEMENT_KEYS + (PLACEMENT_OVERHEAD_KEYS if overhead else [])
		)
		p_reader.choice(placement.get("side"), path + ".placement.side", SIDE_VALUES)
		if overhead:
			p_reader.number(placement.get("lateral_offset_m"), path + ".placement.lateral_offset_m", -500.0, 500.0)
			p_reader.number(placement.get("clearance_m"), path + ".placement.clearance_m", 0.0, 1000.0, true)
		else:
			p_reader.number(placement.get("lateral_offset_m"), path + ".placement.lateral_offset_m", 0.0, 5000.0)
		if mode == MODE_CONTINUOUS:
			p_reader.number(record.get("period_s"), path + ".period_s", 0.0, 600.0, true)
		else:
			p_reader.station_range(record.get("trigger_zone"), path + ".trigger_zone")
			p_reader.number(record.get("cooldown_s"), path + ".cooldown_s", SPECTACLE_COALESCE_WINDOW_S, 600.0)
		if mode == MODE_ZONE_EVENT:
			p_reader.number(record.get("duration_s"), path + ".duration_s", 0.0, 120.0, true)
		if p_reader.failed():
			return ids
		ids[spectacle_id] = true
	return ids


static func _parse_set_pieces(
	p_reader: _Reader, p_value: Variant, p_landmark_ids: Dictionary, p_spectacle_ids: Dictionary
) -> void:
	var items := p_reader.array(
		p_value, KEY_SET_PIECES, MAJOR_SET_PIECE_COUNT, MAJOR_SET_PIECE_COUNT, Refusal.SET_PIECE_INVALID
	)
	var owners := {}
	var texts := {}
	for index in range(items.size()):
		var path := "%s[%d]" % [KEY_SET_PIECES, index]
		var record := p_reader.object(items[index], path, SET_PIECE_KEYS)
		p_reader.register(p_reader.identifier(record.get("set_piece_id"), path + ".set_piece_id"), path)
		var design_text := p_reader.text(record.get("design_text"), path + ".design_text", MAX_TEXT_LENGTH)
		if not p_reader.failed() and texts.has(design_text.to_lower()):
			p_reader.fail(Refusal.SET_PIECE_INVALID, path + ".design_text", "repeats another set piece")
		texts[design_text.to_lower()] = true
		var member_count := 0
		for member_key in ["landmark_ids", "spectacle_ids"]:
			var known: Dictionary = p_landmark_ids if member_key == "landmark_ids" else p_spectacle_ids
			var members := p_reader.array(record.get(member_key), "%s.%s" % [path, member_key], 0, MAX_RECORDS)
			for member_index in range(members.size()):
				var member_path := "%s.%s[%d]" % [path, member_key, member_index]
				var member_id := p_reader.identifier(members[member_index], member_path)
				if p_reader.failed():
					return
				if not known.has(member_id):
					p_reader.fail(
						Refusal.UNKNOWN_RECORD_REFERENCE, member_path,
						"'%s' is not a %s in this recipe" % [member_id, member_key.trim_suffix("_ids")],
						{"id": member_id}
					)
					return
				if owners.has(member_id):
					p_reader.fail(
						Refusal.SET_PIECE_INVALID, member_path,
						"'%s' already belongs to %s" % [member_id, str(owners[member_id])], {"id": member_id}
					)
					return
				owners[member_id] = path
				member_count += 1
		if not p_reader.failed() and member_count == 0:
			p_reader.fail(Refusal.SET_PIECE_INVALID, path, "a set piece needs at least one landmark or spectacle")
		if p_reader.failed():
			return


static func _parse_audio_zones(p_reader: _Reader, p_value: Variant) -> void:
	var items := p_reader.array(p_value, KEY_AUDIO_ZONES, 0, MAX_RECORDS)
	for index in range(items.size()):
		var path := "%s[%d]" % [KEY_AUDIO_ZONES, index]
		var record := p_reader.object(items[index], path, AUDIO_ZONE_KEYS)
		p_reader.register(p_reader.identifier(record.get("zone_id"), path + ".zone_id"), path)
		p_reader.station_range(record.get("range"), path + ".range")
		p_reader.identifier(record.get("ambience_id"), path + ".ambience_id")
		p_reader.choice(record.get("reverb"), path + ".reverb", REVERB_VALUES)
		if p_reader.failed():
			return


static func _parse_camera_hints(
	p_reader: _Reader, p_value: Variant, p_landmark_ids: Dictionary, p_spectacle_ids: Dictionary
) -> void:
	var items := p_reader.array(p_value, KEY_CAMERA_HINTS, 0, MAX_RECORDS)
	for index in range(items.size()):
		var path := "%s[%d]" % [KEY_CAMERA_HINTS, index]
		var kind := p_reader.discriminator(items[index], path, "kind", CAMERA_HINT_KIND_KEYS.keys())
		if p_reader.failed():
			return
		var record := p_reader.object(items[index], path, CAMERA_HINT_KEYS + (CAMERA_HINT_KIND_KEYS[kind] as Array))
		p_reader.register(p_reader.identifier(record.get("hint_id"), path + ".hint_id"), path)
		p_reader.station_range(record.get("range"), path + ".range")
		match kind:
			CAMERA_LANDMARK_FRAMING:
				var target := p_reader.identifier(record.get("target_id"), path + ".target_id")
				if not p_reader.failed() and not p_landmark_ids.has(target) and not p_spectacle_ids.has(target):
					p_reader.fail(
						Refusal.UNKNOWN_RECORD_REFERENCE, path + ".target_id",
						"'%s' is not a landmark or spectacle in this recipe" % target, {"id": target}
					)
			CAMERA_EXPOSURE_SHIFT:
				var exposure := p_reader.number(record.get("exposure_ev"), path + ".exposure_ev", -3.0, 3.0)
				if not p_reader.failed() and exposure == 0.0:
					p_reader.fail(Refusal.BAD_VALUE, path + ".exposure_ev", "a zero exposure shift has no effect")
			CAMERA_CREST_LIFT:
				p_reader.number(record.get("lift_m"), path + ".lift_m", 0.0, 3.0, true)
		if p_reader.failed():
			return


static func _parse_race_layout(p_reader: _Reader, p_value: Variant) -> void:
	var path := KEY_RACE_LAYOUT
	var layout := p_reader.object(p_value, path, RACE_LAYOUT_KEYS)
	var grid := p_reader.object(layout.get("grid"), path + ".grid", GRID_KEYS)
	p_reader.identifier(grid.get("section_id"), path + ".grid.section_id")
	var columns := p_reader.integer(grid.get("columns"), path + ".grid.columns", 1, 4)
	var rows := p_reader.integer(grid.get("rows"), path + ".grid.rows", 1, 8)
	p_reader.number(grid.get("column_spacing_m"), path + ".grid.column_spacing_m", 2.0, 8.0)
	p_reader.number(grid.get("row_spacing_m"), path + ".grid.row_spacing_m", 2.0 * CourseProgress.CAR_HALF_LENGTH_M, 20.0)
	if not p_reader.failed() and columns * rows < MIN_GRID_SLOTS:
		p_reader.fail(
			Refusal.RACE_LAYOUT_INVALID, path + ".grid",
			"columns x rows gives %d slots; a start needs room for %d cars" % [columns * rows, MIN_GRID_SLOTS]
		)
	var gates := p_reader.object(layout.get("gates"), path + ".gates", GATES_KEYS)
	p_reader.number(gates.get("max_spacing_m"), path + ".gates.max_spacing_m", 0.0, MAX_GATE_SPACING_M, true)
	var anchors := p_reader.array(gates.get("anchors"), path + ".gates.anchors", 0, MAX_RECORDS)
	for index in range(anchors.size()):
		p_reader.station_ref(anchors[index], "%s.gates.anchors[%d]" % [path, index])


# --- Resolution ---------------------------------------------------------------------


## Per-resolution course view: section intervals and the sampled corridor as
## packed arrays. Plan coordinates are (x, z).
class _Course extends RefCounted:
	var closed := false
	var total_length_m := 0.0
	var spacing_m := 0.0
	var half_length_m := 0.0
	var sections := {}
	var section_order: Array[String] = []
	var stations := PackedFloat64Array()
	var centers := PackedVector2Array()
	var heights := PackedFloat64Array()
	var forwards := PackedVector2Array()
	var half_widths := PackedFloat64Array()
	var headings := PackedFloat64Array()

	static func build(p_road: RoadSourceDocument, p_table: RoadArcSampler.Table) -> Dictionary:
		var course := _Course.new()
		course.closed = p_table.closed
		course.total_length_m = p_table.total_length_m
		course.spacing_m = p_table.sample_spacing_m
		course.half_length_m = p_table.sample_spacing_m * 0.5 * CORRIDOR_SAMPLE_OVERLAP
		var spans: Array = p_road.spans
		var span_tables: Array = p_table.span_tables
		for index in range(span_tables.size()):
			var record: Dictionary = span_tables[index]
			var section: RoadSourceDocument.Section = (spans[index] as RoadSourceDocument.Span).section
			if str(record["section_id"]) != section.section_id:
				return {"ok": false, "error": "table span %d does not match the road section order" % index}
			course.sections[section.section_id] = {
				"index": index,
				"start_s": float(record["start_s"]),
				"end_s": float(record["end_s"]),
				"length_m": float(record["length_m"]),
				"feature_tags": section.feature_tags,
			}
			course.section_order.append(section.section_id)
		for sample in p_table.samples:
			var record: Dictionary = sample
			var position: Vector3 = record["position"]
			var tangent: Vector3 = record["forward_tangent"]
			var forward := Vector2(tangent.x, tangent.z)
			if forward.length() < 1.0e-6:
				return {"ok": false, "error": "a sampled tangent is vertical at station %s" % str(record["s"])}
			forward = forward.normalized()
			course.stations.append(float(record["s"]))
			course.centers.append(Vector2(position.x, position.z))
			course.heights.append(position.y)
			course.forwards.append(forward)
			course.half_widths.append(float(record["width_m"]) * 0.5)
			course.headings.append(atan2(-forward.x, -forward.y))
		return {"ok": true, "course": course}

	func nearest_sample(p_station: float) -> int:
		var index := stations.bsearch(p_station)
		if index <= 0:
			return 0
		if index >= stations.size():
			return stations.size() - 1
		if absf(stations[index] - p_station) < absf(p_station - stations[index - 1]):
			return index
		return index - 1

	func section_at(p_station: float) -> String:
		for section_id in section_order:
			var section: Dictionary = sections[section_id]
			if p_station < float(section["end_s"]):
				return section_id
		return section_order[section_order.size() - 1]

	## Indices of samples with from <= s <= to.
	func sample_window(p_from: float, p_to: float) -> Vector2i:
		var first := stations.bsearch(p_from - STATION_TOLERANCE_M)
		var last := stations.bsearch(p_to + STATION_TOLERANCE_M, false) - 1
		return Vector2i(first, last)

	## Net signed heading change in degrees between two stations; positive is
	## a left turn.
	func heading_change_deg(p_from: float, p_to: float) -> float:
		var window := sample_window(p_from, p_to)
		var total := 0.0
		for index in range(window.x, window.y):
			total += wrapf(headings[index + 1] - headings[index], -PI, PI)
		return rad_to_deg(total)


static func _collect_refs(p_document: Dictionary) -> Array:
	var refs: Array = []
	var add_range := func(p_path: String, p_range: Dictionary) -> void:
		refs.append([p_path + ".from", p_range["from"]])
		refs.append([p_path + ".to", p_range["to"]])
	var overrides: Array = p_document[KEY_GENERATOR_OVERRIDES]
	for index in range(overrides.size()):
		add_range.call("%s[%d].range" % [KEY_GENERATOR_OVERRIDES, index], overrides[index]["range"])
	var decisions: Array = p_document[KEY_SIGN_POLICY]["decision_points"]
	for index in range(decisions.size()):
		refs.append(["%s.decision_points[%d].at" % [KEY_SIGN_POLICY, index], decisions[index]["at"]])
	var landmarks: Array = p_document[KEY_LANDMARKS]
	for index in range(landmarks.size()):
		add_range.call("%s[%d].range" % [KEY_LANDMARKS, index], landmarks[index]["range"])
	var spectacles: Array = p_document[KEY_SPECTACLES]
	for index in range(spectacles.size()):
		var record: Dictionary = spectacles[index]
		add_range.call("%s[%d].range" % [KEY_SPECTACLES, index], record["range"])
		if record.has("trigger_zone"):
			add_range.call("%s[%d].trigger_zone" % [KEY_SPECTACLES, index], record["trigger_zone"])
	var zones: Array = p_document[KEY_AUDIO_ZONES]
	for index in range(zones.size()):
		add_range.call("%s[%d].range" % [KEY_AUDIO_ZONES, index], zones[index]["range"])
	var hints: Array = p_document[KEY_CAMERA_HINTS]
	for index in range(hints.size()):
		add_range.call("%s[%d].range" % [KEY_CAMERA_HINTS, index], hints[index]["range"])
	var anchors: Array = p_document[KEY_RACE_LAYOUT]["gates"]["anchors"]
	for index in range(anchors.size()):
		refs.append(["%s.gates.anchors[%d]" % [KEY_RACE_LAYOUT, index], anchors[index]])
	return refs


static func _resolve_ref(p_course: _Course, p_path: String, p_ref: Dictionary) -> Dictionary:
	if p_ref.has(REF_STATION_M):
		var station := float(p_ref[REF_STATION_M])
		if station > p_course.total_length_m + STATION_TOLERANCE_M:
			return _refuse(
				Refusal.OUT_OF_RANGE_STATION,
				"%s: station_m %s is beyond the course length %s" % [p_path, str(station), str(p_course.total_length_m)],
				{"path": p_path, "station_m": station, "total_length_m": p_course.total_length_m},
				"resolution"
			)
		return {"ok": true, "station": minf(station, p_course.total_length_m), "keyed": false}
	var section_id := str(p_ref[REF_SECTION_ID])
	var section: Dictionary = p_course.sections[section_id]
	var start := float(section["start_s"])
	var length := float(section["length_m"])
	if p_ref.has(REF_FRACTION):
		return {"ok": true, "station": start + float(p_ref[REF_FRACTION]) * length, "keyed": true}
	var offset := float(p_ref[REF_OFFSET_M])
	if offset > length + STATION_TOLERANCE_M:
		return _refuse(
			Refusal.OUT_OF_RANGE_STATION,
			"%s: offset_m %s is beyond section %s (length %s m); the section may have been reshaped"
				% [p_path, str(offset), section_id, str(snappedf(length, 0.001))],
			{"path": p_path, "section_id": section_id, "offset_m": offset, "section_length_m": length},
			"resolution"
		)
	return {"ok": true, "station": start + minf(offset, length), "keyed": true}


static func _range(p_stations: Dictionary, p_path: String, p_min_length: float = 0.0) -> Dictionary:
	var from_s := float(p_stations[p_path + ".from"])
	var to_s := float(p_stations[p_path + ".to"])
	if to_s - from_s <= STATION_TOLERANCE_M:
		return _refuse(
			Refusal.BAD_STATION_RANGE,
			"%s: range resolves to [%s, %s]; ranges run forward and never wrap across the start line"
				% [p_path, str(from_s), str(to_s)],
			{"path": p_path, "from_s": from_s, "to_s": to_s}, "resolution"
		)
	if to_s - from_s < p_min_length:
		return _refuse(
			Refusal.BAD_STATION_RANGE,
			"%s: range is %s m long; at least %s m is required" % [p_path, str(to_s - from_s), str(p_min_length)],
			{"path": p_path, "from_s": from_s, "to_s": to_s, "min_length_m": p_min_length}, "resolution"
		)
	return {"ok": true, "from": from_s, "to": to_s}


static func _resolve_landmarks(p_course: _Course, p_document: Dictionary, p_stations: Dictionary, p_out: Dictionary) -> Dictionary:
	var resolved: Array = []
	var landmarks: Array = p_document[KEY_LANDMARKS]
	for index in range(landmarks.size()):
		var record: Dictionary = landmarks[index]
		var path := "%s[%d]" % [KEY_LANDMARKS, index]
		var span := _range(p_stations, path + ".range")
		if not bool(span["ok"]):
			return span
		var anchor_s := (float(span["from"]) + float(span["to"])) * 0.5
		var anchor_index := p_course.nearest_sample(anchor_s)
		var forward := p_course.forwards[anchor_index]
		var right := Vector2(-forward.y, forward.x)
		var side := str(record["side"])
		var footprint: Dictionary = record["footprint_m"]
		var half := Vector2(float(footprint["along_m"]) * 0.5, float(footprint["across_m"]) * 0.5)
		var lateral := float(record["lateral_offset_m"])
		var offset := lateral
		if side == SIDE_LEFT:
			offset = -(lateral + half.y)
		elif side == SIDE_RIGHT:
			offset = lateral + half.y
		var center := p_course.centers[anchor_index] + right * offset
		var underside := p_course.heights[anchor_index] + float(record.get("clearance_m", 0.0))
		var radius := half.length()
		var tested := 0
		var spanned := 0
		var min_vertical_margin := INF
		for sample in range(p_course.centers.size()):
			var sample_half := Vector2(p_course.half_length_m, p_course.half_widths[sample] + CORRIDOR_MARGIN_M)
			var reach := radius + sample_half.length()
			if p_course.centers[sample].distance_squared_to(center) > reach * reach:
				continue
			tested += 1
			var sample_forward := p_course.forwards[sample]
			if not _boxes_overlap(
				center, forward, right, half,
				p_course.centers[sample], sample_forward, Vector2(-sample_forward.y, sample_forward.x), sample_half
			):
				continue
			var station := p_course.stations[sample]
			if side != SIDE_OVERHEAD:
				return _refuse(
					Refusal.LANDMARK_IN_CORRIDOR,
					"%s: landmark '%s' footprint intersects the driving corridor at station %s (%s)"
						% [path, str(record["landmark_id"]), str(snappedf(station, 0.001)), p_course.section_at(station)],
					{
						"path": path, "landmark_id": record["landmark_id"], "station_s": station,
						"section_id": p_course.section_at(station), "side": side, "lateral_offset_m": lateral,
					},
					"resolution"
				)
			spanned += 1
			var margin := underside - (p_course.heights[sample] + MIN_OVERHEAD_CLEARANCE_M)
			min_vertical_margin = minf(min_vertical_margin, margin)
			if margin < -STATION_TOLERANCE_M:
				return _refuse(
					Refusal.LANDMARK_IN_CORRIDOR,
					"%s: overhead landmark '%s' leaves %s m above the road at station %s; at least %s m is required"
						% [path, str(record["landmark_id"]), str(snappedf(underside - p_course.heights[sample], 0.001)),
							str(snappedf(station, 0.001)), str(MIN_OVERHEAD_CLEARANCE_M)],
					{
						"path": path, "landmark_id": record["landmark_id"], "station_s": station,
						"underside_y": underside, "road_y": p_course.heights[sample],
					},
					"resolution"
				)
		if side == SIDE_OVERHEAD and spanned == 0:
			return _refuse(
				Refusal.BAD_VALUE,
				"%s: overhead landmark '%s' does not span the driving corridor" % [path, str(record["landmark_id"])],
				{"path": path, "landmark_id": record["landmark_id"]}, "resolution"
			)
		var entry := {
			"landmark_id": record["landmark_id"],
			"kind": record["kind"],
			"side": side,
			"from_s": span["from"],
			"to_s": span["to"],
			"anchor_s": p_course.stations[anchor_index],
			"center_xz": [center.x, center.y],
			"heading_deg": rad_to_deg(p_course.headings[anchor_index]),
			"along_m": half.x * 2.0,
			"across_m": half.y * 2.0,
			"height_m": record["height_m"],
			"lod_distances_m": record["lod_distances_m"],
			"corridor_samples_tested": tested,
		}
		if side == SIDE_OVERHEAD:
			entry["corridor_samples_spanned"] = spanned
			entry["min_vertical_margin_m"] = min_vertical_margin
		resolved.append(entry)
	p_out["landmarks"] = resolved
	return {}


static func _resolve_spectacles(p_course: _Course, p_document: Dictionary, p_stations: Dictionary, p_out: Dictionary) -> Dictionary:
	var resolved: Array = []
	var spectacles: Array = p_document[KEY_SPECTACLES]
	for index in range(spectacles.size()):
		var record: Dictionary = spectacles[index]
		var path := "%s[%d]" % [KEY_SPECTACLES, index]
		var span := _range(p_stations, path + ".range")
		if not bool(span["ok"]):
			return span
		var placement: Dictionary = record["placement"]
		var side := str(placement["side"])
		var entry := {
			"spectacle_id": record["spectacle_id"],
			"kind": record["kind"],
			"mode": record["mode"],
			"side": side,
			"from_s": span["from"],
			"to_s": span["to"],
		}
		if side == SIDE_OVERHEAD:
			var clearance := float(placement["clearance_m"])
			if clearance < MIN_OVERHEAD_CLEARANCE_M:
				return _refuse(
					Refusal.SPECTACLE_IN_CORRIDOR,
					"%s: overhead spectacle '%s' clearance %s m is below %s m"
						% [path, str(record["spectacle_id"]), str(clearance), str(MIN_OVERHEAD_CLEARANCE_M)],
					{"path": path, "spectacle_id": record["spectacle_id"], "clearance_m": clearance},
					"resolution"
				)
			entry["clearance_m"] = clearance
		else:
			var window := p_course.sample_window(float(span["from"]), float(span["to"]))
			var required := 0.0
			for sample in range(window.x, window.y + 1):
				required = maxf(required, p_course.half_widths[sample] + CORRIDOR_MARGIN_M)
			var lateral := float(placement["lateral_offset_m"])
			if lateral < required:
				return _refuse(
					Refusal.SPECTACLE_IN_CORRIDOR,
					"%s: spectacle '%s' is staged %s m from the centreline; the corridor needs at least %s m"
						% [path, str(record["spectacle_id"]), str(lateral), str(snappedf(required, 0.001))],
					{"path": path, "spectacle_id": record["spectacle_id"], "lateral_offset_m": lateral, "required_m": required},
					"resolution"
				)
			entry["required_lateral_m"] = required
		if record.has("trigger_zone"):
			var zone := _range(p_stations, path + ".trigger_zone", MIN_TRIGGER_ZONE_LENGTH_M)
			if not bool(zone["ok"]):
				return zone
			entry["trigger_from_s"] = zone["from"]
			entry["trigger_to_s"] = zone["to"]
			entry["cooldown_s"] = record["cooldown_s"]
		if record.has("duration_s"):
			entry["duration_s"] = record["duration_s"]
		if record.has("period_s"):
			entry["period_s"] = record["period_s"]
		resolved.append(entry)
	p_out["spectacles"] = resolved
	return {}


static func _resolve_set_pieces(p_document: Dictionary, p_out: Dictionary) -> Dictionary:
	var spans := {}
	for landmark in p_out["landmarks"]:
		spans[landmark["landmark_id"]] = [landmark["from_s"], landmark["to_s"]]
	for spectacle in p_out["spectacles"]:
		spans[spectacle["spectacle_id"]] = [spectacle["from_s"], spectacle["to_s"]]
	var resolved: Array = []
	for set_piece in p_document[KEY_SET_PIECES]:
		var record: Dictionary = set_piece
		var from_s := INF
		var to_s := -INF
		for member_id in (record["landmark_ids"] as Array) + (record["spectacle_ids"] as Array):
			from_s = minf(from_s, float(spans[member_id][0]))
			to_s = maxf(to_s, float(spans[member_id][1]))
		resolved.append({
			"set_piece_id": record["set_piece_id"],
			"design_text": record["design_text"],
			"landmark_ids": record["landmark_ids"],
			"spectacle_ids": record["spectacle_ids"],
			"from_s": from_s,
			"to_s": to_s,
		})
	p_out["set_pieces"] = resolved
	return {}


static func _resolve_overrides(p_document: Dictionary, p_stations: Dictionary, p_out: Dictionary) -> Dictionary:
	var resolved: Array = []
	var overrides: Array = p_document[KEY_GENERATOR_OVERRIDES]
	for index in range(overrides.size()):
		var record: Dictionary = overrides[index]
		var path := "%s[%d]" % [KEY_GENERATOR_OVERRIDES, index]
		var span := _range(p_stations, path + ".range")
		if not bool(span["ok"]):
			return span
		for other in resolved:
			if other["generator"] != record["generator"]:
				continue
			if float(span["from"]) >= float(other["to_s"]) or float(other["from_s"]) >= float(span["to"]):
				continue
			for key in record["options"]:
				if (other["options"] as Dictionary).has(key):
					return _refuse(
						Refusal.CONFLICTING_OVERRIDE,
						"%s: '%s' and '%s' both set %s.%s over overlapping ranges"
							% [path, str(other["override_id"]), str(record["override_id"]), str(record["generator"]), str(key)],
						{"path": path, "override_id": record["override_id"], "other_override_id": other["override_id"], "option": key},
						"resolution"
					)
		resolved.append({
			"override_id": record["override_id"],
			"generator": record["generator"],
			"from_s": span["from"],
			"to_s": span["to"],
			"options": record["options"],
		})
	p_out["generator_overrides"] = resolved
	return {}


static func _resolve_signs(
	p_course: _Course, p_document: Dictionary, p_stations: Dictionary, p_out: Dictionary, p_warnings: Array
) -> Dictionary:
	var policy: Dictionary = p_document[KEY_SIGN_POLICY]
	var chevron_spacing := float(policy["chevron_spacing_m"])
	var decisions: Array = policy["decision_points"]
	var resolved: Array = []
	var previous_s := -INF
	var previous_id := ""
	var covered := {}
	for index in range(decisions.size()):
		var record: Dictionary = decisions[index]
		var path := "%s.decision_points[%d]" % [KEY_SIGN_POLICY, index]
		var decision_id := str(record["decision_id"])
		var station := float(p_stations[path + ".at"])
		if station <= previous_s + STATION_TOLERANCE_M:
			return _refuse(
				Refusal.SIGN_POLICY_INVALID,
				"%s: decision point '%s' at %s does not follow '%s' at %s; author decision points in course order"
					% [path, decision_id, str(station), previous_id, str(previous_s)],
				{"path": path, "decision_id": decision_id}, "resolution"
			)
		var warning_s := station - float(record["braking_warning_m"])
		if warning_s < -STATION_TOLERANCE_M:
			return _refuse(
				Refusal.OUT_OF_RANGE_STATION,
				"%s: the braking warning for '%s' would stand %s m before the start of the course"
					% [path, decision_id, str(-warning_s)],
				{"path": path, "decision_id": decision_id, "warning_s": warning_s}, "resolution"
			)
		if previous_id != "" and warning_s <= previous_s:
			return _refuse(
				Refusal.SIGN_POLICY_INVALID,
				"%s: the braking warning for '%s' at %s stands before the previous decision point '%s' at %s"
					% [path, decision_id, str(snappedf(warning_s, 0.001)), previous_id, str(snappedf(previous_s, 0.001))],
				{"path": path, "decision_id": decision_id, "warning_s": warning_s, "previous_decision_s": previous_s},
				"resolution"
			)
		var section_id := p_course.section_at(station)
		var section: Dictionary = p_course.sections[section_id]
		var heading_change := p_course.heading_change_deg(float(section["start_s"]), float(section["end_s"]))
		var direction := str(record["direction"])
		var turns_left := heading_change > 0.0
		if absf(heading_change) >= DIRECTION_CONTRADICTION_MIN_DEG and turns_left != (direction == SIDE_LEFT):
			return _refuse(
				Refusal.SIGN_POLICY_INVALID,
				"%s: '%s' is declared %s but section %s turns %s by %s degrees; the reference may be stale"
					% [path, decision_id, direction, section_id, SIDE_LEFT if turns_left else SIDE_RIGHT,
						str(snappedf(absf(heading_change), 0.1))],
				{"path": path, "decision_id": decision_id, "section_id": section_id, "heading_change_deg": heading_change},
				"resolution"
			)
		if absf(heading_change) < DIRECTION_CONTRADICTION_MIN_DEG:
			p_warnings.append({
				"code": WARNING_DECISION_GEOMETRY_WEAK,
				"path": path,
				"message": "section %s turns only %s degrees net; '%s' direction %s is not confirmed by geometry"
					% [section_id, str(snappedf(heading_change, 0.1)), decision_id, direction],
			})
		var chevrons: Array = []
		for chevron in range(int(record["chevron_count"])):
			var chevron_s := station + float(chevron) * chevron_spacing
			if chevron_s > p_course.total_length_m + STATION_TOLERANCE_M:
				return _refuse(
					Refusal.OUT_OF_RANGE_STATION,
					"%s: chevron %d for '%s' would stand beyond the course end" % [path, chevron, decision_id],
					{"path": path, "decision_id": decision_id, "chevron_s": chevron_s}, "resolution"
				)
			chevrons.append(chevron_s)
		covered[section_id] = true
		resolved.append({
			"decision_id": decision_id,
			"decision_s": station,
			"section_id": section_id,
			"direction": direction,
			"severity": record["severity"],
			"heading_change_deg": heading_change,
			"warning_s": warning_s,
			"outside_side": SIDE_RIGHT if direction == SIDE_LEFT else SIDE_LEFT,
			"chevron_stations_s": chevrons,
		})
		previous_s = station
		previous_id = decision_id
	var missing: Array = []
	for section_id in p_course.section_order:
		var tags: Array = p_course.sections[section_id]["feature_tags"]
		for tag in DECISION_REQUIRED_TAGS:
			if tags.has(tag) and not covered.has(section_id):
				missing.append({"section_id": section_id, "tag": tag})
				break
	if not missing.is_empty():
		return _refuse(
			Refusal.SIGN_POLICY_INVALID,
			"%d section(s) tagged %s have no decision point with braking warning and chevrons"
				% [missing.size(), str(DECISION_REQUIRED_TAGS)],
			{"missing": missing}, "resolution"
		)
	p_out["signs"] = resolved
	return {}


static func _resolve_zones(p_document: Dictionary, p_stations: Dictionary, p_out: Dictionary) -> Dictionary:
	var zones: Array = []
	var audio: Array = p_document[KEY_AUDIO_ZONES]
	for index in range(audio.size()):
		var record: Dictionary = audio[index]
		var span := _range(p_stations, "%s[%d].range" % [KEY_AUDIO_ZONES, index])
		if not bool(span["ok"]):
			return span
		zones.append({
			"zone_id": record["zone_id"], "from_s": span["from"], "to_s": span["to"],
			"ambience_id": record["ambience_id"], "reverb": record["reverb"],
		})
	var overlap := _first_overlap(zones, "zone_id", "audio zones")
	if not overlap.is_empty():
		return overlap
	p_out["audio_zones"] = zones
	var hints: Array = []
	var by_kind := {}
	var camera: Array = p_document[KEY_CAMERA_HINTS]
	for index in range(camera.size()):
		var record: Dictionary = camera[index]
		var span := _range(p_stations, "%s[%d].range" % [KEY_CAMERA_HINTS, index])
		if not bool(span["ok"]):
			return span
		var entry := record.duplicate(true)
		entry.erase("range")
		entry["from_s"] = span["from"]
		entry["to_s"] = span["to"]
		hints.append(entry)
		if not by_kind.has(record["kind"]):
			by_kind[record["kind"]] = []
		(by_kind[record["kind"]] as Array).append(entry)
	for kind in CAMERA_HINT_KIND_KEYS.keys():
		var kind_overlap := _first_overlap(by_kind.get(kind, []), "hint_id", "%s camera hints" % kind)
		if not kind_overlap.is_empty():
			return kind_overlap
	p_out["camera_hints"] = hints
	return {}


static func _first_overlap(p_entries: Array, p_id_key: String, p_label: String) -> Dictionary:
	var ordered := p_entries.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["from_s"]) < float(b["from_s"]))
	for index in range(1, ordered.size()):
		var previous: Dictionary = ordered[index - 1]
		var current: Dictionary = ordered[index]
		if float(current["from_s"]) < float(previous["to_s"]) - STATION_TOLERANCE_M:
			return _refuse(
				Refusal.OVERLAPPING_ZONE,
				"%s '%s' and '%s' overlap" % [p_label, str(previous[p_id_key]), str(current[p_id_key])],
				{"first_id": previous[p_id_key], "second_id": current[p_id_key]}, "resolution"
			)
	return {}


static func _resolve_race_layout(p_course: _Course, p_document: Dictionary, p_stations: Dictionary, p_out: Dictionary) -> Dictionary:
	var layout: Dictionary = p_document[KEY_RACE_LAYOUT]
	var grid: Dictionary = layout["grid"]
	var section_id := str(grid["section_id"])
	var section: Dictionary = p_course.sections[section_id]
	var tags: Array = section["feature_tags"]
	if not tags.has(GRID_SECTION_TAG):
		return _refuse(
			Refusal.RACE_LAYOUT_INVALID,
			"race_layout.grid.section_id: section %s is not tagged %s" % [section_id, GRID_SECTION_TAG],
			{"section_id": section_id}, "resolution"
		)
	var columns := int(grid["columns"])
	var rows := int(grid["rows"])
	var row_spacing := float(grid["row_spacing_m"])
	var half_span := float(columns - 1) * 0.5 * float(grid["column_spacing_m"])
	var line_s := p_course.total_length_m if p_course.closed else 0.0
	var row_stations: Array = []
	var grid_back_s := line_s
	var grid_front_s := line_s
	if p_course.closed:
		grid_back_s = line_s - float(rows) * row_spacing - CourseProgress.CAR_HALF_LENGTH_M
		grid_front_s = line_s - row_spacing + CourseProgress.CAR_HALF_LENGTH_M
		if grid_back_s < float(section["start_s"]) - STATION_TOLERANCE_M or float(section["end_s"]) < line_s - STATION_TOLERANCE_M:
			return _refuse(
				Refusal.RACE_LAYOUT_INVALID,
				"race_layout.grid: the grid spans [%s, %s] behind the start line, outside section %s"
					% [str(snappedf(grid_back_s, 0.001)), str(line_s), section_id],
				{"section_id": section_id, "grid_back_s": grid_back_s}, "resolution"
			)
	elif int(section["index"]) != 0:
		return _refuse(
			Refusal.RACE_LAYOUT_INVALID,
			"race_layout.grid: an open course grid sits behind station 0, so it must name the first section",
			{"section_id": section_id}, "resolution"
		)
	for row in range(rows):
		var row_s := line_s - float(row + 1) * row_spacing
		row_stations.append(row_s)
		var half_width := p_course.half_widths[p_course.nearest_sample(maxf(row_s, 0.0))]
		if half_width - half_span < CourseProgress.MIN_GRID_EDGE_CLEARANCE_M:
			return _refuse(
				Refusal.RACE_LAYOUT_INVALID,
				"race_layout.grid: row %d leaves %s m to the road edge; at least %s m is required"
					% [row, str(snappedf(half_width - half_span, 0.001)), str(CourseProgress.MIN_GRID_EDGE_CLEARANCE_M)],
				{"row": row, "row_s": row_s}, "resolution"
			)

	var gates: Dictionary = layout["gates"]
	var max_spacing := float(gates["max_spacing_m"])
	var anchors: Array = [0.0]
	var anchor_count := (gates["anchors"] as Array).size()
	for index in range(anchor_count):
		var path := "%s.gates.anchors[%d]" % [KEY_RACE_LAYOUT, index]
		var station := float(p_stations[path])
		var previous := float(anchors[anchors.size() - 1])
		if station - previous < MIN_GATE_GAP_M or p_course.total_length_m - station < MIN_GATE_GAP_M:
			return _refuse(
				Refusal.RACE_LAYOUT_INVALID,
				"%s: gate anchor at %s must follow the previous gate and precede the course end by at least %s m"
					% [path, str(snappedf(station, 0.001)), str(MIN_GATE_GAP_M)],
				{"path": path, "station_s": station}, "resolution"
			)
		if p_course.closed and station >= grid_back_s and station <= grid_front_s:
			return _refuse(
				Refusal.RACE_LAYOUT_INVALID,
				"%s: gate anchor at %s lies inside the start-grid car span" % [path, str(snappedf(station, 0.001))],
				{"path": path, "station_s": station, "grid_back_s": grid_back_s}, "resolution"
			)
		anchors.append(station)
	anchors.append(p_course.total_length_m)
	var gate_stations: Array = [0.0]
	for index in range(1, anchors.size()):
		var start := float(anchors[index - 1])
		var finish := float(anchors[index])
		var pieces := maxi(1, ceili((finish - start) / max_spacing - 1.0e-9))
		for piece in range(1, pieces):
			gate_stations.append(start + (finish - start) * float(piece) / float(pieces))
		gate_stations.append(finish)
	p_out["race_layout"] = {
		"grid": {
			"section_id": section_id,
			"columns": columns,
			"rows": rows,
			"column_spacing_m": grid["column_spacing_m"],
			"row_spacing_m": row_spacing,
			"line_s": line_s,
			"row_stations_s": row_stations,
			"grid_back_s": grid_back_s,
		},
		"gate_stations_m": gate_stations,
		"gate_anchor_count": anchor_count,
		"progress_options": {
			CourseProgress.OPTION_GATE_STATIONS_M: gate_stations,
			CourseProgress.OPTION_GRID_COLUMNS: columns,
			CourseProgress.OPTION_GRID_ROWS: rows,
			CourseProgress.OPTION_GRID_COLUMN_SPACING_M: grid["column_spacing_m"],
			CourseProgress.OPTION_GRID_ROW_SPACING_M: row_spacing,
			CourseProgress.OPTION_GRID_MAX_SLOTS: columns * rows,
		},
	}
	return {}


# --- Helpers --------------------------------------------------------------------------


## Separating-axis test for two plan rectangles. `p_half.x` runs along the
## first axis and `p_half.y` along the second. Touching counts as overlap.
static func _boxes_overlap(
	p_center_a: Vector2, p_axis_a: Vector2, p_side_a: Vector2, p_half_a: Vector2,
	p_center_b: Vector2, p_axis_b: Vector2, p_side_b: Vector2, p_half_b: Vector2
) -> bool:
	var delta := p_center_b - p_center_a
	for axis in [p_axis_a, p_side_a, p_axis_b, p_side_b]:
		var direction: Vector2 = axis
		var reach_a := p_half_a.x * absf(direction.dot(p_axis_a)) + p_half_a.y * absf(direction.dot(p_side_a))
		var reach_b := p_half_b.x * absf(direction.dot(p_axis_b)) + p_half_b.y * absf(direction.dot(p_side_b))
		if absf(direction.dot(delta)) > reach_a + reach_b:
			return false
	return true


## Lexical number guard over strict JSON text. Returns an error message or "".
static func _number_spelling_error(p_text: String) -> String:
	var in_string := false
	var index := 0
	var length := p_text.length()
	while index < length:
		var character := p_text.unicode_at(index)
		if in_string:
			if character == 0x5c:
				index += 2
				continue
			if character == 0x22:
				in_string = false
			index += 1
			continue
		if character == 0x22:
			in_string = true
			index += 1
			continue
		if character != 0x2d and (character < 0x30 or character > 0x39):
			index += 1
			continue
		var start := index
		var digits := 0
		var fraction_digits := 0
		var in_fraction := false
		while index < length:
			var token := p_text.unicode_at(index)
			if token >= 0x30 and token <= 0x39:
				digits += 1
				if in_fraction:
					fraction_digits += 1
			elif token == 0x2e:
				in_fraction = true
			elif token == 0x65 or token == 0x45:
				return "number at offset %d uses exponent notation; write a plain decimal" % start
			elif not (token == 0x2d and index == start):
				break
			index += 1
		if fraction_digits > MAX_FRACTION_DIGITS:
			return "number at offset %d has more than %d fractional digits" % [start, MAX_FRACTION_DIGITS]
		if digits > MAX_SIGNIFICANT_DIGITS:
			return "number at offset %d has more than %d digits" % [start, MAX_SIGNIFICANT_DIGITS]
	return ""


static func _canonical_string(p_value: String) -> String:
	var out := "\""
	for index in range(p_value.length()):
		var character := p_value.unicode_at(index)
		if character == 0x22:
			out += "\\\""
		elif character == 0x5c:
			out += "\\\\"
		elif character < 0x20:
			out += "\\u%04x" % character
		else:
			out += String.chr(character)
	return out + "\""


static func _canonical_number(p_value: float) -> String:
	var micro := int(roundf(p_value * float(MICRO_UNITS)))
	if micro == 0:
		return "0"
	var magnitude := absi(micro)
	var text := str(magnitude / MICRO_UNITS)
	var fraction := magnitude % MICRO_UNITS
	if fraction != 0:
		text += "." + ("%06d" % fraction).rstrip("0")
	return ("-" if micro < 0 else "") + text


static func _sha256(p_text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(p_text.to_utf8_buffer())
	return context.finish().hex_encode()


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary, p_result_key: String) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		p_result_key: null,
	}
