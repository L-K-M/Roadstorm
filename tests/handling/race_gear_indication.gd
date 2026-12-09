extends SceneTree
## ci-timeout: 300
## RaceSimulation drives the HUD gear indication from the committed car state:
## every running tick advances one AutomaticGearbox per car and mirrors the
## selected gear into CarState.gear_index. A race must show forward gears above
## 1 as speed rises, and R (-1) once the motor's reverse latch engages. The
## gearbox is indication-only, so two identical races must publish identical
## gear traces and the car trajectories must be unchanged by it.
## Run with: godot --headless --path <checkout> --script tests/handling/race_gear_indication.gd

const Simulation := preload("res://src/race/race_simulation.gd")
const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const State := preload("res://src/race/race_state.gd")
const ArcadeMotor := preload("res://src/simulation/arcade_motor.gd")
const CarState := preload("res://src/simulation/car_state.gd")
const HandlingMapper := preload("res://src/data/handling_recipe_mapper.gd")
const RecipeTuning := preload("res://src/race/race_recipe_tuning.gd")

const CAR := "gear.0"
const RUN_TICKS := 360
const REVERSE_TICKS := 40

var checks := 0
var failures: Array[String] = []
var progress: CourseProgress.Progress
var tuning: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var course := Lab.load_course()
	var recipes := Lab.load_recipes()
	check(bool(course.get("ok", false)) and bool(recipes.get("ok", false)), "committed fixtures load")
	if failures.is_empty():
		progress = course["progress"]
		tuning = recipes["tuning"]
		_forward_gears()
		_reverse_gear()
		_determinism()
	print("RACE_GEAR_INDICATION_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	AppQuit.request(self, 0 if failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func options(max_ticks := 4000) -> Dictionary:
	return {"max_ticks": max_ticks, "countdown_seconds": 0.0, "finish_policy": "standard", "safety_cap_seconds": 200.0}


func build() -> Dictionary:
	return Simulation.build(progress, [{"participant_id": CAR, "grid_slot": 0, "is_human": true}], {CAR: _recipe_motor("comet")}, options())


func _recipe_motor(p_name: String) -> ArcadeMotor.MotorTuning:
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % p_name))
	return RecipeTuning.from_handling(HandlingMapper.map_handling(recipe).handling)


## Full-throttle straight: gear 1 at the line, then rising forward gears.
func _forward_gears() -> void:
	var built := build()
	check(bool(built.get("ok", false)), "kinematic race builds")
	if not built.get("ok", false):
		return
	var sim: RaceSimulation = built["simulation"]
	check(sim.cars[CAR].car.gear_index == 1, "a fresh car starts in gear 1")
	sim.state.begin_countdown()
	var gears: Array[int] = []
	var trace: Array = []
	for tick in range(RUN_TICKS):
		var result := sim._step_tick({CAR: {"throttle": 1.0, "steer": 0.0, "brake": 0.0, "handbrake": 0.0}})
		if not bool(result.get("ok", false)):
			check(false, "tick %d accepted: %s" % [tick, str(result)])
			return
		var car: CarState = sim.cars[CAR].car
		gears.append(car.gear_index)
		trace.append([car.gear_index, car.velocity_m_s, car.position_m])
		check(car.gear_index == -1 or (car.gear_index >= 1 and car.gear_index <= 8), "gear %d stays in the mirrored domain" % car.gear_index)
	var max_gear := 1
	for gear in gears:
		max_gear = maxi(max_gear, gear)
	check(gears[0] == 1, "gear 1 is held at the start of the run")
	check(max_gear >= 2, "forward gears rise above 1 as the car accelerates (max %d)" % max_gear)
	check(gears[gears.size() - 1] == max_gear, "the final gear is the top gear reached on a steady throttle")


## Brake from a standstill until the motor latches reverse: the HUD gear must
## follow to R (-1).
func _reverse_gear() -> void:
	var built := build()
	check(bool(built.get("ok", false)), "reverse race builds")
	if not built.get("ok", false):
		return
	var sim: RaceSimulation = built["simulation"]
	sim.state.begin_countdown()
	for tick in range(30):
		sim._step_tick({CAR: {}})
	var reverse_engaged := false
	for tick in range(REVERSE_TICKS):
		var result := sim._step_tick({CAR: {"throttle": 0.0, "steer": 0.0, "brake": 1.0, "handbrake": 0.0}})
		if not bool(result.get("ok", false)):
			check(false, "reverse tick %d accepted: %s" % [tick, str(result)])
			return
		if sim.cars[CAR].car.reverse_engaged:
			reverse_engaged = true
			check(sim.cars[CAR].car.gear_index == -1, "the committed reverse latch shows R")
			break
	check(reverse_engaged, "holding the brake at a standstill engages reverse")


## The gearbox is deterministic: two identical scripted races publish identical
## gear traces, and the gear indication does not perturb the car trajectory.
func _determinism() -> void:
	var first := _scripted_run()
	var second := _scripted_run()
	check(not first.is_empty() and not second.is_empty(), "both scripted runs complete")
	if first.is_empty() or second.is_empty():
		return
	check(first["gears"] == second["gears"], "identical races publish identical gear traces")
	check(first["trace"] == second["trace"], "the gear indication does not change the car trajectory")


func _scripted_run() -> Dictionary:
	var built := build()
	if not built.get("ok", false):
		return {}
	var sim: RaceSimulation = built["simulation"]
	sim.state.begin_countdown()
	var gears: Array[int] = []
	var trace: Array = []
	for tick in range(RUN_TICKS):
		var result := sim._step_tick({CAR: {"throttle": 1.0, "steer": 0.25, "brake": 0.0, "handbrake": 0.0}})
		if not bool(result.get("ok", false)):
			return {}
		var car: CarState = sim.cars[CAR].car
		gears.append(car.gear_index)
		trace.append([car.position_m, car.velocity_m_s, car.heading_rad])
	return {"gears": gears, "trace": trace}
