class_name CourseProgress
extends RefCounted

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")

## Course progress, checkpoint gates, sector boundaries, reset anchors and a
## start-grid ordering derived from one transported road frame table.
##
## This is the M2.2 course-progress slice. It consumes an already built
## `RoadTransportFrame.FrameTable` (`roadstorm.road_frame_table.v1`, open or
## closed) and produces ordered progress samples, ordered unique checkpoint
## gates, a sector partition of the course, ordered on-road reset anchors and a
## deterministic start-grid ordering. It owns no scene, physics, clock, RNG,
## database, socket or file; the same table and options always produce the
## same result.
##
## Progress. One progress sample is emitted per frame, in table order. The
## sample station `s` is the frame station; `progress_m` is `lap_offset_m + s`
## for the first lap (`lap_offset_m = 0`). Stations and progress are strictly
## increasing along the table. A closed table wraps exactly once: the seam
## start is station 0, the seam end is station `total_length_m`, and the
## emitted `wrap_count` is 1. An open table has `wrap_count` 0. The component
## never invents a second lap and never reorders samples.
##
## Gates. Gates are ordered by station and unique by station. They are either
## generated from `gate_spacing_m` (start line, then every spacing, then the
## course end) or taken from an authored `gate_stations_m` list. An authored
## list must start at the start line, end at the course end, be finite, in
## range and strictly increasing; a duplicate station is refused with
## `duplicate_gate` and a non-increasing station with `gate_order_invalid`.
## Gate poses use the nearest frame. Gate spacing/course-quality rules (at
## most 100 m apart, before/after shortcuts, hairpins, jumps and crossings)
## belong to the later course-validation gate (M2.3/M2.7), not to this pure
## progress slice.
##
## Sectors. `sector_count` equal-length sectors partition the course:
## boundary k is `k * total_length_m / sector_count`, sector k owns
## `[boundary_k, boundary_{k+1})`, and the last sector ends at the course end.
## For a closed table the first and last boundaries are the same physical
## seam line at stations 0 and `total_length_m`; they still partition exactly
## one lap.
##
## Reset anchors. Anchors are generated every `reset_anchor_spacing_m`,
## snapped to the nearest frame and deduplicated by frame, so they are ordered
## and unique. Each anchor is on the road centreline (`lateral_m = 0`) with a
## documented edge clearance, a valid transported pose and a backward recovery
## direction. The component does not move a car; it only emits legal anchor
## candidates. Runtime occupancy checks and the actual recovery search are
## later slices.
##
## Start grid. The grid is `grid_columns` by `grid_rows`, column-centre
## spacing `grid_column_spacing_m` and row spacing `grid_row_spacing_m`, with
## at most `grid_max_slots` slots. Slot 0 is pole. A closed table places rows
## behind the start/finish line on the table; an open table places them behind
## the start line by extrapolating the first frame's pose, because the table
## has no samples before station 0. Slots are ordered by row then column and
## `participant_order` is that deterministic pole-first order. A gate whose
## station lies inside a grid car's station span is refused with
## `gate_in_grid`.
##
## Output policy. Success returns a `Progress` result; container accessors
## return mutable copies of plain data, and nested result objects expose
## read-only properties and `to_dictionary()`. Every refusal returns a stable
## `code`, `code_name`, a readable `error`, a machine-readable `diagnostic`,
## `progress:null`, and no partial result. As with the sibling slices,
## GDScript's `Object.set` private-member escape is a documented residual
## rather than part of the API.

const RESULT_SCHEMA := "roadstorm.course_progress.v1"
const FRAME_TABLE_SCHEMA := RoadTransportFrame.RESULT_SCHEMA

const DEFAULT_GATE_SPACING_M := 100.0
const DEFAULT_SECTOR_COUNT := 4
const DEFAULT_RESET_ANCHOR_SPACING_M := 50.0
const DEFAULT_GRID_COLUMNS := 2
const DEFAULT_GRID_ROWS := 4
const DEFAULT_GRID_COLUMN_SPACING_M := 3.2
const DEFAULT_GRID_ROW_SPACING_M := 7.0
const DEFAULT_GRID_MAX_SLOTS := 8

const OPTION_GATE_SPACING_M := "gate_spacing_m"
const OPTION_GATE_STATIONS_M := "gate_stations_m"
const OPTION_SECTOR_COUNT := "sector_count"
const OPTION_RESET_ANCHOR_SPACING_M := "reset_anchor_spacing_m"
const OPTION_GRID_COLUMNS := "grid_columns"
const OPTION_GRID_ROWS := "grid_rows"
const OPTION_GRID_COLUMN_SPACING_M := "grid_column_spacing_m"
const OPTION_GRID_ROW_SPACING_M := "grid_row_spacing_m"
const OPTION_GRID_MAX_SLOTS := "grid_max_slots"
const OPTION_KEYS: Array = [
	OPTION_GATE_SPACING_M,
	OPTION_GATE_STATIONS_M,
	OPTION_SECTOR_COUNT,
	OPTION_RESET_ANCHOR_SPACING_M,
	OPTION_GRID_COLUMNS,
	OPTION_GRID_ROWS,
	OPTION_GRID_COLUMN_SPACING_M,
	OPTION_GRID_ROW_SPACING_M,
	OPTION_GRID_MAX_SLOTS,
]

## A gate station must be finite and inside the course. The endpoint tolerance
## absorbs float32 station roundoff; the duplicate tolerance is deliberately
## exact at millimetre scale so a repeated authored gate is always a duplicate.
const GATE_STATION_TOLERANCE_M := 1.0e-9
const GATE_DUPLICATE_TOLERANCE_M := 1.0e-9
const MIN_GATE_SPACING_M := 1.0e-6
const MAX_GATE_SPACING_M := 1.0e9
const MIN_RESET_ANCHOR_SPACING_M := 1.0e-6
const MAX_RESET_ANCHOR_SPACING_M := 1.0e9
const MIN_ANCHOR_EDGE_CLEARANCE_M := 0.5

const MIN_SECTORS := 1
const MAX_SECTORS := 64

const MIN_GRID_COLUMNS := 1
const MAX_GRID_COLUMNS := 8
const MIN_GRID_ROWS := 1
const MAX_GRID_ROWS := 8
const MIN_GRID_MAX_SLOTS := 1
const MAX_GRID_MAX_SLOTS := 64
const MIN_GRID_SPACING_M := 1.0e-6
const MAX_GRID_SPACING_M := 1.0e9
const MIN_GRID_EDGE_CLEARANCE_M := 0.5
## Largest initial car length is 4.8 m (TECHNICAL_DESIGN); half is 2.4 m. The
## grid occupancy check uses this half-length so a gate cannot sit inside a
## car's station span.
const CAR_HALF_LENGTH_M := 2.4
# Extra road behind the final open-grid centre for the hull and local motion.
const OPEN_GRID_REAR_MARGIN_M := CAR_HALF_LENGTH_M + 2.0

const FRAME_AXIS_TOLERANCE := 0.0001
const STATION_ENDPOINT_TOLERANCE_M := 1.0e-6
const SEAM_POSITION_TOLERANCE_M := RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M
const SEAM_TANGENT_TOLERANCE_RAD := RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD

const FRAME_REQUIRED_KEYS: Array = [
	"index",
	"s",
	"position",
	"forward",
	"right",
	"up",
	"width_m",
	"bank_deg",
	"grade_dy_ds",
	"section_id",
	"surface_id",
	"sample_role",
]

const PROGRESS_POLICY := (
	"one progress sample per frame in table order; station s, lap_offset_m 0 "
	+ "for the first lap, progress_m = lap_offset_m + s, progress_fraction = "
	+ "progress_m / total_length_m; stations and progress are strictly "
	+ "increasing; a closed table wraps exactly once (wrap_count 1), an open "
	+ "table does not wrap (wrap_count 0)"
)
const GATE_POLICY := (
	"gates are ordered by station and unique by station; generated gates use "
	+ "the start line, every gate_spacing_m and the course end; authored "
	+ "gate_stations_m must start at 0, end at total_length_m, be finite, in "
	+ "range and strictly increasing; duplicates and non-increasing order are "
	+ "refused; gate poses use the nearest frame"
)
const SECTOR_POLICY := (
	"sector_count equal-length sectors partition [0, total_length_m]; "
	+ "boundary k is k * total_length_m / sector_count; sector k owns "
	+ "[boundary_k, boundary_{k+1}); the last sector ends at total_length_m"
)
const RESET_ANCHOR_POLICY := (
	"anchors are generated every reset_anchor_spacing_m, snapped to the "
	+ "nearest frame and deduplicated by frame; each is on the centreline "
	+ "(lateral_m 0) with documented edge clearance and a backward recovery "
	+ "direction; the component never moves a car"
)
const START_GRID_POLICY := (
	"grid_columns by grid_rows, column-centre spacing grid_column_spacing_m "
	+ "and row spacing grid_row_spacing_m, at most grid_max_slots; slot 0 is "
	+ "pole; closed tables place rows behind the start/finish line on the "
	+ "table, open tables extrapolate behind the start line from frame 0; "
	+ "participant_order is the deterministic pole-first order; a gate inside "
	+ "a grid car's station span is refused"
)

## Stable refusal codes. Every refusal also carries `code_name`, a readable
## `error`, a machine-readable `diagnostic` dictionary and `progress:null`.
enum Refusal {
	NONE = 0,
	BAD_TABLE,
	TABLE_INCONSISTENT,
	TOO_FEW_FRAMES,
	BAD_FRAME,
	NONMONOTONIC_STATIONS,
	NONFINITE_DERIVED_STATE,
	BAD_OPTIONS,
	BAD_GATE,
	DUPLICATE_GATE,
	GATE_ORDER_INVALID,
	BAD_SECTOR_COUNT,
	BAD_GRID,
	GATE_IN_GRID,
	RESET_ANCHOR_OFF_ROAD,
	RESET_ANCHOR_UNRECOVERABLE,
	CLOSED_SEAM_MISMATCH,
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
	Refusal.BAD_SECTOR_COUNT: "bad_sector_count",
	Refusal.BAD_GRID: "bad_grid",
	Refusal.GATE_IN_GRID: "gate_in_grid",
	Refusal.RESET_ANCHOR_OFF_ROAD: "reset_anchor_off_road",
	Refusal.RESET_ANCHOR_UNRECOVERABLE: "reset_anchor_unrecoverable",
	Refusal.CLOSED_SEAM_MISMATCH: "closed_seam_mismatch",
}


# --- Result containers -------------------------------------------------------


## One ordered progress sample. `progress_m` is first-lap progress; a runtime
## lap counter adds `lap_index * lap_length_m`.
class ProgressSample extends RefCounted:
	var _index := 0
	var _frame_index := 0
	var _station_s := 0.0
	var _lap_offset_m := 0.0
	var _progress_m := 0.0
	var _progress_fraction := 0.0
	var _position := Vector3.ZERO
	var _forward := Vector3.ZERO
	var _right := Vector3.ZERO
	var _up := Vector3.ZERO
	var _width_m := 0.0
	var _bank_deg := 0.0
	var _grade_dy_ds := 0.0
	var _section_id := ""
	var _surface_id := ""
	var _sample_role := ""

	var index: int: get = _get_index
	var frame_index: int: get = _get_frame_index
	var station_s: float: get = _get_station_s
	var lap_offset_m: float: get = _get_lap_offset_m
	var progress_m: float: get = _get_progress_m
	var progress_fraction: float: get = _get_progress_fraction
	var position: Vector3: get = _get_position
	var forward: Vector3: get = _get_forward
	var right: Vector3: get = _get_right
	var up: Vector3: get = _get_up
	var width_m: float: get = _get_width_m
	var bank_deg: float: get = _get_bank_deg
	var grade_dy_ds: float: get = _get_grade_dy_ds
	var section_id: String: get = _get_section_id
	var surface_id: String: get = _get_surface_id
	var sample_role: String: get = _get_sample_role

	static func make(
		p_index: int,
		p_frame_index: int,
		p_station_s: float,
		p_lap_offset_m: float,
		p_progress_m: float,
		p_progress_fraction: float,
		p_position: Vector3,
		p_forward: Vector3,
		p_right: Vector3,
		p_up: Vector3,
		p_width_m: float,
		p_bank_deg: float,
		p_grade_dy_ds: float,
		p_section_id: String,
		p_surface_id: String,
		p_sample_role: String
	) -> ProgressSample:
		var sample := ProgressSample.new()
		sample._index = p_index
		sample._frame_index = p_frame_index
		sample._station_s = p_station_s
		sample._lap_offset_m = p_lap_offset_m
		sample._progress_m = p_progress_m
		sample._progress_fraction = p_progress_fraction
		sample._position = p_position
		sample._forward = p_forward
		sample._right = p_right
		sample._up = p_up
		sample._width_m = p_width_m
		sample._bank_deg = p_bank_deg
		sample._grade_dy_ds = p_grade_dy_ds
		sample._section_id = p_section_id
		sample._surface_id = p_surface_id
		sample._sample_role = p_sample_role
		return sample

	func _get_index() -> int:
		return _index

	func _get_frame_index() -> int:
		return _frame_index

	func _get_station_s() -> float:
		return _station_s

	func _get_lap_offset_m() -> float:
		return _lap_offset_m

	func _get_progress_m() -> float:
		return _progress_m

	func _get_progress_fraction() -> float:
		return _progress_fraction

	func _get_position() -> Vector3:
		return _position

	func _get_forward() -> Vector3:
		return _forward

	func _get_right() -> Vector3:
		return _right

	func _get_up() -> Vector3:
		return _up

	func _get_width_m() -> float:
		return _width_m

	func _get_bank_deg() -> float:
		return _bank_deg

	func _get_grade_dy_ds() -> float:
		return _grade_dy_ds

	func _get_section_id() -> String:
		return _section_id

	func _get_surface_id() -> String:
		return _surface_id

	func _get_sample_role() -> String:
		return _sample_role

	func to_dictionary() -> Dictionary:
		return {
			"index": _index,
			"frame_index": _frame_index,
			"station_s": _station_s,
			"lap_offset_m": _lap_offset_m,
			"progress_m": _progress_m,
			"progress_fraction": _progress_fraction,
			"position": _position,
			"forward": _forward,
			"right": _right,
			"up": _up,
			"width_m": _width_m,
			"bank_deg": _bank_deg,
			"grade_dy_ds": _grade_dy_ds,
			"section_id": _section_id,
			"surface_id": _surface_id,
			"sample_role": _sample_role,
		}


## One ordered, unique checkpoint gate. `station_s` is the gate's own station;
## `frame_index` is the nearest frame used for its pose.
class Gate extends RefCounted:
	var _gate_index := 0
	var _gate_id := ""
	var _station_s := 0.0
	var _progress_m := 0.0
	var _progress_fraction := 0.0
	var _frame_index := 0
	var _position := Vector3.ZERO
	var _forward := Vector3.ZERO
	var _right := Vector3.ZERO
	var _up := Vector3.ZERO
	var _width_m := 0.0
	var _role := ""
	var _source := ""
	var _seam := false

	var gate_index: int: get = _get_gate_index
	var gate_id: String: get = _get_gate_id
	var station_s: float: get = _get_station_s
	var progress_m: float: get = _get_progress_m
	var progress_fraction: float: get = _get_progress_fraction
	var frame_index: int: get = _get_frame_index
	var position: Vector3: get = _get_position
	var forward: Vector3: get = _get_forward
	var right: Vector3: get = _get_right
	var up: Vector3: get = _get_up
	var width_m: float: get = _get_width_m
	var role: String: get = _get_role
	var source: String: get = _get_source
	var seam: bool: get = _get_seam

	static func make(
		p_gate_index: int,
		p_gate_id: String,
		p_station_s: float,
		p_progress_m: float,
		p_progress_fraction: float,
		p_frame_index: int,
		p_position: Vector3,
		p_forward: Vector3,
		p_right: Vector3,
		p_up: Vector3,
		p_width_m: float,
		p_role: String,
		p_source: String,
		p_seam: bool
	) -> Gate:
		var gate := Gate.new()
		gate._gate_index = p_gate_index
		gate._gate_id = p_gate_id
		gate._station_s = p_station_s
		gate._progress_m = p_progress_m
		gate._progress_fraction = p_progress_fraction
		gate._frame_index = p_frame_index
		gate._position = p_position
		gate._forward = p_forward
		gate._right = p_right
		gate._up = p_up
		gate._width_m = p_width_m
		gate._role = p_role
		gate._source = p_source
		gate._seam = p_seam
		return gate

	func _get_gate_index() -> int:
		return _gate_index

	func _get_gate_id() -> String:
		return _gate_id

	func _get_station_s() -> float:
		return _station_s

	func _get_progress_m() -> float:
		return _progress_m

	func _get_progress_fraction() -> float:
		return _progress_fraction

	func _get_frame_index() -> int:
		return _frame_index

	func _get_position() -> Vector3:
		return _position

	func _get_forward() -> Vector3:
		return _forward

	func _get_right() -> Vector3:
		return _right

	func _get_up() -> Vector3:
		return _up

	func _get_width_m() -> float:
		return _width_m

	func _get_role() -> String:
		return _role

	func _get_source() -> String:
		return _source

	func _get_seam() -> bool:
		return _seam

	func to_dictionary() -> Dictionary:
		return {
			"gate_index": _gate_index,
			"gate_id": _gate_id,
			"station_s": _station_s,
			"progress_m": _progress_m,
			"progress_fraction": _progress_fraction,
			"frame_index": _frame_index,
			"position": _position,
			"forward": _forward,
			"right": _right,
			"up": _up,
			"width_m": _width_m,
			"role": _role,
			"source": _source,
			"seam": _seam,
		}


## One sector of the course partition.
class Sector extends RefCounted:
	var _sector_index := 0
	var _start_s := 0.0
	var _end_s := 0.0
	var _length_m := 0.0
	var _progress_fraction_start := 0.0
	var _progress_fraction_end := 0.0

	var sector_index: int: get = _get_sector_index
	var start_s: float: get = _get_start_s
	var end_s: float: get = _get_end_s
	var length_m: float: get = _get_length_m
	var progress_fraction_start: float: get = _get_progress_fraction_start
	var progress_fraction_end: float: get = _get_progress_fraction_end

	static func make(
		p_sector_index: int,
		p_start_s: float,
		p_end_s: float,
		p_length_m: float,
		p_progress_fraction_start: float,
		p_progress_fraction_end: float
	) -> Sector:
		var sector := Sector.new()
		sector._sector_index = p_sector_index
		sector._start_s = p_start_s
		sector._end_s = p_end_s
		sector._length_m = p_length_m
		sector._progress_fraction_start = p_progress_fraction_start
		sector._progress_fraction_end = p_progress_fraction_end
		return sector

	func _get_sector_index() -> int:
		return _sector_index

	func _get_start_s() -> float:
		return _start_s

	func _get_end_s() -> float:
		return _end_s

	func _get_length_m() -> float:
		return _length_m

	func _get_progress_fraction_start() -> float:
		return _progress_fraction_start

	func _get_progress_fraction_end() -> float:
		return _progress_fraction_end

	func to_dictionary() -> Dictionary:
		return {
			"sector_index": _sector_index,
			"start_s": _start_s,
			"end_s": _end_s,
			"length_m": _length_m,
			"progress_fraction_start": _progress_fraction_start,
			"progress_fraction_end": _progress_fraction_end,
		}


## One ordered on-road reset anchor candidate.
class ResetAnchor extends RefCounted:
	var _anchor_index := 0
	var _anchor_id := ""
	var _station_s := 0.0
	var _frame_index := 0
	var _lateral_m := 0.0
	var _position := Vector3.ZERO
	var _forward := Vector3.ZERO
	var _right := Vector3.ZERO
	var _up := Vector3.ZERO
	var _width_m := 0.0
	var _edge_clearance_m := 0.0
	var _recovery_direction := "backward"
	var _search_backward_m := 0.0

	var anchor_index: int: get = _get_anchor_index
	var anchor_id: String: get = _get_anchor_id
	var station_s: float: get = _get_station_s
	var frame_index: int: get = _get_frame_index
	var lateral_m: float: get = _get_lateral_m
	var position: Vector3: get = _get_position
	var forward: Vector3: get = _get_forward
	var right: Vector3: get = _get_right
	var up: Vector3: get = _get_up
	var width_m: float: get = _get_width_m
	var edge_clearance_m: float: get = _get_edge_clearance_m
	var recovery_direction: String: get = _get_recovery_direction
	var search_backward_m: float: get = _get_search_backward_m

	static func make(
		p_anchor_index: int,
		p_anchor_id: String,
		p_station_s: float,
		p_frame_index: int,
		p_lateral_m: float,
		p_position: Vector3,
		p_forward: Vector3,
		p_right: Vector3,
		p_up: Vector3,
		p_width_m: float,
		p_edge_clearance_m: float,
		p_search_backward_m: float
	) -> ResetAnchor:
		var anchor := ResetAnchor.new()
		anchor._anchor_index = p_anchor_index
		anchor._anchor_id = p_anchor_id
		anchor._station_s = p_station_s
		anchor._frame_index = p_frame_index
		anchor._lateral_m = p_lateral_m
		anchor._position = p_position
		anchor._forward = p_forward
		anchor._right = p_right
		anchor._up = p_up
		anchor._width_m = p_width_m
		anchor._edge_clearance_m = p_edge_clearance_m
		anchor._search_backward_m = p_search_backward_m
		return anchor

	func _get_anchor_index() -> int:
		return _anchor_index

	func _get_anchor_id() -> String:
		return _anchor_id

	func _get_station_s() -> float:
		return _station_s

	func _get_frame_index() -> int:
		return _frame_index

	func _get_lateral_m() -> float:
		return _lateral_m

	func _get_position() -> Vector3:
		return _position

	func _get_forward() -> Vector3:
		return _forward

	func _get_right() -> Vector3:
		return _right

	func _get_up() -> Vector3:
		return _up

	func _get_width_m() -> float:
		return _width_m

	func _get_edge_clearance_m() -> float:
		return _edge_clearance_m

	func _get_recovery_direction() -> String:
		return _recovery_direction

	func _get_search_backward_m() -> float:
		return _search_backward_m

	func to_dictionary() -> Dictionary:
		return {
			"anchor_index": _anchor_index,
			"anchor_id": _anchor_id,
			"station_s": _station_s,
			"frame_index": _frame_index,
			"lateral_m": _lateral_m,
			"position": _position,
			"forward": _forward,
			"right": _right,
			"up": _up,
			"width_m": _width_m,
			"edge_clearance_m": _edge_clearance_m,
			"recovery_direction": _recovery_direction,
			"search_backward_m": _search_backward_m,
		}


## One start-grid slot.
class GridSlot extends RefCounted:
	var _slot_index := 0
	var _row := 0
	var _column := 0
	var _station_s := 0.0
	var _lateral_m := 0.0
	var _position := Vector3.ZERO
	var _forward := Vector3.ZERO
	var _right := Vector3.ZERO
	var _up := Vector3.ZERO
	var _width_m := 0.0
	var _edge_clearance_m := 0.0
	var _frame_index := 0
	var _on_table := false

	var slot_index: int: get = _get_slot_index
	var row: int: get = _get_row
	var column: int: get = _get_column
	var station_s: float: get = _get_station_s
	var lateral_m: float: get = _get_lateral_m
	var position: Vector3: get = _get_position
	var forward: Vector3: get = _get_forward
	var right: Vector3: get = _get_right
	var up: Vector3: get = _get_up
	var width_m: float: get = _get_width_m
	var edge_clearance_m: float: get = _get_edge_clearance_m
	var frame_index: int: get = _get_frame_index
	var on_table: bool: get = _get_on_table

	static func make(
		p_slot_index: int,
		p_row: int,
		p_column: int,
		p_station_s: float,
		p_lateral_m: float,
		p_position: Vector3,
		p_forward: Vector3,
		p_right: Vector3,
		p_up: Vector3,
		p_width_m: float,
		p_edge_clearance_m: float,
		p_frame_index: int,
		p_on_table: bool
	) -> GridSlot:
		var slot := GridSlot.new()
		slot._slot_index = p_slot_index
		slot._row = p_row
		slot._column = p_column
		slot._station_s = p_station_s
		slot._lateral_m = p_lateral_m
		slot._position = p_position
		slot._forward = p_forward
		slot._right = p_right
		slot._up = p_up
		slot._width_m = p_width_m
		slot._edge_clearance_m = p_edge_clearance_m
		slot._frame_index = p_frame_index
		slot._on_table = p_on_table
		return slot

	func _get_slot_index() -> int:
		return _slot_index

	func _get_row() -> int:
		return _row

	func _get_column() -> int:
		return _column

	func _get_station_s() -> float:
		return _station_s

	func _get_lateral_m() -> float:
		return _lateral_m

	func _get_position() -> Vector3:
		return _position

	func _get_forward() -> Vector3:
		return _forward

	func _get_right() -> Vector3:
		return _right

	func _get_up() -> Vector3:
		return _up

	func _get_width_m() -> float:
		return _width_m

	func _get_edge_clearance_m() -> float:
		return _edge_clearance_m

	func _get_frame_index() -> int:
		return _frame_index

	func _get_on_table() -> bool:
		return _on_table

	func to_dictionary() -> Dictionary:
		return {
			"slot_index": _slot_index,
			"row": _row,
			"column": _column,
			"station_s": _station_s,
			"lateral_m": _lateral_m,
			"position": _position,
			"forward": _forward,
			"right": _right,
			"up": _up,
			"width_m": _width_m,
			"edge_clearance_m": _edge_clearance_m,
			"frame_index": _frame_index,
			"on_table": _on_table,
		}


## The deterministic start-grid ordering and its slot poses.
class StartGrid extends RefCounted:
	var _slot_count := 0
	var _columns := 0
	var _rows := 0
	var _column_spacing_m := 0.0
	var _row_spacing_m := 0.0
	var _grid_line_station_s := 0.0
	var _slots: Array = []
	var _participant_order: Array = []
	var _grid_rule_revision := "roadstorm.start_grid.v1"
	var _car_half_length_m := CAR_HALF_LENGTH_M

	var slot_count: int: get = _get_slot_count
	var columns: int: get = _get_columns
	var rows: int: get = _get_rows
	var column_spacing_m: float: get = _get_column_spacing_m
	var row_spacing_m: float: get = _get_row_spacing_m
	var grid_line_station_s: float: get = _get_grid_line_station_s
	var slots: Array: get = _get_slots
	var participant_order: Array: get = _get_participant_order
	var grid_rule_revision: String: get = _get_grid_rule_revision
	var car_half_length_m: float: get = _get_car_half_length_m

	static func make(
		p_columns: int,
		p_rows: int,
		p_column_spacing_m: float,
		p_row_spacing_m: float,
		p_grid_line_station_s: float,
		p_slots: Array,
		p_participant_order: Array
	) -> StartGrid:
		var grid := StartGrid.new()
		grid._slot_count = p_slots.size()
		grid._columns = p_columns
		grid._rows = p_rows
		grid._column_spacing_m = p_column_spacing_m
		grid._row_spacing_m = p_row_spacing_m
		grid._grid_line_station_s = p_grid_line_station_s
		grid._slots = p_slots.duplicate()
		grid._participant_order = p_participant_order.duplicate()
		return grid

	func _get_slot_count() -> int:
		return _slot_count

	func _get_columns() -> int:
		return _columns

	func _get_rows() -> int:
		return _rows

	func _get_column_spacing_m() -> float:
		return _column_spacing_m

	func _get_row_spacing_m() -> float:
		return _row_spacing_m

	func _get_grid_line_station_s() -> float:
		return _grid_line_station_s

	func _get_slots() -> Array:
		return _slots.duplicate()

	func _get_participant_order() -> Array:
		return _participant_order.duplicate()

	func _get_grid_rule_revision() -> String:
		return _grid_rule_revision

	func _get_car_half_length_m() -> float:
		return _car_half_length_m

	func to_dictionary() -> Dictionary:
		var slot_dicts: Array = []
		for slot in _slots:
			slot_dicts.append((slot as GridSlot).to_dictionary())
		return {
			"slot_count": _slot_count,
			"columns": _columns,
			"rows": _rows,
			"column_spacing_m": _column_spacing_m,
			"row_spacing_m": _row_spacing_m,
			"grid_line_station_s": _grid_line_station_s,
			"slots": slot_dicts,
			"participant_order": _participant_order.duplicate(),
			"grid_rule_revision": _grid_rule_revision,
			"car_half_length_m": _car_half_length_m,
		}


## A successful course-progress result.
class Progress extends RefCounted:
	var _course_id := ""
	var _revision := ""
	var _closed := false
	var _lap_length_m := 0.0
	var _wrap_count := 0
	var _seam: Dictionary = {}
	var _progress_samples: Array = []
	var _gates: Array = []
	var _sectors: Array = []
	var _reset_anchors: Array = []
	var _start_grid: StartGrid = null
	var _options: Dictionary = {}

	var schema: String: get = _get_schema
	var frame_table_schema: String: get = _get_frame_table_schema
	var course_id: String: get = _get_course_id
	var revision: String: get = _get_revision
	var closed: bool: get = _get_closed
	var lap_length_m: float: get = _get_lap_length_m
	var wrap_count: int: get = _get_wrap_count
	var seam: Dictionary: get = _get_seam
	var progress_samples: Array: get = _get_progress_samples
	var gates: Array: get = _get_gates
	var sectors: Array: get = _get_sectors
	var sector_boundaries: Array: get = _get_sector_boundaries
	var reset_anchors: Array: get = _get_reset_anchors
	var start_grid: StartGrid: get = _get_start_grid
	var progress_sample_count: int: get = _get_progress_sample_count
	var gate_count: int: get = _get_gate_count
	var sector_count: int: get = _get_sector_count
	var reset_anchor_count: int: get = _get_reset_anchor_count
	var options: Dictionary: get = _get_options
	var progress_policy: String: get = _get_progress_policy
	var gate_policy: String: get = _get_gate_policy
	var sector_policy: String: get = _get_sector_policy
	var reset_anchor_policy: String: get = _get_reset_anchor_policy
	var start_grid_policy: String: get = _get_start_grid_policy

	static func make(
		p_course_id: String,
		p_revision: String,
		p_closed: bool,
		p_lap_length_m: float,
		p_wrap_count: int,
		p_seam: Dictionary,
		p_progress_samples: Array,
		p_gates: Array,
		p_sectors: Array,
		p_reset_anchors: Array,
		p_start_grid: StartGrid,
		p_options: Dictionary
	) -> Progress:
		var progress := Progress.new()
		progress._course_id = p_course_id
		progress._revision = p_revision
		progress._closed = p_closed
		progress._lap_length_m = p_lap_length_m
		progress._wrap_count = p_wrap_count
		progress._seam = p_seam.duplicate(true)
		progress._progress_samples = p_progress_samples.duplicate()
		progress._gates = p_gates.duplicate()
		progress._sectors = p_sectors.duplicate()
		progress._reset_anchors = p_reset_anchors.duplicate()
		progress._start_grid = p_start_grid
		progress._options = p_options.duplicate(true)
		return progress

	func _get_schema() -> String:
		return RESULT_SCHEMA

	func _get_frame_table_schema() -> String:
		return FRAME_TABLE_SCHEMA

	func _get_course_id() -> String:
		return _course_id

	func _get_revision() -> String:
		return _revision

	func _get_closed() -> bool:
		return _closed

	func _get_lap_length_m() -> float:
		return _lap_length_m

	func _get_wrap_count() -> int:
		return _wrap_count

	func _get_seam() -> Dictionary:
		return _seam.duplicate(true)

	func _get_progress_samples() -> Array:
		return _progress_samples.duplicate()

	func _get_gates() -> Array:
		return _gates.duplicate()

	func _get_sectors() -> Array:
		return _sectors.duplicate()

	func _get_sector_boundaries() -> Array:
		var out: Array = []
		for index in range(_sectors.size()):
			var sector: Sector = _sectors[index]
			out.append({
				"boundary_index": index,
				"station_s": sector.start_s,
				"progress_fraction": sector.progress_fraction_start,
			})
		if not _sectors.is_empty():
			var last: Sector = _sectors[_sectors.size() - 1]
			out.append({
				"boundary_index": _sectors.size(),
				"station_s": last.end_s,
				"progress_fraction": last.progress_fraction_end,
			})
		return out

	func _get_reset_anchors() -> Array:
		return _reset_anchors.duplicate()

	func _get_start_grid() -> StartGrid:
		return _start_grid

	func _get_progress_sample_count() -> int:
		return _progress_samples.size()

	func _get_gate_count() -> int:
		return _gates.size()

	func _get_sector_count() -> int:
		return _sectors.size()

	func _get_reset_anchor_count() -> int:
		return _reset_anchors.size()

	func _get_options() -> Dictionary:
		return _options.duplicate(true)

	func _get_progress_policy() -> String:
		return PROGRESS_POLICY

	func _get_gate_policy() -> String:
		return GATE_POLICY

	func _get_sector_policy() -> String:
		return SECTOR_POLICY

	func _get_reset_anchor_policy() -> String:
		return RESET_ANCHOR_POLICY

	func _get_start_grid_policy() -> String:
		return START_GRID_POLICY

	func progress_sample(p_index: int) -> ProgressSample:
		if p_index < 0 or p_index >= _progress_samples.size():
			return null
		return _progress_samples[p_index]

	func gate(p_index: int) -> Gate:
		if p_index < 0 or p_index >= _gates.size():
			return null
		return _gates[p_index]

	func sector(p_index: int) -> Sector:
		if p_index < 0 or p_index >= _sectors.size():
			return null
		return _sectors[p_index]

	func reset_anchor(p_index: int) -> ResetAnchor:
		if p_index < 0 or p_index >= _reset_anchors.size():
			return null
		return _reset_anchors[p_index]

	func summary() -> Dictionary:
		var out := {
			"schema": RESULT_SCHEMA,
			"frame_table_schema": FRAME_TABLE_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"lap_length_m": _lap_length_m,
			"wrap_count": _wrap_count,
			"progress_sample_count": _progress_samples.size(),
			"gate_count": _gates.size(),
			"sector_count": _sectors.size(),
			"sector_boundaries": sector_boundaries,
			"reset_anchor_count": _reset_anchors.size(),
			"start_grid": _start_grid.to_dictionary() if _start_grid != null else {},
			"progress_policy": PROGRESS_POLICY,
			"gate_policy": GATE_POLICY,
			"sector_policy": SECTOR_POLICY,
			"reset_anchor_policy": RESET_ANCHOR_POLICY,
			"start_grid_policy": START_GRID_POLICY,
		}
		if _closed:
			out["seam"] = _seam.duplicate(true)
		return out

	func to_dictionary() -> Dictionary:
		var sample_dicts: Array = []
		for sample in _progress_samples:
			sample_dicts.append((sample as ProgressSample).to_dictionary())
		var gate_dicts: Array = []
		for gate in _gates:
			gate_dicts.append((gate as Gate).to_dictionary())
		var sector_dicts: Array = []
		for sector in _sectors:
			sector_dicts.append((sector as Sector).to_dictionary())
		var anchor_dicts: Array = []
		for anchor in _reset_anchors:
			anchor_dicts.append((anchor as ResetAnchor).to_dictionary())
		var out := {
			"schema": RESULT_SCHEMA,
			"frame_table_schema": FRAME_TABLE_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"closed": _closed,
			"lap_length_m": _lap_length_m,
			"wrap_count": _wrap_count,
			"seam": _seam.duplicate(true),
			"progress_samples": sample_dicts,
			"gates": gate_dicts,
			"sectors": sector_dicts,
			"sector_boundaries": sector_boundaries,
			"reset_anchors": anchor_dicts,
			"start_grid": _start_grid.to_dictionary() if _start_grid != null else {},
			"options": _options.duplicate(true),
			"progress_policy": PROGRESS_POLICY,
			"gate_policy": GATE_POLICY,
			"sector_policy": SECTOR_POLICY,
			"reset_anchor_policy": RESET_ANCHOR_POLICY,
			"start_grid_policy": START_GRID_POLICY,
		}
		return out


# --- Public construction -----------------------------------------------------


## Builds the course-progress result for an open or closed frame table.
## Options: `gate_spacing_m` (default 100), `gate_stations_m` (optional
## authored ordered stations), `sector_count` (default 4), `reset_anchor_spacing_m`
## (default 50), `grid_columns` (2), `grid_rows` (4),
## `grid_column_spacing_m` (3.2), `grid_row_spacing_m` (7) and
## `grid_max_slots` (8). On success returns
## {"ok":true,"code":0,"code_name":"none","error":"","diagnostic":{},
## "progress":Progress}. On failure `progress` is null and no partial result is
## returned.
static func build_progress(p_table: Variant, p_options: Variant = {}) -> Dictionary:
	if typeof(p_table) != TYPE_OBJECT or not (p_table is RoadTransportFrame.FrameTable):
		return _refuse(
			Refusal.BAD_TABLE,
			"input must be a RoadTransportFrame.FrameTable",
			{"received_type": type_string(typeof(p_table))}
		)
	var table: RoadTransportFrame.FrameTable = p_table

	var table_error := _validate_table(table)
	if not table_error.is_empty():
		return table_error

	var options_result := _resolve_options(p_options, table.total_length_m)
	if not (options_result is Dictionary) or not bool(options_result.get("ok", false)):
		return options_result
	var options: Dictionary = options_result["options"]

	var frames := table.frames
	var total_length := table.total_length_m

	var samples := _build_progress_samples(table, frames, total_length)
	var gates: Variant = _build_gates(table, frames, total_length, options)
	if gates is Dictionary and gates.has("refusal"):
		return gates["refusal"]
	var sectors := _build_sectors(table, total_length, int(options[OPTION_SECTOR_COUNT]))
	var anchors: Variant = _build_reset_anchors(table, frames, total_length, options)
	if anchors is Dictionary and anchors.has("refusal"):
		return anchors["refusal"]
	var grid: Variant = _build_start_grid(table, frames, total_length, options)
	if grid is Dictionary and grid.has("refusal"):
		return grid["refusal"]

	# The grid occupancy check needs the final gates.
	var grid_gate_error := _check_gates_clear_of_grid(gates as Array, grid as StartGrid)
	if not grid_gate_error.is_empty():
		return grid_gate_error

	var wrap_count := 1 if table.closed else 0
	var seam := _build_seam(table, frames)
	var progress := Progress.make(
		table.course_id,
		table.revision,
		table.closed,
		total_length,
		wrap_count,
		seam,
		samples,
		gates,
		sectors,
		anchors,
		grid,
		options
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": {},
		"progress": progress,
	}


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


# --- Validation --------------------------------------------------------------


static func _validate_table(p_table: RoadTransportFrame.FrameTable) -> Dictionary:
	if p_table.schema != FRAME_TABLE_SCHEMA:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table schema is not the road frame table schema",
			{"schema": p_table.schema, "expected_schema": FRAME_TABLE_SCHEMA}
		)
	if not is_finite(p_table.total_length_m) or p_table.total_length_m <= 0.0:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table total length is not positive and finite",
			{"total_length_m": p_table.total_length_m}
		)
	if not is_finite(p_table.sample_spacing_m) or p_table.sample_spacing_m <= 0.0:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table sample spacing is not positive and finite",
			{"sample_spacing_m": p_table.sample_spacing_m}
		)
	if p_table.frame_count != p_table.frames.size():
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table frame count does not match its frame array",
			{
				"frame_count_property": p_table.frame_count,
				"frame_array_size": p_table.frames.size(),
			}
		)
	if p_table.frame_count < 2:
		return _refuse(
			Refusal.TOO_FEW_FRAMES,
			"course progress needs at least a start and an end frame",
			{"frame_count": p_table.frame_count}
		)

	var frames := p_table.frames
	var previous_station := -INF
	for index in range(frames.size()):
		if typeof(frames[index]) != TYPE_DICTIONARY:
			return _refuse(
				Refusal.BAD_FRAME,
				"frame is not a dictionary",
				{"frame_index": index, "received_type": type_string(typeof(frames[index]))}
			)
		var frame: Dictionary = frames[index]
		for key in FRAME_REQUIRED_KEYS:
			if not frame.has(key):
				return _refuse(
					Refusal.BAD_FRAME,
					"frame is missing required key '%s'" % str(key),
					{"frame_index": index, "missing_key": str(key)}
				)
		if typeof(frame["index"]) != TYPE_INT or int(frame["index"]) != index:
			return _refuse(
				Refusal.BAD_FRAME,
				"frame index does not match its ordered position",
				{"frame_index": index, "recorded_index": frame["index"]}
			)
		if not _is_number(frame["s"]):
			return _refuse(
				Refusal.BAD_FRAME,
				"frame station is not numeric",
				{"frame_index": index, "received": str(frame["s"])}
			)
		var station := float(frame["s"])
		if not is_finite(station):
			return _refuse(
				Refusal.NONFINITE_DERIVED_STATE,
				"frame station is nonfinite",
				{"frame_index": index}
			)
		if station <= previous_station:
			return _refuse(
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
			return _refuse(
				Refusal.BAD_FRAME,
				"frame position is not a Vector3",
				{"frame_index": index, "received_type": type_string(typeof(frame["position"]))}
			)
		if not _finite_vector3(frame["position"]):
			return _refuse(
				Refusal.NONFINITE_DERIVED_STATE,
				"frame position is nonfinite",
				{"frame_index": index}
			)
		for key in ["forward", "right", "up"]:
			if typeof(frame[key]) != TYPE_VECTOR3:
				return _refuse(
					Refusal.BAD_FRAME,
					"frame %s is not a Vector3" % key,
					{"frame_index": index, "received_type": type_string(typeof(frame[key]))}
				)
			if not _finite_vector3(frame[key]):
				return _refuse(
					Refusal.NONFINITE_DERIVED_STATE,
					"frame %s is nonfinite" % key,
					{"frame_index": index}
				)
			if absf((frame[key] as Vector3).length() - 1.0) > FRAME_AXIS_TOLERANCE:
				return _refuse(
					Refusal.BAD_FRAME,
					"frame %s is not unit length within the float32 coherence tolerance" % key,
					{
						"frame_index": index,
						"axis": key,
						"length": (frame[key] as Vector3).length(),
						"tolerance": FRAME_AXIS_TOLERANCE,
					}
				)
		if not _is_number(frame["width_m"]):
			return _refuse(
				Refusal.BAD_FRAME,
				"frame width_m is not numeric",
				{"frame_index": index, "received": str(frame["width_m"])}
			)
		var width := float(frame["width_m"])
		if not is_finite(width) or width <= 0.0:
			return _refuse(
				Refusal.BAD_FRAME,
				"frame width_m is not positive and finite",
				{"frame_index": index, "width_m": width}
			)
		for key in ["bank_deg", "grade_dy_ds"]:
			if not _is_number(frame[key]):
				return _refuse(
					Refusal.BAD_FRAME,
					"frame %s is not numeric" % key,
					{"frame_index": index, "received": str(frame[key])}
				)
			if not is_finite(float(frame[key])):
				return _refuse(
					Refusal.NONFINITE_DERIVED_STATE,
					"frame %s is nonfinite" % key,
					{"frame_index": index}
				)
		for key in ["section_id", "surface_id", "sample_role"]:
			if typeof(frame[key]) != TYPE_STRING:
				return _refuse(
					Refusal.BAD_FRAME,
					"frame %s is not a string" % key,
					{"frame_index": index, "received_type": type_string(typeof(frame[key]))}
				)

	if absf(float((frames[0] as Dictionary)["s"])) > STATION_ENDPOINT_TOLERANCE_M:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table does not start at station 0",
			{"first_s": float((frames[0] as Dictionary)["s"])}
		)
	if absf(float((frames[frames.size() - 1] as Dictionary)["s"]) - p_table.total_length_m) > STATION_ENDPOINT_TOLERANCE_M:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table does not end at total length",
			{
				"last_s": float((frames[frames.size() - 1] as Dictionary)["s"]),
				"total_length_m": p_table.total_length_m,
			}
		)

	if p_table.closed:
		var seam: Dictionary = p_table.closed_seam
		if seam.is_empty():
			return _refuse(
				Refusal.CLOSED_SEAM_MISMATCH,
				"closed frame table carries no closed seam record",
				{"course_id": p_table.course_id}
			)
		if int(seam.get("start_index", -1)) != 0 or int(seam.get("end_index", -1)) != frames.size() - 1:
			return _refuse(
				Refusal.CLOSED_SEAM_MISMATCH,
				"closed seam indices do not identify the first and last frames",
				{
					"start_index": int(seam.get("start_index", -1)),
					"end_index": int(seam.get("end_index", -1)),
					"frame_count": frames.size(),
				}
			)
		if absf(float(seam.get("start_s", -1.0))) > STATION_ENDPOINT_TOLERANCE_M:
			return _refuse(
				Refusal.CLOSED_SEAM_MISMATCH,
				"closed seam start station is not 0",
				{"start_s": float(seam.get("start_s", -1.0))}
			)
		if absf(float(seam.get("end_s", -1.0)) - p_table.total_length_m) > STATION_ENDPOINT_TOLERANCE_M:
			return _refuse(
				Refusal.CLOSED_SEAM_MISMATCH,
				"closed seam end station is not the total length",
				{
					"end_s": float(seam.get("end_s", -1.0)),
					"total_length_m": p_table.total_length_m,
				}
			)
		var first: Dictionary = frames[0]
		var last: Dictionary = frames[frames.size() - 1]
		var position_error: float = (first["position"] as Vector3).distance_to(last["position"] as Vector3)
		if not is_finite(position_error) or position_error > SEAM_POSITION_TOLERANCE_M:
			return _refuse(
				Refusal.CLOSED_SEAM_MISMATCH,
				"closed seam frame positions do not coincide within the transport tolerance",
				{
					"position_error_m": position_error,
					"tolerance_m": SEAM_POSITION_TOLERANCE_M,
				}
			)
		var tangent_error := _angle_between(first["forward"] as Vector3, last["forward"] as Vector3)
		if not is_finite(tangent_error) or tangent_error > SEAM_TANGENT_TOLERANCE_RAD:
			return _refuse(
				Refusal.CLOSED_SEAM_MISMATCH,
				"closed seam frame tangents do not coincide within the transport tolerance",
				{
					"tangent_error_rad": tangent_error,
					"tolerance_rad": SEAM_TANGENT_TOLERANCE_RAD,
				}
			)
	return {}


static func _resolve_options(p_options: Variant, p_total_length_m: float) -> Dictionary:
	if typeof(p_options) != TYPE_DICTIONARY:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"options must be a dictionary with only documented keys",
			{"received_type": type_string(typeof(p_options))}
		)
	var raw: Dictionary = p_options
	for key in raw:
		if not OPTION_KEYS.has(key):
			return _refuse(
				Refusal.BAD_OPTIONS,
				"unknown option '%s'" % str(key),
				{"unknown_key": str(key), "allowed_keys": OPTION_KEYS.duplicate()}
			)

	var resolved := {
		OPTION_GATE_SPACING_M: DEFAULT_GATE_SPACING_M,
		OPTION_GATE_STATIONS_M: null,
		OPTION_SECTOR_COUNT: DEFAULT_SECTOR_COUNT,
		OPTION_RESET_ANCHOR_SPACING_M: DEFAULT_RESET_ANCHOR_SPACING_M,
		OPTION_GRID_COLUMNS: DEFAULT_GRID_COLUMNS,
		OPTION_GRID_ROWS: DEFAULT_GRID_ROWS,
		OPTION_GRID_COLUMN_SPACING_M: DEFAULT_GRID_COLUMN_SPACING_M,
		OPTION_GRID_ROW_SPACING_M: DEFAULT_GRID_ROW_SPACING_M,
		OPTION_GRID_MAX_SLOTS: DEFAULT_GRID_MAX_SLOTS,
	}

	if raw.has(OPTION_GATE_SPACING_M):
		var spacing := _read_positive_finite_number(
			raw[OPTION_GATE_SPACING_M], OPTION_GATE_SPACING_M,
			MIN_GATE_SPACING_M, MAX_GATE_SPACING_M
		)
		if not bool(spacing["ok"]):
			return _refuse(
				Refusal.BAD_OPTIONS,
				str(spacing["error"]),
				{"received": str(raw[OPTION_GATE_SPACING_M])}
			)
		resolved[OPTION_GATE_SPACING_M] = float(spacing["value"])

	if raw.has(OPTION_GATE_STATIONS_M):
		var stations_result := _resolve_gate_stations(raw[OPTION_GATE_STATIONS_M], p_total_length_m)
		if not bool(stations_result["ok"]):
			return stations_result["refusal"]
		resolved[OPTION_GATE_STATIONS_M] = stations_result["stations"]

	if raw.has(OPTION_SECTOR_COUNT):
		if typeof(raw[OPTION_SECTOR_COUNT]) != TYPE_INT:
			return _refuse(
				Refusal.BAD_SECTOR_COUNT,
				"sector_count must be an integer",
				{"received": str(raw[OPTION_SECTOR_COUNT])}
			)
		var sector_count := int(raw[OPTION_SECTOR_COUNT])
		if sector_count < MIN_SECTORS or sector_count > MAX_SECTORS:
			return _refuse(
				Refusal.BAD_SECTOR_COUNT,
				"sector_count is outside the permitted range",
				{"received": sector_count, "minimum": MIN_SECTORS, "maximum": MAX_SECTORS}
			)
		resolved[OPTION_SECTOR_COUNT] = sector_count

	if raw.has(OPTION_RESET_ANCHOR_SPACING_M):
		var anchor_spacing := _read_positive_finite_number(
			raw[OPTION_RESET_ANCHOR_SPACING_M], OPTION_RESET_ANCHOR_SPACING_M,
			MIN_RESET_ANCHOR_SPACING_M, MAX_RESET_ANCHOR_SPACING_M
		)
		if not bool(anchor_spacing["ok"]):
			return _refuse(
				Refusal.BAD_OPTIONS,
				str(anchor_spacing["error"]),
				{"received": str(raw[OPTION_RESET_ANCHOR_SPACING_M])}
			)
		resolved[OPTION_RESET_ANCHOR_SPACING_M] = float(anchor_spacing["value"])

	var integer_specs := [
		{
			"key": OPTION_GRID_COLUMNS,
			"minimum": MIN_GRID_COLUMNS,
			"maximum": MAX_GRID_COLUMNS,
		},
		{
			"key": OPTION_GRID_ROWS,
			"minimum": MIN_GRID_ROWS,
			"maximum": MAX_GRID_ROWS,
		},
		{
			"key": OPTION_GRID_MAX_SLOTS,
			"minimum": MIN_GRID_MAX_SLOTS,
			"maximum": MAX_GRID_MAX_SLOTS,
		},
	]
	for spec in integer_specs:
		var key := str(spec["key"])
		if not raw.has(key):
			continue
		if typeof(raw[key]) != TYPE_INT:
			return _refuse(
				Refusal.BAD_GRID,
				"%s must be an integer" % key,
				{"received": str(raw[key])}
			)
		var value := int(raw[key])
		if value < int(spec["minimum"]) or value > int(spec["maximum"]):
			return _refuse(
				Refusal.BAD_GRID,
				"%s is outside the permitted range" % key,
				{"received": value, "minimum": int(spec["minimum"]), "maximum": int(spec["maximum"])}
			)
		resolved[key] = value

	var spacing_specs := [
		{"key": OPTION_GRID_COLUMN_SPACING_M},
		{"key": OPTION_GRID_ROW_SPACING_M},
	]
	for spec in spacing_specs:
		var key := str(spec["key"])
		if not raw.has(key):
			continue
		var value := _read_positive_finite_number(raw[key], key, MIN_GRID_SPACING_M, MAX_GRID_SPACING_M)
		if not bool(value["ok"]):
			return _refuse(
				Refusal.BAD_GRID,
				str(value["error"]),
				{"received": str(raw[key])}
			)
		resolved[key] = float(value["value"])

	return {"ok": true, "options": resolved}


static func _resolve_gate_stations(p_value: Variant, p_total_length_m: float) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_GATE,
				"gate_stations_m must be an array of ordered station numbers",
				{"received_type": type_string(typeof(p_value))}
			),
		}
	var raw: Array = p_value
	if raw.size() < 2:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_GATE,
				"gate_stations_m must contain at least the start and finish gates",
				{"received_count": raw.size()}
			),
		}
	var stations: Array = []
	for index in range(raw.size()):
		if not _is_number(raw[index]):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_GATE,
					"gate station is not numeric",
					{"gate_index": index, "received": str(raw[index])}
				),
			}
		var station := float(raw[index])
		if not is_finite(station):
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_GATE,
					"gate station is nonfinite",
					{"gate_index": index}
				),
			}
		if station < -GATE_STATION_TOLERANCE_M or station > p_total_length_m + GATE_STATION_TOLERANCE_M:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.BAD_GATE,
					"gate station is outside the course",
					{
						"gate_index": index,
						"station_s": station,
						"total_length_m": p_total_length_m,
					}
				),
			}
		stations.append(station)

	if absf(float(stations[0])) > GATE_STATION_TOLERANCE_M:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_GATE,
				"the first gate must be the start line at station 0",
				{"first_station_s": float(stations[0])}
			),
		}
	if absf(float(stations[stations.size() - 1]) - p_total_length_m) > GATE_STATION_TOLERANCE_M:
		return {
			"ok": false,
			"refusal": _refuse(
				Refusal.BAD_GATE,
				"the last gate must be the course end at total_length_m",
				{
					"last_station_s": float(stations[stations.size() - 1]),
					"total_length_m": p_total_length_m,
				}
			),
		}
	for index in range(1, stations.size()):
		var station := float(stations[index])
		var previous := float(stations[index - 1])
		if absf(station - previous) <= GATE_DUPLICATE_TOLERANCE_M:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.DUPLICATE_GATE,
					"authored gate stations contain a duplicate station",
					{"gate_index": index, "station_s": station, "previous_s": previous}
				),
			}
		if station <= previous:
			return {
				"ok": false,
				"refusal": _refuse(
					Refusal.GATE_ORDER_INVALID,
					"authored gate stations are not strictly increasing",
					{"gate_index": index, "station_s": station, "previous_s": previous}
				),
			}
	var clamped: Array = []
	for station in stations:
		clamped.append(clampf(float(station), 0.0, p_total_length_m))
	return {"ok": true, "stations": clamped}


static func _read_positive_finite_number(
	p_value: Variant,
	p_label: String,
	p_minimum: float,
	p_maximum: float
) -> Dictionary:
	if typeof(p_value) != TYPE_FLOAT and typeof(p_value) != TYPE_INT:
		return {"ok": false, "error": "%s is not numeric" % p_label, "value": NAN}
	var value := float(p_value)
	if not is_finite(value):
		return {"ok": false, "error": "%s is not finite" % p_label, "value": value}
	if value < p_minimum or value > p_maximum:
		return {
			"ok": false,
			"error": "%s is outside the permitted range" % p_label,
			"value": value,
		}
	return {"ok": true, "error": "", "value": value}


# --- Construction ------------------------------------------------------------


static func _build_progress_samples(
	p_table: RoadTransportFrame.FrameTable,
	p_frames: Array,
	p_total_length_m: float
) -> Array:
	var samples: Array = []
	for index in range(p_frames.size()):
		var frame: Dictionary = p_frames[index]
		var station := float(frame["s"])
		var fraction := station / p_total_length_m
		samples.append(
			ProgressSample.make(
				index,
				index,
				station,
				0.0,
				station,
				fraction,
				frame["position"],
				frame["forward"],
				frame["right"],
				frame["up"],
				float(frame["width_m"]),
				float(frame["bank_deg"]),
				float(frame["grade_dy_ds"]),
				str(frame["section_id"]),
				str(frame["surface_id"]),
				str(frame["sample_role"])
			)
		)
	return samples


static func _build_gates(
	p_table: RoadTransportFrame.FrameTable,
	p_frames: Array,
	p_total_length_m: float,
	p_options: Dictionary
) -> Variant:
	var stations: Array = []
	var source := "generated"
	if p_options[OPTION_GATE_STATIONS_M] != null:
		stations = (p_options[OPTION_GATE_STATIONS_M] as Array).duplicate()
		source = "authored"
	else:
		stations = _generate_gate_stations(float(p_options[OPTION_GATE_SPACING_M]), p_total_length_m)

	var gates: Array = []
	for index in range(stations.size()):
		var station := float(stations[index])
		var frame_index := _nearest_frame_index(p_frames, station)
		var frame: Dictionary = p_frames[frame_index]
		var role := "checkpoint"
		if index == 0:
			role = "start"
		elif index == stations.size() - 1:
			role = "finish"
		var seam := p_table.closed and (index == 0 or index == stations.size() - 1)
		gates.append(
			Gate.make(
				index,
				"gate.%03d" % index,
				station,
				station,
				station / p_total_length_m,
				frame_index,
				frame["position"],
				frame["forward"],
				frame["right"],
				frame["up"],
				float(frame["width_m"]),
				role,
				source,
				seam
			)
		)
	return gates


static func _generate_gate_stations(p_spacing_m: float, p_total_length_m: float) -> Array:
	var stations: Array = [0.0]
	var multiplier := 1
	while true:
		var station := float(multiplier) * p_spacing_m
		if station >= p_total_length_m - GATE_STATION_TOLERANCE_M:
			break
		stations.append(station)
		multiplier += 1
	stations.append(p_total_length_m)
	return stations


static func _build_sectors(
	p_table: RoadTransportFrame.FrameTable,
	p_total_length_m: float,
	p_sector_count: int
) -> Array:
	var sectors: Array = []
	for index in range(p_sector_count):
		var start_s := p_total_length_m * float(index) / float(p_sector_count)
		var end_s := p_total_length_m * float(index + 1) / float(p_sector_count)
		if index == p_sector_count - 1:
			end_s = p_total_length_m
		if index == 0:
			start_s = 0.0
		sectors.append(
			Sector.make(
				index,
				start_s,
				end_s,
				end_s - start_s,
				start_s / p_total_length_m,
				end_s / p_total_length_m
			)
		)
	return sectors


static func _build_reset_anchors(
	p_table: RoadTransportFrame.FrameTable,
	p_frames: Array,
	p_total_length_m: float,
	p_options: Dictionary
) -> Variant:
	var spacing := float(p_options[OPTION_RESET_ANCHOR_SPACING_M])
	var candidate_stations: Array = []
	var multiplier := 0
	while true:
		var station := float(multiplier) * spacing
		if station >= p_total_length_m - GATE_STATION_TOLERANCE_M:
			candidate_stations.append(p_total_length_m)
			break
		candidate_stations.append(station)
		multiplier += 1

	var anchors: Array = []
	var last_frame_index := -1
	for station in candidate_stations:
		var frame_index := _nearest_frame_index(p_frames, float(station))
		if frame_index == last_frame_index:
			continue
		last_frame_index = frame_index
		var frame: Dictionary = p_frames[frame_index]
		var width := float(frame["width_m"])
		var clearance := width * 0.5
		if clearance < MIN_ANCHOR_EDGE_CLEARANCE_M:
			return {
				"refusal": _refuse(
					Refusal.RESET_ANCHOR_OFF_ROAD,
					"a reset anchor frame is too narrow for the documented edge clearance",
					{
						"frame_index": frame_index,
						"station_s": float(frame["s"]),
						"width_m": width,
						"edge_clearance_m": clearance,
						"minimum_edge_clearance_m": MIN_ANCHOR_EDGE_CLEARANCE_M,
					}
				)
			}
		if not _finite_vector3(frame["position"]) or not _finite_vector3(frame["forward"]) \
				or not _finite_vector3(frame["right"]) or not _finite_vector3(frame["up"]):
			return {
				"refusal": _refuse(
					Refusal.RESET_ANCHOR_UNRECOVERABLE,
					"a reset anchor frame carries nonfinite pose state",
					{"frame_index": frame_index, "station_s": float(frame["s"])}
				)
			}
		var anchor_index := anchors.size()
		anchors.append(
			ResetAnchor.make(
				anchor_index,
				"anchor.%03d" % anchor_index,
				float(frame["s"]),
				frame_index,
				0.0,
				frame["position"],
				frame["forward"],
				frame["right"],
				frame["up"],
				width,
				clearance,
				spacing
			)
		)
	return anchors


static func _build_start_grid(
	p_table: RoadTransportFrame.FrameTable,
	p_frames: Array,
	p_total_length_m: float,
	p_options: Dictionary
) -> Variant:
	var columns := int(p_options[OPTION_GRID_COLUMNS])
	var rows := int(p_options[OPTION_GRID_ROWS])
	var column_spacing := float(p_options[OPTION_GRID_COLUMN_SPACING_M])
	var row_spacing := float(p_options[OPTION_GRID_ROW_SPACING_M])
	var max_slots := int(p_options[OPTION_GRID_MAX_SLOTS])
	var slot_count := mini(columns * rows, max_slots)
	if slot_count <= 0:
		return {
			"refusal": _refuse(
				Refusal.BAD_GRID,
				"the start grid has no slots",
				{"columns": columns, "rows": rows, "grid_max_slots": max_slots}
			)
		}

	var grid_line_station := p_total_length_m if p_table.closed else 0.0
	var first_frame: Dictionary = p_frames[0]
	var slots: Array = []
	for slot_index in range(slot_count):
		var row := slot_index / columns
		var column := slot_index % columns
		var row_distance := float(row + 1) * row_spacing
		var station_s := grid_line_station - row_distance
		var on_table := true
		var frame_index := 0
		var position: Vector3
		var forward: Vector3
		var right: Vector3
		var up: Vector3
		var width: float
		if p_table.closed:
			if station_s < -GATE_STATION_TOLERANCE_M:
				return {
					"refusal": _refuse(
						Refusal.BAD_GRID,
						"the start grid does not fit on the closed course behind the start/finish line",
						{
							"row": row,
							"station_s": station_s,
							"total_length_m": p_total_length_m,
						}
					)
				}
			frame_index = _nearest_frame_index(p_frames, station_s)
			var frame: Dictionary = p_frames[frame_index]
			position = frame["position"]
			forward = frame["forward"]
			right = frame["right"]
			up = frame["up"]
			width = float(frame["width_m"])
		else:
			on_table = false
			position = (
				(first_frame["position"] as Vector3)
				- (first_frame["forward"] as Vector3) * row_distance
			)
			forward = first_frame["forward"]
			right = first_frame["right"]
			up = first_frame["up"]
			width = float(first_frame["width_m"])

		var lateral := (float(column) - float(columns - 1) * 0.5) * column_spacing
		var slot_position := position + (right as Vector3) * lateral
		var clearance := width * 0.5 - absf(lateral)
		if clearance < MIN_GRID_EDGE_CLEARANCE_M:
			return {
				"refusal": _refuse(
					Refusal.BAD_GRID,
					"a start-grid slot leaves less than the documented edge clearance",
					{
						"slot_index": slot_index,
						"row": row,
						"column": column,
						"lateral_m": lateral,
						"width_m": width,
						"edge_clearance_m": clearance,
						"minimum_edge_clearance_m": MIN_GRID_EDGE_CLEARANCE_M,
					}
				)
			}
		slots.append(
			GridSlot.make(
				slot_index,
				row,
				column,
				station_s,
				lateral,
				slot_position,
				forward,
				right,
				up,
				width,
				clearance,
				frame_index,
				on_table
			)
		)

	var participant_order: Array = []
	for slot_index in range(slots.size()):
		participant_order.append(slot_index)
	return StartGrid.make(
		columns,
		rows,
		column_spacing,
		row_spacing,
		grid_line_station,
		slots,
		participant_order
	)


static func _check_gates_clear_of_grid(p_gates: Array, p_grid: StartGrid) -> Dictionary:
	if p_gates.is_empty() or p_grid.slots.is_empty():
		return {}
	var first_slot: GridSlot = p_grid.slots[0]
	var last_slot: GridSlot = p_grid.slots[p_grid.slots.size() - 1]
	# Slots are row-major: row 0 is the front row, so the first slot has the
	# largest station and the last slot the smallest.
	var grid_front_s := maxf(first_slot.station_s, last_slot.station_s) + CAR_HALF_LENGTH_M
	var grid_back_s := minf(first_slot.station_s, last_slot.station_s) - CAR_HALF_LENGTH_M
	for gate in p_gates:
		var station := (gate as Gate).station_s
		if station >= grid_back_s and station <= grid_front_s:
			return _refuse(
				Refusal.GATE_IN_GRID,
				"a checkpoint gate station lies inside the start-grid car span",
				{
					"gate_index": (gate as Gate).gate_index,
					"gate_station_s": station,
					"grid_back_s": grid_back_s,
					"grid_front_s": grid_front_s,
				}
			)
	return {}


static func _build_seam(
	p_table: RoadTransportFrame.FrameTable,
	p_frames: Array
) -> Dictionary:
	if not p_table.closed:
		return {}
	var seam: Dictionary = p_table.closed_seam
	return {
		"closed": true,
		"wrap_count": 1,
		"lap_length_m": p_table.total_length_m,
		"wrap_station_m": p_table.total_length_m,
		"start_sample_index": 0,
		"end_sample_index": p_frames.size() - 1,
		"start_s": 0.0,
		"end_s": p_table.total_length_m,
		"position_error_m": float(seam.get("position_error_m", 0.0)),
		"tangent_error_rad": float(seam.get("tangent_error_rad", 0.0)),
		"residual_roll_deg": float(seam.get("residual_roll_deg", 0.0)),
	}


# --- Small utilities ----------------------------------------------------------


static func _nearest_frame_index(p_frames: Array, p_station: float) -> int:
	if p_frames.is_empty():
		return -1
	var low := 0
	var high := p_frames.size() - 1
	while low < high:
		var middle := (low + high) / 2
		var middle_station := float((p_frames[middle] as Dictionary)["s"])
		if middle_station < p_station:
			low = middle + 1
		else:
			high = middle
	var index := low
	if index > 0:
		var previous_station := float((p_frames[index - 1] as Dictionary)["s"])
		var current_station := float((p_frames[index] as Dictionary)["s"])
		if absf(p_station - previous_station) <= absf(p_station - current_station):
			index = index - 1
	return clampi(index, 0, p_frames.size() - 1)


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
		"progress": null,
	}
