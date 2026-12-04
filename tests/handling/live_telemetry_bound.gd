extends SceneTree
## Focused live-history regression. Run with:
## godot --headless --path <private-checkout> --script tests/handling/live_telemetry_bound.gd

const Simulation := preload("res://src/race/race_simulation.gd")
const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	var course = Lab.load_course()
	var recipes = Lab.load_recipes()
	_check(bool(course.get("ok", false)) and bool(recipes.get("ok", false)), "committed fixtures load")
	if not failures.is_empty():
		quit(1)
		return
	var participants := [{"participant_id": "sparrow.0", "grid_slot": 0, "is_human": true}]
	var options := {"max_ticks": 1100, "countdown_seconds": 0.0, "finish_policy": "standard", "safety_cap_seconds": 100.0}
	var full_built := Simulation.build(course["progress"], participants, recipes["tuning"], options)
	var live_built := Simulation.build(course["progress"], participants, recipes["tuning"], options)
	_check(bool(full_built.get("ok", false)) and bool(live_built.get("ok", false)), "standalone simulations build")
	if not failures.is_empty():
		quit(1)
		return
	var full: Simulation = full_built["simulation"]
	var live: Simulation = live_built["simulation"]
	_check(not full.initial_state()["options"].has("telemetry_limit"), "runtime limit stays outside replay schema")
	_check(live.set_live_telemetry_limit(Simulation.PRACTICE_TELEMETRY_LIMIT), "live limit opts in")
	_check(not live.set_live_telemetry_limit(-1), "negative live limit refuses")
	_check(full.state.begin_countdown()["ok"] and live.state.begin_countdown()["ok"], "countdowns start")
	for tick in range(1100):
		var commands := {"sparrow.0": {"throttle": 1.0, "steer": 0.0, "brake": 0.0, "handbrake": 0.0}}
		var full_step := full._step_tick(commands)
		var live_step := live._step_tick(commands)
		_check(bool(full_step.get("ok", false)) and bool(live_step.get("ok", false)), "actual fixed tick %d commits" % tick)
	_check(full.state.race_ticks == 1100 and live.state.race_ticks == 1100, "both simulations commit 1100 actual ticks")
	_check(full.telemetry.size() == 1100, "standalone default retains complete trace")
	_check(live.telemetry.size() == Simulation.PRACTICE_TELEMETRY_LIMIT, "live trace stays at Practice capacity")
	_check(int(live.telemetry.front()["tick"]) == 501 and int(live.telemetry.back()["tick"]) == 1100,
		"live window witnesses exactly the newest 600 ticks")
	_check(live.telemetry.back() == full.telemetry.back(), "current committed tick record is unchanged")
	_check(live.state.snapshot() == full.state.snapshot(), "bound does not change effective race state")
	_check(live.state.results() == full.state.results(), "bound does not change effective results")
	_check(live.set_live_telemetry_limit(0), "live limit can be disabled")
	live._append_telemetry(live.telemetry.back().duplicate(true))
	_check(live.telemetry.size() == Simulation.PRACTICE_TELEMETRY_LIMIT + 1,
		"disabled limit resumes complete recording without clearing witness")
	var practice_built := Simulation.build(course["progress"], participants, recipes["tuning"],
		{"max_ticks": 650, "countdown_seconds": 0.0, "finish_policy": "free_run", "safety_cap_seconds": null})
	_check(bool(practice_built.get("ok", false)), "Practice builds with its existing free-run policy")
	if bool(practice_built.get("ok", false)):
		var practice: Simulation = practice_built["simulation"]
		practice.state.begin_countdown()
		for tick in range(650):
			practice._step_tick({"sparrow.0": {"throttle": 1.0}})
		_check(practice.telemetry.size() == Simulation.PRACTICE_TELEMETRY_LIMIT
			and int(practice.telemetry.front()["tick"]) == 51 and int(practice.telemetry.back()["tick"]) == 650,
			"Practice retains its existing 600-tick live window")
	print("LIVE_TELEMETRY_RESULT ", JSON.stringify({"checks": checks, "failures": failures,
		"actual_ticks": full.state.race_ticks, "standalone_records": full.telemetry.size(),
		"live_records_at_cap": Simulation.PRACTICE_TELEMETRY_LIMIT,
		"live_window_first_tick": 501, "live_window_last_tick": 1100}))
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("LIVE_TELEMETRY_FAIL ", label)
