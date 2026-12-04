extends SceneTree
## Real filesystem roundtrip. No mocked ProfileSession or reward logic.
## Sections fail independently: a script abort in one section is reported as a
## missing section marker instead of hiding the remaining regressions.

const Catalog := preload("res://src/progression/cup_catalog.gd")
const Store := preload("res://src/save/profile_store.gd")
const Session := preload("res://src/save/profile_session.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
const RaceProgress := preload("res://src/progression/race_progress.gd")
const COASTAL := "cup.coastal"
const IDS := ["human", "ai_1", "ai_2", "ai_3", "ai_4", "ai_5", "ai_6", "ai_7"]
var failures: Array[String] = []
var checks := 0
var sections: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		print("FAIL: ", message)

func _session(path: String) -> Session:
	return Session.new(path, path + ".bak", "player_one", "career-cup-lab")

func _profile() -> Dictionary:
	return Store.serialize_profile(Schema.default_profile()).profile

func _roster(upgrades := {"engine": 0, "tires": 0, "chassis": 0}) -> Array:
	var roster := []
	for index in range(8):
		var pid := "human" if index == 0 else "ai_%d" % index
		roster.append({"participant_id": pid, "car_id": Schema.STARTER_CAR_IDS[index % 3], "points": 0,
			"ai_recipe": "stock", "personality": "classic_%d" % index, "family": "classic", "ai_upgrades": upgrades.duplicate(true)})
	return roster

## Human at `human_place` unless `human_dnf`; every ID in `ai_dnf` is a
## classified AI DNF and earns zero points.
func _classification(ids: Array, human_place := 1, human_dnf := false, ai_dnf: Array = []) -> Dictionary:
	var finish: Array = []
	var dnf: Array = []
	dnf.append_array(ai_dnf)
	for index in range(1, ids.size()):
		if not ai_dnf.has(ids[index]):
			finish.append(ids[index])
	if human_dnf:
		dnf.append(ids[0])
	else:
		finish.insert(human_place - 1, ids[0])
	return {"finish_order": finish, "dnf": dnf}

func _race_result(profile: Dictionary, place := 1) -> Dictionary:
	return {"mode": Flow.Mode.CAREER, "outcome": Flow.Outcome.COMPLETED, "reward_eligible": true,
		"profile_id": profile["profile_id"], "car_id": Schema.STARTER_CAR_IDS[0], "finish_position": place}

func _active_profile(Cup: Variant, catalog: Dictionary) -> Dictionary:
	var started = Cup.start(_profile(), catalog, COASTAL, "human", _roster(), "rookie", 7)
	return started.profile if started.ok else {}

## Start `cup_id` and finish every scheduled round with the human at
## `places[round]`. Returns the last service Result.
func _run_cup(Cup: Variant, catalog: Dictionary, profile: Dictionary, cup_id: String, places: Array) -> Variant:
	var started = Cup.start(profile, catalog, cup_id, "human", _roster(Catalog.career_ai_upgrades(catalog, cup_id)), "rookie", 11)
	if not started.ok:
		return started
	var cup: Dictionary = Catalog.cup_by_id(catalog, cup_id)
	var current: Dictionary = started.profile
	var last: Variant = null
	for round_index in places.size():
		var token: String = current["cups"][cup_id]["pending_token"]
		var place: int = places[round_index]
		last = Cup.complete(current, catalog, cup_id, token, cup["course_ids"][round_index], _classification(IDS, place), _race_result(current, place), int(cup["laps"]), 90000000, 0.0)
		if not last.ok:
			return last
		current = last.profile
	return last

func _run() -> void:
	var Cup = load("res://src/progression/career_cup.gd")
	var scratch := ProjectSettings.globalize_path("res://../career-data")
	_remove(scratch)
	DirAccess.make_dir_recursive_absolute(scratch)
	var loaded := Catalog.load_default()
	_check(loaded["ok"], "real CupCatalog loads")
	var catalog: Dictionary = loaded["catalog"]
	var plan := [
		["e2e", _section_e2e], ["defect-1", _defect_1], ["defect-2", _defect_2], ["defect-3", _defect_3],
		["defect-4", _defect_4], ["defect-5", _defect_5], ["defect-6", _defect_6],
		["career-replay", _career_replay],
	]
	for entry: Array in plan:
		var started := Time.get_ticks_msec()
		(entry[1] as Callable).call(Cup, catalog)
		_check(sections.has(entry[0]), "section %s completed without script abort (%d ms)" % [entry[0], Time.get_ticks_msec() - started])
	_remove(scratch)
	var passed := failures.is_empty()
	print("CAREER_CUP_SUMMARY ", JSON.stringify({"pass": passed, "checks": checks, "sections": sections, "failures": failures}))
	quit(0 if passed else 1)

func _section_e2e(Cup: Variant, catalog: Dictionary) -> void:
	var scratch := ProjectSettings.globalize_path("res://../career-data")
	var path := scratch.path_join("profile.json")
	var service := _session(path)
	var started := service.save(_profile())
	_check(started.ok, "initial real filesystem save")
	var roster := _roster()
	var start = Cup.start(started.profile, catalog, COASTAL, "human", roster, "rookie", 49)
	_check(start.ok and start.profile["cups"][COASTAL]["roster"].size() == 8, "new active eight-participant cup")
	_check(start.ok and start.changed and start.profile["unlocked_car_ids"].size() == Schema.STARTER_CAR_IDS.size(), "partial cup changes no unlocks")
	var published := service.save(start.profile)
	_check(published.ok, "start published through ProfileSession")
	var reopened := _session(path).load()
	_check(reopened.ok and reopened.profile["cups"][COASTAL]["status"] == "active", "save/load/reopen active cup")
	var active = Cup.resume(reopened.profile, catalog, COASTAL)
	_check(active.ok and active.code == "cup-active", "resume returns active pending token")
	var token: String = active.profile["cups"][COASTAL]["pending_token"]
	var first_course := "course.riviera_run"
	var first_class := _classification(IDS, 1, false, ["ai_7"])
	var dnf = Cup.complete(active.profile, catalog, COASTAL, token, first_course, _classification(IDS, 1, true), _race_result(active.profile, 1), 3, 90000000, 1000.0)
	_check(not dnf.ok and dnf.code == "human-dnf-event-pending", "human DNF leaves event pending")
	var forged = Cup.complete(active.profile, catalog, COASTAL, token, first_course, {"finish_order": ["human", "human"], "dnf": []}, _race_result(active.profile, 1), 3, 90000000, 1000.0)
	_check(not forged.ok, "forged duplicate participant classification refused")
	var mismatch = Cup.complete(active.profile, catalog, COASTAL, token, first_course, first_class, _race_result(active.profile, 2), 3, 90000000, 1000.0)
	_check(not mismatch.ok and mismatch.code == "result-classification-mismatch", "forged human finish position refused")
	var wrong = Cup.complete(active.profile, catalog, COASTAL, "cup.coastal:event-000000000002:0", first_course, first_class, _race_result(active.profile, 1), 3, 90000000, 1000.0)
	_check(not wrong.ok and wrong.code == "stale-event-token", "stale event/token refused")
	var first = Cup.complete(active.profile, catalog, COASTAL, token, first_course, first_class, _race_result(active.profile, 1), 3, 90000000, 1000.0)
	_check(first.ok and first.changed and first.credits == 1300, "first finish with an AI DNF awards RaceProgress 800+400+100 credits atomically")
	_check(first.ok and first.profile["next_event_sequence"] == 2 and first.awarded_cars.is_empty(), "partial cup advances sequence but grants no car awards")
	_check(first.ok and first.profile["cups"][COASTAL]["points"] == 10 and first.standings.size() == 8, "AI DNF earns zero; human stores 10 points and eight standings rows")
	var duplicate = Cup.complete(first.profile, catalog, COASTAL, token, first_course, first_class, _race_result(first.profile, 1), 3, 90000000, 1000.0)
	_check(duplicate.ok and duplicate.already_applied and duplicate.credits == 0 and duplicate.profile["credits"] == first.profile["credits"], "duplicate event is idempotent without credits")
	var conflict = Cup.complete(first.profile, catalog, COASTAL, token, first_course, _classification(IDS, 2), _race_result(first.profile, 2), 3, 90000000, 1000.0)
	_check(not conflict.ok and conflict.code == "conflicting-result-id", "conflicting duplicate result refused")
	service.save(first.profile)
	reopened = _session(path).load()
	var second_token: String = reopened.profile["cups"][COASTAL]["pending_token"]
	var second = Cup.complete(reopened.profile, catalog, COASTAL, second_token, "course.emerald_rally", _classification(IDS), _race_result(reopened.profile, 1), 3, 88000000, 800.0)
	_check(second.ok and second.code == "cup-completed" and second.cup_place == 1, "second ordered result truly completes cup through CupStandings")
	_check(second.ok and second.awarded_cars == ["car.trailbox", "car.longshot"], "Coastal podium grants exactly two car awards")
	_check(second.ok and second.credits == 1280 and second.profile["credits"] == 2580, "final race credits included in same candidate")
	_check(second.ok and second.profile["cups"][COASTAL]["status"] == "completed" and second.profile["cups"][COASTAL]["points"] == 20, "completed track and derived points stored")
	var final_save := service.save(second.profile)
	_check(final_save.ok, "atomic completed candidate published")
	var final_load := _session(path).load()
	_check(final_load.ok and final_load.profile["unlocked_car_ids"].has("car.longshot"), "completed awards survive reopen")
	var blocked = Cup.start(final_load.profile, catalog, "cup.skyline", "human", roster, "rookie", 50)
	_check(not blocked.ok and blocked.code == "blocked-prerequisite", "negative control: Skyline prerequisites remain blocked")
	var legacy := _profile()
	legacy["cups"][COASTAL] = {"completed_event_ids": ["event-000000000001", "event-000000000002"], "points": 3, "roster": []}
	legacy = Store.serialize_profile(legacy).profile
	var legacy_valid := Schema.validate(legacy)
	_check(legacy_valid.ok and Store.serialize_profile(legacy_valid.profile).message == Store.serialize_profile(legacy).message, "existing v2 legacy cup entry and seal preserved")
	var legacy_result = Cup.resume(legacy, catalog, COASTAL)
	_check(legacy_result.ok and legacy_result.code == "legacy-completed" and legacy_result.standings.is_empty(), "legacy completion accepted without inventing placements")
	legacy["cups"][COASTAL]["roster"] = [{"participant_id": "legacy-human", "car_id": "car.sparrow", "points": 3}]
	legacy["checksum"] = ""
	legacy = Store.serialize_profile(legacy).profile
	var migrated_legacy = Cup.accept_legacy_completion(legacy, catalog, COASTAL)
	_check(migrated_legacy.ok and migrated_legacy.awarded_cars == ["car.trailbox"] and migrated_legacy.profile["credits"] == 0, "explicit legacy migration grants completion only and no invented credits")
	var legacy_path := scratch.path_join("legacy.json")
	var legacy_saved := _session(legacy_path).save(migrated_legacy.profile)
	var legacy_reopened := _session(legacy_path).load()
	_check(legacy_saved.ok and legacy_reopened.ok and legacy_reopened.profile["cups"][COASTAL]["status"] == "legacy_completed" and Schema.validate(legacy_reopened.profile).ok, "legacy completion roundtrips through the real ProfileSession")
	var v1 := {"schema_version": 1, "profile_id": "player_one", "display_name": "Legacy", "generation": 1, "settings": {"music_volume": 0.5, "effects_volume": 0.5, "units": "metric"}, "progress": {"races_completed": 0, "wins": 0, "best_lap_ms": 0}}
	var v1_result := Schema.migrate_v1(v1)
	_check(v1_result.ok and v1_result.migrated and v1_result.profile["cups"].is_empty(), "existing v1 migration preserved")
	sections.append("e2e")

## 1. Schema must accept a classified AI DNF; the size check ran before DNF
## entries were added.
func _defect_1(Cup: Variant, catalog: Dictionary) -> void:
	var base := _active_profile(Cup, catalog)
	_check(not base.is_empty(), "defect 1: active fixture starts")
	var token: String = base["cups"][COASTAL]["pending_token"]
	var with_dnf = Cup.complete(base, catalog, COASTAL, token, "course.riviera_run", _classification(IDS, 3, false, ["ai_2", "ai_5"]), _race_result(base, 3), 3, 95000000, 0.0)
	_check(with_dnf.ok and with_dnf.code == "event-completed", "defect 1: a valid AI DNF result is accepted (%s)" % str(with_dnf.code))
	_check(with_dnf.ok and Schema.validate(with_dnf.profile).ok and Store.serialize_profile(with_dnf.profile).ok, "defect 1: profile with AI DNFs validates, seals and serializes")
	_check(with_dnf.ok and with_dnf.profile["cups"][COASTAL]["points"] == 6, "defect 1: human third with two AI DNFs stores 6 points")
	var manual := base.duplicate(true)
	var track: Dictionary = manual["cups"][COASTAL]
	track["event_results"].append({"event_id": "event-000000000001", "classification": _classification(IDS, 1, false, ["ai_7"])})
	track["completed_event_ids"].append("event-000000000001")
	track["points"] = 10
	track["pending_token"] = "cup.coastal:event-000000000002:1"
	manual["applied_transaction_ids"].append("event-000000000001")
	manual["next_event_sequence"] = 2
	manual["checksum"] = ""
	var sealed := Schema.seal(manual)
	_check(sealed.ok, "defect 1: schema accepts one classified AI DNF beside seven finishes")
	sections.append("defect-1")

## 2. Metadata must refuse malformed containers and elements before any
## typed dereference; a script abort is not a refusal.
func _defect_2(Cup: Variant, catalog: Dictionary) -> void:
	var base := _active_profile(Cup, catalog)
	_check(Schema.validate(base).ok, "defect 2: baseline active track is valid")
	var one_event := {"event_id": "event-000000000001", "classification": _classification(IDS, 1, false, ["ai_7"])}
	var mutations := [
		["roster", "human"], ["roster", 5], ["roster", {"a": 1}],
		["completed_event_ids", "event-000000000001"], ["completed_event_ids", 5],
		["event_results", {}], ["event_results", "x"], ["event_results", [5]],
		["pending_token", 7], ["human_id", []], ["schedule_revision", 1], ["seed", "1"], ["award_place", "8"], ["status", 4],
	]
	var index := 0
	for mutation: Array in mutations:
		index += 1
		var mutated := base.duplicate(true)
		mutated["cups"][COASTAL][mutation[0]] = mutation[1]
		mutated["checksum"] = ""
		_check(not Schema.seal(mutated).ok, "defect 2: malformed %s refused cleanly (case %d)" % [mutation[0], index])
	var mutated := base.duplicate(true)
	var track: Dictionary = mutated["cups"][COASTAL]
	track["event_results"] = [one_event]
	track["completed_event_ids"] = "event-000000000001"
	track["points"] = 10
	mutated["checksum"] = ""
	_check(not Schema.seal(mutated).ok, "defect 2: non-array completed_event_ids beside a result refused")
	mutated = base.duplicate(true)
	mutated["cups"][COASTAL]["roster"] = ["human", 5, {}, [], null, 1.5, true, {"participant_id": "x"}]
	mutated["checksum"] = ""
	_check(not Schema.seal(mutated).ok, "defect 2: non-dictionary roster elements refused")
	mutated = base.duplicate(true)
	track = mutated["cups"][COASTAL]
	track["roster"] = []
	track["event_results"] = [one_event]
	track["completed_event_ids"] = ["event-000000000001"]
	track["points"] = 10
	mutated["checksum"] = ""
	_check(not Schema.seal(mutated).ok, "defect 2: empty roster with a classified result refused")
	mutated = base.duplicate(true)
	track = mutated["cups"][COASTAL]
	track["event_results"] = [{"event_id": "event-000000000001", "classification": {"finish_order": "human", "dnf": []}}]
	track["completed_event_ids"] = ["event-000000000001"]
	track["points"] = 10
	mutated["checksum"] = ""
	_check(not Schema.seal(mutated).ok, "defect 2: string finish_order refused")
	mutated["cups"][COASTAL]["difficulty"] = "rookie"
	mutated["checksum"] = ""
	_check(not Schema.seal(mutated).ok, "defect 2: malformed neighbours do not mask each other")
	var valid := base.duplicate(true)
	valid["cups"][COASTAL]["difficulty"] = "rookie"
	valid["checksum"] = ""
	_check(Schema.seal(valid).ok, "defect 2: well-formed track still validates")
	sections.append("defect-2")

## 3. A partial active track is neither a completion nor an award; proper
## completions need every scheduled round, a derived place and threshold-bounded
## unlocks; legacy three-field rows keep their closure.
func _defect_3(Cup: Variant, catalog: Dictionary) -> void:
	var schema = load("res://src/save/profile_schema_v2.gd")
	var consistent := true
	for cup: Dictionary in catalog["cups"]:
		var cup_id: String = cup["cup_id"]
		var tiers: Dictionary = schema.CUP_AWARD_TIERS[cup_id]
		consistent = consistent and int(schema.CUP_SCHEDULED_EVENTS[cup_id]) == cup["course_ids"].size()
		consistent = consistent and tiers.size() == (cup["awards"] as Dictionary).size()
		for tier: String in cup["awards"]:
			consistent = consistent and str(tiers.get(tier, "")) == str(cup["awards"][tier])
		consistent = consistent and (schema.CUP_AWARD_CARS[cup_id] as Array).size() == tiers.size()
	consistent = consistent and int(schema.AWARD_MAX_PLACE["podium"]) == Catalog.PODIUM_MAX_PLACE
	consistent = consistent and int(schema.AWARD_MAX_PLACE["victory"]) == Catalog.VICTORY_PLACE
	_check(consistent, "defect 3: schema schedule and award thresholds mirror CupCatalog content")
	var partial := _active_profile(Cup, catalog)
	var first = Cup.complete(partial, catalog, COASTAL, partial["cups"][COASTAL]["pending_token"], "course.riviera_run", _classification(IDS), _race_result(partial, 1), 3, 90000000, 0.0)
	_check(first.ok, "defect 3: first Coastal event completes")
	var forged: Dictionary = first.profile.duplicate(true)
	var highlands: Dictionary = forged["cups"][COASTAL].duplicate(true)
	highlands["pending_token"] = "cup.highlands:event-000000000003:0"
	forged["cups"]["cup.highlands"] = highlands
	forged["checksum"] = ""
	_check(not Schema.seal(forged).ok, "defect 3: an active partial cup satisfies no prerequisite")
	var via_service = Cup.start(first.profile, catalog, "cup.highlands", "human", _roster(), "rookie", 3)
	_check(not via_service.ok and via_service.code == "blocked-prerequisite", "defect 3: service refuses Highlands while Coastal is partial")
	var forged_car: Dictionary = first.profile.duplicate(true)
	forged_car["unlocked_car_ids"].append("car.trailbox")
	forged_car["upgrades"]["car.trailbox"] = forged_car["upgrades"]["car.sparrow"].duplicate(true)
	forged_car["checksum"] = ""
	_check(not Schema.seal(forged_car).ok, "defect 3: a partial active track unlocks no award car")
	var eighth = _run_cup(Cup, catalog, _profile(), COASTAL, [8, 8])
	_check(eighth.ok and eighth.cup_place == 8 and eighth.awarded_cars == ["car.trailbox"], "defect 3: eighth place earns the completion car only")
	_check(eighth.ok and Schema.validate(eighth.profile).ok, "defect 3: completed place-8 profile validates")
	var podium_car: Dictionary = eighth.profile.duplicate(true) if eighth.ok else {}
	podium_car["unlocked_car_ids"].append("car.longshot")
	podium_car["upgrades"]["car.longshot"] = podium_car["upgrades"]["car.sparrow"].duplicate(true)
	podium_car["checksum"] = ""
	_check(eighth.ok and not Schema.seal(podium_car).ok, "defect 3: podium car refused for a place-8 completion")
	var fourth = _run_cup(Cup, catalog, _profile(), COASTAL, [4, 4])
	_check(fourth.ok and fourth.cup_place == 4 and fourth.awarded_cars == ["car.trailbox"], "defect 3: fourth place earns the completion car only")
	var third = _run_cup(Cup, catalog, _profile(), COASTAL, [3, 3])
	_check(third.ok and third.cup_place == 3 and third.awarded_cars == ["car.trailbox", "car.longshot"], "defect 3: third place earns both cars")
	_check(third.ok and Schema.validate(third.profile).ok, "defect 3: completed podium profile validates")
	var tampered: Dictionary = third.profile.duplicate(true) if third.ok else {}
	tampered["cups"][COASTAL]["award_place"] = 5
	tampered["checksum"] = ""
	_check(third.ok and not Schema.seal(tampered).ok, "defect 3: award place inconsistent with classified results refused")
	tampered = third.profile.duplicate(true) if third.ok else {}
	tampered["cups"][COASTAL]["award_place"] = 1
	tampered["checksum"] = ""
	_check(third.ok and not Schema.seal(tampered).ok, "defect 3: award place cannot claim victory without the results")
	var short: Dictionary = first.profile.duplicate(true) if first.ok else {}
	short["cups"][COASTAL]["status"] = "completed"
	short["cups"][COASTAL]["pending_token"] = "complete"
	short["cups"][COASTAL]["award_place"] = 1
	short["checksum"] = ""
	_check(first.ok and not Schema.seal(short).ok, "defect 3: completed track with fewer rounds than scheduled refused")
	var over: Dictionary = third.profile.duplicate(true) if third.ok else {}
	over["cups"][COASTAL]["status"] = "active"
	over["cups"][COASTAL]["pending_token"] = "cup.coastal:event-000000000003:2"
	over["cups"][COASTAL]["award_place"] = 8
	over["checksum"] = ""
	_check(third.ok and not Schema.seal(over).ok, "defect 3: active track holding every scheduled round refused")
	var legacy := _profile()
	legacy["cups"][COASTAL] = {"completed_event_ids": ["cadence-fixture-riviera"], "points": 10, "roster": []}
	legacy["unlocked_car_ids"].append("car.longshot")
	legacy["upgrades"]["car.longshot"] = legacy["upgrades"]["car.sparrow"].duplicate(true)
	legacy["checksum"] = ""
	_check(Schema.seal(legacy).ok, "defect 3: legacy three-field completion keeps its award closure")
	var legacy_partial := _profile()
	legacy_partial["cups"][COASTAL] = {"completed_event_ids": [], "points": 0, "roster": []}
	legacy_partial["unlocked_car_ids"].append("car.longshot")
	legacy_partial["upgrades"]["car.longshot"] = legacy_partial["upgrades"]["car.sparrow"].duplicate(true)
	legacy_partial["checksum"] = ""
	_check(not Schema.seal(legacy_partial).ok, "defect 3: legacy partial row unlocks nothing")
	sections.append("defect-3")

## 4. Another consumer may advance the global event sequence while a cup is
## saved; a rebind must refresh only the stale pending token and publish a new
## sealed candidate before the next race.
func _defect_4(Cup: Variant, catalog: Dictionary) -> void:
	var base := _active_profile(Cup, catalog)
	var old_token: String = base["cups"][COASTAL]["pending_token"]
	var quick := {"mode": Flow.Mode.QUICK_RACE, "outcome": Flow.Outcome.COMPLETED, "reward_eligible": true, "profile_id": "player_one", "car_id": Schema.STARTER_CAR_IDS[0], "finish_position": 1}
	var raced = RaceProgress.complete(base, quick, "event-000000000001", 1, 60000000, 0.0)
	_check(raced.ok and raced.profile["next_event_sequence"] == 2, "defect 4: a one-lap Quick Race consumes the sequence the cup token names")
	var moved: Dictionary = raced.profile if raced.ok else base
	var stale_resume = Cup.resume(moved, catalog, COASTAL)
	_check(not stale_resume.ok and stale_resume.code == "stale-pending-token", "defect 4: resume reports the stale pending token")
	var new_token := "cup.coastal:event-000000000002:0"
	var refused = Cup.complete(moved, catalog, COASTAL, new_token, "course.riviera_run", _classification(IDS), _race_result(moved, 1), 3, 90000000, 0.0)
	_check(not refused.ok and refused.code == "stale-event-token", "defect 4: the moved token is refused before any rebind")
	refused = Cup.complete(moved, catalog, COASTAL, old_token, "course.riviera_run", _classification(IDS), _race_result(moved, 1), 3, 90000000, 0.0)
	_check(not refused.ok and refused.code == "stale-event-id", "defect 4: the consumed event ID stays refused")
	var rebound = Cup.rebind_pending(moved, catalog, COASTAL)
	_check(rebound.ok and rebound.changed and rebound.code == "pending-token-rebound", "defect 4: rebind publishes a fresh candidate (%s)" % str(rebound.code))
	_check(rebound.ok and rebound.profile["cups"][COASTAL]["pending_token"] == new_token and rebound.profile["generation"] == int(moved["generation"]) + 1, "defect 4: rebound refreshes the pending token and generation")
	_check(rebound.ok and rebound.profile["credits"] == moved["credits"] and rebound.profile["next_event_sequence"] == 2 and rebound.profile["cups"][COASTAL]["points"] == moved["cups"][COASTAL]["points"] and rebound.profile["cups"][COASTAL]["event_results"] == moved["cups"][COASTAL]["event_results"], "defect 4: rebound preserves credits, sequence, points and results")
	_check(rebound.ok and Schema.validate(rebound.profile).ok, "defect 4: rebound candidate is sealed and valid")
	var current = Cup.rebind_pending(rebound.profile, catalog, COASTAL)
	_check(current.ok and not current.changed and current.code == "pending-token-current", "defect 4: rebind is idempotent while the token is current")
	var scratch := ProjectSettings.globalize_path("res://../career-data")
	var path := scratch.path_join("rebind.json")
	var saved := _session(path).save(rebound.profile)
	var reopened := _session(path).load()
	_check(saved.ok and reopened.ok and reopened.profile["cups"][COASTAL]["pending_token"] == new_token, "defect 4: rebound candidate survives real save and reopen")
	var resumed = Cup.resume(reopened.profile, catalog, COASTAL)
	_check(resumed.ok and resumed.code == "cup-active", "defect 4: resume accepts the rebound token")
	var first_class := _classification(IDS, 1, false, ["ai_4"])
	var first = Cup.complete(reopened.profile, catalog, COASTAL, new_token, "course.riviera_run", first_class, _race_result(reopened.profile, 1), 3, 90000000, 500.0)
	_check(first.ok and first.code == "event-completed" and first.profile["cups"][COASTAL]["completed_event_ids"] == ["event-000000000002"], "defect 4: the rebound event completes under the new ID")
	var next_token: String = first.profile["cups"][COASTAL]["pending_token"] if first.ok else ""
	var dup = Cup.complete(first.profile, catalog, COASTAL, new_token, "course.riviera_run", first_class, _race_result(first.profile, 1), 3, 90000000, 500.0)
	_check(dup.ok and dup.already_applied and dup.credits == 0 and not dup.changed, "defect 4: duplicate prior completion is idempotent")
	var conflict = Cup.complete(first.profile, catalog, COASTAL, new_token, "course.riviera_run", _classification(IDS, 2, false, ["ai_4"]), _race_result(first.profile, 2), 3, 90000000, 500.0)
	_check(not conflict.ok and conflict.code == "conflicting-result-id", "defect 4: conflicting prior completion refused")
	var old_round = Cup.complete(first.profile, catalog, COASTAL, old_token, "course.emerald_rally", _classification(IDS), _race_result(first.profile, 1), 3, 90000000, 500.0)
	_check(not old_round.ok and old_round.code == "stale-event-id", "defect 4: the pre-rebind token is refused for the next round")
	_check(first.ok and first.profile["next_event_sequence"] == 3 and next_token == "cup.coastal:event-000000000003:1", "defect 4: next round token follows the sequence")
	var rebind_second = Cup.rebind_pending(first.profile, catalog, COASTAL)
	_check(first.ok and rebind_second.ok and not rebind_second.changed, "defect 4: rebind leaves a current second-round token alone")
	var moved_twice: Dictionary = first.profile.duplicate(true) if first.ok else {}
	moved_twice["next_event_sequence"] = 4
	moved_twice["applied_transaction_ids"].append("event-000000000003")
	moved_twice["checksum"] = ""
	var sealed_twice := Schema.seal(moved_twice)
	var rebound_twice = Cup.rebind_pending(sealed_twice.profile, catalog, COASTAL)
	_check(sealed_twice.ok and rebound_twice.ok and rebound_twice.profile["cups"][COASTAL]["pending_token"] == "cup.coastal:event-000000000004:1" and rebound_twice.profile["cups"][COASTAL]["points"] == first.profile["cups"][COASTAL]["points"], "defect 4: a second stale sequence on round two rebinds with points preserved")
	var cases := ["complete", "cup.coastal:event-000000000009:0", "cup.coastal:event-000000000001:1", "cup.highlands:event-000000000001:0", "cup.coastal:event-000000000001:0:x"]
	for token: String in cases:
		var broken := base.duplicate(true)
		broken["cups"][COASTAL]["pending_token"] = token
		broken["checksum"] = ""
		var sealed := Schema.seal(broken)
		var result = Cup.rebind_pending(sealed.profile if sealed.ok else broken, catalog, COASTAL)
		_check(not result.ok, "defect 4: malformed stored token '%s' never rebinds" % token)
	sections.append("defect-4")

## 5. A completed cup's earned cars must never be invalidated by a restart.
func _defect_5(Cup: Variant, catalog: Dictionary) -> void:
	var completed = _run_cup(Cup, catalog, _profile(), COASTAL, [1, 1])
	_check(completed.ok and completed.profile["unlocked_car_ids"].has("car.longshot"), "defect 5: earned Coastal completion unlocks its cars")
	var restart = Cup.start(completed.profile, catalog, COASTAL, "human", _roster(), "rookie", 51)
	_check(restart.ok and restart.profile["cups"][COASTAL]["status"] == "active" and Schema.validate(restart.profile).ok, "defect 5: completed cup can start a replay without losing its completion evidence")
	_check(restart.ok and restart.profile["cups"][COASTAL]["best_completed"]["status"] == "completed", "defect 5: prior completed result is archived before replacement")
	var eighth = _run_cup(Cup, catalog, _profile(), COASTAL, [8, 8])
	var restart_eighth = Cup.start(eighth.profile, catalog, COASTAL, "human", _roster(), "rookie", 52)
	_check(eighth.ok and restart_eighth.ok and Schema.validate(restart_eighth.profile).ok, "defect 5: completion-only cup is repeatable")
	var legacy := _profile()
	legacy["cups"][COASTAL] = {"completed_event_ids": ["cadence-fixture-riviera"], "points": 10, "roster": []}
	legacy["checksum"] = ""
	legacy = Schema.seal(legacy).profile
	var restart_legacy = Cup.start(legacy, catalog, COASTAL, "human", _roster(), "rookie", 53)
	_check(restart_legacy.ok and restart_legacy.profile["cups"][COASTAL]["best_completed"]["completed_event_ids"] == legacy["cups"][COASTAL]["completed_event_ids"], "defect 5: legacy completion is retained when replay starts")
	var legacy_partial := _profile()
	legacy_partial["cups"][COASTAL] = {"completed_event_ids": [], "points": 0, "roster": []}
	legacy_partial["checksum"] = ""
	legacy_partial = Schema.seal(legacy_partial).profile
	var replace_partial = Cup.start(legacy_partial, catalog, COASTAL, "human", _roster(), "rookie", 54)
	_check(replace_partial.ok and replace_partial.profile["cups"][COASTAL]["status"] == "active", "defect 5: legacy partial row is still replaced by a new cup")
	var active := _active_profile(Cup, catalog)
	var restart_active = Cup.start(active, catalog, COASTAL, "human", _roster(), "rookie", 55)
	_check(not restart_active.ok and restart_active.code == "cup-already-active", "defect 5: active cup still refuses roster replacement")
	var next = Cup.start(completed.profile, catalog, "cup.highlands", "human", _roster(Catalog.career_ai_upgrades(catalog, "cup.highlands")), "rookie", 56)
	_check(completed.ok and next.ok and next.profile["cups"].has("cup.highlands") and Schema.validate(next.profile).ok, "defect 5: completed Coastal still opens Highlands")
	var launch_script = load("res://src/progression/career_launch.gd")
	var highlands: Dictionary = Catalog.cup_by_id(catalog, "cup.highlands")
	_check(launch_script.preset_physics_status(highlands)["ok"], "Highlands 1/0/0 preset is represented")
	_check(not launch_script.preset_physics_status(Catalog.cup_by_id(catalog, "cup.skyline"))["ok"], "Skyline unavailable preset stays guarded")
	var bound = launch_script.bind(next.profile, catalog, "cup.highlands", "car.sparrow")
	_check(bound.ok and launch_script.validate_context(bound.context)["ok"], "Highlands launch context accepts real 1/0/0 AI tuning")
	_check(bound.ok and bound.context["ai_upgrades"] == {"engine": 1, "tires": 0, "chassis": 0}, "Highlands launch carries the actual fixed Engine preset")
	var stale: Dictionary = next.profile.duplicate(true)
	for participant: Dictionary in stale["cups"]["cup.highlands"]["roster"]:
		participant["ai_upgrades"] = {"engine": 0, "tires": 0, "chassis": 0}
	stale["checksum"] = ""
	var stale_sealed := Schema.seal(stale)
	_check(stale_sealed.ok, "older stock AI roster remains schema-valid")
	var stale_bound = launch_script.bind(stale_sealed.profile, catalog, "cup.highlands", "car.sparrow")
	_check(stale_bound.ok and launch_script.validate_context(stale_bound.context)["ok"], "a valid older stock AI roster remains usable")
	var invalid_context: Dictionary = bound.context.duplicate(true)
	invalid_context["ai_upgrades"] = {"engine": 1, "tires": 1, "chassis": 1}
	_check(not launch_script.validate_context(invalid_context)["ok"], "launch validation rejects unavailable Chassis preset")
	sections.append("defect-5")

## 6. Accepted results are bound to the scheduled course, lap count and the
## exact pending token of the matching profile.
func _defect_6(Cup: Variant, catalog: Dictionary) -> void:
	var base := _active_profile(Cup, catalog)
	var token: String = base["cups"][COASTAL]["pending_token"]
	var cls := _classification(IDS)
	var result := _race_result(base, 1)
	var wrong_course = Cup.complete(base, catalog, COASTAL, token, "course.emerald_rally", cls, result, 3, 90000000, 0.0)
	_check(not wrong_course.ok and wrong_course.code == "course-mismatch", "defect 6: round one refuses the round two course")
	wrong_course = Cup.complete(base, catalog, COASTAL, token, "course.stormpeak_finale", cls, result, 3, 90000000, 0.0)
	_check(not wrong_course.ok and wrong_course.code == "course-mismatch", "defect 6: round one refuses an unscheduled course")
	var wrong_laps = Cup.complete(base, catalog, COASTAL, token, "course.riviera_run", cls, result, 5, 90000000, 0.0)
	_check(not wrong_laps.ok and wrong_laps.code == "lap-count-mismatch", "defect 6: five-lap result refused for a three-lap event")
	wrong_laps = Cup.complete(base, catalog, COASTAL, token, "course.riviera_run", cls, result, 1, 90000000, 0.0)
	_check(not wrong_laps.ok and wrong_laps.code == "lap-count-mismatch", "defect 6: one-lap result refused for a three-lap event")
	var bad_tokens := ["", "abc", "cup.coastal:event-000000000001", "cup.coastal:event-000000000001:1", "cup.highlands:event-000000000001:0", "cup.coastal:event-000000000002:0", "cup.coastal:event-000000000001:0 ", " complete"]
	for bad: String in bad_tokens:
		var refused = Cup.complete(base, catalog, COASTAL, bad, "course.riviera_run", cls, result, 3, 90000000, 0.0)
		_check(not refused.ok and not refused.changed and refused.profile.is_empty(), "defect 6: token '%s' is not recognized" % bad)
	var other_profile := _race_result(base, 1)
	other_profile["profile_id"] = "player_two"
	var foreign = Cup.complete(base, catalog, COASTAL, token, "course.riviera_run", cls, other_profile, 3, 90000000, 0.0)
	_check(not foreign.ok and foreign.code == "result-profile-mismatch", "defect 6: a token is recognized only with its matching profile identity")
	var right = Cup.complete(base, catalog, COASTAL, token, "course.riviera_run", cls, result, 3, 90000000, 0.0)
	_check(right.ok and right.code == "event-completed", "defect 6: the exact token, scheduled course and lap count complete")
	var second: String = right.profile["cups"][COASTAL]["pending_token"] if right.ok else ""
	var wrong_second = Cup.complete(right.profile, catalog, COASTAL, second, "course.riviera_run", cls, _race_result(right.profile, 1), 3, 90000000, 0.0)
	_check(right.ok and not wrong_second.ok and wrong_second.code == "course-mismatch", "defect 6: round two refuses the round one course")
	var right_second = Cup.complete(right.profile, catalog, COASTAL, second, "course.emerald_rally", cls, _race_result(right.profile, 1), 3, 90000000, 0.0)
	_check(right_second.ok and right_second.code == "cup-completed", "defect 6: round two accepts its scheduled course")
	sections.append("defect-6")

## Repeatable cups retain one best proven completion while a retry is active.
func _career_replay(Cup: Variant, catalog: Dictionary) -> void:
	var lower = _run_cup(Cup, catalog, _profile(), COASTAL, [8, 8])
	_check(lower.ok and lower.profile["unlocked_car_ids"].has("car.trailbox"), "replay: lower initial finish earns completion car")
	var lower_track: Dictionary = lower.profile["cups"][COASTAL]
	var replay = Cup.start(lower.profile, catalog, COASTAL, "human", _roster(), "rookie", 61)
	_check(replay.ok and Schema.validate(replay.profile).ok, "replay: lower finish permits an explicit new cup")
	_check(replay.ok and replay.profile["cups"][COASTAL]["best_completed"] == lower_track, "replay: exact prior completion evidence is retained")
	_check(replay.ok and Cup._completed_cups(replay.profile).has(COASTAL), "replay: active retry retains cup prerequisite availability")
	var highlands = Cup.start(replay.profile, catalog, "cup.highlands", "human", _roster(Catalog.career_ai_upgrades(catalog, "cup.highlands")), "rookie", 62)
	_check(replay.ok and highlands.ok, "replay: later cup remains available during retry")
	var current: Dictionary = replay.profile
	var old_token: String = "%s:%s:0" % [COASTAL, lower_track["completed_event_ids"][0]]
	var cup: Dictionary = Catalog.cup_by_id(catalog, COASTAL)
	for round_index in 2:
		var token: String = current["cups"][COASTAL]["pending_token"]
		var place := 8
		var finish = Cup.complete(current, catalog, COASTAL, token, cup["course_ids"][round_index], _classification(IDS, place), _race_result(current, place), 3, 90000000, 0.0)
		_check(finish.ok, "replay: retry round %d completes (%s)" % [round_index + 1, finish.code])
		if finish.ok:
			current = finish.profile
	_check(current["cups"][COASTAL]["status"] == "completed" and current["cups"][COASTAL]["award_place"] == 8, "replay: worse successful retry stores its own result")
	_check(current["cups"][COASTAL]["best_completed"] == lower_track and current["cups"][COASTAL]["best_completed"]["award_place"] == 8, "replay: prior same Best is durable after lower successful round")
	_check(Cup._completed_cups(current).has(COASTAL) and Schema.validate(current).ok, "replay: completion and unlock evidence survive a worse retry")
	var replay_path := ProjectSettings.globalize_path("res://../career-data").path_join("replay.json")
	var replay_saved := _session(replay_path).save(current)
	var replay_reopened := _session(replay_path).load()
	_check(replay_saved.ok and replay_reopened.ok and replay_reopened.profile["cups"][COASTAL]["best_completed"] == lower_track, "replay: prior Best survives real save and reopen after a worse finish")
	if replay_reopened.ok:
		current = replay_reopened.profile
	var credits: int = current["credits"]
	var old_replay = Cup.complete(current, catalog, COASTAL, old_token, cup["course_ids"][0], _classification(IDS, 8), _race_result(current, 8), 3, 90000000, 0.0)
	_check(not old_replay.ok and not old_replay.changed and old_replay.code == "stale-event-id", "replay: repeated old result cannot advance or pay (%s)" % old_replay.code)
	_check(current["credits"] == credits, "replay: repeated old result changes no credits")
	var better = _run_cup(Cup, catalog, current, COASTAL, [1, 1])
	_check(better.ok and better.awarded_cars == ["car.longshot"] and better.profile["unlocked_car_ids"].has("car.longshot"), "replay: later better finish awards previously locked car exactly once")
	_check(better.ok and better.profile["cups"][COASTAL]["award_place"] == 1 and not better.profile["cups"][COASTAL].has("best_completed"), "replay: one bounded best completion replaces dominated evidence")
	var duplicate_better = _run_cup(Cup, catalog, better.profile, COASTAL, [1, 1])
	_check(duplicate_better.ok and duplicate_better.awarded_cars.is_empty() and duplicate_better.profile["unlocked_car_ids"].count("car.longshot") == 1, "replay: repeated best finish never duplicates awards")
	var legacy := _profile()
	legacy["cups"][COASTAL] = {"completed_event_ids": ["legacy-round"], "points": 10, "roster": []}
	legacy["unlocked_car_ids"].append("car.longshot")
	legacy["upgrades"]["car.longshot"] = legacy["upgrades"]["car.sparrow"].duplicate(true)
	legacy["checksum"] = ""
	legacy = Schema.seal(legacy).profile
	var legacy_replay = Cup.start(legacy, catalog, COASTAL, "human", _roster(), "rookie", 63)
	_check(legacy_replay.ok and legacy_replay.profile["unlocked_car_ids"].has("car.longshot") and Schema.validate(legacy_replay.profile).ok, "replay: valid legacy completion and closure remain valid")
	var malformed: Dictionary = better.profile.duplicate(true) if better.ok else {}
	if not malformed.is_empty():
		malformed["cups"][COASTAL]["best_completed"] = lower_track.duplicate(true)
		malformed["cups"][COASTAL]["best_completed"]["event_results"] = []
		malformed["checksum"] = ""
		_check(not Schema.seal(malformed).ok, "replay: malformed archived best completion is refused")
		malformed = better.profile.duplicate(true)
		malformed["cups"][COASTAL]["best_completed"] = "not-a-track"
		malformed["checksum"] = ""
		_check(not Schema.seal(malformed).ok, "replay: non-object archived best is refused without aborting")
		malformed = better.profile.duplicate(true)
		malformed["cups"][COASTAL]["best_completed"] = {"completed_event_ids": "bad", "points": 0, "roster": []}
		malformed["checksum"] = ""
		_check(not Schema.seal(malformed).ok, "replay: malformed archived legacy containers are refused without aborting")
	var higher = _run_cup(Cup, catalog, better.profile, "cup.highlands", [1, 1])
	_check(higher.ok, "replay: the later cup finishes before revisiting Coastal")
	if higher.ok:
		var retry_earlier = Cup.start(higher.profile, catalog, COASTAL, "human", _roster(), "rookie", 79)
		_check(retry_earlier.ok and Schema.validate(retry_earlier.profile).ok, "replay: a completed later cup stays valid while replaying its earlier prerequisite")
		if retry_earlier.ok:
			_check(retry_earlier.profile["unlocked_car_ids"].has("car.meridian"), "replay: later earned car remains in the garage")
	var empty_archive: Dictionary = better.profile.duplicate(true)
	empty_archive["cups"][COASTAL]["best_completed"] = {"completed_event_ids": [], "points": 0, "roster": []}
	empty_archive["checksum"] = ""
	_check(not Schema.seal(empty_archive).ok, "replay: empty legacy row is not archived completion evidence")
	var duplicate_archive: Dictionary = better.profile.duplicate(true)
	duplicate_archive["cups"][COASTAL]["best_completed"] = duplicate_archive["cups"][COASTAL].duplicate(true)
	duplicate_archive["checksum"] = ""
	_check(not Schema.seal(duplicate_archive).ok, "replay: same event IDs cannot appear in current and archived completion")
	sections.append("career-replay")

func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(name))
	for name in DirAccess.get_directories_at(path):
		_remove(path.path_join(name))
	DirAccess.remove_absolute(path)
