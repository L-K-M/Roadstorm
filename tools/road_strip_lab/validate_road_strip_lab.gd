extends SceneTree
## Bounded headless validator for the provisional RoadStripBaker OPEN slice.
##
## Three canonical synthetic frames at stations 0/10/20 with forward -Z,
## right +X and up +Y produce two one-segment chunks. The validator checks the
## real ArrayMesh and ConcavePolygonShape3D resources, ordered metadata, UVs,
## bit-exact shared boundary row, the two structured refusals, and one-sided
## Jolt support for a downward ray from above. It is not M2.1 acceptance.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")

const COURSE_ID := "road_strip_lab"
const REVISION := "r1"
const WIDTH_M := 4.0
const STATIONS := [0.0, 10.0, 20.0]
const RAY_HEIGHT_M := 5.0
const HIT_TOLERANCE_M := 0.0001
## The committed rounded non-planar closed fixture, sampled coarsely enough
## that the lab stays fast and finely enough to exercise several chunks.
const ROUNDED_CLOSED_FIXTURE := "res://tools/road_frame_lab/fixtures/road_frame_closed_loop_rounded.json"
const CLOSED_SPACING_M := 8.0
## Documented limits, independent of the baker's tuning constants.
const OVERLAP_MAX_M := 0.001
const OVERLAP_MAX_CHORD_FRACTION := 0.25
const OVERLAP_MIN_M := 0.0001
## Slack for asserting that a collision sliver stays within the documented
## millimetre overlap after float32 vertex storage.
const OVERLAP_TOLERANCE_M := 1.0e-5
const MESH_NORMAL_TOLERANCE := 0.001
const SUPPORT_NORMAL_MIN_Y := 0.999
## The rounded closed fixture is banked and pitched, so its road-top normal is
## not world-vertical. This floor matches the GroundSupportProbe legal-normal
## envelope (world-up dot >= 0.5) rather than the flat open fixture's 0.999.
const CLOSED_SUPPORT_NORMAL_MIN_UP_DOT := 0.5


class Probe extends RefCounted:
	var cases := 0
	var checks := 0
	var failures: Array[String] = []

	func check(condition: bool, message: String) -> bool:
		checks += 1
		if condition:
			return true
		failures.append(message)
		return false

	func equal(actual: Variant, expected: Variant, message: String) -> bool:
		return check(
			actual == expected,
			"%s (got %s expected %s)" % [message, str(actual), str(expected)]
		)

	func summary() -> Dictionary:
		return {
			"cases": cases,
			"checks": checks,
			"failed": failures.size(),
			"pass": failures.is_empty(),
		}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var probe := Probe.new()
	var table := _frame_table()
	var chunks := _check_bake(probe, table)
	_check_refusals(probe, table)
	_check_short_seam(probe, [0.0, 0.002, 1.002], 0.0005)
	_check_short_seam(probe, [0.0, 0.0002, 1.0002], 0.0)
	if chunks.size() == 2:
		await _check_physics(probe, chunks)
	else:
		probe.check(false, "physics checks need exactly two baked chunks")
	await _check_closed(probe)

	for failure in probe.failures:
		print("ROAD_STRIP_LAB_FAIL ", failure)
	var summary := probe.summary()
	print("ROAD_STRIP_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", summary["checks"], " CHECKS_FAILED=", summary["failed"])
	quit(0 if bool(summary["pass"]) else 1)


func _minimal_frame(index: int, station: float, position: Vector3) -> Dictionary:
	return {
		"index": index,
		"s": station,
		"position": position,
		"forward": Vector3(0.0, 0.0, -1.0),
		"right": Vector3(1.0, 0.0, 0.0),
		"up": Vector3(0.0, 1.0, 0.0),
		"basis": Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK),
		"width_m": WIDTH_M,
		"bank_deg": 0.0,
		"grade_dy_ds": 0.0,
		"span_index": index,
		"span_t": 0.0,
		"section_id": "straight",
		"surface_id": "asphalt",
		"sample_role": "interior",
	}


func _frame_table(stations: Array = STATIONS) -> RoadTransportFrame.FrameTable:
	var frames: Array = []
	for index in range(stations.size()):
		var section_id := "straight"
		var surface_id := "asphalt"
		if index == 1:
			section_id = "marker"
			surface_id = "gravel"
		frames.append({
			"index": index,
			"s": stations[index],
			"position": Vector3(0.0, 0.0, -float(stations[index])),
			"forward": Vector3(0.0, 0.0, -1.0),
			"right": Vector3(1.0, 0.0, 0.0),
			"up": Vector3(0.0, 1.0, 0.0),
			"basis": Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK),
			"width_m": WIDTH_M,
			"bank_deg": 0.0,
			"grade_dy_ds": 0.0,
			"span_index": index,
			"span_t": 0.0,
			"section_id": section_id,
			"surface_id": surface_id,
			"sample_role": "interior",
		})
	return RoadTransportFrame.FrameTable.make(
		COURSE_ID, REVISION, float(stations[1]), float(stations.back()), {}, frames
	)


func _check_bake(probe: Probe, table: RoadTransportFrame.FrameTable) -> Array:
	probe.cases += 1
	var result := RoadStripBaker.bake_open_strip(
		table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 1}
	)
	if not probe.check(bool(result.get("ok", false)), "bake accepted the open table"):
		return []
	var chunks: Array = result["chunks"]
	var bake: RoadStripBaker.Bake = result["bake"]
	probe.equal(chunks.size(), 2, "chunk count")
	probe.equal(bake.shared_boundary_count, 1, "shared boundary count")
	probe.equal(bake.segment_count, 2, "bake segment count")
	probe.equal(bake.vertex_count(), 8, "bake visual vertex count")
	probe.equal(bake.triangle_count(), 4, "bake visual triangle count")
	var diagnostic: Dictionary = result["diagnostic"]
	probe.equal(
		diagnostic.get("collision_seam_policy", ""),
		RoadStripBaker.COLLISION_SEAM_POLICY,
		"bake diagnostic carries the collision seam policy"
	)

	for chunk_index in range(chunks.size()):
		var chunk: RoadStripBaker.Chunk = chunks[chunk_index]
		_check_chunk(probe, chunk, chunk_index, STATIONS.size())

	if chunks.size() == 2:
		var first: PackedVector3Array = (
			(chunks[0] as RoadStripBaker.Chunk).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		)
		var second: PackedVector3Array = (
			(chunks[1] as RoadStripBaker.Chunk).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		)
		probe.check(
			first[2] == second[0] and first[3] == second[1],
			"shared boundary row is bit-exact in both chunks"
		)
		var first_uv: PackedVector2Array = (
			(chunks[0] as RoadStripBaker.Chunk).mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		)
		var second_uv: PackedVector2Array = (
			(chunks[1] as RoadStripBaker.Chunk).mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		)
		probe.check(
			first_uv[2] == second_uv[0] and first_uv[3] == second_uv[1],
			"shared boundary UV row is bit-exact in both chunks"
		)
	return chunks


func _check_chunk(
	probe: Probe, chunk: RoadStripBaker.Chunk, chunk_index: int, frame_count: int
) -> void:
	var label := "chunk %d" % chunk_index
	probe.check(chunk.mesh is ArrayMesh, label + " mesh is an ArrayMesh")
	probe.equal(chunk.vertex_count(), 4, label + " vertex_count")
	probe.equal(chunk.triangle_count(), 2, label + " triangle_count")
	probe.equal(chunk.segment_count, 1, label + " segment_count")
	probe.equal(chunk.first_frame_index, chunk_index, label + " first frame")
	probe.equal(chunk.last_frame_index, chunk_index + 1, label + " last frame")

	var arrays: Array = chunk.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	probe.equal(vertices.size(), chunk.vertex_count(), label + " ARRAY_VERTEX size")
	probe.equal(indices.size(), 6, label + " index count")
	probe.equal(indices.size() / 3, 2, label + " index triangle count")

	var stations := [STATIONS[chunk_index], STATIONS[chunk_index + 1]]
	for row in range(vertices.size() / 2):
		var station: float = stations[row]
		probe.check(
			vertices[row * 2].is_equal_approx(Vector3(-WIDTH_M * 0.5, 0.0, -station)),
			label + " row %d left vertex" % row
		)
		probe.check(
			vertices[row * 2 + 1].is_equal_approx(Vector3(WIDTH_M * 0.5, 0.0, -station)),
			label + " row %d right vertex" % row
		)
		probe.check(
			normals[row * 2].distance_to(Vector3.UP) <= MESH_NORMAL_TOLERANCE
			and normals[row * 2 + 1].distance_to(Vector3.UP) <= MESH_NORMAL_TOLERANCE,
			label + " row %d up normal" % row
		)
		probe.check(uvs[row * 2] == Vector2(0.0, station), label + " row %d left UV" % row)
		probe.check(uvs[row * 2 + 1] == Vector2(1.0, station), label + " row %d right UV" % row)

	var shape: ConcavePolygonShape3D = chunk.shape
	if indices.size() == 6:
		for offset in [0, 3]:
			var cross: Vector3 = (
				vertices[indices[offset + 1]] - vertices[indices[offset]]
			).cross(vertices[indices[offset + 2]] - vertices[indices[offset]])
			probe.check(
				cross.dot(Vector3.UP) < 0.0,
				label + " triangle %d has clockwise road-top front" % (offset / 3)
			)
	probe.check(shape is ConcavePolygonShape3D, label + " shape is concave")
	probe.check(not shape.backface_collision, label + " backface_collision is false")
	probe.equal(
		chunk.summary()["face_count"],
		chunk.triangle_count(),
		label + " summary face_count stays the visual count"
	)
	probe.equal(
		chunk.summary()["collision_triangle_count"],
		chunk.collision_triangle_count(),
		label + " summary collision_triangle_count"
	)
	probe.check(
		chunk.collision_triangle_count() >= chunk.triangle_count(),
		label + " collision soup covers every visual triangle"
	)
	var faces: PackedVector3Array = shape.get_faces()
	probe.equal(
		faces.size(),
		chunk.collision_triangle_count() * 3,
		label + " concave face vertex count"
	)
	for offset in range(mini(faces.size(), indices.size())):
		probe.check(
			faces[offset] == vertices[indices[offset]],
			label + " collision prefix face %d matches mesh index" % offset
		)
	_check_collision_slivers(
		probe, label, vertices, indices, faces, chunk, frame_count
	)

	var segments: Array = chunk.segments()
	probe.equal(segments.size(), 1, label + " segment metadata count")
	if segments.size() == 1:
		var segment: Dictionary = segments[0]
		var expected_section := "straight" if chunk_index == 0 else "marker"
		var expected_surface := "asphalt" if chunk_index == 0 else "gravel"
		probe.equal(segment["segment_index"], chunk_index, label + " segment_index")
		probe.equal(segment["start_frame_index"], chunk_index, label + " start_frame_index")
		probe.equal(segment["chunk_segment_index"], 0, label + " chunk_segment_index")
		probe.equal(segment["s_start"], stations[0], label + " s_start")
		probe.equal(segment["s_end"], stations[1], label + " s_end")
		probe.equal(segment["section_id"], expected_section, label + " section_id")
		probe.equal(segment["surface_id"], expected_surface, label + " surface_id")
		probe.equal(segment["triangle_count"], 2, label + " metadata triangle_count")
		probe.equal(segment["index_base"], 0, label + " index_base")
		probe.equal(segment["row_vertex_base"], 0, label + " row_vertex_base")
		probe.check(
			String(segment["section_id"]) != "marker" or chunk_index == 1,
			label + " distinct frame1 section reaches the second chunk"
		)


func _check_collision_slivers(
	probe: Probe,
	p_label: String,
	p_vertices: PackedVector3Array,
	p_indices: PackedInt32Array,
	p_faces: PackedVector3Array,
	p_chunk: RoadStripBaker.Chunk,
	p_frame_count: int
) -> void:
	## Focused invariants for the collision-only seam remedy: the visual
	## triangles are an exact prefix, each interior boundary adds one bounded
	## sliver quad, every sliver triangle faces the road top, and each new
	## vertex is a small outward translation of a real row.
	var extra_offset := p_indices.size()
	var extra_count := p_faces.size() - extra_offset
	probe.check(extra_count >= 0, p_label + " collision soup keeps its visual prefix")
	probe.equal(extra_count % 3, 0, p_label + " collision-only faces are whole triangles")
	var expected_slivers := 0
	if p_chunk.first_frame_index > 0:
		expected_slivers += 1
	if p_chunk.last_frame_index < p_frame_count - 1:
		expected_slivers += 1
	probe.equal(
		extra_count / 3,
		expected_slivers * 2,
		p_label + " one sliver quad per interior boundary"
	)
	# Slivers are appended start boundary first, then end boundary, two
	# triangles each. Each one closes one interior boundary, so the documented
	# cap and floor can be asserted against this chunk's own adjacent chord.
	var boundaries: Array[String] = []
	if p_chunk.first_frame_index > 0:
		boundaries.append("start")
	if p_chunk.last_frame_index < p_frame_count - 1:
		boundaries.append("end")
	var rows := p_vertices.size() / 2
	for sliver in range(expected_slivers):
		var base := extra_offset + sliver * 6
		if base + 6 > p_faces.size():
			break
		for triangle in range(2):
			var offset := base + triangle * 3
			var normal := (p_faces[offset + 1] - p_faces[offset]).cross(
				p_faces[offset + 2] - p_faces[offset]
			)
			probe.check(
				normal.is_finite() and normal.dot(Vector3.UP) < 0.0,
				p_label + " sliver %d triangle %d is finite, clockwise and non-degenerate"
				% [sliver, triangle]
			)
		var inside_chord := 0.0
		if boundaries[sliver] == "start" and rows >= 2:
			inside_chord = _mean_row_chord(p_vertices, 0, 1)
		elif boundaries[sliver] == "end" and rows >= 2:
			inside_chord = _mean_row_chord(p_vertices, rows - 2, rows - 1)
		var cap := minf(
			OVERLAP_MAX_M,
			OVERLAP_MAX_CHORD_FRACTION * inside_chord
		)
		for vertex_offset in range(base, base + 6):
			var vertex: Vector3 = p_faces[vertex_offset]
			if _is_visual_vertex(vertex, p_vertices):
				continue
			var displacement := _nearest_visual_distance(vertex, p_vertices)
			# Either no sliver at all, or one inside the documented band. The
			# floor keeps float32 from collapsing a sliver onto its row; the
			# cap keeps a short segment from being swamped.
			probe.check(
				displacement > 0.0
					and displacement >= OVERLAP_MIN_M - OVERLAP_TOLERANCE_M
					and displacement <= cap + OVERLAP_TOLERANCE_M,
				p_label + " sliver %d vertex stays inside the documented overlap band"
				% sliver
			)
	var visual := {}
	for vertex in p_vertices:
		visual[vertex] = true
	var fresh: Array[Vector3] = []
	for offset in range(extra_offset, p_faces.size()):
		var vertex := p_faces[offset]
		if not visual.has(vertex) and vertex not in fresh:
			fresh.append(vertex)
	probe.equal(
		fresh.size(),
		expected_slivers * 2,
		p_label + " sliver vertices form translated boundary rows"
	)
	var forward := Vector3(0.0, 0.0, -1.0)
	var min_projection := INF
	var max_projection := -INF
	for vertex in p_vertices:
		var projection := vertex.dot(forward)
		min_projection = minf(min_projection, projection)
		max_projection = maxf(max_projection, projection)
	var bound := OVERLAP_MAX_M + OVERLAP_TOLERANCE_M
	for vertex in fresh:
		var nearest := INF
		for visual_vertex in p_vertices:
			nearest = minf(nearest, vertex.distance_to(visual_vertex))
		probe.check(
			nearest > 0.0 and nearest <= bound,
			p_label + " sliver vertex stays within the millimetre overlap band"
		)
		var projection := vertex.dot(forward)
		var outward_end := projection - max_projection
		var outward_start := min_projection - projection
		probe.check(
			(outward_end > 0.0 and outward_end <= bound)
			or (outward_start > 0.0 and outward_start <= bound),
			p_label + " sliver vertex extends outward past its chunk boundary"
		)


## Mean left/right displacement between two rows of a chunk, matching the
## baker's own chord measure for the seam cap.
func _mean_row_chord(p_vertices: PackedVector3Array, p_a: int, p_b: int) -> float:
	var left: Vector3 = p_vertices[p_b * 2] - p_vertices[p_a * 2]
	var right: Vector3 = p_vertices[p_b * 2 + 1] - p_vertices[p_a * 2 + 1]
	if not left.is_finite() or not right.is_finite():
		return 0.0
	var chord := 0.5 * (left.length() + right.length())
	return chord if is_finite(chord) else 0.0


func _is_visual_vertex(p_vertex: Vector3, p_vertices: PackedVector3Array) -> bool:
	for visual_vertex in p_vertices:
		if visual_vertex == p_vertex:
			return true
	return false


func _nearest_visual_distance(p_vertex: Vector3, p_vertices: PackedVector3Array) -> float:
	var nearest := INF
	for visual_vertex in p_vertices:
		nearest = minf(nearest, p_vertex.distance_to(visual_vertex))
	return nearest


## An asymmetric fixture puts the short chord inside one chunk and outside
## the other. Measure each collision soup's reach past the shared row.
func _check_short_seam(probe: Probe, stations: Array, expected_overlap: float) -> void:
	probe.cases += 1
	var label := "short seam at %s m" % stations[1]
	var result := RoadStripBaker.bake_open_strip(
		_frame_table(stations), {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 1}
	)
	if not probe.check(bool(result.get("ok", false)), label + " bakes"):
		return
	var chunks: Array = result["chunks"]
	if not probe.equal(chunks.size(), 2, label + " chunk count"):
		return
	var seam_z := -float(stations[1])
	for index in range(chunks.size()):
		var chunk: RoadStripBaker.Chunk = chunks[index]
		var faces := chunk.shape.get_faces()
		var expected_extra_vertices := 6 if expected_overlap > 0.0 else 0
		probe.equal(
			faces.size(), 6 + expected_extra_vertices, label + " chunk %d collision vertices" % index
		)
		var reach := 0.0
		for vertex in faces:
			var outward: float = seam_z - vertex.z if index == 0 else vertex.z - seam_z
			reach = maxf(reach, outward)
		probe.check(
			absf(reach - expected_overlap) <= OVERLAP_TOLERANCE_M,
			"%s chunk %d extends %.6f m (expected %.6f m)" % [label, index, reach, expected_overlap]
		)


func _check_refusals(probe: Probe, table: RoadTransportFrame.FrameTable) -> void:
	probe.cases += 1
	var null_result := RoadStripBaker.bake_open_strip(null)
	probe.check(
		not bool(null_result.get("ok", true)), "null table is refused"
	)
	probe.equal(null_result.get("code_name", ""), "bad_table", "null table code")
	probe.check(null_result.get("bake", false) == null, "null table returns no bake")
	probe.equal((null_result.get("chunks", [1]) as Array).size(), 0, "null table returns no chunks")

	var zero_option := RoadStripBaker.bake_open_strip(
		table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 0}
	)
	probe.check(
		not bool(zero_option.get("ok", true)), "zero chunk option is refused"
	)
	probe.equal(zero_option.get("code_name", ""), "bad_options", "zero option code")
	probe.check(zero_option.get("bake", false) == null, "zero option returns no bake")

	var typed_option := RoadStripBaker.bake_open_strip(
		table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 1.5}
	)
	probe.check(
		not bool(typed_option.get("ok", true)), "non-integer chunk option is refused"
	)
	probe.equal(typed_option.get("code_name", ""), "bad_options", "typed option code")


func _check_physics(probe: Probe, chunks: Array) -> void:
	probe.cases += 1
	probe.equal(
		ProjectSettings.get_setting("physics/3d/physics_engine"),
		"Jolt Physics",
		"physics backend is Jolt"
	)
	var stage := Node3D.new()
	stage.name = "RoadStripLabStage"
	root.add_child(stage)
	for chunk_index in range(chunks.size()):
		var chunk: RoadStripBaker.Chunk = chunks[chunk_index]
		var body := StaticBody3D.new()
		body.name = "RoadStripChunk%d" % chunk_index
		var collision := CollisionShape3D.new()
		collision.shape = chunk.shape
		body.add_child(collision)
		stage.add_child(body)

	await physics_frame
	await physics_frame

	for z in [-5.0, -10.0, -15.0]:
		var space := stage.get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(
			Vector3(0.0, RAY_HEIGHT_M, z),
			Vector3(0.0, -RAY_HEIGHT_M, z)
		)
		query.hit_back_faces = false
		var hit := space.intersect_ray(query)
		if not probe.check(not hit.is_empty(), "downward ray at z=%s hits" % str(z)):
			continue
		probe.check(
			absf(float(hit["position"].y)) <= HIT_TOLERANCE_M,
			"ray at z=%s lands on the strip top" % str(z)
		)
		probe.check(
			float(hit["normal"].y) >= SUPPORT_NORMAL_MIN_Y,
			"ray at z=%s is supported from above" % str(z)
		)
	for chunk in chunks:
		probe.check(
			not (chunk as RoadStripBaker.Chunk).shape.backface_collision,
			"instantiated shape keeps backface_collision false"
		)

	root.remove_child(stage)
	stage.free()


## Closed-strip case. The committed rounded non-planar closed fixture goes
## through the real source -> arc -> closed-frame -> closed-strip pipeline.
## The lab asserts the closure row is laid out once and shared bit-exactly by
## the first and last chunks, every chunk boundary including the closure
## boundary carries the same collision-only slivers, and a real downward ray
## on the closure row is supported by the one-sided collision shapes.
func _check_closed(probe: Probe) -> void:
	probe.cases += 1
	var label := "closed strip"
	var text := FileAccess.get_file_as_string(ROUNDED_CLOSED_FIXTURE)
	if not probe.check(not text.is_empty(), label + " fixture is readable"):
		return
	var parsed: Variant = JSON.parse_string(text)
	if not probe.check(typeof(parsed) == TYPE_DICTIONARY, label + " fixture parses as JSON object"):
		return
	var document_result := RoadSourceDocument.parse_document(parsed)
	if not probe.check(bool(document_result.get("ok", false)), label + " source document parses"):
		return
	var arc_result := RoadArcSampler.build_uniform_table(
		document_result["document"], CLOSED_SPACING_M
	)
	if not probe.check(bool(arc_result.get("ok", false)), label + " arc table builds"):
		return
	var frame_result := RoadTransportFrame.build_closed_frame_table(arc_result["table"])
	if not probe.check(bool(frame_result.get("ok", false)), label + " closed frame table builds"):
		return
	var table: RoadTransportFrame.FrameTable = frame_result["frame_table"]
	probe.check(table.closed, label + " frame table is closed")
	var row_count := table.frame_count - 1
	probe.check(row_count >= 3, label + " has at least three unique rows")

	# The open baker keeps its explicit closed refusal.
	var open_refusal := RoadStripBaker.bake_open_strip(table)
	probe.check(not bool(open_refusal.get("ok", true)), label + " open baker refuses a closed table")
	probe.equal(
		open_refusal.get("code_name", ""), "closed_loop_unsupported",
		label + " open refusal code"
	)

	# The closed baker refuses a non-closed table.
	var not_closed := RoadStripBaker.bake_closed_strip(_frame_table())
	probe.check(not bool(not_closed.get("ok", true)), label + " closed baker refuses an open table")
	probe.equal(not_closed.get("code_name", ""), "not_closed", label + " not-closed refusal code")

	# It also refuses a closed table whose ordered seam pair does not coincide.
	var mismatch_frames := [
		_minimal_frame(0, 0.0, Vector3(0.0, 0.0, 0.0)),
		_minimal_frame(1, 1.0, Vector3(1.0, 0.0, 0.0)),
		_minimal_frame(2, 2.0, Vector3(1.0, 1.0, 0.0)),
		_minimal_frame(3, 3.0, Vector3(0.0, 0.0, 1.0)),
	]
	var mismatch_table := RoadTransportFrame.FrameTable.make(
		"closure_mismatch", "r1", 1.0, 3.0, {}, mismatch_frames, true,
		{"closed": true, "start_index": 0, "end_index": 3}
	)
	var mismatch := RoadStripBaker.bake_closed_strip(mismatch_table)
	probe.check(
		not bool(mismatch.get("ok", true)), label + " closed baker refuses a mismatched seam"
	)
	probe.equal(
		mismatch.get("code_name", ""), "closure_mismatch",
		label + " closure mismatch refusal code"
	)

	for k in [1, 1024]:
		probe.cases += 1
		var result := RoadStripBaker.bake_closed_strip(
			table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: k}
		)
		if not probe.check(bool(result.get("ok", false)), label + " bakes at k=%d" % k):
			continue
		_check_closed_bake(probe, result, table, row_count, k)

	if probe.failures.is_empty():
		var single := RoadStripBaker.bake_closed_strip(
			table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 1}
		)
		if single.get("ok", false):
			await _check_closed_physics(probe, single["chunks"], table)


func _check_closed_bake(
	probe: Probe,
	result: Dictionary,
	table: RoadTransportFrame.FrameTable,
	row_count: int,
	k: int
) -> void:
	var label := "closed k=%d" % k
	var bake: RoadStripBaker.Bake = result["bake"]
	var chunks: Array = result["chunks"]
	var expected_chunks := row_count if k == 1 else 1
	probe.equal(chunks.size(), expected_chunks, label + " chunk count")
	probe.equal(bake.closed, true, label + " bake is closed")
	probe.equal(bake.frame_count, row_count, label + " bake frame count is the unique row count")
	probe.equal(bake.source_frame_count, table.frame_count, label + " source frame count is preserved")
	probe.equal(bake.segment_count, row_count, label + " segment count equals the row count")
	probe.equal(bake.shared_boundary_count, chunks.size(), label + " shared boundary count is cyclic")
	probe.equal(bake.triangle_count(), row_count * 2, label + " visual triangle count")
	probe.equal(
		bake.vertex_count(), (row_count + chunks.size()) * 2, label + " bake vertex count"
	)
	var diagnostic: Dictionary = result["diagnostic"]
	probe.equal(
		diagnostic.get("closed_chunk_policy", ""),
		RoadStripBaker.CLOSED_CHUNK_POLICY,
		label + " diagnostic carries the closed chunk policy"
	)

	var expected_segments_per_chunk := 1 if k == 1 else row_count
	for chunk_index in range(chunks.size()):
		var chunk: RoadStripBaker.Chunk = chunks[chunk_index]
		var chunk_label := "%s chunk %d" % [label, chunk_index]
		probe.equal(chunk.closed, true, chunk_label + " is closed")
		probe.equal(chunk.segment_count, expected_segments_per_chunk, chunk_label + " segment count")
		probe.equal(
			chunk.vertex_count(), (chunk.segment_count + 1) * 2, chunk_label + " vertex count"
		)
		probe.equal(
			chunk.triangle_count(), chunk.segment_count * 2, chunk_label + " visual triangle count"
		)
		var expected_collision := chunk.triangle_count() + (4 if chunks.size() > 1 else 0)
		probe.equal(
			chunk.collision_triangle_count(), expected_collision,
			chunk_label + " collision soup adds one sliver quad per shared boundary"
		)

		var arrays: Array = chunk.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var faces: PackedVector3Array = chunk.shape.get_faces()
		probe.equal(vertices.size(), chunk.vertex_count(), chunk_label + " ARRAY_VERTEX size")
		probe.equal(faces.size(), chunk.collision_triangle_count() * 3, chunk_label + " face vertex count")
		for offset in range(indices.size()):
			probe.check(
				faces[offset] == vertices[indices[offset]],
				chunk_label + " collision prefix face %d matches the mesh" % offset
			)
		# The collision-only sliver vertices are fresh translated boundary rows.
		var visual := {}
		for vertex in vertices:
			visual[vertex] = true
		var fresh: Array[Vector3] = []
		for offset in range(indices.size(), faces.size()):
			var vertex := faces[offset]
			if not visual.has(vertex) and vertex not in fresh:
				fresh.append(vertex)
		probe.equal(
			fresh.size(),
			(4 if chunks.size() > 1 else 0),
			chunk_label + " sliver vertices form translated boundary rows"
		)
		for vertex in fresh:
			var nearest := INF
			for visual_vertex in vertices:
				nearest = minf(nearest, vertex.distance_to(visual_vertex))
			probe.check(
				nearest > 0.0 and nearest <= OVERLAP_MAX_M + OVERLAP_TOLERANCE_M,
				chunk_label + " sliver vertex stays inside the millimetre band"
			)
		# Every collision triangle faces the road top under Godot's clockwise
		# convention.
		for offset in range(0, faces.size(), 3):
			var normal := (faces[offset + 1] - faces[offset]).cross(
				faces[offset + 2] - faces[offset]
			)
			probe.check(
				normal.is_finite() and normal.dot(Vector3.UP) < 0.0,
				chunk_label + " collision triangle %d is finite and clockwise" % (offset / 3)
		)
		# The UV row of the shared closure row must be bit-exact too.
		if chunks.size() > 1 and chunk_index == 0:
			var last_chunk: RoadStripBaker.Chunk = chunks[chunks.size() - 1]
			var last_uv: PackedVector2Array = (
				last_chunk.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
			)
			probe.check(
				uvs[0] == last_uv[last_uv.size() - 2]
				and uvs[1] == last_uv[last_uv.size() - 1],
				label + " closure row UV is bit-exact shared"
			)

	if chunks.size() > 1:
		var first: RoadStripBaker.Chunk = chunks[0]
		var last: RoadStripBaker.Chunk = chunks[chunks.size() - 1]
		var first_vertices: PackedVector3Array = (
			first.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		)
		var last_vertices: PackedVector3Array = (
			last.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		)
		probe.check(
			first_vertices[0] == last_vertices[last_vertices.size() - 2]
			and first_vertices[1] == last_vertices[last_vertices.size() - 1],
			label + " closure row is bit-exact shared by the first and last chunks"
		)

		var segments: Array = bake.segments()
		probe.equal(segments.size(), row_count, label + " segment record count")
		var closure_segment: Dictionary = segments[segments.size() - 1]
		probe.equal(
			int(closure_segment["segment_index"]), row_count - 1,
			label + " closure segment index"
		)
		probe.equal(
			int(closure_segment["start_frame_index"]), row_count - 1,
			label + " closure segment start row"
		)
		probe.equal(
			int(closure_segment["end_frame_index"]), 0,
			label + " closure segment ends on the shared closure row"
		)
		probe.equal(
			float(closure_segment["s_end"]), table.total_length_m,
			label + " closure segment closes at the total length"
		)
		var first_segment: Dictionary = segments[0]
		probe.equal(int(first_segment["start_frame_index"]), 0, label + " first segment starts on the closure row")


func _check_closed_physics(
	probe: Probe, chunks: Array, table: RoadTransportFrame.FrameTable
) -> void:
	probe.cases += 1
	var label := "closed physics"
	probe.equal(
		ProjectSettings.get_setting("physics/3d/physics_engine"),
		"Jolt Physics",
		label + " physics backend is Jolt"
	)
	var stage := Node3D.new()
	stage.name = "RoadStripClosedLabStage"
	root.add_child(stage)
	for chunk_index in range(chunks.size()):
		var chunk: RoadStripBaker.Chunk = chunks[chunk_index]
		var body := StaticBody3D.new()
		body.name = "RoadStripClosedChunk%d" % chunk_index
		var collision := CollisionShape3D.new()
		collision.shape = chunk.shape
		body.add_child(collision)
		stage.add_child(body)

	await physics_frame
	await physics_frame

	var frame: Dictionary = table.frames[0]
	var position: Vector3 = frame["position"]
	var right: Vector3 = frame["right"]
	var width := float(frame["width_m"])
	for lateral: float in [0.0, 0.25, -0.25]:
		var surface_point := position + right * (lateral * width)
		var origin := surface_point + Vector3(0.0, RAY_HEIGHT_M, 0.0)
		var space := stage.get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(
			origin, origin - Vector3(0.0, 2.0 * RAY_HEIGHT_M, 0.0)
		)
		query.hit_back_faces = false
		var hit := space.intersect_ray(query)
		if not probe.check(
			not hit.is_empty(), label + " closure-row ray at lateral %s hits" % str(lateral)
		):
			continue
		probe.check(
			(hit["position"] as Vector3).distance_to(surface_point) <= HIT_TOLERANCE_M,
			label + " closure-row ray at lateral %s lands on the strip top" % str(lateral)
		)
		probe.check(
			float(hit["normal"].dot(Vector3.UP)) >= CLOSED_SUPPORT_NORMAL_MIN_UP_DOT,
			label + " closure-row ray at lateral %s is a legal upward surface" % str(lateral)
		)

	root.remove_child(stage)
	stage.free()
