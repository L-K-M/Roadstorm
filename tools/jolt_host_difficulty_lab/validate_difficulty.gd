extends "res://tools/jolt_training_host_lab/validate_jolt_training_host.gd"
## Development lab: host difficulty selection must be explicit and atomic.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var host := Host.new()
	var method_args := {}
	for method in host.get_method_list():
		if str(method.name) in ["setup", "start_setup", "reset", "start_reset"]:
			method_args[str(method.name)] = method.args.size()
	check(int(method_args.get("setup", 0)) >= 6, "setup accepts optional difficulty")
	check(int(method_args.get("start_setup", 0)) >= 6, "start_setup accepts optional difficulty")
	check(int(method_args.get("reset", 0)) >= 2, "reset accepts optional difficulty")
	check(int(method_args.get("start_reset", 0)) >= 2, "start_reset accepts optional difficulty")
	if failures.size() > 0:
		_finish()
		return
	var course := _build_course()
	check(bool(course.get("ok", false)), "build real Riviera course")
	if not course.get("ok", false):
		_finish()
		return
	var configured := _configure_bridge(course["scene"].progress)
	check(bool(configured.get("ok", false)), "configure bridge")
	if not configured.get("ok", false):
		_finish()
		return
	var bridge: RaceTrainingBridge = configured["bridge"]
	var before := bridge.state_digest()
	var invalid_setup: Dictionary = host.call("start_setup", self, bridge, course["scene"], SEED, Callable(), "invalid")
	check(invalid_setup.get("error", "") == "invalid_difficulty", "invalid setup difficulty refused")
	var invalid_setup_awaited: Dictionary = await host.call("setup", self, bridge, course["scene"], SEED, Callable(), "invalid")
	check(invalid_setup_awaited.get("error", "") == "invalid_difficulty", "awaiting setup also refuses invalid difficulty")
	check(bridge.state_digest() == before and bridge.simulation.jolt_backend == null, "invalid setup leaves caller untouched")
	var setup: Dictionary = await host.call("setup", self, bridge, course["scene"], SEED, Callable(), "rookie")
	check(setup.get("ok", false) and int(setup.get("body_count", 0)) == 8, "rookie setup succeeds with eight Jolt bodies")
	if not setup.get("ok", false):
		host.shutdown()
		_finish()
		return
	check(bridge.simulation.difficulty == "rookie", "setup applies rookie difficulty")
	var snapshot := host.snapshot()
	var invalid_reset: Dictionary = host.call("start_reset", SEED, "invalid")
	var preserved := host.snapshot()
	check(invalid_reset.get("error", "") == "invalid_difficulty", "invalid reset difficulty refused")
	var invalid_reset_awaited: Dictionary = await host.call("reset", SEED, "invalid")
	check(invalid_reset_awaited.get("error", "") == "invalid_difficulty", "awaiting reset also refuses invalid difficulty")
	check(host.is_ready() and preserved == snapshot and host.snapshot() == snapshot, "invalid reset preserves generation, state and bodies")
	var expert: Dictionary = await host.call("reset", SEED, "expert")
	check(expert.get("ok", false) and int(expert.get("body_count", 0)) == 8, "expert reset succeeds with eight bodies")
	check(bridge.simulation.difficulty == "expert" and host.snapshot().get("logical_ticks", -1) == 0, "expert reset changes difficulty with zero ticks")
	var decision := host.decide(ACTION)
	check(decision.get("ok", false) and decision.get("consumed_ticks", -1) == 12, "expert decision uses twelve ticks")
	var default_reset: Dictionary = await host.call("reset", SEED)
	check(default_reset.get("ok", false) and bridge.simulation.difficulty == "expert", "omitted difficulty retains current difficulty")
	var racer: Dictionary = await host.call("reset", SEED, "racer")
	check(racer.get("ok", false) and bridge.simulation.difficulty == "racer", "reset accepts racer difficulty")
	var rookie: Dictionary = await host.call("reset", SEED, "rookie")
	check(rookie.get("ok", false) and bridge.simulation.difficulty == "rookie", "subsequent reset changes difficulty back to rookie")
	host.shutdown()
	await process_frame
	check(_no_host_nodes(), "shutdown releases host nodes")
	_finish()
