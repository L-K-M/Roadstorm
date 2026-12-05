extends SceneTree
## Positive wall proof and a no-wall negative control using identical assertions.

const Probe := preload("res://tools/jolt_bridge_contact_probe/contact_probe.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const CONTACT_ASSERTION := "decision contains a committed attributable wall event"
const OMISSION_ASSERTION := "decision boundary last_impact_report omits an earlier same-decision wall event"
const SOURCE_FILES := [
	"project.godot", "src/race/race_jolt_backend.gd", "src/race/race_impact_feed.gd",
	"src/race/race_motion_tick.gd", "src/race/race_world_physics.gd",
	"src/race/race_simulation.gd", "src/learning/race_training_bridge.gd",
	"src/simulation/impact_event.gd", "tools/jolt_bridge_probe/jolt_bridge_probe.gd",
	"tools/jolt_bridge_contact_probe/contact_probe.gd",
	"tools/jolt_bridge_contact_probe/validate_contact_probe.gd",
	"tools/cosmetic_terrain_lab/validate_organic_terrain.gd",
]

var checks := 0
var failures: Array[String] = []
var metrics: Dictionary = {}
var control := "wall"

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--control="):
			control = argument.trim_prefix("--control=")
	if control not in ["wall", "no-wall"]:
		printerr("JOLT_CONTACT_FAIL unknown control: ", control)
		quit(2)
		return
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("JOLT_CONTACT_FAIL ", label)

func _run() -> void:
	var source := {}
	for path in SOURCE_FILES:
		source[path] = FileAccess.get_sha256("res://" + path)
		check(str(source[path]).length() == 64, "source hash available:" + path)
	metrics["source_sha256"] = source
	var probe := Probe.create(self)
	var setup: Dictionary = await probe.setup(control == "wall")
	check(bool(setup.get("ok", false)), "setup:" + str(setup.get("error", "")))
	if not bool(setup.get("ok", false)):
		probe.shutdown()
		_finish()
		return
	check(probe.pre_roll_responses.size() == Probe.PRE_ROLL_DECISIONS, "twelve real pre-roll bridge decisions complete")
	var backend := probe.backend()
	var bridge := probe.bridge
	var sim := bridge.simulation
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "pinned project selects Jolt Physics")
	check(backend.BACKEND_ID == "roadstorm.race_jolt.v1", "production Jolt backend identity")
	check(backend.bodies.size() == 1, "one isolated real production Jolt hull")
	check(not probe.host.is_physics_processing(), "host does not automatically tick")
	check(probe.wall_collider_id == probe.wall.get_instance_id(), "actual wall collider identity captured")
	check(probe.wall.collision_layer == (1 if control == "wall" else 0), "wall collision layer matches control")
	check(probe.wall.collision_mask == 0, "wall has no outgoing collision mask")
	check(is_equal_approx(probe.wall_shape.size.x, 6.0) and is_equal_approx(probe.wall_shape.size.z, 0.5), "actual box wall shape installed")
	check(probe.wall.get_world_3d() == probe.host.get_world_3d(), "wall and hull share private World3D")

	# The supplied candidate guard must refuse reset while attached, without
	# replacing the simulation, backend, bodies, or committed clock.
	var guarded_before := probe.snapshot()
	var guarded: Dictionary = bridge.reset(73)
	var guarded_after := probe.snapshot()
	check(not bool(guarded.get("ok", false)) and str(guarded.get("error", "")) == "jolt_backend_attached", "candidate attached-reset guard refuses reset")
	check(guarded_before.state_digest == guarded_after.state_digest and guarded_before.bodies == guarded_after.bodies, "guarded reset preserves committed state and real bodies")
	check(sim.jolt_backend == backend, "guarded reset preserves backend identity")

	# Begin the measured decision with an empty production impact feed. No
	# events are injected, synthesized, or copied into this ledger.
	backend.reset_impact_feed()
	var before := probe.snapshot()
	var wall_before := probe.wall_transform()
	var start_race := int(before.race_ticks)
	var start_logical := int(before.logical_ticks)
	var response: Dictionary = probe.decide()
	var after := probe.snapshot()
	var end_race := int(after.race_ticks)
	var end_logical := int(after.logical_ticks)
	check(bool(response.get("ok", false)), "target bridge decision succeeds:" + str(response.get("detail", response.get("error", ""))))
	check(int(response.get("consumed_ticks", -1)) == 12, "target decision consumes exactly 12 ticks")
	check(end_logical - start_logical == 12, "observed logical clock delta is exactly 12")
	check(end_race - start_race == 12, "observed race clock delta is exactly 12")
	check(not bool(response.get("terminated", true)), "target decision is nonterminal")
	check(sim.diagnostic.is_empty(), "simulation diagnostic is empty")
	check(backend.last_result != null and backend.last_result.ok and backend.last_result.status == MotionTick.Status.COMMITTED, "boundary motion result is committed")
	check(int(backend.last_result.tick_index) == end_race - 1, "boundary motion result covers final decision tick")

	var wall_events: Array[ImpactEvent] = []
	var ledger_events: Array[ImpactEvent] = backend.impact_feed.ledger.all_events()
	if control == "no-wall":
		check(ledger_events.is_empty(), "disabled wall leaves the impact ledger empty")
	for event in ledger_events:
		if _is_wall_event(event, probe):
			wall_events.append(event)
			var retained: ImpactEvent = backend.impact_feed.ledger.find_by_id(event.event_id)
			check(retained != null and retained.tick_index == event.tick_index, "ledger retains committed event identity:" + event.event_id)
			check(event.committed and event.is_valid(), "event carries committed source and valid record:" + event.event_id)
			check(_collider_at_event(event, probe) == probe.wall_collider_id, "committed contact face resolves to actual wall collider:" + event.event_id)
			check(int(event.tick_index) >= start_race and int(event.tick_index) < end_race, "event tick belongs to measured decision:" + event.event_id)
	check(not wall_events.is_empty(), CONTACT_ASSERTION)

	var report: RaceImpactFeed.Report = backend.last_impact_report
	var published_ids: Array[String] = []
	if report != null:
		for event in report.published:
			published_ids.append(event.event_id)
	check(backend.impact_feed.last_refusal().is_empty(), "impact feed reports no refusal")
	var omitted: Array[Dictionary] = []
	for event in wall_events:
		if int(event.tick_index) < end_race - 1 and not published_ids.has(event.event_id):
			omitted.append(_event_record(event))
	check(not omitted.is_empty(), OMISSION_ASSERTION)

	# Independent geometry check: the real hull origin passes the wall plane in
	# the no-wall control. This is supporting evidence, never impact proof.
	var forward := (-probe.body().global_basis.z).normalized()
	var wall_forward := (-wall_before.basis.z).normalized()
	var start_origin_offset := float((before.bodies["sparrow.0"][9] - wall_before.origin.x) * wall_forward.x \
		+ (before.bodies["sparrow.0"][10] - wall_before.origin.y) * wall_forward.y \
		+ (before.bodies["sparrow.0"][11] - wall_before.origin.z) * wall_forward.z)
	var end_origin := probe.body().global_position
	var end_origin_offset := float((end_origin - wall_before.origin).dot(wall_forward))
	check(end_origin_offset > start_origin_offset, "real target hull advances toward actual wall plane")
	if control == "no-wall":
		check(end_origin_offset > 0.0, "no-wall target hull crosses the disabled wall plane")

	metrics.merge({
		"schema": "roadstorm.jolt_bridge_contact_probe.validator.v1",
		"control": control, "wall_enabled": control == "wall",
		"wall_collider_id": probe.wall_collider_id,
		"wall_transform": [wall_before.origin.x, wall_before.origin.y, wall_before.origin.z,
			wall_before.basis.x.x, wall_before.basis.x.y, wall_before.basis.x.z,
			wall_before.basis.y.x, wall_before.basis.y.y, wall_before.basis.y.z,
			wall_before.basis.z.x, wall_before.basis.z.y, wall_before.basis.z.z],
		"wall_gap_m": setup.get("gap_m", -1.0), "pre_roll_speed_m_s": setup.get("speed_m_s", -1.0),
		"pre_roll": probe.pre_roll_responses,
		"start_logical_tick": start_logical, "end_logical_tick": end_logical,
		"start_race_tick": start_race, "end_race_tick": end_race,
		"boundary_motion_tick": backend.last_result.tick_index if backend.last_result != null else -1,
		"consumed_ticks": response.get("consumed_ticks", -1),
		"ledger_event_count": ledger_events.size(), "wall_event_count": wall_events.size(),
		"all_ledger_events": ledger_events.map(_event_record),
		"wall_events": wall_events.map(_event_record),
		"last_impact_report_published_ids": published_ids,
		"last_impact_report_coalesced": report.coalesced if report != null else -1,
		"impact_feed_last_refusal": backend.impact_feed.last_refusal(),
		"last_result_reason": backend.last_result.reason if backend.last_result != null else "",
		"omitted_earlier_wall_events": omitted,
		"boundary_omission_observed": not omitted.is_empty(),
		"start_origin_plane_m": start_origin_offset, "end_origin_plane_m": end_origin_offset,
		"forward": [forward.x, forward.y, forward.z],
		"state_digest": after.state_digest,
		"training": false, "synthetic_events": false, "parity_claim": false,
	})
	probe.shutdown()
	await process_frame
	_finish()

func _is_wall_event(event: ImpactEvent, probe: JoltContactProbe) -> bool:
	if event == null or event.primary_car_id != "sparrow.0" or not event.other_car_id.is_empty():
		return false
	if event.region != Impact.ContactRegion.FRONT or event.severity_m_s <= 5.0:
		return false
	var local: Vector3 = probe.wall.global_transform.affine_inverse() * event.contact_point_world_m
	var half := probe.wall_half_extents()
	# The feed replaces builder IDs with contact IDs, so attribution uses the
	# committed contact point on this exact box face plus its response normal.
	# This is a contact-surface test, not a distance/proximity test.
	var on_face := absf(absf(local.z) - half.z) <= 0.001
	var expected_normal := probe.wall.global_basis.z.normalized()
	return on_face and absf(local.x) <= half.x + 0.001 and absf(local.y) <= half.y + 0.001 \
		and event.contact_normal_world_m.dot(expected_normal) >= 0.999

func _collider_at_event(event: ImpactEvent, probe: JoltContactProbe) -> int:
	var normal := event.contact_normal_world_m.normalized()
	var query := PhysicsRayQueryParameters3D.create(event.contact_point_world_m + normal * 0.02,
		event.contact_point_world_m - normal * 0.12, 1)
	query.collide_with_areas = false
	var hit := probe.body().get_world_3d().direct_space_state.intersect_ray(query)
	return int(hit.get("collider_id", 0)) if not hit.is_empty() else 0

func _event_record(event: ImpactEvent) -> Dictionary:
	return {"event_id": event.event_id, "tick_index": event.tick_index,
		"primary_car_id": event.primary_car_id, "other_car_id": event.other_car_id,
		"region": event.region_name(), "severity_m_s": event.severity_m_s,
		"committed": event.committed,
		"contact_point_world_m": [event.contact_point_world_m.x, event.contact_point_world_m.y, event.contact_point_world_m.z],
		"contact_normal_world_m": [event.contact_normal_world_m.x, event.contact_normal_world_m.y, event.contact_normal_world_m.z]}

func _finish() -> void:
	var expected_failures: Array[String] = []
	if control == "no-wall":
		expected_failures = [CONTACT_ASSERTION, OMISSION_ASSERTION]
	var control_ok := failures == expected_failures
	var passed := failures.is_empty() if control == "wall" else control_ok
	print("JOLT_CONTACT_SUMMARY ", JSON.stringify({"pass": passed, "checks": checks,
		"failed": failures.size(), "failures": failures, "metrics": metrics,
		"expected_control_failures": expected_failures, "negative_control_passed": control_ok if control == "no-wall" else null}))
	quit(0 if passed else 1)
