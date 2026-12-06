class_name GroundSupportProbe
extends RefCounted
## Bounded, nonmutating ground-support sensing for one `CharacterBody3D`
## rectangular hull (M1.4 laboratory slice).
##
## The probe casts exactly five downward physics ray queries from one
## caller-supplied world transform: one central probe at the hull local origin
## and four footprint probes inset from the hull edges. It never moves the
## body, never writes any input, and never issues a query before every input
## has been validated. Invalid configuration, hull, transform or nonfinite
## values fail atomically with zero queries issued.
##
## The supplied frame must also be world-upright: a sideways frame casts
## horizontally and an inverted frame casts upward, so neither is a legal
## ground-sensing pose even when a support-shaped surface lies along the ray.
## `dot(local +Y, world +Y)` below `min_frame_up_dot` refuses the call
## atomically with zero queries.
##
## Coordinate convention:
##   * world units are metres and world +Y is up;
##   * the hull local frame follows the project car convention: local +X is
##     right, local +Y is up and local +Z is rearward (the nose points -Z);
##   * the supplied transform describes the hull box frame: the hull is
##     centred on the transform origin and spans `hull_size_m / 2` about it;
##   * each probe starts at local `(offset_x, 0, offset_z)` (the hull
##     mid-plane, not the bottom face) and casts along `-basis.y`;
##   * `support_distance_m` is measured along that local down axis from the
##     transform origin; `support_height_m` is the world-vertical drop from
##     the origin to the chosen support point.
##
## The footprint offsets are inset by `footprint_inset_fraction` of each
## half-extent, so they stay inside the hull footprint for any rectangular
## envelope. A hit counts as legal support only when its surface normal has
## `dot(normal, world +Y) >= min_up_dot`, lies at or below the probe start,
## and is within `max_support_distance_m`. Ceilings and wall-like surfaces
## are therefore never promoted to support.
##
## `grounded` requires either a legal central hit or one uniquely largest
## coherent cluster of legal footprint support distances. A cluster is a set
## of footprint distances whose spread (maximum minus minimum) is at most
## `footprint_support_spread_max_m` (including the probe's distance
## tolerance). Clusters are formed in ascending distance order and only
## clusters that cannot be extended by either neighbouring distance are
## candidates; a qualifying cluster must also contain at least
## `required_footprint_hits` hits. Equal-largest clusters, such as a 2+2
## split across two levels, are ambiguous and leave the body ungrounded.
## That lets a body whose centre hangs over a legal road seam stay grounded
## when three footprints agree and a fourth reads a lower shoulder, while an
## ambiguous split or a lone distant hit cannot claim support by itself.
##
## The selected support telemetry is bound to that grounding witness: when
## the centre hit grounds, identity, point, height, distance and normal come
## from the centre hit alone; when a footprint cluster grounds, they come
## from the closest member of that cluster (ties keep the earliest fixed
## probe order) and `support_normal` averages only that cluster's normals.
## When the body is not grounded no witness exists, so `support_*` is a
## deterministic diagnostic reading of the closest legal hit overall with
## `support_normal` averaged over every legal hit; then
## `support_is_grounding_witness` is false and the telemetry is not a
## support claim.
##
## Limitations, stated rather than hidden:
##   * point rays have no skin or radius; a seam can fall between the five
##     sample points and thin geometry can be missed;
##   * this is sensing only. It does not sweep, depenetrate, attract, snap or
##     recover, and it makes no claim that the motor should adhere;
##   * physics areas are ignored, so area-tagged surfaces are invisible here;
##     bodies that pass the collision mask (including other cars) read as
##     support;
##   * every ray hit records stable collider identity (`collider_id`, `rid`,
##     `shape`), and the selected support exposes the same triple. The sensor
##     keeps IDs and the shape index only, never a strong reference to the
##     collider object. The selected support identity is bound to the
##     grounding witness above, so a closer hit outside that witness cannot
##     supply it. Identity lets a caller separate a road from a same-mask
##     car roof; this probe does not judge route, clearance or
##     relative-motion eligibility.
##   * only rectangular box hulls with the centred convention above are
##     supported; the body scale must be one;
##   * rays use front-face Jolt queries; geometry seen edge-on may not
##     register. Outside-origin is the default; the adapter explicitly enables
##     inside-origin hits only for bounded support recovery;
##   * any legal-normal surface below the probe origin counts as support; the
##     caller must supply route/height context to tell a low ceiling from a
##     road;
##   * the upright gate bounds frame attitude only. It rejects sideways and
##     inverted poses; it does not by itself prove the ray reaches ground
##     rather than another surface that happens to face the cast.
##
## Thresholds here are provisional laboratory defaults, not frozen handling
## coefficients. M1.4 owns final adhesion, landing and attraction values.

enum Status {
	OK,
	REJECTED_INVALID_INPUT,
}

## Exactly one central probe plus four footprint probes.
const PROBE_COUNT := 5
## Hard ceiling for a configured probe length, metres. Keeps sensing work
## bounded and independent of caller enthusiasm.
const ABSOLUTE_MAX_RAY_LENGTH_M := 2.0
## Tolerance for requiring the actual collision shape to match `Config`.
const HULL_MATCH_TOLERANCE_M := 1e-6
## Tolerance for rejecting a scaled, skewed or non-finite supplied basis.
const TRANSFORM_BASIS_TOLERANCE := 1e-4
## A hit this far above its probe start is an upward/overhead reading.
const ABOVE_START_TOLERANCE_M := 1e-6
## Slack for ray-length and support-distance comparisons.
const DISTANCE_TOLERANCE_M := 1e-6
## Below this length a returned normal is treated as degenerate.
const NORMAL_MIN_LENGTH := 1e-6
## Probe labels in fixed probe order.
const PROBE_LABELS: Array[String] = [
	"center",
	"rear_right",
	"rear_left",
	"front_right",
	"front_left",
]


## Explicit, caller-supplied sensing envelope.
##
## Every physical number used by `probe()` is a field here. The initializers
## are documented laboratory defaults; a coordinator or car resource supplies
## its own values and changing them changes the sensed envelope only.
class Config extends RefCounted:
	## Collision hull envelope (width X, height Y, length Z) in metres. Must
	## match the body's actual BoxShape3D so the probe offsets describe the
	## real footprint. Laboratory envelope, not a car specification.
	var hull_size_m := Vector3(1.8, 1.0, 3.8)
	## Hard ray length from each probe start, metres. Capped by
	## `ABSOLUTE_MAX_RAY_LENGTH_M`.
	var ray_length_m := 1.0
	## Closest legal support the sensor will report, metres along the probe
	## axis. Hits farther than this are recorded but never count as support,
	## so a distant floor seen through a seam cannot be promoted. Must not
	## exceed `ray_length_m`.
	var max_support_distance_m := 0.75
	## Footprint inset as a fraction of each hull half-extent, in
	## [0, 0.5). Zero places probes on the hull edges; 0.15 keeps them just
	## inside.
	var footprint_inset_fraction := 0.15
	## Minimum `dot(unit_normal, world +Y)` for a hit to be legal floor,
	## measured against the world up axis rather than the hull attitude so a
	## rolled or pitched body cannot excuse a wall or ceiling. 0.5 admits slopes
	## up to 30 degrees from horizontal, above the 12% grade and +/-12 degree
	## banking targets, and rejects wall-like normals.
	var min_up_dot := 0.5
	## Minimum `dot(local hull +Y, world +Y)` for the supplied frame to be a
	## legal ground-sensing pose. 0.5 admits a frame tilted up to 60 degrees
	## from vertical, well beyond the +/-12 degree banking target, while a
	## sideways frame (dot 0) and an inverted frame (dot -1) are refused before
	## any query. Separate from `min_up_dot` because it gates frame attitude,
	## not surface slope.
	var min_frame_up_dot := 0.5
	## Adapter recovery may start at or just inside a supporting face. The
	## standalone laboratory default remains outside-origin only.
	var hit_from_inside_origin := false
	## Legal footprint hits required to ground a body whose centre probe
	## found no support, in [1, 4].
	var required_footprint_hits := 2
	## Maximum spread among the legal footprint support distances for the
	## centre-miss ground decision, metres.
	var footprint_support_spread_max_m := 0.25


	func footprint_offsets() -> Array[Vector3]:
		var half_x := 0.5 * hull_size_m.x
		var half_z := 0.5 * hull_size_m.z
		var x := half_x * (1.0 - footprint_inset_fraction)
		var z := half_z * (1.0 - footprint_inset_fraction)
		return [
			Vector3(0.0, 0.0, 0.0),
			Vector3(x, 0.0, z),
			Vector3(-x, 0.0, z),
			Vector3(x, 0.0, -z),
			Vector3(-x, 0.0, -z),
		]


	func is_valid() -> bool:
		if not GroundSupportProbe._finite_positive_vector3(hull_size_m):
			return false
		if not GroundSupportProbe._finite(ray_length_m) or ray_length_m <= 0.0:
			return false
		if ray_length_m > ABSOLUTE_MAX_RAY_LENGTH_M:
			return false
		if not GroundSupportProbe._finite(max_support_distance_m) or max_support_distance_m <= 0.0:
			return false
		# A support bound beyond the ray length would report a distance the
		# sensor can never observe.
		if max_support_distance_m > ray_length_m:
			return false
		if (
			not GroundSupportProbe._finite(footprint_inset_fraction)
			or footprint_inset_fraction < 0.0
			or footprint_inset_fraction >= 0.5
		):
			return false
		if not GroundSupportProbe._finite(min_up_dot) or min_up_dot < 0.0 or min_up_dot > 1.0:
			return false
		# Zero would admit a perfectly sideways frame, so the gate needs a
		# strictly positive threshold.
		if (
			not GroundSupportProbe._finite(min_frame_up_dot)
			or min_frame_up_dot <= 0.0
			or min_frame_up_dot > 1.0
		):
			return false
		if required_footprint_hits < 1 or required_footprint_hits > 4:
			return false
		if (
			not GroundSupportProbe._finite(footprint_support_spread_max_m)
			or footprint_support_spread_max_m < 0.0
		):
			return false
		if footprint_support_spread_max_m > ABSOLUTE_MAX_RAY_LENGTH_M:
			return false
		return true


## Outcome of one probe call. All per-probe fields are world-space.
class Result extends RefCounted:
	var status: Status = Status.OK
	var rejection_reason := ""
	## Alignment of the supplied frame's local +Y with world +Y at entry.
	var frame_up_dot := 0.0
	## True when the ground rule below is satisfied.
	var grounded := false
	## True when the central probe alone found legal support.
	var center_supported := false
	## Number of legal support hits across all five probes.
	var support_count := 0
	## Number of legal support hits among the four footprint probes.
	var footprint_support_count := 0
	## Size of the uniquely largest coherent footprint-distance cluster, even
	## when it has fewer than `required_footprint_hits` members. Zero when the
	## centre supports, no footprint is legal, or the largest cluster is tied.
	var grounding_cluster_size := 0
	## Probe indices of that cluster in fixed probe order, empty when no
	## unique cluster exists or the centre supports.
	var grounding_cluster_indices: Array[int] = []
	## Selected legal support point below the transform origin, if any. When
	## grounded this is the grounding-witness hit (the centre, or the closest
	## cluster member); otherwise it is the deterministic diagnostic closest
	## legal hit.
	var has_support := false
	var support_probe_index := -1
	var support_point := Vector3.ZERO
	## Normal of the selected support witness: the centre hit's normal when
	## the centre grounds, otherwise the normalized average of the grounding
	## cluster's normals; when ungrounded, the average of every legal hit as
	## a diagnostic. Zero when the average cancels below `min_up_dot`.
	var support_normal := Vector3.ZERO
	## Distance from the transform origin to the support point along local
	## down, metres.
	var support_distance_m := 0.0
	## World-vertical drop from the transform origin to the support point,
	## metres (positive below the origin).
	var support_height_m := 0.0
	## Stable identity of the selected legal support hit. The defaults mean
	## "no selected support": no legal hit, or an atomic refusal. These are
	## sensor telemetry only; they carry no route, clearance or eligibility
	## verdict.
	var support_collider_id := -1
	var support_rid := RID()
	var support_shape_index := -1
	## Probe indices whose hits form the grounding witness used for the
	## selected support and normal: `[0]` when the centre grounds, the unique
	## coherent footprint cluster when it grounds, empty when ungrounded.
	## Empty means the support telemetry above and below is a deterministic
	## diagnostic reading, not a grounding claim.
	var grounding_witness_indices: Array[int] = []
	## True when the selected support belongs to `grounding_witness_indices`.
	var support_is_grounding_witness := false
	## Validated detail for each of the five probes, in fixed order.
	var probes: Array[Dictionary] = []
	## Actual `intersect_ray` calls issued. Five on success, zero on refusal.
	var queries_used := 0
	var world_transform := Transform3D()


## Probe one explicit hull pose without moving the body or mutating any input.
##
## `world_transform` is the hull frame to sense from; it need not equal the
## body's current `global_transform`. The body supplies only its collision
## mask and RID (excluded), so a caller can evaluate a simulated pose before
## committing it.
static func probe(
	body: CharacterBody3D,
	hull_shape: BoxShape3D,
	config: Config,
	world_transform: Transform3D
) -> Result:
	var result := Result.new()
	result.world_transform = world_transform
	if body == null or hull_shape == null or config == null:
		return _reject(result, "null body, hull shape or config")
	if not config.is_valid():
		return _reject(result, "invalid support probe config")
	if not _finite_positive_vector3(hull_shape.size):
		return _reject(result, "nonfinite or non-positive hull shape")
	if hull_shape.size.distance_to(config.hull_size_m) > HULL_MATCH_TOLERANCE_M:
		return _reject(result, "collision hull does not match the documented envelope")
	if not body.scale.is_equal_approx(Vector3.ONE):
		return _reject(result, "scaled body is outside the documented box-hull convention")
	if not _transform_is_usable(world_transform):
		return _reject(result, "nonfinite, scaled or non-orthonormal transform")
	# Attitude gate before any query: a sideways or inverted frame is not a
	# legal ground-sensing pose regardless of what lies along its cast.
	var frame_up_dot := world_transform.basis.y.dot(Vector3.UP)
	result.frame_up_dot = frame_up_dot
	if frame_up_dot < config.min_frame_up_dot:
		return _reject(
			result,
			"hull frame is outside the world-upright gate (up dot %.6f)" % frame_up_dot
		)
	var world := body.get_world_3d()
	if world == null or world.direct_space_state == null:
		return _reject(result, "body is not inside a physics world")

	var space := world.direct_space_state
	# The cast follows the hull's local down so a banked or pitched pose still
	# probes its own footprint. Legal-normal acceptance is measured against
	# world +Y so a rolled body cannot excuse a wall or ceiling.
	var down := -world_transform.basis.y
	var up := Vector3.UP
	var offsets := config.footprint_offsets()
	var probes: Array[Dictionary] = []
	var valid_distances: Array[float] = []
	var valid_normals: Array[Vector3] = []
	var valid_indices: Array[int] = []
	var queries := 0
	# Every ray shares mask, exclusion and face options; only its endpoints
	# change, so one query object serves all five intersect_ray calls.
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = body.collision_mask
	query.exclude = [body.get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.hit_from_inside = config.hit_from_inside_origin

	for index in range(PROBE_COUNT):
		var local_offset: Vector3 = offsets[index]
		var start := world_transform * local_offset
		var end := start + down * config.ray_length_m
		query.from = start
		query.to = end

		var hit: Dictionary = space.intersect_ray(query)
		queries += 1
		var hit_found := not hit.is_empty()
		var collider_id := -1
		var rid := RID()
		var shape_index := -1
		var valid := false
		var position := Vector3.ZERO
		var normal := Vector3.ZERO
		var distance := 0.0
		var up_dot := 0.0
		var reason := "no_hit"
		if hit_found:
			# Stable identity is read from the query result and kept as IDs
			# only. The collider Object itself is deliberately not retained, so
			# a result cannot keep a dying collider alive.
			collider_id = int(hit["collider_id"])
			rid = hit["rid"]
			shape_index = int(hit["shape"])
			var hit_position: Vector3 = hit["position"]
			var hit_normal: Vector3 = hit["normal"]
			if not _vector3_is_finite(hit_position) or not _vector3_is_finite(hit_normal):
				reason = "nonfinite_hit"
			else:
				var along := (hit_position - start).dot(down)
				position = hit_position
				normal = hit_normal
				distance = maxf(0.0, along)
				up_dot = hit_normal.normalized().dot(up)
				if along < -ABOVE_START_TOLERANCE_M:
					reason = "above_start"
				elif along > config.ray_length_m + DISTANCE_TOLERANCE_M:
					reason = "beyond_ray"
				elif hit_normal.length_squared() < NORMAL_MIN_LENGTH * NORMAL_MIN_LENGTH:
					reason = "degenerate_normal"
				elif up_dot < config.min_up_dot:
					reason = "steep_normal"
				elif along > config.max_support_distance_m + DISTANCE_TOLERANCE_M:
					reason = "beyond_max_support"
				else:
					valid = true
					reason = "ok"
					valid_distances.append(clampf(along, 0.0, config.max_support_distance_m))
					valid_normals.append(hit_normal.normalized())
					valid_indices.append(index)
		# Each per-probe record is built once from its final values, with the
		# documented keys in their fixed order.
		probes.append({
			"index": index,
			"label": PROBE_LABELS[index],
			"offset_local": local_offset,
			"start": start,
			"end": end,
			"direction": down,
			"hit": hit_found,
			"collider_id": collider_id,
			"rid": rid,
			"shape_index": shape_index,
			"valid": valid,
			"position": position,
			"normal": normal,
			"distance_m": distance,
			"up_dot": up_dot,
			"reason": reason,
		})

	# Internal work-cap invariant: the loop above is the entire query budget.
	assert(queries == PROBE_COUNT)

	result.status = Status.OK
	result.probes = probes
	result.queries_used = queries
	result.support_count = valid_indices.size()
	result.center_supported = not probes.is_empty() and bool(probes[0]["valid"])

	var footprint_indices: Array[int] = []
	var footprint_distances: Array[float] = []
	for index in range(1, PROBE_COUNT):
		if bool(probes[index]["valid"]):
			footprint_indices.append(index)
			footprint_distances.append(float(probes[index]["distance_m"]))
	result.footprint_support_count = footprint_indices.size()

	# A legal central hit grounds on its own. Otherwise only one uniquely
	# largest coherent cluster of legal footprint distances may ground, so a
	# lower shoulder reading cannot veto three agreeing road hits and an
	# ambiguous equal split cannot claim support.
	result.grounded = result.center_supported
	result.grounding_cluster_size = 0
	result.grounding_cluster_indices = []
	if not result.grounded:
		var cluster_indices: Array[int] = _uniquely_largest_coherent_cluster(
			footprint_distances, footprint_indices, config.footprint_support_spread_max_m
		)
		result.grounding_cluster_size = cluster_indices.size()
		result.grounding_cluster_indices = cluster_indices
		if cluster_indices.size() >= config.required_footprint_hits:
			result.grounded = true

	if valid_indices.is_empty():
		return result

	# Grounding witness: the centre hit when it grounds, otherwise the
	# uniquely largest coherent footprint cluster. With no witness the body
	# is ungrounded and the support telemetry below is diagnostic only.
	var witness_indices: Array[int] = []
	if result.center_supported:
		witness_indices.append(0)
	elif result.grounded:
		for index in result.grounding_cluster_indices:
			witness_indices.append(index)
	result.grounding_witness_indices = witness_indices

	# Selection candidates are the witness hits when one exists, otherwise
	# every legal hit for the deterministic diagnostic reading. Closest
	# distance wins; ties keep the earliest slot in fixed probe order.
	var selection_is_witness := not witness_indices.is_empty()
	var candidate_slots: Array[int] = []
	for slot in range(valid_indices.size()):
		if selection_is_witness and not witness_indices.has(valid_indices[slot]):
			continue
		candidate_slots.append(slot)

	var chosen_slot: int = candidate_slots[0]
	for slot in candidate_slots:
		if valid_distances[slot] < valid_distances[chosen_slot]:
			chosen_slot = slot
	var chosen_index: int = valid_indices[chosen_slot]
	result.has_support = true
	result.support_is_grounding_witness = selection_is_witness
	result.support_probe_index = chosen_index
	result.support_point = probes[chosen_index]["position"]
	result.support_distance_m = valid_distances[chosen_slot]
	result.support_height_m = world_transform.origin.y - result.support_point.y
	result.support_collider_id = int(probes[chosen_index]["collider_id"])
	result.support_rid = probes[chosen_index]["rid"]
	result.support_shape_index = int(probes[chosen_index]["shape_index"])

	# Bounded average of the unit normals of the same candidate hits: the
	# centre normal alone when it grounds, otherwise the grounding cluster's
	# normals, or every legal hit for the ungrounded diagnostic reading. At
	# most `PROBE_COUNT` contributions and renormalized, so the result is
	# always a unit vector or zero. An average that cancels below the same
	# up-dot floor is reported as zero.
	var normal_sum := Vector3.ZERO
	for slot in candidate_slots:
		normal_sum += valid_normals[slot]
	if normal_sum.length() > NORMAL_MIN_LENGTH:
		var averaged := normal_sum.normalized()
		if averaged.dot(up) >= config.min_up_dot:
			result.support_normal = averaged
	return result


## Shared spread test for the centre-miss cluster rule. The tolerance matches
## the other distance comparisons so a cluster exactly at the bound counts.
static func _within_spread(low: float, high: float, spread_max: float) -> bool:
	return (high - low) <= spread_max + DISTANCE_TOLERANCE_M


## Exact centre-miss coherence rule.
##
## Returns the fixed-order probe indices of the uniquely largest maximal
## cluster of `distances` whose spread is within `spread_max`, or an empty
## array when the largest cluster is tied or there are no distances.
## `probe_indices[i]` is the probe index for `distances[i]`. A cluster is
## maximal when neither neighbouring distance in ascending order can be added
## without exceeding the bound. Distances are ordered by value, breaking
## ties by position, so the outcome is deterministic for a fixed input. A
## 2+2 disjoint split therefore yields two equal-largest clusters and an
## empty result, while three agreeing hits plus one far reading yield the
## three-hit cluster.
static func _uniquely_largest_coherent_cluster(
	distances: Array[float], probe_indices: Array[int], spread_max: float
) -> Array[int]:
	var count := distances.size()
	if count == 0:
		return []
	var order: Array[int] = []
	for index in range(count):
		order.append(index)
	# Insertion sort with an explicit distance/index ordering. The input has at
	# most four entries and the tie-break keeps repeated calls identical.
	for index in range(1, count):
		var key := order[index]
		var key_distance := distances[key]
		var cursor := index - 1
		while cursor >= 0 and (
			distances[order[cursor]] > key_distance
			or (
				distances[order[cursor]] == key_distance
				and order[cursor] > key
			)
		):
			order[cursor + 1] = order[cursor]
			cursor -= 1
		order[cursor + 1] = key

	var best_size := 0
	var best_start := -1
	var best_end := -1
	var tie_count := 0
	for start in range(count):
		for end in range(start, count):
			if not _within_spread(
				distances[order[start]], distances[order[end]], spread_max
			):
				break
			var left_extendable := (
				start > 0
				and _within_spread(
					distances[order[start - 1]], distances[order[end]], spread_max
				)
			)
			var right_extendable := (
				end < count - 1
				and _within_spread(
					distances[order[start]], distances[order[end + 1]], spread_max
				)
			)
			if left_extendable or right_extendable:
				continue
			var size := end - start + 1
			if size > best_size:
				best_size = size
				best_start = start
				best_end = end
				tie_count = 1
			elif size == best_size:
				tie_count += 1
	if tie_count != 1 or best_start < 0:
		return []
	var cluster: Array[int] = []
	for position in range(best_start, best_end + 1):
		cluster.append(probe_indices[order[position]])
	cluster.sort()
	return cluster


static func _reject(result: Result, reason: String) -> Result:
	result.status = Status.REJECTED_INVALID_INPUT
	result.rejection_reason = reason
	result.probes = []
	result.queries_used = 0
	return result


static func _transform_is_usable(value: Transform3D) -> bool:
	if not _vector3_is_finite(value.origin):
		return false
	var basis := value.basis
	for column in [basis.x, basis.y, basis.z]:
		if not _vector3_is_finite(column):
			return false
		if absf(column.length() - 1.0) > TRANSFORM_BASIS_TOLERANCE:
			return false
	if absf(basis.x.dot(basis.y)) > TRANSFORM_BASIS_TOLERANCE:
		return false
	if absf(basis.y.dot(basis.z)) > TRANSFORM_BASIS_TOLERANCE:
		return false
	if absf(basis.x.dot(basis.z)) > TRANSFORM_BASIS_TOLERANCE:
		return false
	if absf(basis.determinant() - 1.0) > TRANSFORM_BASIS_TOLERANCE:
		return false
	return true


static func _finite(value: float) -> bool:
	return is_finite(value)


static func _finite_positive_vector3(value: Vector3) -> bool:
	return (
		_vector3_is_finite(value)
		and value.x > 0.0
		and value.y > 0.0
		and value.z > 0.0
	)


static func _vector3_is_finite(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
