extends SceneTree
## Positive full-host lifecycle proof plus controls on real production objects.

const Probe := preload("res://tools/jolt_bridge_reset_probe/jolt_bridge_reset_probe.gd")
const ACTION := [0.0, 1.0, -1.0, -1.0]
var checks := 0
var failures: Array[String] = []
var metrics: Dictionary = {}
var control := ""
var cleanup_reports: Array[Dictionary] = []

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--control="):
			control = argument.trim_prefix("--control=")
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("JOLT_RESET_FAIL ", label)

func _invalid_handles(proof: Dictionary) -> bool:
	for key in ["old_backend", "old_simulation", "old_host", "old_viewport", "old_world", "old_course"]:
		if proof.has(key) and proof[key] != null and proof[key].get_ref() != null:
			return false
	for key in proof["old_bodies"]:
		if proof["old_bodies"][key].get_ref() != null:
			return false
	return true

func _check_cleanup(proof: Dictionary, epoch: String) -> void:
	cleanup_reports.append({"epoch": epoch, "all_weak_refs_invalid": _invalid_handles(proof),
		"body_weak_refs": proof["old_bodies"].size()})
	check(_invalid_handles(proof), epoch + " real backend/simulation/world/course/all body references released")
	check(proof["old_bodies"].size() == 8, epoch + " cleanup examined eight real old bodies")
	# Check the actual tree as well as weak references, not merely exit status.
	var leftovers: Array[Node] = []
	for node in root.find_children("JoltBridgeResetProbe*", "", true, false):
		leftovers.append(node)
	for node in root.find_children("JoltRacer_*", "", true, false):
		leftovers.append(node)
	check(leftovers.is_empty(), epoch + " no old lab viewport/host/racer nodes remain in the real tree")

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
	check(probe.placement_awaited, "epoch 1 deferred body placement awaited before decision")
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "production Jolt project setting")
	check(backend.get_script().resource_path == "res://src/race/race_jolt_backend.gd", "production backend script identity")
	check(probe.bridge.get_script().resource_path == "res://src/learning/race_training_bridge.gd", "production bridge script identity")
	check(probe.host.get_world_3d().space != null, "actual Jolt world space is live")
	check(backend.BACKEND_ID == "roadstorm.race_jolt.v1", "production backend identity")
	check(backend.bodies.size() == 8, "eight actual production Jolt hulls")
	check(backend.owner_simulation() == sim, "backend belongs to current production simulation")
	check(not probe.host.is_physics_processing(), "automatic host ticking disabled")
	check(is_equal_approx(sim.state.tick_rate_hz, 60.0), "60 Hz logical clock")
	check(probe.course_summary.get("collision_body_count", 0) > 0, "baked course collision retained")
	check(probe.course_summary.get("digest", "").length() == 64, "baked course digest")
	metrics["course_digest"] = probe.course_summary["digest"]
	metrics["backend_id"] = backend.BACKEND_ID
	metrics["source_generation"] = 1
	var initial_one := probe.snapshot()
	check(initial_one.logical_ticks == 0 and initial_one.race_ticks == 0 and initial_one.episode_steps == 0, "epoch 1 starts with zero clocks")
	var decision_one: Dictionary = probe.decide()
	var after_one := probe.snapshot()
	check(bool(decision_one.get("ok", false)), "epoch 1 decision:" + str(decision_one.get("detail", decision_one.get("error", ""))))
	check(int(decision_one.get("consumed_ticks", -1)) == 12, "epoch 1 decision consumes 12 ticks")
	check(int(after_one.logical_ticks) - int(initial_one.logical_ticks) == 12, "epoch 1 logical clock delta is 12")
	check(int(after_one.race_ticks) - int(initial_one.race_ticks) == 12, "epoch 1 race clock delta is 12")
	check(after_one.bodies != initial_one.bodies, "epoch 1 decision moves actual bodies")
	check(backend.last_result != null and int(backend.last_result.tick_index) == int(after_one.race_ticks) - 1, "epoch 1 production result covers last tick")
	check(sim.diagnostic.is_empty(), "epoch 1 simulation diagnostic empty")
	metrics["epoch1_state_digest"] = after_one.state_digest

	# Release and rebuild everything. In particular, do not call bridge.reset()
	# on the old bridge and do not reinstall bodies on the old backend.
	var old_backend_ref: WeakRef = weakref(backend)
	var old_bridge_ref: WeakRef = weakref(probe.bridge)
	probe.retain_released_backend = control == "stale-retained-backend"
	var release_one := probe.release()
	check(probe.bridge == null and probe.host == null and probe.viewport == null, "reset lab cleared all old host references")
	backend = null
	sim = null
	await process_frame
	check(old_backend_ref.get_ref() == null or control == "stale-retained-backend", "old production backend destroyed by release")
	check(old_bridge_ref.get_ref() == null, "old production bridge destroyed by release")
	_check_cleanup(release_one, "epoch 1")
	old_bridge_ref = null
	old_backend_ref = null

	setup = await probe.setup()
	check(bool(setup.get("ok", false)), "same-seed full host rebuild:" + str(setup.get("error", "")))
	if not bool(setup.get("ok", false)):
		probe.shutdown()
		_finish()
		return
	sim = probe.bridge.simulation
	backend = sim.jolt_backend
	check(setup.get("generation", 0) == 2, "second actual host generation")
	check(backend.bodies.size() == 8, "epoch 2 has eight actual production Jolt hulls")
	check(backend.owner_simulation() == sim, "epoch 2 backend belongs to rebuilt production simulation")
	check(probe.placement_awaited, "epoch 2 deferred body placement awaited before comparison")
	check(probe.retained_old_backends.is_empty(), "reset retains no stale backend references")
	var initial_two := probe.snapshot()
	check(initial_two.state_digest == initial_one.state_digest, "full reset restores initial logical digest")
	check(initial_two.initial_digest == initial_one.initial_digest, "full reset restores same-seed initial capture digest")
	check(initial_two.observation == initial_one.observation, "full reset restores initial observation")
	check(initial_two.logical_ticks == 0 and initial_two.race_ticks == 0 and initial_two.episode_steps == 0, "epoch 2 starts with zero clocks")
	check(initial_two.bodies == initial_one.bodies, "full reset restores all eight actual initial body transforms")
	metrics["initial_state_digest"] = initial_two.state_digest
	metrics["body_count_compared"] = initial_two.bodies.size()

	if control == "changed-body-transform":
		# Modify a real production hull after placement. The unchanged positive
		# comparison above must detect this without a synthetic snapshot edit.
		var changed_id: String = initial_two.bodies.keys()[0]
		var body: CharacterBody3D = backend.body_for(changed_id).body
		body.global_transform.origin.x += 0.25
		var injected_snapshot := probe.snapshot()
		check(injected_snapshot.bodies != initial_one.bodies, "control injection changed a real production body")
		initial_two = injected_snapshot
	# Re-evaluate the same positive assertions after either real control.
	check(probe.retained_old_backends.is_empty(), "epoch 2 comparison has no stale retained backend")
	check(initial_two.state_digest == initial_one.state_digest, "post-control full reset restores initial logical digest")
	check(initial_two.bodies == initial_one.bodies, "post-control full reset restores all eight actual initial body transforms")

	for _index in range(2):
		await physics_frame
	var decision_two: Dictionary = probe.decide()
	var after_two := probe.snapshot()
	check(bool(decision_two.get("ok", false)), "epoch 2 decision:" + str(decision_two.get("detail", decision_two.get("error", ""))))
	check(decision_two == decision_one, "subsequent 12-tick decision exactly replays response/observation/reward")
	check(after_two.state_digest == after_one.state_digest, "subsequent decision restores logical digest")
	check(after_two.bodies == after_one.bodies, "subsequent decision restores all eight actual body transforms")
	check(int(decision_two.get("consumed_ticks", -1)) == 12, "epoch 2 decision consumes 12 ticks")
	check(int(after_two.logical_ticks) == 12 and int(after_two.race_ticks) == 12, "epoch 2 clocks equal 12")
	check(backend.last_result != null and int(backend.last_result.tick_index) == 11, "epoch 2 production result covers last tick")
	check(sim.diagnostic.is_empty(), "epoch 2 simulation diagnostic empty")
	metrics.merge({"epoch2_state_digest": after_two.state_digest,
		"decision_consumed_ticks": decision_two.get("consumed_ticks", -1),
		"cleanup": cleanup_reports, "control": control, "training": false,
		"bridge_reset_lifecycle_supported": false})
	var final_release := probe.shutdown()
	check(final_release["old_bodies"].size() == 8, "final cleanup examined eight real current bodies")
	probe = null
	backend = null
	sim = null
	await process_frame
	await process_frame
	_check_cleanup(final_release, "final")
	# Verify final state through the SceneTree after all lab references drop.
	var remaining_racers := root.find_children("JoltRacer_*", "", true, false)
	var remaining_hosts := root.find_children("JoltBridgeResetProbe*", "", true, false)
	check(remaining_racers.is_empty() and remaining_hosts.is_empty(), "final real scene tree contains no probe racers or hosts")
	_finish()

func _finish() -> void:
	print("JOLT_RESET_SUMMARY ", JSON.stringify({"schema": "roadstorm.jolt_bridge_reset_probe.validator.v1",
		"checks": checks, "failed": failures.size(), "pass": failures.is_empty(),
		"failures": failures, "metrics": metrics, "training": false, "parity_claim": false,
		"control": control, "deliberate_violation": not control.is_empty(),
		"bridge_reset_full_host_lifecycle": false}))
	quit(0 if failures.is_empty() else 1)
