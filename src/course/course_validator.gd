class_name CourseValidator
extends RefCounted

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")

## Pure course-contract validation for one transported road frame table and its
## `RoadStripBaker` bake (open or closed).
##
## This is the M2.3 pure course-validation slice. It consumes an already built
## `RoadTransportFrame.FrameTable` (`roadstorm.road_frame_table.v1`) and the
## matching `RoadStripBaker.Bake` (`roadstorm.road_strip_bake.v1`), plus the
## same gate/grid/sector/anchor options `CourseProgress` accepts, and validates
## the course contracts that need no scene, physics or live occupancy:
##
##   * stations are strictly monotonic from 0 to the course length;
##   * a closed table's ordered seam pair closes in position, tangent, width
##     and bank within the transport tolerances;
##   * the bake belongs to this table, covers every segment exactly once and
##     its rows/metadata agree with the frame table;
##   * gates are ordered, unique, start at the start line, end at the course
##     end, and none lies inside the start-grid car span;
##   * the authored largest car envelope fits the road width with the
##     documented clearance margin at every sample;
##   * the frame up vector and envelope do not invert the car or collapse its
##     roof (overhead obstructions such as tunnels, bridges and scenery are
##     not representable here and are reported as unchecked);
##   * a closed loop provides post-finish continuation; an open table reports
##     how much measurable runoff follows the final gate against a caller
##     requirement;
##   * reset anchors from `CourseProgress` lie on the road centreline, carry
##     edge clearance and a backward recovery direction.
##
## Gates, sectors and anchors are produced by `CourseProgress`, never
## reimplemented. The validator owns no scene, physics, clock, RNG, database,
## socket or file; the same table, bake and options always produce the same
## result. As with the sibling slices, GDScript's `Object.set` private-member
## escape is a documented residual rather than part of the API.
##
## Output policy. Success returns `{"ok":true,"code":0,"code_name":"none",
## "error":"","diagnostic":{...},"validation":Validation}`. Every refusal
## returns a stable `code`, `code_name`, a readable `error`, a
## machine-readable `diagnostic`, `validation:null` and no partial result.

const RESULT_SCHEMA := "roadstorm.course_validation.v1"
const FRAME_TABLE_SCHEMA := RoadTransportFrame.RESULT_SCHEMA
const BAKE_SCHEMA := RoadStripBaker.RESULT_SCHEMA

## Largest initial car envelopes (TECHNICAL_DESIGN): 3.6-4.8 m long,
## 1.7-2.2 m wide, 1.0-1.8 m high. Road/grid/clearance validation uses the
## largest actual envelope, not the average car.
const DEFAULT_CAR_ENVELOPE_M := {"length": 4.8, "width": 2.2, "height": 1.8}
## Documented laboratory clearance margin (`handling_lab_data.CLEARANCE_MARGIN_M`).
const DEFAULT_CLEARANCE_MARGIN_M := 1.0
## A pure frame table cannot prove off-table runoff. An open table whose
## finish gate is its last station therefore reports 0 m of measurable runoff
## unless the caller states a requirement; a closed loop wraps one lap.
const DEFAULT_REQUIRED_RUNOFF_AFTER_FINISH_M := 0.0

const OPTION_CAR_ENVELOPE_M := "car_envelope_m"
const OPTION_CLEARANCE_MARGIN_M := "clearance_margin_m"
const OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M := "required_runoff_after_finish_m"
const VALIDATOR_OPTION_KEYS: Array = [
	OPTION_CAR_ENVELOPE_M,
	OPTION_CLEARANCE_MARGIN_M,
	OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M,
]
const ENVELOPE_KEYS: Array = ["length", "width", "height"]

const CONTRACT_STATIONS := "stations"
const CONTRACT_SEAM_CLOSURE := "seam_closure"
const CONTRACT_BAKE_INTEGRITY := "bake_integrity"
const CONTRACT_GATES := "gates"
const CONTRACT_RUNOFF := "runoff"
const CONTRACT_ROAD_CLEARANCE := "road_clearance"
const CONTRACT_OVERHEAD_CLEARANCE := "overhead_clearance"
const CONTRACT_RESET_ANCHORS := "reset_anchors"
const CONTRACT_IDS: Array = [
	CONTRACT_STATIONS,
	CONTRACT_SEAM_CLOSURE,
	CONTRACT_BAKE_INTEGRITY,
	CONTRACT_ROAD_CLEARANCE,
	CONTRACT_OVERHEAD_CLEARANCE,
	CONTRACT_GATES,
	CONTRACT_RUNOFF,
	CONTRACT_RESET_ANCHORS,
]

const POLICY_STATIONS := (
	"frame stations are finite, strictly increasing, start at 0 and end at "
	+ "total_length_m; an open or closed table carries every ordered frame"
)
const POLICY_SEAM_CLOSURE := (
	"a closed table's ordered seam pair coincides in position, forward tangent, "
	+ "width and bank within the transport closure tolerances, and its seam "
	+ "record identifies frames 0 and n-1 at stations 0 and total_length_m"
)
const POLICY_BAKE_INTEGRITY := (
	"the bake is the strip of this exact table: schema, course/revision and "
	+ "closed flag match; chunks cover every segment exactly once; segment "
	+ "stations and section/surface metadata match the frames; each baked row "
	+ "matches position +/- right*width/2 with the frame up normal"
)
const POLICY_GATES := (
	"gates come from CourseProgress: ordered by station, unique, first at the "
	+ "start line, last at the course end; no gate station lies inside the "
	+ "start-grid car span"
)
const POLICY_RUNOFF := (
	"post-final-gate runoff is the table length beyond the final gate plus, "
	+ "for a closed table, one wrapped lap; the available length must meet the "
	+ "caller's required_runoff_after_finish_m"
)
const POLICY_ROAD_CLEARANCE := (
	"at every frame sample the road half-width leaves at least "
	+ "clearance_margin_m outside the authored largest car half-width"
)
const POLICY_OVERHEAD_CLEARANCE := (
	"the frame up vector is unit, orthogonal, right-handed and never points "
	+ "downward; the envelope height is positive and finite and its roof point "
	+ "lies above the frame origin along up; tunnel/bridge/scenery overhead "
	+ "obstruction is not representable and is reported as unchecked"
)
const POLICY_RESET_ANCHORS := (
	"every CourseProgress reset anchor lies on the centreline of its frame, "
	+ "carries the documented edge clearance, keeps a valid transported pose "
	+ "and reports the backward recovery direction"
)

## Stable finding codes used inside contract diagnostics. A hard failure
## returns the matching top-level refusal code below.
const FINDING_STATION_NONMONOTONIC := "station_nonmonotonic"
const FINDING_STATION_ENDPOINT := "station_endpoint"
const FINDING_SEAM_POSITION := "seam_position"
const FINDING_SEAM_TANGENT := "seam_tangent"
const FINDING_SEAM_WIDTH := "seam_width"
const FINDING_SEAM_BANK := "seam_bank"
const FINDING_SEAM_RECORD := "seam_record"
const FINDING_BAKE_IDENTITY := "bake_identity"
const FINDING_BAKE_COVERAGE := "bake_coverage"
const FINDING_BAKE_METADATA := "bake_metadata"
const FINDING_BAKE_GEOMETRY := "bake_geometry"
const FINDING_GATE_ORDER := "gate_order"
const FINDING_GATE_DUPLICATE := "gate_duplicate"
const FINDING_GATE_ENDPOINTS := "gate_endpoints"
const FINDING_GATE_IN_GRID := "gate_in_grid"
const FINDING_RUNOFF_MISSING := "runoff_missing"
const FINDING_ROAD_NARROW := "road_narrow"
const FINDING_OVERHEAD_UP := "overhead_up"
const FINDING_OVERHEAD_ENVELOPE := "overhead_envelope"
const FINDING_ANCHOR_OFF_ROAD := "anchor_off_road"
const FINDING_ANCHOR_EDGE_CLEARANCE := "anchor_edge_clearance"
const FINDING_ANCHOR_RECOVERY_DIRECTION := "anchor_recovery_direction"

## Stable refusal codes. Values 1-16 intentionally match the names used by
## `CourseProgress.Refusal` so a forwarded progress refusal reads the same.
## CourseValidator-only codes start at 20.
enum Refusal {
	NONE = 0,
	BAD_TABLE = 1,
	TABLE_INCONSISTENT = 2,
	TOO_FEW_FRAMES = 3,
	BAD_FRAME = 4,
	NONMONOTONIC_STATIONS = 5,
	NONFINITE_DERIVED_STATE = 6,
	BAD_OPTIONS = 7,
	BAD_GATE = 8,
	DUPLICATE_GATE = 9,
	GATE_ORDER_INVALID = 10,
	GATE_IN_GRID = 13,
	RESET_ANCHOR_OFF_ROAD = 14,
	RESET_ANCHOR_UNRECOVERABLE = 15,
	CLOSED_SEAM_MISMATCH = 16,
	BAD_BAKE = 20,
	BAKE_INCONSISTENT = 21,
	BAKE_MISMATCH = 22,
	NARROW_ROAD = 23,
	OVERHEAD_CLEARANCE_VIOLATION = 24,
	RUNOFF_MISSING = 25,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_TABLE: "bad_table",
	Refusal.TABLE_INCONSISTENT: "table_inconsistent",
	Refusal.TOO_FEW_FRAMES: "too_few_frames",
	Refusal.BAD_FRAME: "bad_frame",
	Refusal.NONMONOTONIC_STATIONS: "nonmonotonic_stations",
	Refusal.NONFINITE_DERIVED_STATE: "nonfinite_derived_state",
	Refusal.BAD_OPTIONS: "bad_options",
	Refusal.BAD_GATE: "bad_gate",
	Refusal.DUPLICATE_GATE: "duplicate_gate",
	Refusal.GATE_ORDER_INVALID: "gate_order_invalid",
	Refusal.GATE_IN_GRID: "gate_in_grid",
	Refusal.RESET_ANCHOR_OFF_ROAD: "reset_anchor_off_road",
	Refusal.RESET_ANCHOR_UNRECOVERABLE: "reset_anchor_unrecoverable",
	Refusal.CLOSED_SEAM_MISMATCH: "closed_seam_mismatch",
	Refusal.BAD_BAKE: "bad_bake",
	Refusal.BAKE_INCONSISTENT: "bake_inconsistent",
	Refusal.BAKE_MISMATCH: "bake_mismatch",
	Refusal.NARROW_ROAD: "narrow_road",
	Refusal.OVERHEAD_CLEARANCE_VIOLATION: "overhead_clearance_violation",
	Refusal.RUNOFF_MISSING: "runoff_missing",
}

const FRAME_REQUIRED_KEYS: Array = CourseProgress.FRAME_REQUIRED_KEYS
const STATION_ENDPOINT_TOLERANCE_M := CourseProgress.STATION_ENDPOINT_TOLERANCE_M
const SEAM_POSITION_TOLERANCE_M := RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M
const SEAM_TANGENT_TOLERANCE_RAD := RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD
const SEAM_WIDTH_TOLERANCE_M := RoadTransportFrame.CLOSURE_WIDTH_TOLERANCE_M
const SEAM_BANK_TOLERANCE_DEG := RoadTransportFrame.CLOSURE_BANK_TOLERANCE_DEG
const FRAME_AXIS_TOLERANCE := RoadTransportFrame.FRAME_COHERENCE_TOLERANCE

const CLEARANCE_TOLERANCE_M := 1.0e-6
const OVERHEAD_MIN_UP_Y := -1.0e-6
const BAKE_VERTEX_TOLERANCE_M := 1.0e-4
const BAKE_NORMAL_TOLERANCE := 1.0e-4
const BAKE_UV_TOLERANCE := 1.0e-4
const ANCHOR_POSE_TOLERANCE := 1.0e-4
const MIN_NON_NEGATIVE_OPTION_M := 0.0

## Contracts this pure table/bake slice cannot check. They are reported on
## every successful validation instead of being silently claimed.
const UNCHECKED_CONTRACTS: Array = [
	"illegal_intersections_and_self_crossings require full route geometry and authored overpass annotations; only adjacent-frame continuity is checked here",
	"scenery_in_driving_space requires scenery and exclusion-volume data the frame table does not carry",
	"tunnel_bridge_and_scenery_overhead_obstructions require scene geometry; only the frame up vector and envelope sanity are checked here",
	"runtime_reset_anchor_occupancy requires live static and car occupancy state; only static anchor placement is checked here",
	"barrier_placement_and_legal_recovery_area_metadata are not carried by the frame table",
	"curvature_limits stopping_distance jump_landing_space bank_and_grade_targets and tagged_course_rhythm_features are M2.7 course-quality gates",
	"open_table_runoff_beyond_the_final_gate is not represented by table metadata; a closed loop wraps one lap and an open table measures zero",
]


# --- Result containers -------------------------------------------------------


## One contract violation. Codes are stable strings; diagnostics are plain
## data so they can be logged or serialized.
class Finding extends RefCounted:
	var _code := ""
	var _detail := ""
	var _diagnostic: Dictionary = {}

	var code: String: get = _get_code
	var detail: String: get = _get_detail
	var diagnostic: Dictionary: get = _get_diagnostic

	static func make(p_code: String, p_detail: String, p_diagnostic: Dictionary = {}) -> Finding:
		var finding := Finding.new()
		finding._code = p_code
		finding._detail = p_detail
		finding._diagnostic = p_diagnostic.duplicate(true)
		return finding

	func _get_code() -> String:
		return _code

	func _get_detail() -> String:
		return _detail

	func _get_diagnostic() -> Dictionary:
		return _diagnostic.duplicate(true)

	func clone() -> Finding:
		var copy := Finding.make(_code, _detail, _diagnostic)
		return copy

	func to_dictionary() -> Dictionary:
		return {
			"code": _code,
			"detail": _detail,
			"diagnostic": _diagnostic.duplicate(true),
		}


## One named contract result: findings, measurements and the policy text.
class ContractResult extends RefCounted:
	var _contract_id := ""
	var _policy := ""
	var _findings: Array = []
	var _measurements: Dictionary = {}

	var contract_id: String: get = _get_contract_id
	var policy: String: get = _get_policy
	var passed: bool: get = _get_passed
	var findings: Array: get = _get_findings
	var measurements: Dictionary: get = _get_measurements

	static func make(p_contract_id: String, p_policy: String) -> ContractResult:
		var result := ContractResult.new()
		result._contract_id = p_contract_id
		result._policy = p_policy
		return result

	func _get_contract_id() -> String:
		return _contract_id

	func _get_policy() -> String:
		return _policy

	func _get_passed() -> bool:
		return _findings.is_empty()

	func _get_findings() -> Array:
		return _findings.duplicate()

	func _get_measurements() -> Dictionary:
		return _measurements.duplicate(true)

	func add_finding(p_code: String, p_detail: String, p_diagnostic: Dictionary = {}) -> void:
		_findings.append(Finding.make(p_code, p_detail, p_diagnostic))

	func measure(p_key: String, p_value: Variant) -> void:
		_measurements[p_key] = p_value

	func clone() -> ContractResult:
		var copy := ContractResult.make(_contract_id, _policy)
		for finding in _findings:
			copy._findings.append((finding as Finding).clone())
		copy._measurements = _measurements.duplicate(true)
		return copy

	func to_dictionary() -> Dictionary:
		var findings_out: Array = []
		for finding in _findings:
			findings_out.append((finding as Finding).to_dictionary())
		return {
			"contract_id": _contract_id,
			"pass": passed,
			"policy": _policy,
			"findings": findings_out,
			"measurements": _measurements.duplicate(true),
		}


## A successful validation: every contract that passed, the aggregated
## findings (empty on success), the explicit unchecked list and the options
## actually used.
class Validation extends RefCounted:
	var _course_id := ""
	var _revision := ""
	var _closed := false
	var _table_frame_count := 0
	var _bake_chunk_count := 0
	var _bake_segment_count := 0
	var _gate_count := 0
	var _sector_count := 0
	var _anchor_count := 0
	var _contracts: Dictionary = {}
	var _unchecked: Array = []
	var _options: Dictionary = {}
	var _progress: CourseProgress.Progress = null

	var schema: String: get = _get_schema
	var frame_table_schema: String: get = _get_frame_table_schema
	var bake_schema: String: get = _get_bake_schema
	var course_id: String: get = _get_course_id
	var revision: String: get = _get_revision
	var closed: bool: get = _get_closed
	var table_frame_count: int: get = _get_table_frame_count
	var bake_chunk_count: int: get = _get_bake_chunk_count
	var bake_segment_count: int: get = _get_bake_segment_count
	var gate_count: int: get = _get_gate_count
	var sector_count: int: get = _get_sector_count
	var anchor_count: int: get = _get_anchor_count
	var contract_ids: Array: get = _get_contract_ids
	var contracts: Dictionary: get = _get_contracts
	var findings: Array: get = _get_findings
	var unchecked: Array: get = _get_unchecked
	var options: Dictionary: get = _get_options
	var progress: CourseProgress.Progress: get = _get_progress

	static func make(
		p_course_id: String,
		p_revision: String,
		p_closed: bool,
		p_table_frame_count: int,
		p_bake_chunk_count: int,
		p_bake_segment_count: int,
		p_progress: CourseProgress.Progress,
		p_contracts: Dictionary,
		p_unchecked: Array,
		p_options: Dictionary
	) -> Validation:
		var validation := Validation.new()
		validation._course_id = p_course_id
		validation._revision = p_revision
		validation._closed = p_closed
		validation._table_frame_count = p_table_frame_count
		validation._bake_chunk_count = p_bake_chunk_count
		validation._bake_segment_count = p_bake_segment_count
		validation._gate_count = p_progress.gate_count
		validation._sector_count = p_progress.sector_count
		validation._anchor_count = p_progress.reset_anchor_count
		validation._progress = p_progress
		validation._contracts = p_contracts.duplicate(true)
		validation._unchecked = p_unchecked.duplicate()
		validation._options = p_options.duplicate(true)
		return validation

	func _get_schema() -> String:
		return RESULT_SCHEMA

	func _get_frame_table_schema() -> String:
		return FRAME_TABLE_SCHEMA

	func _get_bake_schema() -> String:
		return BAKE_SCHEMA

	func _get_course_id() -> String:
		return _course_id

	func _get_revision() -> String:
		return _revision

	func _get_closed() -> bool:
		return _closed

	func _get_table_frame_count() -> int:
		return _table_frame_count

	func _get_bake_chunk_count() -> int:
		return _bake_chunk_count

	func _get_bake_segment_count() -> int:
		return _bake_segment_count

	func _get_gate_count() -> int:
		return _gate_count

	func _get_sector_count() -> int:
		return _sector_count

	func _get_anchor_count() -> int:
		return _anchor_count

	func _get_contract_ids() -> Array:
		return CONTRACT_IDS.duplicate()

	func _get_contracts() -> Dictionary:
		var out := {}
		for contract_id in _contracts:
			out[contract_id] = (_contracts[contract_id] as ContractResult).clone()
		return out

	func _get_findings() -> Array:
		var out: Array = []
		for contract_id in CONTRACT_IDS:
			if not _contracts.has(contract_id):
				continue
			var contract: ContractResult = _contracts[contract_id]
			for finding in contract.findings:
				out.append({
					"contract_id": contract_id,
					"code": (finding as Finding).code,
					"detail": (finding as Finding).detail,
					"diagnostic": (finding as Finding).diagnostic,
				})
		return out

	func _get_unchecked() -> Array:
		return _unchecked.duplicate()

	func _get_options() -> Dictionary:
		return _options.duplicate(true)

	func _get_progress() -> CourseProgress.Progress:
		return _progress

	func contract(p_contract_id: String) -> ContractResult:
		if _contracts.has(p_contract_id):
			return (_contracts[p_contract_id] as ContractResult).clone()
		return null

	func summary() -> Dictionary:
		var contract_summaries: Dictionary = {}
		for contract_id in CONTRACT_IDS:
			if _contracts.has(contract_id):
				var contract: ContractResult = _contracts[contract_id]
				contract_summaries[contract_id] = {
					"pass": contract.passed,
					"finding_count": contract.findings.size(),
					"measurements": contract.measurements,
				}
		return {
			"schema": RESULT_SCHEMA,
			"frame_table_schema": FRAME_TABLE_SCHEMA,
			"bake_schema": BAKE_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"table_frame_count": _table_frame_count,
			"bake_chunk_count": _bake_chunk_count,
			"bake_segment_count": _bake_segment_count,
			"gate_count": _gate_count,
			"sector_count": _sector_count,
			"anchor_count": _anchor_count,
			"contract_count": CONTRACT_IDS.size(),
			"contracts": contract_summaries,
			"unchecked_count": _unchecked.size(),
			"options": _options.duplicate(true),
		}

	func to_dictionary() -> Dictionary:
		var contracts_out: Dictionary = {}
		for contract_id in CONTRACT_IDS:
			if _contracts.has(contract_id):
				contracts_out[contract_id] = (_contracts[contract_id] as ContractResult).to_dictionary()
		return {
			"schema": RESULT_SCHEMA,
			"frame_table_schema": FRAME_TABLE_SCHEMA,
			"bake_schema": BAKE_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"table_frame_count": _table_frame_count,
			"bake_chunk_count": _bake_chunk_count,
			"bake_segment_count": _bake_segment_count,
			"gate_count": _gate_count,
			"sector_count": _sector_count,
			"anchor_count": _anchor_count,
			"contracts": contracts_out,
			"findings": findings,
			"unchecked": _unchecked.duplicate(),
			"options": _options.duplicate(true),
			"progress_summary": _progress.summary() if _progress != null else {},
		}


# --- Public construction -----------------------------------------------------


## Validates one frame table and its strip bake. `p_options` accepts the
## CourseProgress options (`gate_spacing_m`, `gate_stations_m`, `sector_count`,
## `reset_anchor_spacing_m`, grid options) plus `car_envelope_m`,
## `clearance_margin_m` and `required_runoff_after_finish_m`.
## On success returns {"ok":true,"code":0,"code_name":"none","error":"",
## "diagnostic":{...},"validation":Validation}. On failure `validation` is
## null and no partial result is returned.
static func validate(p_table: Variant, p_bake: Variant, p_options: Variant = {}) -> Dictionary:
	if typeof(p_table) != TYPE_OBJECT or not (p_table is RoadTransportFrame.FrameTable):
		return _refuse(
			Refusal.BAD_TABLE,
			"input must be a RoadTransportFrame.FrameTable",
			{"received_type": type_string(typeof(p_table))}
		)
	var table: RoadTransportFrame.FrameTable = p_table

	if typeof(p_bake) != TYPE_OBJECT or not (p_bake is RoadStripBaker.Bake):
		return _refuse(
			Refusal.BAD_BAKE,
			"bake must be a RoadStripBaker.Bake for this frame table",
			{"received_type": type_string(typeof(p_bake))}
		)
	var bake: RoadStripBaker.Bake = p_bake

	var options_result := _resolve_options(p_options)
	if not bool(options_result["ok"]):
		return _refuse(
			int(options_result["code"]),
			str(options_result["error"]),
			options_result["diagnostic"]
		)
	var options: Dictionary = options_result["options"]

	var contracts: Dictionary = {}

	# Stations and endpoints.
	var stations_check := _check_stations(table)
	contracts[CONTRACT_STATIONS] = stations_check["contract"]
	if not bool(stations_check["ok"]):
		return _fail(stations_check["refusal"], contracts)

	# Closed seam closure.
	var seam_check := _check_seam_closure(table)
	contracts[CONTRACT_SEAM_CLOSURE] = seam_check["contract"]
	if not bool(seam_check["ok"]):
		return _fail(seam_check["refusal"], contracts)

	# Road clearance at every sample.
	var clearance_check := _check_road_clearance(table, options)
	contracts[CONTRACT_ROAD_CLEARANCE] = clearance_check["contract"]
	if not bool(clearance_check["ok"]):
		return _fail(clearance_check["refusal"], contracts)

	# Overhead/envelope sanity.
	var overhead_check := _check_overhead_clearance(table, options)
	contracts[CONTRACT_OVERHEAD_CLEARANCE] = overhead_check["contract"]
	if not bool(overhead_check["ok"]):
		return _fail(overhead_check["refusal"], contracts)

	# Bake identity, coverage, metadata and geometry.
	var bake_check := _check_bake_integrity(table, bake)
	contracts[CONTRACT_BAKE_INTEGRITY] = bake_check["contract"]
	if not bool(bake_check["ok"]):
		return _fail(bake_check["refusal"], contracts)

	# Gates, sectors and anchors come from CourseProgress.
	var progress_options := options["progress_options"] as Dictionary
	var progress_result: Dictionary = CourseProgress.build_progress(table, progress_options)
	if not bool(progress_result.get("ok", false)):
		var forwarded := progress_result.duplicate(true)
		if forwarded.has("progress"):
			forwarded.erase("progress")
		forwarded["validation"] = null
		forwarded["diagnostic_contracts"] = _contracts_dictionary(contracts)
		return forwarded
	var progress: CourseProgress.Progress = progress_result["progress"]

	# Gate legality against the start grid.
	var gates_check := _check_gates(table, progress)
	contracts[CONTRACT_GATES] = gates_check["contract"]
	if not bool(gates_check["ok"]):
		return _fail(gates_check["refusal"], contracts)

	# Post-finish runoff.
	var runoff_check := _check_runoff(table, progress, float(options[OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M]))
	contracts[CONTRACT_RUNOFF] = runoff_check["contract"]
	if not bool(runoff_check["ok"]):
		return _fail(runoff_check["refusal"], contracts)

	# Reset anchor placement.
	var anchors_check := _check_reset_anchors(table, progress)
	contracts[CONTRACT_RESET_ANCHORS] = anchors_check["contract"]
	if not bool(anchors_check["ok"]):
		return _fail(anchors_check["refusal"], contracts)

	var validation := Validation.make(
		table.course_id,
		table.revision,
		table.closed,
		table.frame_count,
		bake.chunk_count,
		bake.segment_count,
		progress,
		contracts,
		UNCHECKED_CONTRACTS,
		options
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": validation.summary(),
		"validation": validation,
	}


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return CourseProgress.refusal_name(p_code)


# --- Options -----------------------------------------------------------------


static func _resolve_options(p_options: Variant) -> Dictionary:
	if typeof(p_options) != TYPE_DICTIONARY:
		return {
			"ok": false,
			"code": Refusal.BAD_OPTIONS,
			"error": "options must be a dictionary with only documented keys",
			"diagnostic": {"received_type": type_string(typeof(p_options))},
		}
	var raw: Dictionary = p_options
	for key in raw:
		var known := VALIDATOR_OPTION_KEYS.has(key)
		if not known:
			for progress_key in CourseProgress.OPTION_KEYS:
				if key == progress_key:
					known = true
					break
		if not known:
			return {
				"ok": false,
				"code": Refusal.BAD_OPTIONS,
				"error": "unknown option '%s'" % str(key),
				"diagnostic": {
					"unknown_key": str(key),
					"allowed_keys": VALIDATOR_OPTION_KEYS.duplicate(),
				},
			}

	var envelope := DEFAULT_CAR_ENVELOPE_M.duplicate(true)
	if raw.has(OPTION_CAR_ENVELOPE_M):
		var envelope_result := _resolve_envelope(raw[OPTION_CAR_ENVELOPE_M])
		if not bool(envelope_result["ok"]):
			return {
				"ok": false,
				"code": Refusal.BAD_OPTIONS,
				"error": str(envelope_result["error"]),
				"diagnostic": envelope_result["diagnostic"],
			}
		envelope = envelope_result["envelope"]

	var margin := DEFAULT_CLEARANCE_MARGIN_M
	if raw.has(OPTION_CLEARANCE_MARGIN_M):
		var margin_result := _resolve_non_negative_number(
			raw[OPTION_CLEARANCE_MARGIN_M], OPTION_CLEARANCE_MARGIN_M
		)
		if not bool(margin_result["ok"]):
			return {
				"ok": false,
				"code": Refusal.BAD_OPTIONS,
				"error": str(margin_result["error"]),
				"diagnostic": margin_result["diagnostic"],
			}
		margin = float(margin_result["value"])

	var runoff := DEFAULT_REQUIRED_RUNOFF_AFTER_FINISH_M
	if raw.has(OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M):
		var runoff_result := _resolve_non_negative_number(
			raw[OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M],
			OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M
		)
		if not bool(runoff_result["ok"]):
			return {
				"ok": false,
				"code": Refusal.BAD_OPTIONS,
				"error": str(runoff_result["error"]),
				"diagnostic": runoff_result["diagnostic"],
			}
		runoff = float(runoff_result["value"])

	var progress_options := {}
	for progress_key in CourseProgress.OPTION_KEYS:
		if raw.has(progress_key):
			progress_options[progress_key] = raw[progress_key]

	return {
		"ok": true,
		"options": {
			OPTION_CAR_ENVELOPE_M: envelope,
			OPTION_CLEARANCE_MARGIN_M: margin,
			OPTION_REQUIRED_RUNOFF_AFTER_FINISH_M: runoff,
			"progress_options": progress_options,
		},
	}


static func _resolve_envelope(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_DICTIONARY:
		return {
			"ok": false,
			"error": "car_envelope_m must be a dictionary with length, width and height",
			"diagnostic": {"received_type": type_string(typeof(p_value))},
		}
	var raw: Dictionary = p_value
	for key in raw:
		if not ENVELOPE_KEYS.has(key):
			return {
				"ok": false,
				"error": "car_envelope_m has unknown key '%s'" % str(key),
				"diagnostic": {
					"unknown_key": str(key),
					"allowed_keys": ENVELOPE_KEYS.duplicate(),
				},
			}
	var envelope := DEFAULT_CAR_ENVELOPE_M.duplicate(true)
	for key in ENVELOPE_KEYS:
		if not raw.has(key):
			continue
		var value: Variant = raw[key]
		if not _is_number(value):
			return {
				"ok": false,
				"error": "car_envelope_m.%s is not numeric" % key,
				"diagnostic": {"key": key, "received": str(value)},
			}
		var number := float(value)
		if not is_finite(number) or number <= 0.0:
			return {
				"ok": false,
				"error": "car_envelope_m.%s must be positive and finite" % key,
				"diagnostic": {"key": key, "value": number},
			}
		envelope[key] = number
	return {"ok": true, "envelope": envelope}


static func _resolve_non_negative_number(p_value: Variant, p_label: String) -> Dictionary:
	if not _is_number(p_value):
		return {
			"ok": false,
			"error": "%s is not numeric" % p_label,
			"diagnostic": {"received": str(p_value)},
		}
	var value := float(p_value)
	if not is_finite(value):
		return {
			"ok": false,
			"error": "%s is not finite" % p_label,
			"diagnostic": {"value": value},
		}
	if value < MIN_NON_NEGATIVE_OPTION_M:
		return {
			"ok": false,
			"error": "%s must not be negative" % p_label,
			"diagnostic": {"value": value},
		}
	return {"ok": true, "value": value}


# --- Table and station checks --------------------------------------------------


static func _check_stations(p_table: RoadTransportFrame.FrameTable) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_STATIONS, POLICY_STATIONS)
	var frames := p_table.frames

	if p_table.schema != FRAME_TABLE_SCHEMA:
		return _contract_failure(
			contract,
			Refusal.TABLE_INCONSISTENT,
			"frame table schema is not the road frame table schema",
			{"schema": p_table.schema, "expected_schema": FRAME_TABLE_SCHEMA}
		)
	if not is_finite(p_table.total_length_m) or p_table.total_length_m <= 0.0:
		return _contract_failure(
			contract,
			Refusal.TABLE_INCONSISTENT,
			"frame table total length is not positive and finite",
			{"total_length_m": p_table.total_length_m}
		)
	if not is_finite(p_table.sample_spacing_m) or p_table.sample_spacing_m <= 0.0:
		return _contract_failure(
			contract,
			Refusal.TABLE_INCONSISTENT,
			"frame table sample spacing is not positive and finite",
			{"sample_spacing_m": p_table.sample_spacing_m}
		)
	if p_table.frame_count != frames.size():
		return _contract_failure(
			contract,
			Refusal.TABLE_INCONSISTENT,
			"frame table frame count does not match its frame array",
			{
				"frame_count_property": p_table.frame_count,
				"frame_array_size": frames.size(),
			}
		)
	if p_table.frame_count < 2:
		return _contract_failure(
			contract,
			Refusal.TOO_FEW_FRAMES,
			"course validation needs at least a start and an end frame",
			{"frame_count": p_table.frame_count}
		)

	var previous_station := -INF
	for index in range(frames.size()):
		if typeof(frames[index]) != TYPE_DICTIONARY:
			return _contract_failure(
				contract,
				Refusal.BAD_FRAME,
				"frame is not a dictionary",
				{"frame_index": index, "received_type": type_string(typeof(frames[index]))}
			)
		var frame: Dictionary = frames[index]
		for key in FRAME_REQUIRED_KEYS:
			if not frame.has(key):
				return _contract_failure(
					contract,
					Refusal.BAD_FRAME,
					"frame is missing required key '%s'" % str(key),
					{"frame_index": index, "missing_key": str(key)}
				)
		if typeof(frame["index"]) != TYPE_INT or int(frame["index"]) != index:
			return _contract_failure(
				contract,
				Refusal.BAD_FRAME,
				"frame index does not match its ordered position",
				{"frame_index": index, "recorded_index": frame["index"]}
			)
		if not _is_number(frame["s"]):
			return _contract_failure(
				contract,
				Refusal.BAD_FRAME,
				"frame station is not numeric",
				{"frame_index": index, "received": str(frame["s"])}
			)
		var station := float(frame["s"])
		if not is_finite(station):
			return _contract_failure(
				contract,
				Refusal.NONFINITE_DERIVED_STATE,
				"frame station is nonfinite",
				{"frame_index": index}
			)
		if station <= previous_station:
			contract.add_finding(
				FINDING_STATION_NONMONOTONIC,
				"frame stations are not strictly increasing",
				{
					"frame_index": index,
					"previous_s": previous_station,
					"station_s": station,
				}
			)
			return _contract_failure(
				contract,
				Refusal.NONMONOTONIC_STATIONS,
				"frame stations are not strictly increasing",
				{
					"frame_index": index,
					"previous_s": previous_station,
					"station_s": station,
				}
			)
		previous_station = station

		if typeof(frame["position"]) != TYPE_VECTOR3:
			return _contract_failure(
				contract,
				Refusal.BAD_FRAME,
				"frame position is not a Vector3",
				{"frame_index": index, "received_type": type_string(typeof(frame["position"]))}
			)
		if not _finite_vector3(frame["position"]):
			return _contract_failure(
				contract,
				Refusal.NONFINITE_DERIVED_STATE,
				"frame position is nonfinite",
				{"frame_index": index}
			)
		for key in ["forward", "right", "up"]:
			if typeof(frame[key]) != TYPE_VECTOR3:
				return _contract_failure(
					contract,
					Refusal.BAD_FRAME,
					"frame %s is not a Vector3" % key,
					{"frame_index": index, "received_type": type_string(typeof(frame[key]))}
				)
			if not _finite_vector3(frame[key]):
				return _contract_failure(
					contract,
					Refusal.NONFINITE_DERIVED_STATE,
					"frame %s is nonfinite" % key,
					{"frame_index": index}
				)
		var axis_error := _frame_axis_error(frame)
		if axis_error > FRAME_AXIS_TOLERANCE:
			return _contract_failure(
				contract,
				Refusal.BAD_FRAME,
				"frame axes are not a coherent right-handed unit frame",
				{
					"frame_index": index,
					"axis_error": axis_error,
					"tolerance": FRAME_AXIS_TOLERANCE,
				}
			)
		if not _is_number(frame["width_m"]):
			return _contract_failure(
				contract,
				Refusal.BAD_FRAME,
				"frame width_m is not numeric",
				{"frame_index": index, "received": str(frame["width_m"])}
			)
		var width := float(frame["width_m"])
		if not is_finite(width) or width <= 0.0:
			return _contract_failure(
				contract,
				Refusal.BAD_FRAME,
				"frame width_m is not positive and finite",
				{"frame_index": index, "width_m": width}
			)
		for key in ["bank_deg", "grade_dy_ds"]:
			if not _is_number(frame[key]):
				return _contract_failure(
					contract,
					Refusal.BAD_FRAME,
					"frame %s is not numeric" % key,
					{"frame_index": index, "received": str(frame[key])}
				)
			if not is_finite(float(frame[key])):
				return _contract_failure(
					contract,
					Refusal.NONFINITE_DERIVED_STATE,
					"frame %s is nonfinite" % key,
					{"frame_index": index}
				)
		for key in ["section_id", "surface_id", "sample_role"]:
			if typeof(frame[key]) != TYPE_STRING:
				return _contract_failure(
					contract,
					Refusal.BAD_FRAME,
					"frame %s is not a string" % key,
					{"frame_index": index, "received_type": type_string(typeof(frame[key]))}
				)
			if str(frame[key]).strip_edges().is_empty():
				return _contract_failure(
					contract,
					Refusal.BAD_FRAME,
					"frame %s is empty" % key,
					{"frame_index": index, "key": key}
				)

	var first_station := float((frames[0] as Dictionary)["s"])
	var last_station := float((frames[frames.size() - 1] as Dictionary)["s"])
	if absf(first_station) > STATION_ENDPOINT_TOLERANCE_M:
		contract.add_finding(
			FINDING_STATION_ENDPOINT,
			"frame table does not start at station 0",
			{"first_s": first_station}
		)
		return _contract_failure(
			contract,
			Refusal.TABLE_INCONSISTENT,
			"frame table does not start at station 0",
			{"first_s": first_station}
		)
	if absf(last_station - p_table.total_length_m) > STATION_ENDPOINT_TOLERANCE_M:
		contract.add_finding(
			FINDING_STATION_ENDPOINT,
			"frame table does not end at total length",
			{"last_s": last_station, "total_length_m": p_table.total_length_m}
		)
		return _contract_failure(
			contract,
			Refusal.TABLE_INCONSISTENT,
			"frame table does not end at total length",
			{
				"last_s": last_station,
				"total_length_m": p_table.total_length_m,
			}
		)

	contract.measure("frame_count", frames.size())
	contract.measure("first_s", first_station)
	contract.measure("last_s", last_station)
	contract.measure("total_length_m", p_table.total_length_m)
	return {"ok": true, "contract": contract, "refusal": {}}


# --- Seam closure ---------------------------------------------------------------


static func _check_seam_closure(p_table: RoadTransportFrame.FrameTable) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_SEAM_CLOSURE, POLICY_SEAM_CLOSURE)
	if not p_table.closed:
		contract.measure("closed", false)
		return {"ok": true, "contract": contract, "refusal": {}}

	var frames := p_table.frames
	var seam: Dictionary = p_table.closed_seam
	if seam.is_empty():
		return _contract_failure(
			contract,
			Refusal.CLOSED_SEAM_MISMATCH,
			"closed frame table carries no closed seam record",
			{"course_id": p_table.course_id}
		)
	if int(seam.get("start_index", -1)) != 0 \
			or int(seam.get("end_index", -1)) != frames.size() - 1:
		contract.add_finding(
			FINDING_SEAM_RECORD,
			"closed seam indices do not identify the first and last frames",
			{
				"start_index": int(seam.get("start_index", -1)),
				"end_index": int(seam.get("end_index", -1)),
				"frame_count": frames.size(),
			}
		)
		return _contract_failure(
			contract,
			Refusal.CLOSED_SEAM_MISMATCH,
			"closed seam indices do not identify the first and last frames",
			{
				"start_index": int(seam.get("start_index", -1)),
				"end_index": int(seam.get("end_index", -1)),
				"frame_count": frames.size(),
			}
		)
	if absf(float(seam.get("start_s", -1.0))) > STATION_ENDPOINT_TOLERANCE_M \
			or absf(float(seam.get("end_s", -1.0)) - p_table.total_length_m) \
			> STATION_ENDPOINT_TOLERANCE_M:
		contract.add_finding(
			FINDING_SEAM_RECORD,
			"closed seam stations are not 0 and the total length",
			{
				"start_s": float(seam.get("start_s", -1.0)),
				"end_s": float(seam.get("end_s", -1.0)),
				"total_length_m": p_table.total_length_m,
			}
		)
		return _contract_failure(
			contract,
			Refusal.CLOSED_SEAM_MISMATCH,
			"closed seam stations are not 0 and the total length",
			{
				"start_s": float(seam.get("start_s", -1.0)),
				"end_s": float(seam.get("end_s", -1.0)),
				"total_length_m": p_table.total_length_m,
			}
		)

	var first: Dictionary = frames[0]
	var last: Dictionary = frames[frames.size() - 1]
	var position_error: float = (first["position"] as Vector3).distance_to(
		last["position"] as Vector3
	)
	var tangent_error := _angle_between(
		first["forward"] as Vector3, last["forward"] as Vector3
	)
	var width_error := absf(float(first["width_m"]) - float(last["width_m"]))
	var bank_error := absf(float(first["bank_deg"]) - float(last["bank_deg"]))
	contract.measure("position_error_m", position_error)
	contract.measure("tangent_error_rad", tangent_error)
	contract.measure("width_error_m", width_error)
	contract.measure("bank_error_deg", bank_error)
	contract.measure("position_tolerance_m", SEAM_POSITION_TOLERANCE_M)
	contract.measure("tangent_tolerance_rad", SEAM_TANGENT_TOLERANCE_RAD)

	if not is_finite(position_error) or position_error > SEAM_POSITION_TOLERANCE_M:
		contract.add_finding(
			FINDING_SEAM_POSITION,
			"closed seam positions do not coincide within the transport tolerance",
			{
				"position_error_m": position_error,
				"tolerance_m": SEAM_POSITION_TOLERANCE_M,
			}
		)
	if not is_finite(tangent_error) or tangent_error > SEAM_TANGENT_TOLERANCE_RAD:
		contract.add_finding(
			FINDING_SEAM_TANGENT,
			"closed seam tangents do not coincide within the transport tolerance",
			{
				"tangent_error_rad": tangent_error,
				"tolerance_rad": SEAM_TANGENT_TOLERANCE_RAD,
			}
		)
	if not is_finite(width_error) or width_error > SEAM_WIDTH_TOLERANCE_M:
		contract.add_finding(
			FINDING_SEAM_WIDTH,
			"closed seam widths do not agree within the transport tolerance",
			{
				"width_error_m": width_error,
				"tolerance_m": SEAM_WIDTH_TOLERANCE_M,
			}
		)
	if not is_finite(bank_error) or bank_error > SEAM_BANK_TOLERANCE_DEG:
		contract.add_finding(
			FINDING_SEAM_BANK,
			"closed seam banks do not agree within the transport tolerance",
			{
				"bank_error_deg": bank_error,
				"tolerance_deg": SEAM_BANK_TOLERANCE_DEG,
			}
		)
	if not contract.passed:
		return _contract_failure(
			contract,
			Refusal.CLOSED_SEAM_MISMATCH,
			"closed seam does not satisfy the transport closure tolerances",
			{
				"position_error_m": position_error,
				"tangent_error_rad": tangent_error,
				"width_error_m": width_error,
				"bank_error_deg": bank_error,
			}
		)
	return {"ok": true, "contract": contract, "refusal": {}}


# --- Clearance ------------------------------------------------------------------


static func _check_road_clearance(p_table: RoadTransportFrame.FrameTable, p_options: Dictionary) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_ROAD_CLEARANCE, POLICY_ROAD_CLEARANCE)
	var envelope: Dictionary = p_options[OPTION_CAR_ENVELOPE_M]
	var margin := float(p_options[OPTION_CLEARANCE_MARGIN_M])
	var car_half_width := float(envelope["width"]) * 0.5
	var required_half_width := car_half_width + margin
	contract.measure("car_envelope_width_m", float(envelope["width"]))
	contract.measure("car_half_width_m", car_half_width)
	contract.measure("clearance_margin_m", margin)
	contract.measure("required_half_width_m", required_half_width)

	var frames := p_table.frames
	var minimum_clearance := INF
	var worst_frame_index := -1
	for index in range(frames.size()):
		var frame: Dictionary = frames[index]
		var half_width := float(frame["width_m"]) * 0.5
		var clearance := half_width - car_half_width
		if clearance < minimum_clearance:
			minimum_clearance = clearance
			worst_frame_index = index
		if clearance < margin - CLEARANCE_TOLERANCE_M:
			contract.add_finding(
				FINDING_ROAD_NARROW,
				"road width leaves less than the documented clearance margin around the car envelope",
				{
					"frame_index": index,
					"station_s": float(frame["s"]),
					"width_m": float(frame["width_m"]),
					"half_width_m": half_width,
					"required_half_width_m": required_half_width,
					"clearance_margin_m": clearance,
					"required_margin_m": margin,
				}
			)
			return _contract_failure(
				contract,
				Refusal.NARROW_ROAD,
				"road width leaves less than the documented clearance margin around the car envelope",
				{
					"frame_index": index,
					"station_s": float(frame["s"]),
					"width_m": float(frame["width_m"]),
					"required_width_m": required_half_width * 2.0,
					"clearance_margin_m": clearance,
					"required_margin_m": margin,
				}
			)
	contract.measure("minimum_edge_clearance_m", minimum_clearance)
	contract.measure("worst_frame_index", worst_frame_index)
	return {"ok": true, "contract": contract, "refusal": {}}


static func _check_overhead_clearance(p_table: RoadTransportFrame.FrameTable, p_options: Dictionary) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_OVERHEAD_CLEARANCE, POLICY_OVERHEAD_CLEARANCE)
	var envelope: Dictionary = p_options[OPTION_CAR_ENVELOPE_M]
	var height := float(envelope["height"])
	contract.measure("car_envelope_height_m", height)
	if not is_finite(height) or height <= 0.0:
		return _contract_failure(
			contract,
			Refusal.OVERHEAD_CLEARANCE_VIOLATION,
			"car envelope height is not positive and finite",
			{"height_m": height}
		)

	var length := float(envelope["length"])
	var width := float(envelope["width"])
	var frames := p_table.frames
	var minimum_up_y := INF
	var worst_frame_index := -1
	for index in range(frames.size()):
		var frame: Dictionary = frames[index]
		var up: Vector3 = frame["up"]
		var position: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		var forward: Vector3 = frame["forward"]
		if up.y < minimum_up_y:
			minimum_up_y = up.y
			worst_frame_index = index
		if up.y < OVERHEAD_MIN_UP_Y:
			contract.add_finding(
				FINDING_OVERHEAD_UP,
				"frame up vector points downward, inverting the car and its overhead envelope",
				{
					"frame_index": index,
					"station_s": float(frame["s"]),
					"up_y": up.y,
					"minimum_up_y": OVERHEAD_MIN_UP_Y,
				}
			)
			return _contract_failure(
				contract,
				Refusal.OVERHEAD_CLEARANCE_VIOLATION,
				"frame up vector points downward, inverting the car and its overhead envelope",
				{
					"frame_index": index,
					"station_s": float(frame["s"]),
					"up_y": up.y,
					"minimum_up_y": OVERHEAD_MIN_UP_Y,
				}
			)
		# Walk the envelope box corners: every top corner must stay above its
		# bottom corner along the frame up vector, and every derived point must
		# remain finite. This is the only overhead statement the table supports;
		# actual tunnels, bridges and scenery are reported as unchecked.
		for lateral_index in range(2):
			var lateral := (1.0 if lateral_index == 1 else -1.0) * width * 0.5
			for longitudinal_index in range(2):
				var longitudinal := (
					1.0 if longitudinal_index == 1 else -1.0
				) * length * 0.5
				var bottom := (
					position
					+ right * lateral
					+ forward * longitudinal
				)
				var top := bottom + up * height
				if not _finite_vector3(bottom) or not _finite_vector3(top):
					contract.add_finding(
						FINDING_OVERHEAD_ENVELOPE,
						"an envelope box corner is nonfinite",
						{"frame_index": index}
					)
					return _contract_failure(
						contract,
						Refusal.OVERHEAD_CLEARANCE_VIOLATION,
						"an envelope box corner is nonfinite",
						{"frame_index": index}
					)
				if (top - bottom).dot(up) <= 0.0:
					contract.add_finding(
						FINDING_OVERHEAD_ENVELOPE,
						"the envelope box top is not above its bottom along the road up vector",
						{
							"frame_index": index,
							"station_s": float(frame["s"]),
							"height_m": height,
						}
					)
					return _contract_failure(
						contract,
						Refusal.OVERHEAD_CLEARANCE_VIOLATION,
						"the envelope box top is not above its bottom along the road up vector",
						{
							"frame_index": index,
							"station_s": float(frame["s"]),
							"height_m": height,
						}
					)
	contract.measure("minimum_up_y", minimum_up_y)
	contract.measure("worst_frame_index", worst_frame_index)
	return {"ok": true, "contract": contract, "refusal": {}}


# --- Bake integrity --------------------------------------------------------------


static func _check_bake_integrity(
	p_table: RoadTransportFrame.FrameTable,
	p_bake: RoadStripBaker.Bake
) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_BAKE_INTEGRITY, POLICY_BAKE_INTEGRITY)
	if p_bake.schema != BAKE_SCHEMA:
		return _contract_failure(
			contract,
			Refusal.BAD_BAKE,
			"bake schema is not the road strip bake schema",
			{"schema": p_bake.schema, "expected_schema": BAKE_SCHEMA}
		)
	if p_bake.course_id != p_table.course_id or p_bake.revision != p_table.revision:
		contract.add_finding(
			FINDING_BAKE_IDENTITY,
			"bake course identity does not match the frame table",
			{
				"bake_course_id": p_bake.course_id,
				"table_course_id": p_table.course_id,
				"bake_revision": p_bake.revision,
				"table_revision": p_table.revision,
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_MISMATCH,
			"bake course identity does not match the frame table",
			{
				"bake_course_id": p_bake.course_id,
				"table_course_id": p_table.course_id,
				"bake_revision": p_bake.revision,
				"table_revision": p_table.revision,
			}
		)
	if p_bake.closed != p_table.closed:
		contract.add_finding(
			FINDING_BAKE_IDENTITY,
			"bake closed flag does not match the frame table",
			{"bake_closed": p_bake.closed, "table_closed": p_table.closed}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_MISMATCH,
			"bake closed flag does not match the frame table",
			{"bake_closed": p_bake.closed, "table_closed": p_table.closed}
		)

	var frames := p_table.frames
	var expected_rows := frames.size() if not p_table.closed else frames.size() - 1
	var expected_segments := expected_rows if p_table.closed else frames.size() - 1
	if p_bake.frame_count != expected_rows:
		contract.add_finding(
			FINDING_BAKE_IDENTITY,
			"bake frame count does not match the table row count",
			{
				"bake_frame_count": p_bake.frame_count,
				"expected_rows": expected_rows,
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_MISMATCH,
			"bake frame count does not match the table row count",
			{
				"bake_frame_count": p_bake.frame_count,
				"expected_rows": expected_rows,
			}
		)
	if p_bake.segment_count != expected_segments:
		contract.add_finding(
			FINDING_BAKE_COVERAGE,
			"bake segment count does not match the table segment count",
			{
				"bake_segment_count": p_bake.segment_count,
				"expected_segments": expected_segments,
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_MISMATCH,
			"bake segment count does not match the table segment count",
			{
				"bake_segment_count": p_bake.segment_count,
				"expected_segments": expected_segments,
			}
		)
	if p_table.closed and p_bake.source_frame_count != frames.size():
		contract.add_finding(
			FINDING_BAKE_IDENTITY,
			"closed bake source frame count does not match the table",
			{
				"source_frame_count": p_bake.source_frame_count,
				"table_frame_count": frames.size(),
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_MISMATCH,
			"closed bake source frame count does not match the table",
			{
				"source_frame_count": p_bake.source_frame_count,
				"table_frame_count": frames.size(),
			}
		)

	var max_segments := p_bake.max_segments_per_chunk
	if max_segments < 1 or max_segments > RoadStripBaker.MAX_SEGMENTS_PER_CHUNK_LIMIT:
		contract.add_finding(
			FINDING_BAKE_COVERAGE,
			"bake chunk size is outside the supported range",
			{
				"max_segments_per_chunk": max_segments,
				"maximum": RoadStripBaker.MAX_SEGMENTS_PER_CHUNK_LIMIT,
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_INCONSISTENT,
			"bake chunk size is outside the supported range",
			{
				"max_segments_per_chunk": max_segments,
				"maximum": RoadStripBaker.MAX_SEGMENTS_PER_CHUNK_LIMIT,
			}
		)

	var expected_chunks := ceili(float(expected_segments) / float(max_segments))
	if p_bake.chunk_count != expected_chunks:
		contract.add_finding(
			FINDING_BAKE_COVERAGE,
			"bake chunk count does not partition the segments at the recorded chunk size",
			{
				"chunk_count": p_bake.chunk_count,
				"expected_chunks": expected_chunks,
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_INCONSISTENT,
			"bake chunk count does not partition the segments at the recorded chunk size",
			{
				"chunk_count": p_bake.chunk_count,
				"expected_chunks": expected_chunks,
			}
		)

	var chunks := p_bake.chunks
	var global_segments: Array = []
	var baked_vertex_total := 0
	var collision_triangle_total := 0
	for chunk_index in range(chunks.size()):
		if typeof(chunks[chunk_index]) != TYPE_OBJECT \
				or not (chunks[chunk_index] is RoadStripBaker.Chunk):
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"bake chunk is not a RoadStripBaker.Chunk",
				{"chunk_index": chunk_index}
			)
		var chunk: RoadStripBaker.Chunk = chunks[chunk_index]
		if chunk.closed != p_table.closed:
			contract.add_finding(
				FINDING_BAKE_IDENTITY,
				"chunk closed flag does not match the table",
				{"chunk_index": chunk_index, "chunk_closed": chunk.closed}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk closed flag does not match the table",
				{"chunk_index": chunk_index, "chunk_closed": chunk.closed}
			)
		var first_segment := chunk_index * max_segments
		var segment_count_here := mini(
			max_segments, expected_segments - first_segment
		)
		if chunk.first_frame_index != first_segment:
			contract.add_finding(
				FINDING_BAKE_COVERAGE,
				"chunk does not start at its expected segment",
				{
					"chunk_index": chunk_index,
					"first_frame_index": chunk.first_frame_index,
					"expected_first_segment": first_segment,
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk does not start at its expected segment",
				{
					"chunk_index": chunk_index,
					"first_frame_index": chunk.first_frame_index,
					"expected_first_segment": first_segment,
				}
			)
		if chunk.segment_count != segment_count_here:
			contract.add_finding(
				FINDING_BAKE_COVERAGE,
				"chunk segment count does not cover its share of the table",
				{
					"chunk_index": chunk_index,
					"segment_count": chunk.segment_count,
					"expected": segment_count_here,
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk segment count does not cover its share of the table",
				{
					"chunk_index": chunk_index,
					"segment_count": chunk.segment_count,
					"expected": segment_count_here,
				}
			)
		var records := chunk.segments()
		if records.size() != segment_count_here:
			contract.add_finding(
				FINDING_BAKE_COVERAGE,
				"chunk segment records do not match its segment count",
				{
					"chunk_index": chunk_index,
					"records": records.size(),
					"expected": segment_count_here,
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk segment records do not match its segment count",
				{
					"chunk_index": chunk_index,
					"records": records.size(),
					"expected": segment_count_here,
				}
			)
		for record in records:
			global_segments.append(record)

		var mesh := chunk.mesh
		if mesh == null or mesh.get_surface_count() < 1:
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk has no ArrayMesh surface",
				{"chunk_index": chunk_index}
			)
		var arrays: Array = mesh.surface_get_arrays(0)
		if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk mesh has no vertex surface arrays",
				{"chunk_index": chunk_index}
			)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if vertices.size() != chunk.vertex_count():
			contract.add_finding(
				FINDING_BAKE_GEOMETRY,
				"chunk mesh vertex count does not match the laid-out row count",
				{
					"chunk_index": chunk_index,
					"vertices": vertices.size(),
					"expected": chunk.vertex_count(),
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk mesh vertex count does not match the laid-out row count",
				{
					"chunk_index": chunk_index,
					"vertices": vertices.size(),
					"expected": chunk.vertex_count(),
				}
			)
		if indices.size() != chunk.triangle_count() * 3:
			contract.add_finding(
				FINDING_BAKE_GEOMETRY,
				"chunk mesh index count does not match twice the triangle count",
				{
					"chunk_index": chunk_index,
					"indices": indices.size(),
					"expected": chunk.triangle_count() * 3,
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk mesh index count does not match twice the triangle count",
				{
					"chunk_index": chunk_index,
					"indices": indices.size(),
					"expected": chunk.triangle_count() * 3,
				}
			)
		baked_vertex_total += vertices.size()

		for offset in range(segment_count_here + 1):
			var frame_index := (
				(first_segment + offset) % expected_rows
				if p_table.closed
				else first_segment + offset
			)
			var frame: Dictionary = frames[frame_index]
			var position: Vector3 = frame["position"]
			var right: Vector3 = frame["right"]
			var up: Vector3 = frame["up"]
			var half_width := float(frame["width_m"]) * 0.5
			var left := position - right * half_width
			var right_edge := position + right * half_width
			var vertex_base := offset * 2
			if (vertices[vertex_base] as Vector3).distance_to(left) \
					> BAKE_VERTEX_TOLERANCE_M \
					or (vertices[vertex_base + 1] as Vector3).distance_to(right_edge) \
					> BAKE_VERTEX_TOLERANCE_M:
				contract.add_finding(
					FINDING_BAKE_GEOMETRY,
					"baked row vertices do not match the frame position, right and width",
					{
						"chunk_index": chunk_index,
						"row_offset": offset,
						"frame_index": frame_index,
						"left_error_m": (vertices[vertex_base] as Vector3).distance_to(left),
						"right_error_m": (vertices[vertex_base + 1] as Vector3).distance_to(right_edge),
						"tolerance_m": BAKE_VERTEX_TOLERANCE_M,
					}
				)
				return _contract_failure(
					contract,
					Refusal.BAKE_INCONSISTENT,
					"baked row vertices do not match the frame position, right and width",
					{
						"chunk_index": chunk_index,
						"row_offset": offset,
						"frame_index": frame_index,
						"tolerance_m": BAKE_VERTEX_TOLERANCE_M,
					}
				)
			if normals[vertex_base].distance_to(up) > BAKE_NORMAL_TOLERANCE \
					or normals[vertex_base + 1].distance_to(up) > BAKE_NORMAL_TOLERANCE:
				contract.add_finding(
					FINDING_BAKE_GEOMETRY,
					"baked row normals do not match the frame up vector",
					{
						"chunk_index": chunk_index,
						"row_offset": offset,
						"frame_index": frame_index,
					}
				)
				return _contract_failure(
					contract,
					Refusal.BAKE_INCONSISTENT,
					"baked row normals do not match the frame up vector",
					{
						"chunk_index": chunk_index,
						"row_offset": offset,
						"frame_index": frame_index,
					}
				)
			if absf(uvs[vertex_base].x - RoadStripBaker.UV_LEFT) > BAKE_UV_TOLERANCE \
					or absf(uvs[vertex_base + 1].x - RoadStripBaker.UV_RIGHT) \
					> BAKE_UV_TOLERANCE \
					or absf(uvs[vertex_base].y - float(frame["s"])) > BAKE_UV_TOLERANCE \
					or absf(uvs[vertex_base + 1].y - float(frame["s"])) \
					> BAKE_UV_TOLERANCE:
				contract.add_finding(
					FINDING_BAKE_GEOMETRY,
					"baked row UVs do not match the documented lateral/station policy",
					{
						"chunk_index": chunk_index,
						"row_offset": offset,
						"frame_index": frame_index,
					}
				)
				return _contract_failure(
					contract,
					Refusal.BAKE_INCONSISTENT,
					"baked row UVs do not match the documented lateral/station policy",
					{
						"chunk_index": chunk_index,
						"row_offset": offset,
						"frame_index": frame_index,
					}
				)

		var shape := chunk.shape
		if shape == null:
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"chunk has no ConcavePolygonShape3D",
				{"chunk_index": chunk_index}
			)
		var faces := shape.get_faces()
		if faces.size() != chunk.collision_triangle_count() * 3:
			contract.add_finding(
				FINDING_BAKE_GEOMETRY,
				"collision face soup does not match the recorded collision triangle count",
				{
					"chunk_index": chunk_index,
					"faces": faces.size(),
					"expected": chunk.collision_triangle_count() * 3,
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"collision face soup does not match the recorded collision triangle count",
				{
					"chunk_index": chunk_index,
					"faces": faces.size(),
					"expected": chunk.collision_triangle_count() * 3,
				}
			)
		collision_triangle_total += chunk.collision_triangle_count()

	if global_segments.size() != expected_segments:
		contract.add_finding(
			FINDING_BAKE_COVERAGE,
			"bake does not hold exactly one record per table segment",
			{
				"records": global_segments.size(),
				"expected_segments": expected_segments,
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAKE_INCONSISTENT,
			"bake does not hold exactly one record per table segment",
			{
				"records": global_segments.size(),
				"expected_segments": expected_segments,
			}
		)

	for index in range(expected_segments):
		var record: Dictionary = global_segments[index]
		var start_frame := index
		var end_frame := index + 1
		var s_end := float(frames[index + 1]["s"])
		if p_table.closed:
			end_frame = (index + 1) % expected_rows
			s_end = (
				p_table.total_length_m
				if index + 1 >= expected_rows
				else float(frames[index + 1]["s"])
			)
		if int(record["segment_index"]) != index \
				or int(record["start_frame_index"]) != start_frame \
				or int(record["end_frame_index"]) != end_frame:
			contract.add_finding(
				FINDING_BAKE_METADATA,
				"baked segment record does not identify its ordered table segment",
				{
					"segment_index": index,
					"record_segment_index": record["segment_index"],
					"record_start_frame": record["start_frame_index"],
					"record_end_frame": record["end_frame_index"],
					"expected_end_frame": end_frame,
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"baked segment record does not identify its ordered table segment",
				{"segment_index": index}
			)
		if absf(float(record["s_start"]) - float(frames[start_frame]["s"])) \
				> STATION_ENDPOINT_TOLERANCE_M \
				or absf(float(record["s_end"]) - s_end) > STATION_ENDPOINT_TOLERANCE_M:
			contract.add_finding(
				FINDING_BAKE_METADATA,
				"baked segment station interval does not match the frames",
				{
					"segment_index": index,
					"record_s_start": record["s_start"],
					"record_s_end": record["s_end"],
					"frame_s_start": float(frames[start_frame]["s"]),
					"frame_s_end": s_end,
				}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"baked segment station interval does not match the frames",
				{"segment_index": index}
			)
		if str(record["section_id"]) != str(frames[start_frame]["section_id"]) \
				or str(record["surface_id"]) != str(frames[start_frame]["surface_id"]):
			contract.add_finding(
				FINDING_BAKE_METADATA,
				"baked segment metadata does not match its preceding frame",
				{"segment_index": index}
			)
			return _contract_failure(
				contract,
				Refusal.BAKE_INCONSISTENT,
				"baked segment metadata does not match its preceding frame",
				{"segment_index": index}
			)

	contract.measure("chunk_count", p_bake.chunk_count)
	contract.measure("segment_count", expected_segments)
	contract.measure("baked_vertex_count", baked_vertex_total)
	contract.measure("collision_triangle_count", collision_triangle_total)
	return {"ok": true, "contract": contract, "refusal": {}}


# --- Gates, runoff and anchors -----------------------------------------------------


static func _check_gates(
	p_table: RoadTransportFrame.FrameTable,
	p_progress: CourseProgress.Progress
) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_GATES, POLICY_GATES)
	var gates := p_progress.gates
	if gates.size() < 2:
		return _contract_failure(
			contract,
			Refusal.BAD_GATE,
			"course needs at least a start and a finish gate",
			{"gate_count": gates.size()}
		)
	var previous := -INF
	var seen := {}
	for index in range(gates.size()):
		var gate: CourseProgress.Gate = gates[index]
		if gate.station_s <= previous:
			contract.add_finding(
				FINDING_GATE_ORDER,
				"gate stations are not strictly increasing",
				{"gate_index": index, "station_s": gate.station_s, "previous_s": previous}
			)
			return _contract_failure(
				contract,
				Refusal.GATE_ORDER_INVALID,
				"gate stations are not strictly increasing",
				{"gate_index": index, "station_s": gate.station_s, "previous_s": previous}
			)
		if seen.has(gate.station_s):
			contract.add_finding(
				FINDING_GATE_DUPLICATE,
				"gate stations are not unique",
				{"gate_index": index, "station_s": gate.station_s}
			)
			return _contract_failure(
				contract,
				Refusal.DUPLICATE_GATE,
				"gate stations are not unique",
				{"gate_index": index, "station_s": gate.station_s}
			)
		seen[gate.station_s] = true
		previous = gate.station_s
	if absf(float((gates[0] as CourseProgress.Gate).station_s)) \
			> STATION_ENDPOINT_TOLERANCE_M \
			or absf(
				float((gates[gates.size() - 1] as CourseProgress.Gate).station_s)
				- p_progress.lap_length_m
			) > STATION_ENDPOINT_TOLERANCE_M:
		contract.add_finding(
			FINDING_GATE_ENDPOINTS,
			"gates do not start at the start line and end at the course end",
			{
				"first_s": float((gates[0] as CourseProgress.Gate).station_s),
				"last_s": float((gates[gates.size() - 1] as CourseProgress.Gate).station_s),
				"lap_length_m": p_progress.lap_length_m,
			}
		)
		return _contract_failure(
			contract,
			Refusal.BAD_GATE,
			"gates do not start at the start line and end at the course end",
			{
				"first_s": float((gates[0] as CourseProgress.Gate).station_s),
				"last_s": float((gates[gates.size() - 1] as CourseProgress.Gate).station_s),
				"lap_length_m": p_progress.lap_length_m,
			}
		)

	var grid: CourseProgress.StartGrid = p_progress.start_grid
	if grid != null and grid.slot_count > 0:
		var slots := grid.slots
		var first_slot: CourseProgress.GridSlot = slots[0]
		var last_slot: CourseProgress.GridSlot = slots[slots.size() - 1]
		var grid_front_s := (
			maxf(first_slot.station_s, last_slot.station_s)
			+ CourseProgress.CAR_HALF_LENGTH_M
		)
		var grid_back_s := (
			minf(first_slot.station_s, last_slot.station_s)
			- CourseProgress.CAR_HALF_LENGTH_M
		)
		for index in range(gates.size()):
			var gate: CourseProgress.Gate = gates[index]
			if gate.station_s >= grid_back_s and gate.station_s <= grid_front_s:
				contract.add_finding(
					FINDING_GATE_IN_GRID,
					"a checkpoint gate station lies inside the start-grid car span",
					{
						"gate_index": index,
						"gate_station_s": gate.station_s,
						"grid_back_s": grid_back_s,
						"grid_front_s": grid_front_s,
					}
				)
				return _contract_failure(
					contract,
					Refusal.GATE_IN_GRID,
					"a checkpoint gate station lies inside the start-grid car span",
					{
						"gate_index": index,
						"gate_station_s": gate.station_s,
						"grid_back_s": grid_back_s,
						"grid_front_s": grid_front_s,
					}
				)

	var maximum_gap := 0.0
	for index in range(1, gates.size()):
		var gap: float = (
			(gates[index] as CourseProgress.Gate).station_s
			- (gates[index - 1] as CourseProgress.Gate).station_s
		)
		maximum_gap = maxf(maximum_gap, gap)
	contract.measure("gate_count", gates.size())
	contract.measure("first_gate_s", float((gates[0] as CourseProgress.Gate).station_s))
	contract.measure(
		"last_gate_s",
		float((gates[gates.size() - 1] as CourseProgress.Gate).station_s)
	)
	contract.measure("maximum_gate_gap_m", maximum_gap)
	return {"ok": true, "contract": contract, "refusal": {}}


static func _check_runoff(
	p_table: RoadTransportFrame.FrameTable,
	p_progress: CourseProgress.Progress,
	p_required_m: float
) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_RUNOFF, POLICY_RUNOFF)
	var gates := p_progress.gates
	var final_gate_s := float((gates[gates.size() - 1] as CourseProgress.Gate).station_s)
	var extension := maxf(0.0, p_table.total_length_m - final_gate_s)
	var wrapped := p_table.total_length_m if p_table.closed else 0.0
	var available := extension + wrapped
	contract.measure("final_gate_s", final_gate_s)
	contract.measure("table_extension_m", extension)
	contract.measure("closed_loop_wrap_m", wrapped)
	contract.measure("available_runoff_m", available)
	contract.measure("required_runoff_m", p_required_m)
	if available < p_required_m - CLEARANCE_TOLERANCE_M:
		contract.add_finding(
			FINDING_RUNOFF_MISSING,
			"no measurable drivable runoff remains after the final gate",
			{
				"available_runoff_m": available,
				"required_runoff_m": p_required_m,
				"closed": p_table.closed,
			}
		)
		return _contract_failure(
			contract,
			Refusal.RUNOFF_MISSING,
			"no measurable drivable runoff remains after the final gate",
			{
				"available_runoff_m": available,
				"required_runoff_m": p_required_m,
				"closed": p_table.closed,
			}
		)
	return {"ok": true, "contract": contract, "refusal": {}}


static func _check_reset_anchors(
	p_table: RoadTransportFrame.FrameTable,
	p_progress: CourseProgress.Progress
) -> Dictionary:
	var contract := ContractResult.make(CONTRACT_RESET_ANCHORS, POLICY_RESET_ANCHORS)
	var anchors := p_progress.reset_anchors
	if anchors.is_empty():
		return _contract_failure(
			contract,
			Refusal.RESET_ANCHOR_OFF_ROAD,
			"course exposes no reset anchor",
			{}
		)
	var samples := p_progress.progress_samples
	var previous := -INF
	var seen := {}
	var minimum_clearance := INF
	for index in range(anchors.size()):
		var anchor: CourseProgress.ResetAnchor = anchors[index]
		if anchor.station_s <= previous:
			contract.add_finding(
				FINDING_ANCHOR_OFF_ROAD,
				"reset anchors are not strictly increasing",
				{"anchor_index": index, "station_s": anchor.station_s}
			)
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_OFF_ROAD,
				"reset anchors are not strictly increasing",
				{"anchor_index": index, "station_s": anchor.station_s}
			)
		if seen.has(anchor.station_s):
			contract.add_finding(
				FINDING_ANCHOR_OFF_ROAD,
				"reset anchor stations are not unique",
				{"anchor_index": index, "station_s": anchor.station_s}
			)
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_OFF_ROAD,
				"reset anchor stations are not unique",
				{"anchor_index": index, "station_s": anchor.station_s}
			)
		seen[anchor.station_s] = true
		previous = anchor.station_s
		if anchor.station_s < -STATION_ENDPOINT_TOLERANCE_M \
				or anchor.station_s > p_table.total_length_m + STATION_ENDPOINT_TOLERANCE_M:
			contract.add_finding(
				FINDING_ANCHOR_OFF_ROAD,
				"reset anchor station is outside the course",
				{"anchor_index": index, "station_s": anchor.station_s}
			)
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_OFF_ROAD,
				"reset anchor station is outside the course",
				{"anchor_index": index, "station_s": anchor.station_s}
			)
		if absf(anchor.lateral_m) > STATION_ENDPOINT_TOLERANCE_M:
			contract.add_finding(
				FINDING_ANCHOR_OFF_ROAD,
				"reset anchor is not on the road centreline",
				{"anchor_index": index, "lateral_m": anchor.lateral_m}
			)
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_OFF_ROAD,
				"reset anchor is not on the road centreline",
				{"anchor_index": index, "lateral_m": anchor.lateral_m}
			)
		if anchor.edge_clearance_m < CourseProgress.MIN_ANCHOR_EDGE_CLEARANCE_M \
				- STATION_ENDPOINT_TOLERANCE_M:
			contract.add_finding(
				FINDING_ANCHOR_EDGE_CLEARANCE,
				"reset anchor leaves less than the documented edge clearance",
				{
					"anchor_index": index,
					"edge_clearance_m": anchor.edge_clearance_m,
					"minimum_edge_clearance_m": CourseProgress.MIN_ANCHOR_EDGE_CLEARANCE_M,
				}
			)
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_OFF_ROAD,
				"reset anchor leaves less than the documented edge clearance",
				{
					"anchor_index": index,
					"edge_clearance_m": anchor.edge_clearance_m,
					"minimum_edge_clearance_m": CourseProgress.MIN_ANCHOR_EDGE_CLEARANCE_M,
				}
			)
		if anchor.recovery_direction != "backward":
			contract.add_finding(
				FINDING_ANCHOR_RECOVERY_DIRECTION,
				"reset anchor does not provide a backward recovery direction",
				{
					"anchor_index": index,
					"recovery_direction": anchor.recovery_direction,
				}
			)
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_UNRECOVERABLE,
				"reset anchor does not provide a backward recovery direction",
				{
					"anchor_index": index,
					"recovery_direction": anchor.recovery_direction,
				}
			)
		minimum_clearance = minf(minimum_clearance, anchor.edge_clearance_m)
		if anchor.frame_index < 0 or anchor.frame_index >= samples.size():
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_UNRECOVERABLE,
				"reset anchor frame index is outside the frame table",
				{"anchor_index": index, "frame_index": anchor.frame_index}
			)
		var sample: CourseProgress.ProgressSample = samples[anchor.frame_index]
		if (anchor.position as Vector3).distance_to(sample.position) \
				> ANCHOR_POSE_TOLERANCE \
				or (anchor.forward as Vector3).distance_to(sample.forward) \
				> ANCHOR_POSE_TOLERANCE \
				or (anchor.right as Vector3).distance_to(sample.right) \
				> ANCHOR_POSE_TOLERANCE \
				or (anchor.up as Vector3).distance_to(sample.up) \
				> ANCHOR_POSE_TOLERANCE:
			contract.add_finding(
				FINDING_ANCHOR_OFF_ROAD,
				"reset anchor pose does not match its frame on the road",
				{"anchor_index": index, "frame_index": anchor.frame_index}
			)
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_OFF_ROAD,
				"reset anchor pose does not match its frame on the road",
				{"anchor_index": index, "frame_index": anchor.frame_index}
			)
		if absf(anchor.width_m - sample.width_m) > STATION_ENDPOINT_TOLERANCE_M:
			return _contract_failure(
				contract,
				Refusal.RESET_ANCHOR_OFF_ROAD,
				"reset anchor width does not match its frame",
				{"anchor_index": index, "frame_index": anchor.frame_index}
			)
	contract.measure("anchor_count", anchors.size())
	contract.measure("minimum_edge_clearance_m", minimum_clearance)
	return {"ok": true, "contract": contract, "refusal": {}}


# --- Small utilities --------------------------------------------------------------


static func _contract_failure(
	p_contract: ContractResult,
	p_code: int,
	p_error: String,
	p_diagnostic: Dictionary
) -> Dictionary:
	return {
		"ok": false,
		"contract": p_contract,
		"refusal": _refuse(p_code, p_error, p_diagnostic),
	}


static func _fail(p_refusal: Dictionary, p_contracts: Dictionary) -> Dictionary:
	var out := p_refusal.duplicate(true)
	out["diagnostic_contracts"] = _contracts_dictionary(p_contracts)
	return out


static func _contracts_dictionary(p_contracts: Dictionary) -> Dictionary:
	var out := {}
	for contract_id in p_contracts:
		out[str(contract_id)] = (p_contracts[contract_id] as ContractResult).to_dictionary()
	return out


static func _frame_axis_error(p_frame: Dictionary) -> float:
	var forward: Vector3 = p_frame["forward"]
	var right: Vector3 = p_frame["right"]
	var up: Vector3 = p_frame["up"]
	var unit_errors := [
		absf(forward.length() - 1.0),
		absf(right.length() - 1.0),
		absf(up.length() - 1.0),
	]
	var dot_errors := [
		absf(forward.dot(right)),
		absf(forward.dot(up)),
		absf(right.dot(up)),
	]
	var basis_determinant := Basis(right, up, -forward).determinant()
	var determinant_error := absf(basis_determinant - 1.0)
	return maxf(maxf(unit_errors.max(), dot_errors.max()), determinant_error)


static func _angle_between(p_first: Vector3, p_second: Vector3) -> float:
	var dot := clampf(p_first.dot(p_second), -1.0, 1.0)
	return atan2(p_first.cross(p_second).length(), dot)


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)


static func _is_number(p_value: Variant) -> bool:
	return typeof(p_value) == TYPE_FLOAT or typeof(p_value) == TYPE_INT


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"validation": null,
	}
