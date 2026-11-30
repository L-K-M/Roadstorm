class_name CourseTunnelGenerator
extends RefCounted

## Deterministic tunnel shell generator for an open or closed
## `RoadTransportFrame.FrameTable`.
##
## This is the bounded M2.4 tunnel slice. It finds the maximal contiguous
## ranges of frames whose table metadata is tagged as tunnel, and sweeps a
## hollow half-cylinder shell around the road corridor over each range. The
## shell has an interior surface facing the road, an exterior surface, two
## springline lips at road level, and a flat annular entrance cap and exit cap
## at the range ends. It emits plain `CourseGeneratorMesh` data inside one
## `CourseGeneratorElement`; it builds no `ArrayMesh`, collision, materials,
## scene nodes, lighting, cliff, bridge, tree, sign or barrier geometry, and
## it does not claim M2.4 or milestone acceptance.
##
## Tunnel tagging policy. A frame is a tunnel frame when its `section_id` is
## in the explicit `tunnel_section_ids` option, or, when that option is empty,
## when a case-insensitive `tunnel` substring appears in its `section_id` or
## `surface_id`. The Riviera Run section `riviera.12_cliff_tunnel` matches by
## `section_id`. Runs are maximal contiguous frame ranges in station order; a
## range that crosses a closed seam is therefore represented as two capped
## shells rather than one cyclic shell, so every shell keeps its caps. A run
## of fewer than two frames is refused as degenerate geometry.
##
## Cross-section. For each frame the shell uses an inner radius
## `width_m/2 + wall_clearance_m` and an outer radius `inner + wall_thickness_m`.
## The arch is a half-circle in the frame's right/up plane from the right
## springline at road level to the left springline at road level, sampled into
## `arch_segments` panels. The shell follows the frame elevation, grade and
## bank. The entrance cap faces the negative frame forward and the exit cap
## faces the positive frame forward of their end rows.

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseGeneratorContract := preload("res://src/course/generators/course_generator_contract.gd")
const CourseGeneratorMesh := preload("res://src/course/generators/course_generator_mesh.gd")
const CourseGeneratorElement := preload("res://src/course/generators/course_generator_element.gd")

const RESULT_SCHEMA := "roadstorm.course_tunnel.v1"

const OPTION_TUNNEL_SECTION_IDS := "tunnel_section_ids"
const OPTION_WALL_CLEARANCE_M := "wall_clearance_m"
const OPTION_WALL_THICKNESS_M := "wall_thickness_m"
const OPTION_ARCH_SEGMENTS := "arch_segments"
const OPTION_MAX_DRAW_DISTANCE_M := "max_draw_distance_m"
const OPTION_KEYS: Array = [
	OPTION_TUNNEL_SECTION_IDS,
	OPTION_WALL_CLEARANCE_M,
	OPTION_WALL_THICKNESS_M,
	OPTION_ARCH_SEGMENTS,
	OPTION_MAX_DRAW_DISTANCE_M,
]

const DEFAULT_WALL_CLEARANCE_M := 1.0
const DEFAULT_WALL_THICKNESS_M := 0.6
const DEFAULT_ARCH_SEGMENTS := 12
const DEFAULT_MAX_DRAW_DISTANCE_M := 400.0
const MIN_ARCH_SEGMENTS := 3


## Generates the tunnel shells. On success returns
## `{ok:true, code:0, code_name:"none", error:"", diagnostic:<summary>,
## tunnel:TunnelResult}`. `tunnel.element` is null when no frame is tagged as
## a tunnel; `tunnel.runs` is then empty. On failure returns a structured
## refusal with `tunnel:null` and no partial mesh.
static func generate(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	var table_error := CourseGeneratorContract.validate_frame_table(p_table)
	if not table_error.is_empty():
		table_error["tunnel"] = null
		return table_error
	var table: RoadTransportFrame.FrameTable = p_table

	var options_result := CourseGeneratorContract.resolve_options(
		p_options, OPTION_KEYS, _default_options()
	)
	if not bool(options_result["ok"]):
		options_result["tunnel"] = null
		return options_result
	var options: Dictionary = options_result["options"]

	var section_ids_result := CourseGeneratorContract.read_string_array(
		options[OPTION_TUNNEL_SECTION_IDS], OPTION_TUNNEL_SECTION_IDS
	)
	if not bool(section_ids_result["ok"]):
		return _option_refusal(section_ids_result, OPTION_TUNNEL_SECTION_IDS)
	var section_ids: Array[String] = section_ids_result["value"]

	var clearance_result := CourseGeneratorContract.read_nonnegative_finite_number(
		options[OPTION_WALL_CLEARANCE_M], OPTION_WALL_CLEARANCE_M
	)
	if not bool(clearance_result["ok"]):
		return _option_refusal(clearance_result, OPTION_WALL_CLEARANCE_M)
	var clearance := float(clearance_result["value"])

	var thickness_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_WALL_THICKNESS_M], OPTION_WALL_THICKNESS_M
	)
	if not bool(thickness_result["ok"]):
		return _option_refusal(thickness_result, OPTION_WALL_THICKNESS_M)
	var thickness := float(thickness_result["value"])

	var segments_result := CourseGeneratorContract.read_positive_int(
		options[OPTION_ARCH_SEGMENTS], OPTION_ARCH_SEGMENTS
	)
	if not bool(segments_result["ok"]):
		return _option_refusal(segments_result, OPTION_ARCH_SEGMENTS)
	var segments := int(segments_result["value"])
	if segments < MIN_ARCH_SEGMENTS:
		return _refuse(
			CourseGeneratorContract.Refusal.BAD_OPTIONS,
			"%s must be at least %d" % [OPTION_ARCH_SEGMENTS, MIN_ARCH_SEGMENTS],
			{"received": segments, "minimum": MIN_ARCH_SEGMENTS},
			"tunnel"
		)

	var max_draw_result := CourseGeneratorContract.read_positive_finite_number(
		options[OPTION_MAX_DRAW_DISTANCE_M], OPTION_MAX_DRAW_DISTANCE_M
	)
	if not bool(max_draw_result["ok"]):
		return _option_refusal(max_draw_result, OPTION_MAX_DRAW_DISTANCE_M)
	var max_draw := float(max_draw_result["value"])

	var frames: Array = table.frames
	var runs := _find_runs(frames, section_ids)
	var run_objects: Array[TunnelRun] = []
	var builder := CourseGeneratorMesh.Builder.new()
	var surface_interior := builder.add_surface("tunnel_interior")
	var surface_exterior := builder.add_surface("tunnel_exterior")
	var surface_springline := builder.add_surface("tunnel_springline")
	var surface_entrance := builder.add_surface("tunnel_entrance_cap")
	var surface_exit := builder.add_surface("tunnel_exit_cap")

	for run_index in range(runs.size()):
		var run_frames: Array = runs[run_index]
		if run_frames.size() < 2:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"a tunnel run needs at least two frames to form a capped shell",
				{"run_index": run_index, "frame_count": run_frames.size()},
				"tunnel"
			)
		var run_stats := _build_run(
			run_frames,
			run_index,
			segments,
			clearance,
			thickness,
			builder,
			surface_interior,
			surface_exterior,
			surface_springline,
			surface_entrance,
			surface_exit
		)
		if run_stats.is_empty():
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"a tunnel shell produced invalid mesh data",
				{"run_index": run_index},
				"tunnel"
			)
		var run := TunnelRun.new()
		run._run_index = run_index
		run._start_frame_index = int(run_frames[0]["index"])
		run._end_frame_index = int(run_frames[run_frames.size() - 1]["index"])
		run._start_s = float(run_frames[0]["s"])
		run._end_s = float(run_frames[run_frames.size() - 1]["s"])
		var seen_sections := {}
		for frame in run_frames:
			seen_sections[str(frame["section_id"])] = true
		for section_id in seen_sections:
			run._section_ids.append(section_id)
		run._section_ids.sort()
		run._vertex_count = int(run_stats["vertex_count"])
		run._triangle_count = int(run_stats["triangle_count"])
		run._cap_triangle_count = int(run_stats["cap_triangle_count"])
		run_objects.append(run)

	var element: CourseGeneratorElement = null
	if not run_objects.is_empty():
		var mesh := builder.build()
		if mesh == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the combined tunnel shell produced invalid mesh data",
				{},
				"tunnel"
			)
		element = CourseGeneratorElement.make(
			"tunnel",
			"tunnel",
			[mesh],
			["medium"],
			[max_draw],
			max_draw,
			[{"transform": Transform3D(), "variation": 0}]
		)
		if element == null:
			return _refuse(
				CourseGeneratorContract.Refusal.DEGENERATE_GEOMETRY,
				"the tunnel element descriptor is inconsistent",
				{},
				"tunnel"
			)

	var result := TunnelResult.new()
	result._element = element
	result._runs = run_objects
	result._wall_clearance_m = clearance
	result._wall_thickness_m = thickness
	result._arch_segments = segments
	result._tunnel_section_ids = section_ids
	return {
		"ok": true,
		"code": CourseGeneratorContract.Refusal.NONE,
		"code_name": CourseGeneratorContract.refusal_name(CourseGeneratorContract.Refusal.NONE),
		"error": "",
		"diagnostic": result.summary(),
		"tunnel": result,
	}


# --- Construction -------------------------------------------------------------


static func _find_runs(p_frames: Array, p_section_ids: Array[String]) -> Array:
	var runs: Array = []
	var current: Array = []
	for frame in p_frames:
		if _is_tunnel_frame(frame, p_section_ids):
			current.append(frame)
		else:
			if not current.is_empty():
				runs.append(current)
				current = []
	if not current.is_empty():
		runs.append(current)
	return runs


static func _is_tunnel_frame(p_frame: Dictionary, p_section_ids: Array[String]) -> bool:
	if not p_section_ids.is_empty():
		return p_section_ids.has(str(p_frame["section_id"]))
	var section := str(p_frame["section_id"]).to_lower()
	var surface := str(p_frame["surface_id"]).to_lower()
	return section.contains("tunnel") or surface.contains("tunnel")


static func _build_run(
	p_frames: Array,
	p_run_index: int,
	p_segments: int,
	p_clearance: float,
	p_thickness: float,
	p_builder: CourseGeneratorMesh.Builder,
	p_surface_interior: int,
	p_surface_exterior: int,
	p_surface_springline: int,
	p_surface_entrance: int,
	p_surface_exit: int
) -> Dictionary:
	var row_count := p_frames.size()
	var ring_count := p_segments + 1
	var inner_positions: Array = []
	var outer_positions: Array = []
	var inner_normals: Array = []
	var outer_normals: Array = []
	var inner_indices: Array = []
	var outer_indices: Array = []

	for row in p_frames:
		var half_width := float(row["width_m"]) * 0.5
		var inner_radius := half_width + p_clearance
		var outer_radius := inner_radius + p_thickness
		var station := float(row["s"])
		var row_inner_positions := []
		var row_outer_positions := []
		var row_inner_normals := []
		var row_outer_normals := []
		var row_inner_indices := []
		var row_outer_indices := []
		for angle_index in range(ring_count):
			var angle := PI * float(angle_index) / float(p_segments)
			var radial: Vector3 = (
				row["right"] * cos(angle) + row["up"] * sin(angle)
			)
			if not _finite_vector3(radial) or radial.length_squared() <= 0.0:
				return {}
			var inner_position: Vector3 = row["position"] + radial * inner_radius
			var outer_position: Vector3 = row["position"] + radial * outer_radius
			var uv := Vector2(float(angle_index) / float(p_segments), station)
			row_inner_positions.append(inner_position)
			row_outer_positions.append(outer_position)
			row_inner_normals.append(-radial)
			row_outer_normals.append(radial)
			row_inner_indices.append(p_builder.add_vertex(
				inner_position, -radial, uv, p_surface_interior
			))
			row_outer_indices.append(p_builder.add_vertex(
				outer_position, radial, uv, p_surface_exterior
			))
		inner_positions.append(row_inner_positions)
		outer_positions.append(row_outer_positions)
		inner_normals.append(row_inner_normals)
		outer_normals.append(row_outer_normals)
		inner_indices.append(row_inner_indices)
		outer_indices.append(row_outer_indices)

	for row_index in range(row_count - 1):
		var next_index := row_index + 1
		var up_average := (
			(p_frames[row_index]["up"] as Vector3) + (p_frames[next_index]["up"] as Vector3)
		)
		if up_average.length_squared() <= 0.0:
			return {}
		var springline_normal := -up_average.normalized()
		for angle_index in range(p_segments):
			var next_angle := angle_index + 1
			var mid_radial := (
				(inner_normals[row_index][angle_index] as Vector3) * -1.0
				+ (inner_normals[row_index][next_angle] as Vector3) * -1.0
			)
			if mid_radial.length_squared() <= 0.0:
				return {}
			mid_radial = mid_radial.normalized()
			# Interior surface faces the road centre.
			p_builder.add_quad(
				int(inner_indices[row_index][angle_index]),
				int(inner_indices[row_index][next_angle]),
				int(inner_indices[next_index][next_angle]),
				int(inner_indices[next_index][angle_index]),
				-mid_radial
			)
			# Exterior surface faces away from the road centre.
			p_builder.add_quad(
				int(outer_indices[row_index][angle_index]),
				int(outer_indices[row_index][next_angle]),
				int(outer_indices[next_index][next_angle]),
				int(outer_indices[next_index][angle_index]),
				mid_radial
			)
		# Springline lips at both road-level edges.
		p_builder.add_quad(
			int(inner_indices[row_index][0]),
			int(outer_indices[row_index][0]),
			int(outer_indices[next_index][0]),
			int(inner_indices[next_index][0]),
			springline_normal
		)
		p_builder.add_quad(
			int(inner_indices[row_index][p_segments]),
			int(outer_indices[row_index][p_segments]),
			int(outer_indices[next_index][p_segments]),
			int(inner_indices[next_index][p_segments]),
			springline_normal
		)

	var entrance_count := _add_cap(
		p_builder,
		inner_positions[0],
		outer_positions[0],
		-(p_frames[0]["forward"] as Vector3),
		p_surface_entrance
	)
	if entrance_count < 0:
		return {}
	var exit_count := _add_cap(
		p_builder,
		inner_positions[row_count - 1],
		outer_positions[row_count - 1],
		(p_frames[row_count - 1]["forward"] as Vector3),
		p_surface_exit
	)
	if exit_count < 0:
		return {}

	var vertex_count := row_count * 2 * ring_count + 2 * 2 * ring_count
	var tube_triangle_count := (row_count - 1) * (2 * p_segments + 2) * 2
	var cap_triangle_count := 2 * p_segments * 2
	return {
		"vertex_count": vertex_count,
		"triangle_count": tube_triangle_count + cap_triangle_count,
		"cap_triangle_count": cap_triangle_count,
	}


## Adds one flat annular cap. The cap duplicates the end ring positions with
## the supplied outward normal (negative forward at an entrance, positive
## forward at an exit). Returns the number of triangles added, or -1 on
## invalid data.
static func _add_cap(
	p_builder: CourseGeneratorMesh.Builder,
	p_inner_positions: Array,
	p_outer_positions: Array,
	p_cap_normal: Vector3,
	p_surface: int
) -> int:
	var ring_count := p_inner_positions.size()
	if ring_count < 2 or p_outer_positions.size() != ring_count:
		return -1
	var cap_normal := p_cap_normal
	if cap_normal.length_squared() <= 0.0:
		return -1
	cap_normal = cap_normal.normalized()
	var inner_indices := []
	var outer_indices := []
	for angle_index in range(ring_count):
		var inner_position: Vector3 = p_inner_positions[angle_index]
		var outer_position: Vector3 = p_outer_positions[angle_index]
		if not _finite_vector3(inner_position) or not _finite_vector3(outer_position):
			return -1
		var uv: Vector2 = Vector2(
			float(angle_index) / float(ring_count - 1),
			0.0
		)
		inner_indices.append(p_builder.add_vertex(
			inner_position, cap_normal, uv, p_surface
		))
		outer_indices.append(p_builder.add_vertex(
			outer_position, cap_normal, uv, p_surface
		))
	for angle_index in range(ring_count - 1):
		var next_angle := angle_index + 1
		p_builder.add_quad(
			int(inner_indices[angle_index]),
			int(outer_indices[angle_index]),
			int(outer_indices[next_angle]),
			int(inner_indices[next_angle]),
			cap_normal
		)
	return (ring_count - 1) * 2


# --- Result containers --------------------------------------------------------


## One maximal contiguous tunnel-tagged frame range and its shell counts.
class TunnelRun extends RefCounted:
	var _run_index := 0
	var _start_frame_index := 0
	var _end_frame_index := 0
	var _start_s := 0.0
	var _end_s := 0.0
	var _section_ids: Array[String] = []
	var _vertex_count := 0
	var _triangle_count := 0
	var _cap_triangle_count := 0

	var run_index: int: get = _get_run_index
	var start_frame_index: int: get = _get_start_frame_index
	var end_frame_index: int: get = _get_end_frame_index
	var start_s: float: get = _get_start_s
	var end_s: float: get = _get_end_s
	var section_ids: Array[String]: get = _get_section_ids
	var vertex_count: int: get = _get_vertex_count
	var triangle_count: int: get = _get_triangle_count
	var cap_triangle_count: int: get = _get_cap_triangle_count


	func _get_run_index() -> int:
		return _run_index

	func _get_start_frame_index() -> int:
		return _start_frame_index

	func _get_end_frame_index() -> int:
		return _end_frame_index

	func _get_start_s() -> float:
		return _start_s

	func _get_end_s() -> float:
		return _end_s

	func _get_section_ids() -> Array[String]:
		return _section_ids.duplicate()

	func _get_vertex_count() -> int:
		return _vertex_count

	func _get_triangle_count() -> int:
		return _triangle_count

	func _get_cap_triangle_count() -> int:
		return _cap_triangle_count


## Successful tunnel result: the shared element descriptor (null when no run
## matched) and the per-run records.
class TunnelResult extends RefCounted:
	var _element: CourseGeneratorElement
	var _runs: Array[TunnelRun] = []
	var _wall_clearance_m := 0.0
	var _wall_thickness_m := 0.0
	var _arch_segments := 0
	var _tunnel_section_ids: Array[String] = []

	var element: CourseGeneratorElement: get = _get_element
	var runs: Array[TunnelRun]: get = _get_runs
	var run_count: int: get = _get_run_count
	var wall_clearance_m: float: get = _get_wall_clearance_m
	var wall_thickness_m: float: get = _get_wall_thickness_m
	var arch_segments: int: get = _get_arch_segments


	func _get_element() -> CourseGeneratorElement:
		return _element

	func _get_runs() -> Array[TunnelRun]:
		var out: Array[TunnelRun] = []
		for run in _runs:
			out.append(run)
		return out

	func _get_run_count() -> int:
		return _runs.size()

	func _get_wall_clearance_m() -> float:
		return _wall_clearance_m

	func _get_wall_thickness_m() -> float:
		return _wall_thickness_m

	func _get_arch_segments() -> int:
		return _arch_segments


	func summary() -> Dictionary:
		var runs := []
		for run in _runs:
			runs.append({
				"run_index": run.run_index,
				"start_frame_index": run.start_frame_index,
				"end_frame_index": run.end_frame_index,
				"start_s": run.start_s,
				"end_s": run.end_s,
				"section_ids": run.section_ids,
				"vertex_count": run.vertex_count,
				"triangle_count": run.triangle_count,
				"cap_triangle_count": run.cap_triangle_count,
			})
		return {
			"schema": "roadstorm.course_tunnel.v1",
			"wall_clearance_m": _wall_clearance_m,
			"wall_thickness_m": _wall_thickness_m,
			"arch_segments": _arch_segments,
			"tunnel_section_ids": _tunnel_section_ids.duplicate(),
			"run_count": _runs.size(),
			"runs": runs,
			"element": _element.summary() if _element != null else null,
		}


# --- Option and refusal helpers -----------------------------------------------


static func _default_options() -> Dictionary:
	return {
		OPTION_TUNNEL_SECTION_IDS: [],
		OPTION_WALL_CLEARANCE_M: DEFAULT_WALL_CLEARANCE_M,
		OPTION_WALL_THICKNESS_M: DEFAULT_WALL_THICKNESS_M,
		OPTION_ARCH_SEGMENTS: DEFAULT_ARCH_SEGMENTS,
		OPTION_MAX_DRAW_DISTANCE_M: DEFAULT_MAX_DRAW_DISTANCE_M,
	}


static func _option_refusal(p_result: Dictionary, p_label: String) -> Dictionary:
	var refusal := refuse(
		CourseGeneratorContract.Refusal.BAD_OPTIONS,
		"%s is not a valid generator option" % p_label,
		{"option": p_label, "received": str(p_result.get("value", ""))}
	)
	refusal["tunnel"] = null
	return refusal


static func _refuse(
	p_code: int,
	p_error: String,
	p_diagnostic: Dictionary,
	p_result_key: String
) -> Dictionary:
	var refusal := refuse(p_code, p_error, p_diagnostic)
	refusal[p_result_key] = null
	return refusal


static func refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return CourseGeneratorContract.refuse(p_code, p_error, p_diagnostic)


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)
