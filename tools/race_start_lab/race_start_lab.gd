extends RefCounted
## Inputs, drivers and pure checks for the race start laboratory (wave-1 J01).
##
## Catalog courses are built the way RaceWorld builds them: the committed
## source sampled at 8 m, transported as a closed frame table, with the 80 m
## authored-gate policy. The eight-car field mirrors RaceWorld's starter
## recipes and grid slots; slot 0 is AI-driven here as well. The open table is
## the committed 1 km Riviera slice used by the seeded race and bridge labs.
## Synthetic open arcs give a known curvature radius.
##
## Every position check uses `route_position()`, which the lab derives from the
## physical station and RaceState's lap/gate state rather than from the
## simulation's own `distance_m`. A defect in the simulation's distance
## bookkeeping therefore cannot hide itself.

const CourseCatalogScript := preload("res://src/course/course_catalog.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")
const RaceState := preload("res://src/race/race_state.gd")
const ClassicPlanner := preload("res://src/race/classic_planner.gd")

const CATALOG_PATH := "res://content/courses/catalog.json"
const OPEN_SOURCE_PATH := "res://content/courses/riviera_run.json"
const RECIPES := ["sparrow", "comet", "slidewinder"]
const FIELD_SIZE := 8
## RaceWorld samples the committed source at 8 m and authors gates every 80 m.
const CATALOG_SPACING_M := 8.0
const CATALOG_GATE_SPACING_M := 80.0
const OPEN_SLICE_LENGTH_M := 1000.0
const OPEN_SPACING_M := 4.0
const OPEN_GATE_SPACING_M := 100.0
## RaceWorld's race options.
const SIM_OPTIONS := {
	"seed": 20261203, "laps": 1, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
	"difficulty": "rookie", "standard_deadline_seconds": 180.0,
	"safety_cap_seconds": 300.0, "max_ticks": 18000,
}

const RUNNING_TICKS := 600
## Two cars coincide when they are this close along the route and laterally.
const DISTINCT_ROUTE_M := 0.5
const DISTINCT_LATERAL_M := 0.5
## Starter top speed is 50 m/s, 0.83 m per 60 Hz tick; a legal step is shorter.
const MAX_TICK_STEP_M := 2.0
const GAP_TOLERANCE_M := 1.0
const POSITION_EPSILON_M := 1.0e-6
## Wrong way activates after 1 s or 5 m of evidence; allow a generous bound.
const WRONG_WAY_TICK_LIMIT := 120
const WRONG_WAY_SPEED_M_S := 8.0
const WRONG_WAY_MIN_ALIGNMENT := 0.95
const WRONG_WAY_CLEARANCE_M := 60.0
## Segment-0 stop: drive past the start line, then brake and idle.
const STOP_TARGET_M := 25.0
const STOP_RELEASE_SPEED_M_S := 0.4
const STOP_TICK_LIMIT := 1200
const ARC_SPACING_M := 2.0
const ARC_LENGTH_M := 600.0
const ARC_WIDTH_M := 14.0
const CURVATURE_PROBE_STATION_M := 200.0

enum Driver { CLASSIC, LAB, IDLE }

const DRIVER_NAMES := {Driver.CLASSIC: "classic", Driver.LAB: "lab", Driver.IDLE: "idle"}
## Road-plane cardinal directions: x is world +X, y is world -Z.
const CARDINALS := {
	"world_minus_z": Vector2(0.0, 1.0),
	"world_plus_x": Vector2(1.0, 0.0),
	"world_plus_z": Vector2(0.0, -1.0),
	"world_minus_x": Vector2(-1.0, 0.0),
}


# --- Inputs ------------------------------------------------------------------


static func load_catalog_courses() -> Dictionary:
	var catalog := CourseCatalogScript.load_catalog(FileAccess.get_file_as_string(CATALOG_PATH), "res://")
	if not bool(catalog.get("ok", false)):
		return {"ok": false, "error": "course catalog: %s" % str(catalog.get("error", ""))}
	var courses: Array = []
	for entry in catalog["entries"]:
		var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://" + str(entry["source_path"])))
		if not bool(parsed.get("ok", false)):
			return {"ok": false, "error": "%s source parse failed" % entry["course_id"]}
		var sampled := RoadSampler.build_uniform_table(parsed["document"], CATALOG_SPACING_M)
		if not bool(sampled.get("ok", false)):
			return {"ok": false, "error": "%s sampling failed" % entry["course_id"]}
		var frames := RoadFrames.build_closed_frame_table(sampled["table"])
		if not bool(frames.get("ok", false)):
			return {"ok": false, "error": "%s transport failed" % entry["course_id"]}
		var table: RoadFrames.FrameTable = frames["frame_table"]
		var built := CourseProgress.build_progress(table, {CourseProgress.OPTION_GATE_STATIONS_M: race_world_gate_stations(table.total_length_m)})
		if not bool(built.get("ok", false)):
			return {"ok": false, "error": "%s progress failed: %s" % [entry["course_id"], built.get("error", "")]}
		courses.append({"course_id": str(entry["course_id"]), "progress": built["progress"]})
	return {"ok": true, "courses": courses}


## RaceWorld._progress_options: gates every 80 m, a midpoint gate when the last
## interval would exceed 100 m, and the finish at the lap length.
static func race_world_gate_stations(p_total_m: float) -> Array[float]:
	var stations: Array[float] = [0.0]
	var station := CATALOG_GATE_SPACING_M
	while station < p_total_m - CATALOG_GATE_SPACING_M:
		stations.append(station)
		station += CATALOG_GATE_SPACING_M
	if p_total_m - stations[-1] > 100.0:
		stations.append((stations[-1] + p_total_m) * 0.5)
	stations.append(p_total_m)
	return stations


static func load_open_slice() -> Dictionary:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string(OPEN_SOURCE_PATH))
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": "open slice source parse failed"}
	var sampled := RoadSampler.build_uniform_table(parsed["document"], OPEN_SPACING_M)
	if not bool(sampled.get("ok", false)):
		return sampled
	var closed := RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(closed.get("ok", false)):
		return closed
	var source: RoadFrames.FrameTable = closed["frame_table"]
	var frames: Array = []
	for frame in source.frames:
		if float(frame["s"]) > OPEN_SLICE_LENGTH_M:
			break
		frames.append(frame.duplicate(true))
	if frames.is_empty() or absf(float(frames.back()["s"]) - OPEN_SLICE_LENGTH_M) > 1.0e-6:
		return {"ok": false, "error": "open slice endpoint is not a committed frame station"}
	var slice := RoadFrames.FrameTable.make(source.course_id, "race_start_lab.open_slice_1000m",
		source.sample_spacing_m, OPEN_SLICE_LENGTH_M, source.source_summary, frames, false)
	var built := CourseProgress.build_progress(slice, {"gate_spacing_m": OPEN_GATE_SPACING_M})
	if not bool(built.get("ok", false)):
		return built
	return {"ok": true, "course_id": "open.riviera_slice_1000m", "progress": built["progress"]}


## Open constant-radius arc turning right from world -Z. Heading a = s / R in
## the road plane; position (R(1 - cos a), 0, -R sin a).
static func build_arc(p_radius_m: float, p_length_m: float = ARC_LENGTH_M) -> Dictionary:
	var frames: Array = []
	var count := int(round(p_length_m / ARC_SPACING_M))
	for index in range(count + 1):
		var s := float(index) * ARC_SPACING_M
		var a := s / p_radius_m
		var forward := Vector3(sin(a), 0.0, -cos(a))
		frames.append({
			"index": index, "s": s,
			"position": Vector3(p_radius_m * (1.0 - cos(a)), 0.0, -p_radius_m * sin(a)),
			"forward": forward, "right": Vector3(cos(a), 0.0, sin(a)), "up": Vector3.UP,
			"width_m": ARC_WIDTH_M, "bank_deg": 0.0, "grade_dy_ds": 0.0,
			"section_id": "arc", "surface_id": "asphalt", "sample_role": "uniform",
		})
	var table := RoadFrames.FrameTable.make("race_start_lab.arc", "radius_%dm" % int(p_radius_m),
		ARC_SPACING_M, float(count) * ARC_SPACING_M, {}, frames, false)
	var built := CourseProgress.build_progress(table, {"gate_spacing_m": 100.0})
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "arc %d m progress failed: %s" % [int(p_radius_m), built.get("error", "")]}
	return {"ok": true, "progress": built["progress"]}


static func load_tuning() -> Dictionary:
	var tuning := {}
	for recipe_name in RECIPES:
		var recipe: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % recipe_name))
		if typeof(recipe) != TYPE_DICTIONARY or not (recipe as Dictionary).has("handling"):
			return {"ok": false, "error": "invalid recipe " + recipe_name}
		var h: Dictionary = recipe["handling"]
		var curve: Array = []
		for point in h["acceleration_curve"]:
			curve.append(ArcadeMotor.SpeedAccelerationPoint.make(float(point["speed_m_s"]), float(point["acceleration_m_s2"])))
		tuning[recipe_name] = ArcadeMotor.MotorTuning.make(curve,
			float(h["braking_acceleration_m_s2"]), float(h["drag"]["aerodynamic"]), float(h["drag"]["rolling"]),
			float(h["yaw_gain"]["grip"]), float(h["max_yaw_rate_rad_s"]), float(h["lateral_damping"]["grip_per_s"]),
			float(h["reverse_trigger_speed_m_s"]), float(h["reverse_hold_time_s"]), float(h["reverse_acceleration_m_s2"]),
			float(h["reverse_top_speed_m_s"]), float(h["yaw_gain"]["drift"]), float(h["lateral_damping"]["drift_per_s"]))
	return {"ok": true, "tuning": tuning}


## RaceWorld's slot-to-recipe assignment: slot 0 sparrow, then
## RECIPES[slot % 3], so equal recipes never share a grid row.
static func field(p_tuning: Dictionary, p_size: int = FIELD_SIZE) -> Dictionary:
	var participants: Array = []
	var tuning_by_id := {}
	for slot in range(p_size):
		var recipe_name: String = "sparrow" if slot == 0 else RECIPES[slot % RECIPES.size()]
		var id := "%s.ai%d" % [recipe_name, slot]
		participants.append({"participant_id": id, "display_name": id, "is_human": false, "grid_slot": slot})
		tuning_by_id[id] = p_tuning[recipe_name]
	return {"participants": participants, "tuning_by_id": tuning_by_id}


static func build_sim(p_progress: CourseProgress.Progress, p_tuning: Dictionary, p_size: int = FIELD_SIZE) -> Dictionary:
	var entrants := field(p_tuning, p_size)
	return RaceSimulation.build(p_progress, entrants["participants"], entrants["tuning_by_id"], SIM_OPTIONS)


# --- Route bookkeeping independent of RaceSimulation.distance_m ---------------


## Signed race position from the start line: lap * L + station on a closed
## loop, minus one lap while the car is still behind the line (next gate 1 but
## station past gate 1); the station itself on an open table.
static func route_position(p_progress: CourseProgress.Progress, p_station: float, p_lap: int, p_next_gate: int) -> float:
	if not p_progress.closed:
		return p_station
	var position := float(p_lap) * p_progress.lap_length_m + p_station
	var first_gate: CourseProgress.Gate = p_progress.gate(1)
	if p_lap == 0 and p_next_gate == 1 and first_gate != null and p_station > first_gate.station_s:
		position -= p_progress.lap_length_m
	return position


static func positions(p_sim: RaceSimulation) -> Dictionary:
	var out := {}
	for id in p_sim.cars:
		var runtime: RaceSimulation.CarRuntime = p_sim.cars[id]
		var participant: RaceState.RaceParticipant = p_sim.state.participant(id)
		out[id] = {
			"route": route_position(p_sim.progress, runtime.station_m, participant.lap_index, participant.next_gate_index),
			"lateral": runtime.lateral_m,
			"station": runtime.station_m,
			"recoveries": runtime.recovery_count,
			"active": participant.status == RaceState.ParticipantStatus.ACTIVE,
			"next_gate": participant.next_gate_index,
			"lap": participant.lap_index,
			"speed": runtime.car.speed_m_s(),
		}
	return out


# --- Pure checks -------------------------------------------------------------


## Pairs of cars occupying the same route position and lateral offset.
static func coincident_pairs(p_positions: Dictionary) -> Array:
	var ids := p_positions.keys()
	ids.sort()
	var pairs: Array = []
	for first in range(ids.size()):
		for second in range(first + 1, ids.size()):
			var a: Dictionary = p_positions[ids[first]]
			var b: Dictionary = p_positions[ids[second]]
			if absf(float(a["route"]) - float(b["route"])) < DISTINCT_ROUTE_M and absf(float(a["lateral"]) - float(b["lateral"])) < DISTINCT_LATERAL_M:
				pairs.append([ids[first], ids[second]])
	return pairs


## A recovery is legal when the car ends at or behind its pre-recovery route
## position and its route gap to each immediate neighbour (the nearest car
## ahead and behind before the recovery) changes by at most GAP_TOLERANCE_M.
static func recovery_violations(p_event: Dictionary) -> Array:
	var problems: Array = []
	var pre := float(p_event["pre_route"])
	var post := float(p_event["post_route"])
	if post > pre + POSITION_EPSILON_M:
		problems.append("%s recovered %.3f m ahead (%.3f -> %.3f)" % [p_event["id"], post - pre, pre, post])
	for neighbour in p_event["neighbours"]:
		var before := float(neighbour["pre_route"]) - pre
		var after := float(neighbour["post_route"]) - post
		if absf(after - before) > GAP_TOLERANCE_M:
			problems.append("%s gap to %s changed %.3f -> %.3f m" % [p_event["id"], neighbour["id"], before, after])
	return problems


static func recovery_event(p_id: String, p_before: Dictionary, p_after: Dictionary) -> Dictionary:
	var pre := float(p_before[p_id]["route"])
	var ahead_id := ""
	var behind_id := ""
	for other in p_before:
		if other == p_id:
			continue
		var route := float(p_before[other]["route"])
		if route >= pre and (ahead_id.is_empty() or route < float(p_before[ahead_id]["route"])):
			ahead_id = other
		if route < pre and (behind_id.is_empty() or route > float(p_before[behind_id]["route"])):
			behind_id = other
	var neighbours: Array = []
	for other in [ahead_id, behind_id]:
		if not other.is_empty():
			neighbours.append({"id": other, "pre_route": p_before[other]["route"], "post_route": p_after[other]["route"]})
	return {
		"id": p_id, "pre_route": pre, "post_route": p_after[p_id]["route"],
		"pre_lateral": p_before[p_id]["lateral"], "post_lateral": p_after[p_id]["lateral"],
		"next_gate": p_before[p_id]["next_gate"], "neighbours": neighbours,
	}


static func unique_finish_violations(p_finish_ticks: Dictionary) -> Array:
	var by_tick := {}
	for id in p_finish_ticks:
		var tick := int(p_finish_ticks[id])
		if not by_tick.has(tick):
			by_tick[tick] = []
		by_tick[tick].append(id)
	var problems: Array = []
	for tick in by_tick:
		if by_tick[tick].size() > 1:
			var ids: Array = by_tick[tick]
			ids.sort()
			problems.append("finish tick %d shared by %s" % [tick, ", ".join(ids)])
	return problems


# --- Drivers and runs ---------------------------------------------------------


static func driver_overrides(p_driver: int, p_sim: RaceSimulation) -> Dictionary:
	if p_driver == Driver.CLASSIC:
		return {}
	var throttle := 1.0 if p_driver == Driver.LAB else 0.0
	var out := {}
	for id in p_sim.cars:
		if p_sim.state.participant(id).status == RaceState.ParticipantStatus.ACTIVE:
			out[id] = {"steer": 0.0, "throttle": throttle, "brake": 0.0, "handbrake": 0.0}
	return out


static func run_countdown(p_sim: RaceSimulation) -> Dictionary:
	var started := p_sim.state.begin_countdown()
	if not bool(started.get("ok", false)):
		return started
	while p_sim.state.phase == RaceState.Phase.COUNTDOWN:
		var step := p_sim._step_tick({})
		p_sim.telemetry.clear()
		if not bool(step.get("ok", false)):
			return step
	return {"ok": true}


## Runs one field with one driver: RUNNING_TICKS after GO, then optionally on
## to the finish. Recoveries, per-tick continuity, coincident cars and finish
## ticks are measured from lab-derived route positions.
static func run_field(p_progress: CourseProgress.Progress, p_tuning: Dictionary, p_driver: int, p_to_finish: bool) -> Dictionary:
	var built := build_sim(p_progress, p_tuning)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "build refused: %s" % built.get("error", "")}
	var sim: RaceSimulation = built["simulation"]
	var grid := positions(sim)
	var report := {
		"ok": true, "driver": DRIVER_NAMES[p_driver], "grid": grid,
		"grid_coincident": coincident_pairs(grid), "grid_ahead_of_line": [],
		"countdown_moved": [], "first_tick_coincident": [], "first_tick_jumps": [],
		"running_coincident": [], "continuity": [], "recovery_events": [],
		"recoveries_in_window": 0, "running_ticks": 0, "finish_ticks": {},
	}
	for id in grid:
		if float(grid[id]["route"]) >= 0.0:
			report["grid_ahead_of_line"].append(id)
	var countdown := run_countdown(sim)
	if not bool(countdown.get("ok", false)):
		return {"ok": false, "error": "countdown refused: %s" % countdown.get("error", "")}
	var previous := positions(sim)
	for id in grid:
		if absf(float(previous[id]["route"]) - float(grid[id]["route"])) > POSITION_EPSILON_M or absf(float(previous[id]["lateral"]) - float(grid[id]["lateral"])) > POSITION_EPSILON_M:
			report["countdown_moved"].append(id)
	var limit := int(SIM_OPTIONS["max_ticks"]) if p_to_finish else RUNNING_TICKS
	var running := 0
	while not sim.state.is_finished and running < limit:
		var step := sim._step_tick(driver_overrides(p_driver, sim))
		sim.telemetry.clear()
		if not bool(step.get("ok", false)):
			return {"ok": false, "error": "tick %d refused: %s" % [running, step.get("error", "")]}
		running += 1
		var current := positions(sim)
		for id in current:
			if not bool(previous[id]["active"]):
				continue
			if int(current[id]["recoveries"]) > int(previous[id]["recoveries"]):
				var event := recovery_event(id, previous, current)
				event["tick"] = running
				report["recovery_events"].append(event)
				if running <= RUNNING_TICKS:
					report["recoveries_in_window"] += 1
				continue
			var step_m := float(current[id]["route"]) - float(previous[id]["route"])
			if absf(step_m) > MAX_TICK_STEP_M and report["continuity"].size() < 16:
				report["continuity"].append("%s tick %d route step %.3f m" % [id, running, step_m])
			if running == 1 and absf(step_m) > MAX_TICK_STEP_M:
				report["first_tick_jumps"].append(id)
		if running == 1:
			report["first_tick_coincident"] = coincident_pairs(current)
		if p_driver == Driver.IDLE and report["running_coincident"].size() < 16:
			for pair in coincident_pairs(current):
				report["running_coincident"].append([running, pair])
		previous = current
	report["running_ticks"] = running
	report["finished_race"] = sim.state.is_finished
	for participant in sim.state.participants:
		if participant.status == RaceState.ParticipantStatus.FINISHED:
			report["finish_ticks"][participant.participant_id] = participant.finish_tick
	report["finish_count"] = report["finish_ticks"].size()
	report["results_digest"] = RaceSimulation.digest(sim.state.results())
	return report


## The pole car drives past the start line into segment 0, brakes to a stop and
## idles until the rules declare it stuck; the rest of the field idles on the
## grid. Returns every recovery event with the pole car's events marked.
static func run_segment0_stop(p_progress: CourseProgress.Progress, p_tuning: Dictionary) -> Dictionary:
	var built := build_sim(p_progress, p_tuning)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "build refused: %s" % built.get("error", "")}
	var sim: RaceSimulation = built["simulation"]
	var countdown := run_countdown(sim)
	if not bool(countdown.get("ok", false)):
		return {"ok": false, "error": "countdown refused: %s" % countdown.get("error", "")}
	var stopper := str(sim.state.participants[0].participant_id)
	for participant in sim.state.participants:
		if participant.grid_slot == 0:
			stopper = participant.participant_id
	var phase := "drive"
	var previous := positions(sim)
	var events: Array = []
	var stopper_events: Array = []
	var running := 0
	while running < STOP_TICK_LIMIT and stopper_events.is_empty():
		var overrides := driver_overrides(Driver.IDLE, sim)
		var me: Dictionary = previous[stopper]
		if phase == "drive" and float(me["route"]) >= STOP_TARGET_M:
			phase = "brake"
		if phase == "brake" and float(me["speed"]) <= STOP_RELEASE_SPEED_M_S:
			phase = "idle"
		if phase == "drive":
			overrides[stopper] = {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}
		elif phase == "brake":
			overrides[stopper] = {"steer": 0.0, "throttle": 0.0, "brake": 1.0, "handbrake": 0.0}
		var step := sim._step_tick(overrides)
		sim.telemetry.clear()
		if not bool(step.get("ok", false)):
			return {"ok": false, "error": "tick %d refused: %s" % [running, step.get("error", "")]}
		running += 1
		var current := positions(sim)
		for id in current:
			if int(current[id]["recoveries"]) > int(previous[id]["recoveries"]):
				var event := recovery_event(id, previous, current)
				event["tick"] = running
				event["phase"] = phase if id == stopper else "idle_grid"
				events.append(event)
				if id == stopper and phase == "idle":
					stopper_events.append(event)
		previous = current
	return {"ok": true, "stopper": stopper, "events": events, "stopper_events": stopper_events,
		"first_gate_station_m": p_progress.gate(1).station_s, "running_ticks": running}


# --- Wrong way ------------------------------------------------------------------


## The most aligned progress sample for each road-plane cardinal direction,
## kept WRONG_WAY_CLEARANCE_M away from the start line on both sides.
static func cardinal_stations(p_progress: CourseProgress.Progress) -> Dictionary:
	var out := {}
	for name in CARDINALS:
		var direction: Vector2 = CARDINALS[name]
		var best := -2.0
		var best_station := -1.0
		for index in range(p_progress.progress_sample_count):
			var sample: CourseProgress.ProgressSample = p_progress.progress_sample(index)
			if sample.station_s < WRONG_WAY_CLEARANCE_M or sample.station_s > p_progress.lap_length_m - WRONG_WAY_CLEARANCE_M:
				continue
			var forward := Vector2(sample.forward.x, -sample.forward.z).normalized()
			var alignment := forward.dot(direction)
			if alignment > best:
				best = alignment
				best_station = sample.station_s
		out[name] = {"station": best_station, "alignment": best}
	return out


## Places one car at `p_station`, mid-race, facing against (or along) the route
## and driving at WRONG_WAY_SPEED_M_S with full throttle. RaceState gate/progress
## bookkeeping is set to match the placement and the rules' progress history is
## cleared through `note_respawn`. Returns the first tick wrong_way was raised.
static func probe_wrong_way(p_progress: CourseProgress.Progress, p_tuning: Dictionary, p_station: float, p_reversed: bool) -> Dictionary:
	var built := build_sim(p_progress, p_tuning, 1)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "build refused: %s" % built.get("error", "")}
	var sim: RaceSimulation = built["simulation"]
	var countdown := run_countdown(sim)
	if not bool(countdown.get("ok", false)):
		return {"ok": false, "error": "countdown refused"}
	var id: String = sim.cars.keys()[0]
	var runtime: RaceSimulation.CarRuntime = sim.cars[id]
	var participant: RaceState.RaceParticipant = sim.state.participant(id)
	var next_gate := 1
	while next_gate < p_progress.gate_count - 1 and p_progress.gate(next_gate).station_s <= p_station:
		next_gate += 1
	# Lab-only placement: RaceState exposes no mid-race teleport API.
	participant._progress_m = p_station
	participant._next_gate_index = next_gate
	for gate_index in range(next_gate):
		participant._crossed_gates[gate_index] = true
	runtime.station_m = p_station
	runtime.distance_m = p_station
	runtime.lateral_m = 0.0
	runtime.car.heading_rad = PI if p_reversed else 0.0
	runtime.car.velocity_m_s = Vector2(0.0, -WRONG_WAY_SPEED_M_S if p_reversed else WRONG_WAY_SPEED_M_S)
	runtime.car.position_m = Vector2(0.0, p_station)
	runtime.car.valid_progress_m = p_station
	sim.rules.note_respawn(id)
	var first_tick := -1
	var recoveries_before := runtime.recovery_count
	var ticks := 0
	# A defect that accepts gates while reversing can finish the one-car race;
	# stop stepping then and report it rather than refusing the tick.
	while ticks < WRONG_WAY_TICK_LIMIT and not sim.state.is_finished:
		var step := sim._step_tick({id: {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}})
		sim.telemetry.clear()
		if not bool(step.get("ok", false)):
			return {"ok": false, "error": "tick refused: %s" % step.get("error", "")}
		ticks += 1
		runtime = sim.cars[id]
		if bool(runtime.last_rules.get("wrong_way", false)) and first_tick < 0:
			first_tick = ticks
	participant = sim.state.participant(id)
	return {"ok": true, "first_wrong_way_tick": first_tick, "ticks": ticks,
		"recoveries": runtime.recovery_count - recoveries_before,
		"gates_accepted": participant.next_gate_index - next_gate + participant.lap_index * (p_progress.gate_count - 1),
		"race_finished": sim.state.is_finished, "end_station": runtime.station_m}


# --- Curvature units ---------------------------------------------------------


## Observation record carrying only what `from_record` needs for curvature,
## encoded as the committed bridge encodes feature 17: the clipped
## `_curvature_at()` value, signed curvature x 100 m.
static func curvature_record(p_feature_17: float) -> Dictionary:
	var features: Array[float] = []
	for _index in range(64):
		features.append(0.0)
	features[6] = 1.0
	features[10] = 0.5
	features[11] = 1.0
	features[14] = 0.7
	features[16] = 0.5
	features[17] = clampf(p_feature_17, -1.0, 1.0)
	features[57] = 1.0
	return {
		"observation_id": "race_start_lab.curvature", "participant_id": "race_start_lab.car",
		"difficulty": "rookie", "style": "none", "sampled_tick": 0, "traffic_snapshot_tick": 0,
		"traffic_age_ticks": 0, "feature_vector": features, "raw_inputs": {},
	}


## Direct observation and feature-path decode at CURVATURE_PROBE_STATION_M on
## an arc, plus the Classic plan for the direct observation.
static func probe_curvature(p_progress: CourseProgress.Progress, p_tuning: Dictionary) -> Dictionary:
	var built := build_sim(p_progress, p_tuning, 1)
	if not bool(built.get("ok", false)):
		return {"ok": false, "error": "build refused: %s" % built.get("error", "")}
	var sim: RaceSimulation = built["simulation"]
	var id: String = sim.cars.keys()[0]
	var runtime: RaceSimulation.CarRuntime = sim.cars[id]
	runtime.station_m = CURVATURE_PROBE_STATION_M
	runtime.distance_m = CURVATURE_PROBE_STATION_M
	var observation := sim._observation(sim.state.participant(id), runtime)
	var feature := sim._curvature_at(CURVATURE_PROBE_STATION_M + 50.0)
	var context := {"road_width_m": observation.road_width_m, "car_width_m": observation.car_width_m,
		"top_speed_m_s": observation.top_speed_m_s}
	var decoded := ClassicPlanner.ClassicObservation.from_record(curvature_record(feature), context)
	var plan := ClassicPlanner.new().plan(observation, ClassicPlanner.Personality.BALANCED)
	return {
		"ok": true, "direct_1_per_m": observation.road_curvature_50m, "feature_17": feature,
		"decoded_1_per_m": decoded.road_curvature_50m, "plan_accepted": plan.accepted,
		"decision": plan.decision,
		"pace_norm": float(plan.telemetry.get("proposed", {}).get("pace_norm", -1.0)),
	}
