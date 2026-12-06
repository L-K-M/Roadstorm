extends SceneTree
## Course scenery source lab: six-course cohort, CourseProgress integration,
## determinism, schema/loader parity, reshape behaviour and negative controls
## for CourseScenerySource. Exit 0 only when every check passes; exit 1
## otherwise. No rendering, physics or file writes except --summary-out.

const Support := preload("res://tools/course_scenery_source_lab/scenery_lab_support.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")

const EXPECTED_WARNINGS := {
	"riviera_run": [],
	"alpine_switchback": [],
	"emerald_rally": [],
	"canyon_voltage": [],
	"metro_sunset": [],
	"stormpeak_finale": [],
}

var _roads := {}
var _hashes := {}


func _initialize() -> void:
	var summary_out := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			summary_out = argument.trim_prefix("--summary-out=")
	var results: Array = []
	var total_checks := 0
	var total_failures := 0
	for case_result in [
		_case_cohort(), _case_determinism(), _case_schema_parity(),
		_case_negative_controls(), _case_reshape(),
	]:
		var result: Dictionary = case_result
		results.append(result)
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print("COURSE_SCENERY_SOURCE_LAB_CASE ", JSON.stringify({
			"case": result["case"], "checks": result["checks"],
			"checks_failed": result["checks_failed"], "failures": result["failures"],
		}))
	var summary := {
		"schema": "roadstorm.course_scenery_source_lab.v1",
		"pass": total_failures == 0,
		"checks": total_checks,
		"checks_failed": total_failures,
		"hashes": _hashes,
		"cases": results,
		"scope": "scenery recipe contract and loader evidence only; no landmark art, spectacle runtime, rendering or M5/M7 acceptance",
	}
	if not summary_out.is_empty():
		var file := FileAccess.open(summary_out, FileAccess.WRITE)
		if file == null:
			push_error("cannot write summary " + summary_out)
			quit(1)
			return
		file.store_string(JSON.stringify(summary, "  ", true) + "\n")
		file.close()
	print("COURSE_SCENERY_SOURCE_LAB_HASHES ", JSON.stringify(_hashes, "", true))
	print("COURSE_SCENERY_SOURCE_LAB_SUMMARY ", JSON.stringify({
		"pass": summary["pass"], "checks": total_checks, "checks_failed": total_failures,
	}))
	print("CHECKS_TOTAL=", total_checks, " CHECKS_FAILED=", total_failures)
	quit(0 if total_failures == 0 else 1)


func _road(p_slug: String) -> Dictionary:
	if not _roads.has(p_slug):
		_roads[p_slug] = Support.road_from_dictionary(Support.decode(Support.road_text(p_slug)))
	return _roads[p_slug]


# --- Cohort --------------------------------------------------------------------------


func _case_cohort() -> Dictionary:
	var case := Support.Case.new("six_course_cohort")
	for slug in Support.SLUGS:
		var road := _road(slug)
		case.check(bool(road["ok"]), "%s road source samples" % slug)
		if not bool(road["ok"]):
			continue
		var parsed := Scenery.parse_json(Support.recipe_text(slug))
		case.check(bool(parsed["ok"]), "%s recipe parses: %s" % [slug, str(parsed.get("error", ""))])
		if not bool(parsed["ok"]):
			continue
		var recipe: Scenery.Recipe = parsed["recipe"]
		case.equal(recipe.course_id, "course." + slug, "%s course_id matches its file" % slug)
		case.equal(recipe.set_piece_design_texts().size(), Scenery.MAJOR_SET_PIECE_COUNT, "%s lists three set pieces" % slug)
		var resolved := Scenery.resolve(recipe, road["document"], road["table"])
		case.check(bool(resolved["ok"]), "%s resolves: %s %s" % [slug, str(resolved.get("code_name", "")), str(resolved.get("error", ""))])
		if not bool(resolved["ok"]):
			continue
		var resolution: Scenery.Resolution = resolved["resolution"]
		var data := resolution.to_dictionary()
		case.equal((data["unkeyed_station_refs"] as Array).size(), 0, "%s keys every station by section" % slug)
		case.equal((data["set_pieces"] as Array).size(), 3, "%s resolves three set pieces" % slug)
		for set_piece in data["set_pieces"]:
			case.check(float(set_piece["to_s"]) > float(set_piece["from_s"]), "%s set piece %s has a positive span" % [slug, str(set_piece["set_piece_id"])])
		var warning_codes: Array = []
		for warning in resolution.warnings():
			warning_codes.append(warning["code"])
		case.equal(warning_codes, EXPECTED_WARNINGS[slug], "%s warnings" % slug)
		for landmark in data["landmarks"]:
			case.check(int(landmark["corridor_samples_tested"]) >= 0, "%s landmark %s was screened" % [slug, str(landmark["landmark_id"])])
			if landmark["side"] == Scenery.SIDE_OVERHEAD:
				case.check(int(landmark["corridor_samples_spanned"]) > 0, "%s overhead landmark %s spans the road" % [slug, str(landmark["landmark_id"])])
				case.check(float(landmark["min_vertical_margin_m"]) >= 0.0, "%s overhead landmark %s clears the road" % [slug, str(landmark["landmark_id"])])
		var placements := resolution.sign_placements()
		var expected_signs := 0
		for sign in data["signs"]:
			expected_signs += 1 + (sign["chevron_stations_s"] as Array).size()
			case.check(float(sign["warning_s"]) < float(sign["decision_s"]), "%s warning precedes %s" % [slug, str(sign["decision_id"])])
		case.equal(placements.size(), expected_signs, "%s sign placements cover warnings and chevrons" % slug)

		# Integration: the resolved gates and grid are accepted by CourseProgress.
		var frames := RoadTransportFrame.build_closed_frame_table(road["table"])
		case.check(bool(frames["ok"]), "%s closed frame table builds" % slug)
		if bool(frames["ok"]):
			var options := resolution.progress_options()
			var progress := CourseProgress.build_progress(frames["frame_table"], options)
			case.check(bool(progress["ok"]), "%s CourseProgress accepts the resolved layout: %s" % [slug, str(progress.get("error", ""))])
			if bool(progress["ok"]):
				var built: CourseProgress.Progress = progress["progress"]
				case.equal(built.gates.size(), (options[CourseProgress.OPTION_GATE_STATIONS_M] as Array).size(), "%s gate count" % slug)
				case.equal(built.start_grid.slots.size(), 8, "%s grid has eight slots" % slug)
		_hashes[slug] = {
			"recipe_sha256": recipe.canonical_sha256,
			"resolution_sha256": resolution.canonical_sha256,
		}
		case.measurements[slug] = {
			"recipe_sha256": recipe.canonical_sha256,
			"resolution_sha256": resolution.canonical_sha256,
			"total_length_m": data["total_length_m"],
			"gates": (data["race_layout"]["gate_stations_m"] as Array).size(),
			"landmarks": (data["landmarks"] as Array).size(),
			"spectacles": (data["spectacles"] as Array).size(),
			"decision_points": (data["signs"] as Array).size(),
			"warnings": warning_codes,
			"set_pieces": recipe.set_piece_design_texts(),
		}
	_check_weak_decision_geometry(case)
	return case.result()


## No committed recipe emits decision_geometry_weak since the Metro 0.2.0
## reshape (its docks right now turns about 86 degrees). Keep the warning path
## covered: a decision point authored on Metro's straight expressway must still
## resolve and must be reported as weak geometry.
func _check_weak_decision_geometry(p_case: Support.Case) -> void:
	var road := _road("metro_sunset")
	if not bool(road["ok"]):
		p_case.check(false, "metro_sunset road source samples for the weak-geometry control")
		return
	var document := Support.decode(Support.recipe_text("metro_sunset"))
	(document["sign_policy"]["decision_points"] as Array).push_front({
		"decision_id": "metro_sunset.dp.expressway_control",
		"at": {"section_id": "metro_sunset.02_expressway", "fraction": 0.0},
		"direction": "right", "severity": "medium", "braking_warning_m": 120.0, "chevron_count": 2,
	})
	var result := Support.run_document(document, road)
	p_case.check(bool(result.get("ok", false)), "weak-geometry control resolves: %s" % str(result.get("error", "")))
	if not bool(result.get("ok", false)):
		return
	var warnings: Array = (result["resolution"] as Scenery.Resolution).warnings()
	var codes: Array = []
	for warning in warnings:
		codes.append(warning["code"])
	p_case.equal(codes, [Scenery.WARNING_DECISION_GEOMETRY_WEAK], "a decision point on a straight is reported as weak geometry")
	if warnings.size() == 1:
		p_case.check(str(warnings[0]["message"]).contains("metro_sunset.02_expressway"), "the weak-geometry warning names the straight section")
	p_case.measurements["weak_decision_geometry_control"] = codes


# --- Determinism ---------------------------------------------------------------------


func _case_determinism() -> Dictionary:
	var case := Support.Case.new("determinism")
	var text := Support.recipe_text("riviera_run")
	var road := _road("riviera_run")
	var first := Scenery.parse_json(text)
	var second := Scenery.parse_json(text)
	case.check(bool(first["ok"]) and bool(second["ok"]), "Riviera parses twice")
	if not (bool(first["ok"]) and bool(second["ok"])):
		return case.result()
	var recipe: Scenery.Recipe = first["recipe"]
	case.equal(recipe.canonical_text(), (second["recipe"] as Scenery.Recipe).canonical_text(), "canonical text is stable")
	case.equal(recipe.canonical_sha256, (second["recipe"] as Scenery.Recipe).canonical_sha256, "recipe hash is stable")
	case.equal(Scenery.canonical_json(recipe.to_dictionary()), recipe.canonical_text(), "to_dictionary round-trips to the canonical text")

	var decoded := Support.decode(text)
	var reversed := {}
	var keys := decoded.keys()
	keys.reverse()
	for key in keys:
		reversed[key] = decoded[key]
	var reordered := Scenery.parse_document(reversed)
	case.check(bool(reordered["ok"]), "reordered recipe parses")
	if bool(reordered["ok"]):
		case.equal((reordered["recipe"] as Scenery.Recipe).canonical_sha256, recipe.canonical_sha256, "key order does not change the hash")

	var copy := recipe.to_dictionary()
	copy["status"] = "stub"
	(copy["landmarks"] as Array).clear()
	case.equal(recipe.status, "provisional", "a mutated copy does not change the recipe")
	case.equal(Scenery.canonical_json(recipe.to_dictionary()), recipe.canonical_text(), "recipe stays canonical after copy mutation")

	var resolve_a := Scenery.resolve(recipe, road["document"], road["table"])
	var resolve_b := Scenery.resolve(second["recipe"], road["document"], road["table"])
	case.check(bool(resolve_a["ok"]) and bool(resolve_b["ok"]), "Riviera resolves twice")
	if bool(resolve_a["ok"]) and bool(resolve_b["ok"]):
		var resolution: Scenery.Resolution = resolve_a["resolution"]
		case.equal(resolution.canonical_sha256, (resolve_b["resolution"] as Scenery.Resolution).canonical_sha256, "resolution hash is stable")
		var data := resolution.to_dictionary()
		(data["landmarks"] as Array).clear()
		case.equal(Scenery.canonical_json(resolution.to_dictionary()).sha256_text(), resolution.canonical_sha256, "a mutated resolution copy does not change the resolution")
		case.measurements["recipe_sha256"] = recipe.canonical_sha256
		case.measurements["resolution_sha256"] = resolution.canonical_sha256
	return case.result()


# --- Schema and loader parity --------------------------------------------------------


func _sorted(p_values: Array) -> Array:
	var values := p_values.duplicate()
	values.sort()
	return values


func _keys(p_object: Dictionary) -> Array:
	return _sorted((p_object["properties"] as Dictionary).keys())


func _case_schema_parity() -> Dictionary:
	var case := Support.Case.new("schema_loader_parity")
	var schema := Support.decode(FileAccess.get_file_as_string(Support.SCHEMA_PATH))
	var properties: Dictionary = schema["properties"]
	var defs: Dictionary = schema["$defs"]
	case.equal(_keys(schema), _sorted(Scenery.DOCUMENT_KEYS + Scenery.DOCUMENT_OPTIONAL_KEYS), "top-level keys")
	case.equal(_sorted(schema["required"]), _sorted(Scenery.DOCUMENT_KEYS), "top-level required keys")
	case.equal(properties["schema"]["const"], Scenery.SCHEMA, "schema identifier")
	case.equal(_sorted(properties["status"]["enum"]), _sorted(Scenery.STATUS_VALUES), "status values")
	case.equal(_keys(defs["environment"]), _sorted(Scenery.ENVIRONMENT_KEYS), "environment keys")
	case.equal(_keys(defs["environment"]["properties"]["sky"]), _sorted(Scenery.SKY_KEYS), "sky keys")
	case.equal(_keys(defs["environment"]["properties"]["fog"]), _sorted(Scenery.FOG_KEYS), "fog keys")
	case.equal(_keys(defs["environment"]["properties"]["sun"]), _sorted(Scenery.SUN_KEYS), "sun keys")
	case.equal(_sorted(defs["environment"]["properties"]["time_of_day"]["enum"]), _sorted(Scenery.TIME_OF_DAY_VALUES), "time of day values")
	case.equal(_sorted(defs["environment"]["properties"]["weather"]["enum"]), _sorted(Scenery.WEATHER_VALUES), "weather values")
	case.equal(_keys(defs["decision_point"]), _sorted(Scenery.DECISION_POINT_KEYS), "decision point keys")
	case.equal(_sorted(defs["decision_point"]["properties"]["severity"]["enum"]), _sorted(Scenery.SEVERITY_VALUES), "severity values")
	case.equal(_keys(properties["sign_policy"]), _sorted(Scenery.SIGN_POLICY_KEYS), "sign policy keys")
	case.equal(_keys(defs["set_piece"]), _sorted(Scenery.SET_PIECE_KEYS), "set piece keys")
	case.equal(properties["set_pieces"]["minItems"], Scenery.MAJOR_SET_PIECE_COUNT, "set piece minimum")
	case.equal(properties["set_pieces"]["maxItems"], Scenery.MAJOR_SET_PIECE_COUNT, "set piece maximum")
	case.equal(_keys(properties["audio_zones"]["items"]), _sorted(Scenery.AUDIO_ZONE_KEYS), "audio zone keys")
	case.equal(_sorted(properties["audio_zones"]["items"]["properties"]["reverb"]["enum"]), _sorted(Scenery.REVERB_VALUES), "reverb values")
	case.equal(_keys(properties["race_layout"]), _sorted(Scenery.RACE_LAYOUT_KEYS), "race layout keys")
	case.equal(_keys(properties["race_layout"]["properties"]["grid"]), _sorted(Scenery.GRID_KEYS), "grid keys")
	case.equal(_keys(properties["race_layout"]["properties"]["gates"]), _sorted(Scenery.GATES_KEYS), "gates keys")
	case.equal(_keys(defs["station_range"]), _sorted(Scenery.RANGE_KEYS), "range keys")
	var ref_shapes: Array = []
	for branch in defs["station_ref"]["oneOf"]:
		ref_shapes.append(_keys(branch))
	case.equal(ref_shapes, [
		[Scenery.REF_STATION_M],
		_sorted([Scenery.REF_FRACTION, Scenery.REF_SECTION_ID]),
		_sorted([Scenery.REF_OFFSET_M, Scenery.REF_SECTION_ID]),
	], "station reference shapes")

	var landmark_variants: Array = properties["landmarks"]["items"]["oneOf"]
	case.equal(_keys(landmark_variants[0]), _sorted(Scenery.LANDMARK_KEYS), "roadside landmark keys")
	case.equal(_keys(landmark_variants[1]), _sorted(Scenery.LANDMARK_KEYS + Scenery.LANDMARK_OVERHEAD_KEYS), "overhead landmark keys")
	case.equal(_sorted(landmark_variants[0]["properties"]["kind"]["enum"]), _sorted(Scenery.LANDMARK_KINDS), "landmark kinds")
	case.equal(_keys(landmark_variants[0]["properties"]["footprint_m"]), _sorted(Scenery.FOOTPRINT_KEYS), "footprint keys")

	var spectacle_kinds := []
	for variant in properties["spectacles"]["items"]["oneOf"]:
		var mode := str(variant["properties"]["mode"]["const"])
		case.equal(_keys(variant), _sorted(Scenery.SPECTACLE_KEYS + (Scenery.MODE_KEYS[mode] as Array)), "%s spectacle keys" % mode)
		var kinds: Array = []
		for kind in Scenery.SPECTACLE_KIND_MODES:
			if (Scenery.SPECTACLE_KIND_MODES[kind] as Array).has(mode):
				kinds.append(kind)
		case.equal(_sorted(variant["properties"]["kind"]["enum"]), _sorted(kinds), "%s spectacle kinds" % mode)
		spectacle_kinds += kinds
		var placements: Array = variant["properties"]["placement"]["oneOf"]
		case.equal(_keys(placements[0]), _sorted(Scenery.PLACEMENT_KEYS), "%s roadside placement keys" % mode)
		case.equal(_keys(placements[1]), _sorted(Scenery.PLACEMENT_KEYS + Scenery.PLACEMENT_OVERHEAD_KEYS), "%s overhead placement keys" % mode)
	var unique_kinds := {}
	for kind in spectacle_kinds:
		unique_kinds[kind] = true
	case.equal(_sorted(unique_kinds.keys()), _sorted(Scenery.SPECTACLE_KINDS), "every spectacle kind has a mode")

	var generators: Array = []
	for variant in properties["generator_overrides"]["items"]["oneOf"]:
		var generator := str(variant["properties"]["generator"]["const"])
		generators.append(generator)
		var allowed: Array = []
		for key in Scenery.OVERRIDE_GENERATOR_OPTION_KEYS[generator]:
			if not Scenery.OVERRIDE_SELECTION_KEYS.has(key):
				allowed.append(key)
		case.equal(_keys(variant["properties"]["options"]), _sorted(allowed), "%s override option keys" % generator)
		case.check(CourseSceneBaker.OPTION_KEYS.has(generator), "%s is a CourseSceneBaker generator key" % generator)
	case.equal(_sorted(generators), _sorted(Scenery.OVERRIDE_GENERATOR_OPTION_KEYS.keys()), "override generators")

	for variant in properties["camera_hints"]["items"]["oneOf"]:
		var kind := str(variant["properties"]["kind"]["const"])
		case.equal(_keys(variant), _sorted(Scenery.CAMERA_HINT_KEYS + (Scenery.CAMERA_HINT_KIND_KEYS[kind] as Array)), "%s camera hint keys" % kind)
	return case.result()


# --- Negative controls ---------------------------------------------------------------


func _control(p_case: Support.Case, p_name: String, p_result: Dictionary, p_expected: String) -> void:
	p_case.equal(str(p_result.get("code_name", "none")), p_expected, "control %s" % p_name)
	p_case.check(not bool(p_result.get("ok", true)), "control %s is refused" % p_name)
	p_case.measurements[p_name] = {
		"code_name": p_result.get("code_name", "none"), "error": p_result.get("error", ""),
	}


func _move_decision_first(p_document: Dictionary) -> void:
	var decisions: Array = p_document["sign_policy"]["decision_points"]
	decisions.push_front({
		"decision_id": "riviera.dp.coast_sweeper", "at": {"section_id": "riviera.02_coast_sweeper_west", "fraction": 0.0},
		"direction": "right", "severity": "medium", "braking_warning_m": 400.0, "chevron_count": 2,
	})


func _swap_decisions(p_document: Dictionary) -> void:
	var decisions: Array = p_document["sign_policy"]["decision_points"]
	var first: Variant = decisions[0]
	decisions[0] = decisions[1]
	decisions[1] = first


func _rename_two_refs(p_document: Dictionary) -> void:
	p_document["landmarks"][0]["range"]["from"]["section_id"] = "riviera.01_start_old"
	p_document["race_layout"]["grid"]["section_id"] = "riviera.18_grid_old"


func _case_negative_controls() -> Dictionary:
	var case := Support.Case.new("negative_controls")
	var base := Support.decode(Support.recipe_text("riviera_run"))
	var road := _road("riviera_run")
	var controls: Array = [
		["unknown_top_level_key", func(d: Dictionary) -> void: d["scenery_mood"] = "sunny", "unknown_key"],
		["unknown_landmark_key", func(d: Dictionary) -> void: d["landmarks"][0]["colour"] = "blue", "unknown_key"],
		["unknown_generator_option", func(d: Dictionary) -> void: d["generator_overrides"][1]["options"]["tree_colour"] = 1.0, "unknown_key"],
		["selection_option_override", func(d: Dictionary) -> void: d["generator_overrides"][2]["options"]["cliff_section_ids"] = "x", "unknown_key"],
		["unknown_spectacle_key", func(d: Dictionary) -> void: d["spectacles"][0]["cooldown_s"] = 5.0, "unknown_key"],
		["fraction_out_of_range", func(d: Dictionary) -> void: d["landmarks"][0]["range"]["to"]["fraction"] = 1.5, "out_of_range_station"],
		["negative_station", func(d: Dictionary) -> void: d["race_layout"]["gates"]["anchors"].append({"station_m": -5.0}), "out_of_range_station"],
		["offset_beyond_section", func(d: Dictionary) -> void: d["landmarks"][0]["range"]["to"] = {"section_id": "riviera.01_start", "offset_m": 9999.0}, "out_of_range_station"],
		["station_beyond_course", func(d: Dictionary) -> void: d["race_layout"]["gates"]["anchors"].append({"station_m": 99999.0}), "out_of_range_station"],
		["warning_before_course_start", _move_decision_first, "out_of_range_station"],
		["landmark_in_corridor", func(d: Dictionary) -> void: d["landmarks"][0]["lateral_offset_m"] = 2.0, "landmark_in_corridor"],
		["landmark_hits_other_road", func(d: Dictionary) -> void: d["landmarks"][4]["lateral_offset_m"] = 30.0, "landmark_in_corridor"],
		["overhead_landmark_too_low", func(d: Dictionary) -> void: d["landmarks"][3]["clearance_m"] = 3.0, "landmark_in_corridor"],
		["overhead_landmark_off_road", func(d: Dictionary) -> void: d["landmarks"][3]["lateral_offset_m"] = 200.0, "bad_value"],
		["spectacle_in_corridor", func(d: Dictionary) -> void: d["spectacles"][0]["placement"]["lateral_offset_m"] = 5.0, "spectacle_in_corridor"],
		["overhead_spectacle_too_low", func(d: Dictionary) -> void: d["spectacles"][2]["placement"]["clearance_m"] = 4.0, "spectacle_in_corridor"],
		["stale_recipe_references", _rename_two_refs, "stale_reference"],
		["backward_range", func(d: Dictionary) -> void: d["landmarks"][0]["range"] = {"from": {"section_id": "riviera.01_start", "fraction": 0.85}, "to": {"section_id": "riviera.01_start", "fraction": 0.15}}, "bad_station_range"],
		["trigger_zone_too_short", func(d: Dictionary) -> void: d["spectacles"][2]["trigger_zone"]["to"]["fraction"] = 0.02, "bad_station_range"],
		["duplicate_record_id", func(d: Dictionary) -> void: d["spectacles"][0]["spectacle_id"] = "riviera.lm.beach", "duplicate_id"],
		["two_set_pieces", func(d: Dictionary) -> void: d["set_pieces"].pop_back(), "set_piece_invalid"],
		["set_piece_unknown_member", func(d: Dictionary) -> void: d["set_pieces"][0]["landmark_ids"].append("riviera.lm.missing"), "unknown_record_reference"],
		["set_piece_shared_member", func(d: Dictionary) -> void: d["set_pieces"][1]["landmark_ids"].append("riviera.lm.beach"), "set_piece_invalid"],
		["camera_target_missing", func(d: Dictionary) -> void: d["camera_hints"][0]["target_id"] = "riviera.sp.missing", "unknown_record_reference"],
		["unknown_landmark_kind", func(d: Dictionary) -> void: d["landmarks"][0]["kind"] = "castle", "bad_value"],
		["kind_mode_mismatch", func(d: Dictionary) -> void: d["spectacles"][0]["kind"] = "aircraft", "bad_value"],
		["missing_mode", func(d: Dictionary) -> void: d["spectacles"][0].erase("mode"), "missing_key"],
		["conflicting_override", func(d: Dictionary) -> void: d["generator_overrides"].append({"override_id": "riviera.go.extra_trees", "generator": "tree", "range": {"from": {"section_id": "riviera.05_village_tight_left", "fraction": 0.0}, "to": {"section_id": "riviera.07_acceleration_straight", "fraction": 0.5}}, "options": {"tree_spacing_m": 10.0}}), "conflicting_override"],
		["overlapping_audio_zones", func(d: Dictionary) -> void: d["audio_zones"][0]["range"]["to"] = {"section_id": "riviera.03_village_approach", "fraction": 0.5}, "overlapping_zone"],
		["overlapping_camera_hints", func(d: Dictionary) -> void: d["camera_hints"][3]["range"]["from"] = {"section_id": "riviera.07_acceleration_straight", "fraction": 0.5}, "overlapping_zone"],
		["missing_decision_point", func(d: Dictionary) -> void: d["sign_policy"]["decision_points"].remove_at(1), "sign_policy_invalid"],
		["contradictory_direction", func(d: Dictionary) -> void: d["sign_policy"]["decision_points"][1]["direction"] = "right", "sign_policy_invalid"],
		["warning_before_previous_decision", func(d: Dictionary) -> void: d["sign_policy"]["decision_points"][1]["braking_warning_m"] = 100.0, "sign_policy_invalid"],
		["decisions_out_of_order", _swap_decisions, "sign_policy_invalid"],
		["grid_section_untagged", func(d: Dictionary) -> void: d["race_layout"]["grid"]["section_id"] = "riviera.17_return_sweeper_north", "race_layout_invalid"],
		["gate_anchor_in_grid", func(d: Dictionary) -> void: d["race_layout"]["gates"]["anchors"].append({"section_id": "riviera.18_start_return", "fraction": 0.95}), "race_layout_invalid"],
		["grid_too_small", func(d: Dictionary) -> void: d["race_layout"]["grid"]["rows"] = 3, "race_layout_invalid"],
		["wrong_schema", func(d: Dictionary) -> void: d["schema"] = "roadstorm.course_scenery.v0", "wrong_schema"],
		["missing_top_level_key", func(d: Dictionary) -> void: d.erase("camera_hints"), "missing_key"],
	]
	for control in controls:
		var document := base.duplicate(true)
		(control[1] as Callable).call(document)
		var result := Support.run_document(document, road)
		_control(case, str(control[0]), result, str(control[2]))
		if str(control[0]) == "stale_recipe_references":
			var stale: Array = result.get("diagnostic", {}).get("stale_references", [])
			case.equal(stale.size(), 2, "every stale recipe reference is listed")
		if str(control[0]) == "landmark_hits_other_road":
			var section := str(result.get("diagnostic", {}).get("section_id", ""))
			case.check(section != "riviera.16_sea_view_straight" and not section.is_empty(),
				"the sea vista intersects another stretch of road (%s), proving the whole-course check" % section)
		if str(control[0]) == "missing_decision_point":
			var missing: Array = result.get("diagnostic", {}).get("missing", [])
			case.check(missing.size() == 1 and str(missing[0]["section_id"]) == "riviera.05_village_tight_left",
				"the uncovered tight corner is named")

	var text := Support.recipe_text("riviera_run")
	var text_controls: Array = [
		["duplicate_json_key", text.replace("\"status\": \"provisional\",", "\"status\": \"provisional\",\n  \"status\": \"stub\",")],
		["exponent_number", text.replace("\"height_m\": 3.0", "\"height_m\": 3e0")],
		["nonfinite_number", text.replace("\"height_m\": 3.0", "\"height_m\": NaN")],
		["seven_fraction_digits", text.replace("\"height_m\": 3.0", "\"height_m\": 3.0000001")],
	]
	for control in text_controls:
		case.check(str(control[1]) != text, "text control %s mutates the text" % str(control[0]))
		_control(case, str(control[0]), Scenery.parse_json(control[1]), "invalid_json_text")
	_control(case, "text_not_a_string", Scenery.parse_json(42), "invalid_json_text")
	_control(case, "not_an_object", Scenery.parse_document([1, 2]), "not_an_object")

	var recipe: Scenery.Recipe = Scenery.parse_json(text)["recipe"]
	var alpine := _road("alpine_switchback")
	_control(case, "course_mismatch", Scenery.resolve(recipe, alpine["document"], alpine["table"]), "course_mismatch")
	var coarse := Support.road_from_dictionary(Support.decode(Support.road_text("riviera_run")), 8.0)
	_control(case, "coarse_corridor_table", Scenery.resolve(recipe, coarse["document"], coarse["table"]), "bad_input")
	_control(case, "foreign_table", Scenery.resolve(recipe, road["document"], alpine["table"]), "bad_input")
	_control(case, "not_a_recipe", Scenery.resolve({}, road["document"], road["table"]), "bad_input")
	return case.result()


# --- Reshape behaviour ---------------------------------------------------------------


func _case_reshape() -> Dictionary:
	var case := Support.Case.new("reshape_and_stale_references")
	var text := Support.recipe_text("riviera_run")
	var recipe: Scenery.Recipe = Scenery.parse_json(text)["recipe"]
	var original := _road("riviera_run")
	var baseline: Scenery.Resolution = Scenery.resolve(recipe, original["document"], original["table"])["resolution"]

	# A reshape that renames a section: every reference to it is listed.
	var renamed := Support.decode(Support.road_text("riviera_run"))
	renamed["revision"] = "0.2.0"
	renamed["sections"][11]["section_id"] = "riviera.12_cliff_tunnel_v2"
	var renamed_road := Support.road_from_dictionary(renamed)
	case.check(bool(renamed_road["ok"]), "renamed road samples")
	var stale := Scenery.resolve(recipe, renamed_road["document"], renamed_road["table"])
	_control(case, "section_renamed_by_reshape", stale, "stale_reference")
	var listed: Array = stale.get("diagnostic", {}).get("stale_references", [])
	var expected_count := text.count("\"section_id\": \"riviera.12_cliff_tunnel\"")
	case.equal(listed.size(), expected_count, "every reference to the renamed section is reported")
	for entry in listed:
		case.equal(str(entry["section_id"]), "riviera.12_cliff_tunnel", "stale entry names the removed section")
	case.measurements["stale_reference_count"] = listed.size()

	# A reshape that keeps section IDs: keyed references follow their sections.
	var scaled := Support.decode(Support.road_text("riviera_run"))
	scaled["revision"] = "0.2.0"
	for knot in scaled["knots"]:
		for key in ["anchor", "handle_in", "handle_out"]:
			var point: Array = knot[key]
			knot[key] = [float(point[0]) * 1.05, float(point[1]) * 1.05, float(point[2]) * 1.05]
	var scaled_road := Support.road_from_dictionary(scaled)
	case.check(bool(scaled_road["ok"]), "scaled road samples")
	var moved := Scenery.resolve(recipe, scaled_road["document"], scaled_road["table"])
	case.check(bool(moved["ok"]), "keyed recipe resolves on the reshaped road: %s" % str(moved.get("error", "")))
	if bool(moved["ok"]):
		var resolution: Scenery.Resolution = moved["resolution"]
		var codes: Array = []
		for warning in resolution.warnings():
			codes.append(warning["code"])
		case.check(codes.has(Scenery.WARNING_ROAD_REVISION_CHANGED), "the revision change is reported")
		var before: Dictionary = baseline.to_dictionary()["landmarks"][0]
		var after: Dictionary = resolution.to_dictionary()["landmarks"][0]
		var expected_anchor := float(before["anchor_s"]) * 1.05
		case.check(absf(float(after["anchor_s"]) - expected_anchor) <= 2.0,
			"the beach anchor follows its section (%s vs %s)" % [str(after["anchor_s"]), str(expected_anchor)])
		case.check(resolution.canonical_sha256 != baseline.canonical_sha256, "the resolution hash changes with the road")
		case.measurements["scaled_total_length_m"] = resolution.to_dictionary()["total_length_m"]
	return case.result()
