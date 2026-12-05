class_name JoltTrainingHost
extends RefCounted
## Opt-in owner for one private Jolt world around a caller-configured bridge.
##
## The caller retains ownership of the RaceTrainingBridge, its progress/tuning,
## the baked CourseSceneBaker.SceneDescription, and the SceneTree. This host
## owns only the SubViewport, World3D, Node3D host, instantiated course, and the
## production backend/hulls attached for the current generation.
##
## No timer, process callback, or physics callback advances the bridge. The
## caller must not step/reset the bridge or attach another backend while this
## host is READY. Decisions are refused until real deferred hull placement and
## Jolt synchronization have completed. A missing backend is always an error;
## this host never falls back to RaceSimulation's kinematic path.

const Bridge := preload("res://src/learning/race_training_bridge.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")

const HOST_NAME := "JoltTrainingHostWorld"
const VIEWPORT_NAME := "JoltTrainingHostViewport"

enum State {
	EMPTY,
	SETTING_UP,
	READY,
	RESETTING,
	FAILED,
	SHUTDOWN,
}

## Off-line preparation is deliberately opt-in and limited to the trainable car.
enum PreparationPolicy { IN_CORRIDOR, OFF_LINE_RECOVERY, KEEP_CURRENT }
const OFF_LINE_EDGE_M := 0.8
const OFF_LINE_TOLERANCE_M := 1.0e-6

enum Operation {
	NONE,
	SETUP,
	RESET,
}

class PendingOperation:
	signal finished
	var result: Dictionary = {}

var _state: State = State.EMPTY
var _operation: Operation = Operation.NONE
var _operation_id := 0
var _generation := 0
var _last_error := ""
var _placement_awaited := false
var _pending_operation: PendingOperation

var _tree: SceneTree
var _bridge: Bridge
var _simulation: RaceSimulation
var _backend: RaceJoltBackend
var _scene: Baker.SceneDescription
var _viewport: SubViewport
var _world: World3D
var _host: Node3D
var _course: Node3D
var _course_summary: Dictionary = {}
var _prepare: Callable
var _preparation_policy: PreparationPolicy = PreparationPolicy.IN_CORRIDOR
var _prepared_positions: Dictionary = {}
## Planar world-anchor tolerance only (metres). This is deliberately not a
## route-coordinate parity claim: RouteProjection.project uses cached chords and
## can differ from the interpolated route frame (0.0217927 m at station 420 in
## the committed Riviera case; maximum observed lateral discrepancy 0.0434505 m).
const PREPARATION_PLANAR_TOLERANCE_M := 0.01


## Starts one host generation and waits for real placement. The bridge is
## reset only after all caller-supplied identities and Jolt configuration have
## been validated. Retry is allowed from FAILED with a new valid argument set.
## Optional preparation runs synchronously on the freshly reset bridge, before
## any host node/backend/body exists. It must return {"ok": true}; a false ok is
## a preparation refusal and every other return is invalid. The callable is
## retained for deterministic same-configuration resets. Empty preparation
## preserves the historical setup/reset path. Only in-corridor arrangement is
## supported by default. The explicit OFF_LINE_RECOVERY policy permits only the
## trainable car at the prescribed 0.8 m beyond the conservative corridor.
## A nonempty difficulty selects the reset difficulty; empty retains the bridge's
## current choice. Invalid choices are refused before the caller is changed.
func setup(p_tree: SceneTree, p_bridge: Bridge, p_scene: Baker.SceneDescription, p_seed: int = 0, p_prepare: Callable = Callable(), p_difficulty: String = "", p_policy: PreparationPolicy = PreparationPolicy.IN_CORRIDOR) -> Dictionary:
	var started := start_setup(p_tree, p_bridge, p_scene, p_seed, p_prepare, p_difficulty, p_policy)
	if not bool(started.get("ok", false)):
		return started
	var pending: PendingOperation = started["operation"]
	await pending.finished
	return pending.result


## Non-awaiting setup entry point for callers that need to inspect or cancel
## the SETTING_UP state. Await the returned operation's finished signal, then
## read operation.result. shutdown() may be called before that signal.
func start_setup(p_tree: SceneTree, p_bridge: Bridge, p_scene: Baker.SceneDescription, p_seed: int = 0, p_prepare: Callable = Callable(), p_difficulty: String = "", p_policy: PreparationPolicy = PreparationPolicy.IN_CORRIDOR) -> Dictionary:
	if _operation != Operation.NONE or _state in [State.SETTING_UP, State.RESETTING]:
		return _error("busy", "another host operation is still pending")
	if _state not in [State.EMPTY, State.FAILED]:
		return _error("invalid_state", "setup requires EMPTY or FAILED state")
	if typeof(p_seed) != TYPE_INT:
		return _error("invalid_seed", "seed must be an integer")
	if not p_difficulty.is_empty() and p_difficulty not in ["rookie", "racer", "expert"]:
		return _error("invalid_difficulty", "unknown scenario difficulty")
	if p_policy not in [PreparationPolicy.IN_CORRIDOR, PreparationPolicy.OFF_LINE_RECOVERY]:
		return _error("invalid_preparation_policy", "unknown preparation policy")
	if p_policy == PreparationPolicy.OFF_LINE_RECOVERY and not p_prepare.is_valid():
		return _error("preparation_required", "off-line preparation requires a callback")
	var validation := _validate_inputs(p_tree, p_bridge, p_scene)
	if not bool(validation.get("ok", false)):
		_cleanup_epoch()
		_clear_configuration()
		_operation = Operation.NONE
		_state = State.FAILED
		_last_error = str(validation.get("detail", validation.get("error", "invalid setup")))
		return _error(str(validation.get("error", "invalid_setup")), _last_error)

	_tree = p_tree
	_bridge = p_bridge
	_scene = p_scene
	_prepare = p_prepare
	_preparation_policy = p_policy
	_prepared_positions = {}
	_last_error = ""
	_state = State.SETTING_UP
	_operation = Operation.SETUP
	_operation_id += 1
	var operation_id := _operation_id
	var reset_result := _bridge.reset(p_seed, p_difficulty)
	if not bool(reset_result.get("ok", false)):
		return _fail_current("bridge_reset_failed", str(reset_result.get("detail", reset_result.get("error", "reset failed"))), operation_id)
	_simulation = _bridge.simulation
	var prepared := _run_preparation(operation_id)
	if not bool(prepared.get("ok", false)):
		return _fail_current(str(prepared.get("error", "preparation_failed")), str(prepared.get("detail", "")), operation_id)
	var constructed := _construct_host()
	if not bool(constructed.get("ok", false)):
		return _fail_current(str(constructed.get("error", "host_construct_failed")), str(constructed.get("detail", "")), operation_id)
	var pending := PendingOperation.new()
	_pending_operation = pending
	Callable(self, "_complete_setup").call_deferred(pending, operation_id)
	return {"ok": true, "started": true, "state": _state_name(), "operation": pending}


## Rebuilds the complete host for the same caller-owned bridge. The old
## backend is shut down and detached before bridge.reset(), then the old
## course/world/hulls are freed before a new generation is constructed.
## The policy defaults to KEEP_CURRENT; an explicit policy may be selected
## before teardown when switching curriculum families.
func reset(p_seed: int, p_difficulty: String = "", p_policy: PreparationPolicy = PreparationPolicy.KEEP_CURRENT) -> Dictionary:
	var started := start_reset(p_seed, p_difficulty, p_policy)
	if not bool(started.get("ok", false)):
		return started
	var pending: PendingOperation = started["operation"]
	await pending.finished
	return pending.result


## Non-awaiting reset entry point used for overlap checks and interruption.
func start_reset(p_seed: int, p_difficulty: String = "", p_policy: PreparationPolicy = PreparationPolicy.KEEP_CURRENT) -> Dictionary:
	if _operation != Operation.NONE or _state in [State.SETTING_UP, State.RESETTING]:
		return _error("busy", "another host operation is still pending")
	if _state != State.READY or not _backend_is_attached():
		return _error("not_ready", "reset requires a READY host")
	if typeof(p_seed) != TYPE_INT:
		return _error("invalid_seed", "seed must be an integer")
	if not p_difficulty.is_empty() and p_difficulty not in ["rookie", "racer", "expert"]:
		return _error("invalid_difficulty", "unknown scenario difficulty")
	if p_policy not in [PreparationPolicy.IN_CORRIDOR, PreparationPolicy.OFF_LINE_RECOVERY, PreparationPolicy.KEEP_CURRENT]:
		return _error("invalid_preparation_policy", "unknown preparation policy")
	var next_policy := _preparation_policy if p_policy == PreparationPolicy.KEEP_CURRENT else p_policy
	if next_policy == PreparationPolicy.OFF_LINE_RECOVERY and not _prepare.is_valid():
		return _error("preparation_required", "off-line preparation requires a callback")
	_preparation_policy = next_policy
	_state = State.RESETTING
	_operation = Operation.RESET
	_operation_id += 1
	var operation_id := _operation_id
	_last_error = ""
	var released := _cleanup_epoch()
	var reset_result := _bridge.reset(p_seed, p_difficulty)
	if not bool(reset_result.get("ok", false)):
		return _fail_current("bridge_reset_failed", str(reset_result.get("detail", reset_result.get("error", "reset failed"))), operation_id)
	_simulation = _bridge.simulation
	var prepared := _run_preparation(operation_id)
	if not bool(prepared.get("ok", false)):
		return _fail_current(str(prepared.get("error", "preparation_failed")), str(prepared.get("detail", "")), operation_id)
	var constructed := _construct_host()
	if not bool(constructed.get("ok", false)):
		return _fail_current(str(constructed.get("error", "host_construct_failed")), str(constructed.get("detail", "")), operation_id)
	var pending := PendingOperation.new()
	_pending_operation = pending
	Callable(self, "_complete_reset").call_deferred(pending, operation_id, released)
	return {"ok": true, "started": true, "state": _state_name(), "operation": pending}


## Synchronously cancels a pending setup/reset, if any, and releases the
## current engine generation. The caller-owned bridge is detached but retained.
## The returned weak references are intended for post-frame cleanup checks.
func shutdown() -> Dictionary:
	var interrupted := _state in [State.SETTING_UP, State.RESETTING]
	_operation = Operation.NONE
	_operation_id += 1
	_state = State.SHUTDOWN
	_last_error = ""
	var released := _cleanup_epoch()
	_clear_configuration()
	return {"ok": true, "state": _state_name(), "interrupted": interrupted, "released": released}


## Raw four-control decision entry point. Refused unless the current Jolt
## generation is READY. Environment failures tear down the host and enter
## FAILED; ordinary bridge validation/terminal refusals leave it READY.
func decide(p_action: Array) -> Dictionary:
	var ready := _ready_or_error()
	if not bool(ready.get("ok", false)):
		return ready
	var result := _bridge.step(p_action)
	if not bool(result.get("ok", false)) and str(result.get("error", "")) == "environment_error":
		return _fail_ready("environment_error", str(result.get("detail", "bridge environment failure")))
	return result


## Explicit intent entry point for bridges configured with the intent action
## contract. It has the same readiness and no-fallback guarantees as decide().
func decide_intent(p_action: Array) -> Dictionary:
	var ready := _ready_or_error()
	if not bool(ready.get("ok", false)):
		return ready
	var result := _bridge.step_intent(p_action)
	if not bool(result.get("ok", false)) and str(result.get("error", "")) == "environment_error":
		return _fail_ready("environment_error", str(result.get("detail", "bridge environment failure")))
	return result


func snapshot() -> Dictionary:
	var ready := _ready_or_error()
	if not bool(ready.get("ok", false)):
		return ready
	var backend := _backend
	var bodies := {}
	var ids: Array = backend.bodies.keys()
	ids.sort()
	for id in ids:
		var item := backend.body_for(str(id))
		bodies[str(id)] = _transform_values(item.body.global_transform)
	return {"ok": true, "state": _state_name(), "generation": _generation,
		"state_digest": _bridge.state_digest(), "logical_ticks": _simulation._logical_ticks(),
		"race_ticks": _simulation.state.race_ticks, "episode_steps": _bridge.episode_steps,
		"bodies": bodies, "body_count": bodies.size(), "backend_id": backend.BACKEND_ID,
		"backend_setup_error": backend.setup_error, "course_digest": _scene.digest,
		"course_summary": _course_summary.duplicate(true)}


func status() -> Dictionary:
	return {"ok": true, "state": _state_name(), "ready": is_ready(),
		"operation": Operation.keys()[int(_operation)], "generation": _generation,
		"placement_awaited": _placement_awaited, "last_error": _last_error}


func is_ready() -> bool:
	return _state == State.READY and _placement_awaited and _backend_is_attached()


func _validate_inputs(p_tree: SceneTree, p_bridge: Bridge, p_scene: Baker.SceneDescription) -> Dictionary:
	if p_tree == null or p_tree.root == null:
		return _error("invalid_tree", "a live SceneTree with a root is required")
	if p_bridge == null or not (p_bridge is Bridge):
		return _error("invalid_bridge", "a configured RaceTrainingBridge is required")
	if p_bridge.simulation == null or p_bridge.progress == null or p_bridge.initial_capture.is_empty():
		return _error("invalid_bridge", "bridge must be configured and reset before setup")
	if p_bridge.simulation.jolt_backend != null:
		return _error("bridge_backend_attached", "caller must detach any existing backend before host setup")
	if p_scene == null or not (p_scene is Baker.SceneDescription):
		return _error("invalid_scene", "a baked CourseSceneBaker.SceneDescription is required")
	if p_scene.progress == null:
		return _error("invalid_scene", "baked scene progress data is required")
	if p_scene.course_id != p_bridge.progress.course_id \
			or p_scene.revision != p_bridge.progress.revision \
			or p_scene.closed != p_bridge.progress.closed \
			or p_scene.progress.to_dictionary() != p_bridge.progress.to_dictionary():
		return _error("course_mismatch", "bridge progress and baked scene data describe different courses")
	if p_scene.digest.length() != 64:
		return _error("invalid_scene", "baked scene digest is unavailable")
	if str(ProjectSettings.get_setting("physics/3d/physics_engine")) != "Jolt Physics":
		return _error("jolt_required", "explicit Jolt Physics engine is required")
	return {"ok": true}


func _run_preparation(operation_id: int) -> Dictionary:
	if not _operation_is_current(operation_id):
		return _interrupted()
	if not _prepare.is_valid():
		return {"ok": true}
	var bridge := _bridge
	var simulation := _simulation
	var initial_capture := bridge.initial_capture.duplicate(true)
	var progress := bridge.progress
	var training_id := bridge.training_id
	var difficulty := simulation.difficulty
	var episode_id := str(bridge._episode_id)
	var reset_generation := int(bridge._reset_generation)
	var phase := int(simulation.state.phase)
	# The callback is trusted project code, not a sandbox. These are bounded
	# integrity assertions (episode identity, phase, finite car state and
	# logical/car position consistency); they do not attempt to contain arbitrary
	# mutation of unlisted caller/bridge fields or resource allocation.
	var returned: Variant = _prepare.call(bridge)
	# Preparation is caller code and may re-enter shutdown(). Never continue or
	# clean a replacement generation after that cancellation.
	if not _operation_is_current(operation_id):
		return _interrupted()
	if not (returned is Dictionary):
		return _error("invalid_preparation_return", "preparation must return a Dictionary")
	var result: Dictionary = returned
	if not result.has("ok") or typeof(result["ok"]) != TYPE_BOOL:
		return _error("invalid_preparation_return", "preparation must return a boolean ok member")
	if not bool(result["ok"]):
		var detail := str(result.get("detail", result.get("error", "preparation refused")))
		return _error("preparation_refused", detail)
	if bridge == null or bridge.simulation != simulation or simulation == null:
		return _error("ownership_changed", "preparation replaced the captured bridge simulation")
	if simulation.jolt_backend != null:
		return _error("preparation_backend_attached", "preparation must not attach a Jolt backend")
	if bridge.progress != progress or bridge.training_id != training_id or bridge.initial_capture != initial_capture:
		return _error("preparation_changed_bridge_identity", "preparation changed bridge identity or initial capture")
	if str(bridge._episode_id) != episode_id or int(bridge._reset_generation) != reset_generation:
		return _error("preparation_changed_episode_identity", "preparation changed bridge episode id or reset generation")
	if int(simulation.state.phase) != phase:
		return _error("preparation_changed_phase", "preparation changed the race phase")
	if simulation.difficulty != difficulty or simulation._logical_ticks() != 0 or simulation.state.race_ticks != 0 \
			or bridge.episode_steps != 0 or bridge.elapsed_ticks != 0 or bridge.terminal or bridge.truncated:
		return _error("preparation_changed_episode", "preparation must only arrange the fresh zero-tick episode")
	var positions := {}
	var found_off_line := false
	for raw_id in simulation.cars:
		var id := str(raw_id)
		var runtime: RaceSimulation.CarRuntime = simulation.cars[id]
		var station := float(runtime.station_m)
		var lateral := float(runtime.lateral_m)
		if not is_finite(station) or not is_finite(lateral) or station < 0.0 or station > progress.lap_length_m:
			return _error("invalid_preparation_position", "non-finite or out-of-range prepared position: " + id)
		var distance := float(runtime.distance_m)
		var car_position := runtime.car.position_m
		var car_velocity := runtime.car.velocity_m_s
		var heading := float(runtime.car.heading_rad)
		if not is_finite(distance) or not is_finite(car_position.x) or not is_finite(car_position.y) \
				or not is_finite(car_velocity.x) or not is_finite(car_velocity.y) or not is_finite(heading):
			return _error("invalid_preparation_car_state", "non-finite prepared car distance/position/velocity/heading: " + id)
		if not car_position.is_equal_approx(Vector2(lateral, station)):
			return _error("preparation_inconsistent_car_position", "prepared car position disagrees with logical station/lateral: " + id)
		# Conservative corridor: width/2 - 1.4 m, which is 0.5 m inside the
		# backend's legal width/2 - 0.9 m clamp on each side. Intentional.
		var half_width := (float(simulation._frame_at(station)["width_m"]) - 1.8) * 0.5 - 0.5
		if half_width <= 0.0:
			return _error("preparation_outside_corridor", "prepared position is outside the conservative preparation corridor: " + id)
		if absf(lateral) > half_width + 1.0e-9:
			if _preparation_policy != PreparationPolicy.OFF_LINE_RECOVERY or id != training_id \
					or absf(absf(lateral) - half_width - OFF_LINE_EDGE_M) > OFF_LINE_TOLERANCE_M:
				return _error("preparation_outside_corridor", "prepared position is outside the conservative preparation corridor: " + id)
			found_off_line = true
		positions[id] = {"station_m": station, "lateral_m": lateral}
	if _preparation_policy == PreparationPolicy.OFF_LINE_RECOVERY and not found_off_line:
		return _error("preparation_offline_required", "off-line preparation must place the training car outside the corridor")
	_prepared_positions = positions
	# The callback arranges the freshly reset cars; its caller should not need
	# to know about bridge-owned history or cached observations. Replace the
	# tick-zero sample before constructing the observation consumed by a policy.
	bridge._record_traffic()
	bridge._last_observation = bridge.observation()
	return {"ok": true}


func _construct_host() -> Dictionary:
	if _bridge == null or _bridge.simulation != _simulation or _simulation.jolt_backend != null:
		return _error("ownership_changed", "caller replaced the host simulation during setup")
	var built := Instance.instantiate(_scene)
	if not bool(built.get("ok", false)):
		return _error("course_instantiate_failed", str(built.get("error", "course instantiation failed")))
	_course = built["root"]
	_course_summary = built["summary"].duplicate(true)
	_world = World3D.new()
	_viewport = SubViewport.new()
	_viewport.name = VIEWPORT_NAME
	_viewport.world_3d = _world
	_viewport.own_world_3d = true
	_tree.root.add_child(_viewport)
	_host = Node3D.new()
	_host.name = HOST_NAME
	_host.set_physics_process(false)
	_host.set_process(false)
	_viewport.add_child(_host)
	_world = _host.get_world_3d()
	_host.add_child(_course)
	for body in _course.find_children("*", "StaticBody3D", true, false):
		body.collision_layer = 1
	var attached := _simulation.attach_jolt_backend(_world)
	if not bool(attached.get("ok", false)):
		return _error("backend_attach_failed", str(attached.get("error", "backend attachment failed")))
	_backend = attached["backend"]
	var placement := RaceJoltBackend.InitialPlacement.CLAMPED
	if _preparation_policy == PreparationPolicy.OFF_LINE_RECOVERY:
		placement = RaceJoltBackend.InitialPlacement.PRESERVE_PREPARED
	_backend.install_bodies(_course, placement)
	_placement_awaited = false
	return {"ok": true}


func _complete_setup(pending: PendingOperation, operation_id: int) -> void:
	if not _operation_is_current(operation_id):
		_finish_operation(pending, _interrupted())
		return
	if not await _await_placement(operation_id):
		_finish_operation(pending, _interrupted())
		return
	var placement := _validate_placement()
	if not bool(placement.get("ok", false)):
		_finish_operation(pending, _fail_current(str(placement.get("error", "placement_failed")), str(placement.get("detail", "")), operation_id))
		return
	_generation += 1
	_operation = Operation.NONE
	_state = State.READY
	_finish_operation(pending, {"ok": true, "state": _state_name(), "generation": _generation,
		"body_count": _backend_body_count(), "course_digest": _scene.digest})


func _complete_reset(pending: PendingOperation, operation_id: int, released: Dictionary) -> void:
	if not _operation_is_current(operation_id):
		_finish_operation(pending, _interrupted())
		return
	if not await _await_placement(operation_id):
		_finish_operation(pending, _interrupted())
		return
	var placement := _validate_placement()
	if not bool(placement.get("ok", false)):
		_finish_operation(pending, _fail_current(str(placement.get("error", "placement_failed")), str(placement.get("detail", "")), operation_id))
		return
	_generation += 1
	_operation = Operation.NONE
	_state = State.READY
	_finish_operation(pending, {"ok": true, "state": _state_name(), "generation": _generation,
		"body_count": _backend_body_count(), "course_digest": _scene.digest, "released": released})


func _finish_operation(pending: PendingOperation, result: Dictionary) -> void:
	pending.result = result
	if _pending_operation == pending:
		_pending_operation = null
	pending.finished.emit()


func _await_placement(operation_id: int) -> bool:
	var tree := _tree
	await tree.process_frame
	if not _operation_is_current(operation_id):
		return false
	await tree.physics_frame
	if not _operation_is_current(operation_id):
		return false
	await tree.physics_frame
	if not _operation_is_current(operation_id):
		return false
	_placement_awaited = true
	return true


func _validate_placement() -> Dictionary:
	if not _ownership_is_current():
		return _error("ownership_changed", "caller replaced the host simulation or backend during placement")
	var backend := _backend
	if backend == null:
		return _error("backend_missing", "production Jolt backend is not attached")
	if not backend.setup_error.is_empty():
		return _error("deferred_placement_failed", backend.setup_error)
	if backend.owner_simulation() != _simulation:
		return _error("backend_owner_mismatch", "backend belongs to another simulation")
	if backend.bodies.size() != _simulation.cars.size() or backend.bodies.is_empty():
		return _error("body_count_mismatch", "installed hull count does not match simulation participants")
	for id in backend.bodies:
		var item := backend.body_for(str(id))
		if item == null or not is_instance_valid(item.body) or not item.body.is_inside_tree():
			return _error("body_not_installed", "Jolt hull is not installed: " + str(id))
		if item.body.get_world_3d() != _host.get_world_3d():
			return _error("wrong_world", "Jolt hull belongs to another world: " + str(id))
		if item.last_safe_transform == Transform3D():
			return _error("placement_not_ready", "Jolt hull has no safe placed transform: " + str(id))
		if not _finite_transform(item.body.global_transform):
			return _error("invalid_body_transform", "Jolt hull has a non-finite transform: " + str(id))
	if _prepare.is_valid():
		for raw_id in _prepared_positions:
			var id := str(raw_id)
			if not backend.bodies.has(id):
				return _error("preparation_body_missing", "prepared participant has no Jolt hull: " + id)
			var requested: Dictionary = _prepared_positions[id]
			var runtime: RaceSimulation.CarRuntime = _simulation.cars[id]
			var item := backend.body_for(id)
			var projection := backend.route.project(float(runtime.station_m), item.body.global_transform.origin)
			if not projection.get_ok():
				return _error("preparation_projection_failed", id + ": " + projection.error)
			# RouteProjection.project uses cached polyline chords, while the backend
			# anchors at the interpolated route frame. In the committed Riviera
			# preparation case the requested station 420 / lateral 1.2 projects to
			# lateral 1.178207... (0.0217927 m discrepancy); the maximum observed
			# lateral projection discrepancy is 0.0434505 m. The backend also writes
			# projected station/lateral back into the runtime after a step. Thus
			# projection values are diagnostics only: the enforced predicate is the
			# planar world anchor against the exact frame place_on_route must use.
			# This is not route-coordinate parity and implies no training/parity claim.
			var station := float(requested["station_m"])
			var lateral := float(requested["lateral_m"])
			if _preparation_policy != PreparationPolicy.OFF_LINE_RECOVERY:
				lateral = _simulation._road_lateral(station, lateral)
			var expected := backend._route_transform(station, lateral, backend._route_heading(station))
			var actual_origin := item.body.global_transform.origin
			var planar_error := Vector2(actual_origin.x - expected.origin.x, actual_origin.z - expected.origin.z).length()
			if planar_error > PREPARATION_PLANAR_TOLERANCE_M:
				var detail := {"participant_id": id, "planar_tolerance_m": PREPARATION_PLANAR_TOLERANCE_M,
					"requested": requested.duplicate(true),
					"runtime": {"station_m": runtime.station_m, "lateral_m": runtime.lateral_m},
					"expected_origin": [expected.origin.x, expected.origin.y, expected.origin.z],
					"actual": {"station_m": projection.station_s, "lateral_m": projection.lateral_m,
						"origin": [actual_origin.x, actual_origin.y, actual_origin.z]},
					"planar_error_m": planar_error, "planar_only": true}
				return _error("preparation_planar_mismatch", JSON.stringify(detail))
	return {"ok": true}


## Detaches first, then frees course/hulls, host, viewport, and world. Only the
## captured simulation/backend are touched; caller replacements remain intact.
## Weak references are captured before release so callers can prove cleanup.
func _cleanup_epoch() -> Dictionary:
	var backend := _backend
	var simulation := _simulation
	var proof := {"backend": weakref(backend) if backend != null else null,
		"host": weakref(_host) if is_instance_valid(_host) else null,
		"viewport": weakref(_viewport) if is_instance_valid(_viewport) else null,
		"world": weakref(_world) if _world != null else null,
		"course": weakref(_course) if is_instance_valid(_course) else null, "bodies": {}}
	if backend != null:
		for id in backend.bodies:
			var item := backend.body_for(str(id))
			proof["bodies"][str(id)] = weakref(item.body) if item != null and is_instance_valid(item.body) else null
		backend.shutdown()
		if simulation != null and simulation.jolt_backend == backend:
			simulation.jolt_backend = null
	_backend = null
	_simulation = null
	if is_instance_valid(_course):
		_course.free()
	if is_instance_valid(_host):
		_host.free()
	if is_instance_valid(_viewport):
		_viewport.free()
	_course = null
	_host = null
	_viewport = null
	_world = null
	_course_summary = {}
	_prepared_positions = {}
	_placement_awaited = false
	return proof


func _clear_configuration() -> void:
	_tree = null
	_bridge = null
	_scene = null
	_prepare = Callable()
	_preparation_policy = PreparationPolicy.IN_CORRIDOR
	_prepared_positions = {}


func _ready_or_error() -> Dictionary:
	if not is_ready():
		return _error("not_ready", "host is not READY: " + _state_name())
	var backend := _backend
	if backend == null:
		return _fail_ready("backend_missing", "production Jolt backend disappeared")
	if not backend.setup_error.is_empty():
		return _fail_ready("backend_failed", backend.setup_error)
	return {"ok": true}


func _fail_current(code: String, detail: String, operation_id: int) -> Dictionary:
	if not _operation_is_current(operation_id):
		return _interrupted()
	_cleanup_epoch()
	_clear_configuration()
	_operation = Operation.NONE
	_state = State.FAILED
	_last_error = detail
	return _error(code, detail)


func _fail_ready(code: String, detail: String) -> Dictionary:
	_cleanup_epoch()
	_clear_configuration()
	_operation = Operation.NONE
	_state = State.FAILED
	_last_error = detail
	return _error(code, detail)


func _operation_is_current(operation_id: int) -> bool:
	return operation_id == _operation_id and _operation != Operation.NONE \
		and _state in [State.SETTING_UP, State.RESETTING]


func _interrupted() -> Dictionary:
	return _error("interrupted", "host operation was cancelled by shutdown")


func _ownership_is_current() -> bool:
	return _simulation != null and _backend != null \
		and _bridge != null and _bridge.simulation == _simulation \
		and _simulation.jolt_backend == _backend \
		and _backend.owner_simulation() == _simulation


func _backend_is_attached() -> bool:
	return _ownership_is_current()


func _backend_body_count() -> int:
	if not _backend_is_attached():
		return 0
	return _backend.bodies.size()


func _state_name() -> String:
	return State.keys()[int(_state)]


static func _transform_values(p_transform: Transform3D) -> Array:
	return [p_transform.basis.x.x, p_transform.basis.x.y, p_transform.basis.x.z,
		p_transform.basis.y.x, p_transform.basis.y.y, p_transform.basis.y.z,
		p_transform.basis.z.x, p_transform.basis.z.y, p_transform.basis.z.z,
		p_transform.origin.x, p_transform.origin.y, p_transform.origin.z]


static func _finite_transform(p_transform: Transform3D) -> bool:
	for value in _transform_values(p_transform):
		if not is_finite(float(value)):
			return false
	return true


func _error(code: String, detail: String) -> Dictionary:
	return {"ok": false, "error": code, "detail": detail, "state": _state_name()}
