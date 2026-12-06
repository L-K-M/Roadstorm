extends SceneTree
## ci-timeout: 120
## Regression: the profile schema must hold every Career track the catalog
## can produce. Storm Tour's schedule revision names six courses (165
## characters) and was refused by a 96-character bound, so CareerCup.start
## returned `invalid_schema` for Storm Tour on every eligible profile.
##
## Checks, through the production CareerCup, CareerLaunch, ProfileSchemaV2 and
## ProfileSession on real files in a private user:// directory:
## - the schema names its schedule-revision bound, and a schedule of every
##   current course under an 11-character catalog revision fits under it
##   (CupCatalog accepts longer revisions; this is headroom, not a maximum);
## - saves written under the old bound (Coastal's real revision and a crafted
##   96-character revision) still validate, and the bound is enforced exactly;
## - after the three regional cups, Storm Tour starts, saves, reopens, resumes
##   and completes all six rounds with its three car awards.
## The bound is read dynamically so this file also runs, and fails for the
## behavior, on a revision without the named constant.
## `--intentional-failure` adds one failed check and must exit 1.

const Schema := preload("res://src/save/profile_schema_v2.gd")
const Store := preload("res://src/save/profile_store.gd")
const Session := preload("res://src/save/profile_session.gd")
const Cup := preload("res://src/progression/career_cup.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Launch := preload("res://src/progression/career_launch.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
const Courses := preload("res://src/course/course_catalog.gd")

const MIN_CHECKS := 22
const HUMAN := "human"
const CAR := "car.balanced_starter"
const STORM_TOUR := "cup.storm_tour"
## The schema bound that saves written before this fix were checked against.
const OLD_BOUND := 96
## Catalog revision length the headroom must allow (MAJOR.MINOR.PATCH with
## three-digit components). Not a format maximum: CupCatalog accepts longer.
const LONG_CATALOG_REVISION := "999.999.999"
const STORM_AWARDS := ["car.vortex", "car.arrowhead", "car.thunderbrick"]

var _checks := 0
var _failures: Array[String] = []
var _root := ""


func _initialize() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown schedule revision test argument: " + argument)
			quit(2)
			return
	_root = "user://schedule-revision-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_root))
	var loaded := Catalog.load_default()
	_check(bool(loaded["ok"]), "production cup catalog loads")
	if bool(loaded["ok"]):
		var catalog: Dictionary = loaded["catalog"]
		var bound := _bound_and_headroom(catalog)
		_old_saves(catalog, bound)
		_storm_tour(catalog)
	if intentional:
		_check(false, "deliberate failure probe")
	_remove_tree(ProjectSettings.globalize_path(_root))
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("SCHEDULE_REVISION_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "min_checks": MIN_CHECKS,
		"failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


func _bound_and_headroom(catalog: Dictionary) -> int:
	var schema_script: Script = load("res://src/save/profile_schema_v2.gd")
	var bound := int(schema_script.get_script_constant_map().get("MAX_SCHEDULE_REVISION_LENGTH", -1))
	_check(bound > 0, "ProfileSchemaV2 names its schedule revision bound")
	var longest := 0
	for cup_id in Catalog.cup_ids(catalog):
		var revision: String = Cup._schedule_revision(Catalog.cup_by_id(catalog, cup_id), catalog)
		longest = maxi(longest, revision.length())
		_check(bound > 0 and revision.length() <= bound, "%s schedule revision (%d characters) fits the bound %d" % [cup_id, revision.length(), bound])
	# Every current course in one schedule under an 11-character catalog
	# revision: the headroom case, not the format's maximum.
	var everything := {"course_ids": Courses.CURRENT_IDS.duplicate()}
	var worst: String = Cup._schedule_revision(everything, {"revision": LONG_CATALOG_REVISION})
	_check(bound > 0 and worst.length() <= bound, "all six courses under an 11-character catalog revision (%d characters) fit the bound %d" % [worst.length(), bound])
	_check(longest > OLD_BOUND, "the catalog really produces a revision longer than the old %d-character bound (%d)" % [OLD_BOUND, longest])
	return bound


func _old_saves(catalog: Dictionary, bound: int) -> void:
	var cup := Catalog.cup_by_id(catalog, "cup.coastal")
	var roster := Launch.build_roster(cup, HUMAN, CAR, 3)
	var started = Cup.start(_fresh(), catalog, "cup.coastal", HUMAN, roster["roster"], "rookie", 3)
	_check(started.ok and Schema.validate(started.profile).ok, "a Coastal track with its real revision validates")
	if not started.ok:
		return
	var path := _root.path_join("old.json")
	var saved := Session.new(path, path + ".bak", "player_one", "old-save").save(started.profile)
	var reopened := Session.new(path, path + ".bak", "player_one", "old-load").load()
	_check(saved.ok and reopened.ok and reopened.writable, "that save round-trips through ProfileSession")
	_check(_with_revision(started.profile, "r".repeat(OLD_BOUND)).ok, "a track saved at exactly the old %d-character bound still validates" % OLD_BOUND)
	if bound > 0:
		_check(_with_revision(started.profile, "r".repeat(bound)).ok, "a revision at the bound validates")
		var over := _with_revision(started.profile, "r".repeat(bound + 1))
		_check(not over.ok and over.code == "invalid_schema", "a revision one past the bound is refused")


func _storm_tour(catalog: Dictionary) -> void:
	var profile := _fresh()
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	for cup_id: String in ["cup.coastal", "cup.highlands", "cup.skyline"]:
		profile = _run_cup(catalog, profile, cup_id, rng)
		if profile.is_empty():
			_check(false, "%s completes through CareerCup" % cup_id)
			return
	var available := Catalog.career_available_cup_ids(catalog, Cup._completed_cups(profile))
	_check(available.has(STORM_TOUR), "Storm Tour is available after the regional cups")
	var storm := Catalog.cup_by_id(catalog, STORM_TOUR)
	var roster := Launch.build_roster(storm, HUMAN, CAR, 43)
	var started = Cup.start(profile, catalog, STORM_TOUR, HUMAN, roster["roster"], "rookie", 43)
	_check(started.ok, "CareerCup.start accepts Storm Tour (%s %s)" % [started.code, started.message])
	if not started.ok:
		return
	_check(Schema.validate(started.profile).ok, "the active Storm Tour track validates")
	var path := _root.path_join("storm.json")
	var saved := Session.new(path, path + ".bak", "player_one", "storm-save").save(started.profile)
	var reopened := Session.new(path, path + ".bak", "player_one", "storm-load").load()
	_check(saved.ok and reopened.ok and reopened.writable, "the active Storm Tour track saves and reopens")
	if not reopened.ok:
		return
	var resumed = Cup.resume(reopened.profile, catalog, STORM_TOUR)
	_check(resumed.ok and resumed.code == "cup-active", "the reopened Storm Tour resumes (%s)" % resumed.code)
	var current: Dictionary = reopened.profile
	var ids := _ids(roster["roster"])
	var last: Variant = null
	for round_index in (storm["course_ids"] as Array).size():
		var token: String = current["cups"][STORM_TOUR]["pending_token"]
		last = Cup.complete(current, catalog, STORM_TOUR, token, storm["course_ids"][round_index],
			_classification(ids, 1, rng), _result(current, 1), 3, 100_000_000, 0.0)
		if not last.ok:
			break
		current = last.profile
	_check(last != null and last.ok and last.code == "cup-completed", "all six Storm Tour rounds complete")
	_check(last != null and last.ok and Array(last.awarded_cars) == STORM_AWARDS, "Storm Tour victory awards Vortex, Arrowhead and Thunderbrick")
	_check(Schema.validate(current).ok and (current["unlocked_car_ids"] as Array).size() == Schema.CAR_IDS.size(), "the completed profile validates with all twelve cars")
	var final_session := Session.new(path, path + ".bak", "player_one", "storm-final")
	final_session.load()
	var final_saved := final_session.save(current)
	var final_load := Session.new(path, path + ".bak", "player_one", "storm-reload").load()
	_check(final_saved.ok and final_load.ok and final_load.profile["cups"][STORM_TOUR]["status"] == "completed", "the completed Storm Tour saves and reopens")


func _run_cup(catalog: Dictionary, profile: Dictionary, cup_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var cup := Catalog.cup_by_id(catalog, cup_id)
	var roster := Launch.build_roster(cup, HUMAN, CAR, 7)
	var started = Cup.start(profile, catalog, cup_id, HUMAN, roster["roster"], "rookie", 7)
	if not started.ok:
		return {}
	var current: Dictionary = started.profile
	var ids := _ids(roster["roster"])
	for round_index in (cup["course_ids"] as Array).size():
		var token: String = current["cups"][cup_id]["pending_token"]
		var done = Cup.complete(current, catalog, cup_id, token, cup["course_ids"][round_index],
			_classification(ids, 1, rng), _result(current, 1), 3, 100_000_000, 0.0)
		if not done.ok:
			return {}
		current = done.profile
	return current


func _with_revision(profile: Dictionary, revision: String) -> Schema.Result:
	var copy := profile.duplicate(true)
	copy["cups"]["cup.coastal"]["schedule_revision"] = revision
	copy["checksum"] = ""
	return Schema.seal(copy)


func _fresh() -> Dictionary:
	return Store.serialize_profile(Schema.default_profile("player_one", "Schedule Test", 1)).profile


func _result(profile: Dictionary, place: int) -> Dictionary:
	return {"mode": Flow.Mode.CAREER, "outcome": Flow.Outcome.COMPLETED, "reward_eligible": true,
		"profile_id": profile["profile_id"], "car_id": CAR, "finish_position": place}


func _classification(ids: Array, place: int, rng: RandomNumberGenerator) -> Dictionary:
	var ai: Array = []
	for id: Variant in ids:
		if id != HUMAN:
			ai.append(id)
	for index in range(ai.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap: Variant = ai[index]
		ai[index] = ai[other]
		ai[other] = swap
	ai.insert(place - 1, HUMAN)
	return {"finish_order": ai, "dnf": []}


func _ids(roster: Array) -> Array:
	var ids: Array = []
	for participant: Dictionary in roster:
		ids.append(participant["participant_id"])
	return ids


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _remove_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for file in directory.get_files():
		directory.remove(file)
	for child in directory.get_directories():
		_remove_tree(path.path_join(child))
	DirAccess.remove_absolute(path)
