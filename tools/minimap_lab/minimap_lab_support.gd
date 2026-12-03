extends RefCounted
## Shared fixtures and checks for the race-minimap laboratory (roadmap J31).
##
## Used by the headless validator and by the graphical render proof so both
## assert the same Control-rect contract. It loads the committed Riviera Run
## route through the same pipeline and options as RaceWorld, derives the
## panel and spare-quadrant rects from the committed `ViewportLayout`, and
## builds deterministic car records for the widget's public `update()` API.

const RoadSourceScript := preload("res://src/course/road_source.gd")
const RoadSamplerScript := preload("res://src/course/road_arc_sampler.gd")
const RoadFramesScript := preload("res://src/course/road_transport_frame.gd")
const CourseProgressScript := preload("res://src/course/course_progress.gd")
const LayoutScript := preload("res://src/presentation/viewport_layout.gd")
const MinimapScript := preload("res://src/presentation/race_minimap.gd")
const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const SimulationScript := preload("res://src/race/race_simulation.gd")

const MINIMAP_SCENE_PATH := "res://scenes/ui/race_minimap.tscn"
const MINIMAP_SCRIPT_PATH := "res://src/presentation/race_minimap.gd"
const RIVIERA_PATH := "res://content/courses/riviera_run.json"
## RaceWorld samples the game course at 8 m (race_world.gd `_initialize`).
const GAME_SAMPLE_SPACING_M := 8.0
const WINDOW_1080P := Vector2(1920.0, 1080.0)
## Independent oracles from docs/GAME_DESIGN.md ("at least 20-pixel essential
## labels ... scalable to 150%") and the J31 job (shape plus number per slot).
const MIN_LABEL_FONT_PX := 20
const BASE_LABEL_FONT_PX := 20
const PANEL_MARGIN := 16.0
const EXPECTED_SLOT_SHAPES: Array[String] = ["circle", "square", "triangle", "diamond"]
const EXPECTED_OTHER_SHAPE := "dot"
const EXPECTED_PLAYER_TAGS: Array[String] = ["P1", "P2", "P3", "P4"]
const EXPECTED_LEADER_TAG := "1st"
const EXPECTED_ORDINALS: Array[String] = ["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th"]
const RECT_EPSILON := 0.01

const CASE_IDS: Array[String] = ["panel_100", "panel_150", "spare_100", "spare_150"]

## Course fractions for the static scenarios. Players are spread a quarter
## lap apart; the other cars fill the gaps.
const PLAYER_FRACTIONS: Array[float] = [0.1, 0.35, 0.6, 0.85]
const OTHER_FRACTIONS: Array[float] = [0.03, 0.22, 0.47, 0.72, 0.93, 0.16, 0.53]
## This other car is supplied as a world position, offset across the road.
const WORLD_POSITION_OTHER_INDEX := 2
const WORLD_POSITION_LATERAL_M := 2.5

const RACE_RECIPES: Array[String] = ["sparrow", "comet", "slidewinder"]
const RACE_PLAYER_SLOTS := {"p1.sparrow": 0, "p2.comet": 1}
const RACE_TICKS := 900


## Small check recorder. Failures print a stable `CHECK_FAIL <group>.<id>` line.
class Recorder extends RefCounted:
	var total := 0
	var failures: Array[String] = []
	var group := ""

	func check(p_ok: bool, p_id: String, p_detail: String = "") -> bool:
		total += 1
		if p_ok:
			return true
		var line := "%s.%s: %s" % [group, p_id, p_detail]
		failures.append(line)
		print("CHECK_FAIL ", line)
		return false


# --- Course ------------------------------------------------------------------


## Mirrors RaceWorld `_progress_options`: authored gate stations every 80 m,
## keeping gates out of the eight-car grid approach.
static func race_world_progress_options(p_total_length_m: float) -> Dictionary:
	var stations: Array[float] = [0.0]
	var station := 80.0
	while station < p_total_length_m - 80.0:
		stations.append(station)
		station += 80.0
	if p_total_length_m - stations[-1] > 100.0:
		stations.append((stations[-1] + p_total_length_m) * 0.5)
	stations.append(p_total_length_m)
	return {CourseProgressScript.OPTION_GATE_STATIONS_M: stations}


static func load_riviera_progress() -> Dictionary:
	var parsed: Dictionary = RoadSourceScript.parse_json(FileAccess.get_file_as_string(RIVIERA_PATH))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "Riviera source parse failed"}
	var sampled: Dictionary = RoadSamplerScript.build_uniform_table(parsed["document"], GAME_SAMPLE_SPACING_M)
	if not bool(sampled.get("ok", false)):
		return {"ok": false, "error": "Riviera sampling failed"}
	var frames: Dictionary = RoadFramesScript.build_closed_frame_table(sampled["table"])
	if not bool(frames.get("ok", false)):
		return {"ok": false, "error": "Riviera transport failed"}
	var table: RoadTransportFrame.FrameTable = frames["frame_table"]
	var built: Dictionary = CourseProgressScript.build_progress(table, race_world_progress_options(table.total_length_m))
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "Riviera progress failed: " + str(built.get("error", ""))}
	return {
		"ok": true,
		"progress": built["progress"],
		"source_sha256": FileAccess.get_sha256(RIVIERA_PATH),
	}


# --- Layout cases ------------------------------------------------------------


## Panel cases use slot 0 of the four-player 1080p layout (one 960x540
## quadrant) with the corner map anchored bottom-right in `COMPACT` label
## mode; the speed-HUD safe area at the same effective scale is reserved.
## Spare cases fill the three-player spare quadrant minus the same margin in
## `STANDINGS` label mode.
static func case_layout(p_case_id: String) -> Dictionary:
	if not CASE_IDS.has(p_case_id):
		return {"ok": false, "error": "unknown case " + p_case_id}
	var spare := p_case_id.begins_with("spare")
	var requested := 1.5 if p_case_id.ends_with("150") else 1.0
	var plan: ViewportLayout.Plan = LayoutScript.new().layout(WINDOW_1080P, 3 if spare else 4, requested)
	if not plan.is_ok():
		return {"ok": false, "error": "ViewportLayout refused %s: %s" % [p_case_id, LayoutScript.refusal_name(plan.refusal)]}
	var hud_scale := plan.hud_scale
	var margin := Vector2(PANEL_MARGIN, PANEL_MARGIN) * hud_scale
	var panel_rect: Rect2 = plan.spare if spare else plan.viewports[0]
	var minimap_rect := Rect2()
	var reserved: Array[Rect2] = []
	if spare:
		minimap_rect = Rect2(margin, panel_rect.size - margin * 2.0)
	else:
		var map_size: Vector2 = MinimapScript.BASE_PANEL_MAP_SIZE * hud_scale
		minimap_rect = Rect2(panel_rect.size - margin - map_size, map_size)
		reserved.append(plan.hud_safe_area)
	return {
		"ok": true,
		"case_id": p_case_id,
		"spare": spare,
		"requested_scale": requested,
		"hud_scale": hud_scale,
		"panel_rect": panel_rect,
		"panel_size": panel_rect.size,
		"minimap_rect": minimap_rect,
		"reserved": reserved,
		"player_count": 3 if spare else 4,
		"leader_is_player": not spare,
		"label_mode": MinimapScript.LabelMode.STANDINGS if spare else MinimapScript.LabelMode.COMPACT,
	}


## Deterministic car records for a static scenario: `p_player_count` local
## players and `MAX_CARS - p_player_count` other cars. With
## `p_leader_is_player` the slot-1 player leads, otherwise the first other car.
static func scenario_cars(p_progress: CourseProgress.Progress, p_player_count: int, p_leader_is_player: bool) -> Array:
	var lap := p_progress.lap_length_m
	var entries: Array = []
	for slot in range(p_player_count):
		entries.append({
			"participant_id": "player.%d" % (slot + 1),
			"station_m": PLAYER_FRACTIONS[slot] * lap,
			"is_human": true,
			"slot": slot,
		})
	var other_count := MinimapScript.MAX_CARS - p_player_count
	for index in range(other_count):
		var entry := {"participant_id": "other.%d" % (index + 1), "is_human": false, "slot": MinimapScript.NO_SLOT}
		var station := OTHER_FRACTIONS[index] * lap
		if index == WORLD_POSITION_OTHER_INDEX:
			var sample := nearest_sample(p_progress, station)
			entry["world_position"] = sample.position + sample.right * WORLD_POSITION_LATERAL_M
		else:
			entry["station_m"] = station
		entries.append(entry)
	var leader_index := 1 if p_leader_is_player else p_player_count
	var rank := 2
	for index in range(entries.size()):
		if index == leader_index:
			entries[index]["position_rank"] = 1
		else:
			entries[index]["position_rank"] = rank
			rank += 1
	return entries


static func nearest_sample(p_progress: CourseProgress.Progress, p_station: float) -> CourseProgress.ProgressSample:
	var best: CourseProgress.ProgressSample = null
	var best_distance := INF
	for raw in p_progress.progress_samples:
		var sample: CourseProgress.ProgressSample = raw
		var distance := absf(sample.station_s - p_station)
		if distance < best_distance:
			best = sample
			best_distance = distance
	return best


static func instantiate_minimap() -> RaceMinimap:
	var scene: PackedScene = load(MINIMAP_SCENE_PATH)
	if scene == null:
		return null
	return scene.instantiate() as RaceMinimap


## Instantiate, size and fill one minimap for `p_layout` under `p_parent`.
static func build_case_minimap(p_parent: Node, p_layout: Dictionary, p_progress: CourseProgress.Progress) -> Dictionary:
	var minimap := instantiate_minimap()
	if minimap == null:
		return {"ok": false, "error": "scene did not instantiate a RaceMinimap"}
	var rect: Rect2 = p_layout["minimap_rect"]
	minimap.name = "Minimap_" + str(p_layout["case_id"])
	p_parent.add_child(minimap)
	minimap.position = rect.position
	minimap.size = rect.size
	if not minimap.set_hud_scale(float(p_layout["hud_scale"])):
		return {"ok": false, "error": "set_hud_scale refused: " + minimap.get_last_error(), "minimap": minimap}
	if not minimap.set_label_mode(int(p_layout["label_mode"])):
		return {"ok": false, "error": "set_label_mode refused: " + minimap.get_last_error(), "minimap": minimap}
	if not minimap.set_course(p_progress.progress_samples):
		return {"ok": false, "error": "set_course refused: " + minimap.get_last_error(), "minimap": minimap}
	var cars := scenario_cars(p_progress, int(p_layout["player_count"]), bool(p_layout["leader_is_player"]))
	if not minimap.update(cars):
		return {"ok": false, "error": "update refused: " + minimap.get_last_error(), "minimap": minimap}
	return {"ok": true, "minimap": minimap, "cars": cars}


# --- Control-rect checks -----------------------------------------------------


static func rect_encloses(p_outer: Rect2, p_inner: Rect2) -> bool:
	return (
		p_inner.position.x >= p_outer.position.x - RECT_EPSILON
		and p_inner.position.y >= p_outer.position.y - RECT_EPSILON
		and p_inner.end.x <= p_outer.end.x + RECT_EPSILON
		and p_inner.end.y <= p_outer.end.y + RECT_EPSILON
	)


static func rect_overlap_area(p_first: Rect2, p_second: Rect2) -> float:
	return p_first.intersection(p_second).get_area()


static func tag_labels(p_minimap: Control) -> Array[Label]:
	var out: Array[Label] = []
	for child in p_minimap.get_children():
		if child is Label:
			out.append(child)
	return out


## Independent oracle: tag text -> participant id for `p_cars` in the given
## label mode, from docs/GAME_DESIGN.md's "symbols/numbers as well as color".
static func expected_tags(p_cars: Array, p_standings: bool) -> Dictionary:
	var out := {}
	for car: Dictionary in p_cars:
		var id := str(car["participant_id"])
		var rank := int(car["position_rank"])
		var player := bool(car["is_human"])
		if player:
			var text: String = EXPECTED_PLAYER_TAGS[int(car["slot"])]
			out[text + " " + EXPECTED_ORDINALS[rank - 1] if p_standings else text] = id
		if rank == 1 and not (p_standings and player):
			out[EXPECTED_LEADER_TAG] = id
		elif p_standings and not player:
			out[EXPECTED_ORDINALS[rank - 1]] = id
	return out


static func marker_body_rect(p_marker: Dictionary) -> Rect2:
	var center := Vector2(p_marker["center"][0], p_marker["center"][1])
	var body := float(p_marker["body_extent"])
	return Rect2(center - Vector2(body, body), Vector2(body, body) * 2.0)


## Asserts the minimap's placement, labels, markers and start tick from the
## live Control rects, for the scenario `p_cars` last passed to `update()`.
static func check_layout(p_recorder: Recorder, p_minimap: RaceMinimap, p_layout: Dictionary, p_cars: Array) -> Dictionary:
	var hud_scale := float(p_layout["hud_scale"])
	var standings := int(p_layout["label_mode"]) == MinimapScript.LabelMode.STANDINGS
	var panel := Rect2(Vector2.ZERO, p_layout["panel_size"])
	var widget_rect := p_minimap.get_rect()
	var local := Rect2(Vector2.ZERO, p_minimap.size)
	p_recorder.check(widget_rect.is_equal_approx(p_layout["minimap_rect"]), "widget_rect_matches_layout",
		"%s vs %s" % [widget_rect, p_layout["minimap_rect"]])
	p_recorder.check(rect_encloses(panel, widget_rect), "widget_within_panel", "%s in %s" % [widget_rect, panel])
	for reserved: Rect2 in p_layout["reserved"]:
		p_recorder.check(rect_overlap_area(widget_rect, reserved) <= 0.0, "widget_clear_of_speed_hud",
			"%s overlaps %s" % [widget_rect, reserved])
	p_recorder.check(is_equal_approx(p_minimap.get_hud_scale(), hud_scale), "hud_scale_applied",
		"%s vs %s" % [p_minimap.get_hud_scale(), hud_scale])
	p_recorder.check(p_minimap.get_label_mode() == int(p_layout["label_mode"]), "label_mode_applied")

	var snapshot := p_minimap.snapshot()
	var visible: Array[Label] = []
	var label_rows: Array = []
	var expected_font := roundi(float(BASE_LABEL_FONT_PX) * hud_scale)
	for label in tag_labels(p_minimap):
		var rect := label.get_rect()
		var font_size := label.get_theme_font_size("font_size")
		var minimum := label.get_minimum_size()
		label_rows.append({
			"name": String(label.name), "text": label.text, "visible": label.visible,
			"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
			"font_size": font_size, "minimum_size": [minimum.x, minimum.y],
		})
		if not label.visible:
			continue
		visible.append(label)
		var context_text := "%s '%s' %s in %s" % [label.name, label.text, rect, local]
		p_recorder.check(font_size >= MIN_LABEL_FONT_PX, "label_font_size_min",
			"%s font %d < %d" % [label.name, font_size, MIN_LABEL_FONT_PX])
		p_recorder.check(font_size == expected_font, "label_font_size_scaled",
			"%s font %d != %d" % [label.name, font_size, expected_font])
		p_recorder.check(rect_encloses(local, rect), "label_within_widget", context_text)
		p_recorder.check(rect_encloses(panel, Rect2(widget_rect.position + rect.position, rect.size)),
			"label_within_panel", context_text)
		p_recorder.check(rect.size.x + RECT_EPSILON >= minimum.x and rect.size.y + RECT_EPSILON >= minimum.y,
			"label_text_fits", "%s size %s < minimum %s" % [label.name, rect.size, minimum])
		p_recorder.check(rect.size.y >= float(font_size), "label_height_holds_font",
			"%s height %s < font %d" % [label.name, rect.size.y, font_size])
		p_recorder.check(
			not label.clip_text and label.autowrap_mode == TextServer.AUTOWRAP_OFF
				and label.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING,
			"label_not_truncated", String(label.name))

	var expected := expected_tags(p_cars, standings)
	var texts: Array = []
	for label in visible:
		texts.append(label.text)
	texts.sort()
	var expected_texts: Array = expected.keys()
	expected_texts.sort()
	p_recorder.check(texts == expected_texts, "tag_texts", "%s vs %s" % [texts, expected_texts])
	for first in range(visible.size()):
		for second in range(first + 1, visible.size()):
			var overlap := rect_overlap_area(visible[first].get_rect(), visible[second].get_rect())
			p_recorder.check(overlap <= 0.0, "tags_disjoint",
				"%s and %s overlap by %s px^2" % [visible[first].text, visible[second].text, overlap])

	var markers_by_id := {}
	var shapes_seen := {}
	var player_count := 0
	var expected_leader := ""
	for car: Dictionary in p_cars:
		player_count += 1 if bool(car["is_human"]) else 0
		if int(car["position_rank"]) == 1:
			expected_leader = str(car["participant_id"])
	for marker: Dictionary in snapshot["markers"]:
		markers_by_id[str(marker["participant_id"])] = marker
		var center := Vector2(marker["center"][0], marker["center"][1])
		var extent := float(marker["extent"])
		var marker_rect := Rect2(center - Vector2(extent, extent), Vector2(extent, extent) * 2.0)
		p_recorder.check(rect_encloses(local, marker_rect), "marker_within_widget",
			"%s %s in %s" % [marker["participant_id"], marker_rect, local])
		if bool(marker["is_human"]):
			var slot := int(marker["slot"])
			shapes_seen[str(marker["shape"])] = true
			p_recorder.check(str(marker["shape"]) == EXPECTED_SLOT_SHAPES[slot], "slot_shape",
				"slot %d shape %s" % [slot, marker["shape"]])
			p_recorder.check(bool(marker["highlighted"]), "player_highlighted", str(marker["participant_id"]))
		else:
			p_recorder.check(str(marker["shape"]) == EXPECTED_OTHER_SHAPE and not bool(marker["highlighted"]),
				"other_car_marker", "%s shape %s" % [marker["participant_id"], marker["shape"]])
	p_recorder.check(markers_by_id.size() == p_cars.size(), "marker_count", "%d vs %d" % [markers_by_id.size(), p_cars.size()])
	p_recorder.check(shapes_seen.size() == player_count, "player_shapes_distinct", str(shapes_seen.keys()))
	p_recorder.check(str(snapshot["leader_id"]) == expected_leader, "leader_id",
		"%s vs %s" % [snapshot["leader_id"], expected_leader])

	for label in visible:
		var owner_id := str(expected.get(label.text, ""))
		var owner_marker: Dictionary = markers_by_id.get(owner_id, {})
		if not p_recorder.check(not owner_marker.is_empty(), "tag_has_marker", label.text):
			continue
		var center := Vector2(owner_marker["center"][0], owner_marker["center"][1])
		var rect := label.get_rect()
		var nearest := Vector2(clampf(center.x, rect.position.x, rect.end.x), clampf(center.y, rect.position.y, rect.end.y))
		var reach := float(owner_marker["extent"]) + 3.0 * hud_scale + 1.0
		p_recorder.check(center.distance_to(nearest) <= reach * 1.5, "tag_near_marker",
			"%s is %.1f px from its marker (limit %.1f)" % [label.text, center.distance_to(nearest), reach * 1.5])
		for other_id: String in markers_by_id:
			p_recorder.check(rect_overlap_area(rect, marker_body_rect(markers_by_id[other_id])) <= 0.0,
				"tag_clear_of_markers", "%s covers %s" % [label.text, other_id])

	var tick: Dictionary = snapshot["start_finish"]
	var half := float(tick["half_width"])
	for key in ["a", "b"]:
		var point := Vector2(tick[key][0], tick[key][1])
		p_recorder.check(rect_encloses(local, Rect2(point - Vector2(half, half), Vector2(half, half) * 2.0)),
			"start_tick_within_widget", "%s %s" % [key, point])

	return {"labels": label_rows, "snapshot": snapshot, "widget_rect": [widget_rect.position.x, widget_rect.position.y, widget_rect.size.x, widget_rect.size.y]}


# --- Simulation digests ------------------------------------------------------


## Exact SHA-256 over Godot's binary Variant encoding (no float rounding).
static func exact_digest(p_value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(p_value))
	return context.finish().hex_encode()


## Mirrors RaceWorld `_load_tuning` for the three committed starter recipes.
static func load_tuning() -> Dictionary:
	var tuning := {}
	for recipe_name in RACE_RECIPES:
		var recipe: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % recipe_name))
		if typeof(recipe) != TYPE_DICTIONARY or not (recipe as Dictionary).has("handling"):
			return {"ok": false, "error": "invalid recipe " + recipe_name}
		var h: Dictionary = recipe["handling"]
		var curve: Array = []
		for point: Dictionary in h["acceleration_curve"]:
			curve.append(MotorScript.SpeedAccelerationPoint.make(float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		tuning[recipe_name] = MotorScript.MotorTuning.make(curve,
			float(h["braking_acceleration_m_s2"]), float(h["drag"]["aerodynamic"]), float(h["drag"]["rolling"]),
			float(h["yaw_gain"]["grip"]), float(h["max_yaw_rate_rad_s"]), float(h["lateral_damping"]["grip_per_s"]),
			float(h["reverse_trigger_speed_m_s"]), float(h["reverse_hold_time_s"]), float(h["reverse_acceleration_m_s2"]),
			float(h["reverse_top_speed_m_s"]), float(h["yaw_gain"]["drift"]), float(h["lateral_damping"]["drift_per_s"]))
	return {"ok": true, "tuning": tuning}


static func race_entries(p_tuning: Dictionary) -> Dictionary:
	var participants: Array = []
	var tuning_by_id := {}
	for slot in range(MinimapScript.MAX_CARS):
		var recipe: String = RACE_RECIPES[slot % RACE_RECIPES.size()]
		var id := "p%d.%s" % [slot + 1, recipe]
		participants.append({
			"participant_id": id,
			"display_name": id,
			"is_human": RACE_PLAYER_SLOTS.has(id),
			"grid_slot": slot,
		})
		tuning_by_id[id] = p_tuning[recipe]
	return {"participants": participants, "tuning_by_id": tuning_by_id}


static func cars_from_simulation(p_simulation: RaceSimulation) -> Array:
	var ranking: Array = p_simulation.state.ranking()
	var out: Array = []
	for index in range(ranking.size()):
		var id := str(ranking[index])
		var runtime: RaceSimulation.CarRuntime = p_simulation.cars[id]
		out.append({
			"participant_id": id,
			"station_m": runtime.station_m,
			"is_human": p_simulation.state.participant(id).is_human,
			"slot": int(RACE_PLAYER_SLOTS.get(id, MinimapScript.NO_SLOT)),
			"position_rank": index + 1,
		})
	return out


## Steps one bounded Riviera race with the same private per-tick routine and
## countdown start that RaceWorld uses (race_world.gd `advance_fixed_tick`),
## optionally feeding `p_minimap` after every committed tick, and digests the
## complete simulation telemetry, race state and car runtime.
static func run_stepped_race(p_progress: CourseProgress.Progress, p_tuning: Dictionary, p_minimap: RaceMinimap) -> Dictionary:
	var entries := race_entries(p_tuning)
	var built: Dictionary = SimulationScript.build(p_progress, entries["participants"], entries["tuning_by_id"], {
		"seed": 20261203, "laps": 1, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
		"difficulty": "rookie", "standard_deadline_seconds": 180.0,
		"safety_cap_seconds": 300.0, "max_ticks": 18000,
	})
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "RaceSimulation.build refused: " + str(built.get("error", ""))}
	var simulation: RaceSimulation = built["simulation"]
	var started: Dictionary = simulation.state.begin_countdown()
	if not bool(started.get("ok", false)):
		return {"ok": false, "error": "countdown refused"}
	var updates := 0
	var refusals := 0
	var first_refusal := ""
	var ticks := 0
	for tick in range(RACE_TICKS):
		if simulation.state.is_finished:
			break
		var step: Dictionary = simulation._step_tick({})
		if not bool(step.get("ok", false)):
			return {"ok": false, "error": "tick %d refused: %s" % [tick, str(step.get("error", ""))]}
		ticks += 1
		if p_minimap == null:
			continue
		if p_minimap.update(cars_from_simulation(simulation)):
			updates += 1
		else:
			refusals += 1
			if first_refusal.is_empty():
				first_refusal = p_minimap.get_last_error()
	var runtime_rows := {}
	for id: String in simulation.cars:
		var runtime: RaceSimulation.CarRuntime = simulation.cars[id]
		runtime_rows[id] = {
			"station_m": runtime.station_m, "lateral_m": runtime.lateral_m,
			"distance_m": runtime.distance_m, "recovery_count": runtime.recovery_count,
			"position_m": runtime.car.position_m, "velocity_m_s": runtime.car.velocity_m_s,
			"heading_rad": runtime.car.heading_rad,
		}
	var payload := {"telemetry": simulation.telemetry, "state": simulation.state.snapshot(), "runtime": runtime_rows}
	return {
		"ok": true,
		"ticks": ticks,
		"race_ticks": simulation.state.race_ticks,
		"updates": updates,
		"refusals": refusals,
		"first_refusal": first_refusal,
		"exact_digest": exact_digest(payload),
		"canonical_digest": SimulationScript.digest(payload),
	}
