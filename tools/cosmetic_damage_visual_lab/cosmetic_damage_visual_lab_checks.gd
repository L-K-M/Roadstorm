class_name CosmeticDamageVisualLabChecks
extends RefCounted

const Support := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd")
const Controller := preload("res://src/presentation/cosmetic_damage_controller.gd")
const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const Livery := preload("res://src/presentation/car_livery.gd")
const COMET := "car.balanced_starter"
const SLIDEWINDER := "car.slidewinder"
const SPARROW := "car.sparrow"
const FRONT := Reducer.PartSlot.FRONT_BUMPER
const REAR := Reducer.PartSlot.REAR_BUMPER
const WING := Reducer.PartSlot.WING

class Case:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func near_float(actual: float, expected: float, message: String, tolerance: float = 0.00001) -> void:
		checks += 1
		if not is_finite(actual) or not is_finite(expected) or not is_finite(tolerance) or tolerance < 0.0:
			failures.append("%s (nonfinite value or invalid tolerance: actual=%s expected=%s tolerance=%s)" % [message, actual, expected, tolerance])
			return
		if absf(actual - expected) > tolerance:
			failures.append("%s (got %.9f expected %.9f)" % [message, actual, expected])

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}

var _root: Node3D
var _work_dir := ""
var _world_serial := 0
var _case_results: Array[Dictionary] = []


func run_all(root: Node3D, work_dir: String) -> Dictionary:
	_root = root
	_work_dir = work_dir
	for call in [
		Callable(self, "_case_numeric_guard_rejects_nonfinite"),
		Callable(self, "_case_starter_assets_and_intact_preservation"),
		Callable(self, "_case_moving_transforms_and_selected_paint"),
		Callable(self, "_case_genuine_event_loose_detach_and_coalescing"),
		Callable(self, "_case_effects_toggle_keeps_visual_state"),
		Callable(self, "_case_unrelated_car_and_complementary_perspective"),
		Callable(self, "_case_absent_wing_refuses_unmatched_high_rear"),
		Callable(self, "_case_reset_car_and_reset_all_restore_geometry"),
		Callable(self, "_case_clear_debris_is_explicit_teardown"),
		Callable(self, "_case_debris_motion_fade_and_lifetime"),
		Callable(self, "_case_debris_expiry_clears_part_reference"),
		Callable(self, "_case_missing_asset_controls_are_atomic"),
		Callable(self, "_case_invalid_asset_controls_are_atomic"),
		Callable(self, "_case_invalid_and_uncommitted_events_are_refused"),
	]:
		var result: Dictionary = call.call()
		_case_results.append(result)
		print("COSMETIC_VISUAL_CASE ", JSON.stringify({
			"case": result["case"],
			"checks": result["checks"],
			"checks_failed": result["checks_failed"],
			"pass": result["pass"],
		}))
	var checks := 0
	var failures := 0
	var passed := 0
	for result in _case_results:
		checks += int(result["checks"])
		failures += int(result["checks_failed"])
		if bool(result["pass"]):
			passed += 1
	return {
		"schema": "roadstorm.cosmetic_damage_visual_lab.summary.v1",
		"pass": failures == 0,
		"cases": _case_results.size(),
		"cases_passed": passed,
		"checks": checks,
		"checks_failed": failures,
		"case_results": _case_results.duplicate(true),
		"engine_version": Engine.get_version_info(),
		"source_sha256": Support.source_hashes(),
		"release_inclusion": false,
		"limitations": [
			"Preparatory generated assets remain release_inclusion=false.",
			"No live RaceWorld or race simulation integration is present.",
			"The first damaged state swaps intact art for the preparatory body/part partition, which can add bumper shells and pop.",
			"No rattle, sparks, scrape audio, static-world shape queries, global pool saturation, four-view or performance acceptance is claimed.",
			"At capacity the controller always skips new debris; off-screen oldest-piece recycling and leave-all-views fading are not implemented.",
			"Debris uses a visual-only flat-ground approximation and is not authoritative physics.",
			"Visual reset preserves earlier debris until expiry; clear_debris is the explicit teardown operation.",
			"Live integration must explicitly sync transforms after RaceWorld pose interpolation in the same frame.",
			"Rendered proofs are technical evidence, not visual approval or release readiness.",
		],
	}


func _case_numeric_guard_rejects_nonfinite() -> Dictionary:
	var case := Case.new()
	case.name = "numeric_guard_rejects_nonfinite"
	var guard := Case.new()
	guard.near_float(NAN, 0.0, "nan actual")
	guard.near_float(0.0, NAN, "nan expected")
	guard.near_float(INF, 0.0, "infinite actual")
	guard.near_float(0.0, -INF, "infinite expected")
	guard.near_float(0.0, 0.0, "nan tolerance", NAN)
	guard.near_float(0.0, 0.0, "negative tolerance", -1.0)
	case.equal(guard.checks, 6, "numeric guard evaluates every control")
	case.equal(guard.failures.size(), 6, "nonfinite values and invalid tolerances fail explicitly")
	guard.near_float(1.0, 1.000005, "finite value inside tolerance")
	case.equal(guard.failures.size(), 6, "finite value inside tolerance passes")
	guard.near_float(1.0, 1.00002, "finite value outside tolerance")
	case.equal(guard.failures.size(), 7, "finite value outside tolerance fails")
	return case.result()


func _case_starter_assets_and_intact_preservation() -> Dictionary:
	var case := Case.new()
	case.name = "starter_assets_and_intact_preservation"
	var fixture := _fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var configured: Array[Dictionary] = []
	for spec in [
		{"id": "comet", "asset": COMET, "slug": "comet", "paint": 0, "position": Vector3(-2.0, 0.0, 0.0)},
		{"id": "slidewinder", "asset": SLIDEWINDER, "slug": "slidewinder", "paint": 1, "position": Vector3(2.0, 0.0, 0.0)},
		{"id": "sparrow", "asset": SPARROW, "slug": "sparrow", "paint": 2, "position": Vector3(0.0, 0.0, 3.0)},
	]:
		var car := Support.configure_car(controller, world, spec["id"], spec["asset"], spec["slug"], spec["paint"], spec["position"])
		case.check(bool(car.get("ok", false)), "%s configures" % spec["id"])
		if not bool(car.get("ok", false)):
			continue
		configured.append(car)
		var expected_parts := 3 if spec["asset"] == SLIDEWINDER else 2
		case.equal(int(car["configuration"]["part_count"]), expected_parts, "%s real part count" % spec["id"])
		var intact := car["intact"] as MeshInstance3D
		case.check(intact.mesh == car["intact_mesh"], "%s intact mesh resource preserved" % spec["id"])
		case.check(intact.visible, "%s intact art visible" % spec["id"])
		var snapshot: Dictionary = controller.snapshot()["cars"][spec["id"]]
		case.check(not bool(snapshot["assembly_visible"]), "%s partition hidden while intact" % spec["id"])
		case.equal(str(snapshot["intact_mesh_path"]), "res://assets/cars/starter/%s/%s_lod0.obj" % [spec["slug"], spec["slug"]], "%s intact source path" % spec["id"])
		for slot_name in ["front_bumper", "rear_bumper", "rear_wing"]:
			if not snapshot["parts"].has(slot_name):
				continue
			var record := Support.part_record(spec["asset"], slot_name)
			var node := world.find_child(_part_node_name(spec["id"], slot_name), true, false) as Node3D
			case.check(node != null, "%s %s node exists" % [spec["id"], slot_name])
			if node == null:
				continue
			var attachment := _attachment_transform(record)
			case.check(Support.transform_close(node.transform, attachment), "%s %s local attachment" % [spec["id"], slot_name])
			case.check(Support.transform_close(node.global_transform, (car["root"] as Node3D).global_transform * attachment), "%s %s global attachment" % [spec["id"], slot_name])
			case.equal(str(node.get_meta(&"source_path")), str(record["path"]), "%s %s generated source" % [spec["id"], slot_name])
		var body := world.find_child("Body_" + str(spec["id"]), true, false) as MeshInstance3D
		case.check(body != null, "%s generated body exists" % spec["id"])
		if body != null:
			case.equal(str(body.get_meta(&"source_path")), str(Support.lod_record(spec["asset"])["body_path"]), "%s generated body source" % spec["id"])
	if configured.size() >= 1:
		var comet_a := Support.configure_car(controller, world, "comet-clone", COMET, "comet", 3, Vector3(-2.0, 0.0, -3.0))
		case.check(bool(comet_a.get("ok", false)), "second Comet configures")
		if bool(comet_a.get("ok", false)):
			var body_a := world.find_child("Body_comet", true, false) as MeshInstance3D
			var body_b := world.find_child("Body_comet-clone", true, false) as MeshInstance3D
			var part_a := world.find_child("FrontBumper_comet", true, false) as MeshInstance3D
			var part_b := world.find_child("FrontBumper_comet-clone", true, false) as MeshInstance3D
			case.check(body_a != null and body_b != null and body_a.mesh != body_b.mesh, "body mesh resources are per-car copies")
			case.check(part_a != null and part_b != null and part_a.mesh != part_b.mesh, "part mesh resources are per-car copies")
	case.check(controller.find_children("*", "PhysicsBody3D", true, false).is_empty(), "controller creates no physics bodies")
	case.check(controller.find_children("*", "CollisionShape3D", true, false).is_empty(), "controller creates no collision shapes")
	case.measurements["configured_cars"] = configured.size()
	_fixture_free(fixture)
	return case.result()


func _case_moving_transforms_and_selected_paint() -> Dictionary:
	var case := Case.new()
	case.name = "moving_transforms_and_selected_paint"
	var fixture := _fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var comet := Support.configure_car(controller, world, "car-a", COMET, "comet", 3, Vector3(-2.0, 0.0, 0.0), 0.1)
	var slidewinder := Support.configure_car(controller, world, "car-b", SLIDEWINDER, "slidewinder", 1, Vector3(2.0, 0.0, 0.0), -0.2)
	case.check(bool(comet.get("ok", false)) and bool(slidewinder.get("ok", false)), "painted cars configure")
	if not bool(comet.get("ok", false)) or not bool(slidewinder.get("ok", false)):
		_fixture_free(fixture)
		return case.result()
	for spec in [
		{"car": comet, "id": "car-a", "asset": COMET, "paint": 3},
		{"car": slidewinder, "id": "car-b", "asset": SLIDEWINDER, "paint": 1},
	]:
		var expected_color := Color.html(str(Livery.PAINTS[spec["asset"]][spec["paint"]]["hex"]))
		var intact_material := spec["car"]["body_material"] as StandardMaterial3D
		case.check(intact_material != null and intact_material.albedo_color.is_equal_approx(expected_color), "%s selected intact paint" % spec["id"])
		var body := world.find_child("Body_" + str(spec["id"]), true, false) as MeshInstance3D
		case.check(body != null, "%s body exists" % spec["id"])
		if body != null:
			var body_surface := _body_surface_index(body.mesh)
			case.check(body_surface >= 0, "%s body surface exists" % spec["id"])
			if body_surface >= 0:
				var material := body.mesh.surface_get_material(body_surface) as StandardMaterial3D
				case.check(material == intact_material and material.albedo_color.is_equal_approx(expected_color), "%s damaged body keeps selected paint" % spec["id"])
		for slot_name in ["front_bumper", "rear_bumper", "rear_wing"]:
			var part := world.find_child(_part_node_name(spec["id"], slot_name), true, false) as MeshInstance3D
			if part == null:
				continue
			var material := part.mesh.surface_get_material(0) as StandardMaterial3D
			case.check(material == intact_material and material.albedo_color.is_equal_approx(expected_color), "%s %s keeps selected paint" % [spec["id"], slot_name])
	case.measurements["paint_indices"] = [3, 1]

	var comet_root := comet["root"] as Node3D
	var slidewinder_root := slidewinder["root"] as Node3D
	comet_root.position = Vector3(-3.0, 0.0, 1.0)
	comet_root.rotation.y = 0.6
	slidewinder_root.position = Vector3(3.0, 0.0, -1.0)
	slidewinder_root.rotation.y = -0.5
	controller.sync_to_car_transforms()
	for spec in [{"car": comet, "id": "car-a"}, {"car": slidewinder, "id": "car-b"}]:
		var root := spec["car"]["root"] as Node3D
		var assembly := world.find_child("CosmeticAssembly_" + str(spec["id"]), true, false) as Node3D
		case.check(assembly != null and Support.transform_close(assembly.global_transform, root.global_transform), "%s assembly follows moved car" % spec["id"])
		for slot_name in ["front_bumper", "rear_bumper", "rear_wing"]:
			var part := world.find_child(_part_node_name(spec["id"], slot_name), true, false) as Node3D
			if part == null:
				continue
			var record := Support.part_record(spec["car"]["asset_id"], slot_name)
			case.check(Support.transform_close(part.global_transform, root.global_transform * _attachment_transform(record)), "%s %s follows moved car" % [spec["id"], slot_name])

	var front_record := Support.part_record(COMET, "front_bumper")
	var detach_event := Support.make_event("moving-detach", "car-a", 1, 5.0, Support.part_local_point(front_record), Impact.ContactRegion.FRONT, "moving-contact", "", Vector3(1.0, 0.0, 0.0), comet_root)
	controller.consume_committed_event(detach_event)
	var debris_before: Dictionary = controller.snapshot()["debris"][0]
	comet_root.position = Vector3(0.0, 0.0, 2.0)
	comet_root.rotation.y = 1.1
	controller.sync_to_car_transforms()
	var rear := world.find_child("RearBumper_car-a", true, false) as Node3D
	var rear_record := Support.part_record(COMET, "rear_bumper")
	case.check(rear != null and Support.transform_close(rear.global_transform, comet_root.global_transform * _attachment_transform(rear_record)), "attached rear follows post-detach car motion")
	var debris_after: Dictionary = controller.snapshot()["debris"][0]
	case.check(Support.vector_close(_vector_from_array(debris_before["global_transform"]["origin"]), _vector_from_array(debris_after["global_transform"]["origin"])), "detached debris remains world-space")
	case.check(controller.reset_car("car-a"), "reset succeeds at moved pose")
	var front := world.find_child("FrontBumper_car-a", true, false) as Node3D
	case.check(front != null and Support.transform_close(front.global_transform, comet_root.global_transform * _attachment_transform(front_record)), "reset uses current car pose")
	case.check((comet["intact"] as MeshInstance3D).visible, "reset restores intact art at moved pose")
	var comet_assembly_before := (world.find_child("CosmeticAssembly_car-a", true, false) as Node3D).global_transform
	slidewinder_root.position = Vector3(4.0, 0.0, -2.0)
	slidewinder_root.rotation.y = -0.9
	controller.sync_to_car_transforms()
	var comet_assembly_after := (world.find_child("CosmeticAssembly_car-a", true, false) as Node3D).global_transform
	case.check(Support.transform_close(comet_assembly_before, comet_assembly_after), "independent car motion does not move another assembly")
	_fixture_free(fixture)
	return case.result()


func _case_genuine_event_loose_detach_and_coalescing() -> Dictionary:
	var case := Case.new()
	case.name = "genuine_event_loose_detach_and_coalescing"
	var fixture := _comet_fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var front := world.find_child("FrontBumper_car-a", true, false) as MeshInstance3D
	case.check(front != null, "front part node exists")
	if front == null:
		_fixture_free(fixture)
		return case.result()
	var record := Support.part_record(COMET, "front_bumper")
	var point := Support.part_local_point(record)
	var loose_event := Support.make_event("front-loose", "car-a", 1, 2.0, point, Impact.ContactRegion.FRONT, "contact-front", "", Vector3(3.0, 0.0, 0.0), fixture["root"])
	case.check(loose_event != null and loose_event.is_valid() and loose_event.is_committed(), "genuine committed ImpactEvent builds")
	var loose := controller.consume_committed_event(loose_event)
	case.check(bool(loose["ok"]), "loose event accepted")
	case.equal(str(loose["outcome"]["actions"][0]["action_type"]), "loose", "reducer emits loose action")
	case.equal(_condition(controller, "car-a", FRONT), "loose", "reducer condition is loose")
	case.check(not (fixture["intact"] as MeshInstance3D).visible, "intact art hidden after loosen")
	case.check(front.visible, "loose part remains attached and visible")
	case.check(Support.vector_close(front.position, _attachment_transform(record).origin + _vector_from_array(record["loose_offset_m"])), "loose offset uses generated car-local value")
	case.equal(controller.debris_count(), 0, "loose part creates no debris")

	var before_replay := controller.snapshot()
	var replay := controller.consume_committed_event(loose_event.copy())
	case.check(bool(replay["outcome"]["coalesced"]), "exact event replay coalesces")
	case.check(controller.snapshot() == before_replay, "exact replay changes no visual state")
	var same_contact := Support.make_event("front-loose-repeat", "car-a", 1, 5.0, point, Impact.ContactRegion.FRONT, "contact-front", "", Vector3(3.0, 0.0, 0.0), fixture["root"])
	var repeated := controller.consume_committed_event(same_contact)
	case.check(bool(repeated["outcome"]["coalesced"]), "same physical contact under new event id coalesces")
	case.check(controller.snapshot() == before_replay, "contact coalescence changes no visual state")
	var conflict := Support.make_event("front-loose", "car-a", 1, 5.0, point, Impact.ContactRegion.FRONT, "contact-front", "", Vector3(3.0, 0.0, 0.0), fixture["root"])
	var before_conflict := controller.snapshot()
	var refused := controller.consume_committed_event(conflict)
	case.check(bool(refused["outcome"]["refused"]), "conflicting event id refuses")
	case.equal(str(refused["outcome"]["code"]), "duplicate_event_conflict", "conflict code is explicit")
	case.check(controller.snapshot() == before_conflict, "conflict changes no visual state")

	var expected_debris_transform := front.global_transform
	var detach_event := Support.make_event("front-detach", "car-a", 2, 5.0, point, Impact.ContactRegion.FRONT, "contact-detach", "", Vector3(3.0, 0.0, 0.0), fixture["root"])
	var detached := controller.consume_committed_event(detach_event)
	case.check(bool(detached["outcome"]["accepted"]), "distinct detach event accepted")
	case.check(bool(detached["outcome"]["effect_suppressed"]), "cooldown suppresses cue only")
	case.equal(int((detached["outcome"]["actions"] as Array).size()), 0, "suppressed cue emits no action")
	case.equal(_condition(controller, "car-a", FRONT), "detached", "reducer condition still detaches")
	case.check(not front.visible, "attached part node hidden on detach")
	case.equal(controller.debris_count(), 1, "one detached visual node created")
	var debris: Array = controller.snapshot()["debris"]
	if debris.size() == 1:
		case.check(Support.vector_close(_vector_from_array(debris[0]["global_transform"]["origin"]), expected_debris_transform.origin), "debris inherits current part world position")
		case.check(Support.vector_close(_vector_from_array(debris[0]["velocity_m_s"]), Vector3(3.0, 0.0, 0.0)), "debris inherits committed post-contact velocity")
	for index in range(20):
		var grind := Support.make_event("grind-%02d" % index, "car-a", 3 + index, 5.0, point, Impact.ContactRegion.FRONT, "grind-contact-%02d" % index, "", Vector3(3.0, 0.0, 0.0), fixture["root"])
		var outcome := controller.consume_committed_event(grind)
		case.check(bool(outcome["outcome"]["accepted"]), "grind event %d accepted" % index)
	case.equal(controller.debris_count(), 1, "repeated grinding cannot spawn duplicate fragments")
	case.measurements["grind_events"] = 20
	case.measurements["debris_after_grinding"] = controller.debris_count()
	_fixture_free(fixture)
	return case.result()


func _case_effects_toggle_keeps_visual_state() -> Dictionary:
	var case := Case.new()
	case.name = "effects_toggle_keeps_visual_state"
	var fixture := _comet_fixture()
	var controller := fixture["controller"] as CosmeticDamageController
	var record := Support.part_record(COMET, "front_bumper")
	var event := Support.make_event("toggle-detach", "car-a", 0, 5.0, Support.part_local_point(record), Impact.ContactRegion.FRONT, "toggle-contact", "", Vector3(2.0, 0.0, 0.0), fixture["root"])
	controller.set_effects_enabled(false)
	var disabled := controller.consume_committed_event(event)
	case.check(bool(disabled["outcome"]["accepted"]), "disabled-effects event accepted")
	case.check(bool(disabled["outcome"]["effect_suppressed"]), "disabled-effects cue suppressed")
	case.equal(int((disabled["outcome"]["actions"] as Array).size()), 0, "disabled-effects emits no action")
	case.equal(_condition(controller, "car-a", FRONT), "detached", "disabled-effects still updates reducer condition")
	case.equal(controller.debris_count(), 1, "disabled-effects still updates visible detachment")
	var disabled_snapshot := controller.snapshot()
	case.check(controller.reset_car("car-a"), "reset after disabled-effects detach")
	controller.clear_debris()
	controller.set_effects_enabled(true)
	var enabled := controller.consume_committed_event(event.copy())
	case.check(bool(enabled["outcome"]["accepted"]), "reset clears identity for enabled replay")
	case.equal(int((enabled["outcome"]["actions"] as Array).size()), 1, "enabled replay emits detach action")
	case.check(controller.snapshot() == disabled_snapshot, "effects toggle leaves visible state identical")
	_fixture_free(fixture)
	return case.result()


func _case_unrelated_car_and_complementary_perspective() -> Dictionary:
	var case := Case.new()
	case.name = "unrelated_car_and_complementary_perspective"
	var fixture := _fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var comet := Support.configure_car(controller, world, "car-a", COMET, "comet", 0, Vector3(-2.0, 0.0, 0.0), -0.15)
	var slidewinder := Support.configure_car(controller, world, "car-b", SLIDEWINDER, "slidewinder", 1, Vector3(2.0, 0.0, 0.0), 0.2)
	case.check(bool(comet.get("ok", false)) and bool(slidewinder.get("ok", false)), "two real cars configure")
	if not bool(comet.get("ok", false)) or not bool(slidewinder.get("ok", false)):
		_fixture_free(fixture)
		return case.result()
	var front_point := Support.part_local_point(Support.part_record(COMET, "front_bumper"))
	var event_a := Support.make_event("pair-a", "car-a", 10, 5.0, front_point, Impact.ContactRegion.FRONT, "pair-contact", "car-b", Vector3(2.0, 0.0, 0.0), comet["root"])
	var outcome_a := controller.consume_committed_event(event_a)
	case.check(bool(outcome_a["outcome"]["accepted"]), "primary A perspective accepted")
	case.equal(_condition(controller, "car-a", FRONT), "detached", "primary A front detaches")
	case.equal(_condition(controller, "car-b", FRONT), "intact", "unrelated B front stays intact")
	case.equal(_condition(controller, "car-b", REAR), "intact", "unrelated B rear stays intact")
	case.equal(_condition(controller, "car-b", WING), "intact", "unrelated B wing stays intact")
	case.check((slidewinder["intact"] as MeshInstance3D).visible, "unrelated B intact art stays visible")
	var wing_point := Support.part_local_point(Support.part_record(SLIDEWINDER, "rear_wing"))
	var event_b := Support.make_event("pair-b", "car-b", 10, 5.0, wing_point, Impact.ContactRegion.REAR, "pair-contact", "car-a", Vector3(-1.0, 0.0, 0.0), slidewinder["root"])
	case.check(event_a.is_opposite_perspective(event_b), "records form a genuine complementary contact pair")
	var outcome_b := controller.consume_committed_event(event_b)
	case.check(bool(outcome_b["outcome"]["accepted"]), "primary B perspective accepted independently")
	case.equal(_condition(controller, "car-b", WING), "detached", "B wing detaches from its own perspective")
	case.equal(_condition(controller, "car-b", FRONT), "intact", "B front remains intact")
	case.equal(_condition(controller, "car-b", REAR), "intact", "B rear remains intact")
	case.equal(_condition(controller, "car-a", FRONT), "detached", "A state is unchanged by B perspective")
	case.equal(controller.debris_count(), 2, "one fragment per detached part")
	var unknown_event := Support.make_event("unknown-car", "car-c", 11, 5.0, front_point, Impact.ContactRegion.FRONT)
	var before_unknown := controller.snapshot()
	var unknown := controller.consume_committed_event(unknown_event)
	case.check(bool(unknown["outcome"]["refused"]), "unconfigured car event refuses")
	case.equal(str(unknown["outcome"]["code"]), "unknown_car", "unknown car code")
	case.check(controller.snapshot() == before_unknown, "unknown car changes no visual state")
	_fixture_free(fixture)
	return case.result()


func _case_absent_wing_refuses_unmatched_high_rear() -> Dictionary:
	var case := Case.new()
	case.name = "absent_wing_refuses_unmatched_high_rear"
	var fixture := _comet_fixture()
	var controller := fixture["controller"] as CosmeticDamageController
	var snapshot: Dictionary = controller.snapshot()["cars"]["car-a"]
	case.check(not snapshot["parts"].has("rear_wing"), "Comet has no wing node")
	case.check(not bool(snapshot["reducer"]["has_wing"]), "Comet reducer has no wing slot")
	var wing_point := Support.part_local_point(Support.part_record(SLIDEWINDER, "rear_wing"))
	var high_rear := Support.make_event("no-wing-high-rear", "car-a", 1, 5.0, wing_point, Impact.ContactRegion.REAR)
	var before := controller.snapshot()
	var refused := controller.consume_committed_event(high_rear)
	case.check(bool(refused["outcome"]["refused"]), "unmatched high rear hit refuses")
	case.equal(str(refused["outcome"]["code"]), "no_part_at_contact", "no arbitrary bumper fallback")
	case.check(controller.snapshot() == before, "absent-wing refusal changes no state")
	var rear_point := Support.part_local_point(Support.part_record(COMET, "rear_bumper"))
	var rear_hit := Support.make_event("no-wing-rear", "car-a", 2, 5.0, rear_point, Impact.ContactRegion.REAR)
	var accepted := controller.consume_committed_event(rear_hit)
	case.check(bool(accepted["outcome"]["accepted"]), "real rear bumper hit still accepted")
	case.equal(_condition(controller, "car-a", REAR), "detached", "real rear bumper detaches")
	case.equal(_condition(controller, "car-a", FRONT), "intact", "front bumper stays intact")
	_fixture_free(fixture)
	return case.result()


func _case_reset_car_and_reset_all_restore_geometry() -> Dictionary:
	var case := Case.new()
	case.name = "reset_preserves_active_debris_until_expiry"
	var fixture := _fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var comet := Support.configure_car(controller, world, "car-a", COMET, "comet", 0, Vector3(-2.0, 0.0, 0.0))
	var slidewinder := Support.configure_car(controller, world, "car-b", SLIDEWINDER, "slidewinder", 1, Vector3(2.0, 0.0, 0.0))
	if not bool(comet.get("ok", false)) or not bool(slidewinder.get("ok", false)):
		_fixture_free(fixture)
		return case.result()
	var front_record := Support.part_record(COMET, "front_bumper")
	var wing_record := Support.part_record(SLIDEWINDER, "rear_wing")
	var event_a := Support.make_event("reset-a", "car-a", 1, 5.0, Support.part_local_point(front_record), Impact.ContactRegion.FRONT, "reset-contact-a", "", Vector3(1.0, 0.0, 0.0), comet["root"])
	var event_b := Support.make_event("reset-b", "car-b", 1, 5.0, Support.part_local_point(wing_record), Impact.ContactRegion.REAR, "reset-contact-b", "", Vector3(1.0, 0.0, 0.0), slidewinder["root"])
	controller.consume_committed_event(event_a)
	controller.consume_committed_event(event_b)
	case.equal(controller.debris_count(), 2, "both cars have debris before reset")
	controller.advance_visuals(1.0)
	var before_reset := controller.snapshot()
	var debris_a_before := _debris_for_car(before_reset, "car-a")
	var debris_b_before := _debris_for_car(before_reset, "car-b")
	case.equal(debris_a_before.size(), 1, "A has one active debris record")
	case.equal(debris_b_before.size(), 1, "B has one active debris record")
	case.near_float(float(debris_a_before[0]["age_seconds"]), 1.0, "A debris clock advances before reset")
	case.near_float(float(debris_b_before[0]["age_seconds"]), 1.0, "B debris clock advances before reset")
	case.check(controller.reset_car("car-a"), "per-car reset succeeds")
	var front := world.find_child("FrontBumper_car-a", true, false) as MeshInstance3D
	case.check((comet["intact"] as MeshInstance3D).visible, "reset restores intact art")
	case.check(front != null and front.visible, "reset restores attached part visibility")
	case.check(front != null and Support.transform_close(front.transform, _attachment_transform(front_record)), "reset restores exact local attachment")
	case.equal(_condition(controller, "car-b", WING), "detached", "per-car reset leaves other car damaged")
	case.equal(controller.debris_count(), 2, "per-car reset preserves both cars debris")
	var after_reset := controller.snapshot()
	var debris_a_after := _debris_for_car(after_reset, "car-a")
	var debris_b_after := _debris_for_car(after_reset, "car-b")
	case.equal(debris_a_after.size(), 1, "A earlier debris remains after repair")
	case.equal(debris_b_after.size(), 1, "B debris remains after A repair")
	case.near_float(float(debris_a_after[0]["age_seconds"]) if debris_a_after.size() == 1 else NAN, 1.0, "A debris age is not reset by repair")
	case.check(debris_a_after.size() == 1 and Support.vector_close(_vector_from_array(debris_a_before[0]["global_transform"]["origin"]), _vector_from_array(debris_a_after[0]["global_transform"]["origin"])), "A earlier debris remains world-space")
	case.check(debris_b_after.size() == 1 and Support.vector_close(_vector_from_array(debris_b_before[0]["global_transform"]["origin"]), _vector_from_array(debris_b_after[0]["global_transform"]["origin"])), "A repair does not move B debris")
	case.check(bool(controller.consume_committed_event(event_a.copy())["outcome"]["accepted"]), "per-car reset clears event and contact windows")
	case.equal(controller.debris_count(), 3, "future A detachment adds exactly one new fragment")
	var a_after_replay := _debris_for_car(controller.snapshot(), "car-a")
	case.equal(a_after_replay.size(), 2, "A has one earlier and one new fragment")
	var ages: Array[float] = []
	for record in a_after_replay:
		ages.append(float(record["age_seconds"]))
	ages.sort()
	case.near_float(ages[0] if ages.size() > 0 else NAN, 0.0, "new A fragment starts its own clock")
	case.near_float(ages[1] if ages.size() > 1 else NAN, 1.0, "earlier A fragment keeps its clock")
	controller.reset_all()
	case.check((comet["intact"] as MeshInstance3D).visible and (slidewinder["intact"] as MeshInstance3D).visible, "reset-all restores both intact visuals")
	case.equal(_condition(controller, "car-a", FRONT), "intact", "reset-all repairs A")
	case.equal(_condition(controller, "car-b", WING), "intact", "reset-all repairs B")
	case.equal(controller.debris_count(), 3, "reset-all preserves earlier debris in the existing world")
	case.check(bool(controller.consume_committed_event(event_b.copy())["outcome"]["accepted"]), "reset-all clears B identity windows")
	case.equal(controller.debris_count(), 4, "future B detachment adds exactly one new fragment")
	controller.advance_visuals(6.0)
	case.equal(controller.debris_count(), 0, "all earlier and new debris expire on their six-second clocks")
	case.check(not controller.reset_car("missing"), "unknown car reset refuses")
	_fixture_free(fixture)
	return case.result()


func _case_clear_debris_is_explicit_teardown() -> Dictionary:
	var case := Case.new()
	case.name = "clear_debris_is_explicit_teardown"
	var fixture := _comet_fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var record := Support.part_record(COMET, "front_bumper")
	var event := Support.make_event("clear-detach", "car-a", 0, 5.0, Support.part_local_point(record), Impact.ContactRegion.FRONT, "clear-contact", "", Vector3(1.0, 0.0, 0.0), fixture["root"])
	controller.consume_committed_event(event)
	case.equal(controller.debris_count(), 1, "detach creates debris before teardown clear")
	controller.clear_debris()
	case.equal(controller.debris_count(), 0, "explicit clear removes debris immediately")
	case.equal(_condition(controller, "car-a", FRONT), "detached", "explicit clear does not repair detached visuals")
	var front := world.find_child("FrontBumper_car-a", true, false) as MeshInstance3D
	case.check(front != null and not front.visible, "explicit clear keeps attached part hidden")
	var replay := controller.consume_committed_event(event.copy())
	case.check(bool(replay["outcome"]["coalesced"]), "exact replay still coalesces after clear")
	case.equal(controller.debris_count(), 0, "coalesced replay does not duplicate debris")
	var grind := Support.make_event("clear-grind", "car-a", 1, 5.0, Support.part_local_point(record), Impact.ContactRegion.FRONT, "clear-grind-contact", "", Vector3(1.0, 0.0, 0.0), fixture["root"])
	var grind_outcome := controller.consume_committed_event(grind)
	case.check(bool(grind_outcome["outcome"]["accepted"]), "distinct detached-part event remains accepted")
	case.equal(controller.debris_count(), 0, "detached-part grinding does not duplicate debris after clear")
	case.check(controller.reset_car("car-a"), "repair after explicit clear succeeds")
	case.check(bool(controller.consume_committed_event(event.copy())["outcome"]["accepted"]), "repair clears identity for a genuinely new detachment")
	case.equal(controller.debris_count(), 1, "new detachment after repair creates one new fragment")
	_fixture_free(fixture)
	return case.result()


func _case_debris_motion_fade_and_lifetime() -> Dictionary:
	var case := Case.new()
	case.name = "debris_motion_fade_and_lifetime"
	var fixture := _comet_fixture()
	var controller := fixture["controller"] as CosmeticDamageController
	var record := Support.part_record(COMET, "front_bumper")
	var event := Support.make_event("debris-life", "car-a", 0, 5.0, Support.part_local_point(record), Impact.ContactRegion.FRONT, "debris-contact", "", Vector3(4.0, 1.0, 2.0), fixture["root"])
	controller.consume_committed_event(event)
	case.equal(controller.debris_count(), 1, "detach creates one debris record")
	var initial: Dictionary = controller.snapshot()["debris"][0]
	case.near_float(float(initial["age_seconds"]), 0.0, "debris starts at age zero")
	case.near_float(float(initial["alpha"]), 1.0, "debris starts opaque")
	controller.advance_visuals(0.25)
	var moving: Dictionary = controller.snapshot()["debris"][0]
	case.near_float(float(moving["age_seconds"]), 0.25, "visual advance updates age")
	case.check(not Support.vector_close(_vector_from_array(moving["global_transform"]["origin"]), _vector_from_array(initial["global_transform"]["origin"])), "debris moves from committed velocity")
	case.near_float(float(moving["alpha"]), 1.0, "debris stays opaque before final second")
	controller.advance_visuals(5.25)
	var fading: Array = controller.snapshot()["debris"]
	case.equal(fading.size(), 1, "debris remains at 5.5 seconds")
	case.near_float(float(fading[0]["alpha"]), 0.5, "final one-second fade is linear", 0.0001)
	controller.advance_visuals(0.6)
	case.equal(controller.debris_count(), 0, "debris expires after six seconds")
	case.check(controller.find_children("*", "PhysicsBody3D", true, false).is_empty(), "debris remains nonphysical")
	_fixture_free(fixture)
	return case.result()


func _case_debris_expiry_clears_part_reference() -> Dictionary:
	var case := Case.new()
	case.name = "debris_expiry_clears_part_reference"
	var fixture := _comet_fixture()
	var controller := fixture["controller"] as CosmeticDamageController
	var record := Support.part_record(COMET, "front_bumper")
	var event := Support.make_event("expiry-reference", "car-a", 0, 5.0, Support.part_local_point(record), Impact.ContactRegion.FRONT, "expiry-reference-contact", "", Vector3(1.0, 0.0, 0.0), fixture["root"])
	controller.consume_committed_event(event)
	case.check(bool(controller.snapshot()["cars"]["car-a"]["parts"]["front_bumper"]["has_debris"]), "detached part references live debris")
	controller.advance_visuals(6.0)
	case.equal(controller.debris_count(), 0, "direct debris expires after six seconds")
	case.check(not bool(controller.snapshot()["cars"]["car-a"]["parts"]["front_bumper"]["has_debris"]), "natural expiry clears the part debris reference")
	case.check(controller.reset_car("car-a"), "reset after natural expiry succeeds")
	case.check(bool(controller.consume_committed_event(event.copy())["outcome"]["accepted"]), "first post-reset detachment is accepted")
	controller.advance_visuals(1.0)
	case.check(controller.reset_car("car-a"), "second reset preserves earlier debris")
	case.check(bool(controller.consume_committed_event(event.copy())["outcome"]["accepted"]), "second post-reset detachment is accepted")
	case.equal(controller.debris_count(), 2, "earlier and new debris coexist after redetach")
	controller.advance_visuals(5.0)
	case.equal(controller.debris_count(), 1, "only earlier debris expires at its original deadline")
	case.check(bool(controller.snapshot()["cars"]["car-a"]["parts"]["front_bumper"]["has_debris"]), "earlier expiry preserves the newer debris reference")
	controller.advance_visuals(1.0)
	case.equal(controller.debris_count(), 0, "newer debris expires on its own clock")
	case.check(not bool(controller.snapshot()["cars"]["car-a"]["parts"]["front_bumper"]["has_debris"]), "newer natural expiry clears the part debris reference")
	_fixture_free(fixture)
	return case.result()


func _case_missing_asset_controls_are_atomic() -> Dictionary:
	var case := Case.new()
	case.name = "missing_asset_controls_are_atomic"
	var fixture := _fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var missing_manifest := _work_dir.path_join("missing-manifest.json")
	_expect_configuration_failure(case, controller, world, "missing-manifest", missing_manifest, "missing_manifest")
	var missing_body := Support.manifest().duplicate(true)
	_find_car(missing_body, COMET)["lods"][0]["body_path"] = "missing_body.obj"
	var missing_body_path := _write_manifest("missing-body.json", missing_body)
	_expect_configuration_failure(case, controller, world, "missing-body", missing_body_path, "missing_asset")
	var missing_part := Support.manifest().duplicate(true)
	_find_part(_find_car(missing_part, COMET)["lods"][0], "front_bumper")["path"] = "missing_part.obj"
	var missing_part_path := _write_manifest("missing-part.json", missing_part)
	_expect_configuration_failure(case, controller, world, "missing-part", missing_part_path, "missing_asset")
	var missing_wing := Support.manifest().duplicate(true)
	var wing_car := _find_car(missing_wing, SLIDEWINDER)
	var wing_lod: Dictionary = wing_car["lods"][0]
	wing_lod["parts"] = wing_lod["parts"].filter(func(record: Dictionary) -> bool: return str(record["slot"]) != "rear_wing")
	var missing_wing_path := _write_manifest("missing-wing.json", missing_wing)
	_expect_configuration_failure(case, controller, world, "missing-wing", missing_wing_path, "missing_part_asset", SLIDEWINDER, "slidewinder")
	_fixture_free(fixture)
	return case.result()


func _case_invalid_asset_controls_are_atomic() -> Dictionary:
	var case := Case.new()
	case.name = "invalid_asset_controls_are_atomic"
	var fixture := _fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as CosmeticDamageController
	var malformed_path := _work_dir.path_join("malformed-manifest.json")
	var malformed_file := FileAccess.open(malformed_path, FileAccess.WRITE)
	malformed_file.store_string("[]\n")
	malformed_file.close()
	_expect_configuration_failure(case, controller, world, "malformed", malformed_path, "invalid_manifest")
	var unsafe := Support.manifest().duplicate(true)
	_find_car(unsafe, COMET)["lods"][0]["body_path"] = "../escape.obj"
	_expect_configuration_failure(case, controller, world, "unsafe", _write_manifest("unsafe-path.json", unsafe), "invalid_body_path")
	var rotated := Support.manifest().duplicate(true)
	_find_part(_find_car(rotated, COMET)["lods"][0], "front_bumper")["attachment"]["rotation_degrees"] = [0.0, 10.0, 0.0]
	_expect_configuration_failure(case, controller, world, "rotated", _write_manifest("rotated-attachment.json", rotated), "unsupported_attachment_rotation")
	var inverted := Support.manifest().duplicate(true)
	var inverted_bounds: Dictionary = _find_part(_find_car(inverted, COMET)["lods"][0], "front_bumper")["impact_region_local"]
	inverted_bounds["min"] = [1.0, 0.0, 0.0]
	inverted_bounds["max"] = [-1.0, 0.0, 0.0]
	_expect_configuration_failure(case, controller, world, "inverted", _write_manifest("inverted-bounds.json", inverted), "invalid_impact_region")
	var invalid_body_path := "res://assets/cars/cosmetic_prep/__lab_invalid_body.tres"
	var invalid_body := _single_surface_mesh("wrong")
	case.equal(ResourceSaver.save(invalid_body, invalid_body_path), OK, "invalid body control resource saves")
	var invalid_body_manifest := Support.manifest().duplicate(true)
	_find_car(invalid_body_manifest, COMET)["lods"][0]["body_path"] = "__lab_invalid_body.tres"
	_expect_configuration_failure(case, controller, world, "invalid-body", _write_manifest("invalid-body.json", invalid_body_manifest), "invalid_body_surfaces")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid_body_path))
	var invalid_part_path := "res://assets/cars/cosmetic_prep/__lab_invalid_part.tres"
	var invalid_part := _single_surface_mesh("wrong")
	case.equal(ResourceSaver.save(invalid_part, invalid_part_path), OK, "invalid part control resource saves")
	var invalid_part_manifest := Support.manifest().duplicate(true)
	_find_part(_find_car(invalid_part_manifest, COMET)["lods"][0], "front_bumper")["path"] = "__lab_invalid_part.tres"
	_expect_configuration_failure(case, controller, world, "invalid-part", _write_manifest("invalid-part.json", invalid_part_manifest), "invalid_part_surfaces")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid_part_path))
	_fixture_free(fixture)
	return case.result()


func _case_invalid_and_uncommitted_events_are_refused() -> Dictionary:
	var case := Case.new()
	case.name = "invalid_and_uncommitted_events_are_refused"
	var fixture := _comet_fixture()
	var controller := fixture["controller"] as CosmeticDamageController
	var before := controller.snapshot()
	var null_result := controller.consume_committed_event(null)
	case.check(not bool(null_result["ok"]), "null event refuses")
	case.equal(str(null_result["code"]), "null_event", "null event code")
	case.check(controller.snapshot() == before, "null event changes no state")
	var point := Support.part_local_point(Support.part_record(COMET, "front_bumper"))
	var uncommitted := Support.make_event("uncommitted", "car-a", 1, 5.0, point, Impact.ContactRegion.FRONT)
	uncommitted.committed = false
	var uncommitted_result := controller.consume_committed_event(uncommitted)
	case.check(bool(uncommitted_result["outcome"]["refused"]), "uncommitted event refuses")
	case.equal(str(uncommitted_result["outcome"]["code"]), "invalid_event", "uncommitted event code")
	case.check(controller.snapshot() == before, "uncommitted event changes no state")
	var invalid_normal := Support.make_event("invalid-normal", "car-a", 1, 5.0, point, Impact.ContactRegion.FRONT)
	invalid_normal.contact_normal_world_m = Vector3.ZERO
	var invalid_result := controller.consume_committed_event(invalid_normal)
	case.check(bool(invalid_result["outcome"]["refused"]), "invalid normal refuses")
	case.equal(str(invalid_result["outcome"]["code"]), "invalid_event", "invalid normal code")
	case.check(controller.snapshot() == before, "invalid normal changes no state")
	var no_part := Support.make_event("no-part", "car-a", 1, 5.0, Vector3.ZERO, Impact.ContactRegion.FRONT)
	var no_part_result := controller.consume_committed_event(no_part)
	case.check(bool(no_part_result["outcome"]["refused"]), "unmatched contact refuses")
	case.equal(str(no_part_result["outcome"]["code"]), "no_part_at_contact", "unmatched contact code")
	case.check(controller.snapshot() == before, "unmatched contact changes no state")
	_fixture_free(fixture)
	return case.result()


func _fixture() -> Dictionary:
	_world_serial += 1
	var world := Node3D.new()
	world.name = "CosmeticVisualWorld_%d" % _world_serial
	_root.add_child(world)
	var controller := Controller.new()
	controller.name = "CosmeticDamageController"
	world.add_child(controller)
	controller.set_process(false)
	return {"world": world, "controller": controller}


func _comet_fixture() -> Dictionary:
	var fixture := _fixture()
	var car := Support.configure_car(fixture["controller"], fixture["world"], "car-a", COMET, "comet", 0, Vector3.ZERO)
	if not bool(car.get("ok", false)):
		push_error("Comet fixture configuration failed: " + str(car.get("error", "")))
	fixture.merge(car, true)
	return fixture


func _fixture_free(fixture: Dictionary) -> void:
	var world := fixture["world"] as Node3D
	if world != null:
		world.free()


func _expect_configuration_failure(
	case: Case,
	controller: CosmeticDamageController,
	world: Node3D,
	car_id: String,
	manifest_path: String,
	expected_code: String,
	asset_id: String = COMET,
	slug: String = "comet",
) -> void:
	var car := Support.make_car(world, car_id, asset_id, slug, 0, Vector3.ZERO)
	case.check(bool(car.get("ok", false)), car_id + " intact control car builds")
	if not bool(car.get("ok", false)):
		return
	var intact := car["intact"] as MeshInstance3D
	var original_mesh := intact.mesh
	var result := controller.configure_car(car_id, intact, asset_id, 0, manifest_path)
	case.check(not bool(result.get("ok", false)), car_id + " configuration refuses")
	case.equal(str(result.get("code", "")), expected_code, car_id + " refusal code")
	case.check(intact.mesh == original_mesh, car_id + " preserves intact mesh resource")
	case.check(intact.visible, car_id + " preserves intact visibility")
	case.check((car["root"] as Node3D).get_node_or_null("CosmeticAssembly_" + car_id) == null, car_id + " leaves no partial assembly")
	case.check(not controller.snapshot()["cars"].has(car_id), car_id + " leaves no controller binding")
	var event := Support.make_event(car_id + "-event", car_id, 0, 5.0, Support.part_local_point(Support.part_record(asset_id, "front_bumper")), Impact.ContactRegion.FRONT)
	var consumed := controller.consume_committed_event(event)
	case.check(bool(consumed["outcome"]["refused"]), car_id + " reducer was not configured")
	case.equal(str(consumed["outcome"]["code"]), "unknown_car", car_id + " unknown reducer car")
	(car["root"] as Node3D).free()


func _find_car(document: Dictionary, asset_id: String) -> Dictionary:
	for car in document.get("cars", []):
		if car is Dictionary and str(car.get("asset_id", "")) == asset_id:
			return car
	return {}


func _find_part(lod: Dictionary, slot_name: String) -> Dictionary:
	for part in lod.get("parts", []):
		if part is Dictionary and str(part.get("slot", "")) == slot_name:
			return part
	return {}


func _write_manifest(name: String, document: Dictionary) -> String:
	var path := _work_dir.path_join(name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(document, "  ", false, true))
	file.close()
	return path


func _single_surface_mesh(surface_name: String) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, surface_name)
	return mesh


func _body_surface_index(mesh: Mesh) -> int:
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_name(surface) == "body":
			return surface
	return -1


func _attachment_transform(record: Dictionary) -> Transform3D:
	var attachment := record.get("attachment", {}) as Dictionary
	return Transform3D(Basis.IDENTITY, _vector_from_array(attachment.get("translation_m", [])))


func _debris_for_car(snapshot: Dictionary, car_id: String) -> Array:
	var records: Array = []
	for record in snapshot["debris"]:
		if str(record["car_id"]) == car_id:
			records.append(record)
	return records


func _condition(controller: CosmeticDamageController, car_id: String, slot: int) -> String:
	return str(controller.snapshot()["cars"][car_id]["reducer"]["parts"][Reducer.PART_SLOT_NAMES[slot]]["condition"])


func _part_node_name(car_id: String, slot_name: String) -> String:
	match slot_name:
		"front_bumper":
			return "FrontBumper_" + car_id
		"rear_bumper":
			return "RearBumper_" + car_id
		"rear_wing":
			return "RearWing_" + car_id
	return "Part_" + car_id


func _vector_from_array(value: Variant) -> Vector3:
	if not value is Array or value.size() != 3:
		return Vector3.ZERO
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
