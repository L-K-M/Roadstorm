extends SceneTree

const Probe := preload("res://tools/jolt_bridge_probe/jolt_bridge_probe.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var probe := Probe.create(self)
	var setup: Dictionary = await probe.setup()
	if not bool(setup.get("ok", false)):
		printerr("ATTACHED_RESET_SETUP_FAIL ", setup)
		probe.shutdown()
		quit(2)
		return
	var before := probe.snapshot()
	var options_before := probe.bridge.base_options.duplicate(true)
	var previous_simulation = probe.bridge.simulation
	var previous_backend = previous_simulation.jolt_backend
	var result: Dictionary = probe.bridge.reset(0, "expert")
	var preserved: bool = probe.bridge.simulation == previous_simulation and previous_simulation.jolt_backend == previous_backend
	var unchanged := false
	if preserved:
		var after := probe.snapshot()
		unchanged = before.state_digest == after.state_digest and before.bodies == after.bodies and options_before == probe.bridge.base_options
	var passed: bool = not bool(result.get("ok", true)) and str(result.get("error", "")) == "jolt_backend_attached" and preserved and unchanged
	print("ATTACHED_RESET_SUMMARY ", JSON.stringify({"pass": passed, "refused": not bool(result.get("ok", true)), "code": result.get("error", ""), "preserved": preserved, "unchanged": unchanged}))
	if not preserved:
		previous_backend.shutdown()
	probe.shutdown()
	await process_frame
	quit(0 if passed else 1)
