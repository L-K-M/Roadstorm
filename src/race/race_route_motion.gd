class_name RaceRouteMotion
extends RefCounted
## Branch-continuous route projection and ordered world-space gate sweeps.
##
## This component is deliberately independent of RaceSimulation and RaceState.
## The J24 coordinator supplies the participant's lap index and next required
## gate index, then commits the returned crossing only after the accepted Jolt
## motion is known. It never reads or writes a body pose.

const CourseProgress := preload("res://src/course/course_progress.gd")
const EPSILON := 1.0e-9
const STATION_EPSILON_M := 1.0e-6
const CONTINUITY_EPSILON_M := 1.0e-5
## Rounding allowance of the gate station check. World positions are single
## precision; on the six courses a point on a gate plane projected up to
## 9.2e-5 m beyond the plane's geometric bound.
const GATE_STATION_ROUNDING_M := 1.0e-3

enum MotionKind {
	TRAVEL,
	CORRECTION,
	TELEPORT,
	RESET,
}

enum Status {
	OK,
	INVALID_INPUT,
	OUTSIDE_SEARCH_BOUNDS,
	SEGMENT_TOO_LONG,
}

## Cross-section values are required because CourseProgress.Gate carries road
## width but no authored runoff/height profile. The normal gate limit is the
## gate's road half-width plus Config.runoff_m. An entry in
## Config.limits_by_gate_index replaces that derived half-width with an exact
## declared span; height limits always come from Config.
class Config extends RefCounted:
	var search_radius_m := 4.0
	var max_projection_distance_m := 4.0
	var max_segment_length_m := 4.0
	var runoff_m := -1.0
	var min_height_m := NAN
	var max_height_m := NAN
	var limits_by_gate_index: Dictionary = {}

	func is_valid() -> bool:
		return (
			is_finite(search_radius_m)
			and search_radius_m > 0.0
			and is_finite(max_projection_distance_m)
			and max_projection_distance_m > 0.0
			and is_finite(max_segment_length_m)
			and max_segment_length_m > 0.0
			and max_segment_length_m <= 4.0 + EPSILON
			and is_finite(runoff_m)
			and runoff_m >= 0.0
			and is_finite(min_height_m)
			and is_finite(max_height_m)
			and min_height_m <= max_height_m
		)

	func half_width_for(p_gate: CourseProgress.Gate) -> float:
		if p_gate == null:
			return NAN
		if limits_by_gate_index.has(p_gate.gate_index):
			var declared: Variant = limits_by_gate_index[p_gate.gate_index]
			if declared is float or declared is int:
				var half_width := float(declared)
				return half_width if is_finite(half_width) and half_width >= 0.0 else NAN
			return NAN
		return p_gate.width_m * 0.5 + runoff_m

## One accepted world-space segment from the production Jolt commit. Only
## TRAVEL can earn a gate. Times are absolute race microseconds when known;
## leaving them at -1 preserves the geometric fractions without inventing time.
class AcceptedSegment extends RefCounted:
	var from_position := Vector3.ZERO
	var to_position := Vector3.ZERO
	var motion_kind: int = MotionKind.TRAVEL
	var start_time_us := -1
	var end_time_us := -1

	static func make(
		p_from: Vector3,
		p_to: Vector3,
		p_motion_kind: int = MotionKind.TRAVEL,
		p_start_time_us: int = -1,
		p_end_time_us: int = -1
	) -> AcceptedSegment:
		var segment := AcceptedSegment.new()
		segment.from_position = p_from
		segment.to_position = p_to
		segment.motion_kind = p_motion_kind
		segment.start_time_us = p_start_time_us
		segment.end_time_us = p_end_time_us
		return segment

class RouteProjection extends RefCounted:
	var status: int = Status.INVALID_INPUT
	var station_s := 0.0
	var canonical_station_s := 0.0
	var lateral_m := 0.0
	var height_m := 0.0
	var distance_m := INF
	var sample_index := -1
	var segment_fraction := 0.0
	var error := ""

	func get_ok() -> bool:
		return status == Status.OK

class GateCrossing extends RefCounted:
	var gate_index := -1
	var segment_index := -1
	var within_segment_fraction := 0.0
	var station_s := 0.0
	var crossing_time_us := -1
	var lateral_m := 0.0
	var height_m := 0.0

## A gate's crossing plane as sweep() tests it.
class GatePlane extends RefCounted:
	var position := Vector3.ZERO
	var forward := Vector3.ZERO
	var right := Vector3.ZERO
	var up := Vector3.ZERO
	## Largest sine of the angle between `forward` and a route chord the plane
	## touches; bounds how far a point on the plane projects from its station.
	var chord_sine := 0.0

class TickResult extends RefCounted:
	var status: int = Status.INVALID_INPUT
	var projection: RouteProjection = null
	## Signed station change earned by accepted TRAVEL segments in this sweep.
	## Published only after the complete sweep succeeds.
	var travel_station_delta_m := 0.0
	# Forward correction never earns credit; backward correction offsets travel.
	var credited_station_delta_m := 0.0
	var crossings: Array[GateCrossing] = []
	var error := ""

	func get_ok() -> bool:
		return status == Status.OK

var _progress: CourseProgress.Progress
var _config: Config
var _samples: Array[CourseProgress.ProgressSample] = []
# Progress samples expose read-only values through script getters. Packed
# copies of the fields used per projection, and the invariant segment
# geometry, keep each tick's projections free of getter calls.
var _stations := PackedFloat64Array()
var _positions := PackedVector3Array()
var _rights := PackedVector3Array()
var _ups := PackedVector3Array()
var _segment_chords: Array[Vector3] = []
var _segment_lengths_squared := PackedFloat64Array()
var _gates: Array[CourseProgress.Gate] = []
# The plane sweep() tests for each gate, in gate order. See _gate_plane().
var _gate_planes: Array[GatePlane] = []
var _lap_length_m := 0.0
var _closed := false
var _prestart_min_station_s := NAN
var _prestart_position := Vector3.ZERO


func _init(p_progress: CourseProgress.Progress, p_config: Config) -> void:
	_progress = p_progress
	_config = p_config
	if _progress != null:
		_closed = _progress.closed
		_lap_length_m = _progress.lap_length_m
		for sample in _progress.progress_samples:
			_samples.append(sample as CourseProgress.ProgressSample)
		for sample in _samples:
			_stations.append(sample.station_s if sample != null else NAN)
			_positions.append(sample.position if sample != null else Vector3.ZERO)
			_rights.append(sample.right if sample != null else Vector3.ZERO)
			_ups.append(sample.up if sample != null else Vector3.ZERO)
		for index in range(maxi(0, _samples.size() - 1)):
			var a := _samples[index]
			var b := _samples[index + 1]
			var chord := b.position - a.position if a != null and b != null else Vector3.ZERO
			_segment_chords.append(chord)
			_segment_lengths_squared.append(chord.length_squared())
		for gate in _progress.gates:
			_gates.append(gate as CourseProgress.Gate)
			_gate_planes.append(_gate_plane(gate as CourseProgress.Gate))
		_cache_open_prestart_segment()


## Project one accepted world position into the local route branch containing
## p_previous_station_s. On a closed course station_s remains unwrapped across
## the seam; canonical_station_s is always in [0, lap_length_m).
func project(p_previous_station_s: float, p_world_position: Vector3) -> RouteProjection:
	if not _input_valid():
		var invalid := RouteProjection.new()
		invalid.error = "invalid route-motion input"
		return invalid
	if _samples.size() < 2:
		var short := RouteProjection.new()
		short.error = "route needs at least two cached progress samples"
		return short
	return _project_valid(p_previous_station_s, p_world_position)


# project() after the caller has checked `_input_valid()`. sweep() checks it
# once for all of its projections; nothing can change it in between.
func _project_valid(p_previous_station_s: float, p_world_position: Vector3) -> RouteProjection:
	var result := RouteProjection.new()
	if not is_finite(p_previous_station_s) or not _finite_vector(p_world_position):
		result.error = "invalid route-motion input"
		return result
	# A later open-course bend can lie behind the starting tangent. Only
	# enforce the virtual segment's rear boundary while the previous cursor is
	# itself on that segment; ordinary course projection handles later bends.
	if is_finite(_prestart_min_station_s) and p_previous_station_s < _samples[0].station_s:
		var prestart_first := _samples[0]
		var signed_station := prestart_first.station_s + (p_world_position - prestart_first.position).dot(prestart_first.forward)
		if signed_station < prestart_first.station_s - EPSILON:
			if signed_station < _prestart_min_station_s - EPSILON:
				result.status = Status.OUTSIDE_SEARCH_BOUNDS
				result.error = "position is outside the bounded open start-grid segment"
				return result
			if absf(signed_station - p_previous_station_s) > _config.search_radius_m + EPSILON:
				result.status = Status.OUTSIDE_SEARCH_BOUNDS
				result.error = "open start-grid position is outside the local search"
				return result

	var lookup_station := p_previous_station_s
	if _closed:
		lookup_station = fposmod(p_previous_station_s, _lap_length_m)
	var search_radius := _config.search_radius_m
	var minimum := lookup_station - search_radius
	var maximum := lookup_station + search_radius
	# Candidates are the local window, then on a closed loop its wrapped
	# tails, each contiguous and scanned in ascending order; an index already
	# scanned is skipped. Ties keep the first candidate, so this order is part
	# of the result.
	var last_segment := _samples.size() - 2
	var window_first := maxi(0, _lower_bound_station(minimum) - 1)
	var window_last := mini(last_segment, _lower_bound_station(maximum))
	var low_tail_first := 0
	var low_tail_last := -1
	var high_tail_first := 0
	var high_tail_last := -1
	if _closed:
		if minimum < 0.0:
			low_tail_first = maxi(0, _lower_bound_station(minimum + _lap_length_m) - 1)
			low_tail_last = mini(last_segment, _lower_bound_station(_lap_length_m))
		if maximum > _lap_length_m:
			high_tail_first = maxi(0, _lower_bound_station(0.0) - 1)
			high_tail_last = mini(last_segment, _lower_bound_station(maximum - _lap_length_m))
	var stations := _stations
	var positions := _positions
	var best_distance := INF
	var best_station_delta := INF
	var best_index := -1
	var best_fraction := 0.0
	var best_point := Vector3.ZERO
	var best_station := p_previous_station_s
	var best_found := false

	for range_index in range(3):
		var first := window_first
		var last := window_last
		if range_index == 1:
			first = low_tail_first
			last = low_tail_last
		elif range_index == 2:
			first = high_tail_first
			last = high_tail_last
		for index in range(first, last + 1):
			if range_index > 0 and index >= window_first and index <= window_last:
				continue
			if range_index == 2 and index >= low_tail_first and index <= low_tail_last:
				continue
			var a_station: float = stations[index]
			var span: float = stations[index + 1] - a_station
			if span <= EPSILON:
				continue
			var start_station := a_station
			if _closed:
				start_station += roundf((p_previous_station_s - a_station) / _lap_length_m) * _lap_length_m
			var end_station := start_station + span
			if (
				end_station < p_previous_station_s - search_radius - EPSILON
				or start_station > p_previous_station_s + search_radius + EPSILON
			):
				continue
			var chord := _segment_chords[index]
			var length_squared := _segment_lengths_squared[index]
			if length_squared <= EPSILON * EPSILON:
				continue
			var a_position: Vector3 = positions[index]
			var fraction := clampf((p_world_position - a_position).dot(chord) / length_squared, 0.0, 1.0)
			var point := a_position + chord * fraction
			var distance := point.distance_to(p_world_position)
			var station := lerpf(start_station, end_station, fraction)
			var station_delta := absf(station - p_previous_station_s)
			if (
				distance < best_distance - EPSILON
				or (
					absf(distance - best_distance) <= EPSILON
					and station_delta < best_station_delta - EPSILON
				)
			):
				best_distance = distance
				best_station_delta = station_delta
				best_index = index
				best_fraction = fraction
				best_point = point
				best_station = station
				best_found = true

	if _prestart_segment_in_search(minimum, maximum):
		var first := _samples[0]
		var start_station := _prestart_min_station_s
		var end_station := first.station_s
		var chord := first.position - _prestart_position
		var length_squared := chord.length_squared()
		if length_squared > EPSILON * EPSILON:
			var raw_fraction := (p_world_position - _prestart_position).dot(chord) / length_squared
			# Unlike an ordinary sampled segment, the virtual grid segment has no
			# authored continuation beyond either endpoint. Do not clamp a point
			# from outside that bounded interval onto its nearest end.
			if raw_fraction >= -EPSILON and raw_fraction <= 1.0 + EPSILON:
				var fraction := clampf(raw_fraction, 0.0, 1.0)
				var point := _prestart_position + chord * fraction
				var distance := point.distance_to(p_world_position)
				var station := lerpf(start_station, end_station, fraction)
				var station_delta := absf(station - p_previous_station_s)
				# The virtual segment can be much longer than the local search.
				# Window overlap alone must not permit a distant projection.
				if station_delta <= _config.search_radius_m + EPSILON and (
					distance < best_distance - EPSILON
					or (
						absf(distance - best_distance) <= EPSILON
						and station_delta < best_station_delta - EPSILON
					)
				):
					best_distance = distance
					best_station_delta = station_delta
					best_index = -1
					best_fraction = fraction
					best_point = point
					best_station = station
					best_found = true

	if not best_found:
		result.status = Status.OUTSIDE_SEARCH_BOUNDS
		result.error = "no route segment in the bounded local search"
		return result
	result.distance_m = best_distance
	result.sample_index = best_index
	result.segment_fraction = best_fraction
	result.station_s = best_station
	result.canonical_station_s = fposmod(best_station, _lap_length_m) if _closed else best_station
	if best_distance > _config.max_projection_distance_m + EPSILON:
		result.status = Status.OUTSIDE_SEARCH_BOUNDS
		result.error = "accepted position is outside the local projection bound"
		return result
	var right: Vector3
	var up: Vector3
	if best_index < 0:
		right = _rights[0].normalized()
		up = _ups[0].normalized()
	else:
		right = _rights[best_index].lerp(_rights[best_index + 1], best_fraction).normalized()
		up = _ups[best_index].lerp(_ups[best_index + 1], best_fraction).normalized()
	result.lateral_m = (p_world_position - best_point).dot(right)
	result.height_m = (p_world_position - best_point).dot(up)
	result.status = Status.OK
	return result


## Sweep accepted world-space segments in order. The coordinator must call this
## once per committed Jolt tick and pass RaceParticipant.lap_index and
## RaceParticipant.next_gate_index unchanged. A crossing is emitted only for
## that expected gate, on a forward legal TRAVEL segment, inside the declared
## cross-section. Correction, teleport and reset segments update projection
## continuity but can never emit a crossing.
func sweep(
	p_previous_station_s: float,
	p_segments: Array[AcceptedSegment],
	p_lap_index: int,
	p_next_gate_index: int
) -> TickResult:
	var result := TickResult.new()
	if not _input_valid() or p_lap_index < 0 or p_next_gate_index < 0:
		result.error = "invalid route-motion sweep input"
		return result
	if p_segments.is_empty():
		result.status = Status.OK
		return result
	var gate: CourseProgress.Gate = _progress.gate(p_next_gate_index)
	if gate == null:
		result.error = "next required gate does not exist"
		return result
	var half_width := _config.half_width_for(gate)
	if not is_finite(half_width):
		result.error = "expected gate has no valid declared cross-section"
		return result
	var plane: GatePlane = _gate_planes[p_next_gate_index]
	# A point of the cross-section at lateral l and height h on the plane
	# projects onto a chord within (|l| + |h|) * chord_sine of the station.
	var vertical_reach := maxf(absf(_config.min_height_m), absf(_config.max_height_m))
	var station_tolerance := (half_width + vertical_reach) * plane.chord_sine + GATE_STATION_ROUNDING_M

	var station := p_previous_station_s
	var travel_station_delta_m := 0.0
	var credited_station_delta_m := 0.0
	var previous_to := Vector3.ZERO
	for index in range(p_segments.size()):
		var segment := p_segments[index]
		if segment == null:
			result.status = Status.INVALID_INPUT
			result.error = "null accepted segment"
			return result
		if (
			not _finite_vector(segment.from_position)
			or not _finite_vector(segment.to_position)
			or segment.motion_kind < MotionKind.TRAVEL
			or segment.motion_kind > MotionKind.RESET
		):
			result.status = Status.INVALID_INPUT
			result.error = "invalid accepted segment at index %d" % index
			return result
		if index > 0 and segment.from_position.distance_to(previous_to) > CONTINUITY_EPSILON_M:
			result.status = Status.INVALID_INPUT
			result.error = "accepted segments are not contiguous at index %d" % index
			return result
		var motion := segment.to_position - segment.from_position
		if motion.length() > _config.max_segment_length_m + EPSILON:
			result.status = Status.SEGMENT_TOO_LONG
			result.error = "accepted segment exceeds the reviewed 4 m tick envelope"
			return result

		var from_projection := _project_valid(station, segment.from_position)
		if not from_projection.get_ok():
			result.status = from_projection.status
			result.error = "segment start: " + from_projection.error
			return result
		var to_projection := _project_valid(from_projection.station_s, segment.to_position)
		if not to_projection.get_ok():
			result.status = to_projection.status
			result.error = "segment end: " + to_projection.error
			return result
		station = to_projection.station_s
		var segment_delta := to_projection.station_s - from_projection.station_s
		if segment.motion_kind == MotionKind.TRAVEL:
			travel_station_delta_m += segment_delta
			credited_station_delta_m += segment_delta
		else:
			# Backward correction offsets travel; forward correction never earns credit.
			credited_station_delta_m += minf(0.0, segment_delta)
		previous_to = segment.to_position
		result.projection = to_projection

		if segment.motion_kind != MotionKind.TRAVEL or not result.crossings.is_empty():
			continue
		var forward_delta := motion.dot(plane.forward)
		if forward_delta <= EPSILON:
			continue
		var from_plane := (segment.from_position - plane.position).dot(plane.forward)
		var to_plane := (segment.to_position - plane.position).dot(plane.forward)
		if from_plane >= 0.0 or to_plane < 0.0:
			continue
		var gate_station := _continuous_gate_station(gate, from_projection.station_s)
		# The segment must lie on the gate's branch: its stations must reach
		# the gate's station, within how far the gate plane can stray from the
		# station's projection isoline over the cross-section. On a bend the
		# plane and the isoline disagree by up to about 1 m at the road edge
		# (measured on the six courses), more than a tick's travel, and wide
		# crossings were refused and later reset for a missed gate. Outside a
		# bend, points in the wedge between two chord normals all project onto
		# the shared sample, so a forward segment there can keep its station;
		# only a falling station is refused.
		if (
			gate_station < from_projection.station_s - station_tolerance
			or gate_station > to_projection.station_s + station_tolerance
			or to_projection.station_s < from_projection.station_s - EPSILON
		):
			continue
		var fraction := clampf(from_plane / (from_plane - to_plane), 0.0, 1.0)
		var crossing_point := segment.from_position.lerp(segment.to_position, fraction)
		var lateral := (crossing_point - plane.position).dot(plane.right)
		var height := (crossing_point - plane.position).dot(plane.up)
		if absf(lateral) > half_width + EPSILON:
			continue
		if height < _config.min_height_m - EPSILON or height > _config.max_height_m + EPSILON:
			continue
		var crossing := GateCrossing.new()
		crossing.gate_index = gate.gate_index
		crossing.segment_index = index
		crossing.within_segment_fraction = fraction
		crossing.station_s = lerpf(from_projection.station_s, to_projection.station_s, fraction)
		crossing.lateral_m = lateral
		crossing.height_m = height
		if segment.start_time_us >= 0 and segment.end_time_us >= segment.start_time_us:
			crossing.crossing_time_us = segment.start_time_us + roundi(fraction * float(segment.end_time_us - segment.start_time_us))
		result.crossings.append(crossing)

	result.status = Status.OK
	result.travel_station_delta_m = travel_station_delta_m
	result.credited_station_delta_m = credited_station_delta_m
	return result


func _input_valid() -> bool:
	return (
		_progress != null
		and _config != null
		and _config.is_valid()
		and _samples.size() >= 2
		and is_finite(_lap_length_m)
		and _lap_length_m > 0.0
	)


func _cache_open_prestart_segment() -> void:
	if _closed or _samples.size() < 2 or _progress.start_grid == null:
		return
	var minimum := INF
	for raw in _progress.start_grid.slots:
		var slot := raw as CourseProgress.GridSlot
		if slot == null or not is_finite(slot.station_s):
			continue
		minimum = minf(minimum, slot.station_s)
	var first := _samples[0]
	if not is_finite(minimum) or minimum >= first.station_s - EPSILON:
		return
	minimum -= CourseProgress.OPEN_GRID_REAR_MARGIN_M
	if not _finite_vector(first.position) or not _finite_vector(first.forward):
		return
	var position := first.position + first.forward * (minimum - first.station_s)
	var chord := first.position - position
	if not _finite_vector(position) or chord.length_squared() <= EPSILON * EPSILON:
		return
	_prestart_min_station_s = minimum
	_prestart_position = position


func _prestart_segment_in_search(minimum: float, maximum: float) -> bool:
	if not is_finite(_prestart_min_station_s):
		return false
	return (
		minimum <= _samples[0].station_s + EPSILON
		and maximum >= _prestart_min_station_s - EPSILON
	)


func _finite_vector(p_value: Vector3) -> bool:
	return is_finite(p_value.x) and is_finite(p_value.y) and is_finite(p_value.z)


func _lower_bound_station(p_station: float) -> int:
	var lo := 0
	var hi := _stations.size()
	while lo < hi:
		var mid := (lo + hi) / 2
		if _stations[mid] < p_station:
			lo = mid + 1
		else:
			hi = mid
	return lo


# CourseProgress poses a gate at its nearest frame, while RaceState, RaceRules
# and the kinematic backend place it at its own station. The two differ for a
# gate between frames, such as one that evenly divides a long span between
# gate anchors (Metro Sunset gate 47 lies 3.07 m before its frame, Stormpeak
# Finale gate 49 3.26 m). A crossing of the frame pose is then that far past the
# gate's station, more than one tick's travel, so the station check in sweep()
# refused every crossing and the car could never earn the gate. Such a gate's
# plane is interpolated at its station between the two progress samples around
# it, as project() interpolates right and up; a gate on a sample keeps its pose.
func _gate_plane(p_gate: CourseProgress.Gate) -> GatePlane:
	var plane := GatePlane.new()
	if p_gate == null:
		return plane
	plane.position = p_gate.position
	plane.forward = p_gate.forward
	plane.right = p_gate.right
	plane.up = p_gate.up
	var station := p_gate.station_s
	var upper := _lower_bound_station(station)
	var last_segment := _segment_chords.size() - 1
	if upper < _stations.size() and _stations[upper] == station:
		# The chords into and out of the gate's sample, across a closed seam.
		var into := upper - 1
		var out := upper
		if _closed and into < 0:
			into = last_segment
		if _closed and out > last_segment:
			out = 0
		plane.chord_sine = _chord_sine(plane.forward, [into, out])
		return plane
	if upper <= 0 or upper >= _stations.size():
		return plane
	var lower := upper - 1
	var span := _stations[upper] - _stations[lower]
	if span <= EPSILON or _samples[lower] == null or _samples[upper] == null:
		return plane
	var weight := (station - _stations[lower]) / span
	plane.position = _positions[lower].lerp(_positions[upper], weight)
	plane.forward = _samples[lower].forward.lerp(_samples[upper].forward, weight).normalized()
	plane.right = _rights[lower].lerp(_rights[upper], weight).normalized()
	plane.up = _ups[lower].lerp(_ups[upper], weight).normalized()
	# A gate near either sample can reach the neighbouring chords too.
	plane.chord_sine = _chord_sine(plane.forward, [lower - 1, lower, upper])
	return plane


func _chord_sine(p_forward: Vector3, p_segments: Array) -> float:
	var normal := p_forward.normalized()
	var sine := 0.0
	for raw in p_segments:
		var segment := int(raw)
		if segment < 0 or segment >= _segment_chords.size() or _segment_lengths_squared[segment] <= EPSILON * EPSILON:
			continue
		sine = maxf(sine, normal.cross(_segment_chords[segment].normalized()).length())
	return sine


func _continuous_gate_station(p_gate: CourseProgress.Gate, p_near_station: float) -> float:
	if not _closed:
		return p_gate.station_s
	return p_gate.station_s + roundf((p_near_station - p_gate.station_s) / _lap_length_m) * _lap_length_m

