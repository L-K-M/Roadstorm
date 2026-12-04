extends SceneTree

const Support := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd")
const Controller := preload("res://src/presentation/cosmetic_damage_controller.gd")
const Reducer := preload("res://src/presentation/cosmetic_damage_state.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const FRONT := Reducer.PartSlot.FRONT_BUMPER
const REAR := Reducer.PartSlot.REAR_BUMPER
const WING := Reducer.PartSlot.WING
const INTACT := Reducer.PartCondition.INTACT
const LOOSE := Reducer.PartCondition.LOOSE
const DETACHED := Reducer.PartCondition.DETACHED
const NO_PART := Reducer.RefusalCode.NO_PART_AT_CONTACT
const INVALID_EVENT := Reducer.RefusalCode.INVALID_EVENT
const TOLERANCE := 0.05

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		check(actual == expected, "%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func near(actual: float, expected: float, tolerance: float, message: String) -> void:
		check(is_finite(actual) and is_finite(expected) and absf(actual - expected) <= tolerance,
			"%s (got %.12f expected %.12f tolerance %.12f)" % [message, actual, expected, tolerance])

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(true),
		}

var results: Array[Dictionary] = []
var output_path := ""


func _initialize() -> void:
	call_deferred("_run")


func _argument(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if str(argument).begins_with(prefix):
			return str(argument).trim_prefix(prefix)
	return ""


func _run() -> void:
	output_path = _argument("--output=")
	for call in [
		Callable(self, "_case_inside_boundary_just_outside"),
		Callable(self, "_case_region_eligibility_and_no_fallback"),
		Callable(self, "_case_priority_overlap_and_exact_tie"),
		Callable(self, "_case_default_exact_before_envelope"),
		Callable(self, "_case_all_three_starter_assets"),
		Callable(self, "_case_nonfinite_input_atomic"),
		Callable(self, "_case_malformed_bounds_fail_closed"),
		Callable(self, "_case_idempotence_cooldown_and_effects_toggle"),
	]:
		var result: Dictionary = call.call()
		results.append(result)
		print("COSMETIC_ENVELOPE_CHECK_CASE " + JSON.stringify({
			"case": result["case"],
			"checks": result["checks"],
			"checks_failed": result["checks_failed"],
			"pass": result["pass"],
			"failures": result["failures"],
		}))
	var checks := 0
	var failures := 0
	for result in results:
		checks += int(result["checks"])
		failures += int(result["checks_failed"])
	var summary := {
		"schema": "roadstorm.cosmetic_envelope_checks.summary.v1",
		"pass": failures == 0,
		"cases": results.size(),
		"checks": checks,
		"checks_failed": failures,
		"case_results": results,
		"source_sha256": {
			"reducer": FileAccess.get_sha256("res://src/presentation/cosmetic_damage_state.gd"),
			"controller": FileAccess.get_sha256("res://src/presentation/cosmetic_damage_controller.gd"),
			"checks": FileAccess.get_sha256("res://tools/cosmetic_envelope_lab/validate_cosmetic_envelope_checks.gd"),
		},
		"release_inclusion": false,
	}
	if not output_path.is_empty():
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		if file == null:
			push_error("cannot write cosmetic envelope checks summary " + output_path)
			quit(2)
			return
		file.store_string(JSON.stringify(summary, "\t", true, true))
		file.close()
	print("COSMETIC_ENVELOPE_CHECKS_SUMMARY " + JSON.stringify(summary))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _case_inside_boundary_just_outside() -> Dictionary:
	var case := Case.new()
	case.name = "inside_boundary_just_outside"
	var front := _region(FRONT, Vector3(-1.0, -0.5, -2.0), Vector3(1.0, 0.35, -0.95), [Impact.ContactRegion.FRONT])
	var rear := _region(REAR, Vector3(-1.0, -0.5, 0.95), Vector3(1.0, 0.35, 2.0), [Impact.ContactRegion.REAR])
	var inside := Vector3(0.0, 0.0, -1.5)
	var boundary := Vector3(0.0, front.local_min.y - TOLERANCE, -1.5)
	var outside := Vector3(0.0, front.local_min.y - 0.050001, -1.5)
	var inside_distance := front.distance_to_point(inside)
	var boundary_distance := front.distance_to_point(boundary)
	var outside_distance := front.distance_to_point(outside)
	case.near(inside_distance, 0.0, 0.000000001, "inside distance is zero")
	case.near(boundary_distance, TOLERANCE, 0.0000001, "boundary distance is 0.05 m")
	case.check(outside_distance > TOLERANCE, "just-outside distance exceeds 0.05 m")
	case.check(front.contains_point(inside), "default contains_point keeps inclusive inside behavior")
	case.check(front.contains_point(boundary, Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), "inclusive 0.05 m boundary is accepted")
	case.check(not front.contains_point(outside, Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), "0.050001 m point is rejected")
	for control in [
		{"name": "inside", "point": inside, "accepted": true},
		{"name": "boundary", "point": boundary, "accepted": true},
		{"name": "just_outside", "point": outside, "accepted": false},
	]:
		var reducer := _reducer([front, rear])
		var before := reducer.content_digest()
		var outcome := reducer.consume(_event(control["name"], 0, 6.0, control["point"], Impact.ContactRegion.FRONT))
		case.equal(outcome.is_accepted(), bool(control["accepted"]), str(control["name"]) + " acceptance")
		if bool(control["accepted"]):
			case.equal(reducer.part_condition("car", FRONT), DETACHED, str(control["name"]) + " detaches front")
			case.equal(reducer.part_condition("car", REAR), INTACT, str(control["name"]) + " leaves rear intact")
		else:
			case.check(outcome.is_refused() and outcome.code == NO_PART, str(control["name"]) + " refuses with no_part_at_contact")
			case.check(reducer.content_digest() == before, str(control["name"]) + " refusal is atomic")
			case.equal(reducer.part_condition("car", FRONT), INTACT, str(control["name"]) + " leaves front intact")
			case.equal(reducer.part_condition("car", REAR), INTACT, str(control["name"]) + " leaves rear intact")
	case.measurements = {
		"inside_distance_m": inside_distance,
		"boundary_distance_m": boundary_distance,
		"just_outside_distance_m": outside_distance,
	}
	return case.result()


func _case_region_eligibility_and_no_fallback() -> Dictionary:
	var case := Case.new()
	case.name = "region_eligibility_and_no_fallback"
	var front := _region(FRONT, Vector3(-1.0, -0.5, -2.0), Vector3(1.0, 0.35, -0.95), [
		Impact.ContactRegion.FRONT, Impact.ContactRegion.LEFT, Impact.ContactRegion.RIGHT,
	])
	var rear := _region(REAR, Vector3(-1.0, -0.5, 0.95), Vector3(1.0, 0.35, 2.0), [
		Impact.ContactRegion.REAR, Impact.ContactRegion.LEFT, Impact.ContactRegion.RIGHT,
	])
	var front_gap := Vector3(0.0, front.local_min.y - 0.0426, -1.5)
	var controls := [
		{"name": "left_side_front", "point": front_gap, "region": Impact.ContactRegion.LEFT, "slot": FRONT},
		{"name": "right_side_front", "point": front_gap, "region": Impact.ContactRegion.RIGHT, "slot": FRONT},
		{"name": "rear_center", "point": Vector3(0.0, 0.0, 1.5), "region": Impact.ContactRegion.REAR, "slot": REAR},
		{"name": "wrong_region_near_front", "point": front_gap, "region": Impact.ContactRegion.REAR, "slot": -1},
		{"name": "front_region_near_rear", "point": Vector3(0.0, 0.0, 1.5), "region": Impact.ContactRegion.FRONT, "slot": -1},
		{"name": "underbody", "point": Vector3(0.0, front.local_min.y - 0.2, -1.5), "region": Impact.ContactRegion.FRONT, "slot": -1},
		{"name": "unrelated_center", "point": Vector3.ZERO, "region": Impact.ContactRegion.FRONT, "slot": -1},
	]
	for control in controls:
		var reducer := _reducer([front, rear])
		var before := reducer.content_digest()
		var outcome := reducer.consume(_event(control["name"], 0, 6.0, control["point"], control["region"]))
		if int(control["slot"]) < 0:
			case.check(outcome.is_refused() and outcome.code == NO_PART, str(control["name"]) + " refuses without fallback")
			case.check(reducer.content_digest() == before, str(control["name"]) + " refusal is atomic")
			case.equal(reducer.part_condition("car", FRONT), INTACT, str(control["name"]) + " leaves front intact")
			case.equal(reducer.part_condition("car", REAR), INTACT, str(control["name"]) + " leaves rear intact")
		else:
			case.check(outcome.is_accepted(), str(control["name"]) + " is accepted")
			case.equal(reducer.part_condition("car", int(control["slot"])), DETACHED, str(control["name"]) + " detaches selected part")
			var other := REAR if int(control["slot"]) == FRONT else FRONT
			case.equal(reducer.part_condition("car", other), INTACT, str(control["name"]) + " leaves unrelated part intact")
	case.measurements["controls"] = controls.size()
	return case.result()


func _case_priority_overlap_and_exact_tie() -> Dictionary:
	var case := Case.new()
	case.name = "priority_overlap_and_exact_tie"
	var allowed: Array[int] = [Impact.ContactRegion.FRONT]
	var overlap_front := _region(FRONT, Vector3(-1.0, -0.5, -2.0), Vector3(1.0, 0.5, -1.0), allowed)
	var overlap_rear := _region(REAR, Vector3(-1.0, -0.5, -2.0), Vector3(1.0, 0.5, -1.0), allowed)
	var overlap_point := Vector3(0.0, 0.0, -1.5)
	for order in [
		{"name": "rear_first", "regions": [overlap_rear, overlap_front], "slot": REAR},
		{"name": "front_first", "regions": [overlap_front, overlap_rear], "slot": FRONT},
	]:
		var reducer := _reducer(order["regions"])
		var outcome := reducer.consume(_event(order["name"], 0, 6.0, overlap_point, Impact.ContactRegion.FRONT))
		case.check(outcome.is_accepted(), str(order["name"]) + " overlap is accepted")
		case.equal(reducer.part_condition("car", int(order["slot"])), DETACHED, str(order["name"]) + " follows configured priority")
	var tie_front := _region(FRONT, Vector3(0.0, -0.5, -2.0), Vector3(1.0, 0.5, -1.0), allowed)
	var tie_rear := _region(REAR, Vector3(-1.0, -0.5, -2.0), Vector3(-0.1, 0.5, -1.0), allowed)
	var tie_point := Vector3(-0.05, 0.0, -1.5)
	case.near(tie_front.distance_to_point(tie_point), TOLERANCE, 0.0000001, "front tie distance is 0.05 m")
	case.near(tie_rear.distance_to_point(tie_point), TOLERANCE, 0.0000001, "rear tie distance is 0.05 m")
	for order in [
		{"name": "tie_front_first", "regions": [tie_front, tie_rear], "slot": FRONT},
		{"name": "tie_rear_first", "regions": [tie_rear, tie_front], "slot": REAR},
	]:
		var reducer := _reducer(order["regions"])
		var outcome := reducer.consume(_event(order["name"], 0, 6.0, tie_point, Impact.ContactRegion.FRONT))
		case.check(outcome.is_accepted(), str(order["name"]) + " exact tie is accepted")
		case.equal(reducer.part_condition("car", int(order["slot"])), DETACHED, str(order["name"]) + " resolves by configured priority")
	return case.result()


func _case_default_exact_before_envelope() -> Dictionary:
	var case := Case.new()
	case.name = "default_exact_before_envelope"
	var defaults := Reducer.default_regions(true)
	var wing := _region_by_slot(defaults, WING)
	var rear := _region_by_slot(defaults, REAR)
	case.check(wing != null and rear != null, "default wing and rear regions load")
	if wing == null or rear == null:
		return case.result()
	var rear_point := Vector3(0.0, 0.31, 1.5)
	case.check(not wing.contains_point(rear_point), "default rear point is not exact wing containment")
	case.check(wing.contains_point(rear_point, Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), "default rear point is envelope-only wing containment")
	case.check(rear.contains_point(rear_point), "default rear point is exact rear containment")
	var default_reducer := _reducer(defaults)
	var default_outcome := default_reducer.consume(_event("default-rear-exact", 0, 6.0, rear_point, Impact.ContactRegion.REAR))
	case.check(default_outcome.is_accepted(), "default rear point is accepted")
	case.equal(default_reducer.part_condition("car", REAR), DETACHED, "default exact rear match detaches rear")
	case.equal(default_reducer.part_condition("car", WING), INTACT, "default envelope-only wing match leaves wing intact")
	var allowed: Array[int] = [Impact.ContactRegion.REAR]
	var exact_front := _region(FRONT, Vector3(-1.0, -0.5, 1.0), Vector3(1.0, 0.5, 2.0), allowed)
	var exact_rear := _region(REAR, Vector3(-1.0, -0.5, 1.0), Vector3(1.0, 0.5, 2.0), allowed)
	var exact_point := Vector3(0.0, 0.0, 1.5)
	for order in [
		{"name": "exact_rear_first", "regions": [exact_rear, exact_front], "slot": REAR},
		{"name": "exact_front_first", "regions": [exact_front, exact_rear], "slot": FRONT},
	]:
		var reducer := _reducer(order["regions"])
		var outcome := reducer.consume(_event(order["name"], 0, 6.0, exact_point, Impact.ContactRegion.REAR))
		case.check(outcome.is_accepted(), str(order["name"]) + " exact overlap is accepted")
		case.equal(reducer.part_condition("car", int(order["slot"])), DETACHED, str(order["name"]) + " keeps configured exact-tier order")
	var tolerance_front := _region(FRONT, Vector3(0.0, -0.5, 1.0), Vector3(1.0, 0.5, 2.0), allowed)
	var tolerance_rear := _region(REAR, Vector3(-1.0, -0.5, 1.0), Vector3(-0.1, 0.5, 2.0), allowed)
	var tolerance_point := Vector3(-0.05, 0.0, 1.5)
	case.near(tolerance_front.distance_to_point(tolerance_point), TOLERANCE, 0.0000001, "front tolerance-tier distance is 0.05 m")
	case.near(tolerance_rear.distance_to_point(tolerance_point), TOLERANCE, 0.0000001, "rear tolerance-tier distance is 0.05 m")
	for order in [
		{"name": "tolerance_front_first", "regions": [tolerance_front, tolerance_rear], "slot": FRONT},
		{"name": "tolerance_rear_first", "regions": [tolerance_rear, tolerance_front], "slot": REAR},
	]:
		var reducer := _reducer(order["regions"])
		var outcome := reducer.consume(_event(order["name"], 0, 6.0, tolerance_point, Impact.ContactRegion.REAR))
		case.check(outcome.is_accepted(), str(order["name"]) + " tolerance overlap is accepted")
		case.equal(reducer.part_condition("car", int(order["slot"])), DETACHED, str(order["name"]) + " keeps configured tolerance-tier order")
	return case.result()


func _case_all_three_starter_assets() -> Dictionary:
	var case := Case.new()
	case.name = "all_three_starter_assets"
	var fixture := _fixture()
	var world := fixture["world"] as Node3D
	var controller := fixture["controller"] as Controller
	var configured: Array[Dictionary] = []
	for spec in [
		{"id": "comet", "asset": "car.balanced_starter", "slug": "comet", "paint": 0},
		{"id": "slidewinder", "asset": "car.slidewinder", "slug": "slidewinder", "paint": 1},
		{"id": "sparrow", "asset": "car.sparrow", "slug": "sparrow", "paint": 2},
	]:
		var car := Support.configure_car(controller, world, spec["id"], spec["asset"], spec["slug"], spec["paint"], Vector3.ZERO)
		case.check(bool(car.get("ok", false)), str(spec["id"]) + " configures from real starter assets")
		if not bool(car.get("ok", false)):
			continue
		configured.append(car)
		var regions = controller._reducer._cars[spec["id"]].regions
		var front := _region_by_slot(regions, FRONT)
		var rear := _region_by_slot(regions, REAR)
		case.check(front != null and rear != null, str(spec["id"]) + " prepared front and rear regions load")
		if front == null or rear == null:
			continue
		var center := (front.local_min + front.local_max) * 0.5
		var gap_point := Vector3(center.x, front.local_min.y - 0.0426, center.z)
		var gap_distance := front.distance_to_point(gap_point)
		case.near(gap_distance, 0.0426, 0.000001, str(spec["id"]) + " lowered gap distance")
		var accepted := controller.consume_committed_event(_event(spec["id"] + ".gap", 0, 6.0, gap_point, Impact.ContactRegion.FRONT, "", spec["id"]))
		case.check(bool(accepted["outcome"]["accepted"]), str(spec["id"]) + " lowered gap is accepted")
		case.equal(_condition(controller, spec["id"], FRONT), "detached", str(spec["id"]) + " only front detaches")
		case.equal(_condition(controller, spec["id"], REAR), "intact", str(spec["id"]) + " rear stays intact")
		if controller._reducer._cars[spec["id"]].has_wing():
			case.equal(_condition(controller, spec["id"], WING), "intact", str(spec["id"]) + " wing stays intact")
		case.equal(controller.debris_count(), 1, str(spec["id"]) + " creates one front fragment")
		case.check(controller.reset_car(spec["id"]), str(spec["id"]) + " resets")
		controller.clear_debris()
		var outside_point := Vector3(center.x, front.local_min.y - 0.050001, center.z)
		var before := controller._reducer.content_digest()
		var refused := controller.consume_committed_event(_event(spec["id"] + ".outside", 0, 6.0, outside_point, Impact.ContactRegion.FRONT, "", spec["id"]))
		case.check(bool(refused["outcome"]["refused"]), str(spec["id"]) + " just-outside point refuses")
		case.equal(str(refused["outcome"]["code"]), "no_part_at_contact", str(spec["id"]) + " refusal code")
		case.check(controller._reducer.content_digest() == before, str(spec["id"]) + " outside refusal is atomic")
		case.equal(_condition(controller, spec["id"], FRONT), "intact", str(spec["id"]) + " outside leaves front intact")
		case.equal(controller.debris_count(), 0, str(spec["id"]) + " outside creates no debris")
	case.equal(configured.size(), 3, "all three starter assets configure")
	case.measurements["asset_ids"] = ["car.balanced_starter", "car.slidewinder", "car.sparrow"]
	_fixture_free(fixture)
	return case.result()


func _case_nonfinite_input_atomic() -> Dictionary:
	var case := Case.new()
	case.name = "nonfinite_input_atomic"
	var front := _region(FRONT, Vector3(-1.0, -0.5, -2.0), Vector3(1.0, 0.35, -0.95), [Impact.ContactRegion.FRONT])
	var rear := _region(REAR, Vector3(-1.0, -0.5, 0.95), Vector3(1.0, 0.35, 2.0), [Impact.ContactRegion.REAR])
	var reducer := _reducer([front, rear])
	var before := reducer.content_digest()
	for control in [
		{"name": "nan", "point": Vector3(NAN, 0.0, 0.0)},
		{"name": "positive_infinity", "point": Vector3(0.0, INF, 0.0)},
		{"name": "negative_infinity", "point": Vector3(0.0, 0.0, -INF)},
	]:
		var event := _event(control["name"], 0, 6.0, Vector3(0.0, 0.0, -1.5), Impact.ContactRegion.FRONT)
		event.contact_point_local_m = control["point"]
		var outcome := reducer.consume(event)
		case.check(outcome.is_refused() and outcome.code == INVALID_EVENT, str(control["name"]) + " local point refuses as invalid_event")
		case.check(reducer.content_digest() == before, str(control["name"]) + " refusal is atomic")
		case.check(not is_finite(front.distance_to_point(control["point"])), str(control["name"]) + " distance is nonfinite")
		case.check(not front.contains_point(control["point"], Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), str(control["name"]) + " cannot select a part")
	case.check(not front.contains_point(Vector3.ZERO, NAN), "NaN tolerance refuses")
	case.check(not front.contains_point(Vector3.ZERO, INF), "infinite tolerance refuses")
	case.check(not front.contains_point(Vector3.ZERO, -0.01), "negative tolerance refuses")
	var invalid := _region(FRONT, Vector3(NAN, -0.5, -2.0), Vector3(1.0, 0.35, -0.95), [Impact.ContactRegion.FRONT])
	var invalid_reducer := Reducer.new()
	case.check(not invalid_reducer.configure_car("car", false, [invalid, rear]), "nonfinite configured bounds refuse")
	case.equal(invalid_reducer.configuration_error(), "nonfinite local bounds", "nonfinite bounds report the precise configuration error")
	return case.result()


func _case_malformed_bounds_fail_closed() -> Dictionary:
	var case := Case.new()
	case.name = "malformed_bounds_fail_closed"
	var allowed: Array[int] = [Impact.ContactRegion.FRONT]
	var point := Vector3.ZERO
	var malformed := [
		{"name": "nan_min_x", "minimum": Vector3(NAN, 0.0, 0.0), "maximum": Vector3.ONE, "error": "nonfinite local bounds"},
		{"name": "positive_infinity_min_y", "minimum": Vector3(0.0, INF, 0.0), "maximum": Vector3.ONE, "error": "nonfinite local bounds"},
		{"name": "negative_infinity_max_z", "minimum": -Vector3.ONE, "maximum": Vector3(0.0, 0.0, -INF), "error": "nonfinite local bounds"},
		{"name": "nan_max_x", "minimum": -Vector3.ONE, "maximum": Vector3(NAN, 0.0, 0.0), "error": "nonfinite local bounds"},
		{"name": "inverted_x", "minimum": Vector3.ONE, "maximum": -Vector3.ONE, "error": "inverted local bounds"},
		{"name": "inverted_y", "minimum": Vector3(0.0, 1.0, 0.0), "maximum": Vector3(0.0, -1.0, 0.0), "error": "inverted local bounds"},
		{"name": "inverted_z", "minimum": Vector3(0.0, 0.0, 1.0), "maximum": Vector3(0.0, 0.0, -1.0), "error": "inverted local bounds"},
	]
	for control in malformed:
		var region := _region(FRONT, control["minimum"], control["maximum"], allowed)
		var distance := region.distance_to_point(point)
		case.check(not is_finite(distance), str(control["name"]) + " distance fails closed")
		case.check(not region.contains_point(point), str(control["name"]) + " exact containment fails closed")
		case.check(not region.contains_point(point, Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), str(control["name"]) + " envelope containment fails closed")
		case.equal(Reducer.PartRegion.validate(region), str(control["error"]), str(control["name"]) + " validation reason")
	var valid := _region(FRONT, -Vector3.ONE, Vector3.ONE, allowed)
	for control in [
		{"name": "nan_point", "point": Vector3(NAN, 0.0, 0.0)},
		{"name": "positive_infinity_point", "point": Vector3(0.0, INF, 0.0)},
		{"name": "negative_infinity_point", "point": Vector3(0.0, 0.0, -INF)},
	]:
		case.check(not is_finite(valid.distance_to_point(control["point"])), str(control["name"]) + " distance fails closed")
		case.check(not valid.contains_point(control["point"]), str(control["name"]) + " exact containment fails closed")
		case.check(not valid.contains_point(control["point"], Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), str(control["name"]) + " envelope containment fails closed")
	var degenerate_point := Vector3(0.25, -0.5, -1.5)
	var degenerate := _region(FRONT, degenerate_point, degenerate_point, allowed)
	case.near(degenerate.distance_to_point(degenerate_point), 0.0, 0.000000001, "valid degenerate box keeps zero distance")
	case.check(degenerate.contains_point(degenerate_point), "valid degenerate box keeps exact containment")
	case.check(degenerate.contains_point(degenerate_point + Vector3(0.0, TOLERANCE, 0.0), Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), "valid degenerate box keeps 5 cm envelope")
	case.check(not degenerate.contains_point(degenerate_point + Vector3(0.0, 0.050001, 0.0), Reducer.MAX_CONTACT_TO_PART_DISTANCE_M), "valid degenerate box keeps just-outside refusal")
	case.measurements["malformed_bounds"] = malformed.size()
	case.measurements["invalid_points"] = 3
	return case.result()


func _case_idempotence_cooldown_and_effects_toggle() -> Dictionary:
	var case := Case.new()
	case.name = "idempotence_cooldown_and_effects_toggle"
	var front := _region(FRONT, Vector3(-1.0, -0.5, -2.0), Vector3(1.0, 0.35, -0.95), [Impact.ContactRegion.FRONT])
	var rear := _region(REAR, Vector3(-1.0, -0.5, 0.95), Vector3(1.0, 0.35, 2.0), [Impact.ContactRegion.REAR])
	var front_point := Vector3(0.0, front.local_min.y - 0.0426, -1.5)
	var rear_point := Vector3(0.0, 0.0, 1.5)
	var reducer := _reducer([front, rear])
	var first := _event("first", 0, 2.0, front_point, Impact.ContactRegion.FRONT, "contact-front")
	var first_outcome := reducer.consume(first)
	case.check(first_outcome.is_accepted() and first_outcome.action_count() == 1, "first lowered-front hit loosens and emits")
	case.equal(reducer.part_condition("car", FRONT), LOOSE, "first lowered-front hit loosens front")
	var before_replay := reducer.content_digest()
	case.check(reducer.consume(first.copy()).is_coalesced(), "exact event replay coalesces")
	case.check(reducer.content_digest() == before_replay, "exact replay leaves state unchanged")
	var same_contact := _event("same-contact", 0, 5.0, front_point, Impact.ContactRegion.FRONT, "contact-front")
	case.check(reducer.consume(same_contact).is_coalesced(), "same physical contact under new event id coalesces")
	case.check(reducer.content_digest() == before_replay, "contact coalescence leaves state unchanged")
	var suppressed := reducer.consume(_event("tick-29", 29, 5.0, front_point, Impact.ContactRegion.FRONT, "contact-front-2"))
	case.check(suppressed.is_accepted() and suppressed.transitioned, "29-tick distinct hit still transitions")
	case.check(suppressed.effect_suppressed and suppressed.action_count() == 0, "29-tick cue is suppressed")
	case.equal(reducer.part_condition("car", FRONT), DETACHED, "cooldown suppression does not prevent detach")
	var exact_cooldown := _reducer([front, rear])
	exact_cooldown.consume(_event("cooldown-first", 0, 2.0, front_point, Impact.ContactRegion.FRONT))
	var exact := exact_cooldown.consume(_event("cooldown-30", 30, 2.0, rear_point, Impact.ContactRegion.REAR))
	case.check(exact.is_accepted() and exact.action_count() == 1, "exact 30-tick cooldown emits")
	case.equal(exact_cooldown.part_condition("car", REAR), LOOSE, "exact 30-tick hit loosens rear")
	var enabled := _reducer([front, rear])
	var disabled := _reducer([front, rear])
	disabled.set_effects_enabled(false)
	var enabled_actions := 0
	var disabled_actions := 0
	for event in [
		_event("toggle-1", 0, 2.0, front_point, Impact.ContactRegion.FRONT),
		_event("toggle-2", 31, 5.0, front_point, Impact.ContactRegion.FRONT),
		_event("toggle-3", 62, 2.0, rear_point, Impact.ContactRegion.REAR),
	]:
		var enabled_outcome := enabled.consume(event)
		var disabled_outcome := disabled.consume(event.copy())
		enabled_actions += enabled_outcome.action_count()
		disabled_actions += disabled_outcome.action_count()
		case.check(enabled.content_digest() == disabled.content_digest(), "effects toggle preserves digest at tick " + str(event.tick_index))
	case.check(enabled_actions > 0, "enabled effects emit actions")
	case.equal(disabled_actions, 0, "disabled effects emit no actions")
	case.check(enabled.snapshot("car") == disabled.snapshot("car"), "effects toggle preserves visible part state")
	return case.result()


func _region(slot: int, minimum: Vector3, maximum: Vector3, allowed: Array[int]) -> Reducer.PartRegion:
	var region := Reducer.PartRegion.new()
	region.slot = slot
	region.local_min = minimum
	region.local_max = maximum
	region.allowed_regions = allowed.duplicate()
	return region


func _reducer(regions: Array) -> Reducer:
	var typed: Array[Reducer.PartRegion] = []
	typed.assign(regions)
	var reducer := Reducer.new()
	reducer.configure_car("car", false, typed)
	return reducer


func _event(event_id: String, tick: int, severity: float, point: Vector3, region: int, contact_id: String = "", car_id: String = "car") -> Impact:
	return Support.make_event(event_id, car_id, tick, severity, point, region, contact_id)


func _region_by_slot(regions, slot: int) -> Reducer.PartRegion:
	for region in regions:
		if int(region.slot) == slot:
			return region as Reducer.PartRegion
	return null


func _condition(controller: Controller, car_id: String, slot: int) -> String:
	return str(controller.snapshot()["cars"][car_id]["parts"][Reducer.PART_SLOT_NAMES[slot]]["condition"])


func _fixture() -> Dictionary:
	var world := Node3D.new()
	world.name = "CosmeticEnvelopeChecks"
	root.add_child(world)
	var controller := Controller.new()
	controller.name = "CosmeticEnvelopeController"
	world.add_child(controller)
	return {"world": world, "controller": controller}


func _fixture_free(fixture: Dictionary) -> void:
	var controller := fixture["controller"] as Controller
	controller.teardown()
	(fixture["world"] as Node3D).free()
