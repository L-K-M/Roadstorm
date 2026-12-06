extends SceneTree

var failures := 0
var checks := 0

func _initialize() -> void:
	# Riviera (adjacent, preserved)
	_validate_course("riviera_run", "0.1.0", 18, "res://content/courses/drift_zones/riviera_run.json")
	# Five other courses. Alpine, Emerald, Canyon and Stormpeak are the 0.2.0
	# reshapes (J33/J34); Metro keeps its 0.1.0 source.
	_validate_course("alpine_switchback", "0.2.0", 23, "res://content/courses/drift_zones/alpine_switchback.json")
	_validate_course("emerald_rally", "0.2.0", 15, "res://content/courses/drift_zones/emerald_rally.json")
	_validate_course("canyon_voltage", "0.2.0", 23, "res://content/courses/drift_zones/canyon_voltage.json")
	_validate_course("metro_sunset", "0.1.0", 19, "res://content/courses/drift_zones/metro_sunset.json")
	_validate_course("stormpeak_finale", "0.2.0", 27, "res://content/courses/drift_zones/stormpeak_finale.json")
	print("DRIFT_ZONES_FIVE_SUMMARY checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

func _validate_course(course_slug: String, expected_revision: String, expected_span_count: int, drift_path: String) -> void:
	for spacing in [0.5, 8.0]:
		var road_text := FileAccess.get_file_as_string("res://content/courses/%s.json" % course_slug)
		var road_result := RoadSourceDocument.parse_json(road_text)
		_check(road_result, bool(road_result["ok"]), course_slug + ".road.valid." + str(spacing))
		if not bool(road_result["ok"]):
			return
		var road: RoadSourceDocument = road_result["document"]
		var table_result: Dictionary = RoadArcSampler.build_uniform_table(road, spacing)
		_check(table_result, bool(table_result["ok"]), course_slug + ".table.valid." + str(spacing))
		if not bool(table_result["ok"]):
			return
		var table: RoadArcSampler.Table = table_result["table"]
		var config_text := FileAccess.get_file_as_string(drift_path)
		var config: Variant = JSON.parse_string(config_text)
		_check(null, config is Dictionary, course_slug + ".config.json." + str(spacing))
		if not (config is Dictionary):
			return
		var result: Dictionary = CourseDriftZones.resolve(road, table, config)
		_check(result, bool(result["ok"]), course_slug + ".policy.valid." + str(spacing))
		if not bool(result["ok"]):
			print("POLICY_ERROR ", course_slug, spacing, result)
			continue
		var policy: CourseDriftZones = result["policy"]
		_check(null, policy.zones().size() >= 2 and policy.zones().size() <= 4, course_slug + ".zone_count." + str(spacing))
		for zone in policy.zones():
			print("ZONE ", course_slug, " spacing=", spacing, " ", zone.to_dictionary(), " start_s=", zone.start_s, " end_s=", zone.end_s, " delta=", zone.heading_delta_deg)
			_check(null, policy.lookup(zone.start_s) == zone, course_slug + "." + zone.turn_id + ".start_inclusive." + str(spacing))
			# Half-open: the end station belongs to no zone or to an adjacent one.
			_check(null, policy.lookup(zone.end_s) != zone, course_slug + "." + zone.turn_id + ".end_exclusive." + str(spacing))
			# Wrap checks probe the zone midpoint: start_s +/- length is not
			# exactly representable, so its modulo can land one ulp before start_s.
			var middle: float = (zone.start_s + zone.end_s) * 0.5
			_check(null, policy.lookup(middle + table.total_length_m) == zone, course_slug + "." + zone.turn_id + ".positive_wrap." + str(spacing))
			_check(null, policy.lookup(middle - table.total_length_m) == zone, course_slug + "." + zone.turn_id + ".negative_wrap." + str(spacing))
		# seam gaps
		_check(null, policy.lookup(0.0) == null, course_slug + ".zero_untagged." + str(spacing))
		_check(null, policy.lookup(table.total_length_m - 0.01) == null, course_slug + ".end_gap_untagged." + str(spacing))
		_check(null, policy.lookup(table.total_length_m) == null, course_slug + ".seam_untagged." + str(spacing))
		# source identity
		_check(null, road.revision == expected_revision and road.span_count == expected_span_count, course_slug + ".source_identity." + str(spacing))
		# turn sign vs measured delta
		for zone in policy.zones():
			var expected_sign := 1 if zone.heading_delta_deg >= 0.0 else -1
			_check(null, zone.turn_sign == expected_sign, course_slug + "." + zone.turn_id + ".sign_matches_heading." + str(spacing))

func _check(result: Variant, condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		print("FAIL ", label, " ", result)