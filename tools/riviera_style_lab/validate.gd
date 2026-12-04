extends SceneTree
## Real 60 Hz RaceSimulation drive over the unchanged 8 m Riviera table.
const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const Zones := preload("res://src/course/course_drift_zones.gd")
const Rewards := preload("res://src/progression/reward_rules.gd")
const RaceProgress := preload("res://src/progression/race_progress.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Flow := preload("res://src/presentation/game_flow.gd")

var checks := 0
var failures := 0
var drive_report: Dictionary = {}

func check(ok: bool, name: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", name)

func _initialize() -> void:
	var parsed := RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	check(bool(parsed.get("ok", false)), "canonical road parses")
	if not bool(parsed.get("ok", false)):
		_finish()
		return
	var road: RoadSourceDocument = parsed["document"]
	var sampled := RoadSampler.build_uniform_table(road, 8.0)
	check(bool(sampled.get("ok", false)), "normal 8 m table builds")
	var table: RoadArcSampler.Table = sampled["table"]
	var closed := RoadFrames.build_closed_frame_table(table)
	check(bool(closed.get("ok", false)), "normal transport builds")
	var stations: Array[float] = [0.0]
	var station := 80.0
	while station < table.total_length_m - 80.0:
		stations.append(station)
		station += 80.0
	if table.total_length_m - stations[-1] > 100.0:
		stations.append((stations[-1] + table.total_length_m) * 0.5)
	stations.append(table.total_length_m)
	var built_course := CourseProgress.build_progress(closed["frame_table"], {CourseProgress.OPTION_GATE_STATIONS_M: stations})
	check(bool(built_course.get("ok", false)), "normal course progress builds")
	var progress: CourseProgress.Progress = built_course["progress"]
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/sparrow.json"))
	var mapped := HandlingRecipeMapper.map_handling(recipe)
	check(mapped.is_ok(), "production handling recipe maps")
	if not mapped.is_ok():
		_finish()
		return
	var tuning := preload("res://src/race/race_recipe_tuning.gd").from_handling(mapped.handling)
	check(tuning != null, "production motor tuning builds")
	if tuning == null:
		_finish()
		return
	var participants := [{"participant_id": "human", "display_name": "You", "is_human": true, "grid_slot": 0}]
	var resolved := Zones.resolve(road, table, JSON.parse_string(FileAccess.get_file_as_string("res://content/courses/drift_zones/riviera_run.json")))
	check(bool(resolved.get("ok", false)), "authored zones resolve on same table")
	var zones: Zones = resolved["policy"]
	var options := {"seed": 7, "laps": 1, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
		"drift_phase_revision": 1, "standard_deadline_seconds": 300.0,
		"safety_cap_seconds": 300.0, "max_ticks": 20000}
	var built := Simulation.build(progress, participants, {"human": tuning}, options)
	check(bool(built.get("ok", false)), "style simulation builds: " + str(built.get("error", "")))
	if not bool(built.get("ok", false)):
		_finish()
		return
	var sim: Simulation = built["simulation"]
	var restored := Simulation.restore_initial(sim.initial_state(), progress, sim.tuning_by_id)
	check(bool(restored.get("ok", false)), "initial state restores through the original contract")
	if bool(restored.get("ok", false)):
		sim = restored["simulation"]
	var initial := sim.initial_state()
	check(not sim.enable_style_scoring("missing", zones), "style refuses an unknown driver")
	check(sim.enable_style_scoring("human", zones), "style activates for the solo human on the Riviera grid")
	check(sim.initial_state() == initial, "scoring leaves the original replay input contract unchanged")
	check(not sim.enable_style_scoring("human", zones), "style activation cannot replace the live state")
	var started := sim.state.begin_countdown()
	check(bool(started.get("ok", false)), "real countdown starts")
	while sim.state.phase == Simulation.RaceState.Phase.COUNTDOWN:
		check(bool(sim._step_tick({})["ok"]), "countdown tick commits")
	sim.telemetry.clear()
	var attempted := {}
	var attempt_station := 0.0
	var attempt_points := 0
	var trace: Array = []
	while not sim.state.is_finished and sim.state.race_ticks < 18000:
		var runtime: Simulation.CarRuntime = sim.cars["human"]
		var zone: Zones.Zone = zones.lookup(runtime.station_m)
		var handbrake := false
		var steer := runtime.command.steer
		var throttle := runtime.command.throttle
		var brake := runtime.command.brake
		if zone != null and runtime.car.forward_speed_m_s() > 14.0:
			if not attempted.has(zone.turn_id) and runtime.station_m < zone.start_s + 24.0 and absf(runtime.lateral_m) < 2.0:
				handbrake = true
				steer = float(zone.turn_sign) * 0.57
				attempted[zone.turn_id] = true
				attempt_station = runtime.station_m
				attempt_points = sim.style_points("human")
			elif runtime.drift_phase in [Simulation.DriftPhase.DriftPhaseModel.Phase.ENTRY,
					Simulation.DriftPhase.DriftPhaseModel.Phase.SUSTAINED] \
					and sim.style_points("human") < attempt_points + 6 \
					and runtime.station_m < attempt_station + 41.0:
				var turn_slip := -runtime.car.slip_deg() * float(zone.turn_sign)
				var correction := 0.21 if turn_slip < 23.0 else -0.21
				steer = float(zone.turn_sign) * (0.48 if turn_slip < 15.0 else correction)
				throttle = 0.80
				brake = 0.0
			elif runtime.drift_phase == Simulation.DriftPhase.DriftPhaseModel.Phase.SUSTAINED:
				steer = 0.0
				throttle = 0.6
		var result := sim._step_tick({"human": {"steer": steer, "throttle": throttle, "brake": brake, "handbrake": handbrake}})
		if not bool(result.get("ok", false)):
			check(false, "drive tick refused: " + str(result.get("error", "")))
			break
		var tick: Dictionary = sim.telemetry.back()
		if tick["cars"]["human"].has("style_points"):
			trace.append({"tick": sim.state.race_ticks, "station": runtime.station_m,
				"phase": runtime.drift_phase, "slip": runtime.car.slip_deg(),
				"speed": runtime.car.speed_m_s(), "points": sim.style_points("human"),
				"lateral": runtime.lateral_m, "rules": runtime.last_rules.duplicate(true),
				"command": {"steer": steer, "throttle": throttle, "brake": brake, "handbrake": handbrake},
				"recovery": runtime.recovery_count, "contact": runtime.proximity_ticks,
				"qualified": runtime.style_state.qualified, "suppressed": runtime.style_state.eligibility.suppressed,
				"qualifying_s": runtime.style_state.eligibility.qualifying_time,
				"progress": runtime.style_state.eligibility.progress,
				"heading_change": runtime.style_state.eligibility.heading_change})
	var participant := sim.state.participant("human")
	var runtime: Simulation.CarRuntime = sim.cars["human"]
	var earned := sim.style_points("human")
	drive_report = {"finish_status": participant.status, "race_ticks": sim.state.race_ticks,
		"style_points": earned, "style_credits": mini(100, earned / 10),
		"attempted_turns": attempted.keys(), "recoveries": runtime.recovery_count,
		"proximity_ticks": runtime.proximity_ticks,
		"zone_ticks": trace.filter(func(row: Dictionary) -> bool: return zones.lookup(float(row["station"])) != null).size(),
		"max_slip": trace.map(func(row: Dictionary) -> float: return absf(float(row["slip"]))).max(),
		"max_phase": trace.map(func(row: Dictionary) -> int: return int(row["phase"])).max(),
		"handbrake_ticks_observed": trace.filter(func(row: Dictionary) -> bool: return bool(row["command"]["handbrake"])).size(),
		"max_speed": trace.map(func(row: Dictionary) -> float: return float(row["speed"])).max(),
		"finish_ticks": sim.state.race_ticks, "course_length_m": progress.lap_length_m,
		"contact_channel": "proximity_witness_not_physical_impact", "gameplay_acceptance": earned > 0}
	check(participant.status == Simulation.RaceState.ParticipantStatus.FINISHED, "scripted drive finishes real one-lap race")
	check(earned > 0, "natural controllable drive earns positive style")
	if earned > 0:
		var payout := Rewards.race_credits(Rewards.Mode.QUICK_RACE_SOLO, Rewards.Outcome.FINISHED, 1, 1, earned)
		check(bool(payout.get("ok", false)), "earned style enters existing reward rules")
		var repeated := Rewards.race_credits(Rewards.Mode.QUICK_RACE_SOLO, Rewards.Outcome.FINISHED, 1, 1, earned)
		check(int(payout["credits"]) == int(repeated["credits"]), "reward rules deterministic; profile owns exactly-once transaction")
		check(Rewards.style_credits_for_points(earned) == mini(100, int(floor(earned / 10.0))), "style credits floor and cap")
	# Disabled style leaves the exact real trajectory and results unchanged.
	var stock := Simulation.build(progress, participants, {"human": tuning}, {"seed": 7, "laps": 1,
		"drift_phase_revision": 1, "standard_deadline_seconds": 300.0, "safety_cap_seconds": 300.0, "max_ticks": 20000})
	check(bool(stock.get("ok", false)), "stock simulation builds")
	var stock_sim: Simulation = stock["simulation"]
	stock_sim.state.begin_countdown()
	while stock_sim.state.phase == Simulation.RaceState.Phase.COUNTDOWN:
		stock_sim._step_tick({})
	stock_sim.telemetry.clear()
	var parity := true
	for tick in trace:
		if stock_sim.state.is_finished:
			parity = false
			break
		var runtime_now: Simulation.CarRuntime = stock_sim.cars["human"]
		var command: Dictionary = tick["command"]
		var result := stock_sim._step_tick({"human": command})
		parity = parity and bool(result.get("ok", false)) \
			and runtime_now.station_m == float(tick["station"]) and runtime_now.lateral_m == float(tick["lateral"]) \
			and runtime_now.car.slip_deg() == float(tick["slip"]) and runtime_now.car.speed_m_s() == float(tick["speed"]) \
			and runtime_now.drift_phase == int(tick["phase"])
	check(parity, "style enable/disable preserves committed motion and drift phase")
	check(stock_sim.state.results() == sim.state.results(), "style leaves the classification unchanged")
	check(stock_sim.cars["human"].style_state == null, "stock runtime allocates no style state")
	check(stock_sim.style_points("human") == 0, "stock style total is zero")
	var detached_default := Schema.default_profile()
	var detached_sealed := Schema.seal(detached_default)
	check(detached_sealed.ok, "default profile seals")
	var detached: Dictionary = detached_sealed["profile"]
	var accepted := {"mode": Flow.Mode.QUICK_RACE, "outcome": Flow.Outcome.COMPLETED,
		"reward_eligible": true, "profile_id": detached["profile_id"], "car_id": Schema.STARTER_CAR_IDS[0],
		"finish_position": 8}
	var dnf := accepted.duplicate(true)
	dnf["outcome"] = Flow.Outcome.DNF
	check(not bool(RaceProgress.complete(detached, dnf, "event-000000000001", 1, 1_000_000, 50.0).get("ok", false)), "DNF cannot cash out style")
	var once := RaceProgress.complete(detached, accepted, "event-000000000001", 1, 1_000_000, 50.0)
	check(bool(once.get("ok", false)) and int(once["credits"]) == 268, "one-lap eighth with 50 style points scales to 268")
	var repeated := RaceProgress.complete(once["profile"], accepted, "event-000000000001", 1, 1_000_000, 50.0)
	check(bool(repeated.get("ok", false)) and bool(repeated.get("already_applied", false)) and int(repeated["credits"]) == 0, "same event reward is exactly once")
	check(int(once["profile"]["credits"]) == 268 and detached["credits"] == 0, "detached payout does not mutate input profile")
	var wrong_mode := accepted.duplicate(true)
	wrong_mode["mode"] = Flow.Mode.PRACTICE
	check(not bool(RaceProgress.complete(detached, wrong_mode, "event-000000000001", 1, 1_000_000, 50.0).get("ok", false)), "ineligible mode cannot cash out style")
	check(not stock_sim.enable_style_scoring("human", zones), "finished simulation refuses style activation")
	_finish()

func _finish() -> void:
	print("RIVIERA_STYLE_DRIVE ", JSON.stringify(drive_report))
	print("riviera_style checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
