extends SceneTree
## Real-flow solo Career lab: the actual main menu starts, resumes and routes a
## complete Coastal Cup through RaceWorld and the real CareerCup/ProfileSession
## services, with real three-lap outcomes driven by the existing lab driver.
## Nothing here fabricates a classification: every committed result comes from
## RaceState's authoritative order after the simulation finished.

const MENU := "res://scenes/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
const CareerLaunch := preload("res://src/progression/career_launch.gd")
const CareerCup := preload("res://src/progression/career_cup.gd")
const CupCatalog := preload("res://src/progression/cup_catalog.gd")
const RewardRules := preload("res://src/progression/reward_rules.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const COASTAL := "cup.coastal"
const COASTAL_COURSES := ["course.riviera_run", "course.emerald_rally"]

var checks := 0
var failures: Array[String] = []
var _catalog: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var loaded := CupCatalog.load_default()
	_check(loaded["ok"], "real CupCatalog loads")
	_catalog = loaded["catalog"]
	change_scene_to_file(MENU)
	var menu := (await _await_scene(MENU)) as MainMenuPlaceholder
	_check(menu != null and menu._career_button.text == "Start Coastal Cup", "a fresh menu offers the Coastal Cup")
	if menu == null:
		_finish()
		return
	_check(menu._career_button.disabled, "Career waits for a saved profile")
	var preview := menu._career_status.text
	_check(preview.contains("Riviera Run, then Emerald Rally") and preview.contains("3 laps each") and preview.contains("stock cars"), "Coastal preview gives the schedule and rival equipment")
	menu._select_profile_slot(0)
	_check(menu._career_button.disabled and menu._career_status.text.contains("Choose a saved profile") and not menu._career_status.text.contains("restore"), "Guest gets profile selection guidance without a recovery warning")
	menu._select_profile_slot(1)
	_check(menu._career_note.text.contains("Classic Only"), "the menu states the Classic Only field explicitly")
	menu._career_cup.select(3)
	menu._refresh_career()
	_check(menu._career_button.text == "Locked", "Storm Tour is locked on a fresh profile")
	menu._career_cup.select(1)
	menu._refresh_career()
	_check(menu._career_button.disabled and menu._career_button.text == "Locked", "Highlands is gated behind Coastal on a fresh profile")
	menu._career_cup.select(0)
	menu._save_button.pressed.emit()
	menu._refresh_career()
	_check(not menu._career_button.disabled, "saving a profile enables Career")
	var before := ProfileSession.new().load()
	_check(before.ok, "profile exists on disk before Career")
	# Racer difficulty selects the standard 45 s deadline so an idle human is
	# classified DNF by the real RaceState deadline (rookie would wait 300 s).
	menu._quick_race_difficulty.select(1)
	menu._car_option.select(0)
	menu._career_button.pressed.emit()
	var race := (await _await_scene(RACE)) as RaceWorld
	_check(race != null and race._initialized, "Career round 1 starts from the menu: " + (race.setup_error if race != null else "no scene"))
	if race == null or not race._initialized:
		_finish()
		return
	var started := ProfileSession.new().load()
	_check(started.ok and started.generation == before.generation + 1 and started.profile["cups"].has(COASTAL), "starting the cup saves one generation")
	var track: Dictionary = started.profile["cups"][COASTAL]
	_check(track["roster"].size() == 8 and track["status"] == "active" and track["difficulty"] == "racer", "saved fixed eight-participant active track")
	_check(race._active_event.mode == "career" and race._active_event.laps == 3 and race._active_event.finish_policy == "standard", "race runs the Career three-lap standard deadline")
	_check(race._active_event.course_id == COASTAL_COURSES[0] and race._active_event.seeded_grid == false, "cup schedule sets the course; grid is the saved cup grid")
	_check(race.flow.snapshot()["state_name"] == "racing" and race.flow._attempt_mode == GameFlow.Mode.CAREER, "GameFlow runs in CAREER mode")
	_check(race.career_context["profile_generation"] == started.generation and race.career_context["pending_token"] == track["pending_token"], "launch bound the saved generation and pending token")
	var roster_ids := {}
	for participant: Dictionary in track["roster"]:
		roster_ids[str(participant["participant_id"])] = participant
	_check(roster_ids.size() == 8 and track["human_id"] == CareerLaunch.HUMAN_PARTICIPANT_ID, "roster holds the human and seven fixed participants")
	_check(track["roster"].filter(func(p: Dictionary) -> bool: return p["family"] == "classic").size() == 7, "seven Classic Racers; no Roadstormer is fabricated")
	var grid: Dictionary = CareerLaunch.grid_plan(track["roster"], track["human_id"], int(track["seed"]), 0)
	_check(race.simulation.cars.size() == 8 and race.simulation.state.participant(race.HUMAN_ID).grid_slot == int(grid["human_slot"]), "the human starts on the rotating Career grid slot")
	var ai_ok := true
	var personalities := {}
	var recipes := {}
	for id: String in race.simulation.cars:
		if id == race.HUMAN_ID:
			continue
		var saved: Dictionary = roster_ids.get(id, {})
		if saved.is_empty() or race._recipe_for_id[id] != saved["ai_recipe"] or race.simulation.cars[id].personality_name != saved["personality"]:
			ai_ok = false
		personalities[race.simulation.cars[id].personality_name] = true
		recipes[race._recipe_for_id[id]] = true
	_check(ai_ok, "AI ids, recipes and personalities come from the saved roster")
	_check(personalities.size() == 3 and recipes.size() == 3, "all three Classic personalities and starter recipes are present")
	var stock: Dictionary = race._load_tuning()["tuning"]
	var stock_ok := true
	for id: String in race.simulation.cars:
		if id != race.HUMAN_ID and _tuning_values(race.simulation.tuning_by_id[id]) != _tuning_values(stock[race._recipe_for_id[id]]):
			stock_ok = false
	_check(stock_ok, "AI run authentic stock recipe tuning for the 0/0/0 Coastal preset")
	_check(race._status.text.contains("CAREER R1/2"), "HUD names the Career round")
	# Real DNF: the human never drives; the standard deadline classifies it.
	var dnf := await _drive_to_result(race, false)
	_check(dnf.get("outcome") == GameFlow.Outcome.DNF and dnf.get("reward_eligible") == false, "an idle human is really classified DNF by RaceState")
	_check(race._career_last.get("code") == "human-dnf-event-pending", "CareerCup refuses the DNF and leaves the event pending")
	_check(race._results.text.contains("stays pending") and race._flow_button_texts().has("Retry Round (R)"), "results offer an explicit pending retry")
	var after_dnf := ProfileSession.new().load()
	_check(after_dnf.generation == started.generation and after_dnf.profile["credits"] == started.profile["credits"], "DNF changes no generation or credits")
	_check(after_dnf.profile["cups"][COASTAL]["event_results"].is_empty() and after_dnf.profile["cups"][COASTAL]["pending_token"] == track["pending_token"], "DNF keeps the pending token and earlier results")
	var first_token: String = race.career_context["pending_token"]
	_check(race.rematch(), "the pending round retries")
	var first := await _drive_to_result(race, true)
	var place := int(first.get("finish_position", 0))
	_check(first.get("outcome") == GameFlow.Outcome.COMPLETED and first.get("mode") == GameFlow.Mode.CAREER and first.get("reward_eligible") == true, "retry produces an eligible real Career finish")
	var payout := RewardRules.race_credits(RewardRules.Mode.CAREER_SOLO, RewardRules.Outcome.FINISHED, place, 3, 0.0)
	var saved := ProfileSession.new().load()
	_check(saved.ok and int(race._career_last["credits"]) == int(payout["credits"]) and saved.profile["credits"] == int(started.profile["credits"]) + int(payout["credits"]), "credits follow RewardRules once: %s" % str(race._career_last))
	_check(saved.generation == started.generation + 1 and saved.profile["next_event_sequence"] == started.profile["next_event_sequence"] + 1, "one atomic publication advances generation and sequence")
	track = saved.profile["cups"][COASTAL]
	var first_classification: Dictionary = track["event_results"][0]["classification"]
	_check(track["event_results"].size() == 1 and track["points"] == CupStandings.points_for_place(place), "stored classification and human points match the real place %d" % place)
	_check(first_classification["finish_order"].has(CareerLaunch.HUMAN_PARTICIPANT_ID) and not first_classification["dnf"].has(CareerLaunch.HUMAN_PARTICIPANT_ID), "classification names the roster human, not the simulation id")
	_check(first_classification["finish_order"].size() + first_classification["dnf"].size() == 8, "all eight fixed participants are classified")
	_check(saved.profile["unlocked_car_ids"].size() == 3, "a partial cup unlocks nothing")
	var again = CareerCup.complete(saved.profile, _catalog, COASTAL, first_token, COASTAL_COURSES[0], first_classification, first, 3, 1, 0.0)
	_check(again.ok and again.already_applied and not again.changed and again.credits == 0 and again.profile["credits"] == saved.profile["credits"] and int(again.profile["generation"]) == saved.generation, "replaying the same result is idempotent (%s)" % str(again.code))
	_check(not race.rematch(), "a committed round cannot be re-driven")
	_check(race._results.text.contains("credits earned") and race._results.text.contains("Next: round 2/2"), "results show the payout and the route to the next round")
	_check(race.return_to_menu(), "results return to the menu")
	menu = (await _await_scene(MENU)) as MainMenuPlaceholder
	_check(menu != null and menu._career_button.text == "Race Round 2/2: Emerald Rally", "menu resumes the pending round after returning")
	if menu == null:
		_finish()
		return
	_check(menu._career_status.text.contains("R1 Riviera Run: done %d/8" % place) and menu._career_status.text.contains("R2 Emerald Rally: pending") and menu._career_status.text.contains("You %d pts" % CupStandings.points_for_place(place)), "menu shows round statuses and cup standings")
	_check(ProfileSession.new().load().profile["cups"][COASTAL]["pending_token"] == saved.profile["cups"][COASTAL]["pending_token"], "a fresh ProfileSession loads the same pending round")
	var moved := saved.profile.duplicate(true)
	moved["next_event_sequence"] += 1
	moved["checksum"] = ""
	var stale := ProfileSchemaV2.seal(moved)
	_check(stale.ok, "stale pending token is a valid saved state")
	if stale.ok:
		menu._apply_profile(stale.profile)
		menu._refresh_career()
		_check(not menu._career_button.disabled and menu._career_button.text == "Resume pending round",
			"a sequence advance leaves the ordinary Career resume button usable")
		menu._apply_profile(saved.profile)
		menu._refresh_career()
	menu._car_option.select(1)
	menu._career_button.pressed.emit()
	race = (await _await_scene(RACE)) as RaceWorld
	_check(race != null and race._initialized and race._active_event.course_id == COASTAL_COURSES[1] and race._active_event.car_id == "car.balanced_starter", "round 2 runs the scheduled course with the newly chosen unlocked car")
	if race == null or not race._initialized:
		_finish()
		return
	_check(race.career_context["grid"]["human_row"] != grid["human_row"] and race.career_context["roster"] == track["roster"], "the human row rotates while the roster stays fixed")
	for _frame in 120:
		await process_frame
	_check(race.return_to_menu(), "withdrawal from a live round returns to the menu")
	menu = (await _await_scene(MENU)) as MainMenuPlaceholder
	_check(menu != null and ProfileSession.new().load().generation == saved.generation, "withdrawal leaves the saved cup untouched")
	_check(menu != null and menu._career_button.text == "Race Round 2/2: Emerald Rally", "the withdrawn round stays pending")
	menu._car_option.select(1)
	menu._career_button.pressed.emit()
	race = (await _await_scene(RACE)) as RaceWorld
	if race == null or not race._initialized:
		_check(false, "round 2 restarts after withdrawal")
		_finish()
		return
	var second := await _drive_to_result(race, true)
	var place2 := int(second.get("finish_position", 0))
	_check(second.get("outcome") == GameFlow.Outcome.COMPLETED and second.get("car_id") == "car.balanced_starter", "round 2 completes with the chosen car")
	var final := ProfileSession.new().load()
	track = final.profile["cups"][COASTAL]
	var cup_place := int(race._career_last["cup_place"])
	_check(track["status"] == "completed" and track["event_results"].size() == 2 and track["pending_token"] == "complete", "the cup completes through real results")
	_check(cup_place == ProfileSchemaV2._derived_place(track) and cup_place == int(track["award_place"]), "stored cup place %d is derived from the classifications" % cup_place)
	var expected_awards: Array[String] = ["car.trailbox"]
	if cup_place <= CupCatalog.PODIUM_MAX_PLACE:
		expected_awards.append("car.longshot")
	var unlocked: Array = final.profile["unlocked_car_ids"]
	_check(unlocked.filter(func(car_id: String) -> bool: return not ProfileSchemaV2.STARTER_CAR_IDS.has(car_id)) == expected_awards, "awards %s match the derived place" % str(expected_awards))
	var second_payout := RewardRules.race_credits(RewardRules.Mode.CAREER_SOLO, RewardRules.Outcome.FINISHED, place2, 3, 0.0)
	_check(final.profile["credits"] == saved.profile["credits"] + int(second_payout["credits"]) and final.generation == saved.generation + 1, "second finish pays once in one publication")
	_check(race._results.text.contains("Cup complete: place %d" % cup_place) and not race.rematch(), "results announce the cup place and block a rematch")
	var replay = CareerCup.complete(final.profile, _catalog, COASTAL, first_token, COASTAL_COURSES[0], first_classification, first, 3, 1, 0.0)
	_check(replay.ok and replay.already_applied, "the first round stays idempotent after the cup completed")
	_check(race.return_to_menu(), "completed cup returns to the menu")
	menu = (await _await_scene(MENU)) as MainMenuPlaceholder
	_check(menu != null and not menu._career_button.disabled and menu._career_button.text == "Replay Coastal Cup (best place %d)" % cup_place, "menu shows best and offers explicit completed cup replay")
	if menu == null:
		_finish()
		return
	menu._on_career_pressed()
	_check(menu._career_replay_pending == COASTAL and menu._career_button.text.begins_with("Confirm replay") and menu.get_tree().current_scene == menu, "replay requires confirmation before replacing the completed track")
	menu._career_cup.select(1)
	menu._refresh_career()
	_check(menu._career_status.text.contains("engine level 1"), "Highlands preview names the rivals' engine upgrade")
	_check(not menu._career_button.disabled and menu._career_button.text == "Start Highlands Cup", "completed Coastal unlocks Highlands with real Engine preset physics")
	menu._career_button.pressed.emit()
	race = (await _await_scene(RACE)) as RaceWorld
	_check(race != null and race._initialized and race._active_event.course_id == "course.alpine_switchback", "Highlands course enters through the real launch path")
	if race != null and race._initialized:
		var highlands_recipes := race._load_tuning()
		var highlands_stock: Dictionary = highlands_recipes["tuning"]
		var highlands_tuning_ok := true
		var human_stock := true
		for id: String in race.simulation.cars:
			if id == race.HUMAN_ID:
				human_stock = human_stock and _tuning_values(race.simulation.tuning_by_id[id]) == _tuning_values(race._load_tuning()["tuning"][race._recipe_for_id[id]])
				continue
			var actual: ArcadeMotor.MotorTuning = race.simulation.tuning_by_id[id]
			var expected := Loadout.apply_to_motor(highlands_stock[race._recipe_for_id[id]], {"engine": 1, "tires": 0, "chassis": 0}, float(highlands_recipes["top_speed_m_s"][race._recipe_for_id[id]]))
			highlands_tuning_ok = highlands_tuning_ok and expected.ok and _tuning_values(actual) == _tuning_values(expected.motor) and actual.ordinary_speed_cap_m_s > 0.0
		_check(highlands_tuning_ok, "Highlands AI uses actual stock-relative 1/0/0 acceleration and capped tuning")
		_check(human_stock, "Highlands human remains on stock tuning")
		var highlands_courses := ["course.alpine_switchback", "course.canyon_voltage"]
		for round in highlands_courses.size():
			_check(race._active_event.course_id == highlands_courses[round], "Highlands uses scheduled course")
			var classified := await _drive_to_result(race, true)
			_check(classified.get("outcome") == GameFlow.Outcome.COMPLETED, "Highlands round %d finishes" % (round + 1))
			var highlands_save := ProfileSession.new().load()
			var highlands_track: Dictionary = highlands_save.profile.get("cups", {}).get("cup.highlands", {})
			_check(highlands_save.ok and highlands_track.get("event_results", []).size() == round + 1,
				"Highlands round %d publishes once" % (round + 1))
			_check(race.return_to_menu(), "Highlands results return to the main menu")
			menu = (await _await_scene(MENU)) as MainMenuPlaceholder
			if menu == null:
				_finish()
				return
			if round == highlands_courses.size() - 1:
				_check(highlands_track.get("status") == "completed" and highlands_save.profile["unlocked_car_ids"].has("car.meridian"),
					"Highlands completion and its guaranteed car award are durable")
				break
			menu._career_cup.select(1)
			menu._refresh_career()
			menu._career_button.pressed.emit()
			race = (await _await_scene(RACE)) as RaceWorld
			if race == null or not race._initialized:
				_check(false, "the second Highlands round resumes")
				_finish()
				return
		menu._career_cup.select(2)
		menu._refresh_career()
		_check(menu._career_button.disabled and menu._career_button.text == "Cup unavailable" and menu._career_status.text.contains("rival upgrades that are unavailable"),
			"Skyline unlocks but explains the pending Tires and Chassis preset")
	_check(menu._race_graybox_button.text == "Quick Race" and menu._join_button.text == "Practice" and menu._time_attack_button.disabled == false, "Quick Race, Practice and Time Attack entries are untouched")
	_finish()


func _tuning_values(tuning: ArcadeMotor.MotorTuning) -> Array:
	var curve: Array = []
	for point in tuning.acceleration_curve:
		curve.append([point.speed_m_s, point.acceleration_m_s2])
	return [curve, tuning.braking_acceleration_m_s2, tuning.drag_aerodynamic, tuning.drag_rolling,
		tuning.yaw_gain_grip, tuning.yaw_gain_drift, tuning.lateral_damping_grip_per_s, tuning.lateral_damping_drift_per_s,
		tuning.surge_delta_m_s, tuning.surge_duration_s, tuning.ordinary_speed_cap_m_s, tuning.surge_speed_cap_m_s]


func _drive_to_result(race: RaceWorld, drive: bool) -> Dictionary:
	if drive:
		race.set_lab_driver(true)
	for _frame in 40000:
		await process_frame
		if race.simulation.state.is_finished or not race.last_step_error.is_empty():
			break
	if not race.last_step_error.is_empty():
		_check(false, "race step error: " + race.last_step_error)
	return race.flow.accepted_result()


func _await_scene(path: String) -> Node:
	for _frame in 240:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("CAREER_RACE_FAIL ", message)


func _finish() -> void:
	print("CAREER_RACE_RESULT ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
