class_name RoadStripBaker
extends RefCounted

const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")

## Deterministic driving-strip mesh and collision baker for an OPEN
## `RoadTransportFrame.FrameTable` (`roadstorm.road_frame_table.v1`).
##
## This is a bounded provisional M2.1 slice only. It consumes the public
## accessors of a frame table the transport slice already accepted and emits
## one `ArrayMesh` surface plus one `ConcavePolygonShape3D` per chunk whose
## face soup repeats every visual triangle in order and may add collision-only
## seam slivers (see COLLISION_SEAM_POLICY). `bake_open_strip()` lays out the
## driving strip between every adjacent frame pair of an open table.
## `bake_closed_strip()` lays a closed table's unique rows out as a cycle with
## the seam pair's closure row shared, so the last chunk's end row and the
## first chunk's start row are the same bit-exact row and the closure boundary
## gets the same collision-seam slivers as every interior boundary. Neither
## entry point bakes shoulders, barriers, terrain skirts, thickness, end caps,
## LODs, materials or scene nodes; builds gates, AI samples or minimaps; or
## certifies drivability or M2.1 acceptance.
##
## Row geometry. Each frame contributes one row of two vertices at
## `position -/+ right * width_m / 2`, both with the frame's `up` as their
## normal. UVs are `(lateral, s)`: `uv.x` is 0 at the left edge and 1 at the
## right edge, `uv.y` is the station `s` in metres, unscaled.
##
## Triangulation. Adjacent rows i and i+1 form a quad split along the
## right_i to left_{i+1} diagonal into `(left_i, left_{i+1}, right_i)` and
## `(right_i, left_{i+1}, right_{i+1})`. Godot renders CLOCKWISE winding as
## the front face, so each triangle's right-hand-rule cross product points
## opposite the preceding frame's `up`: the road top is the render front and
## the one-sided concave collision face. This is verified before any resource
## exists; an inverted or collapsed quad is refused.
##
## Chunking. Segments are cut into chunks of at most `max_segments_per_chunk`
## segments (default 32, hard cap 1024). Chunk c owns segments
## `[c*K, min((c+1)*K, segment_count))`, i.e. frames `[c*K, last+1]`. Every
## row is laid out exactly once and copied into the chunks that need it, so
## the boundary row shared by adjacent chunks is duplicated bit-exactly. A
## closed table is chunked cyclically: its unique rows are the seam pair minus
## the duplicate seam-end row, segment i joins row i to row `(i+1) mod rows`,
## and the closure row (row 0) is the shared boundary between the last chunk's
## final segment and the first chunk's first segment.

## Collision seam policy. A bit-exact shared row is still the outer edge of
## two separate one-sided concave shapes, and a Jolt ray landing exactly on
## that edge can miss both shapes. Each interior chunk boundary therefore
## appends a collision-only sliver quad, extrapolated along the chunk's
## adjacent validated segment, that extends up to COLLISION_SEAM_OVERLAP_M
## beyond the boundary row and is capped relative to the shorter adjacent
## segment. The sliver changes neither the visible mesh, UVs or metadata nor
## any bake vertex/triangle count; only the shape face soup gains faces. The
## visual triangles stay an exact prefix of the collision face soup.
##
## Segment metadata. Segment i owns the half-open station interval
## `[s_i, s_{i+1})` and carries the `section_id`/`surface_id` of its preceding
## frame i, matching the sampler's half-open span ownership: a station exactly
## on an interior knot boundary belongs to the following span. Surface is
## never inferred from collision face indices. One chunk has one
## `ConcavePolygonShape3D` and cannot distinguish surfaces, so consumers map
## a contact position to the ordered segment table instead.
##
## Output policy. The table is validated again defensively and every row and
## triangle is laid out before any engine resource is created. Every refusal
## returns a stable `code`, `code_name`, a readable `error`, a machine-readable
## `diagnostic`, `bake:null` and `chunks:[]`, with no partial mesh or shape.
## Success returns a `Bake` whose `chunks` hold the resources. The bake is
## pure with respect to its inputs and global state (no randomness, time or
## scene tree); the same table and options produce the same resources. As with
## the sibling slices, GDScript's `Object.set` private-member escape is a
## documented residual rather than part of the API.

const RESULT_SCHEMA := "roadstorm.road_strip_bake.v1"

const DEFAULT_MAX_SEGMENTS_PER_CHUNK := 32
const MAX_SEGMENTS_PER_CHUNK_LIMIT := 1024
const OPTION_MAX_SEGMENTS_PER_CHUNK := "max_segments_per_chunk"

## Frame fields this baker consumes. The remaining frame fields (`basis`,
## `bank_deg`, `grade_dy_ds`, `span_index`, `span_t`, `sample_role`) are not
## read and are not revalidated here.
const FRAME_REQUIRED_KEYS: Array = [
	"index",
	"s",
	"position",
	"forward",
	"right",
	"up",
	"width_m",
	"section_id",
	"surface_id",
]
const FRAME_AXIS_KEYS: Array = ["forward", "right", "up"]
const FRAME_ID_KEYS: Array = ["section_id", "surface_id"]

## Provisional floors. A station interval below MIN_STATION_INTERVAL_M or a
## triangle below MIN_TRIANGLE_AREA_M2 is not meaningful road geometry and
## would collapse in float32 engine vectors.
const MIN_STATION_INTERVAL_M := 1.0e-6
const MIN_TRIANGLE_AREA_M2 := 1.0e-6
## Same coherence tolerance as the transport frame's own frame check.
const FRAME_AXIS_TOLERANCE := 0.0001

## Collision-only seam overlap, in metres. At an interior chunk boundary a
## ray that lands exactly on the shared row sits on the hairline outer edge of
## two one-sided shapes and can miss both; the sliver makes such a pose lie
## inside at least one shape. Millimetre scale keeps the collision surface
## visually indistinguishable from the mesh.
const COLLISION_SEAM_OVERLAP_M := 1.0e-3
## Fraction of the shorter segment adjacent to a boundary that the overlap
## may cover, so a short segment is never swamped by its neighbour's sliver.
const COLLISION_SEAM_OVERLAP_MAX_FRACTION := 0.25
## Below this offset the float32 collision soup could collapse a sliver onto
## its boundary row, producing a degenerate face. Such a boundary gets no
## sliver; normal station spacings are orders of magnitude above this floor.
const MIN_COLLISION_SEAM_OVERLAP_M := 1.0e-4

const UV_LEFT := 0.0
const UV_RIGHT := 1.0

const WINDING_POLICY := (
	"per segment (left_i, left_i+1, right_i) and (right_i, left_i+1, "
	+ "right_i+1): (v1-v0).cross(v2-v0) points opposite the preceding "
	+ "frame's up; Godot's clockwise front face is the road top for "
	+ "CULL_BACK materials and one-sided concave shapes"
)
const UV_POLICY := (
	"uv.x = lateral (0 left edge, 1 right edge); uv.y = station s in metres, "
	+ "unscaled"
)
const SEGMENT_METADATA_POLICY := (
	"segment i owns [s_i, s_i+1) and the section_id/surface_id of its "
	+ "preceding frame i; surface is never inferred from collision face indices"
)
const CHUNK_POLICY := (
	"at most max_segments_per_chunk segments per chunk; chunk c owns segments "
	+ "[c*K, min((c+1)*K, segment_count)) and frames [c*K, last+1]; the shared "
	+ "boundary row is duplicated bit-exactly"
)
const CLOSED_CHUNK_POLICY := (
	"a closed table is laid out as a cycle of its unique rows (the seam pair "
	+ "minus the duplicate seam-end row); segment i joins row i to row "
	+ "(i+1) mod row_count, so the closure row is row 0 and is shared by the "
	+ "last chunk's final segment and the first chunk's first segment; chunks "
	+ "are cut cyclically and every chunk boundary, including the closure "
	+ "boundary, receives the same collision-only sliver policy"
)
const CLOSURE_POLICY := (
	"the closed entry point accepts only a closed FrameTable from "
	+ "build_closed_frame_table(); it re-checks that the ordered seam pair "
	+ "coincides in position, forward tangent and width within the transport "
	+ "frame's documented closure tolerances, then lays out the unique rows "
	+ "cyclically with the closure row shared"
)
const COLLISION_SEAM_POLICY := (
	"collision face soup repeats every visual triangle in the mesh index order "
	+ "as a prefix, then appends a collision-only sliver quad beyond each "
	+ "interior chunk boundary; the sliver is extrapolated along the chunk's "
	+ "adjacent validated segment, is at most 0.001 m, and is capped at 25% "
	+ "of the shorter adjacent segment; visible mesh, UVs, metadata and bake "
	+ "counts are unchanged"
	+ ". The two slivers that close one boundary lie on opposite sides of the "
	+ "shared row, so each overlaps the neighbouring chunk's visual triangles "
	+ "in a band of at most 0.001 m: a ray query still returns one closest hit "
	+ "per ray, but a contact-generating body straddling that band can receive "
	+ "contacts from two near-coincident surfaces, so the seam is not "
	+ "contact-exact"
)

## Stable refusal codes. Every refusal also carries `code_name`, a readable
## `error`, a machine-readable `diagnostic`, `bake:null` and `chunks:[]`.
enum Refusal {
	NONE = 0,
	BAD_TABLE,
	CLOSED_LOOP_UNSUPPORTED,
	TABLE_INCONSISTENT,
	TOO_FEW_FRAMES,
	BAD_FRAME,
	NONMONOTONIC_STATIONS,
	TINY_INTERVAL,
	BAD_WIDTH,
	BAD_FRAME_AXES,
	BAD_OPTIONS,
	NOT_CLOSED,
	CLOSURE_MISMATCH,
	NONFINITE_VERTEX,
	NONFINITE_DERIVED_STATE,
	DEGENERATE_TRIANGLE,
	FLIPPED_TRIANGLE,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_TABLE: "bad_table",
	Refusal.CLOSED_LOOP_UNSUPPORTED: "closed_loop_unsupported",
	Refusal.TABLE_INCONSISTENT: "table_inconsistent",
	Refusal.TOO_FEW_FRAMES: "too_few_frames",
	Refusal.BAD_FRAME: "bad_frame",
	Refusal.NONMONOTONIC_STATIONS: "nonmonotonic_stations",
	Refusal.TINY_INTERVAL: "tiny_interval",
	Refusal.BAD_WIDTH: "bad_width",
	Refusal.BAD_FRAME_AXES: "bad_frame_axes",
	Refusal.BAD_OPTIONS: "bad_options",
	Refusal.NOT_CLOSED: "not_closed",
	Refusal.CLOSURE_MISMATCH: "closure_mismatch",
	Refusal.NONFINITE_VERTEX: "nonfinite_vertex",
	Refusal.NONFINITE_DERIVED_STATE: "nonfinite_derived_state",
	Refusal.DEGENERATE_TRIANGLE: "degenerate_triangle",
	Refusal.FLIPPED_TRIANGLE: "flipped_triangle",
}


# --- Result containers -------------------------------------------------------


## One laid-out frame row. Built once per frame and copied into every chunk
## that needs it, which is what makes shared boundary rows bit-exact.
class StripRow extends RefCounted:
	var _frame_index := 0
	var _station := 0.0
	var _left := Vector3.ZERO
	var _right := Vector3.ZERO
	var _up := Vector3.UP
	var _section_id := ""
	var _surface_id := ""


## One baked segment: the quad between frames i and i+1 with the metadata of
## its preceding frame.
class StripSegment extends RefCounted:
	var _segment_index := 0
	var _end_frame_index := -1
	var _s_start := 0.0
	var _s_end := 0.0
	var _section_id := ""
	var _surface_id := ""

	## Machine-readable copy. `row_vertex_base` is the vertex index of the
	## segment's start-row left vertex inside its chunk (each row has two
	## vertices, the segment uses four); `index_base` is the offset of the
	## segment's first index inside the chunk's index array (two triangles,
	## six indices, in the order documented by WINDING_POLICY).
	func to_dictionary(p_chunk_segment_index: int) -> Dictionary:
		return {
			"segment_index": _segment_index,
			"start_frame_index": _segment_index,
			"end_frame_index": (
				_end_frame_index if _end_frame_index >= 0 else _segment_index + 1
			),
			"chunk_segment_index": p_chunk_segment_index,
			"s_start": _s_start,
			"s_end": _s_end,
			"section_id": _section_id,
			"surface_id": _surface_id,
			"row_vertex_base": p_chunk_segment_index * 2,
			"index_base": p_chunk_segment_index * 6,
			"triangle_count": 2,
		}


## One baked chunk: a single triangle `ArrayMesh` surface, the matching
## concave shape with the same triangles in the same order, and the metadata
## of the segments it holds. An open chunk's rows run first..last in station
## order. A closed chunk is cyclic: `last_frame_index` is the wrapped row
## index, so the closure chunk that ends on row 0 reports `last_frame_index` 0
## even when it starts at a higher row, and `vertex_count` is stored explicitly
## because the wrapped range is not monotonic.
class Chunk extends RefCounted:
	var _chunk_index := 0
	var _first_frame_index := 0
	var _last_frame_index := 0
	var _s_start := 0.0
	var _s_end := 0.0
	var _mesh: ArrayMesh = null
	var _shape: ConcavePolygonShape3D = null
	var _segments: Array = []
	var _collision_triangle_count := 0
	var _closed := false
	var _vertex_count := 0

	var chunk_index: int: get = _get_chunk_index
	var first_frame_index: int: get = _get_first_frame_index
	var last_frame_index: int: get = _get_last_frame_index
	var s_start: float: get = _get_s_start
	var s_end: float: get = _get_s_end
	var segment_count: int: get = _get_segment_count
	var mesh: ArrayMesh: get = _get_mesh
	var shape: ConcavePolygonShape3D: get = _get_shape
	var closed: bool: get = _get_closed

	static func make(
		p_chunk_index: int,
		p_first_frame_index: int,
		p_last_frame_index: int,
		p_s_start: float,
		p_s_end: float,
		p_mesh: ArrayMesh,
		p_shape: ConcavePolygonShape3D,
		p_segments: Array,
		p_collision_triangle_count: int,
		p_closed: bool = false,
		p_vertex_count: int = -1
	) -> Chunk:
		var chunk := Chunk.new()
		chunk._chunk_index = p_chunk_index
		chunk._first_frame_index = p_first_frame_index
		chunk._last_frame_index = p_last_frame_index
		chunk._s_start = p_s_start
		chunk._s_end = p_s_end
		chunk._mesh = p_mesh
		chunk._shape = p_shape
		chunk._segments = p_segments.duplicate(true)
		chunk._collision_triangle_count = p_collision_triangle_count
		chunk._closed = p_closed
		if p_vertex_count >= 0:
			chunk._vertex_count = p_vertex_count
		else:
			chunk._vertex_count = (p_last_frame_index - p_first_frame_index + 1) * 2
		return chunk

	func _get_chunk_index() -> int:
		return _chunk_index

	func _get_first_frame_index() -> int:
		return _first_frame_index

	func _get_last_frame_index() -> int:
		return _last_frame_index

	func _get_s_start() -> float:
		return _s_start

	func _get_s_end() -> float:
		return _s_end

	func _get_segment_count() -> int:
		return _segments.size()

	func _get_mesh() -> ArrayMesh:
		return _mesh

	func _get_shape() -> ConcavePolygonShape3D:
		return _shape

	func _get_closed() -> bool:
		return _closed

	## Ordered segment records for this chunk, as deep copies.
	func segments() -> Array:
		return _segments.duplicate(true)

	func vertex_count() -> int:
		return _vertex_count

	func triangle_count() -> int:
		return _segments.size() * 2

	## Triangle count of the collision face soup, including collision-only
	## seam slivers. Always at least `triangle_count()`.
	func collision_triangle_count() -> int:
		return _collision_triangle_count

	func summary() -> Dictionary:
		var out := {
			"chunk_index": _chunk_index,
			"first_frame_index": _first_frame_index,
			"last_frame_index": _last_frame_index,
			"s_start": _s_start,
			"s_end": _s_end,
			"segment_count": _segments.size(),
			"vertex_count": vertex_count(),
			"triangle_count": triangle_count(),
			"face_count": triangle_count(),
			"collision_triangle_count": collision_triangle_count(),
			"segments": segments(),
		}
		if _closed:
			out["closed"] = true
		return out


## A successful bake. The mesh and shape resources are shared references to
## the baked resources; treat them as immutable.
class Bake extends RefCounted:
	var _course_id := ""
	var _revision := ""
	var _frame_count := 0
	var _segment_count := 0
	var _max_segments_per_chunk := 0
	var _chunks: Array = []
	var _closed := false
	var _source_frame_count := 0

	var schema: String: get = _get_schema
	var course_id: String: get = _get_course_id
	var revision: String: get = _get_revision
	var frame_count: int: get = _get_frame_count
	var segment_count: int: get = _get_segment_count
	var chunk_count: int: get = _get_chunk_count
	var max_segments_per_chunk: int: get = _get_max_segments_per_chunk
	var shared_boundary_count: int: get = _get_shared_boundary_count
	var chunks: Array: get = _get_chunks
	var closed: bool: get = _get_closed
	var source_frame_count: int: get = _get_source_frame_count

	static func make(
		p_course_id: String,
		p_revision: String,
		p_frame_count: int,
		p_max_segments_per_chunk: int,
		p_chunks: Array,
		p_closed: bool = false,
		p_source_frame_count: int = 0
	) -> Bake:
		var bake := Bake.new()
		bake._course_id = p_course_id
		bake._revision = p_revision
		bake._frame_count = p_frame_count
		bake._segment_count = p_frame_count if p_closed else p_frame_count - 1
		bake._max_segments_per_chunk = p_max_segments_per_chunk
		bake._chunks = p_chunks.duplicate()
		bake._closed = p_closed
		bake._source_frame_count = p_source_frame_count if p_source_frame_count > 0 else p_frame_count
		return bake

	func _get_schema() -> String:
		return RESULT_SCHEMA

	func _get_course_id() -> String:
		return _course_id

	func _get_revision() -> String:
		return _revision

	func _get_frame_count() -> int:
		return _frame_count

	func _get_segment_count() -> int:
		return _segment_count

	func _get_chunk_count() -> int:
		return _chunks.size()

	func _get_max_segments_per_chunk() -> int:
		return _max_segments_per_chunk

	func _get_shared_boundary_count() -> int:
		# An open strip has one shared boundary per adjacent chunk pair. A
		# closed strip is cyclic, so it has one shared boundary per chunk,
		# including the closure boundary between the last and first chunk.
		if _closed:
			return _chunks.size()
		return maxi(_chunks.size() - 1, 0)

	func _get_chunks() -> Array:
		return _chunks.duplicate()

	func _get_closed() -> bool:
		return _closed

	func _get_source_frame_count() -> int:
		return _source_frame_count

	func vertex_count() -> int:
		var total := 0
		for chunk in _chunks:
			total += (chunk as Chunk).vertex_count()
		return total

	func triangle_count() -> int:
		var total := 0
		for chunk in _chunks:
			total += (chunk as Chunk).triangle_count()
		return total

	## Every segment record in station order, across chunks.
	func segments() -> Array:
		var out: Array = []
		for chunk in _chunks:
			out.append_array((chunk as Chunk).segments())
		return out

	func summary() -> Dictionary:
		var chunk_summaries: Array = []
		for chunk in _chunks:
			chunk_summaries.append((chunk as Chunk).summary())
		var out := {
			"schema": RESULT_SCHEMA,
			"frame_table_schema": RoadTransportFrame.RESULT_SCHEMA,
			"course_id": _course_id,
			"revision": _revision,
			"frame_count": _frame_count,
			"segment_count": segment_count,
			"chunk_count": _chunks.size(),
			"max_segments_per_chunk": _max_segments_per_chunk,
			"shared_boundary_count": shared_boundary_count,
			"vertex_count": vertex_count(),
			"triangle_count": triangle_count(),
			"winding_policy": WINDING_POLICY,
			"uv_policy": UV_POLICY,
			"segment_metadata_policy": SEGMENT_METADATA_POLICY,
			"chunk_policy": CHUNK_POLICY,
			"collision_seam_policy": COLLISION_SEAM_POLICY,
			"chunks": chunk_summaries,
		}
		if _closed:
			out["closed"] = true
			out["source_frame_count"] = _source_frame_count
			out["closed_chunk_policy"] = CLOSED_CHUNK_POLICY
			out["closure_policy"] = CLOSURE_POLICY
		return out


# --- Public baking -----------------------------------------------------------


static func default_options() -> Dictionary:
	return {OPTION_MAX_SEGMENTS_PER_CHUNK: DEFAULT_MAX_SEGMENTS_PER_CHUNK}


## Bakes the driving strip of an open frame table. Options: only
## `max_segments_per_chunk` (int, 1..MAX_SEGMENTS_PER_CHUNK_LIMIT, default
## 32). On success returns {"ok":true,"code":0,"code_name":"none",
## "error":"","diagnostic":<bake summary>,"bake":Bake,"chunks":Array[Chunk]}.
## On failure `bake` is null and `chunks` is empty, and no mesh or shape
## resource has been created. This is the canonical entry point.
static func bake_open_strip(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	if typeof(p_table) != TYPE_OBJECT or not (p_table is RoadTransportFrame.FrameTable):
		return _refuse(
			Refusal.BAD_TABLE,
			"input must be a RoadTransportFrame.FrameTable",
			{"received_type": type_string(typeof(p_table))}
		)
	var table: RoadTransportFrame.FrameTable = p_table

	if table.closed:
		return _refuse(
			Refusal.CLOSED_LOOP_UNSUPPORTED,
			"closed-loop strip baking is not supported in this slice: residual-roll closure and seam matching are a later slice",
			{
				"course_id": table.course_id,
				"closed": true,
				"closed_loop_policy": table.closed_loop_policy,
			}
		)
	if table.schema != RoadTransportFrame.RESULT_SCHEMA:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"table schema is not the road frame table schema",
			{
				"schema": table.schema,
				"expected_schema": RoadTransportFrame.RESULT_SCHEMA,
			}
		)
	if table.frame_count != table.frames.size():
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"table frame count does not match its frame array",
			{
				"frame_count_property": table.frame_count,
				"frame_array_size": table.frames.size(),
			}
		)
	if table.frame_count < 2:
		return _refuse(
			Refusal.TOO_FEW_FRAMES,
			"a driving strip needs at least a start and an end frame",
			{"frame_count": table.frame_count}
		)

	var options := _resolve_options(p_options)
	if not bool(options["ok"]):
		return options

	# Rows and triangles are laid out and checked as pure data first, so a
	# refusal can never leave a partially built mesh or shape behind.
	var rows_result := _layout_rows(table)
	if not bool(rows_result["ok"]):
		return rows_result

	var segments_result := _layout_segments(rows_result["rows"])
	if not bool(segments_result["ok"]):
		return segments_result

	var chunks := _build_chunks(
		rows_result["rows"],
		segments_result["segments"],
		int(options["max_segments_per_chunk"])
	)
	var strip_bake := Bake.make(
		table.course_id,
		table.revision,
		table.frame_count,
		int(options["max_segments_per_chunk"]),
		chunks
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": strip_bake.summary(),
		"bake": strip_bake,
		"chunks": chunks.duplicate(),
	}


## Bakes the driving strip of a closed frame table. The table must be the
## closed `FrameTable` from `RoadTransportFrame.build_closed_frame_table()`:
## the ordered seam pair is re-checked, the duplicate seam-end row is dropped,
## and the remaining unique rows are laid out once around the loop with the
## closure row shared by the last and first segments. Options are the same as
## `bake_open_strip()`. On success the returned `Bake` is closed, its
## `frame_count` is the number of unique rows, its `segment_count` equals that
## row count, and `shared_boundary_count` counts every chunk boundary including
## the closure boundary. Every refusal returns the same structured shape as
## the open entry point and creates no mesh or shape resource.
static func bake_closed_strip(p_table: Variant, p_options: Dictionary = {}) -> Dictionary:
	if typeof(p_table) != TYPE_OBJECT or not (p_table is RoadTransportFrame.FrameTable):
		return _refuse(
			Refusal.BAD_TABLE,
			"input must be a RoadTransportFrame.FrameTable",
			{"received_type": type_string(typeof(p_table))}
		)
	var table: RoadTransportFrame.FrameTable = p_table

	if not table.closed:
		return _refuse(
			Refusal.NOT_CLOSED,
			"closed strip baking requires a closed frame table from build_closed_frame_table()",
			{"course_id": table.course_id, "closed": false}
		)
	if table.schema != RoadTransportFrame.RESULT_SCHEMA:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"table schema is not the road frame table schema",
			{
				"schema": table.schema,
				"expected_schema": RoadTransportFrame.RESULT_SCHEMA,
			}
		)
	if table.frame_count != table.frames.size():
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"table frame count does not match its frame array",
			{
				"frame_count_property": table.frame_count,
				"frame_array_size": table.frames.size(),
			}
		)
	if table.frame_count < 4:
		return _refuse(
			Refusal.TOO_FEW_FRAMES,
			"a closed driving strip needs at least three unique rows (four frames including the seam pair)",
			{"frame_count": table.frame_count}
		)

	var options := _resolve_options(p_options)
	if not bool(options["ok"]):
		return options

	var rows_result := _layout_rows(table)
	if not bool(rows_result["ok"]):
		return rows_result
	var laid_out_rows: Array = rows_result["rows"]

	var closure_result := _check_closed_seam(table)
	if not bool(closure_result["ok"]):
		return closure_result

	# The seam pair's end row duplicates the closure row's position. Drop it so
	# the loop is laid out once around and the closure row is shared by the last
	# segment's end and the first segment's start.
	var rows: Array = laid_out_rows.slice(0, laid_out_rows.size() - 1)
	var segments_result := _layout_closed_segments(rows, table.total_length_m)
	if not bool(segments_result["ok"]):
		return segments_result

	var chunks := _build_closed_chunks(
		rows,
		segments_result["segments"],
		int(options["max_segments_per_chunk"])
	)
	var strip_bake := Bake.make(
		table.course_id,
		table.revision,
		rows.size(),
		int(options["max_segments_per_chunk"]),
		chunks,
		true,
		table.frame_count
	)
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": refusal_name(Refusal.NONE),
		"error": "",
		"diagnostic": strip_bake.summary(),
		"bake": strip_bake,
		"chunks": chunks.duplicate(),
	}


static func refusal_name(p_code: int) -> String:
	if REFUSAL_NAMES.has(p_code):
		return str(REFUSAL_NAMES[p_code])
	return "unknown_code_%d" % p_code


# --- Options -----------------------------------------------------------------


static func _resolve_options(p_options: Dictionary) -> Dictionary:
	for key in p_options:
		if str(key) != OPTION_MAX_SEGMENTS_PER_CHUNK:
			return _refuse(
				Refusal.BAD_OPTIONS,
				"unknown bake option",
				{"key": str(key), "known_keys": [OPTION_MAX_SEGMENTS_PER_CHUNK]}
			)
	var max_segments := DEFAULT_MAX_SEGMENTS_PER_CHUNK
	if p_options.has(OPTION_MAX_SEGMENTS_PER_CHUNK):
		var value: Variant = p_options[OPTION_MAX_SEGMENTS_PER_CHUNK]
		if typeof(value) != TYPE_INT:
			return _refuse(
				Refusal.BAD_OPTIONS,
				"max_segments_per_chunk must be an integer",
				{
					"key": OPTION_MAX_SEGMENTS_PER_CHUNK,
					"received_type": type_string(typeof(value)),
				}
			)
		max_segments = int(value)
	if max_segments < 1 or max_segments > MAX_SEGMENTS_PER_CHUNK_LIMIT:
		return _refuse(
			Refusal.BAD_OPTIONS,
			"max_segments_per_chunk is outside the supported range",
			{
				"key": OPTION_MAX_SEGMENTS_PER_CHUNK,
				"value": max_segments,
				"min": 1,
				"max": MAX_SEGMENTS_PER_CHUNK_LIMIT,
			}
		)
	return {"ok": true, "max_segments_per_chunk": max_segments}


# --- Row layout --------------------------------------------------------------


## Validates every consumed frame field and lays out the row vertices. Pure
## data: no engine resource is created here.
static func _layout_rows(p_table: RoadTransportFrame.FrameTable) -> Dictionary:
	var frames: Array = p_table.frames
	var rows: Array = []
	var previous_station := 0.0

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
				Refusal.TABLE_INCONSISTENT,
				"frame index does not match its ordered position",
				{"frame_index": index, "recorded_index": frame["index"]}
			)

		if not _is_number(frame["s"]):
			return _refuse(
				Refusal.BAD_FRAME,
				"frame station is not numeric",
				{"frame_index": index, "key": "s", "received": str(frame["s"])}
			)
		var station := float(frame["s"])
		if not is_finite(station):
			return _refuse(
				Refusal.BAD_FRAME,
				"frame station is nonfinite",
				{"frame_index": index, "key": "s"}
			)
		if index > 0:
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
			var interval := station - previous_station
			if interval < MIN_STATION_INTERVAL_M:
				return _refuse(
					Refusal.TINY_INTERVAL,
					"frame station interval is below the minimum driving-strip interval",
					{
						"frame_index": index,
						"interval_m": interval,
						"min_interval_m": MIN_STATION_INTERVAL_M,
					}
				)
		previous_station = station

		if typeof(frame["position"]) != TYPE_VECTOR3:
			return _refuse(
				Refusal.BAD_FRAME,
				"frame position is not a Vector3",
				{
					"frame_index": index,
					"key": "position",
					"received_type": type_string(typeof(frame["position"])),
				}
			)
		var position: Vector3 = frame["position"]
		if not _finite_vector3(position):
			return _refuse(
				Refusal.BAD_FRAME,
				"frame position is nonfinite",
				{"frame_index": index, "key": "position"}
			)

		for key in FRAME_AXIS_KEYS:
			if typeof(frame[key]) != TYPE_VECTOR3:
				return _refuse(
					Refusal.BAD_FRAME,
					"frame %s is not a Vector3" % str(key),
					{
						"frame_index": index,
						"key": str(key),
						"received_type": type_string(typeof(frame[key])),
					}
				)
			if not _finite_vector3(frame[key]):
				return _refuse(
					Refusal.BAD_FRAME_AXES,
					"frame %s is nonfinite" % str(key),
					{"frame_index": index, "key": str(key)}
				)
		var forward: Vector3 = frame["forward"]
		var right: Vector3 = frame["right"]
		var up: Vector3 = frame["up"]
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
		var max_unit_error: float = unit_errors.max()
		var max_dot_error: float = dot_errors.max()
		if max_unit_error > FRAME_AXIS_TOLERANCE or max_dot_error > FRAME_AXIS_TOLERANCE:
			return _refuse(
				Refusal.BAD_FRAME_AXES,
				"frame axes are not unit/orthogonal within the coherence tolerance",
				{
					"frame_index": index,
					"max_unit_error": max_unit_error,
					"max_dot_error": max_dot_error,
					"tolerance": FRAME_AXIS_TOLERANCE,
				}
			)
		var handedness := Basis(right, up, -forward).determinant()
		if not is_finite(handedness) or absf(handedness - 1.0) > FRAME_AXIS_TOLERANCE:
			return _refuse(
				Refusal.BAD_FRAME_AXES,
				"frame axes are not right-handed within the coherence tolerance",
				{
					"frame_index": index,
					"basis_determinant": handedness,
					"tolerance": FRAME_AXIS_TOLERANCE,
				}
			)

		if not _is_number(frame["width_m"]):
			return _refuse(
				Refusal.BAD_FRAME,
				"frame width_m is not numeric",
				{"frame_index": index, "key": "width_m", "received": str(frame["width_m"])}
			)
		var width := float(frame["width_m"])
		if not is_finite(width):
			return _refuse(
				Refusal.BAD_WIDTH,
				"frame width_m is nonfinite",
				{"frame_index": index}
			)
		if width <= 0.0:
			return _refuse(
				Refusal.BAD_WIDTH,
				"frame width_m is not positive",
				{"frame_index": index, "width_m": width}
			)

		for key in FRAME_ID_KEYS:
			if typeof(frame[key]) != TYPE_STRING or str(frame[key]).strip_edges().is_empty():
				return _refuse(
					Refusal.BAD_FRAME,
					"frame %s is not a non-empty string" % str(key),
					{"frame_index": index, "key": str(key), "received": str(frame[key])}
				)

		var half_width := width * 0.5
		var left := position - right * half_width
		var right_edge := position + right * half_width
		if not _finite_vector3(left) or not _finite_vector3(right_edge):
			return _refuse(
				Refusal.NONFINITE_VERTEX,
				"a driving-strip edge vertex is nonfinite",
				{"frame_index": index}
			)

		var row := StripRow.new()
		row._frame_index = index
		row._station = station
		row._left = left
		row._right = right_edge
		row._up = up
		row._section_id = str(frame["section_id"])
		row._surface_id = str(frame["surface_id"])
		rows.append(row)

	var first_frame: Dictionary = frames[0]
	var last_frame: Dictionary = frames[frames.size() - 1]
	var first_station := float(first_frame["s"])
	var last_station := float(last_frame["s"])
	if first_station != 0.0:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table does not start at s=0",
			{"first_s": first_station}
		)
	if last_station != p_table.total_length_m:
		return _refuse(
			Refusal.TABLE_INCONSISTENT,
			"frame table does not end at its total length",
			{
				"last_s": last_station,
				"total_length_m": p_table.total_length_m,
			}
		)

	return {"ok": true, "rows": rows}


## Re-checks a closed table's ordered seam pair with the transport frame's
## own closure tolerances. The closed frame builder already guarantees this;
## the baker repeats it defensively so a hand-built or mutated table cannot
## reach the cyclic layout with a mismatched closure row.
static func _check_closed_seam(p_table: RoadTransportFrame.FrameTable) -> Dictionary:
	var frames: Array = p_table.frames
	var seam: Dictionary = p_table.closed_seam
	if (
		int(seam.get("start_index", -1)) != 0
		or int(seam.get("end_index", -1)) != frames.size() - 1
	):
		return _refuse(
			Refusal.CLOSURE_MISMATCH,
			"closed seam pair is not the ordered first and last frames",
			{
				"start_index": seam.get("start_index", -1),
				"end_index": seam.get("end_index", -1),
				"frame_count": frames.size(),
			}
		)
	var first: Dictionary = frames[0]
	var last: Dictionary = frames[frames.size() - 1]

	var position_error: float = (first["position"] as Vector3).distance_to(
		last["position"] as Vector3
	)
	if not is_finite(position_error):
		return _refuse(
			Refusal.CLOSURE_MISMATCH,
			"closed seam position error became nonfinite",
			{"course_id": p_table.course_id}
		)
	if position_error > RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M:
		return _refuse(
			Refusal.CLOSURE_MISMATCH,
			"closed seam positions do not coincide within the closure tolerance",
			{
				"position_error_m": position_error,
				"tolerance_m": RoadTransportFrame.CLOSURE_POSITION_TOLERANCE_M,
			}
		)

	var first_forward: Vector3 = first["forward"]
	var last_forward: Vector3 = last["forward"]
	var tangent_dot := clampf(first_forward.dot(last_forward), -1.0, 1.0)
	var tangent_error := atan2(first_forward.cross(last_forward).length(), tangent_dot)
	if not is_finite(tangent_error):
		return _refuse(
			Refusal.CLOSURE_MISMATCH,
			"closed seam tangent error became nonfinite",
			{"course_id": p_table.course_id}
		)
	if tangent_error > RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD:
		return _refuse(
			Refusal.CLOSURE_MISMATCH,
			"closed seam tangents do not coincide within the closure tolerance",
			{
				"tangent_error_rad": tangent_error,
				"tolerance_rad": RoadTransportFrame.CLOSURE_TANGENT_TOLERANCE_RAD,
			}
		)

	var width_error := absf(float(first["width_m"]) - float(last["width_m"]))
	if not is_finite(width_error):
		return _refuse(
			Refusal.CLOSURE_MISMATCH,
			"closed seam width error became nonfinite",
			{"course_id": p_table.course_id}
		)
	if width_error > RoadTransportFrame.CLOSURE_WIDTH_TOLERANCE_M:
		return _refuse(
			Refusal.CLOSURE_MISMATCH,
			"closed seam widths do not agree within the closure tolerance",
			{
				"width_error_m": width_error,
				"tolerance_m": RoadTransportFrame.CLOSURE_WIDTH_TOLERANCE_M,
			}
		)

	return {
		"ok": true,
		"position_error_m": position_error,
		"tangent_error_rad": tangent_error,
		"width_error_m": width_error,
	}


# --- Triangle layout ---------------------------------------------------------


## Lays out and verifies the two triangles of every segment. The vertex
## triples here are exactly the index triples `_build_chunks` emits. Pure
## data: no engine resource is created here.
static func _layout_segments(p_rows: Array) -> Dictionary:
	var segments: Array = []
	for index in range(p_rows.size() - 1):
		var start_row: StripRow = p_rows[index]
		var end_row: StripRow = p_rows[index + 1]
		var first := _check_triangle(
			start_row._left, end_row._left, start_row._right, start_row._up, index, "left"
		)
		if not bool(first["ok"]):
			return first
		var second := _check_triangle(
			start_row._right, end_row._left, end_row._right, start_row._up, index, "right"
		)
		if not bool(second["ok"]):
			return second
		var segment := StripSegment.new()
		segment._segment_index = index
		segment._s_start = start_row._station
		segment._s_end = end_row._station
		segment._section_id = start_row._section_id
		segment._surface_id = start_row._surface_id
		segments.append(segment)
	return {"ok": true, "segments": segments}


## Lays out and verifies the two triangles of every segment of a closed row
## cycle. Segment i joins row i to row `(i+1) mod row_count`; the final
## segment is the closure segment, its end row is the shared closure row 0 and
## its station interval closes at the table's total length. Pure data: no
## engine resource is created here.
static func _layout_closed_segments(p_rows: Array, p_total_length_m: float) -> Dictionary:
	var row_count := p_rows.size()
	var segments: Array = []
	for index in range(row_count):
		var start_row: StripRow = p_rows[index]
		var end_row: StripRow = p_rows[(index + 1) % row_count]
		var first := _check_triangle(
			start_row._left, end_row._left, start_row._right, start_row._up, index, "left"
		)
		if not bool(first["ok"]):
			return first
		var second := _check_triangle(
			start_row._right, end_row._left, end_row._right, start_row._up, index, "right"
		)
		if not bool(second["ok"]):
			return second
		var s_end := end_row._station
		var end_frame_index := index + 1
		if index + 1 >= row_count:
			s_end = p_total_length_m
			end_frame_index = 0
		var segment := StripSegment.new()
		segment._segment_index = index
		segment._end_frame_index = end_frame_index
		segment._s_start = start_row._station
		segment._s_end = s_end
		segment._section_id = start_row._section_id
		segment._surface_id = start_row._surface_id
		segments.append(segment)
	return {"ok": true, "segments": segments}


static func _check_triangle(
	p_v0: Vector3,
	p_v1: Vector3,
	p_v2: Vector3,
	p_up: Vector3,
	p_segment_index: int,
	p_triangle: String
) -> Dictionary:
	var where := {"segment_index": p_segment_index, "triangle": p_triangle}
	var normal := (p_v1 - p_v0).cross(p_v2 - p_v0)
	if not _finite_vector3(normal):
		return _refuse(
			Refusal.NONFINITE_DERIVED_STATE,
			"triangle cross product is nonfinite",
			where
		)
	var double_area := normal.length()
	if not is_finite(double_area):
		return _refuse(
			Refusal.NONFINITE_DERIVED_STATE,
			"triangle cross product length is nonfinite",
			where
		)
	var area := double_area * 0.5
	if area < MIN_TRIANGLE_AREA_M2:
		return _refuse(
			Refusal.DEGENERATE_TRIANGLE,
			"triangle area is below the minimum driving-strip area",
			{
				"segment_index": p_segment_index,
				"triangle": p_triangle,
				"area_m2": area,
				"min_area_m2": MIN_TRIANGLE_AREA_M2,
			}
		)
	var alignment := normal.dot(p_up)
	if not is_finite(alignment):
		return _refuse(
			Refusal.NONFINITE_DERIVED_STATE,
			"triangle alignment with road up is nonfinite",
			where
		)
	if alignment >= 0.0:
		return _refuse(
			Refusal.FLIPPED_TRIANGLE,
			"triangle winding does not face the road top under Godot's clockwise convention",
			{
				"segment_index": p_segment_index,
				"triangle": p_triangle,
				"up_alignment": alignment,
				"winding_policy": WINDING_POLICY,
			}
		)
	return {"ok": true, "area_m2": area, "up_alignment": alignment}


# --- Chunk assembly ----------------------------------------------------------


## Creates the engine resources. Only reached after every row and triangle has
## been laid out and verified, so nothing here can refuse.
static func _build_chunks(p_rows: Array, p_segments: Array, p_max_segments: int) -> Array:
	var segment_count := p_segments.size()
	var chunk_count := ceili(float(segment_count) / float(p_max_segments))
	var chunks: Array = []

	for chunk_index in range(chunk_count):
		# Segment k spans frames k and k+1, so segments [first, end) span
		# frames [first, end]; frame `end` is the row the next chunk starts
		# with, copied from the same StripRow so it is bit-exact.
		var first_segment := chunk_index * p_max_segments
		var end_segment := mini(first_segment + p_max_segments, segment_count)
		var segment_count_here := end_segment - first_segment

		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var indices := PackedInt32Array()
		for frame_index in range(first_segment, end_segment + 1):
			var row: StripRow = p_rows[frame_index]
			vertices.append(row._left)
			vertices.append(row._right)
			normals.append(row._up)
			normals.append(row._up)
			uvs.append(Vector2(UV_LEFT, row._station))
			uvs.append(Vector2(UV_RIGHT, row._station))
		for chunk_segment_index in range(segment_count_here):
			var base := chunk_segment_index * 2
			var next := base + 2
			indices.append(base)
			indices.append(next)
			indices.append(base + 1)
			indices.append(base + 1)
			indices.append(next)
			indices.append(next + 1)

		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

		# Collision prefix: the visual triangles in the same order as the
		# surface's index array, expanded to a triangle soup.
		var faces := PackedVector3Array()
		for offset in range(0, indices.size(), 3):
			faces.append(vertices[indices[offset]])
			faces.append(vertices[indices[offset + 1]])
			faces.append(vertices[indices[offset + 2]])
		var collision_triangle_count := indices.size() / 3

		# Collision-only slivers at interior chunk boundaries. Each sliver is a
		# quad between the shared boundary row and a row extrapolated along the
		# chunk's adjacent validated segment, so a pose exactly on the shared
		# row lies inside at least one one-sided shape instead of on the
		# hairline outer edge of both.
		if first_segment > 0:
			collision_triangle_count += _append_start_sliver(
				faces, p_rows[first_segment], p_rows[first_segment + 1],
				p_rows[first_segment - 1]
			)
		if end_segment < p_rows.size() - 1:
			collision_triangle_count += _append_end_sliver(
				faces, p_rows[end_segment], p_rows[end_segment - 1],
				p_rows[end_segment + 1]
			)
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		# One-sided faces, matching the handling-lab precedent. The emitted
		# clockwise winding faces the road top; a ray from above can support a
		# vehicle without enabling collision from underneath.
		shape.backface_collision = false

		var segment_records: Array = []
		for chunk_segment_index in range(segment_count_here):
			var segment: StripSegment = p_segments[first_segment + chunk_segment_index]
			segment_records.append(segment.to_dictionary(chunk_segment_index))

		chunks.append(
			Chunk.make(
				chunk_index,
				first_segment,
				end_segment,
				(p_rows[first_segment] as StripRow)._station,
				(p_rows[end_segment] as StripRow)._station,
				mesh,
				shape,
				segment_records,
				collision_triangle_count
			)
		)
	return chunks


## Creates the engine resources of a closed row cycle. The row sequence is
## cyclic: segment i joins row i to row `(i+1) mod row_count`, so a chunk's
## last row wraps to row 0 for the chunk that owns the closure segment. Every
## chunk boundary, including the closure boundary between the last and first
## chunk, is interior and gets the same collision-only sliver policy as the
## open baker. A single-chunk bake owns the whole cycle and gets no sliver.
static func _build_closed_chunks(
	p_rows: Array, p_segments: Array, p_max_segments: int
) -> Array:
	var row_count := p_rows.size()
	var segment_count := p_segments.size()
	var chunk_count := ceili(float(segment_count) / float(p_max_segments))
	var chunks: Array = []

	for chunk_index in range(chunk_count):
		var first_segment := chunk_index * p_max_segments
		var end_segment := mini(first_segment + p_max_segments, segment_count)
		var segment_count_here := end_segment - first_segment

		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var indices := PackedInt32Array()
		for offset in range(segment_count_here + 1):
			var row: StripRow = p_rows[(first_segment + offset) % row_count]
			vertices.append(row._left)
			vertices.append(row._right)
			normals.append(row._up)
			normals.append(row._up)
			uvs.append(Vector2(UV_LEFT, row._station))
			uvs.append(Vector2(UV_RIGHT, row._station))
		for chunk_segment_index in range(segment_count_here):
			var base := chunk_segment_index * 2
			var next := base + 2
			indices.append(base)
			indices.append(next)
			indices.append(base + 1)
			indices.append(base + 1)
			indices.append(next)
			indices.append(next + 1)

		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

		var faces := PackedVector3Array()
		for offset in range(0, indices.size(), 3):
			faces.append(vertices[indices[offset]])
			faces.append(vertices[indices[offset + 1]])
			faces.append(vertices[indices[offset + 2]])
		var collision_triangle_count := indices.size() / 3

		# Every boundary of a multi-chunk closed bake is shared. Chunk 0 starts
		# on the closure row and the last chunk ends on it, so both get a sliver
		# there; the boundaries between consecutive chunks are the ordinary
		# interior boundaries.
		var has_shared_boundary := chunk_count > 1
		if first_segment > 0 or has_shared_boundary:
			var boundary_index := first_segment % row_count
			collision_triangle_count += _append_start_sliver(
				faces,
				p_rows[boundary_index],
				p_rows[(boundary_index + 1) % row_count],
				p_rows[(boundary_index - 1 + row_count) % row_count]
			)
		if end_segment < segment_count or has_shared_boundary:
			var boundary_index := end_segment % row_count
			collision_triangle_count += _append_end_sliver(
				faces,
				p_rows[boundary_index],
				p_rows[(boundary_index - 1 + row_count) % row_count],
				p_rows[(boundary_index + 1) % row_count]
			)
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		shape.backface_collision = false

		var segment_records: Array = []
		for chunk_segment_index in range(segment_count_here):
			var segment: StripSegment = p_segments[first_segment + chunk_segment_index]
			segment_records.append(segment.to_dictionary(chunk_segment_index))

		var s_end := (p_rows[end_segment % row_count] as StripRow)._station
		if end_segment >= segment_count:
			s_end = p_segments[segment_count - 1]._s_end
		chunks.append(
			Chunk.make(
				chunk_index,
				first_segment,
				end_segment % row_count,
				(p_rows[first_segment % row_count] as StripRow)._station,
				s_end,
				mesh,
				shape,
				segment_records,
				collision_triangle_count,
				true,
				(segment_count_here + 1) * 2
			)
		)
	return chunks


## Appends the collision-only start-boundary sliver quad to `p_faces` and
## returns the number of triangles added (two, or zero when no bounded sliver
## is possible). The sliver extrapolates from the shared boundary row backwards
## along the chunk's adjacent validated segment, so a pose exactly on the
## shared row lies inside this shape. Shared by the open and closed bakers.
static func _append_start_sliver(
	p_faces: PackedVector3Array,
	p_boundary: StripRow,
	p_next: StripRow,
	p_prev: StripRow
) -> int:
	var overlap := _seam_overlap_m(
		_row_chord_m(p_boundary, p_next), _row_chord_m(p_prev, p_boundary)
	)
	if overlap <= 0.0:
		return 0
	var direction := _seam_direction_m(p_boundary, p_next)
	if direction.length_squared() <= 0.0:
		return 0
	var extra_left := p_boundary._left - direction * overlap
	var extra_right := p_boundary._right - direction * overlap
	if not _finite_vector3(extra_left) or not _finite_vector3(extra_right):
		return 0
	var normal := (p_boundary._left - extra_left).cross(p_boundary._right - extra_left)
	if not _finite_vector3(normal) or normal.dot(p_boundary._up) >= 0.0:
		return 0
	p_faces.append(extra_left)
	p_faces.append(p_boundary._left)
	p_faces.append(extra_right)
	p_faces.append(extra_right)
	p_faces.append(p_boundary._left)
	p_faces.append(p_boundary._right)
	return 2


## Appends the collision-only end-boundary sliver quad to `p_faces` and returns
## the number of triangles added (two, or zero when no bounded sliver is
## possible). The sliver extrapolates from the shared boundary row forwards
## along the chunk's adjacent validated segment. Shared by the open and
## closed bakers.
static func _append_end_sliver(
	p_faces: PackedVector3Array,
	p_boundary: StripRow,
	p_prev: StripRow,
	p_next: StripRow
) -> int:
	var overlap := _seam_overlap_m(
		_row_chord_m(p_prev, p_boundary), _row_chord_m(p_boundary, p_next)
	)
	if overlap <= 0.0:
		return 0
	var direction := _seam_direction_m(p_prev, p_boundary)
	if direction.length_squared() <= 0.0:
		return 0
	var extra_left := p_boundary._left + direction * overlap
	var extra_right := p_boundary._right + direction * overlap
	if not _finite_vector3(extra_left) or not _finite_vector3(extra_right):
		return 0
	var normal := (extra_left - p_boundary._left).cross(extra_right - p_boundary._left)
	if not _finite_vector3(normal) or normal.dot(p_boundary._up) >= 0.0:
		return 0
	p_faces.append(p_boundary._left)
	p_faces.append(extra_left)
	p_faces.append(p_boundary._right)
	p_faces.append(p_boundary._right)
	p_faces.append(extra_left)
	p_faces.append(extra_right)
	return 2


# --- Small utilities ---------------------------------------------------------


static func _finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)


## Mean left/right displacement between two laid-out rows, in metres.
static func _row_chord_m(p_a: StripRow, p_b: StripRow) -> float:
	var left := p_b._left - p_a._left
	var right := p_b._right - p_a._right
	if not _finite_vector3(left) or not _finite_vector3(right):
		return 0.0
	var chord := 0.5 * (left.length() + right.length())
	if not is_finite(chord):
		return 0.0
	return chord


## Bounded collision-only overlap for one interior chunk boundary. The
## result never exceeds COLLISION_SEAM_OVERLAP_M and never exceeds a quarter
## of the shorter segment adjacent to the boundary. Boundaries whose cap is
## below MIN_COLLISION_SEAM_OVERLAP_M get no sliver rather than a degenerate
## face. Returns 0.0 when no finite sliver is possible.
static func _seam_overlap_m(p_inside_chord_m: float, p_outside_chord_m: float) -> float:
	if not is_finite(p_inside_chord_m) or not is_finite(p_outside_chord_m):
		return 0.0
	var shortest := minf(p_inside_chord_m, p_outside_chord_m)
	if shortest <= 0.0:
		return 0.0
	var overlap := minf(COLLISION_SEAM_OVERLAP_M, COLLISION_SEAM_OVERLAP_MAX_FRACTION * shortest)
	if not is_finite(overlap) or overlap < MIN_COLLISION_SEAM_OVERLAP_M:
		return 0.0
	return overlap


## Unit mean left/right direction from p_from to p_to, or ZERO when the
## displacement is nonfinite or has no length.
static func _seam_direction_m(p_from: StripRow, p_to: StripRow) -> Vector3:
	var left := p_to._left - p_from._left
	var right := p_to._right - p_from._right
	if not _finite_vector3(left) or not _finite_vector3(right):
		return Vector3.ZERO
	var direction := 0.5 * (left + right)
	if not _finite_vector3(direction):
		return Vector3.ZERO
	var length_sq := direction.length_squared()
	if not is_finite(length_sq) or length_sq <= 0.0:
		return Vector3.ZERO
	return direction / sqrt(length_sq)


static func _is_number(p_value: Variant) -> bool:
	return typeof(p_value) == TYPE_FLOAT or typeof(p_value) == TYPE_INT


static func _refuse(p_code: int, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": refusal_name(p_code),
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
		"bake": null,
		"chunks": [],
	}
