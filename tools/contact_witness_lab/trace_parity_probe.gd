extends "res://tools/race_motion_tick_lab/race_motion_tick_lab.gd"

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var records := []
	await _append_case(records, "multi_pair")
	await _append_case(records, "mixed_chain")
	await _append_case(records, "saturated_chain")
	await _append_case(records, "pair")
	print("TRACE_PARITY " + JSON.stringify({
		"schema": "roadstorm.contact_witness_trace_parity.v1",
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"records": records,
	}))
	get_tree().quit(0)

func _append_case(records: Array, id: String) -> void:
	case_id = id
	current_world = _world()
	var result: RaceMotionTick.Result
	match id:
		"multi_pair":
			var inputs := _head_on(current_world)
			var other := _head_on(current_world)
			for input in other:
				input.id = input.id.replace("car.", "other.")
				input.body.position.z += 12.0
				input.tick_start_transform = input.body.global_transform
				input.proposed_transform = Transform3D(input.proposed_transform.basis, input.proposed_transform.origin + Vector3(0.0, 0.0, 12.0))
				inputs.append(input)
			result = _tick_parity(inputs)
		"mixed_chain":
			_wall(current_world, Vector3(2.5, Y, 0.0), Vector3(1.0, 3.0, 30.0))
			var inputs: Array[RaceMotionTick.CarInput] = []
			for index in range(4):
				var x := -3.9 * float(index)
				inputs.append(_car(current_world, "car.%02d" % index, Vector3(x, Y, 0.0), PI * 0.5,
					Vector3(x + 1.0, Y, 0.0), Vector3(24.0, 0.0, 0.0)))
			result = _tick_parity(inputs)
		"saturated_chain":
			_wall(current_world, Vector3(-1.4, Y, 0.0), Vector3(1.0, 3.0, 30.0))
			var inputs: Array[RaceMotionTick.CarInput] = []
			for index in range(4):
				var x := -4.0 - 3.9 * float(index)
				inputs.append(_car(current_world, "car.%02d" % index, Vector3(x, Y, 0.0), PI * 0.5,
					Vector3(x + 1.0, Y, 0.0), Vector3(24.0, 0.0, 0.0), 1200.0 + float(index) * 50.0))
			var config := CarCarResolver.Config.new()
			config.max_response_iterations = 1
			config.restitution = 0.0
			config.friction = 0.0
			config.max_delta_v_per_iteration_m_s = 1.0
			result = _tick_parity(inputs, config)
		"pair":
			result = _tick_parity(_head_on(current_world))
	if not result.ok:
		printerr("parity case failed: " + result.reason)
	records.append({"id": id, "digest": result.resolver_result.digest(), "trace": _fingerprint(result)})
	current_world.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame

func _tick_parity(inputs: Array, config: CarCarResolver.Config = null) -> RaceMotionTick.Result:
	if config == null:
		config = CarCarResolver.Config.new()
	if "--capture=1" in OS.get_cmdline_user_args():
		config.set("capture_response_witnesses", true)
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	return RaceMotionTick.new(_config(), config).tick(typed, 1)
