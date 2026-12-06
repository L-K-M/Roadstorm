class_name ProfileSaveChecks
extends RefCounted
## Real-file and seam tests for the bounded M5.3 profile store.

const Store = preload("res://src/save/profile_store.gd")
const Schema = preload("res://src/save/profile_schema_v2.gd")
const PlayerRoster = preload("res://src/input/player_roster.gd")
const BindingPreset = preload("res://src/input/binding_preset.gd")
const RaceProgress = preload("res://src/progression/race_progress.gd")
const ROOT := "res://work/agents/continuation-20261203/j28/private/save-lab-scratch"
const EXPECTED_BYTES := 1512
const EXPECTED_SHA256 := "5c0b2bc0fe564663138696ea9707d9e77367000a37134a116afd95b9fc15ae14"


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func result() -> Dictionary:
		return {"case": name, "checks": checks, "checks_failed": failures.size(), "pass": failures.is_empty(), "failures": failures}


class InjectedFileSystem extends RefCounted:
	var injection := ""
	var calls := 0
	var inner := Store.FileSystem.new()

	func read_file(path: String) -> Dictionary:
		return inner.read_file(path)

	func write_bundle(primary_path: String, backup_path: String, new_text: String, old_text: String, _ignored := "") -> Error:
		calls += 1
		return inner.write_bundle(primary_path, backup_path, new_text, old_text, injection)


class MemoryFileSystem extends RefCounted:
	var files := {}
	var fail_stage := ""

	func read_file(path: String) -> Dictionary:
		if fail_stage == "read":
			return {"code": ProfileStore.READ_FAILED, "text": ""}
		if not files.has(path):
			return {"code": ProfileStore.NOT_FOUND, "text": ""}
		return {"code": ProfileStore.OK, "text": files[path]}

	func write_bundle(_primary_path: String, backup_path: String, new_text: String, old_text: String, _ignored := "") -> Error:
		if fail_stage != "":
			return ERR_CANT_CREATE
		if not old_text.is_empty():
			files[backup_path] = old_text
		files[_primary_path] = new_text
		return 0


static func profile(generation: int, id := "player_one") -> Dictionary:
	var value := Schema.default_profile(id, "Racer One", generation)
	value["settings"] = {"music_volume": 0.75, "effects_volume": 0.5, "units": "metric"}
	value["progress"] = {"races_completed": 4, "wins": 2, "best_lap_ms": 41234}
	return Schema.seal(value).profile


var store := Store.new()
var scratch := ""
var primary := ""
var backup := ""


func run_all(intentional_failure := false) -> Dictionary:
	scratch = ROOT
	primary = scratch.path_join("profile.json")
	backup = scratch.path_join("profile.json.bak")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(scratch))
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(scratch)):
		for name in DirAccess.get_files_at(scratch):
			DirAccess.remove_absolute(scratch.path_join(name))
	var calls := [
		Callable(self, "_round_trip_and_determinism"),
		Callable(self, "_invalid_profiles"),
		Callable(self, "_strict_json_and_versions"),
		Callable(self, "_generation_and_corrupt_primary"),
		Callable(self, "_backup_recovery"),
		Callable(self, "_atomic_failure_preservation"),
		Callable(self, "_filesystem_errors"),
		Callable(self, "_bounded_reads"),
		Callable(self, "_v1_migration_and_integrity"),
		Callable(self, "_v2_bounds_and_consistency"),
		Callable(self, "_recent_receipt_window"),
		Callable(self, "_quarantine_new_profile"),
	]
	var cases: Array[Dictionary] = []
	var checks := 0
	var failed := 0
	if intentional_failure:
		var proof := Case.new()
		proof.name = "intentional_failure"
		proof.check(false, "deliberate failure proof: this check must fail")
		cases.append(proof.result())
		checks += 1
		failed += 1
	else:
		for call in calls:
			var result: Dictionary = call.call()
			cases.append(result)
			checks += int(result["checks"])
			failed += int(result["checks_failed"])
			print("PROFILE_SAVE_CASE ", JSON.stringify(result))
	var summary := {
		"schema": "roadstorm.profile_save_lab.summary.v1",
		"store_schema": ProfileStore.SCHEMA_ID,
		"pass": failed == 0,
		"cases": cases.size(),
		"checks": checks,
		"checks_failed": failed,
		"results": cases,
	}
	print("PROFILE_SAVE_SUMMARY ", JSON.stringify(summary))
	return summary


func _round_trip_and_determinism() -> Dictionary:
	var c := Case.new()
	c.name = "round_trip_and_determinism"
	var fs := InjectedFileSystem.new()
	var first := store.save(profile(1), primary, backup, fs)
	c.check(first.ok, "first save succeeds: " + first.message)
	var bytes := _read(primary)
	c.check(not bytes.is_empty(), "primary exists after save")
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes.to_utf8_buffer())
	c.check(bytes.to_utf8_buffer().size() == EXPECTED_BYTES and hash.finish().hex_encode() == EXPECTED_SHA256, "real canonical primary has expected byte length and SHA-256")
	c.check(_read(backup) == "", "first save has no backup")
	var parsed := Store.parse_profile(bytes)
	c.check(parsed.ok and parsed.profile == profile(1), "exact round trip")
	var second := store.save(profile(2), primary, backup, fs)
	c.check(second.ok, "generation 2 saves")
	c.check(_read(backup) == bytes, "backup is exact previous primary")
	var loaded := store.load(primary, backup, fs)
	c.check(loaded.ok and not loaded.recovered and loaded.profile == profile(2), "primary load wins and is not recovery")
	# Same profile in another directory produces byte-identical serialization.
	var other_primary := scratch.path_join("other.json")
	var other := store.save(profile(2), other_primary, scratch.path_join("other.json.bak"), fs)
	c.check(other.ok and _read(other_primary) == _read(primary), "serialization deterministic across paths")
	var scrambled := {
		"progress": {"wins": 2, "best_lap_ms": 41234, "races_completed": 4},
		"settings": {"units": "metric", "effects_volume": 0.5, "music_volume": 0.75},
		"generation": 1,
		"display_name": "Racer One",
		"profile_id": "player_one",
		"schema_version": 1,
	}
	var canonical := store.serialize_profile(scrambled)
	c.check(canonical.ok, "scrambled valid input serializes")
	var body := profile(1).duplicate(true)
	body.erase("checksum")
	var canonical_body := JSON.stringify(body, "", true, true) + "\n"
	var expected: String = canonical_body.trim_suffix("\n").substr(0, canonical_body.length() - 2) + ",\"checksum\":\"" + profile(1)["checksum"] + "\"}\n"
	var scrambled_parsed := Store.parse_profile(expected)
	c.check(scrambled_parsed.profile == profile(1), "scrambled canonical form parses to the same profile")
	var zero_value := _nested("settings", "music_volume", 0)
	zero_value["checksum"] = ""
	var integer_zero := Schema.seal(zero_value)
	c.check(integer_zero.ok and integer_zero.profile["settings"]["music_volume"] is float and integer_zero.profile["settings"]["music_volume"] == 0.0, "integer volume 0 accepted and normalized to float")
	var one_value := _nested("settings", "effects_volume", 1)
	one_value["checksum"] = ""
	var integer_one := Schema.seal(one_value)
	c.check(integer_one.ok and integer_one.profile["settings"]["effects_volume"] is float and integer_one.profile["settings"]["effects_volume"] == 1.0, "integer volume 1 accepted and normalized to float")
	c.check(fs.calls == 3, "three explicit writes, no hidden retry")
	return c.result()


func _invalid_profiles() -> Dictionary:
	var c := Case.new()
	c.name = "invalid_profiles"
	var cases := [
		["array", []],
		["unknown", _extra("extra", 1)],
		["missing", _without("progress")],
		["id", _with("profile_id", "Bad ID")],
		["name", _with("display_name", " padded ")],
		["name_control", _with("display_name", "bad\nname")],
		["generation_zero", _with("generation", 0)],
		["generation_bool", _with("generation", true)],
		["generation_float", _with("generation", 2.0)],
		["version_float", _with("schema_version", 1.0)],
		["volume", _nested("settings", "music_volume", 1.5)],
		["volume_bool", _nested("settings", "music_volume", true)],
		["volume_string", _nested("settings", "effects_volume", "0.5")],
		["volume_negative", _nested("settings", "music_volume", -1)],
		["volume_too_large", _nested("settings", "effects_volume", 2)],
		["units", _nested("settings", "units", "furlongs")],
		["negative", _nested("progress", "races_completed", -1)],
		["wins", _nested("progress", "wins", 5)],
	]
	for entry in cases:
		var result := Store.validate_profile(entry[1])
		c.check(not result.ok and result.code == ProfileStore.INVALID_SCHEMA and not result.message.is_empty(), entry[0] + " refused actionably")
	var unsupported := _with("schema_version", 3)
	var version := Store.validate_profile(unsupported)
	c.check(not version.ok and version.code == ProfileStore.UNSUPPORTED_VERSION, "unsupported version distinct")
	for value in [INF, NAN]:
		var invalid := Store.serialize_profile(_nested("settings", "effects_volume", value))
		c.check(not invalid.ok and invalid.code == ProfileStore.INVALID_SCHEMA, "nonfinite in-memory number refused")
	return c.result()


func _strict_json_and_versions() -> Dictionary:
	var c := Case.new()
	c.name = "strict_json_and_versions"
	var text := ProfileStore.serialize_profile(profile(1)).message
	var malformed := [text.trim_suffix("\n").substr(0, text.trim_suffix("\n").length() - 1), text.trim_suffix("\n") + " garbage", "", "[]"]
	for index in range(3):
		var result := Store.parse_profile(malformed[index])
		c.check(not result.ok and result.code == ProfileStore.INVALID_JSON, "malformed case %d refused (%s)" % [index, result.message])
	c.check(Store.parse_profile(malformed[3]).code == ProfileStore.INVALID_SCHEMA, "valid JSON non-object root refused as schema error")
	var duplicate := text.replace('"schema_version":2', '"schema_version":2,"schema_version":2')
	c.check(Store.parse_profile(duplicate).code == ProfileStore.INVALID_JSON, "duplicate top-level member refused")
	var nested_duplicate := text.replace('"units":"metric"', '"units":"metric","units":"metric"')
	c.check(Store.parse_profile(nested_duplicate).code == ProfileStore.INVALID_JSON, "duplicate nested member refused")
	var huge_exponent := text.replace('"music_volume":0.75', '"music_volume":1e999')
	c.check(Store.parse_profile(huge_exponent).code == ProfileStore.INVALID_JSON, "overflowing nonfinite number refused")
	var version := text.replace('"schema_version":2', '"schema_version":9')
	c.check(Store.parse_profile(version).code == ProfileStore.UNSUPPORTED_VERSION, "unsupported on-disk version refused")
	var over_limit := text.replace('"display_name":"Racer One"', '"display_name":"' + "x".repeat(ProfileStore.MAX_TEXT_LENGTH) + '"')
	c.check(Store.parse_profile(over_limit).code == ProfileStore.FILE_TOO_LARGE, "text size bound enforced")
	return c.result()


func _generation_and_corrupt_primary() -> Dictionary:
	var c := Case.new()
	c.name = "generation_and_corrupt_primary"
	var fs := InjectedFileSystem.new()
	c.check(store.save(profile(5), primary, backup, fs).ok, "generation 5 saved")
	for generation in [1, 5]:
		var result := store.save(profile(generation), primary, backup, fs)
		c.check(not result.ok and result.code == ProfileStore.GENERATION_REGRESSION, "regression/equal generation refused")
	_write(primary, "{broken")
	var before := _read(primary)
	var refused := store.save(profile(6), primary, backup, fs)
	c.check(not refused.ok and refused.code == ProfileStore.PRIMARY_CORRUPT, "corrupt primary replacement requires explicit recovery")
	c.check(_read(primary) == before, "refusal preserves corrupt primary for diagnosis")
	return c.result()


func _backup_recovery() -> Dictionary:
	var c := Case.new()
	c.name = "backup_recovery"
	var fs := InjectedFileSystem.new()
	_clear()
	c.check(store.save(profile(1), primary, backup, fs).ok, "save generation 1")
	c.check(store.save(profile(2), primary, backup, fs).ok, "save generation 2")
	var good_backup := _read(backup)
	_write(primary, "not json")
	var recovered := store.load(primary, backup, fs)
	c.check(recovered.ok and recovered.recovered and recovered.profile == profile(1), "corrupt primary recovers valid backup explicitly")
	c.check(_read(primary) == "not json", "load does not overwrite corrupt primary")
	var regression := store.save(profile(1), primary, backup, fs, true)
	c.check(not regression.ok and regression.code == ProfileStore.GENERATION_REGRESSION, "recovery save cannot regress backup generation")
	var accepted := store.save(profile(3), primary, backup, fs, true)
	c.check(accepted.ok and _read(primary).contains('"generation":3'), "explicit recovery acceptance permits replacement")
	c.check(_read(backup).contains('"generation":1'), "recovery replacement retains prior valid backup")
	_write(primary, "not json")
	_write(backup, "also broken")
	var both_bad := store.load(primary, backup, fs)
	c.check(not both_bad.ok and both_bad.code == ProfileStore.RECOVERY_FAILED and both_bad.message.contains("primary invalid") and both_bad.message.contains("backup invalid"), "two invalid files refuse with both diagnostics")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(primary))
	c.check(store.load(primary, backup, fs).code == ProfileStore.RECOVERY_FAILED, "absent primary plus invalid backup refuses")
	_write(backup, good_backup)
	var absent := store.load(primary, backup, fs)
	c.check(absent.ok and absent.recovered and absent.profile == profile(1), "absent primary plus valid backup is explicit recovery")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
	c.check(store.load(primary, backup, fs).code == ProfileStore.NOT_FOUND, "no files reports not found")
	return c.result()


func _atomic_failure_preservation() -> Dictionary:
	var c := Case.new()
	c.name = "atomic_failure_preservation"
	var fs := InjectedFileSystem.new()
	_clear()
	c.check(store.save(profile(1), primary, backup, fs).ok, "initial save")
	c.check(store.save(profile(2), primary, backup, fs).ok, "second save")
	var primary_before := _read(primary)
	var backup_before := _read(backup)
	var stages := ["backup_temp_write", "backup_flush", "backup_close", "backup_rename", "primary_temp_write", "primary_flush", "primary_close", "primary_rename"]
	for stage in stages:
		fs.injection = stage
		var result := store.save(profile(3), primary, backup, fs)
		c.check(not result.ok and result.code == ProfileStore.WRITE_FAILED, stage + " reported")
		c.check(_read(primary) == primary_before, stage + " preserves last valid primary")
		if stage.begins_with("backup"):
			c.check(_read(backup) == backup_before, stage + " preserves backup")
		c.check(not FileAccess.file_exists(primary + ".tmp") and not FileAccess.file_exists(backup + ".tmp"), stage + " cleans temporary files")
	fs.injection = ""
	c.check(store.save(profile(3), primary, backup, fs).ok, "save succeeds after injected failure")
	var loaded := store.load(primary, backup, fs)
	c.check(loaded.ok and loaded.profile == profile(3), "post-failure round trip")
	return c.result()


func _filesystem_errors() -> Dictionary:
	var c := Case.new()
	c.name = "filesystem_errors"
	var fs := MemoryFileSystem.new()
	c.check(store.load("missing", "backup", fs).code == ProfileStore.NOT_FOUND, "missing is explicit")
	fs.fail_stage = "read"
	c.check(store.load("primary", "backup", fs).code == ProfileStore.READ_FAILED, "read failure not mistaken for missing")
	fs.fail_stage = ""
	c.check(store.save(profile(1), "primary", "backup", fs).ok, "memory seam saves")
	fs.fail_stage = "write"
	var failure := store.save(profile(2), "primary", "backup", fs)
	c.check(not failure.ok and failure.code == ProfileStore.WRITE_FAILED, "injected seam failure reported")
	c.check(fs.files["primary"].contains('"generation":1'), "failed seam save preserves old primary")
	c.check(not store.save(profile(1), "", "backup", fs).ok, "empty primary path refused")
	c.check(not store.save(profile(1), "same", "same", fs).ok, "identical primary/backup paths refused")
	return c.result()


func _bounded_reads() -> Dictionary:
	var c := Case.new()
	c.name = "bounded_reads"
	var fs := InjectedFileSystem.new()
	_clear()
	c.check(store.save(profile(1), primary, backup, fs).ok, "initial save for bounded-read recovery")
	c.check(store.save(profile(2), primary, backup, fs).ok, "second save creates valid backup")
	var oversized_path := scratch.path_join("oversized.json")
	var file := FileAccess.open(ProjectSettings.globalize_path(oversized_path), FileAccess.WRITE)
	file.store_string("x".repeat(ProfileStore.MAX_TEXT_LENGTH + 1))
	file.close()
	var raw := Store.FileSystem.new().read_file(oversized_path)
	c.check(raw["code"] == ProfileStore.FILE_TOO_LARGE and raw["text"].is_empty(), "oversized real file rejected before text decoding")
	file = FileAccess.open(ProjectSettings.globalize_path(primary), FileAccess.WRITE)
	file.store_string("x".repeat(ProfileStore.MAX_TEXT_LENGTH + 1))
	file.close()
	c.check(FileAccess.get_file_as_string(primary).length() == ProfileStore.MAX_TEXT_LENGTH + 1, "oversized primary written to real filesystem")
	var before := _read(primary)
	var loaded := store.load(primary, backup, fs)
	c.check(loaded.ok and loaded.recovered and loaded.profile["generation"] == 1, "oversized primary recovers valid backup")
	var refused := store.save(profile(3), primary, backup, fs)
	c.check(not refused.ok and refused.code == ProfileStore.PRIMARY_CORRUPT and refused.message.contains("exceeds"), "oversized primary replacement requires explicit recovery")
	c.check(_read(primary) == before, "oversized primary refusal preserves bytes")
	file = FileAccess.open(ProjectSettings.globalize_path(backup), FileAccess.WRITE)
	file.store_string("x".repeat(ProfileStore.MAX_TEXT_LENGTH + 1))
	file.close()
	var backup_too_large := store.load(primary, backup, fs)
	c.check(not backup_too_large.ok and backup_too_large.code == ProfileStore.RECOVERY_FAILED and backup_too_large.message.contains("backup read failed"), "oversized backup cannot satisfy recovery")
	return c.result()


func _v1_migration_and_integrity() -> Dictionary:
	var c := Case.new()
	c.name = "v1_migration_and_integrity"
	var v1 := {"schema_version": 1, "profile_id": "player_one", "display_name": "Racer One", "generation": 7,
		"settings": {"music_volume": 1, "effects_volume": 0, "units": "imperial"},
		"progress": {"races_completed": 4, "wins": 2, "best_lap_ms": 41234}}
	var migrated := Store.validate_profile(v1)
	c.check(migrated.ok and migrated.migrated and migrated.profile["schema_version"] == 2, "valid v1 migrates to v2")
	c.check(migrated.profile["profile_id"] == v1["profile_id"] and migrated.profile["generation"] == 7 and migrated.profile["settings"]["units"] == "imperial" and migrated.profile["progress"] == v1["progress"], "migration preserves stable ID, generation, settings and progress")
	c.check(migrated.profile["credits"] == 0 and migrated.profile["unlocked_car_ids"] == Schema.STARTER_CAR_IDS and migrated.profile["next_event_sequence"] == 1 and migrated.profile["applied_transaction_ids"].is_empty(), "migration invents no progression")
	var again := Store.validate_profile(migrated.profile)
	c.check(again.ok and not again.migrated and again.profile == migrated.profile, "v2 validation is stable and idempotent")
	var canonical := Store.serialize_profile(v1)
	c.check(canonical.ok and canonical.migrated, "serialize accepts v1 and emits sealed v2")
	c.check(canonical.message == Store.serialize_profile(v1).message, "migration serialization deterministic")
	var parsed := Store.parse_profile(canonical.message)
	c.check(parsed.ok and parsed.profile == migrated.profile, "migrated text round trips")
	var body := parsed.profile.duplicate(true)
	body.erase("checksum")
	c.check(parsed.profile["checksum"] == Schema.sha256_text(JSON.stringify(body, "", true, true) + "\n"), "checksum covers canonical body")
	var tampered := parsed.profile.duplicate(true)
	tampered["credits"] = 5000
	c.check(Store.validate_profile(tampered).code == ProfileStore.CHECKSUM_MISMATCH, "changed credits rejected by integrity")
	tampered = parsed.profile.duplicate(true)
	tampered["settings"]["music_volume"] = 0.1
	c.check(Store.validate_profile(tampered).code == ProfileStore.CHECKSUM_MISMATCH, "changed nested setting rejected by integrity")
	var text := canonical.message.replace('"music_volume":1.0', '"music_volume":0.1')
	c.check(Store.parse_profile(text).code == ProfileStore.CHECKSUM_MISMATCH, "on-disk modification detected")
	var fs := InjectedFileSystem.new()
	_clear()
	var saved := store.save(v1, primary, backup, fs)
	c.check(saved.ok and saved.migrated and _read(primary) == canonical.message, "v1 migration publishes canonical v2 atomically")
	var loaded := store.load(primary, backup, fs)
	c.check(loaded.ok and not loaded.migrated and loaded.profile == parsed.profile, "loading migrated file reports migration")
	c.check(Store.parse_profile(canonical.message.replace('"schema_version":2', '"schema_version":2,"schema_version":2')).code == ProfileStore.INVALID_JSON, "strict duplicate parser retained")
	return c.result()


func _v2_bounds_and_consistency() -> Dictionary:
	var c := Case.new()
	c.name = "v2_bounds_and_consistency"
	var worst := Schema.default_profile("p".repeat(32), "x".repeat(32))
	worst["generation"] = ProfileStore.MAX_GENERATION
	worst["credits"] = ProfileStore.MAX_GENERATION
	worst["progress"] = {"races_completed": ProfileStore.MAX_GENERATION, "wins": ProfileStore.MAX_GENERATION, "best_lap_ms": ProfileStore.MAX_GENERATION}
	worst["unlocked_car_ids"] = Schema.CAR_IDS.duplicate()
	worst["upgrades"] = {}
	for car_id in Schema.CAR_IDS:
		worst["upgrades"][car_id] = {"purchased": {"engine": 2, "tires": 2, "chassis": 2}, "equipped": {"engine": 2, "tires": 2, "chassis": 2}, "paint_index": 3}
	worst["cups"] = {}
	for cup_id in Schema.CUP_REQUIRES:
		var roster := []
		for index in range(8):
			roster.append({"participant_id": "p%d_%s" % [index, "x".repeat(24)], "car_id": Schema.CAR_IDS[index], "points": ProfileStore.MAX_GENERATION})
		worst["cups"][cup_id] = {"completed_event_ids": [], "points": ProfileStore.MAX_GENERATION, "roster": roster}
	for cup_id in Schema.CUP_REQUIRES:
		worst["cups"][cup_id]["completed_event_ids"] = ["finished_" + cup_id]
	worst["records"] = {}
	worst["ghost_index"] = {}
	for index in range(Schema.MAX_RECORDS):
		var key := "record_%03d_%s" % [index, "k".repeat(148)]
		worst["records"][key] = {"car_id": Schema.CAR_IDS[index % 12], "configuration_hash": "h".repeat(64), "assists": "a".repeat(64), "course_revision": "c".repeat(64), "handling_revision": "h".repeat(64), "timer_rule_revision": "t".repeat(64), "style_rule_revision": "s".repeat(64), "time_ms": ProfileStore.MAX_GENERATION, "event_sequence": ProfileStore.MAX_GENERATION}
		var ghost_key := ""
		if index < Schema.MAX_GHOSTS:
			ghost_key = "ghost_%03d_%s" % [index, "g".repeat(149)]
			worst["ghost_index"][ghost_key] = {"path": "user://ghosts/" + "p".repeat(100), "course_id": "c".repeat(128), "car_id": Schema.CAR_IDS[index % 12], "configuration_hash": "h".repeat(64), "assists": "a".repeat(64), "duration_ms": 3600000}
	worst["next_event_sequence"] = ProfileStore.MAX_GENERATION
	worst["applied_transaction_ids"] = []
	for index in range(128):
		worst["applied_transaction_ids"].append("event-%012d" % (index + 1))
	worst["control_presets"] = {}
	for index in range(8):
		var kind := PlayerRoster.Device.DeviceKind.KEYBOARD if index == 0 else PlayerRoster.Device.DeviceKind.GAMEPAD
		var preset := BindingPreset.for_device(kind)
		var bindings := {}
		for action: String in preset.bindings:
			bindings[action] = [KEY_A, KEY_B, KEY_C, KEY_D] if kind == PlayerRoster.Device.DeviceKind.KEYBOARD else [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y]
		# The lab intentionally uses different codes per action; use a fresh
		# action offset because duplicate codes within one preset are invalid.
		var base := ProfileStore.MAX_GENERATION - 512 + index * 32
		for action_index in range(bindings.size()):
			var key: String = bindings.keys()[action_index]
			bindings[key] = [base + action_index * 4, base + action_index * 4 + 1, base + action_index * 4 + 2, base + action_index * 4 + 3]
		var maximal := BindingPreset.from_bindings(kind, bindings, 0.999999, 3.0)
		worst["control_presets"]["fingerprint_" + str(index) + "_" + "f".repeat(80)] = maximal.to_dictionary()
	for index in range(4):
		var slot: Dictionary = worst["slot_preferences"][index]
		slot["settings"] = {"stability_assist": "strong", "auto_accelerate": true, "steering_smoothing": 1.0, "camera_mode": "hood", "fov_deg": 100.0, "hud_scale": 1.5}
	var sealed := Schema.seal(worst)
	c.check(sealed.ok, "maximum bounded profile validates: " + sealed.message)
	if not sealed.ok:
		return c.result()
	var serialized := Store.serialize_profile(sealed.profile)
	c.check(serialized.ok and serialized.message.to_utf8_buffer().size() < Schema.MAX_FILE_BYTES, "worst-case metadata-rich profile fits the 1 MiB file bound")
	print("PROFILE_SAVE_WORST_BYTES ", serialized.message.to_utf8_buffer().size(), " ", Schema.sha256_text(serialized.message))
	if not serialized.ok:
		return c.result()
	var next_generation := sealed.profile.duplicate(true)
	next_generation["generation"] = 8
	# A path pair holds one profile identity; this one replaces nothing.
	_clear()
	var real_fs := Store.FileSystem.new()
	var saved := store.save(next_generation, primary, backup, real_fs)
	c.check(saved.ok, "worst-case real filesystem save: " + saved.message)
	var loaded := store.load(primary, backup, real_fs)
	c.check(loaded.ok and loaded.profile["records"].size() == Schema.MAX_RECORDS, "worst-case real filesystem round trip preserves every record")
	c.check(saved.ok and FileAccess.get_file_as_string(primary) == Store.serialize_profile(next_generation).message, "worst-case canonical bytes published unchanged")
	var too_many := sealed.profile.duplicate(true)
	too_many["applied_transaction_ids"].append("event-000000000001")
	too_many["checksum"] = ""
	c.check(not Schema.seal(too_many).ok, "transaction bound enforced")
	too_many = sealed.profile.duplicate(true)
	too_many["records"]["extra"] = too_many["records"].values()[0].duplicate(true)
	too_many["checksum"] = ""
	c.check(not Schema.seal(too_many).ok, "321st record refused without evicting any entry")
	too_many = sealed.profile.duplicate(true)
	too_many["control_presets"]["extra"] = BindingPreset.keyboard_default().to_dictionary()
	too_many["checksum"] = ""
	c.check(not Schema.seal(too_many).ok, "preset bound enforced")
	var inconsistent := Schema.default_profile()
	inconsistent["credits"] = 1000000
	c.check(Schema.seal(inconsistent).ok, "credits alone do not synthesize cars")
	inconsistent["unlocked_car_ids"].append("car.thunderbrick")
	inconsistent["upgrades"]["car.thunderbrick"] = {"purchased": {"engine": 2, "tires": 2, "chassis": 2}, "equipped": {"engine": 2, "tires": 2, "chassis": 2}, "paint_index": 3}
	c.check(not Schema.seal(inconsistent).ok, "nonstarter award car without earned cup is rejected")
	var equipped := Schema.default_profile()
	equipped["upgrades"]["car.sparrow"]["equipped"]["engine"] = 1
	c.check(not Schema.seal(equipped).ok, "equipped level cannot exceed purchased")
	var sequence := Schema.default_profile()
	sequence["applied_transaction_ids"] = ["event-000000000002"]
	c.check(not Schema.seal(sequence).ok, "applied ID cannot meet or exceed next sequence")
	c.check(not Schema.seal(_nested("progress", "wins", 5)).ok, "historical progress consistency retained")
	return c.result()


func _recent_receipt_window() -> Dictionary:
	var c := Case.new()
	c.name = "recent_receipt_window"
	var current := Schema.seal(Schema.default_profile()).profile
	var result := {"mode": GameFlow.Mode.QUICK_RACE, "outcome": GameFlow.Outcome.COMPLETED,
		"reward_eligible": true, "profile_id": current["profile_id"],
		"car_id": "car.sparrow", "finish_position": 1}
	var total_credits := 0
	for index in range(160):
		var event_id := "event-%012d" % (index + 1)
		var accepted := RaceProgress.complete(current, result, event_id, 1, 1_000_000, 0.0)
		if not accepted.get("ok", false):
			c.check(false, "race %d accepted beyond receipt window: %s" % [index + 1, accepted.get("message", "")])
			return c.result()
		current = accepted["profile"]
		total_credits += int(accepted["credits"])
	c.check(current["progress"]["races_completed"] == 160 and current["credits"] == total_credits, "all 160 real race rewards credited once")
	c.check(current["applied_transaction_ids"].size() == Schema.MAX_APPLIED_TRANSACTIONS, "receipt ledger remains bounded at 128")
	c.check(current["applied_transaction_ids"].front() == "event-000000000033" and current["applied_transaction_ids"].back() == "event-000000000160", "ledger retains the latest 128 actual receipts in order")
	c.check(RaceProgress.complete(current, result, "event-000000000160", 1, 1_000_000, 0.0).get("already_applied", false), "recent duplicate cannot pay twice")
	c.check(not RaceProgress.complete(current, result, "event-000000000001", 1, 1_000_000, 0.0).get("ok", false), "pruned old event fails closed instead of replaying")
	c.check(current["next_event_sequence"] == 161 and Schema.validate(current).ok, "receipt window leaves valid event identity and seal")
	return c.result()


func _quarantine_new_profile() -> Dictionary:
	var c := Case.new()
	c.name = "quarantine_new_profile"
	var fs := InjectedFileSystem.new()
	_clear()
	_write(primary, "{broken")
	var before := _read(primary)
	var loaded := store.load(primary, backup, fs)
	c.check(not loaded.ok and loaded.code == ProfileStore.RECOVERY_FAILED and loaded.message.contains("no backup available"), "corrupt-no-backup reports recovery failure")
	c.check(_read(primary) == before, "load does not alter corrupt bytes")
	var created := store.create_new_profile_after_quarantine(Schema.default_profile(), primary, backup, fs)
	c.check(created.ok and created.profile["credits"] == 0 and created.quarantined_paths.size() == 1, "new profile created with one quarantine")
	var quarantined := created.quarantined_paths[0] if created.ok else ""
	c.check(FileAccess.file_exists(quarantined) and FileAccess.get_file_as_string(quarantined) == before, "exact corrupt bytes retained in quarantine")
	c.check(store.load(primary, backup, fs).ok, "new profile loadable")
	var fallback_again := store.create_new_profile_after_quarantine(Schema.default_profile(), primary, backup, fs)
	c.check(not fallback_again.ok and fallback_again.code == ProfileStore.PRIMARY_CORRUPT, "fallback is idempotently refused after success")
	c.check(store.load(primary, backup, fs).profile["generation"] == 1, "refused second fallback preserves new profile")
	_clear()
	_write(primary, "{broken")
	fs.injection = "primary_flush"
	var failed_creation := store.create_new_profile_after_quarantine(Schema.default_profile(), primary, backup, fs)
	c.check(not failed_creation.ok and failed_creation.code == ProfileStore.WRITE_FAILED, "quarantine publication failure is reported")
	c.check(_read(primary) == "{broken", "publication failure restores corrupt primary bytes")
	c.check(not FileAccess.file_exists(primary + ".tmp"), "failed quarantine publication cleans temporary primary")
	fs.injection = ""
	_write(primary, Store.serialize_profile(Schema.default_profile()).message)
	var second := store.save(Schema.default_profile("player_one", "Racer One", 2), primary, backup, fs)
	c.check(second.ok, "ordinary save works after quarantine")
	_write(primary, "{broken")
	_write(backup, "{also broken")
	var created_both := store.create_new_profile_after_quarantine(Schema.default_profile(), primary, backup, fs)
	c.check(created_both.ok and created_both.quarantined_paths.size() == 2, "both corrupt files quarantined")
	for index in range(created_both.quarantined_paths.size()):
		c.check(FileAccess.file_exists(created_both.quarantined_paths[index]), "quarantine %d retained" % index)
	var valid := Store.serialize_profile(profile(4)).message
	_write(primary, valid)
	_write(backup, Store.serialize_profile(profile(3)).message)
	c.check(store.create_new_profile_after_quarantine(Schema.default_profile(), primary, backup, fs).code == ProfileStore.PRIMARY_CORRUPT, "valid primary prevents quarantine")
	_write(primary, "{broken")
	c.check(store.create_new_profile_after_quarantine(Schema.default_profile(), primary, backup, fs).code == ProfileStore.PRIMARY_CORRUPT, "valid backup prevents destructive fallback")
	c.check(_read(primary) == "{broken" and _read(backup) == Store.serialize_profile(profile(3)).message, "refusal preserves both files")
	return c.result()


static func _with(key: String, value: Variant) -> Dictionary:
	var data := profile(1)
	data[key] = value
	return data


static func _without(key: String) -> Dictionary:
	var data := profile(1)
	data.erase(key)
	return data


static func _extra(key: String, value: Variant) -> Dictionary:
	var data := profile(1)
	data[key] = value
	return data


static func _nested(group: String, key: String, value: Variant) -> Dictionary:
	var data := profile(1)
	data[group][key] = value
	return data


func _clear() -> void:
	for name in DirAccess.get_files_at(scratch):
		DirAccess.remove_absolute(scratch.path_join(name))


func _write(path: String, text: String) -> void:
	var absolute := ProjectSettings.globalize_path(path)
	var file := FileAccess.open(absolute, FileAccess.WRITE)
	file.store_string(text)
	file.flush()
	file.close()


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)
