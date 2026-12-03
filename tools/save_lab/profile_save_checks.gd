class_name ProfileSaveChecks
extends RefCounted
## Real-file and seam tests for the bounded M5.3 profile store.

const Store = preload("res://src/save/profile_store.gd")
const ROOT := "res://work/agents/aa2a0af8-4925-4be1-8339-4cb5739e260b/save-lab-scratch"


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
	return {
		"schema_version": 1,
		"profile_id": id,
		"display_name": "Racer One",
		"generation": generation,
		"settings": {"music_volume": 0.75, "effects_volume": 0.5, "units": "metric"},
		"progress": {"races_completed": 4, "wins": 2, "best_lap_ms": 41234},
	}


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
	c.check(bytes.to_utf8_buffer().size() == 222 and hash.finish().hex_encode() == "346dcb224e46b01faa93683b81f5608672a0dd8354db9592fefab70556bd7048", "real canonical primary has expected byte length and SHA-256")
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
	var expected := '{"display_name":"Racer One","generation":1,"profile_id":"player_one","progress":{"best_lap_ms":41234,"races_completed":4,"wins":2},"schema_version":1,"settings":{"effects_volume":0.5,"music_volume":0.75,"units":"metric"}}\n'
	c.check(canonical.message == expected, "scrambled input uses sorted keys at every depth")
	c.check(Store.parse_profile(expected).profile == profile(1), "scrambled canonical form parses to the same profile")
	var integer_zero := store.validate_profile(_nested("settings", "music_volume", 0))
	c.check(integer_zero.ok and integer_zero.profile["settings"]["music_volume"] is float and integer_zero.profile["settings"]["music_volume"] == 0.0, "integer volume 0 accepted and normalized to float")
	var integer_one := store.validate_profile(_nested("settings", "effects_volume", 1))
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
	var unsupported := _with("schema_version", 2)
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
	var duplicate := text.replace('"schema_version":1', '"schema_version":1,"schema_version":1')
	c.check(Store.parse_profile(duplicate).code == ProfileStore.INVALID_JSON, "duplicate top-level member refused")
	var nested_duplicate := text.replace('"units":"metric"', '"units":"metric","units":"metric"')
	c.check(Store.parse_profile(nested_duplicate).code == ProfileStore.INVALID_JSON, "duplicate nested member refused")
	var huge_exponent := text.replace('"music_volume":0.75', '"music_volume":1e999')
	c.check(Store.parse_profile(huge_exponent).code == ProfileStore.INVALID_JSON, "overflowing nonfinite number refused")
	var version := text.replace('"schema_version":1', '"schema_version":9')
	c.check(Store.parse_profile(version).code == ProfileStore.UNSUPPORTED_VERSION, "unsupported on-disk version refused")
	var over_limit := text.replace('"display_name":"Racer One"', '"display_name":"' + "x".repeat(65536) + '"')
	c.check(Store.parse_profile(over_limit).code == ProfileStore.INVALID_JSON, "text size bound enforced")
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
