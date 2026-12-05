extends "res://tools/jolt_training_host_lab/validate_jolt_training_host.gd"
## Real-Jolt checks of explicitly enabled off-line ego preparation only.
const Eval := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const OFFLINE_POLICY := 1
var _dynamic_extra := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _prepare_at(bridge: RaceTrainingBridge, station: float, side: float, extra: float, foreign: bool) -> Dictionary:
	Eval._arrange_traffic(bridge, 1101, "slower_lead")
	var id := bridge.training_id
	if foreign:
		var others := bridge.simulation.cars.keys()
		others.erase(id)
		others.sort()
		id = str(others[0])
	var half_width := (float(bridge.simulation._frame_at(station)["width_m"]) - 1.8) * 0.5 - 0.5
	Eval._place_participant(bridge, id, station, station, side * (half_width + extra), 22.0)
	return {"ok": true}


func _prepare_dynamic(bridge: RaceTrainingBridge) -> Dictionary:
	return _prepare_at(bridge, 420.0, 1.0, _dynamic_extra, false)


func _run() -> void:
	var probe := Host.new()
	var setup_args := 0
	var reset_args := 0
	for method in probe.get_method_list():
		if str(method.name) == "setup":
			setup_args = method.args.size()
		if str(method.name) == "reset":
			reset_args = method.args.size()
	check(setup_args >= 7, "host setup exposes explicit off-line preparation policy")
	check(reset_args >= 3, "host reset can explicitly switch preparation policy")
	if failures.size() > 0:
		_finish()
		return
	var course := _build_course()
	check(course.get("ok", false), "build Riviera course")
	if not course.get("ok", false):
		_finish()
		return
	var cases := []
	for station in [180.0, 420.0, 650.0]:
		for side in [-1.0, 1.0]:
			var configured := _configure_bridge(course["scene"].progress)
			check(configured.get("ok", false), "configure eight-car bridge")
			if not configured.get("ok", false):
				continue
			var bridge: RaceTrainingBridge = configured["bridge"]
			var host := Host.new()
			var callback := Callable(self, "_prepare_at").bind(station, side, 0.8, false)
			var result: Dictionary = await host.call("setup", self, bridge, course["scene"], 1101, callback, "racer", OFFLINE_POLICY)
			check(result.get("ok", false) and int(result.get("body_count", 0)) == 8, "opt-in off-line setup: %s/%s %s" % [station, side, result.get("error", "")])
			if result.get("ok", false):
				var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
				var backend: RaceJoltBackend = bridge.simulation.jolt_backend
				var position: Vector3 = backend.body_for(bridge.training_id).body.global_position
				var expected := backend._route_transform(runtime.station_m, runtime.lateral_m, backend._route_heading(runtime.station_m)).origin
				var planar_error := Vector2(position.x - expected.x, position.z - expected.z).length()
				check(planar_error <= 0.01, "off-line body matches requested planar anchor")
				var before := host.snapshot()
				await physics_frame
				check(host.snapshot().get("state_digest") == before.get("state_digest"), "idle off-line state remains frozen")
				var decision := host.decide(ACTION)
				check(decision.get("ok", false) and int(decision.get("consumed_ticks", -1)) == 12, "off-line decision completes twelve ticks")
				cases.append({"station": station, "side": side, "planar_error": planar_error, "after_lateral": runtime.lateral_m})
				if station == 420.0 and side == 1.0:
					var repeated: Dictionary = await host.reset(1101, "racer")
					check(repeated.get("ok", false) and int(repeated.get("body_count", 0)) == 8, "reset retains the opt-in policy and callback")
					if repeated.get("ok", false):
						var rebuilt: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
						var half := (float(bridge.simulation._frame_at(station)["width_m"]) - 1.8) * 0.5 - 0.5
						check(absf(rebuilt.lateral_m - (half + 0.8)) < 1.0e-6, "reset restores prescribed off-line lateral")
						var new_backend: RaceJoltBackend = bridge.simulation.jolt_backend
						var public_arg_count := -1
						for method in new_backend.get_method_list():
							if str(method.name) == "place_on_route":
								public_arg_count = method.args.size()
						check(public_arg_count == 3, "public recovery exposes no unclamped mode")
						var relocation_error := new_backend.place_on_route(bridge.training_id, station, half + 0.8)
						var clamped := bridge.simulation._road_lateral(station, half + 0.8)
						var anchor := new_backend._route_transform(station, clamped, new_backend._route_heading(station)).origin
						var actual_position := new_backend.body_for(bridge.training_id).body.global_position
						var clamped_error := Vector2(actual_position.x - anchor.x, actual_position.z - anchor.z).length()
						check(relocation_error.is_empty() and clamped_error <= 0.01, "public recovery still clamps the off-line request")
			host.shutdown()
			await process_frame
	for spec in [
		{"policy": 0, "extra": 0.8, "foreign": false, "expected": "preparation_outside_corridor"},
		{"policy": OFFLINE_POLICY, "extra": 0.6, "foreign": false, "expected": "preparation_outside_corridor"},
		{"policy": OFFLINE_POLICY, "extra": 1.0, "foreign": false, "expected": "preparation_outside_corridor"},
		{"policy": OFFLINE_POLICY, "extra": 0.8, "foreign": true, "expected": "preparation_outside_corridor"},
		{"policy": OFFLINE_POLICY, "extra": 0.0, "foreign": false, "expected": "preparation_offline_required"},
	]:
		var configured := _configure_bridge(course["scene"].progress)
		var bridge: RaceTrainingBridge = configured["bridge"]
		var host := Host.new()
		var callback := Callable(self, "_prepare_at").bind(420.0, 1.0, float(spec.extra), bool(spec.foreign))
		var result: Dictionary = await host.call("setup", self, bridge, course["scene"], 1101, callback, "racer", int(spec.policy))
		check(result.get("error", "") == spec.expected, "invalid off-line policy or placement refused: " + str(spec))
		check(bridge.simulation.jolt_backend == null, "refusal leaves no backend attached")
		host.shutdown()
	var dynamic_config := _configure_bridge(course["scene"].progress)
	var dynamic_bridge: RaceTrainingBridge = dynamic_config["bridge"]
	var dynamic_host := Host.new()
	_dynamic_extra = 0.0
	var initial: Dictionary = await dynamic_host.call("setup", self, dynamic_bridge, course["scene"], 1101, Callable(self, "_prepare_dynamic"), "racer", 0)
	check(initial.get("ok", false), "strict policy accepts in-corridor preparation")
	if initial.get("ok", false):
		_dynamic_extra = 0.8
		var switched: Dictionary = await dynamic_host.call("reset", 1101, "racer", OFFLINE_POLICY)
		check(switched.get("ok", false), "reset can switch to off-line policy")
		if switched.get("ok", false):
			var preserved := dynamic_host.snapshot()
			var bad_switch: Dictionary = dynamic_host.call("start_reset", 1101, "racer", 999)
			check(bad_switch.get("error", "") == "invalid_preparation_policy" and dynamic_host.snapshot() == preserved, "invalid policy switch leaves READY generation unchanged")
			var retained: Dictionary = await dynamic_host.call("reset", 1101, "racer")
			check(retained.get("ok", false), "omitted reset policy retains off-line mode")
			_dynamic_extra = 0.0
			var back: Dictionary = await dynamic_host.call("reset", 1101, "racer", 0)
			check(back.get("ok", false), "reset can return to strict policy")
	dynamic_host.shutdown()
	await process_frame
	var configured := _configure_bridge(course["scene"].progress)
	var host := Host.new()
	var missing: Dictionary = host.call("start_setup", self, configured["bridge"], course["scene"], 1101, Callable(), "racer", OFFLINE_POLICY)
	check(missing.get("error", "") == "preparation_required", "off-line policy requires a preparation callback")
	var invalid: Dictionary = host.call("start_setup", self, configured["bridge"], course["scene"], 1101, Callable(), "racer", 999)
	check(invalid.get("error", "") == "invalid_preparation_policy", "unknown policy is refused")
	var keep_on_setup: Dictionary = host.call("start_setup", self, configured["bridge"], course["scene"], 1101, Callable(), "racer", 2)
	check(keep_on_setup.get("error", "") == "invalid_preparation_policy", "retain-current is only valid on reset")
	check(host.status().get("state", "") == "EMPTY" and configured["bridge"].simulation.jolt_backend == null, "invalid policy leaves host and bridge untouched")
	host.shutdown()
	await process_frame
	var plain_config := _configure_bridge(course["scene"].progress)
	var plain_bridge: RaceTrainingBridge = plain_config["bridge"]
	var plain_host := Host.new()
	var plain_setup := await plain_host.setup(self, plain_bridge, course["scene"], 1101)
	check(plain_setup.get("ok", false), "legacy setup without preparation succeeds")
	if plain_setup.get("ok", false):
		var before_switch := plain_host.snapshot()
		var refused_switch: Dictionary = plain_host.call("start_reset", 1101, "racer", OFFLINE_POLICY)
		check(refused_switch.get("error", "") == "preparation_required" and plain_host.snapshot() == before_switch, "off-line switch without callback refuses before teardown")
	plain_host.shutdown()
	await process_frame
	metrics["cases"] = cases
	metrics["training"] = false
	_finish()
