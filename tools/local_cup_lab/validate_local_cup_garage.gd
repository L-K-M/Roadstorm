extends SceneTree
## Pure Local Cup Garage snapshot contracts. Procedural in-memory profiles only;
## no scenes, physics, model calls, files, clocks or network are used.

const Cup := preload("res://src/progression/local_cup.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Cars := preload("res://src/data/car_catalog.gd")

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	var loaded := Catalog.load_default()
	_check(loaded["ok"], "catalog loads")
	if loaded["ok"]:
		for humans in range(2, 5):
			_stock_compatibility(loaded["catalog"], humans)
			_garage(loaded["catalog"], humans)
			_withdrawal(loaded["catalog"], humans)
		_negative_controls(loaded["catalog"])
	print("LOCAL_CUP_GARAGE_SUMMARY ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _profile() -> Dictionary:
	var profile := Schema.default_profile()
	profile["upgrades"]["car.slidewinder"] = profile["upgrades"]["car.sparrow"].duplicate(true)
	for category in ["engine", "tires"]:
		profile["upgrades"]["car.sparrow"]["purchased"][category] = 2
		profile["upgrades"]["car.sparrow"]["equipped"][category] = 1
	profile["upgrades"]["car.slidewinder"]["purchased"]["engine"] = 2
	profile["upgrades"]["car.slidewinder"]["equipped"]["engine"] = 2
	profile["upgrades"]["car.sparrow"]["paint_index"] = 3
	var sealed := Schema.seal(profile)
	_check(sealed.ok, "procedural profile seals")
	return sealed.profile


func _fixture(catalog: Dictionary, humans: int, mode := "stock", profile := {}, cup_id := "cup.skyline") -> Dictionary:
	var roster := PlayerRoster.new()
	var players: Array = []
	for slot in humans:
		var device := PlayerRoster.Device.keyboard() if slot == 0 else PlayerRoster.Device.gamepad(slot, "garage-guid-%d" % slot, "Garage pad")
		_check(roster.join(device, slot) == PlayerRoster.Refusal.NONE, "slot joins")
		var car_id := "car.sparrow" if slot == 0 else "car.slidewinder"
		players.append({
			"slot": slot, "device_id": device.id(), "device_kind": "keyboard" if slot == 0 else "gamepad",
			"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
			"car_id": car_id, "car_revision": "lab", "ready": true,
			"settings": roster.slot_settings(slot).to_dictionary(),
			"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
			"control_preference": roster.preference_for(device).to_dictionary(),
		})
	var config := {
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run",
		"course_revision": "lab", "host_slot": 0, "players": players,
		"stock_loaners": true, "career_rewards": false,
	}
	var checked := LocalRaceConfig.validate(config)
	_check(checked.ok, "v1 lobby config validates unchanged")
	var lifecycle := SessionLifecycle.new(roster)
	for slot in humans:
		lifecycle.bind_participant(slot, "cup.slot.%d" % slot)
	var started := Cup.create(catalog, cup_id, config, lifecycle, "expert", 17,
		Catalog.AiFamilyPreference.MIXED, mode, profile)
	_check(started["ok"], "fixture starts: %s" % started.get("error", started.get("code")))
	return {"cup": started.get("session"), "lifecycle": lifecycle, "config": config, "started": started}


func _stock_compatibility(catalog: Dictionary, humans: int) -> void:
	var fixture := _fixture(catalog, humans)
	var cup: LocalCup = fixture["cup"]
	var grid: Array = cup.event()["event"]["grid"]
	_check(not cup.is_garage() and cup.car_pool() == Cars.CURRENT_IDS, "v1 stock pool remains all twelve")
	_check(grid.all(func(row: Dictionary) -> bool: return row["upgrades"] == {"engine": 0, "tires": 0, "chassis": 0}), "legacy stock upgrades remain zero")
	_check(grid.all(func(row: Dictionary) -> bool: return not row.has("loadout")), "Stock grid retains its original row shape")
	_check(not cup.snapshot().has("loadouts") and not cup.snapshot().has("garage_mode"), "Stock snapshot retains its original shape")


func _garage(catalog: Dictionary, humans: int) -> void:
	var profile := _profile()
	var original := profile.duplicate(true)
	var fixture := _fixture(catalog, humans, "garage", profile)
	var cup: LocalCup = fixture["cup"]
	if cup == null:
		return
	var snap := cup.snapshot()
	_check(snap["garage_mode"] == "garage" and snap["stock_pool"] == ["car.sparrow", "car.balanced_starter", "car.slidewinder"], "only host unlocked cars enter Garage pool: " + str(snap["stock_pool"]))
	_check(profile == original, "start does not mutate selected profile")
	var grid: Array = cup.event()["event"]["grid"]
	_check(grid.all(func(row: Dictionary) -> bool: return row["car_id"] in snap["stock_pool"]), "humans and AI share frozen Garage pool")
	_check(grid.slice(0, humans)[0]["loadout"]["levels"] == {"engine": 1, "tires": 1, "chassis": 0}, "human receives equipped Engine/Tires and zero Chassis")
	_check(grid[0]["loadout"]["paint_index"] == 3 and grid[0]["upgrades"]["engine"] == 0, "paint and saved levels survive beside legacy stock field")
	for ai: Dictionary in grid.slice(humans):
		var expected: Dictionary = Loadout.resolve(profile, ai["car_id"], Loadout.Context.CAREER).loadout
		_check(ai["loadout"] == expected, "AI uses saved configuration for its frozen car")
	_check(cup.select_car(0, "car.slidewinder")["ok"], "human restores another saved frozen loadout")
	_check(cup.select_car(0, "car.thunderbrick")["code"] == "car-not-in-snapshot", "unlocked omitted car cannot enter snapshot")
	_check(cup.select_car(7, "car.sparrow")["code"] == "unknown-participant", "AI cannot select another loadout")
	# Stale/malicious profile and handoff mutations cannot reach the session.
	profile["unlocked_car_ids"].clear()
	profile["upgrades"]["car.sparrow"]["equipped"]["engine"] = 0
	grid[0]["loadout"]["levels"]["engine"] = 0
	snap["loadouts"]["car.slidewinder"]["levels"]["engine"] = 0
	var next_grid: Array = cup.event()["event"]["grid"]
	_check(next_grid[0]["car_id"] == "car.slidewinder" and next_grid[0]["loadout"]["levels"]["engine"] == 2, "profile and receipt mutations do not spread")
	_check(cup.snapshot()["stock_pool"] == ["car.sparrow", "car.balanced_starter", "car.slidewinder"], "pool remains deeply frozen")
	_check(cup.snapshot()["loadouts"]["car.slidewinder"]["levels"]["engine"] == 2, "owned loadout receipts are defensive")
	_check(next_grid.slice(humans).map(func(row: Dictionary) -> Dictionary: return row["loadout"]).hash() == grid.slice(humans).map(func(row: Dictionary) -> Dictionary: return row["loadout"]).hash(), "AI loadouts stay fixed")
	var ids: Array = cup.participant_ids()
	_check(cup.complete(cup.event()["event"]["event_id"], "course.metro_sunset", {"finish_order": ids, "dnf": []})["ok"], "Garage round commits")
	_check(cup.event()["event"]["difficulty"] == "expert" and cup.event()["event"]["seed"] == 17, "difficulty and seed remain frozen")


func _withdrawal(catalog: Dictionary, humans: int) -> void:
	var fixture := _fixture(catalog, humans, "garage", _profile(), "cup.storm_tour")
	var cup: LocalCup = fixture["cup"]
	if cup == null:
		return
	cup.select_car(0, "car.slidewinder")
	var before: Array = cup.event()["event"]["grid"]
	_check(cup.withdraw(0)["ok"], "withdrawal accepted")
	var live: Array = cup.event()["event"]["grid"]
	_check(live[0]["controller"] == "human" and live[0]["loadout"] == before[0]["loadout"], "pending withdrawal retains live control and loadout")
	_check(cup.select_car(0, "car.sparrow")["code"] == "withdrawal-pending", "pending withdrawn seat cannot switch cars")
	var ids: Array = cup.participant_ids()
	var order: Array = ids.slice(1)
	_check(not cup.complete(cup.event()["event"]["event_id"], "course.riviera_run", {"finish_order": ids, "dnf": []})["ok"], "withdrawal cannot finish live event")
	var committed := cup.complete(cup.event()["event"]["event_id"], "course.riviera_run", {"finish_order": order, "dnf": [ids[0]]})
	_check(committed["ok"], "withdrawn DNF accepted at boundary")
	if not cup.is_complete():
		var after: Array = cup.event()["event"]["grid"]
		_check(after[0]["controller"] == "ai" and after[0]["car_id"] == before[0]["car_id"] and after[0]["loadout"] == before[0]["loadout"], "accepted boundary becomes AI with retained saved car/loadout")
		_check(cup.select_car(0, "car.sparrow")["code"] == "slot-not-human", "accepted AI withdrawal cannot change loadout")


func _negative_controls(catalog: Dictionary) -> void:
	var valid := _fixture(catalog, 2, "garage", _profile())
	var bad := _profile()
	bad["upgrades"]["car.sparrow"]["equipped"]["engine"] = 2
	var stale := Cup.create(catalog, "cup.coastal", valid["config"], valid["lifecycle"], "rookie", 1,
		Catalog.AiFamilyPreference.MIXED, "garage", bad)
	_check(not stale["ok"] and stale["code"].begins_with("invalid-profile:"), "stale checksum rejected before snapshot")
	var locked_config: Dictionary = valid["config"].duplicate(true)
	locked_config["players"][0]["car_id"] = "car.thunderbrick"
	var locked := Cup.create(catalog, "cup.coastal", locked_config, valid["lifecycle"], "rookie", 1,
		Catalog.AiFamilyPreference.MIXED, "garage", _profile())
	_check(locked["code"] == "car-not-in-snapshot", "valid Garage pool cannot admit locked human selection")
	var mode := Cup.create(catalog, "cup.coastal", valid["config"], valid["lifecycle"], "rookie", 1,
		Catalog.AiFamilyPreference.MIXED, "secret", _profile())
	_check(mode["code"] == "invalid-garage-mode", "unknown Garage mode rejected")
	var no_profile := Cup.create(catalog, "cup.coastal", valid["config"], valid["lifecycle"], "rookie", 1,
		Catalog.AiFamilyPreference.MIXED, "garage", {})
	var missing_profile: bool = no_profile["code"].begins_with("invalid-profile:")
	_check(missing_profile, "Garage requires selected valid profile")
	var stock: LocalCup = _fixture(catalog, 2)["cup"]
	_check(stock.select_car(0, "car.sparrow")["ok"] and stock.frozen_loadout("car.sparrow").is_empty(), "Stock selection has no saved receipt")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("LOCAL_CUP_GARAGE_FAIL ", message)
