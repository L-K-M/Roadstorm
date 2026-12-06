extends SceneTree
## Storm Tour start probe from the M6.6 economy simulation. A fresh profile
## completes Coastal, Highlands and Skyline through the production CareerCup
## service (first place in every round), then reports the two separate gates a
## Storm Tour start passes through in the menu, in menu order:
##
## 1. `launch_guard`: CareerLaunch.preset_physics_status. Today Storm Tour's AI
##    upgrade preset is not representable in motor physics, so the menu stops
##    here with `preset-physics-pending`. This is a deliberate guard, not a
##    defect, and does not affect the exit code.
## 2. `start`: CareerCup.start with a CareerLaunch roster. Before the
##    schedule-revision fix this refused Storm Tour with `invalid_schema`
##    because its revision exceeded ProfileSchemaV2's 96-character bound, a
##    latent blocker hidden behind the guard above.
##
## Prints `STORM_TOUR_START_PROBE {json}`. Exit 0: CareerCup.start accepts
## Storm Tour. Exit 1: it refuses. Exit 2: the precondition was not reached.
## The regression test is tests/save/test_profile_schedule_revision.gd.

const Model := preload("res://tools/economy_pacing_lab/economy_model.gd")
const Cup := preload("res://src/progression/career_cup.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Launch := preload("res://src/progression/career_launch.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")


func _initialize() -> void:
	var loaded := Catalog.load_default()
	if not bool(loaded["ok"]):
		_report(2, {"error": "catalog: " + str(loaded["error"])})
		return
	var catalog: Dictionary = loaded["catalog"]
	var profile := Model.fresh_profile()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for cup_id: String in ["cup.coastal", "cup.highlands", "cup.skyline"]:
		var cup := Catalog.cup_by_id(catalog, cup_id)
		var roster := Launch.build_roster(cup, Model.HUMAN_ID, Model.REFERENCE_CAR_ID, 11)
		var started = Cup.start(profile, catalog, cup_id, Model.HUMAN_ID, roster["roster"], "rookie", 11)
		if not started.ok:
			_report(2, {"error": "%s start: %s" % [cup_id, started.code]})
			return
		profile = started.profile
		var ids: Array = []
		for participant: Dictionary in roster["roster"]:
			ids.append(participant["participant_id"])
		for round_index in (cup["course_ids"] as Array).size():
			var token: String = profile["cups"][cup_id]["pending_token"]
			var done = Cup.complete(profile, catalog, cup_id, token, cup["course_ids"][round_index],
				Model.classification(ids, 1, rng), Model.career_result(profile, Model.REFERENCE_CAR_ID, 1),
				3, Model.SYNTHETIC_BEST_LAP_US, 0.0)
			if not done.ok:
				_report(2, {"error": "%s round %d: %s" % [cup_id, round_index + 1, done.code]})
				return
			profile = done.profile
	var storm := Catalog.cup_by_id(catalog, "cup.storm_tour")
	var available := Catalog.career_available_cup_ids(catalog, Cup._completed_cups(profile))
	var roster := Launch.build_roster(storm, Model.HUMAN_ID, Model.REFERENCE_CAR_ID, 11)
	var started = Cup.start(profile, catalog, "cup.storm_tour", Model.HUMAN_ID, roster["roster"], "rookie", 11)
	var revision: String = Cup._schedule_revision(storm, catalog)
	var revisions := {}
	for cup_id in Catalog.cup_ids(catalog):
		revisions[cup_id] = Cup._schedule_revision(Catalog.cup_by_id(catalog, cup_id), catalog).length()
	var guard := Launch.preset_physics_status(storm)
	_report(0 if started.ok else 1, {
		"storm_tour_available": available.has("cup.storm_tour"),
		"unlocked_cars": (profile["unlocked_car_ids"] as Array).size(),
		"launch_guard": {"ok": guard["ok"], "code": guard["code"], "message": guard["message"]},
		"start_ok": started.ok, "start_code": started.code, "start_message": started.message,
		"schedule_revision": revision, "schedule_revision_length": revision.length(),
		"schedule_revision_lengths": revisions,
		"schema_schedule_revision_bound": Schema.MAX_SCHEDULE_REVISION_LENGTH,
	})


func _report(code: int, body: Dictionary) -> void:
	body["exit"] = code
	print("STORM_TOUR_START_PROBE ", JSON.stringify(body))
	quit(code)
