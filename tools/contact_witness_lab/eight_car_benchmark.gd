extends "res://tools/race_motion_tick_lab/race_motion_tick_lab.gd"

const TICKS := 1000

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _benchmark("wall_chain")
	await _benchmark("cross_pile")
	get_tree().quit(0)

func _benchmark(id: String) -> void:
	case_id = id
	current_world = _world()
	var inputs: Array[RaceMotionTick.CarInput] = []
	if id == "wall_chain":
		_wall(current_world, Vector3(2.5, Y, 0.0), Vector3(1.0, 3.0, 30.0))
		for index in range(8):
			var x := -3.9 * float(index)
			inputs.append(_car(current_world, "car.%02d" % index, Vector3(x, Y, 0.0), PI * 0.5,
				Vector3(x + 1.0, Y, 0.0), Vector3(24.0, 0.0, 0.0), 1200.0 + float(index) * 50.0))
	else:
		for index in range(4):
			var x := -3.0 + float(index) * 2.0
			inputs.append(_car(current_world, "ew.%02d" % index, Vector3(x, Y, -0.8), PI * 0.5,
				Vector3(x + (0.8 if index < 2 else -0.8), Y, -0.8),
				Vector3(18.0 if index < 2 else -18.0, 0.0, 0.0)))
		for index in range(4):
			var z := -3.0 + float(index) * 2.0
			inputs.append(_car(current_world, "ns.%02d" % index, Vector3(0.8, Y, z), 0.0,
				Vector3(0.8, Y, z + (0.8 if index < 2 else -0.8)),
				Vector3(0.0, 0.0, -18.0 if index < 2 else 18.0)))
	var starts := []
	for input in inputs:
		starts.append(input.body.global_transform)
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	var config := CarCarResolver.Config.new()
	var capture := "--capture=1" in OS.get_cmdline_user_args()
	if capture:
		config.set("capture_response_witnesses", true)
	var coordinator := RaceMotionTick.new(_config(), config)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var samples := PackedInt64Array()
	var result: RaceMotionTick.Result
	var digest := ""
	for iteration in range(TICKS + 20):
		for index in range(inputs.size()):
			inputs[index].body.global_transform = starts[index]
			inputs[index].body.collision_mask = 0
		var start_us := Time.get_ticks_usec()
		result = coordinator.tick(typed, iteration)
		var elapsed := Time.get_ticks_usec() - start_us
		if not result.ok:
			printerr("benchmark tick refused: " + result.reason)
			get_tree().quit(1)
			return
		var witness_digest = result.get("response_witness_digest")
		var witnesses = result.get("response_witnesses")
		var resolver_trace = result.resolver_result.get("response_trace")
		if capture:
			if witnesses == null or witnesses.is_empty() or witness_digest == null or witness_digest.is_empty():
				printerr("benchmark capture flag did not produce committed evidence")
				get_tree().quit(1)
				return
		elif resolver_trace != null or (witness_digest != null and not witness_digest.is_empty()):
			printerr("benchmark default capture allocated or published evidence")
			get_tree().quit(1)
			return
		if iteration >= 20:
			samples.append(elapsed)
		if iteration == 20:
			digest = result.resolver_result.digest()
		elif iteration > 20 and result.resolver_result.digest() != digest:
			printerr("benchmark digest changed between reset ticks")
			get_tree().quit(1)
			return
	print("EIGHT_CAR_BENCHMARK " + JSON.stringify({
		"schema": "roadstorm.eight_car_tick_benchmark.v1",
		"case": id, "engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"ticks": TICKS, "warmup": 20, "capture_requested": capture, "digest": digest,
		"samples_us": samples,
	}))
	current_world.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
