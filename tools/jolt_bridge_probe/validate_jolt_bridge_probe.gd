extends SceneTree
## Positive proof and injected negative controls over real Jolt bodies.

const Probe := preload("res://tools/jolt_bridge_probe/jolt_bridge_probe.gd")
var checks := 0
var failures: Array[String] = []
var metrics: Dictionary = {}
var control := ""

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--control="):
			control = argument.trim_prefix("--control=")
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("JOLT_BRIDGE_FAIL ", label)

func _run() -> void:
	var probe := Probe.create(self)
	var setup: Dictionary = await probe.setup()
	check(bool(setup.get("ok", false)), "setup:" + str(setup.get("error", "")))
	if not bool(setup.get("ok", false)):
		probe.shutdown()
		_finish()
		return
	var sim := probe.bridge.simulation
	var backend := sim.jolt_backend
	check(probe.placement_awaited, "deferred body placement awaited before decision")
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "production Jolt project setting")
	check(is_equal_approx(sim.state.tick_rate_hz, 60.0), "60 Hz logical clock")
	check(backend.BACKEND_ID == "roadstorm.race_jolt.v1", "production backend identity")
	check(backend.bodies.size() == 8, "eight production Jolt hulls")
	check(not probe.host.is_physics_processing(), "automatic host ticking disabled")
	check(probe.course_summary.get("collision_body_count", 0) > 0, "baked course collision retained")
	check(probe.course_summary.get("digest", "").length() == 64, "baked course digest")
	metrics["course_digest"] = probe.course_summary["digest"]
	metrics["backend_id"] = backend.BACKEND_ID
	metrics["body_count"] = backend.bodies.size()

	var before := probe.snapshot()
	await probe.idle_physics_frames()
	var idle := probe.snapshot()
	check(idle.state_digest == before.state_digest, "idle physics frames do not advance logical state")
	check(idle.bodies == before.bodies, "idle physics frames do not move body transforms")

	var decision_before := probe.snapshot()
	var response: Dictionary = probe.decide()
	var response_snapshot := probe.snapshot()
	if control == "decision-extra-tick":
		# Deliberately violate the positive decision clock assertions after the
		# real bridge returns. The same checks below must reject this run.
		var injected: Dictionary = probe.bridge.simulation._step_tick({})
		check(bool(injected.get("ok", false)), "control injection succeeds:" + str(injected.get("error", "")))
	var decision_after := probe.snapshot()
	check(bool(response.get("ok", false)), "decision succeeds:" + str(response.get("detail", response.get("error", ""))))
	check(not bool(response.get("terminated", true)), "decision is nonterminal")
	check(int(response.get("consumed_ticks", -1)) == 12, "decision consumes exactly 12 logical ticks")
	check(int(decision_after.logical_ticks) - int(decision_before.logical_ticks) == 12, "observed logical clock delta is exactly 12")
	check(int(decision_after.race_ticks) - int(decision_before.race_ticks) == 12, "observed race clock delta is exactly 12")
	check(int(response.get("logical_ticks", -1)) == int(response_snapshot.logical_ticks), "response and observed logical clocks agree")
	check(int(response.get("elapsed_ticks", -1)) == 12, "bridge elapsed_ticks is 12")
	check(decision_after.bodies != decision_before.bodies, "committed decision moves production bodies")
	check(backend.last_result != null and int(backend.last_result.tick_index) == int(response_snapshot.race_ticks) - 1, "production motion result covers the last decision tick")
	check(sim.diagnostic.is_empty(), "simulation diagnostic is empty")
	metrics.merge({
		"consumed_ticks": response.get("consumed_ticks", -1),
		"logical_delta": int(decision_after.logical_ticks) - int(decision_before.logical_ticks),
		"race_delta": int(decision_after.race_ticks) - int(decision_before.race_ticks),
		"state_digest": decision_after.state_digest,
		"diagnostic": sim.diagnostic, "control": control,
	})

	await probe.idle_physics_frames(1)
	if control == "idle-extra-tick":
		# Inject at the real post-decision idle boundary checked below.
		var injected: Dictionary = probe.bridge.simulation._step_tick({})
		check(bool(injected.get("ok", false)), "control injection succeeds:" + str(injected.get("error", "")))
	await probe.idle_physics_frames(2)
	var final_snapshot := probe.snapshot()
	check(final_snapshot.state_digest == decision_after.state_digest, "post-decision idle physics frames do not advance logical state")
	check(final_snapshot.bodies == decision_after.bodies, "post-decision idle physics frames do not move body transforms")
	probe.shutdown()
	await process_frame
	_finish()

func _finish() -> void:
	print("JOLT_BRIDGE_SUMMARY ", JSON.stringify({"schema": "roadstorm.jolt_bridge_probe.validator.v1",
		"checks": checks, "failed": failures.size(), "pass": failures.is_empty(),
		"failures": failures, "metrics": metrics, "training": false, "parity_claim": false,
		"control": control, "deliberate_violation": not control.is_empty()}))
	quit(0 if failures.is_empty() else 1)
