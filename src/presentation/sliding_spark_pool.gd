class_name SlidingSparkPool
extends Node3D
## Bounded presentational sliding-spark pool for `CosmeticDamageController`.
##
## Purely visual. This pool owns at most `MAX_SPARKS_GLOBAL` short-lived spark
## `MeshInstance3D` nodes shared across all cameras and considers at most
## `MAX_SLIDING_SOURCES` sliding debris sources per advance. It is not a
## per-camera effect: sparks are created once and rendered by every view; no
## per-camera copies are made. It creates no collision bodies or shapes, never
## reads or writes authoritative simulation state, adds no impulse, and uses no
## race RNG. Spark placement variation is a deterministic integer hash of the
## source serial and spark serial, so identical inputs always produce identical
## output. Invalid, nonfinite, stale, ineligible or excess inputs are dropped
## (fail safe for visual spawning); spawning at capacity skips new sparks rather
## than evicting. Terrain-mode sources may supply an optional finite, nonzero
## `support_normal`; their `slide_direction` must be a finite nonzero tangent to
## that plane. The pool projects neither invalid vectors nor gameplay physics.
## Flat sources keep the historical world-X/Z interpretation.
##
## Source controls (deterministic; used by callers and tests):
##   * `feed_sources(sources, delta_seconds, reduced_sparks)`
##   * `advance(delta_seconds)`
##   * `clear()`
##   * `set_effects_enabled(enabled)`
##   * `set_reduced_sparks(reduced)`
##   * `set_paused(paused)`
##   * `spark_count()`, `sliding_source_count()`, `sliding_source_serials()`
##   * `snapshot()`
##
## Sliding source inputs are plain dictionaries; extra keys are ignored. A
## source is accepted only when `source_serial` is a nonnegative int,
## `origin` is a finite `Vector3`, `slide_direction` is finite and nonzero,
## and `slide_speed_m_s` is finite and at least `SLIDE_MIN_SPEED_M_S`. Without
## `support_normal`, direction uses the historical horizontal X/Z projection.
## With it, the normal must be a finite nonzero `Vector3` and the direction
## must already be tangent to that plane. Sources are deduplicated by
## `source_serial`, sorted ascending, and truncated to `MAX_SLIDING_SOURCES`.
## Invalid entries are skipped, never counted, never spawn. Eligibility for a
## real sliding debris piece (grounded on flat ground, horizontal speed,
## conservative fresh visibility, effects enabled, not paused) is decided by
## the caller; this pool re-checks only what it can verify itself.
##
## Pause: `set_paused(true)` makes `feed_sources`, `advance` and emission no-op
## without clearing existing sparks; resume continues from the frozen state.
## Disposal: `clear()` removes and frees every spark node; `_exit_tree` clears.
##
## Not milestone acceptance, visual approval, road/terrain handling or release
## readiness.

const MAX_SPARKS_GLOBAL := 128
const MAX_SLIDING_SOURCES := 4
const SPARK_LIFETIME_SECONDS := 0.35
const SPARKS_PER_SECOND := 48.0
const REDUCED_SPARKS_RATE_SCALE := 0.5
const SLIDE_MIN_SPEED_M_S := 0.5
const SPARK_GRAVITY_M_S2 := 9.81
const SPARK_SIZE_M := 0.025
const SPARK_ORIGIN_HEIGHT_M := 0.02
const SPARK_BACK_OFFSET_M := 0.1
const SPARK_UP_SPEED_M_S := 2.4
const SPARK_BACK_SPEED_M_S := 0.8
const SPARK_LATERAL_SPEED_M_S := 1.1
const MAX_SPARKS_PER_SOURCE_PER_ADVANCE := 8
const TAU_F := 6.283185307179586

class SparkSource:
	var source_serial := 0
	var origin := Vector3.ZERO
	var slide_direction := Vector3.RIGHT
	var slide_speed_m_s := 0.0
	var support_normal := Vector3.UP

class SparkRecord:
	var serial := 0
	var source_serial := 0
	var node: MeshInstance3D
	var velocity := Vector3.ZERO
	var age_seconds := 0.0
	var lifetime_seconds := SPARK_LIFETIME_SECONDS
	var material: StandardMaterial3D

var _sparks: Array[SparkRecord] = []
var _spark_serial := 0
var _accumulators := {}
var _sliding_source_serials: Array[int] = []
var _effects_enabled := true
var _reduced_sparks := false
var _paused := false
var _spark_mesh: BoxMesh


func _ready() -> void:
	_ensure_mesh()


func _exit_tree() -> void:
	clear()


func _ensure_mesh() -> void:
	if _spark_mesh != null:
		return
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(SPARK_SIZE_M, SPARK_SIZE_M, SPARK_SIZE_M)


func set_effects_enabled(enabled: bool) -> void:
	_effects_enabled = enabled
	if not enabled:
		clear()


func effects_enabled() -> bool:
	return _effects_enabled


func set_reduced_sparks(reduced: bool) -> void:
	_reduced_sparks = reduced


func reduced_sparks() -> bool:
	return _reduced_sparks


func set_paused(paused: bool) -> void:
	_paused = paused


func is_paused() -> bool:
	return _paused


func spark_count() -> int:
	return _sparks.size()


func sliding_source_count() -> int:
	return _sliding_source_serials.size()


func sliding_source_serials() -> Array[int]:
	return _sliding_source_serials.duplicate()


func clear() -> void:
	for record in _sparks:
		_free_spark_node(record)
	_sparks.clear()
	_accumulators.clear()
	_sliding_source_serials.clear()


func forget_source(source_serial: int) -> void:
	_accumulators.erase(source_serial)
	var remaining: Array[int] = []
	for serial in _sliding_source_serials:
		if serial != source_serial:
			remaining.append(serial)
	_sliding_source_serials = remaining


func snapshot() -> Dictionary:
	var sparks := []
	for record in _sparks:
		var position := Vector3.ZERO
		if is_instance_valid(record.node):
			position = record.node.global_position
		sparks.append({
			"serial": record.serial,
			"source_serial": record.source_serial,
			"age_seconds": record.age_seconds,
			"lifetime_seconds": record.lifetime_seconds,
			"alpha": _spark_alpha(record),
			"global_position": [position.x, position.y, position.z],
			"velocity_m_s": [record.velocity.x, record.velocity.y, record.velocity.z],
		})
	return {
		"max_sparks_global": MAX_SPARKS_GLOBAL,
		"max_sliding_sources": MAX_SLIDING_SOURCES,
		"spark_count": _sparks.size(),
		"spark_serial_total": _spark_serial,
		"spark_lifetime_seconds": SPARK_LIFETIME_SECONDS,
		"sparks_per_second_per_source": SPARKS_PER_SECOND,
		"reduced_sparks": _reduced_sparks,
		"reduced_sparks_rate_scale": REDUCED_SPARKS_RATE_SCALE,
		"effects_enabled": _effects_enabled,
		"paused": _paused,
		"slide_min_speed_m_s": SLIDE_MIN_SPEED_M_S,
		"sliding_source_count": _sliding_source_serials.size(),
		"sliding_source_serials": _sliding_source_serials.duplicate(),
		"sparks": sparks,
		"physics_enabled": false,
		"per_camera_copies": false,
		"race_rng_used": false,
		"simulation_mutation": false,
	}


func feed_sources(sources: Array, delta_seconds: float, reduced_sparks: bool) -> int:
	if _paused or not _effects_enabled:
		return 0
	if not is_finite(delta_seconds) or delta_seconds <= 0.0:
		return 0
	var ordered := _validated_sources(sources)
	var active_serials: Array[int] = []
	var emitted := 0
	var rate_scale := REDUCED_SPARKS_RATE_SCALE if reduced_sparks or _reduced_sparks else 1.0
	var rate := SPARKS_PER_SECOND * rate_scale
	for source in ordered:
		active_serials.append(source.source_serial)
		var accumulator := float(_accumulators.get(source.source_serial, 0.0))
		if not is_finite(accumulator) or accumulator < 0.0:
			accumulator = 0.0
		accumulator += rate * delta_seconds
		var per_source_emitted := 0
		while accumulator >= 1.0 and per_source_emitted < MAX_SPARKS_PER_SOURCE_PER_ADVANCE:
			if _spawn_spark(source):
				emitted += 1
			per_source_emitted += 1
			accumulator -= 1.0
		# Do not bank arbitrarily large accumulated bursts across a gap.
		if accumulator >= 1.0:
			accumulator = accumulator - floorf(accumulator)
		_accumulators[source.source_serial] = accumulator
	# Drop accumulators for sources that are no longer sliding/eligible.
	var retained_keys := _accumulators.keys()
	for key in retained_keys:
		if not active_serials.has(int(key)):
			_accumulators.erase(key)
	_sliding_source_serials = active_serials
	return emitted


func advance(delta_seconds: float) -> void:
	if _paused:
		return
	if not is_finite(delta_seconds) or delta_seconds <= 0.0:
		return
	for index in range(_sparks.size() - 1, -1, -1):
		var record := _sparks[index]
		record.age_seconds += delta_seconds
		if record.age_seconds >= record.lifetime_seconds:
			_remove_spark(index)
			continue
		if not is_instance_valid(record.node):
			_remove_spark(index)
			continue
		record.velocity.y -= SPARK_GRAVITY_M_S2 * delta_seconds
		var position := record.node.global_position
		position += record.velocity * delta_seconds
		if not position.is_finite() or not record.velocity.is_finite():
			_remove_spark(index)
			continue
		record.node.global_position = position
		_apply_alpha(record)


func _validated_sources(sources: Array) -> Array[SparkSource]:
	var ordered: Array[SparkSource] = []
	var seen := {}
	if sources.is_empty():
		return ordered
	for entry in sources:
		var source := _coerce_source(entry)
		if source == null:
			continue
		if seen.has(source.source_serial):
			continue
		seen[source.source_serial] = true
		ordered.append(source)
	ordered.sort_custom(func(left: SparkSource, right: SparkSource) -> bool:
		return left.source_serial < right.source_serial
	)
	if ordered.size() > MAX_SLIDING_SOURCES:
		ordered = ordered.slice(0, MAX_SLIDING_SOURCES)
	return ordered


func _coerce_source(entry: Variant) -> SparkSource:
	if not entry is Dictionary:
		return null
	var record := entry as Dictionary
	var serial_value: Variant = record.get("source_serial", -1)
	if not serial_value is int or int(serial_value) < 0:
		return null
	var origin_value: Variant = record.get("origin", Vector3.ZERO)
	if not origin_value is Vector3 or not origin_value.is_finite():
		return null
	var direction_value: Variant = record.get("slide_direction", Vector3.ZERO)
	if not direction_value is Vector3 or not direction_value.is_finite():
		return null
	var direction: Vector3 = direction_value
	var support_normal := Vector3.UP
	if record.has("support_normal"):
		var normal_value: Variant = record["support_normal"]
		if not normal_value is Vector3 or not normal_value.is_finite():
			return null
		support_normal = normal_value.normalized()
		if support_normal.length_squared() < 0.5:
			return null
		if absf(direction.dot(support_normal)) > 0.00001:
			return null
		direction = direction - support_normal * direction.dot(support_normal)
	else:
		direction = Vector3(direction.x, 0.0, direction.z)
	if direction.length() < 0.000001:
		return null
	direction = direction.normalized()
	if not direction.is_finite():
		return null
	var speed_value: Variant = record.get("slide_speed_m_s", 0.0)
	if not speed_value is float and not speed_value is int:
		return null
	var speed := float(speed_value)
	if not is_finite(speed) or speed < SLIDE_MIN_SPEED_M_S:
		return null
	var source := SparkSource.new()
	source.source_serial = int(serial_value)
	source.origin = origin_value
	source.slide_direction = direction
	source.slide_speed_m_s = speed
	source.support_normal = support_normal
	return source


func _spawn_spark(source: SparkSource) -> bool:
	if _paused or not _effects_enabled:
		return false
	if _sparks.size() >= MAX_SPARKS_GLOBAL:
		return false
	_ensure_mesh()
	_spark_serial += 1
	var node := MeshInstance3D.new()
	node.name = "Spark_%d_%d" % [source.source_serial, _spark_serial]
	node.mesh = _spark_mesh
	node.set_meta(&"physics_enabled", false)
	node.set_meta(&"visual_only", true)
	node.set_meta(&"source_serial", source.source_serial)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.emission_enabled = true
	material.emission = Color(1.0, 0.78, 0.32)
	material.emission_energy_multiplier = 1.6
	material.albedo_color = Color(1.0, 0.86, 0.45, 1.0)
	node.material_override = material
	add_child(node)
	var slide := source.slide_direction
	var origin := source.origin + Vector3(0.0, SPARK_ORIGIN_HEIGHT_M, 0.0) - slide * SPARK_BACK_OFFSET_M
	# Deterministic per-spark variation; no race RNG, no time seed.
	var tangent := slide.cross(source.support_normal)
	var phase := _deterministic_phase(source.source_serial, _spark_serial)
	var lateral := sin(phase) * SPARK_LATERAL_SPEED_M_S
	var back_speed := SPARK_BACK_SPEED_M_S * (0.55 + 0.45 * (1.0 + cos(phase)) * 0.5)
	var up_speed := SPARK_UP_SPEED_M_S * (0.6 + 0.4 * (1.0 + sin(phase * 1.7)) * 0.5)
	var velocity := -slide * back_speed + tangent * lateral + Vector3(0.0, up_speed, 0.0)
	if not velocity.is_finite():
		node.queue_free()
		return false
	node.global_position = origin
	if not node.global_position.is_finite():
		node.queue_free()
		return false
	var record := SparkRecord.new()
	record.serial = _spark_serial
	record.source_serial = source.source_serial
	record.node = node
	record.velocity = velocity
	record.age_seconds = 0.0
	record.lifetime_seconds = SPARK_LIFETIME_SECONDS
	record.material = material
	_sparks.append(record)
	_apply_alpha(record)
	return true


func _deterministic_phase(source_serial: int, spark_serial: int) -> float:
	# Deterministic placement variation from stable identity; no race RNG, no
	# time seed, no global RNG state. Godot `String.hash()` is deterministic.
	var key := "sliding-spark:%d:%d" % [source_serial, spark_serial]
	var hashed := key.hash() & 0xFFFF
	return TAU_F * (float(hashed) / 65536.0)


func _spark_alpha(record: SparkRecord) -> float:
	return clampf(1.0 - record.age_seconds / maxf(record.lifetime_seconds, 0.000001), 0.0, 1.0)


func _apply_alpha(record: SparkRecord) -> void:
	if record.material == null:
		return
	var color := record.material.albedo_color
	color.a = _spark_alpha(record)
	record.material.albedo_color = color


func _remove_spark(index: int) -> void:
	var record := _sparks[index]
	_free_spark_node(record)
	_sparks.remove_at(index)


func _free_spark_node(record: SparkRecord) -> void:
	if record == null:
		return
	var node := record.node
	record.node = null
	if is_instance_valid(node):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()
