extends SceneTree
## Run in a private frozen project with pinned Godot; see run_validation.sh.

var failures := 0
var checks := 0

func _initialize() -> void:
	var road_text := FileAccess.get_file_as_string("res://content/courses/riviera_run.json")
	var road_result := RoadSourceDocument.parse_json(road_text)
	_check(road_result, bool(road_result["ok"]), "road.valid")
	if not bool(road_result["ok"]):
		quit(1)
		return
	var road: RoadSourceDocument = road_result["document"]
	var table_result: Dictionary = RoadArcSampler.build_uniform_table(road, 0.5)
	_check(table_result, bool(table_result["ok"]), "table.valid")
	if not bool(table_result["ok"]):
		quit(1)
		return
	var table: RoadArcSampler.Table = table_result["table"]
	_audit(table)
	var right_heading := CourseDriftZones.heading_for_tangent(Vector3.RIGHT)
	var forward_heading := CourseDriftZones.heading_for_tangent(Vector3.FORWARD)
	_check(null, is_equal_approx(wrapf(right_heading - forward_heading, -PI, PI), PI * 0.5), "motor.right_steer_is_positive")
	var config_text := FileAccess.get_file_as_string("res://content/courses/drift_zones/riviera_run.json")
	var config: Variant = JSON.parse_string(config_text)
	_check(null, config is Dictionary, "config.json")
	if not (config is Dictionary):
		quit(1)
		return
	var result: Dictionary = CourseDriftZones.resolve(road, table, config)
	_check(result, bool(result["ok"]), "policy.valid")
	if bool(result["ok"]):
		var policy: CourseDriftZones = result["policy"]
		_check(null, policy.zones().size() >= 2 and policy.zones().size() <= 4, "policy.two_to_four_zones")
		for zone in policy.zones():
			print("ZONE ", zone.to_dictionary())
			_check(null, policy.lookup(zone.start_s) == zone, zone.turn_id + ".start_inclusive")
			_check(null, policy.lookup(zone.end_s) == null, zone.turn_id + ".end_exclusive")
			_check(null, policy.lookup(zone.start_s + table.total_length_m) == zone, zone.turn_id + ".positive_wrap")
			_check(null, policy.lookup(zone.start_s - table.total_length_m) == zone, zone.turn_id + ".negative_wrap")
			_check(null, policy.lookup(NAN) == null and policy.lookup(INF) == null, zone.turn_id + ".nonfinite")
		_check(null, policy.lookup(-0.01) == null, "before_start_untagged")
		_check(null, policy.lookup(table.total_length_m - 0.01) == null, "end_straight_untagged")
		_check(null, policy.lookup(table.total_length_m) == null, "closed_seam_untagged")
		_check(null, policy.lookup(0.0) == null, "zero_station_untagged")
		for index in range(5, 7):
			var span: Dictionary = table.span_table(index)
			_check(null, policy.lookup((float(span["start_s"]) + float(span["end_s"])) * 0.5) == null, "untagged." + str(span["section_id"]))
		var untagged: Dictionary = config.duplicate(true)
		untagged["zones"] = [config["zones"][0]]
		var reduced: Dictionary = CourseDriftZones.resolve(road, table, untagged)
		_check(null, bool(reduced["ok"]), "untagged_bends.remain_untagged")
		if bool(reduced["ok"]):
			_check(null, (reduced["policy"] as CourseDriftZones).lookup(1400.0) == null, "untagged_bends.no_fallback")
		_bad_configs(config, road, table)
		_check(null, road.revision == "0.1.0" and road.span_count == 18, "road.identity_unchanged")
		var mixed_samples := [
			{"s": 0.0, "forward_tangent": Vector3.BACK},
			{"s": 1.0, "forward_tangent": Vector3(sin(deg_to_rad(20.0)), 0.0, cos(deg_to_rad(20.0)))},
			{"s": 2.0, "forward_tangent": Vector3(sin(deg_to_rad(-20.0)), 0.0, cos(deg_to_rad(-20.0)))},
		]
		_check(null, bool(CourseDriftZones._measure(mixed_samples, 0.0, 2.0).get("mixed", false)), "malformed.mixed_sign_sampled_heading")
	else:
		print("POLICY_ERROR ", result)
	print("DRIFT_ZONES_SUMMARY checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

func _bad_configs(config: Dictionary, road: RoadSourceDocument, table: RoadArcSampler.Table) -> void:
	var cases := []
	var unknown := config.duplicate(true)
	unknown["extra"] = 1
	cases.append([unknown, "unknown_key"])
	var section := config.duplicate(true)
	section["zones"][0]["section_id"] = "riviera.07_acceleration_straight"
	cases.append([section, "mostly_straight"])
	var mixed := config.duplicate(true)
	mixed["zones"][0]["section_id"] = "riviera.01_start"
	cases.append([mixed, "mixed_or_straight"])
	var sign := config.duplicate(true)
	sign["zones"][0]["turn_sign"] = 0
	cases.append([sign, "bad_sign"])
	var wrong_direction := config.duplicate(true)
	wrong_direction["zones"][0]["turn_sign"] = -1
	cases.append([wrong_direction, "wrong_direction"])
	var fractional_sign := config.duplicate(true)
	fractional_sign["zones"][0]["turn_sign"] = -0.5
	cases.append([fractional_sign, "fractional_sign"])
	var nonfinite := config.duplicate(true)
	nonfinite["zones"][0]["start_fraction"] = NAN
	cases.append([nonfinite, "nonfinite_fraction"])
	var fraction := config.duplicate(true)
	fraction["zones"][0]["end_fraction"] = 2.0
	cases.append([fraction, "bad_fraction"])
	var revision := config.duplicate(true)
	revision["road_revision"] = "stale"
	cases.append([revision, "stale_revision"])
	var duplicate := config.duplicate(true)
	duplicate["zones"].append(duplicate["zones"][0].duplicate(true))
	cases.append([duplicate, "duplicate_id"])
	var overlapping := config.duplicate(true)
	var same_turn: Dictionary = overlapping["zones"][0].duplicate(true)
	same_turn["turn_id"] = "repeated.valid.section"
	overlapping["zones"].append(same_turn)
	var overlap_result := CourseDriftZones.resolve(road, table, overlapping)
	_check(null, int(overlap_result["code"]) == CourseDriftZones.Refusal.OVERLAPPING_ZONES, "malformed.overlapping_turns")
	for case in cases:
		var resolved := CourseDriftZones.resolve(road, table, case[0])
		_check(null, not bool(resolved["ok"]), "malformed." + str(case[1]))
	_check(null, not CourseDriftZones.resolve(road, table, "not json")["ok"], "malformed.non_object")
	var unknown_section := config.duplicate(true)
	unknown_section["zones"][0]["section_id"] = "missing"
	_check(null, int(CourseDriftZones.resolve(road, table, unknown_section)["code"]) == CourseDriftZones.Refusal.UNKNOWN_SECTION, "malformed.unknown_section")

func _audit(table: RoadArcSampler.Table) -> void:
	for index in range(table.span_count):
		var span: Dictionary = table.span_table(index)
		var heading := 0.0
		var delta := 0.0
		var count := 0
		var previous := 0.0
		for sample in table.samples:
			var station := float(sample["s"])
			if station < float(span["start_s"]) - 1e-6 or station > float(span["end_s"]) + 1e-6:
				continue
			var tangent: Vector3 = sample["forward_tangent"]
			heading = atan2(tangent.x, -tangent.z)
			if count > 0:
				delta += wrapf(heading - previous, -PI, PI)
			previous = heading
			count += 1
		print("SECTION ", span["section_id"], " start_s=", span["start_s"], " end_s=", span["end_s"], " delta_deg=", rad_to_deg(delta), " samples=", count)

func _check(result: Variant, condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		print("FAIL ", label, " ", result)
