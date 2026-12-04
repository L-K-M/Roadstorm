class_name SlidingSparksLabChecks
extends RefCounted
## Focused deterministic tests for the presentational sliding-spark slice.
##
## Exercises caps, eligibility, visibility, settings, cleanup and pause through
## source controls on a real `CosmeticDamageController` plus a standalone
## `SlidingSparkPool`. No rendering, no physics bodies, no race RNG, no
## simulation mutation. All drives use explicit source inputs and fixed deltas.
## Not milestone acceptance, visual approval or release readiness.

const Pool := preload("res://src/presentation/sliding_spark_pool.gd")
const Controller := preload("res://src/presentation/cosmetic_damage_controller.gd")
const Support := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd")
const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const COMET := "car.balanced_starter"
const FRONT := Reducer.PartSlot.FRONT_BUMPER
const MAX_SPARKS_GLOBAL := Pool.MAX_SPARKS_GLOBAL
const MAX_SLIDING_SOURCES := Pool.MAX_SLIDING_SOURCES
const SLIDE_MIN_SPEED_M_S := Pool.SLIDE_MIN_SPEED_M_S

class Case:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}

var _root: Node3D
var _world_serial := 0
var _case_results: Array[Dictionary] = []


func run_all(root: Node3D) -> Dictionary:
	_root = root
	for call in [
		Callable(self, "_case_caps_global_sparks_128"),
		Callable(self, "_case_max_four_sliding_sources_across_cameras"),
		Callable(self, "_case_eligibility_grounded_sliding_only"),
		Callable(self, "_case_eligibility_invalid_sources_fail_safe"),
		Callable(self, "_case_visibility_conservative_invalid_stale"),
		Callable(self, "_case_visibility_no_duplicate_per_camera"),
		Callable(self, "_case_settings_reduced_sparks"),
		Callable(self, "_case_settings_effects_disabled"),
		Callable(self, "_case_pause_freezes_and_resumes"),
		Callable(self, "_case_cleanup_reset_lifecycle_and_disposal"),
		Callable(self, "_case_repeated_teardown_reconfigure_single_pool"),
		Callable(self, "_case_disabled_before_teardown_reconfigure_settings"),
		Callable(self, "_case_deterministic_no_physics_no_rng"),
		Callable(self, "_case_controller_integration_sparks_on_sliding_debris"),
		Callable(self, "_case_banked_support_plane_emission"),
		Callable(self, "_case_banked_invalid_vectors_fail_safe"),
		Callable(self, "_case_flat_support_normal_parity"),
	]:
		_case_results.append(call.call())
	var checks := 0
	var failures := 0
	var passed := 0
	for result in _case_results:
		checks += int(result["checks"])
		failures += int(result["checks_failed"])
		if bool(result["pass"]):
			passed += 1
		print("SLIDING_SPARK_CASE ", JSON.stringify({
			"case": result["case"],
			"checks": result["checks"],
			"checks_failed": result["checks_failed"],
			"pass": result["pass"],
		}))
	return {
		"schema": "roadstorm.sliding_sparks_lab.summary.v1",
		"pass": failures == 0,
		"cases": _case_results.size(),
		"cases_passed": passed,
		"checks": checks,
		"checks_failed": failures,
		"case_results": _case_results.duplicate(true),
		"limitations": [
			"Presentational only; no collision bodies, simulation mutation, race RNG, audio or scrape sound.",
			"Sliding uses the controller's visual-only flat-ground approximation; no road/terrain handling is claimed.",
			"Optional support normals preserve plane-tangent sliding in terrain mode; they do not change physics or collision queries.",
			"Deterministic tests assert structure/caps/ordering, not perceptual visual approval or performance.",
			"Conservative visibility: invalid/stale/omitted samples never spawn sparks; debris itself stays conservatively visible.",
		],
	}


# ---------------------------------------------------------------- caps

func _case_caps_global_sparks_128() -> Dictionary:
	var case := Case.new()
	case.name = "caps_global_sparks_128"
	var pool := _pool()
	var source := _source(1, 8.0)
	var guard := 0
	# Feed a single eligible source without advancing so sparks never expire;
	# emission must saturate at the global cap and never exceed it.
	while pool.spark_count() < MAX_SPARKS_GLOBAL and guard < 100000:
		pool.feed_sources([source], 0.5, false)
		guard += 1
		if pool.spark_count() > MAX_SPARKS_GLOBAL:
			break
	case.equal(MAX_SPARKS_GLOBAL, 128, "global spark cap constant is 128")
	case.equal(pool.spark_count(), MAX_SPARKS_GLOBAL, "pool saturates at exactly 128 global sparks")
	var before := pool.spark_count()
	pool.feed_sources([source], 0.5, false)
	pool.feed_sources([source, _source(2, 8.0), _source(3, 8.0), _source(4, 8.0)], 0.5, false)
	case.equal(pool.spark_count(), before, "spawning at capacity skips new sparks, never exceeds 128")
	case.check(pool.spark_count() <= MAX_SPARKS_GLOBAL, "never more than 128 global sparks")
	# Advancing with a huge delta cannot push count above cap; expiry only shrinks.
	pool.advance(0.0001)
	case.check(pool.spark_count() <= MAX_SPARKS_GLOBAL, "advance keeps count within cap")
	pool.advance(100.0)
	case.equal(pool.spark_count(), 0, "all sparks expire after their short lifetime")
	case.measurements["saturation_feeds"] = guard
	pool.free()
	return case.result()


func _case_max_four_sliding_sources_across_cameras() -> Dictionary:
	var case := Case.new()
	case.name = "max_four_sliding_sources_across_cameras"
	var pool := _pool()
	var sources := []
	# Six eligible sources; only four lowest serials are considered.
	for serial in range(6):
		sources.append(_source(serial + 1, 4.0, Vector3(float(serial) * 2.0, 0.0, 0.0)))
	var emitted := pool.feed_sources(sources, 1.0, false)
	case.equal(MAX_SLIDING_SOURCES, 4, "max sliding sources constant is 4")
	case.equal(pool.sliding_source_count(), MAX_SLIDING_SOURCES, "at most four sliding sources considered")
	var serials := pool.sliding_source_serials()
	case.equal(serials, [1, 2, 3, 4], "four lowest serials selected deterministically")
	# Source order in input does not matter; duplicate serial deduped.
	var shuffled := [_source(5, 4.0), _source(2, 4.0), _source(1, 4.0), _source(4, 4.0), _source(3, 4.0), _source(3, 4.0), _source(6, 4.0)]
	pool.clear()
	pool.feed_sources(shuffled, 1.0, false)
	case.equal(pool.sliding_source_serials(), [1, 2, 3, 4], "input order and duplicates do not affect four-source selection")
	# Sources are global, not per camera: there is one shared pool; camera
	# count is never an input to source selection.
	case.check(pool.spark_count() <= MAX_SPARKS_GLOBAL, "still capped at 128 globally")
	case.measurements["emitted_first_feed"] = emitted
	pool.free()
	return case.result()


# ---------------------------------------------------------------- eligibility

func _case_eligibility_grounded_sliding_only() -> Dictionary:
	var case := Case.new()
	case.name = "eligibility_grounded_sliding_only"
	var pool := _pool()
	# Not sliding: speed below threshold => no source, no sparks.
	var emitted := pool.feed_sources([_source(1, SLIDE_MIN_SPEED_M_S - 0.01)], 1.0, false)
	case.equal(emitted, 0, "speed below slide minimum emits nothing")
	case.equal(pool.sliding_source_count(), 0, "below-minimum source not counted")
	# Exactly at threshold qualifies.
	pool.clear()
	emitted = pool.feed_sources([_source(1, SLIDE_MIN_SPEED_M_S)], 1.0, false)
	case.check(pool.sliding_source_count() == 1, "speed at slide minimum qualifies")
	# Vertical-only motion is not horizontal sliding.
	pool.clear()
	emitted = pool.feed_sources([_source(1, 5.0, Vector3.ZERO, Vector3(0.0, 1.0, 0.0))], 1.0, false)
	case.equal(emitted, 0, "vertical-only direction is not sliding")
	case.equal(pool.sliding_source_count(), 0, "vertical-only source not counted")
	pool.free()
	return case.result()


func _case_eligibility_invalid_sources_fail_safe() -> Dictionary:
	var case := Case.new()
	case.name = "eligibility_invalid_sources_fail_safe"
	var pool := _pool()
	var inf := INF
	var nan := NAN
	var invalid := [
		"not-a-dictionary",
		{},  # missing keys
		{"source_serial": -1, "origin": Vector3.ZERO, "slide_direction": Vector3.RIGHT, "slide_speed_m_s": 4.0},
		{"source_serial": 1.5, "origin": Vector3.ZERO, "slide_direction": Vector3.RIGHT, "slide_speed_m_s": 4.0},
		{"source_serial": 1, "origin": Vector3(inf, 0.0, 0.0), "slide_direction": Vector3.RIGHT, "slide_speed_m_s": 4.0},
		{"source_serial": 1, "origin": Vector3(nan, 0.0, 0.0), "slide_direction": Vector3.RIGHT, "slide_speed_m_s": 4.0},
		{"source_serial": 1, "origin": Vector3.ZERO, "slide_direction": Vector3.ZERO, "slide_speed_m_s": 4.0},
		{"source_serial": 1, "origin": Vector3.ZERO, "slide_direction": Vector3(inf, 0.0, 0.0), "slide_speed_m_s": 4.0},
		{"source_serial": 1, "origin": Vector3.ZERO, "slide_direction": Vector3.RIGHT, "slide_speed_m_s": inf},
		{"source_serial": 1, "origin": Vector3.ZERO, "slide_direction": Vector3.RIGHT, "slide_speed_m_s": nan},
		{"source_serial": 1, "origin": Vector3.ZERO, "slide_direction": Vector3.RIGHT, "slide_speed_m_s": -4.0},
		{"source_serial": 1, "origin": Vector3.ZERO, "slide_direction": Vector3.RIGHT, "slide_speed_m_s": SLIDE_MIN_SPEED_M_S - 0.001},
		{"source_serial": 1, "origin": Vector3.ZERO, "slide_direction": Vector3.RIGHT},  # missing speed
	]
	# Nonfinite / invalid delta is a no-op.
	var emitted := pool.feed_sources(invalid, 1.0, false)
	case.equal(emitted, 0, "all invalid sources skipped; nothing spawns")
	case.equal(pool.spark_count(), 0, "no sparks from invalid sources")
	case.equal(pool.sliding_source_count(), 0, "invalid sources not counted as sliding")
	case.equal(pool.feed_sources([_source(1, 4.0)], inf, false), 0, "nonfinite delta no-op")
	case.equal(pool.feed_sources([_source(1, 4.0)], -1.0, false), 0, "negative delta no-op")
	case.equal(pool.feed_sources([_source(1, 4.0)], nan, false), 0, "NaN delta no-op")
	case.equal(pool.feed_sources([_source(1, 4.0)], 0.0, false), 0, "zero delta no-op")
	# A valid source alongside invalid ones still works; invalid are ignored.
	emitted = pool.feed_sources(invalid + [_source(9, 4.0)], 1.0, false)
	case.check(pool.sliding_source_serials() == [9], "valid source works alongside invalid ones")
	pool.free()
	return case.result()


# ---------------------------------------------------------------- visibility

func _case_visibility_conservative_invalid_stale() -> Dictionary:
	var case := Case.new()
	case.name = "visibility_conservative_invalid_stale"
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	var dt := 1.0 / 60.0
	# Settle on flat ground with fresh visibility.
	for i in range(30):
		_advance(controller, dt, 1, true)
	# Now in a sliding window; produce sparks with fresh valid visible input.
	var fresh_sparks := _run_sliding(controller, dt, 20, 1, true)
	case.check(fresh_sparks > 0, "fresh valid visible sliding source sparks")
	# Stale visibility: omit update; existing stale handling must not spawn.
	# Spawn suppression is proven by a frozen monotonic spawn serial across the
	# stale advance; already-emitted sparks may age out (spark_count may drop)
	# without changing spark_serial_total, and no new spark can spawn.
	var serials := _serials(controller)
	var emitted_before_stale := _spark_serial_total(controller)
	controller.advance_visuals(dt)  # no update => stale
	case.equal(_spark_serial_total(controller), emitted_before_stale, "no new sparks spawned across stale advance; spawn serial frozen, existing sparks may age out")
	var stale_info: String = str(controller.snapshot()["visibility_error"])
	case.equal(stale_info, "stale_visibility_frame", "stale visibility error recorded")
	case.equal(controller.snapshot()["visibility_frame_current"], false, "stale clears freshness")
	# Invalid batch: complete snapshot but wrong shape => rejected atomically, no sparks added from invalid.
	var invalid_batch := {}
	for s in _serials(controller):
		invalid_batch[s] = [true]  # wrong length for camera_count=2
	var ok := controller.update_debris_visibility(2, invalid_batch)
	case.equal(ok, false, "invalid visibility batch rejected")
	# After invalid, conservative rendering but no spark eligibility until a fresh valid sample.
	# No new spark may spawn: monotonic spawn serial is unchanged across the
	# invalid advance; existing sparks may age out (spark_count may drop).
	var emitted_before_invalid := _spark_serial_total(controller)
	controller.advance_visuals(dt)
	case.equal(_spark_serial_total(controller), emitted_before_invalid, "no new sparks spawned across invalid advance; spawn serial frozen, existing sparks may age out")
	# Conservative rendering preserved: invalid/stale pieces remain visible (not faded off).
	var debris = controller.snapshot()["debris"]
	if debris.size() > 0:
		case.check(bool(debris[0]["visible_in_any_view"]), "invalid/stale keeps debris conservatively visible")
	world.free()
	return case.result()


func _case_visibility_no_duplicate_per_camera() -> Dictionary:
	var case := Case.new()
	case.name = "visibility_no_duplicate_per_camera"
	# One sliding source, identical advance; compare camera_count 1 vs 4.
	# Sparks must be created once, never per camera.
	var counts := []
	for camera_count in [1, 4]:
		var world := _world()
		var controller := _controller(world)
		_configure_comet(controller, world, "car-a", Vector3.ZERO)
		_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
		var dt := 1.0 / 60.0
		for i in range(30):
			_advance(controller, dt, camera_count, true)
		var before := controller.spark_count()
		_advance(controller, dt, camera_count, true)
		# Count total sparks created this step, independent of camera count.
		var created := controller.spark_count()
		counts.append([before, created, controller.sliding_spark_source_count()])
		world.free()
	case.equal(counts[0][2], counts[1][2], "sliding source count independent of camera count")
	# No per-camera copies: single shared pool; total sparks bounded globally.
	case.check(counts[0][1] <= MAX_SPARKS_GLOBAL and counts[1][1] <= MAX_SPARKS_GLOBAL, "global cap across all cameras")
	case.measurements["camera_counts"] = counts
	return case.result()


# ---------------------------------------------------------------- settings

func _case_settings_reduced_sparks() -> Dictionary:
	var case := Case.new()
	case.name = "settings_reduced_sparks"
	var normal := _count_sparks_over_run(false)
	var reduced := _count_sparks_over_run(true)
	case.check(normal > 0, "normal mode emits sparks")
	case.check(reduced > 0, "reduced mode still emits sparks")
	case.check(reduced < normal, "reduced sparks emits fewer sparks (%d < %d)" % [reduced, normal])
	case.check(reduced <= MAX_SPARKS_GLOBAL, "reduced still within global cap")
	case.measurements["normal_total"] = normal
	case.measurements["reduced_total"] = reduced
	# Controller forwards setting; never changes part/debris behavior.
	var world := _world()
	var controller := _controller(world)
	case.check(controller.reduced_sparks() == false, "reduced sparks defaults off")
	controller.set_reduced_sparks(true)
	case.check(controller.reduced_sparks(), "set_reduced_sparks(true) reflected")
	controller.set_reduced_sparks(false)
	case.check(controller.reduced_sparks() == false, "set_reduced_sparks(false) reflected")
	world.free()
	return case.result()


func _case_settings_effects_disabled() -> Dictionary:
	var case := Case.new()
	case.name = "settings_effects_disabled"
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	var dt := 1.0 / 60.0
	for i in range(30):
		_advance(controller, dt, 1, true)
	var sliding_before := controller.sliding_spark_source_count()
	var sparks_before := controller.spark_count()
	var debris_before := controller.debris_count()
	# Disable effects: no new sparks, sparks cleared, sliding sources hidden,
	# but part/debris state identical (car/race unaffected in every setting).
	controller.set_effects_enabled(false)
	case.check(controller.effects_enabled() == false, "effects disabled reflected")
	case.equal(controller.spark_count(), 0, "disabling effects clears sparks")
	case.equal(controller.sliding_spark_source_count(), 0, "no sliding sources while disabled")
	case.equal(controller.debris_count(), debris_before, "debris unaffected by effects toggle")
	_advance(controller, dt, 1, true)
	case.equal(controller.spark_count(), 0, "no sparks spawn while effects disabled")
	case.equal(controller.sliding_spark_source_count(), 0, "no sliding sources while disabled")
	# Meaningful invariant for effects-disabled semantics: disabling effects
	# suppresses sparks (+ existing reducer cue emission) only; it does not
	# change cosmetic part truth and this disabled advance neither spawns nor
	# removes debris. debris_count is invariant; existing sparks already cleared.
	case.equal(controller.debris_count(), debris_before, "effects-disabled advance does not spawn or remove debris; only sliding sparks are suppressed")
	case.check(_condition(controller, "car-a", FRONT) == "detached", "part condition unaffected by effects toggle")
	# Re-enable.
	controller.set_effects_enabled(true)
	case.check(controller.effects_enabled(), "effects re-enabled")
	case.measurements["sliding_before"] = sliding_before
	case.measurements["sparks_before"] = sparks_before
	world.free()
	return case.result()


# ---------------------------------------------------------------- pause

func _case_pause_freezes_and_resumes() -> Dictionary:
	var case := Case.new()
	case.name = "pause_freezes_and_resumes"
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	var dt := 1.0 / 60.0
	for i in range(30):
		_advance(controller, dt, 1, true)
	# Ensure we have a sliding source + some sparks.
	_advance(controller, dt, 1, true)
	var sparks_at_pause := controller.spark_count()
	var debris_age := _debris_age(controller, 1)
	var debris_pos := _debris_pos(controller, 1)
	var spark_positions := _spark_positions(controller)
	var sliding_at_pause := controller.sliding_spark_source_count()
	case.check(sparks_at_pause > 0, "sparks present before pause")
	# Pause.
	controller.set_paused(true)
	case.check(controller.is_paused(), "paused reflected")
	# Mark visibility + advance many times; nothing should change.
	for i in range(10):
		_mark_visible(controller, 1, true)
		controller.advance_visuals(dt)
	case.equal(controller.spark_count(), sparks_at_pause, "paused: spark count frozen")
	case.equal(_spark_positions(controller), spark_positions, "paused: spark positions frozen")
	case.equal(_debris_age(controller, 1), debris_age, "paused: debris age frozen")
	case.equal(_debris_pos(controller, 1), debris_pos, "paused: debris position frozen")
	case.equal(controller.sliding_spark_source_count(), sliding_at_pause, "paused: sliding source frozen")
	# No new sparks while paused.
	case.equal(controller.spark_count(), sparks_at_pause, "no sparks spawn while paused")
	# Resume.
	controller.set_paused(false)
	case.check(controller.is_paused() == false, "resume reflected")
	_advance(controller, dt, 1, true)
	var changed := _debris_age(controller, 1) != debris_age or controller.spark_count() != sparks_at_pause
	case.check(changed, "resume advances again")
	world.free()
	return case.result()


# ---------------------------------------------------------------- cleanup / reset

func _case_cleanup_reset_lifecycle_and_disposal() -> Dictionary:
	var case := Case.new()
	case.name = "cleanup_reset_lifecycle_and_disposal"
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	var dt := 1.0 / 60.0
	for i in range(30):
		_advance(controller, dt, 1, true)
	_advance(controller, dt, 1, true)
	var had_sparks := controller.spark_count() > 0
	var debris_count_before := controller.debris_count()
	case.check(had_sparks, "sparks active before reset")
	# Reset car: parts restored; earlier debris preserved (existing lifecycle);
	# in-flight sparks tied to still-sliding debris are not force-cleared.
	case.check(controller.reset_car("car-a"), "reset_car succeeds")
	case.equal(_condition(controller, "car-a", FRONT), "intact", "reset restores part visuals")
	case.equal(controller.debris_count(), debris_count_before, "reset preserves earlier debris")
	# reset_all preserves debris too.
	controller.reset_all()
	case.equal(controller.debris_count(), debris_count_before, "reset_all preserves earlier debris")
	# clear_sparks explicit.
	controller.clear_sparks()
	case.equal(controller.spark_count(), 0, "clear_sparks removes all sparks")
	case.equal(controller.sliding_spark_source_count(), 0, "clear_sparks clears sliding sources")
	# Re-emit then clear_debris: hard reset clears sparks + debris.
	for i in range(10):
		_advance(controller, dt, 1, true)
	controller.clear_debris()
	case.equal(controller.spark_count(), 0, "clear_debris clears sparks")
	case.equal(controller.sliding_spark_source_count(), 0, "clear_debris clears sliding sources")
	case.equal(controller.debris_count(), 0, "clear_debris clears debris")
	# No physics nodes anywhere.
	case.check(world.find_children("*", "PhysicsBody3D", true, false).is_empty(), "no physics bodies")
	case.check(world.find_children("*", "CollisionShape3D", true, false).is_empty(), "no collision shapes")
	# Disposal: teardown clears everything; freeing the node is safe.
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	for i in range(20):
		_advance(controller, dt, 1, true)
	controller.teardown()
	case.equal(controller.spark_count(), 0, "teardown clears sparks")
	case.equal(controller.debris_count(), 0, "teardown clears debris")
	case.equal(controller.sliding_spark_source_count(), 0, "teardown clears sliding sources")
	case.check(world.find_children("*", "PhysicsBody3D", true, false).is_empty(), "no physics bodies after teardown")
	world.free()
	return case.result()


func _case_repeated_teardown_reconfigure_single_pool() -> Dictionary:
	var case := Case.new()
	case.name = "repeated_teardown_reconfigure_single_pool"
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	var dt := 1.0 / 60.0
	for i in range(30):
		_advance(controller, dt, 1, true)
	_advance(controller, dt, 1, true)
	case.check(controller.spark_count() > 0, "sparks active before repeated teardown")
	# Repeated teardown: exactly one pool node, no orphans, no errors.
	for round in range(3):
		controller.teardown()
		case.equal(_pool_child_count(controller), 1, "exactly one spark pool after teardown round %d" % round)
		case.equal(controller.spark_count(), 0, "no sparks after teardown round %d" % round)
		case.equal(controller.debris_count(), 0, "no debris after teardown round %d" % round)
	# Reconfigure after teardown + re-trigger redetach: still exactly one pool.
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	controller.set_effects_enabled(true)
	controller.set_paused(false)
	controller.set_reduced_sparks(false)
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	for i in range(30):
		_advance(controller, dt, 1, true)
	_advance(controller, dt, 1, true)
	case.equal(_pool_child_count(controller), 1, "exactly one spark pool after reconfigure")
	case.check(controller.spark_count() <= MAX_SPARKS_GLOBAL, "within cap after reconfigure")
	case.check(world.find_children("*", "PhysicsBody3D", true, false).is_empty(), "no physics bodies after repeated teardown")
	case.check(world.find_children("*", "CollisionShape3D", true, false).is_empty(), "no collision shapes after repeated teardown")
	world.free()
	return case.result()


func _case_disabled_before_teardown_reconfigure_settings() -> Dictionary:
	var case := Case.new()
	case.name = "disabled_before_teardown_reconfigure_settings"
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	var dt := 1.0 / 60.0
	# Disable effects + enable reduced + pause, then teardown.
	controller.set_effects_enabled(false)
	controller.set_reduced_sparks(true)
	case.check(controller.effects_enabled() == false, "effects disabled before teardown")
	case.check(controller.reduced_sparks(), "reduced sparks set before teardown")
	controller.teardown()
	# Reducer replaced with fresh default-enabled; pool retained + re-synced.
	case.check(controller.effects_enabled(), "effects enabled after teardown (fresh reducer)")
	case.equal(_pool_child_count(controller), 1, "exactly one pool retained after teardown")
	case.equal(controller.spark_count(), 0, "no sparks after teardown")
	# Snapshot consistency immediately after teardown, before any advance:
	# retained pool settings must agree with controller/reducer state.
	var snap_after := controller.spark_snapshot()
	case.equal(snap_after.get("effects_enabled", null), controller.effects_enabled(), "spark effects_enabled agrees with controller after teardown")
	case.equal(snap_after.get("reduced_sparks", null), controller.reduced_sparks(), "spark reduced_sparks agrees after teardown")
	case.equal(snap_after.get("paused", null), controller.is_paused(), "spark paused agrees after teardown")
	# reduced policy retained + consistent.
	case.check(controller.reduced_sparks(), "reduced sparks policy retained across teardown")
	# Reconfigure car + trigger emission: retained pool must not stay disabled
	# even though we do NOT explicitly re-enable effects; fresh reducer defaults
	# effects on and the retained pool must re-sync.
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	case.check(controller.effects_enabled(), "effects enabled via fresh reducer without explicit re-enable")
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	var before := int(controller.spark_snapshot().get("spark_serial_total", 0))
	for i in range(30):
		_advance(controller, dt, 1, true)
	_advance(controller, dt, 1, true)
	var after := int(controller.spark_snapshot().get("spark_serial_total", 0))
	case.check(after > before, "spark emission works after disabled-before-teardown reconfigure")
	case.equal(_pool_child_count(controller), 1, "still exactly one pool after reconfigure")
	# Paused policy: paused retained; while paused no sparks spawn + no advance.
	controller.set_paused(true)
	var paused_sparks := controller.spark_count()
	_mark_visible(controller, 1, true)
	controller.advance_visuals(dt)
	case.equal(controller.spark_count(), paused_sparks, "paused retained: no spark advance")
	controller.set_paused(false)
	case.check(controller.effects_enabled(), "effects still enabled")
	world.free()
	return case.result()


func _pool_child_count(controller: CosmeticDamageController) -> int:
	var count := 0
	for child in controller.get_children():
		if child is SlidingSparkPool:
			count += 1
	return count


# ---------------------------------------------------------------- determinism

func _case_deterministic_no_physics_no_rng() -> Dictionary:
	var case := Case.new()
	case.name = "deterministic_no_physics_no_rng"
	# Two identical pools with identical inputs produce byte-identical sparks.
	var a := _pool()
	var b := _pool()
	var sources := [_source(1, 4.0, Vector3.ZERO, Vector3(1.0, 0.0, 0.0)), _source(2, 3.0, Vector3(5.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0))]
	var dt := 1.0 / 60.0
	for i in range(40):
		a.feed_sources(sources, dt, false)
		a.advance(dt)
		b.feed_sources(sources, dt, false)
		b.advance(dt)
	case.equal(a.snapshot()["sparks"], b.snapshot()["sparks"], "identical inputs produce identical sparks")
	# No physics bodies or collision shapes inside the pool.
	case.check(a.find_children("*", "PhysicsBody3D", true, false).is_empty(), "pool has no physics bodies")
	case.check(a.find_children("*", "CollisionShape3D", true, false).is_empty(), "pool has no collision shapes")
	# Spark snapshot exposes explicit guarantees.
	var snap := a.snapshot()
	case.equal(snap["max_sparks_global"], 128, "max_sparks_global=128")
	case.equal(snap["max_sliding_sources"], 4, "max_sliding_sources=4")
	case.equal(snap["physics_enabled"], false, "physics_enabled=false")
	case.equal(snap["per_camera_copies"], false, "no per-camera copies")
	case.equal(snap["race_rng_used"], false, "no race RNG")
	case.equal(snap["simulation_mutation"], false, "no simulation mutation")
	# Source scan: implementation must not create physics or use RNG.
	var pool_src := _read("res://src/presentation/sliding_spark_pool.gd")
	for token in ["PhysicsBody3D", "CollisionShape3D", "RigidBody3D", "RandomNumberGenerator", "randf", "randi", "rand_range", "global_seed", "seed("]:
		case.check(not pool_src.contains(token), "sliding_spark_pool.gd free of token: " + token)
	a.free()
	b.free()
	return case.result()


# ---------------------------------------------------------------- controller integration

func _case_controller_integration_sparks_on_sliding_debris() -> Dictionary:
	var case := Case.new()
	case.name = "controller_integration_sparks_on_sliding_debris"
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	# No sparks before anything slides.
	case.equal(controller.spark_count(), 0, "no sparks initially")
	case.equal(controller.sliding_spark_source_count(), 0, "no sliding sources initially")
	var debris_before := controller.debris_count()
	_detach_front(controller, "car-a", world, "car-a", Vector3(8.0, 0.0, 0.0))
	case.equal(controller.debris_count(), debris_before + 1, "detach creates exactly one debris source")
	var dt := 1.0 / 60.0
	for i in range(30):
		_advance(controller, dt, 1, true)
	_advance(controller, dt, 1, true)
	case.check(controller.sliding_spark_source_count() >= 1, "sliding debris is a source")
	case.check(controller.sliding_spark_source_count() <= MAX_SLIDING_SOURCES, "at most four sliding sources")
	case.check(controller.spark_count() > 0, "sliding debris sparks")
	case.check(controller.spark_count() <= MAX_SPARKS_GLOBAL, "within global spark cap")
	# Spark snapshot structure.
	var snap := controller.spark_snapshot()
	case.check(snap.has("sparks"), "spark snapshot has sparks")
	# No collision / no physics / no extra per-camera copies in the whole controller.
	case.check(world.find_children("*", "PhysicsBody3D", true, false).is_empty(), "no physics bodies in controller")
	case.check(world.find_children("*", "CollisionShape3D", true, false).is_empty(), "no collision shapes in controller")
	world.free()
	return case.result()


func _case_banked_support_plane_emission() -> Dictionary:
	var case := Case.new()
	case.name = "banked_support_plane_emission"
	var pool := _pool()
	var angle := deg_to_rad(20.0)
	var normal := Vector3(-sin(angle), cos(angle), 0.0)
	var direction := Vector3(cos(angle), sin(angle), 0.0)
	var origin := Vector3(2.0, 3.0, -1.0)
	var source := _source(1, 6.0, origin, direction)
	source["support_normal"] = normal
	var emitted := pool.feed_sources([source], 1.0, false)
	case.check(emitted > 0, "banked tangent source emits sparks")
	var snap := pool.snapshot()
	case.check(not snap["sparks"].is_empty(), "banked source creates a spark record")
	if not snap["sparks"].is_empty():
		var expected_origin := origin + Vector3.UP * Pool.SPARK_ORIGIN_HEIGHT_M - direction * Pool.SPARK_BACK_OFFSET_M
		var position := Vector3(snap["sparks"][0]["global_position"][0], snap["sparks"][0]["global_position"][1], snap["sparks"][0]["global_position"][2])
		var velocity := Vector3(snap["sparks"][0]["velocity_m_s"][0], snap["sparks"][0]["velocity_m_s"][1], snap["sparks"][0]["velocity_m_s"][2])
		case.check(position.distance_to(expected_origin) < 0.000001, "spark back offset follows the bank tangent, including its vertical component")
		var phase := pool._deterministic_phase(1, int(snap["sparks"][0]["serial"]))
		var back_speed := Pool.SPARK_BACK_SPEED_M_S * (0.55 + 0.45 * (1.0 + cos(phase)) * 0.5)
		var up_speed := Pool.SPARK_UP_SPEED_M_S * (0.6 + 0.4 * (1.0 + sin(phase * 1.7)) * 0.5)
		case.check(absf((velocity - Vector3.UP * up_speed).dot(normal)) < 0.000001, "lateral spark variation has no support-normal component")
		var lateral := sin(phase) * Pool.SPARK_LATERAL_SPEED_M_S
		var expected_velocity := -direction * back_speed + direction.cross(normal) * lateral + Vector3.UP * up_speed
		case.check(velocity.distance_to(expected_velocity) < 0.000001, "bank tangent controls back offset and lateral emission while world-up kick is preserved")
	pool.free()
	return case.result()


func _case_banked_invalid_vectors_fail_safe() -> Dictionary:
	var case := Case.new()
	case.name = "banked_invalid_vectors_fail_safe"
	var pool := _pool()
	var normal := Vector3(-0.3420201433, 0.9396926208, 0.0)
	var direction := Vector3(0.9396926208, 0.3420201433, 0.0)
	var invalid_normals := [Vector3.ZERO, Vector3(INF, 0.0, 0.0), Vector3(NAN, 0.0, 0.0), "not-a-vector"]
	for bad_normal in invalid_normals:
		var source := _source(1, 6.0, Vector3.ZERO, direction)
		source["support_normal"] = bad_normal
		pool.clear()
		var emitted := pool.feed_sources([source], 1.0, false)
		case.equal(emitted, 0, "invalid support normal skipped: " + str(bad_normal))
		case.equal(pool.sliding_source_count(), 0, "invalid support normal source not counted")
		case.equal(pool.spark_count(), 0, "invalid support normal creates no spark")
	var inconsistent := [
		_source(1, 6.0, Vector3.ZERO, normal),  # normal is not a tangent direction
		_source(1, 6.0, Vector3.ZERO, Vector3.ZERO),
		_source(1, 6.0, Vector3.ZERO, Vector3(INF, 0.0, 0.0)),
		_source(1, 6.0, Vector3.ZERO, Vector3(NAN, 0.0, 0.0)),
	]
	for index in range(inconsistent.size()):
		inconsistent[index]["support_normal"] = normal
	pool.clear()
	case.equal(pool.feed_sources(inconsistent, 1.0, false), 0, "zero, nonfinite and non-tangent directions skipped")
	case.equal(pool.sliding_source_count(), 0, "inconsistent vectors not counted")
	case.equal(pool.spark_count(), 0, "inconsistent vectors create no spark")
	var valid := _source(2, 6.0, Vector3.ZERO, direction)
	valid["support_normal"] = normal
	case.check(pool.feed_sources(inconsistent + [valid], 1.0, false) > 0, "valid banked source survives alongside invalid vectors")
	pool.free()
	return case.result()


func _case_flat_support_normal_parity() -> Dictionary:
	var case := Case.new()
	case.name = "flat_support_normal_parity"
	var legacy := _pool()
	var explicit_flat := _pool()
	var sources := [_source(1, 4.0, Vector3.ZERO, Vector3.RIGHT), _source(2, 3.0, Vector3(5.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0))]
	var with_normals := sources.duplicate(true)
	for source in with_normals:
		source["support_normal"] = Vector3.UP
	var dt := 1.0 / 60.0
	for _i in range(40):
		legacy.feed_sources(sources, dt, false)
		legacy.advance(dt)
		explicit_flat.feed_sources(with_normals, dt, false)
		explicit_flat.advance(dt)
	case.equal(explicit_flat.snapshot(), legacy.snapshot(), "omitted normal and explicit world-up produce identical flat sparks")
	case.check(explicit_flat.spark_count() > 0, "flat parity control emits sparks")
	legacy.free()
	explicit_flat.free()
	return case.result()


# ---------------------------------------------------------------- helpers

func _pool() -> SlidingSparkPool:
	var pool := Pool.new()
	_root.add_child(pool)
	return pool


func _source(serial: int, speed: float, origin: Vector3 = Vector3.ZERO, direction: Vector3 = Vector3.RIGHT) -> Dictionary:
	return {"source_serial": serial, "origin": origin, "slide_direction": direction, "slide_speed_m_s": speed}


func _world() -> Node3D:
	_world_serial += 1
	var world := Node3D.new()
	world.name = "SlidingSparkWorld_%d" % _world_serial
	_root.add_child(world)
	return world


func _controller(world: Node3D) -> CosmeticDamageController:
	var controller := Controller.new()
	controller.name = "CosmeticDamageController"
	world.add_child(controller)
	controller.set_process(false)
	return controller


func _configure_comet(controller: CosmeticDamageController, world: Node3D, car_id: String, position: Vector3) -> Dictionary:
	var car := Support.configure_car(controller, world, car_id, COMET, "comet", 0, position)
	if not bool(car.get("ok", false)):
		push_error("Comet fixture configuration failed: " + str(car.get("error", "")))
	return car


func _detach_front(controller: CosmeticDamageController, car_id: String, world: Node3D, node_prefix: String, velocity: Vector3) -> void:
	var record := Support.part_record(COMET, "front_bumper")
	var car_root := world.find_child("CarRoot_" + car_id, true, false) as Node3D
	var event := Support.make_event("spark-detach-" + car_id + "-" + str(controller.debris_count()), car_id, 0, 5.0, Support.part_local_point(record), Impact.ContactRegion.FRONT, "spark-contact-" + car_id + "-" + str(controller.debris_count()), "", velocity, car_root)
	controller.consume_committed_event(event)


func _mark_visible(controller: CosmeticDamageController, camera_count: int, visible: bool, offscreen_serials: Array = []) -> bool:
	var batch := {}
	for serial in _serials(controller):
		var cameras: Array[bool] = []
		for _i in range(camera_count):
			cameras.append(visible and not offscreen_serials.has(serial))
		batch[serial] = cameras
	return controller.update_debris_visibility(camera_count, batch)


func _advance(controller: CosmeticDamageController, dt: float, camera_count: int, visible: bool) -> void:
	_mark_visible(controller, camera_count, visible)
	controller.advance_visuals(dt)


func _run_sliding(controller: CosmeticDamageController, dt: float, steps: int, camera_count: int, visible: bool) -> int:
	var before := int(controller.spark_snapshot().get("spark_serial_total", 0))
	for i in range(steps):
		_advance(controller, dt, camera_count, visible)
	return int(controller.spark_snapshot().get("spark_serial_total", 0)) - before


func _count_sparks_over_run(reduced: bool) -> int:
	var world := _world()
	var controller := _controller(world)
	_configure_comet(controller, world, "car-a", Vector3.ZERO)
	controller.set_reduced_sparks(reduced)
	_detach_front(controller, "car-a", world, "car-a", Vector3(6.0, 0.0, 0.0))
	var dt := 1.0 / 60.0
	var before := int(controller.spark_snapshot().get("spark_serial_total", 0))
	for i in range(30):
		_advance(controller, dt, 1, true)
	before = int(controller.spark_snapshot().get("spark_serial_total", 0))
	for i in range(60):
		_advance(controller, dt, 1, true)
	var total := int(controller.spark_snapshot().get("spark_serial_total", 0)) - before
	world.free()
	return total


func _serials(controller: CosmeticDamageController) -> Array[int]:
	var out: Array[int] = []
	for d in controller.snapshot()["debris"]:
		out.append(int(d["serial"]))
	return out


func _condition(controller: CosmeticDamageController, car_id: String, slot: int) -> String:
	var car: Dictionary = controller.snapshot()["cars"].get(car_id, {})
	var parts: Dictionary = car.get("parts", {})
	var name := Reducer.PART_SLOT_NAMES[slot]
	return str(parts.get(name, {}).get("condition", "unknown"))


func _debris_age(controller: CosmeticDamageController, serial: int) -> float:
	for d in controller.snapshot()["debris"]:
		if int(d["serial"]) == serial:
			return float(d["age_seconds"])
	return -1.0


func _debris_pos(controller: CosmeticDamageController, serial: int) -> Array:
	for d in controller.snapshot()["debris"]:
		if int(d["serial"]) == serial:
			return d["global_transform"]["origin"]
	return []


func _spark_serial_total(controller: CosmeticDamageController) -> int:
	# Monotonic count of sparks ever spawned; existing sparks aging out do not
	# lower it. No new sparks => value frozen across the advance.
	return int(controller.spark_snapshot().get("spark_serial_total", 0))


func _spark_positions(controller: CosmeticDamageController) -> Array:
	var out := []
	for s in controller.spark_snapshot().get("sparks", []):
		out.append(s["global_position"])
	return out


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)
