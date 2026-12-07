extends SceneTree
## ci-timeout: 180
## Headless negative controls for RaceWorldBudgetLab's lap completion (J53).
##
## A lap run may only end as `every_seat_lapped` and pass when the race's
## seat map holds exactly the layout's seats (slots 0 to players - 1, each a
## participant of the race) and every one of them lapped. This builds one
## four-player RaceWorld as the lab does, binds a lab to it without drawing,
## sets lap indices directly and judges `_lap_done()` and
## `_incomplete_reason()`:
## - the complete map with no seat lapped keeps the lap running;
## - the complete map with every seat lapped ends it and passes (control);
## - an empty map, a map missing a seat, a map whose seat names a participant
##   the race does not have, and a four-seat map under the one-view layout
##   must each end the lap without `every_seat_lapped` and fail with a reason
##   naming the seats;
## - a scene run passes with the complete map and fails with a seat reason for
##   the empty, short and unknown-participant maps.
## Prints RACE_WORLD_BUDGET_LAP_COMPLETION {...}; exits 1 on any failed check.

const RaceScene := preload("res://scenes/race.tscn")
const COURSE_ID := "course.riviera_run"
## Enough paired samples that only the seat set can fail the run.
const SAMPLES := {"samples": 100, "paired_samples": 99}

var _checks := 0
var _failures: Array[String] = []
var _cases := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var made := {}
	var config := RaceWorldBudgetAutopilot.make_config(COURSE_ID, 4, RaceWorldBudgetLab.CAR_ID, [], made)
	_check(config != null, "local config: " + str(made.get("error", "")))
	if config == null:
		_finish()
		return
	var race := RaceScene.instantiate() as RaceWorld
	race.local_config = config
	root.add_child(race)
	race.set_physics_process(false)
	race.set_process(false)
	var ready := race._initialized and race.setup_error.is_empty()
	_check(ready, "RaceWorld setup: " + race.setup_error)
	if ready:
		_check_cases(race)
	race.queue_free()
	await process_frame
	await process_frame
	_finish()


func _check_cases(p_race: RaceWorld) -> void:
	var full: Dictionary = p_race._participant_for_slot.duplicate()
	_check(full.size() == 4, "the four-player race has %d seats" % full.size())
	_expect(p_race, "four_view", full, false, "the complete map, no seat lapped", false, false)
	_expect(p_race, "four_view", full, true, "the complete map, every seat lapped", true, true)
	_expect(p_race, "four_view", {}, true, "an empty seat map", true, false)
	var short := full.duplicate()
	short.erase(3)
	_expect(p_race, "four_view", short, true, "a map without seat 3", true, false)
	var dangling := full.duplicate()
	dangling[1] = "participant.not_in_this_race"
	_expect(p_race, "four_view", dangling, true, "a seat naming an unknown participant", true, false)
	_expect(p_race, "one_view", full, true, "four seats under the one-view layout", true, false)
	_expect_scene(p_race, "four_view", full, "the complete map", true)
	_expect_scene(p_race, "four_view", {}, "an empty seat map", false)
	_expect_scene(p_race, "four_view", short, "a map without seat 3", false)
	_expect_scene(p_race, "four_view", dangling, "a seat naming an unknown participant", false)
	p_race._participant_for_slot = full


## A scene run has no lap, but the seat set it measured must still be exactly
## the layout's: a scene result with a lost or short seat map fails.
func _expect_scene(p_race: RaceWorld, p_layout: String, p_map: Dictionary, p_case: String, p_pass: bool) -> void:
	_cases += 1
	var lab := RaceWorldBudgetLab.new()
	lab.apply_layout(p_layout)
	lab.mode = RaceWorldBudgetLab.Mode.SCENE
	lab.race = p_race
	p_race._participant_for_slot = p_map
	var reason := lab._incomplete_reason(SAMPLES, lab._seat_completion())
	if p_pass:
		_check(reason.is_empty(), "scene %s %s: the scene should pass, got \"%s\"" % [p_layout, p_case, reason])
		return
	_check(reason.contains("seat"), "scene %s %s: the scene passed or gave no seat reason (\"%s\")" % [p_layout, p_case, reason])


## Binds a fresh lab of `p_layout` to the race with `p_map` as its seat map,
## sets every real seat's lap index, and compares the lab's verdicts.
func _expect(p_race: RaceWorld, p_layout: String, p_map: Dictionary, p_lapped: bool, p_case: String,
		p_done: bool, p_pass: bool) -> void:
	_cases += 1
	var lab := RaceWorldBudgetLab.new()
	lab.apply_layout(p_layout)
	lab.race = p_race
	p_race._participant_for_slot = p_map
	for participant: RaceSimulation.RaceState.RaceParticipant in p_race.simulation.state.participants:
		# lap_index is read-only; the control writes its backing field.
		participant._lap_index = 1 if p_lapped else 0
	var done := lab._lap_done()
	_check(done == p_done, "%s %s: _lap_done() is %s, expected %s" % [p_layout, p_case, str(done), str(p_done)])
	var reason := lab._incomplete_reason(SAMPLES, lab._seat_completion())
	if p_pass:
		_check(lab._finished_reason == "every_seat_lapped" and reason.is_empty(),
			"%s %s: the lap should pass, got finished_reason %s and \"%s\"" % [p_layout, p_case, lab._finished_reason, reason])
		return
	if not p_done:
		return
	_check(lab._finished_reason != "every_seat_lapped", "%s %s: the lap ended as every_seat_lapped" % [p_layout, p_case])
	_check(reason.contains("seat"), "%s %s: the run passed or gave no seat reason (\"%s\")" % [p_layout, p_case, reason])


func _check(p_ok: bool, p_message: String) -> void:
	_checks += 1
	if not p_ok:
		_failures.append(p_message)


func _finish() -> void:
	var passed := _failures.is_empty() and _checks > 0
	print("RACE_WORLD_BUDGET_LAP_COMPLETION " + JSON.stringify({"cases": _cases, "checks": _checks, "failed": _failures.size(),
		"failures": _failures, "pass": passed}))
	quit(0 if passed else 1)
