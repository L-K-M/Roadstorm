extends "res://tools/race_motion_tick_lab/race_motion_tick_lab.gd"

class LateFailingProbe extends CarContactWorldProbe:
	var delegate: CarContactWorldProbe
	var fail_at := 1
	var calls := 0

	func cast_hull(participant_id: String, hull_size_m: Vector3, from: Transform3D, motion_m: Vector3) -> CarContactWorldProbe.WorldHit:
		calls += 1
		if calls == fail_at:
			return null
		return delegate.cast_hull(participant_id, hull_size_m, from, motion_m)

class DisruptingProbe extends CarContactWorldProbe:
	var delegate: CarContactWorldProbe
	var disrupt_at := 1
	var body: CharacterBody3D
	var calls := 0

	func cast_hull(participant_id: String, hull_size_m: Vector3, from: Transform3D, motion_m: Vector3) -> CarContactWorldProbe.WorldHit:
		calls += 1
		if calls == disrupt_at:
			body.global_transform = Transform3D(body.global_transform.basis, body.global_transform.origin + Vector3(0.25, 0.0, 0.0))
		return delegate.cast_hull(participant_id, hull_size_m, from, motion_m)

var observations := {}

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _run_case("multi_pair")
	await _run_case("mixed_chain")
	await _run_case("saturated_chain")
	await _run_case("replay")
	await _run_case("refusal")
	await _run_case("trace_guards")
	await _run_case("commit_rollback")
	await _run_case("default_disabled")
	print("RESPONSE_OPERATION_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.response_operation_probe.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cases": 8, "checks": checks, "failed": failures,
		"pass": failures == 0, "observations": observations,
	}))
	get_tree().quit(1 if failures > 0 else 0)

func _run_case(id: String) -> void:
	case_id = id
	_case_measurements = {}
	var before := failures
	match id:
		"multi_pair":
			_multi_pair()
		"mixed_chain":
			_mixed_chain()
		"saturated_chain":
			_saturated_chain()
		"replay":
			await _replay()
		"refusal":
			_refusal()
		"trace_guards":
			_trace_guards()
		"commit_rollback":
			_commit_rollback()
		"default_disabled":
			_default_disabled()
	if is_instance_valid(current_world):
		current_world.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame
	print("RESPONSE_OPERATION_CASE " + JSON.stringify({
		"id": id, "failed": failures - before, "measurements": _case_measurements,
	}))

func _witness_config() -> CarCarResolver.Config:
	var config := CarCarResolver.Config.new()
	config.capture_response_witnesses = true
	return config

func _tick_with_config(inputs: Array, config: CarCarResolver.Config, probe: CarContactWorldProbe = null) -> RaceMotionTick.Result:
	config.capture_response_witnesses = true
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	return RaceMotionTick.new(_config(), config).tick(typed, 7, probe)

func _multi_pair() -> void:
	var world := _world()
	var inputs := _head_on(world)
	var other := _head_on(world)
	for input in other:
		input.id = input.id.replace("car.", "other.")
		input.body.position.z += 12.0
		input.tick_start_transform = input.body.global_transform
		input.proposed_transform = Transform3D(input.proposed_transform.basis, input.proposed_transform.origin + Vector3(0.0, 0.0, 12.0))
		inputs.append(input)
	var result := _tick_with_config(inputs, CarCarResolver.Config.new())
	_check_committed(result, inputs)
	check(result.pair_witnesses.size() == 2, "two real-Jolt pairs committed")
	_check_trace(result)
	var attributed := 0
	var identities := {}
	for operation in result.response_witnesses:
		if not operation.attributed:
			continue
		attributed += 1
		var key := operation.id_a + "|" + operation.id_b
		check(operation.samples.size() == 2, "pair operation has both participant samples")
		check(operation.samples[0].car_id == operation.id_a and operation.samples[1].car_id == operation.id_b,
			"pair sample identity is canonical")
		check(operation.committed and operation.tick_index == 7, "operation published only as committed")
		check(operation.kind == "normal" or operation.kind == "tangent", "operation is an actual pair impulse")
		identities[key] = true
	check(attributed > 0 and identities.size() == 2, "both pair identities have operation evidence")
	observations["multi_pair"] = _trace_observation(result)

func _mixed_chain() -> void:
	var world := _world()
	_wall(world, Vector3(2.5, Y, 0.0), Vector3(1.0, 3.0, 30.0))
	var inputs: Array[RaceMotionTick.CarInput] = []
	for index in range(4):
		var x := -3.9 * float(index)
		inputs.append(_car(world, "car.%02d" % index, Vector3(x, Y, 0.0), PI * 0.5,
			Vector3(x + 1.0, Y, 0.0), Vector3(24.0, 0.0, 0.0), 1200.0 + float(index) * 50.0))
	var result := _tick_with_config(inputs, CarCarResolver.Config.new())
	_check_committed(result, inputs)
	_check_trace(result)
	check(result.pair_witnesses.size() >= 2 and not result.wall_witnesses.is_empty(), "mixed pair and wall committed")
	var wall_ops := 0
	for operation in result.response_witnesses:
		if operation.kind == "wall":
			wall_ops += 1
			check(not operation.attributed and operation.contact_index == -1, "wall operation is explicitly unattributed")
			check(operation.id_a.is_empty() and operation.id_b.is_empty(), "wall operation has no invented pair identity")
	check(wall_ops > 0, "actual wall velocity mutation is recorded")
	observations["mixed_chain"] = _trace_observation(result)

func _saturated_chain() -> void:
	var world := _world()
	_wall(world, Vector3(-1.4, Y, 0.0), Vector3(1.0, 3.0, 30.0))
	var inputs: Array[RaceMotionTick.CarInput] = []
	for index in range(4):
		var x := -4.0 - 3.9 * float(index)
		inputs.append(_car(world, "car.%02d" % index, Vector3(x, Y, 0.0), PI * 0.5,
			Vector3(x + 1.0, Y, 0.0), Vector3(24.0, 0.0, 0.0), 1200.0 + float(index) * 50.0))
	var config := CarCarResolver.Config.new()
	config.max_response_iterations = 1
	config.restitution = 0.0
	config.friction = 0.0
	config.max_delta_v_per_iteration_m_s = 1.0
	var result := _tick_with_config(inputs, config)
	_check_committed(result, inputs)
	_check_trace(result)
	check(result.resolver_result.fallback_mode == CarCarResolver.FALLBACK_PLASTIC, "saturated fallback exercised")
	var plastic := 0
	var wall := 0
	for operation in result.response_witnesses:
		if operation.kind == "plastic":
			plastic += 1
		if operation.kind == "wall":
			wall += 1
	check(plastic > 0 and wall > 0, "plastic pair and unattributed wall operations both recorded")
	observations["saturated_chain"] = _trace_observation(result)

func _replay() -> void:
	var world_a := _world()
	var inputs_a := _head_on(world_a)
	var result_a := _tick_with_config(inputs_a, CarCarResolver.Config.new())
	await _check_world_release(world_a)
	var world_b := _world()
	var inputs_b := _head_on(world_b)
	inputs_b.reverse()
	var result_b := _tick_with_config(inputs_b, CarCarResolver.Config.new())
	_check_committed(result_a, inputs_a)
	_check_committed(result_b, inputs_b)
	_check_trace(result_a)
	_check_trace(result_b)
	check(result_a.resolver_result.digest() == result_b.resolver_result.digest(), "legacy resolver digest unchanged by replay")
	check(result_a.response_witness_digest == result_b.response_witness_digest, "ordered witness replay is bit-identical")
	check(JSON.stringify(_fingerprint(result_a)) == JSON.stringify(_fingerprint(result_b)), "legacy committed trace replay identical")
	observations["replay"] = {
		"legacy_digest": result_a.resolver_result.digest(),
		"witness_digest": result_a.response_witness_digest,
		"operations": result_a.response_witnesses.size(),
	}

func _refusal() -> void:
	var world := _world()
	var inputs := _head_on(world)
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var result := _tick_with_config(inputs, CarCarResolver.Config.new(), FailingProbe.new())
	check(not result.ok and result.status == RaceMotionTick.Status.REFUSED_PROBE, "real-Jolt setup with failed probe refuses")
	check(result.response_witnesses.is_empty() and result.response_witness_digest.is_empty(), "refusal publishes no response witnesses")
	_check_unchanged(inputs, starts)
	check(inputs[0].body.collision_mask == 0 and inputs[1].body.collision_mask == 0, "refusal restores masks")
	observations["refusal"] = {"status": result.status, "witnesses": result.response_witnesses.size()}

func _trace_guards() -> void:
	var world := _world()
	var inputs := _head_on(world)
	var baseline := _tick_with_config(inputs, CarCarResolver.Config.new())
	check(baseline.ok and baseline.probe_calls > 0, "baseline probe count available")
	await _check_world_release(world)
	world = _world()
	inputs = _head_on(world)
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	var delegate := RaceMotionProbe.new()
	delegate.configure(typed, _config())
	var failing := LateFailingProbe.new()
	failing.delegate = delegate
	failing.fail_at = baseline.probe_calls
	var result := RaceMotionTick.new(_config(), _witness_config()).tick(typed, 7, failing)
	check(not result.ok and result.status == RaceMotionTick.Status.REFUSED_PROBE, "late probe failure refuses resolved tick")
	check(result.resolver_result.response_trace.operations.is_empty(), "refusal clears uncommitted resolver operations")
	check(not result.resolver_result.response_trace.complete, "refused resolver trace is marked incomplete")
	check(result.response_witnesses.is_empty() and result.response_witness_digest.is_empty(), "resolved-but-refused tick publishes no witnesses")
	_check_unchanged(inputs, starts)
	var trace := CarCarResolver.ResponseTrace.new()
	var operation := CarCarResolver.ResponseOperation.new()
	for index in range(CarCarResolver.MAX_RESPONSE_OPERATIONS):
		trace.operations.append(operation)
	check(not trace.record(CarCarResolver.ResponseOperation.new()), "operation bound refuses overflow")
	check(not trace.complete and not trace.validation_error([]).is_empty(), "overflow trace fails closed")
	var tampered := CarCarResolver.ResponseTrace.new()
	tampered.operations = baseline.response_witnesses.duplicate()
	var original_digest := tampered.digest()
	tampered.operations[0].samples[0].pre_velocity_world_m_s.x += 1.0
	check(not tampered.validation_error(baseline.resolver_result.outcomes).is_empty(), "tampered operation chain fails closed")
	check(tampered.digest() != original_digest, "witness digest detects tampering")
	tampered.operations[0].samples[0].pre_velocity_world_m_s.x -= 1.0
	check(tampered.validation_error(baseline.resolver_result.outcomes).is_empty(), "metadata controls start from a valid trace")
	var metadata := baseline.response_witnesses[0]
	var saved_point := metadata.point_world
	metadata.point_world.x = INF
	check(not tampered.validation_error(baseline.resolver_result.outcomes).is_empty(), "nonfinite point metadata fails closed")
	metadata.point_world = saved_point
	var saved_impulse := metadata.impulse_n_s
	metadata.impulse_n_s = NAN
	check(not tampered.validation_error(baseline.resolver_result.outcomes).is_empty(), "nonfinite impulse metadata fails closed")
	metadata.impulse_n_s = saved_impulse
	var saved_stage := metadata.stage
	metadata.stage = "unknown"
	check(not tampered.validation_error(baseline.resolver_result.outcomes).is_empty(), "unknown stage fails closed")
	metadata.stage = saved_stage
	var saved_kind := metadata.kind
	metadata.kind = "unknown"
	check(not tampered.validation_error(baseline.resolver_result.outcomes).is_empty(), "unknown kind fails closed")
	metadata.kind = saved_kind
	var synthetic := RaceMotionTick.Result.new()
	synthetic.resolver_result = CarCarResolver.Result.new()
	synthetic.resolver_result.response_trace = CarCarResolver.ResponseTrace.new()
	var synthetic_trace := synthetic.resolver_result.response_trace
	synthetic_trace.operations.append(metadata)
	synthetic.response_witnesses.append(metadata)
	synthetic.response_witness_digest = "preexisting"
	synthetic.refuse(RaceMotionTick.Status.FAILED_COMMIT, "negative control")
	check(synthetic.response_witnesses.is_empty() and synthetic.response_witness_digest.is_empty(), "refusal clears preexisting published witnesses")
	check(synthetic_trace.operations.is_empty() and not synthetic_trace.complete, "refusal clears and invalidates aliased resolver trace")
	observations["trace_guards"] = {"late_probe_calls": failing.calls, "bound": CarCarResolver.MAX_RESPONSE_OPERATIONS}

func _commit_rollback() -> void:
	check(int(RaceMotionTick.Status.FAILED_COMMIT) == 6, "failed commit telemetry status remains 6")
	var world := _world()
	var inputs := _head_on(world)
	var baseline := _tick_with_config(inputs, CarCarResolver.Config.new())
	check(baseline.ok and baseline.probe_calls > 0, "rollback baseline probe count available")
	await _check_world_release(world)
	world = _world()
	inputs = _head_on(world)
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	var delegate := RaceMotionProbe.new()
	delegate.configure(typed, _config())
	var disrupting := DisruptingProbe.new()
	disrupting.delegate = delegate
	disrupting.disrupt_at = baseline.probe_calls
	disrupting.body = inputs[1].body
	var result := RaceMotionTick.new(_config(), _witness_config()).tick(typed, 7, disrupting)
	check(not result.ok and result.status == RaceMotionTick.Status.FAILED_COMMIT, "stale post-resolve pose refuses commit")
	check(result.rolled_back, "failed commit reports rollback")
	check(result.response_witnesses.is_empty() and result.response_witness_digest.is_empty(), "rollback publishes no witnesses")
	check(result.resolver_result.response_trace.operations.is_empty() and not result.resolver_result.response_trace.complete,
		"rollback clears and invalidates resolver trace")
	_check_unchanged(inputs, starts)
	check(inputs[0].body.collision_mask == 0 and inputs[1].body.collision_mask == 0, "rollback restores engine masks")
	observations["commit_rollback"] = {"status": result.status, "rolled_back": result.rolled_back, "witnesses": result.response_witnesses.size()}

func _default_disabled() -> void:
	var world := _world()
	var inputs := _head_on(world)
	var result := _tick(inputs)
	check(result.ok, "existing default caller commits without capture")
	check(result.response_witnesses.is_empty(), "default caller receives no response operations")
	check(result.response_witness_digest.is_empty(), "disabled capture publishes no witness digest")
	check(result.resolver_result.response_trace == null, "default resolver does not allocate a response trace")
	check(result.resolver_result.digest() == "3c43e01ed9922ce9a94def4e1104930f77a948dd6b7ae17c8caee29837804b3b",
		"default legacy digest remains baseline")
	observations["default_disabled"] = {"trace_allocated": result.resolver_result.response_trace != null,
		"witness_digest": result.response_witness_digest, "digest": result.resolver_result.digest()}

func _check_committed(result: RaceMotionTick.Result, inputs: Array) -> void:
	check(result.ok and result.status == RaceMotionTick.Status.COMMITTED, "tick committed: %s" % result.reason)
	check(result.cars.size() == inputs.size(), "all participants committed")

func _check_trace(result: RaceMotionTick.Result) -> void:
	check(result.resolver_result.response_trace == null, "successful tick detaches the uncommitted resolver trace")
	var trace := CarCarResolver.ResponseTrace.new()
	trace.operations = result.response_witnesses
	var error := trace.validation_error(result.resolver_result.outcomes)
	check(error.is_empty(), "committed operation chain is complete and continuous: " + error)
	check(result.response_witness_digest == trace.digest(), "committed digest covers every operation")
	for operation in result.response_witnesses:
		check(operation.committed and operation.tick_index == result.tick_index, "every published operation is committed at this tick")
		var changed := false
		for sample in operation.samples:
			changed = changed or sample.pre_velocity_world_m_s != sample.post_velocity_world_m_s
		check(changed, "no-op velocity operations are omitted")

func _trace_observation(result: RaceMotionTick.Result) -> Dictionary:
	var kinds := {}
	var unattributed := 0
	for operation in result.response_witnesses:
		kinds[operation.kind] = int(kinds.get(operation.kind, 0)) + 1
		if not operation.attributed:
			unattributed += 1
	return {
		"legacy_digest": result.resolver_result.digest(),
		"witness_digest": result.response_witness_digest,
		"operations": result.response_witnesses.size(), "kinds": kinds,
		"unattributed": unattributed,
		"cars": _fingerprint(result)[0],
	}
