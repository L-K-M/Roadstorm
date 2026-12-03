extends SceneTree
## Headless race-minimap validation (roadmap J31, PLAN.md M5.5 slice).
##
## Run from an isolated, imported project copy:
##   godot --headless --fixed-fps 60 --path <project> \
##       --script res://tools/minimap_lab/validate_minimap_lab.gd
##
## Exercises `src/presentation/race_minimap.gd` through its scene and public
## API with the committed Riviera Run samples: scene contract, course and
## station mapping (closed wrap, open extrapolation, world positions), input
## refusals with atomicity, HUD scale, leader rules, slot shapes, the four
## layout cases (960x540 player panel at 100%/150% and the three-player spare
## quadrant at 100%/150%) asserted from live Control rects, determinism, no
## node churn, and race simulation digests stepped with and without the widget.
##
## `--expect-failure` additionally builds a deliberately defective minimap (a
## widget narrower than its tags and a 12 px tag font) and runs the same rect
## checks on it, so the run must exit nonzero through real detections. The
## main checks are reported separately and must still pass.
##
## Scope: structural checks under the headless dummy renderer. Pixels are
## covered by render_minimap_proof.gd; neither proves visual approval,
## readability for players, integration or M5.5 acceptance.

const Support := preload("res://tools/minimap_lab/minimap_lab_support.gd")
const MinimapScript := preload("res://src/presentation/race_minimap.gd")
const CourseProgressScript := preload("res://src/course/course_progress.gd")

const EXPECTED_VERSION := {"major": 4, "minor": 7, "patch": 2, "status": "stable", "build": "official"}
const EXPECTED_COMMIT_PREFIX := "ed1daf0bf"
const PROBE_SIZE := Vector2(240.0, 160.0)
const POINT_EPSILON := 1.0e-3
const CHURN_UPDATES := 120
const INJECTED_RECT := Rect2(100.0, 100.0, 28.0, 20.0)
const INJECTED_FONT_PX := 12

var _main := Support.Recorder.new()
var _injected := Support.Recorder.new()
var _expect_failure := false
var _summary := {}
var _holder: Control = null


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument == "--expect-failure":
			_expect_failure = true
		else:
			print("unknown argument: ", argument)
			quit(2)
			return
	call_deferred("_run")


func _run() -> void:
	_holder = Control.new()
	_holder.name = "MinimapLabHolder"
	_holder.size = Support.WINDOW_1080P
	root.add_child(_holder)

	_check_engine()
	_main.group = "course"
	var loaded := Support.load_riviera_progress()
	if not _main.check(bool(loaded.get("ok", false)), "riviera_progress_loaded", str(loaded.get("error", ""))):
		_finish()
		return
	var progress: CourseProgress.Progress = loaded["progress"]
	_check_course(progress, str(loaded["source_sha256"]))
	_check_scene_contract()
	_check_set_course(progress)
	_check_station_mapping(progress)
	_check_open_route()
	_check_update_refusals(progress)
	_check_scale(progress)
	_check_leader_rules(progress)
	_check_shapes(progress)
	_check_cases(progress)
	_check_determinism_and_churn(progress)
	_check_simulation_digests(progress)
	if _expect_failure:
		_run_injected_defect(progress)
	_finish()


# --- Groups ------------------------------------------------------------------


func _check_engine() -> void:
	_main.group = "engine"
	var info := Engine.get_version_info()
	var ok := true
	for key: String in EXPECTED_VERSION:
		ok = ok and info.get(key) == EXPECTED_VERSION[key]
	ok = ok and str(info.get("hash", "")).begins_with(EXPECTED_COMMIT_PREFIX)
	_main.check(ok, "engine_pinned", str(info))
	_summary["engine"] = str(info.get("string", ""))


func _check_course(p_progress: CourseProgress.Progress, p_source_sha: String) -> void:
	_main.group = "course"
	_main.check(p_progress.closed, "riviera_closed")
	_main.check(p_progress.lap_length_m > 3000.0 and p_progress.lap_length_m < 4200.0, "riviera_lap_length",
		str(p_progress.lap_length_m))
	_main.check(p_progress.progress_sample_count > 100, "riviera_sample_count", str(p_progress.progress_sample_count))
	_summary["course"] = {
		"course_id": p_progress.course_id,
		"revision": p_progress.revision,
		"source_sha256": p_source_sha,
		"sample_spacing_m": Support.GAME_SAMPLE_SPACING_M,
		"progress_sample_count": p_progress.progress_sample_count,
		"lap_length_m": p_progress.lap_length_m,
	}


func _check_scene_contract() -> void:
	_main.group = "scene"
	var minimap := Support.instantiate_minimap()
	if not _main.check(minimap != null, "scene_instantiates_race_minimap"):
		return
	_main.check(minimap.get_script() == MinimapScript, "scene_uses_widget_script")
	_main.check(minimap.mouse_filter == Control.MOUSE_FILTER_IGNORE, "widget_ignores_mouse")
	_holder.add_child(minimap)
	var names: Array[String] = []
	for label in Support.tag_labels(minimap):
		names.append(String(label.name))
		_main.check(label.mouse_filter == Control.MOUSE_FILTER_IGNORE, "tag_ignores_mouse", String(label.name))
		_main.check(not label.visible, "tag_hidden_without_cars", String(label.name))
	names.sort()
	var expected_names: Array[String] = ["LeaderTag"]
	for index in range(MinimapScript.MAX_CARS):
		expected_names.append("OtherTag%d" % (index + 1))
	for index in range(MinimapScript.MAX_LOCAL_PLAYERS):
		expected_names.append("PlayerTag%d" % (index + 1))
	expected_names.sort()
	_main.check(names == expected_names, "tag_pool", str(names))
	_main.check(minimap.get_label_mode() == MinimapScript.LabelMode.COMPACT, "compact_by_default")
	_main.check(not minimap.has_course(), "no_course_initially")
	_main.check(str(minimap.snapshot().get("schema", "")) == "roadstorm.race_minimap.snapshot.v1", "snapshot_schema")
	minimap.free()


func _check_set_course(p_progress: CourseProgress.Progress) -> void:
	_main.group = "set_course"
	var minimap := _probe_minimap()
	var samples := p_progress.progress_samples
	_main.check(minimap.set_course(samples), "riviera_accepted", minimap.get_last_error())
	var accepted := minimap.snapshot()
	_main.check(bool(accepted["closed"]), "closed_from_roles")
	_main.check(int(accepted["sample_count"]) == p_progress.progress_sample_count, "sample_count")
	_main.check(is_equal_approx(float(accepted["lap_length_m"]), p_progress.lap_length_m), "lap_length")
	_main.check(float(accepted["map_scale_px_per_m"]) > 0.0, "map_scale_positive")

	# The widget copies values: clearing the caller's array changes nothing.
	samples.clear()
	minimap.size = PROBE_SIZE + Vector2.ONE
	minimap.size = PROBE_SIZE
	_main.check(minimap.snapshot() == accepted, "samples_copied_not_referenced")

	var first: CourseProgress.ProgressSample = p_progress.progress_sample(0)
	var reversed := p_progress.progress_samples
	reversed.reverse()
	var refusals := {
		"empty": [],
		"single_sample": [first],
		"non_sample_element": [first, "not a sample"],
		"dictionary_element": [first, first.to_dictionary()],
		"reversed_order": reversed,
		"mixed_roles": [
			_sample(0, 0.0, Vector3.ZERO, MinimapScript.ROLE_CLOSED_START),
			_sample(1, 10.0, Vector3(0.0, 0.0, -10.0), MinimapScript.ROLE_OPEN_END),
		],
		"interior_roles": [
			_sample(0, 0.0, Vector3.ZERO, "interior"),
			_sample(1, 10.0, Vector3(0.0, 0.0, -10.0), "interior"),
		],
		"nonzero_start": [
			_sample(0, 5.0, Vector3.ZERO, MinimapScript.ROLE_OPEN_START),
			_sample(1, 10.0, Vector3(0.0, 0.0, -10.0), MinimapScript.ROLE_OPEN_END),
		],
		"duplicate_station": [
			_sample(0, 0.0, Vector3.ZERO, MinimapScript.ROLE_OPEN_START),
			_sample(1, 0.0, Vector3(0.0, 0.0, -10.0), MinimapScript.ROLE_OPEN_END),
		],
		"nonfinite_position": [
			_sample(0, 0.0, Vector3.ZERO, MinimapScript.ROLE_OPEN_START),
			_sample(1, 10.0, Vector3(NAN, 0.0, -10.0), MinimapScript.ROLE_OPEN_END),
		],
		"no_planar_extent": [
			_sample(0, 0.0, Vector3.ZERO, MinimapScript.ROLE_OPEN_START),
			_sample(1, 10.0, Vector3(0.0, 10.0, 0.0), MinimapScript.ROLE_OPEN_END),
		],
	}
	for case_name: String in refusals:
		var before := minimap.snapshot()
		var refused := not minimap.set_course(refusals[case_name])
		_main.check(refused and not minimap.get_last_error().is_empty(), "refuses_" + case_name, minimap.get_last_error())
		_main.check(minimap.snapshot() == before, "atomic_" + case_name)
	minimap.free()


func _check_station_mapping(p_progress: CourseProgress.Progress) -> void:
	_main.group = "mapping"
	var minimap := _probe_minimap()
	minimap.set_course(p_progress.progress_samples)
	var lap := p_progress.lap_length_m
	var count := p_progress.progress_sample_count
	for index: int in [0, floori(count / 4.0), floori(count / 2.0), floori(count * 0.75), count - 1]:
		var sample: CourseProgress.ProgressSample = p_progress.progress_sample(index)
		var by_station := _center(minimap, {"station_m": sample.station_s})
		var by_world := _center(minimap, {"world_position": sample.position})
		_main.check(by_station.distance_to(by_world) <= POINT_EPSILON, "station_matches_world_%d" % index,
			"%s vs %s" % [by_station, by_world])
		var wrapped := _center(minimap, {"station_m": sample.station_s + lap})
		_main.check(by_station.distance_to(wrapped) <= POINT_EPSILON, "closed_wrap_%d" % index)
		if index < count - 1:
			var following: CourseProgress.ProgressSample = p_progress.progress_sample(index + 1)
			var midpoint := _center(minimap, {"station_m": (sample.station_s + following.station_s) * 0.5})
			var expected := (by_station + _center(minimap, {"station_m": following.station_s})) * 0.5
			_main.check(midpoint.distance_to(expected) <= POINT_EPSILON, "interpolates_%d" % index)
	var start := _center(minimap, {"station_m": 0.0})
	_main.check(start.distance_to(_center(minimap, {"station_m": lap})) <= POINT_EPSILON, "seam_end_equals_start")
	_main.check(start.distance_to(_center(minimap, {"station_m": -lap})) <= POINT_EPSILON, "negative_station_wraps")
	_main.check(start.distance_to(_center(minimap, {"station_m": 0})) <= POINT_EPSILON, "integer_station_accepted")
	var tick: Dictionary = minimap.snapshot()["start_finish"]
	var tick_mid := (Vector2(tick["a"][0], tick["a"][1]) + Vector2(tick["b"][0], tick["b"][1])) * 0.5
	_main.check(tick_mid.distance_to(start) <= POINT_EPSILON, "start_tick_at_station_zero", "%s vs %s" % [tick_mid, start])

	# Orientation: world +X right, world +Z down (world -Z up).
	var extremes := _extreme_samples(p_progress)
	var west := _center(minimap, {"world_position": extremes["min_x"]})
	var east := _center(minimap, {"world_position": extremes["max_x"]})
	var north := _center(minimap, {"world_position": extremes["min_z"]})
	var south := _center(minimap, {"world_position": extremes["max_z"]})
	_main.check(west.x < east.x, "world_x_right", "%s %s" % [west, east])
	_main.check(north.y < south.y, "world_minus_z_up", "%s %s" % [north, south])
	# Uniform fit: inside the map rect and tight on the limiting axis.
	var map_values: Array = minimap.snapshot()["map_rect"]
	var map_rect := Rect2(map_values[0], map_values[1], map_values[2], map_values[3])
	var span := Vector2(east.x - west.x, south.y - north.y)
	_main.check(Support.rect_encloses(map_rect, Rect2(Vector2(west.x, north.y), span)), "course_fits_map_rect",
		"%s in %s" % [span, map_rect])
	_main.check(absf(span.x - map_rect.size.x) <= 0.5 or absf(span.y - map_rect.size.y) <= 0.5, "fit_is_tight",
		"%s vs %s" % [span, map_rect.size])
	_summary["probe_map"] = {"map_rect": map_values, "course_span_px": [span.x, span.y]}
	minimap.free()


func _check_open_route() -> void:
	_main.group = "open_route"
	# Polyline (x, z): (0,-50) -> (0,-100) -> (100,-100) -> (100,0) -> (50,0).
	var corners: Array[Vector2] = [Vector2(0, -50), Vector2(0, -100), Vector2(100, -100), Vector2(100, 0), Vector2(50, 0)]
	var samples: Array = []
	var station := 0.0
	for leg in range(corners.size() - 1):
		var from := corners[leg]
		var to := corners[leg + 1]
		var direction := (to - from).normalized()
		var steps := roundi(from.distance_to(to) / 10.0)
		for step in range(steps):
			var point := from + direction * 10.0 * float(step)
			samples.append(_sample(samples.size(), station, Vector3(point.x, 0.0, point.y), "interior", direction))
			station += 10.0
	var last_direction := (corners[-1] - corners[-2]).normalized()
	samples.append(_sample(samples.size(), station, Vector3(corners[-1].x, 0.0, corners[-1].y), "interior", last_direction))
	samples[0] = _sample(0, 0.0, Vector3(corners[0].x, 0.0, corners[0].y), MinimapScript.ROLE_OPEN_START,
		(corners[1] - corners[0]).normalized())
	samples[-1] = _sample(samples.size() - 1, station, Vector3(corners[-1].x, 0.0, corners[-1].y),
		MinimapScript.ROLE_OPEN_END, last_direction)
	var minimap := _probe_minimap()
	if not _main.check(minimap.set_course(samples), "open_route_accepted", minimap.get_last_error()):
		minimap.free()
		return
	var snapshot := minimap.snapshot()
	_main.check(not bool(snapshot["closed"]), "open_from_roles")
	var scale_px := float(snapshot["map_scale_px_per_m"])
	var start := _center(minimap, {"station_m": 0.0})
	var before := _center(minimap, {"station_m": -10.0})
	_main.check(before.distance_to(start + Vector2(0.0, 10.0 * scale_px)) <= POINT_EPSILON, "extrapolates_before_start",
		"%s vs %s" % [before, start + Vector2(0.0, 10.0 * scale_px)])
	var finish := _center(minimap, {"station_m": station})
	var after := _center(minimap, {"station_m": station + 10.0})
	_main.check(after.distance_to(finish + Vector2(-10.0 * scale_px, 0.0)) <= POINT_EPSILON, "extrapolates_after_end",
		"%s vs %s" % [after, finish + Vector2(-10.0 * scale_px, 0.0)])
	_main.check(start.distance_to(finish) > 10.0, "open_route_does_not_wrap")
	minimap.free()


func _check_update_refusals(p_progress: CourseProgress.Progress) -> void:
	_main.group = "update"
	var fresh := _probe_minimap()
	_main.check(not fresh.update([]) and not fresh.get_last_error().is_empty(), "refuses_before_course")
	fresh.free()

	var minimap := _probe_minimap()
	minimap.set_course(p_progress.progress_samples)
	var valid := Support.scenario_cars(p_progress, 2, false)
	_main.check(minimap.update(valid), "scenario_accepted", minimap.get_last_error())
	var accepted := minimap.snapshot()
	var base: Dictionary = valid[0]
	var cases := {
		"non_dictionary": [42],
		"unknown_key": [_with(base, {"station": 10.0})],
		"missing_rank": [_without(base, "position_rank")],
		"missing_slot": [_without(base, "slot")],
		"missing_is_human": [_without(base, "is_human")],
		"missing_id": [_without(base, "participant_id")],
		"both_locations": [_with(base, {"world_position": Vector3.ZERO})],
		"no_location": [_without(base, "station_m")],
		"nan_station": [_with(base, {"station_m": NAN})],
		"inf_station": [_with(base, {"station_m": INF})],
		"string_station": [_with(base, {"station_m": "10"})],
		"nonfinite_world": [_with(_without(base, "station_m"), {"world_position": Vector3(INF, 0.0, 0.0)})],
		"vector2_world": [_with(_without(base, "station_m"), {"world_position": Vector2.ZERO})],
		"empty_id": [_with(base, {"participant_id": " "})],
		"int_id": [_with(base, {"participant_id": 7})],
		"duplicate_id": [base, _with(base, {"slot": 1, "position_rank": 5})],
		"int_is_human": [_with(base, {"is_human": 1})],
		"float_slot": [_with(base, {"slot": 0.0})],
		"player_slot_high": [_with(base, {"slot": 4})],
		"player_slot_none": [_with(base, {"slot": MinimapScript.NO_SLOT})],
		"duplicate_player_slot": [base, _with(base, {"participant_id": "player.x", "position_rank": 5})],
		"other_car_with_slot": [_with(valid[2], {"slot": 0})],
		"rank_zero": [_with(base, {"position_rank": 0})],
		"rank_high": [_with(base, {"position_rank": MinimapScript.MAX_CARS + 1})],
		"float_rank": [_with(base, {"position_rank": 1.0})],
		"duplicate_rank": [base, _with(valid[2], {"position_rank": base["position_rank"]})],
		"too_many_cars": _many_cars(MinimapScript.MAX_CARS + 1),
	}
	for case_name: String in cases:
		var refused := not minimap.update(cases[case_name])
		_main.check(refused and not minimap.get_last_error().is_empty(), "refuses_" + case_name, minimap.get_last_error())
		_main.check(minimap.snapshot() == accepted, "atomic_" + case_name)

	var string_name_car := _with(base, {"participant_id": &"player.sn"})
	_main.check(minimap.update([string_name_car]), "accepts_string_name_id", minimap.get_last_error())
	_main.check(minimap.update(_many_cars(MinimapScript.MAX_CARS)), "accepts_full_field", minimap.get_last_error())
	_main.check(minimap.update([]), "accepts_empty_field", minimap.get_last_error())
	var empty := minimap.snapshot()
	_main.check((empty["markers"] as Array).is_empty() and str(empty["leader_id"]).is_empty(), "empty_field_clears_markers")
	var any_visible := false
	for row: Dictionary in empty["labels"]:
		any_visible = any_visible or bool(row["visible"])
	_main.check(not any_visible, "empty_field_hides_tags")
	minimap.free()


func _check_scale(p_progress: CourseProgress.Progress) -> void:
	_main.group = "scale"
	var minimap := _probe_minimap()
	minimap.set_course(p_progress.progress_samples)
	minimap.update(Support.scenario_cars(p_progress, 4, true))
	for value in [0.99, 1.51, 0.0, -1.0, NAN, INF]:
		var before := minimap.snapshot()
		_main.check(not minimap.set_hud_scale(value), "refuses_scale_%s" % value)
		_main.check(minimap.snapshot() == before, "atomic_scale_%s" % value)
	for value in [1.0, 1.25, 1.5]:
		_main.check(minimap.set_hud_scale(value), "accepts_scale_%s" % value, minimap.get_last_error())
		for label in Support.tag_labels(minimap):
			var font_size := label.get_theme_font_size("font_size")
			_main.check(font_size == roundi(Support.BASE_LABEL_FONT_PX * value), "tag_font_at_scale_%s" % value,
				"%s %d" % [label.name, font_size])
	minimap.free()


func _check_leader_rules(p_progress: CourseProgress.Progress) -> void:
	_main.group = "leader"
	var minimap := _probe_minimap()
	minimap.set_course(p_progress.progress_samples)
	var cars := Support.scenario_cars(p_progress, 2, false)
	minimap.update(cars)
	var snapshot := minimap.snapshot()
	_main.check(str(snapshot["leader_id"]) == "other.1", "other_car_leads", str(snapshot["leader_id"]))
	_main.check(_label_visible(minimap, "LeaderTag"), "leader_tag_visible_for_other_car")
	for marker: Dictionary in snapshot["markers"]:
		if bool(marker["leader"]):
			_main.check(float(marker["extent"]) > float(marker["body_extent"]), "leader_ring_extends_marker")

	cars = Support.scenario_cars(p_progress, 2, true)
	minimap.update(cars)
	_main.check(str(minimap.snapshot()["leader_id"]) == "player.2", "player_leads")
	_main.check(_label_visible(minimap, "LeaderTag") and _label_visible(minimap, "PlayerTag2"), "player_leader_keeps_both_tags")

	# Without rank 1 the widget never promotes another rank to leader.
	var without_leader: Array = []
	for car: Dictionary in cars:
		if int(car["position_rank"]) != 1:
			without_leader.append(car)
	minimap.update(without_leader)
	_main.check(str(minimap.snapshot()["leader_id"]).is_empty(), "no_rank_one_no_leader")
	_main.check(not _label_visible(minimap, "LeaderTag"), "no_rank_one_hides_leader_tag")

	# Standings mode: every car is numbered; a player leader reads "P2 1st".
	_main.check(minimap.set_label_mode(MinimapScript.LabelMode.STANDINGS), "standings_accepted")
	minimap.update(cars)
	_main.check(not _label_visible(minimap, "LeaderTag"), "standings_player_leader_has_no_separate_tag")
	_main.check(_label_text(minimap, "PlayerTag2") == "P2 1st", "standings_player_leader_text", _label_text(minimap, "PlayerTag2"))
	_main.check(_visible_count(minimap) == cars.size(), "standings_tags_every_car", str(_visible_count(minimap)))
	cars = Support.scenario_cars(p_progress, 2, false)
	minimap.update(cars)
	_main.check(_label_visible(minimap, "LeaderTag") and _label_text(minimap, "LeaderTag") == "1st",
		"standings_other_leader_tag")
	_main.check(_label_text(minimap, "PlayerTag1") == "P1 2nd", "standings_player_text", _label_text(minimap, "PlayerTag1"))
	_main.check(_visible_count(minimap) == cars.size(), "standings_tags_every_car_other_leader", str(_visible_count(minimap)))
	minimap.update(without_leader)
	_main.check(_visible_count(minimap) == without_leader.size(), "standings_without_leader")

	for mode in [-1, 2, 99]:
		var before := minimap.snapshot()
		_main.check(not minimap.set_label_mode(mode) and not minimap.get_last_error().is_empty(), "refuses_label_mode_%d" % mode)
		_main.check(minimap.snapshot() == before, "atomic_label_mode_%d" % mode)
	_main.check(minimap.set_label_mode(MinimapScript.LabelMode.COMPACT), "compact_accepted")
	# `without_leader` dropped the leading player, so one player tag remains.
	var remaining_players := 0
	for car: Dictionary in without_leader:
		remaining_players += 1 if bool(car["is_human"]) else 0
	_main.check(remaining_players == 1 and _visible_count(minimap) == remaining_players, "compact_tags_players_only",
		"%d tags for %d players" % [_visible_count(minimap), remaining_players])
	minimap.free()

	var ordinals := {1: "1st", 2: "2nd", 3: "3rd", 4: "4th", 8: "8th", 11: "11th", 12: "12th", 13: "13th",
		21: "21st", 22: "22nd", 23: "23rd", 101: "101st", 111: "111th"}
	for rank: int in ordinals:
		_main.check(MinimapScript.ordinal(rank) == ordinals[rank], "ordinal_%d" % rank, MinimapScript.ordinal(rank))


func _check_shapes(p_progress: CourseProgress.Progress) -> void:
	_main.group = "shapes"
	var polygons: Array[PackedVector2Array] = []
	var halo_limit := MinimapScript.BASE_HALO_RADIUS - MinimapScript.BASE_HUMAN_OUTLINE * 0.5
	for slot in range(MinimapScript.MAX_LOCAL_PLAYERS):
		var shape := MinimapScript.slot_shape(slot)
		_main.check(MinimapScript.shape_name(shape) == Support.EXPECTED_SLOT_SHAPES[slot], "slot_%d_shape" % slot,
			MinimapScript.shape_name(shape))
		var polygon := MinimapScript.marker_polygon(shape, MinimapScript.BASE_HUMAN_RADIUS)
		polygons.append(polygon)
		var reach := 0.0
		for point in polygon:
			reach = maxf(reach, point.length())
		_main.check(reach <= halo_limit, "slot_%d_inside_halo" % slot, "%s > %s" % [reach, halo_limit])
	for first in range(polygons.size()):
		for second in range(first + 1, polygons.size()):
			_main.check(not _same_polygon(polygons[first], polygons[second]), "polygons_differ_%d_%d" % [first, second])
			var color_gap := _color_gap(MinimapScript.slot_color(first), MinimapScript.slot_color(second))
			_main.check(color_gap > 0.2, "slot_colors_differ_%d_%d" % [first, second], str(color_gap))
	_main.check(MinimapScript.slot_shape(MinimapScript.NO_SLOT) == MinimapScript.MarkerShape.DOT, "no_slot_is_dot")
	_main.check(MinimapScript.slot_shape(MinimapScript.MAX_LOCAL_PLAYERS) == MinimapScript.MarkerShape.DOT, "slot_four_is_dot")
	_main.check(MinimapScript.shape_name(99) == "unknown", "unknown_shape_name")

	var minimap := _probe_minimap()
	minimap.set_course(p_progress.progress_samples)
	minimap.update(Support.scenario_cars(p_progress, 4, false))
	var player_body := 0.0
	var other_body := INF
	for marker: Dictionary in minimap.snapshot()["markers"]:
		if bool(marker["is_human"]):
			player_body = maxf(player_body, float(marker["body_extent"]))
		else:
			other_body = minf(other_body, float(marker["body_extent"]))
	_main.check(player_body > other_body * 2.0, "players_larger_than_other_cars", "%s vs %s" % [player_body, other_body])
	minimap.free()


func _check_cases(p_progress: CourseProgress.Progress) -> void:
	var rows: Array = []
	for case_id in Support.CASE_IDS:
		_main.group = case_id
		var layout := Support.case_layout(case_id)
		if not _main.check(bool(layout.get("ok", false)), "layout", str(layout.get("error", ""))):
			continue
		var panel := Control.new()
		panel.name = "Panel_" + case_id
		panel.size = layout["panel_size"]
		_holder.add_child(panel)
		var built := Support.build_case_minimap(panel, layout, p_progress)
		if _main.check(bool(built.get("ok", false)), "minimap_built", str(built.get("error", ""))):
			var result := Support.check_layout(_main, built["minimap"], layout, built["cars"])
			var smallest := 1000
			for row: Dictionary in result["labels"]:
				if bool(row["visible"]):
					smallest = mini(smallest, int(row["font_size"]))
			rows.append({
				"case_id": case_id,
				"hud_scale": layout["hud_scale"],
				"label_mode": MinimapScript.LABEL_MODE_NAMES[int(layout["label_mode"])],
				"panel_rect": _rect_row(layout["panel_rect"]),
				"minimap_rect": result["widget_rect"],
				"smallest_visible_font_px": smallest,
				"labels": result["labels"],
			})
		panel.free()
	_summary["cases"] = rows


func _check_determinism_and_churn(p_progress: CourseProgress.Progress) -> void:
	_main.group = "determinism"
	var first := _probe_minimap()
	var second := _probe_minimap()
	var cars := Support.scenario_cars(p_progress, 3, false)
	for minimap in [first, second]:
		minimap.set_hud_scale(1.5)
		minimap.set_course(p_progress.progress_samples)
		minimap.update(cars)
	_main.check(first.snapshot() == second.snapshot(), "identical_inputs_identical_layout")

	var child_ids: Array[int] = []
	for child in first.get_children():
		child_ids.append(child.get_instance_id())
	var other_cars := Support.scenario_cars(p_progress, 4, true)
	var ok := true
	for index in range(CHURN_UPDATES):
		ok = ok and first.update(cars if index % 2 == 0 else other_cars)
	_main.check(ok, "repeated_updates_accepted", first.get_last_error())
	var after_ids: Array[int] = []
	for child in first.get_children():
		after_ids.append(child.get_instance_id())
	_main.check(after_ids == child_ids, "no_node_churn", "%d -> %d children" % [child_ids.size(), after_ids.size()])
	first.free()
	second.free()


func _check_simulation_digests(p_progress: CourseProgress.Progress) -> void:
	_main.group = "simulation"
	var tuning := Support.load_tuning()
	if not _main.check(bool(tuning.get("ok", false)), "tuning_loaded", str(tuning.get("error", ""))):
		return
	var progress_before := Support.exact_digest(p_progress.to_dictionary())
	var baseline := Support.run_stepped_race(p_progress, tuning["tuning"], null)
	var minimap := Support.instantiate_minimap()
	_holder.add_child(minimap)
	minimap.size = Vector2(928.0, 508.0)
	minimap.set_label_mode(MinimapScript.LabelMode.STANDINGS)
	var course_ok := minimap.set_course(p_progress.progress_samples)
	var with_widget := Support.run_stepped_race(p_progress, tuning["tuning"], minimap)
	var control := Support.run_stepped_race(p_progress, tuning["tuning"], null)
	var progress_after := Support.exact_digest(p_progress.to_dictionary())
	_main.check(course_ok, "race_minimap_course", minimap.get_last_error())
	for result: Dictionary in [baseline, with_widget, control]:
		_main.check(bool(result.get("ok", false)), "race_ran", str(result.get("error", "")))
	if not (bool(baseline.get("ok", false)) and bool(with_widget.get("ok", false)) and bool(control.get("ok", false))):
		minimap.free()
		return
	_main.check(int(baseline["ticks"]) == Support.RACE_TICKS and int(baseline["race_ticks"]) > 0, "race_reached_running",
		"ticks %d race_ticks %d" % [baseline["ticks"], baseline["race_ticks"]])
	_main.check(int(with_widget["updates"]) == int(with_widget["ticks"]) and int(with_widget["refusals"]) == 0,
		"widget_fed_every_tick", "%d/%d refusals %d %s" % [with_widget["updates"], with_widget["ticks"], with_widget["refusals"], with_widget["first_refusal"]])
	_main.check(baseline["exact_digest"] == control["exact_digest"], "baseline_reproducible")
	_main.check(baseline["exact_digest"] == with_widget["exact_digest"], "exact_digest_unchanged_by_widget",
		"%s vs %s" % [baseline["exact_digest"], with_widget["exact_digest"]])
	_main.check(baseline["canonical_digest"] == with_widget["canonical_digest"], "canonical_digest_unchanged_by_widget")
	_main.check(progress_before == progress_after, "progress_digest_unchanged")
	var final := minimap.snapshot()
	var players := 0
	for marker: Dictionary in final["markers"]:
		players += 1 if bool(marker["is_human"]) else 0
	_main.check((final["markers"] as Array).size() == MinimapScript.MAX_CARS and players == 2, "race_markers_drawn",
		"%d markers, %d players" % [(final["markers"] as Array).size(), players])
	_main.check(not str(final["leader_id"]).is_empty(), "race_leader_marked")
	_summary["simulation"] = {
		"ticks_per_run": baseline["ticks"],
		"race_ticks": baseline["race_ticks"],
		"widget_updates": with_widget["updates"],
		"exact_digest_without_widget": baseline["exact_digest"],
		"exact_digest_with_widget": with_widget["exact_digest"],
		"exact_digest_control": control["exact_digest"],
		"canonical_digest_without_widget": baseline["canonical_digest"],
		"canonical_digest_with_widget": with_widget["canonical_digest"],
		"progress_digest_before": progress_before,
		"progress_digest_after": progress_after,
	}
	minimap.free()


func _run_injected_defect(p_progress: CourseProgress.Progress) -> void:
	_injected.group = "injected"
	var panel := Control.new()
	panel.name = "InjectedPanel"
	panel.size = Vector2(960.0, 540.0)
	_holder.add_child(panel)
	var layout := {
		"case_id": "injected",
		"hud_scale": 1.0,
		"panel_size": Vector2(960.0, 540.0),
		"panel_rect": Rect2(Vector2.ZERO, Vector2(960.0, 540.0)),
		"minimap_rect": INJECTED_RECT,
		"reserved": [],
		"player_count": 4,
		"leader_is_player": true,
		"label_mode": MinimapScript.LabelMode.COMPACT,
	}
	var built := Support.build_case_minimap(panel, layout, p_progress)
	if not _injected.check(bool(built.get("ok", false)), "injected_minimap_built", str(built.get("error", ""))):
		return
	var minimap: RaceMinimap = built["minimap"]
	var tag := minimap.get_node("PlayerTag1") as Label
	tag.add_theme_font_size_override("font_size", INJECTED_FONT_PX)
	Support.check_layout(_injected, minimap, layout, built["cars"])
	panel.free()


# --- Helpers -----------------------------------------------------------------


func _probe_minimap() -> RaceMinimap:
	var minimap := Support.instantiate_minimap()
	_holder.add_child(minimap)
	minimap.size = PROBE_SIZE
	return minimap


func _sample(
	p_index: int, p_station: float, p_position: Vector3, p_role: String, p_direction: Vector2 = Vector2(0.0, -1.0)
) -> CourseProgress.ProgressSample:
	var forward := Vector3(p_direction.x, 0.0, p_direction.y)
	var right := Vector3(-p_direction.y, 0.0, p_direction.x)
	return CourseProgressScript.ProgressSample.make(
		p_index, p_index, p_station, 0.0, p_station, 0.0, p_position, forward, right, Vector3.UP,
		12.0, 0.0, 0.0, "minimap_lab", "asphalt", p_role
	)


## Centre of a single probe car placed by `p_location`.
func _center(p_minimap: RaceMinimap, p_location: Dictionary) -> Vector2:
	var car := {"participant_id": "probe", "is_human": false, "slot": MinimapScript.NO_SLOT, "position_rank": 2}
	car.merge(p_location)
	if not p_minimap.update([car]):
		_main.check(false, "probe_update", p_minimap.get_last_error())
		return Vector2(INF, INF)
	var center: Array = p_minimap.snapshot()["markers"][0]["center"]
	return Vector2(center[0], center[1])


func _extreme_samples(p_progress: CourseProgress.Progress) -> Dictionary:
	var out := {}
	for raw in p_progress.progress_samples:
		var position: Vector3 = (raw as CourseProgress.ProgressSample).position
		if not out.has("min_x") or position.x < out["min_x"].x:
			out["min_x"] = position
		if not out.has("max_x") or position.x > out["max_x"].x:
			out["max_x"] = position
		if not out.has("min_z") or position.z < out["min_z"].z:
			out["min_z"] = position
		if not out.has("max_z") or position.z > out["max_z"].z:
			out["max_z"] = position
	return out


func _with(p_base: Dictionary, p_changes: Dictionary) -> Dictionary:
	var out := p_base.duplicate()
	for key: Variant in p_changes:
		out[key] = p_changes[key]
	return out


func _without(p_base: Dictionary, p_key: String) -> Dictionary:
	var out := p_base.duplicate()
	out.erase(p_key)
	return out


func _many_cars(p_count: int) -> Array:
	var out: Array = []
	for index in range(p_count):
		out.append({
			"participant_id": "car.%d" % index,
			"station_m": 40.0 * float(index),
			"is_human": false,
			"slot": MinimapScript.NO_SLOT,
			"position_rank": index + 1,
		})
	return out


func _label_visible(p_minimap: RaceMinimap, p_name: String) -> bool:
	var label := p_minimap.get_node_or_null(p_name) as Label
	return label != null and label.visible


func _label_text(p_minimap: RaceMinimap, p_name: String) -> String:
	var label := p_minimap.get_node_or_null(p_name) as Label
	return label.text if label != null and label.visible else ""


func _visible_count(p_minimap: RaceMinimap) -> int:
	var count := 0
	for label in Support.tag_labels(p_minimap):
		count += 1 if label.visible else 0
	return count


static func _same_polygon(p_first: PackedVector2Array, p_second: PackedVector2Array) -> bool:
	if p_first.size() != p_second.size():
		return false
	for index in range(p_first.size()):
		if p_first[index].distance_to(p_second[index]) > 0.5:
			return false
	return true


static func _color_gap(p_first: Color, p_second: Color) -> float:
	return maxf(absf(p_first.r - p_second.r), maxf(absf(p_first.g - p_second.g), absf(p_first.b - p_second.b)))


static func _rect_row(p_rect: Rect2) -> Array:
	return [p_rect.position.x, p_rect.position.y, p_rect.size.x, p_rect.size.y]


func _finish() -> void:
	var main_failed := _main.failures.size()
	var injected_failed := _injected.failures.size()
	var total := _main.total + _injected.total
	var failed := main_failed + injected_failed
	_summary["schema"] = "roadstorm.minimap_lab.result.v1"
	_summary["expect_failure"] = _expect_failure
	_summary["main_checks"] = _main.total
	_summary["main_failures"] = _main.failures
	_summary["injected_checks"] = _injected.total
	_summary["injected_failures"] = _injected.failures
	print("MINIMAP_RESULT ", JSON.stringify(_summary))
	print("MAIN_CHECKS_TOTAL=%d MAIN_CHECKS_FAILED=%d" % [_main.total, main_failed])
	if _expect_failure:
		print("INJECTED_CHECKS_TOTAL=%d INJECTED_CHECKS_FAILED=%d" % [_injected.total, injected_failed])
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [total, failed])
	if _holder != null:
		_holder.free()
		_holder = null
	quit(0 if failed == 0 else 1)
