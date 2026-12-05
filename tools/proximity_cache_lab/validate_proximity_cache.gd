extends SceneTree
## Focused deterministic regression for the per-call proximity distance cache.
## Run with:
## godot --headless --path <checkout> --script tools/proximity_cache_lab/validate_proximity_cache.gd

const RaceSimulation := preload("res://src/race/race_simulation.gd")
const RaceJoltBackend := preload("res://src/race/race_jolt_backend.gd")
const SeededRaceLab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")

const IDS := [
	"sparrow.0", "sparrow.1", "sparrow.2", "sparrow.3", "sparrow.4",
]

var checks := 0
var failures: Array[String] = []


class CountingSimulation extends RaceSimulation:
	var traffic_distance_calls: Array[String] = []

	func _traffic_distance(p_id: String) -> float:
		traffic_distance_calls.append(p_id)
		return super._traffic_distance(p_id)


func _initialize() -> void:
	_run()
	quit(0 if failures.is_empty() else 1)


func _run() -> void:
	var built := _build_simulation()
	if not bool(built.get("ok", false)):
		_check(false, "simulation fixture builds: " + str(built.get("error", "")))
		_finish()
		return
	var sim: CountingSimulation = built["simulation"]
	var expected_ranking: Array = IDS.duplicate()
	_check(sim.state.ranking() == expected_ranking, "fixture ranking is deterministic")
	var all_participants: Array = sim.state._participants.duplicate()
	sim.state._participants = []
	sim.traffic_distance_calls.clear()
	_check(sim._proximity_pairs().is_empty() and sim.traffic_distance_calls.is_empty(),
		"empty ranking reads no distances")
	sim.state._participants = [all_participants[0]]
	sim.traffic_distance_calls.clear()
	_check(sim._proximity_pairs().is_empty() and sim.traffic_distance_calls.is_empty(),
		"single racer reads no distances")
	sim.state._participants = all_participants

	# Kinematic fallback: inclusive route and lateral boundaries, nested pair
	# order, per-participant counters, and one distance read per ranked car.
	_set_kinematic_geometry(sim)
	_reset_observations(sim)
	var first_pairs := sim._proximity_pairs()
	var expected_first := [["sparrow.0", "sparrow.1"], ["sparrow.1", "sparrow.2"]]
	_check(first_pairs == expected_first, "kinematic pair order and inclusive contact boundary")
	_check(_counters(sim) == [1, 2, 1, 0, 0], "kinematic proximity counters")
	_check(sim.traffic_distance_calls == expected_ranking,
		"kinematic call reads each ranked traffic distance exactly once")
	_check(_drift_contacts(sim) == [false, false, false, false, false],
		"legacy drift revision leaves drift_contact unchanged")

	# The same pairs retain their side effects when the drift revision is on.
	sim.drift_phase_revision = 1
	_reset_observations(sim)
	var drift_pairs := sim._proximity_pairs()
	_check(drift_pairs == expected_first, "drift revision preserves pair order")
	_check(_counters(sim) == [1, 2, 1, 0, 0], "drift revision preserves proximity counters")
	_check(_drift_contacts(sim) == [true, true, true, false, false],
		"drift contact is set only for participating cars")
	_check(sim.traffic_distance_calls == expected_ranking,
		"drift call reads each ranked traffic distance exactly once")

	# A cache local to one call must not survive changes to runtime geometry.
	sim.drift_phase_revision = 0
	sim.cars["sparrow.1"].distance_m = 20.0
	sim.cars["sparrow.2"].distance_m = 0.0
	_reset_observations(sim)
	var changed_pairs := sim._proximity_pairs()
	_check(changed_pairs == [["sparrow.0", "sparrow.2"]],
		"separate kinematic call observes changed runtime distances")
	_check(_counters(sim) == [1, 0, 1, 0, 0],
		"separate kinematic call resets pair-derived counters")
	_check(sim.traffic_distance_calls == expected_ranking,
		"separate kinematic call rereads every ranked traffic distance")

	# Use the production backend and CarBody types directly. No setup or physics
	# step is needed to exercise projection_station_s lookup and missing-body
	# fallback, so the fixture remains deterministic and scene-free.
	_set_jolt_geometry(sim)
	_reset_observations(sim)
	var jolt_first := sim._proximity_pairs()
	var expected_jolt_first := [
		["sparrow.0", "sparrow.1"],
		["sparrow.0", "sparrow.3"],
		["sparrow.1", "sparrow.3"],
	]
	_check(jolt_first == expected_jolt_first,
		"Jolt cursors drive route gaps and a missing body falls back to runtime distance")
	_check(_counters(sim) == [2, 2, 0, 2, 0], "Jolt proximity counters")
	_check(sim.traffic_distance_calls == expected_ranking,
		"Jolt call reads each ranked traffic distance exactly once")

	# projection_station_s is the changing physical cursor. A later call must
	# observe the new value rather than reusing a cache from the prior call.
	var backend: RaceJoltBackend = sim.jolt_backend
	backend.bodies["sparrow.1"].projection_station_s = 101.9
	backend.bodies["sparrow.2"].projection_station_s = 103.8
	_reset_observations(sim)
	var jolt_changed := sim._proximity_pairs()
	print("PROXIMITY_OBSERVED ", JSON.stringify({"pairs": jolt_changed, "counters": _counters(sim)}))
	_check(jolt_changed == [
		["sparrow.0", "sparrow.1"],
		["sparrow.0", "sparrow.2"],
		["sparrow.0", "sparrow.3"],
		["sparrow.1", "sparrow.2"],
		["sparrow.1", "sparrow.3"],
		["sparrow.2", "sparrow.3"],
	], "separate Jolt call observes changed physical cursors")
	_check(_counters(sim) == [3, 3, 3, 3, 0],
		"changed Jolt cursors produce the expected counters")
	_check(sim.traffic_distance_calls == expected_ranking,
		"separate Jolt call rereads every ranked traffic distance")
	_finish()


func _build_simulation() -> Dictionary:
	var course := SeededRaceLab.load_course()
	var recipes := SeededRaceLab.load_recipes()
	if not bool(course.get("ok", false)):
		return course
	if not bool(recipes.get("ok", false)):
		return recipes
	var participants: Array = []
	for slot in range(IDS.size()):
		participants.append({
			"participant_id": IDS[slot],
			"display_name": IDS[slot],
			"is_human": false,
			"grid_slot": slot,
		})
	var base_ids := ["sparrow.0", "comet.0", "slidewinder.0"]
	var tuning := {}
	for index in range(IDS.size()):
		tuning[IDS[index]] = recipes["tuning"][base_ids[index % base_ids.size()]]
	var built := RaceSimulation.build(course["progress"], participants, tuning, {
		"max_ticks": 1000,
		"countdown_seconds": 0.0,
		"finish_policy": "standard",
		"safety_cap_seconds": 100.0,
	})
	if not bool(built.get("ok", false)):
		return built
	var base: RaceSimulation = built["simulation"]
	var sim := CountingSimulation.new()
	sim.state = base.state
	sim.cars = base.cars
	for index in range(IDS.size()):
		# Ranking is descending committed progress, independent of the traffic
		# geometry configured below.
		base.state.participant(IDS[index])._progress_m = 50.0 - float(index) * 10.0
	return {"ok": true, "simulation": sim}


func _set_kinematic_geometry(sim: RaceSimulation) -> void:
	var distances := [0.0, 3.8, 7.6, 100.0, 3.8]
	var laterals := [0.0, 0.0, 0.0, 0.0, 4.0]
	for index in range(IDS.size()):
		var runtime: RaceSimulation.CarRuntime = sim.cars[IDS[index]]
		runtime.distance_m = distances[index]
		runtime.lateral_m = laterals[index]
		runtime.proximity_ticks = 0
		runtime.drift_contact = false


func _set_jolt_geometry(sim: RaceSimulation) -> void:
	var distances := [1000.0, 2000.0, 3000.0, 100.0, 4000.0]
	var laterals := [0.0, 0.0, 0.0, 0.0, 4.0]
	for index in range(IDS.size()):
		var runtime: RaceSimulation.CarRuntime = sim.cars[IDS[index]]
		runtime.distance_m = distances[index]
		runtime.lateral_m = laterals[index]
		runtime.proximity_ticks = 0
		runtime.drift_contact = false
	var backend := RaceJoltBackend.new(sim)
	var cursors := {
		"sparrow.0": 100.0,
		"sparrow.1": 100.0,
		"sparrow.2": 104.0,
		# sparrow.3 intentionally has no body and uses distance_m = 100.0.
	}
	for id in cursors:
		var body := RaceJoltBackend.CarBody.new()
		body.projection_station_s = float(cursors[id])
		backend.bodies[id] = body
	sim.jolt_backend = backend


func _reset_observations(sim: CountingSimulation) -> void:
	sim.traffic_distance_calls.clear()
	for id in IDS:
		var runtime: RaceSimulation.CarRuntime = sim.cars[id]
		runtime.proximity_ticks = 0
		runtime.drift_contact = false


func _counters(sim: RaceSimulation) -> Array[int]:
	var values: Array[int] = []
	for id in IDS:
		var runtime: RaceSimulation.CarRuntime = sim.cars[id]
		values.append(runtime.proximity_ticks)
	return values


func _drift_contacts(sim: RaceSimulation) -> Array[bool]:
	var values: Array[bool] = []
	for id in IDS:
		var runtime: RaceSimulation.CarRuntime = sim.cars[id]
		values.append(runtime.drift_contact)
	return values


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("PROXIMITY_CACHE_FAIL ", label)


func _finish() -> void:
	print("PROXIMITY_CACHE_SUMMARY checks=%d failures=%d" % [checks, failures.size()])
	for failure in failures:
		printerr("PROXIMITY_CACHE_FAILURE ", failure)
