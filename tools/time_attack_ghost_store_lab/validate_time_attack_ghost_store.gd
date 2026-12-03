extends SceneTree

const Store := preload("res://src/save/time_attack_ghost_store.gd")
const Ghost := preload("res://src/modes/time_attack_ghost.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	var test_root := OS.get_environment("ROADSTORM_GHOST_STORE_LAB_HOME")
	if test_root.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(test_root + "/"):
		push_error("ghost store lab needs disposable user data from the runner")
		quit(2)
		return
	for argument in OS.get_cmdline_user_args():
		if argument == "--fail-case":
			print("GHOST_STORE_INTENTIONAL_FAILURE")
			quit(3)
			return
		if argument == "--concurrent-save":
			_run_concurrent_save()
			return
		push_error("unknown ghost store argument: " + argument)
		quit(2)
		return
	_run_all()


func _run_concurrent_save() -> void:
	var identity := _identity()
	var captured := Ghost.capture(identity, 240, _transforms(0.0))
	var result := Store.new().save(captured["bytes"], identity)
	var payload := {
		"ok": result.ok,
		"code": result.code,
		"path": result.path,
		"sha256": result.sha256,
	}
	print("GHOST_CONCURRENT " + JSON.stringify(payload))
	quit(0 if result.ok else 1)


func _run_all() -> void:
	_remove_test_tree()
	var identity := _identity()
	var captured := Ghost.capture(identity, 120, _transforms(0.0))
	_check(captured.ok, "fixture ghost captures")
	var valid_bytes: PackedByteArray = captured["bytes"]
	var store := Store.new()

	var saved := store.save(valid_bytes, identity)
	_check(saved.ok, "save publishes verified bytes: " + saved.message)
	if not saved.ok:
		_finish()
		return
	_check(saved.code == Store.CODE_OK, "save reports ok")
	_check(saved.path.begins_with("user://ghosts/") and saved.path.ends_with(".ghost"), "save uses content-addressed user path")
	_check(saved.sha256 == Ghost.content_digest(valid_bytes), "save reports exact content checksum")
	_check(saved.duration_ms == 100, "three samples cover two 20 Hz sample intervals")
	_check(saved.ghost_index.size() == Schema.GHOST_KEYS.size(), "ghost_index entry has exact schema fields")
	_check(FileAccess.file_exists(saved.path), "published blob exists")
	_check(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(saved.path.get_base_dir())), "blob directory exists")

	var profile := Schema.default_profile()
	profile["ghost_index"]["lab-ghost"] = saved.ghost_index
	var sealed := Schema.seal(profile)
	_check(sealed.ok, "returned entry seals in ProfileSchemaV2")

	var loaded := store.load(saved.ghost_index, identity)
	_check(loaded.ok and loaded.bytes == valid_bytes, "load verifies entry and returns exact bytes")
	var by_digest := store.load(saved.sha256, identity)
	_check(by_digest.ok and by_digest.path == saved.path, "load accepts digest-only reference")
	var retry := store.save(valid_bytes, identity)
	_check(retry.ok and retry.path == saved.path, "identical retry reuses immutable blob")
	_check(_artifact_count() == 1, "retry creates no extra blob")

	var wrong_identity := identity.duplicate(true)
	wrong_identity["assists"] = "heavy"
	var wrong := store.load(saved.ghost_index, wrong_identity)
	_check(not wrong.ok and wrong.code == Store.IDENTITY_MISMATCH, "wrong run identity is refused")
	_check(FileAccess.get_file_as_bytes(saved.path) == valid_bytes, "identity refusal preserves blob")

	var other_identity := identity.duplicate(true)
	other_identity["course_id"] = "course.other"
	var other_capture := Ghost.capture(other_identity, 120, _transforms(50.0))
	var other := store.save(other_capture["bytes"], other_identity)
	_check(other.ok and other.path != saved.path, "different content has a different address")
	_check(store.load(saved.sha256, identity).ok, "original blob remains loadable")

	var traversal := store.load("user://roadstorm-profile.json", identity)
	_check(not traversal.ok and traversal.code == Store.INVALID_ARGUMENT, "arbitrary path reference is refused")
	var bad_entry := saved.ghost_index.duplicate(true)
	bad_entry["path"] = "user://ghosts/../roadstorm-profile.json"
	var traversal_entry := store.load(bad_entry, identity)
	_check(not traversal_entry.ok and traversal_entry.code == Store.INVALID_ARGUMENT, "traversal entry path is refused")
	var metadata := saved.ghost_index.duplicate(true)
	metadata["duration_ms"] += 1
	var metadata_result := store.load(metadata, identity)
	_check(not metadata_result.ok and metadata_result.code == Store.ENTRY_MISMATCH, "entry metadata mismatch is refused")

	var corrupt_bytes := valid_bytes.duplicate()
	corrupt_bytes[corrupt_bytes.size() - 1] ^= 0x01
	_write_bytes(saved.path, corrupt_bytes)
	var corrupt := store.load(saved.sha256, identity)
	_check(not corrupt.ok and corrupt.code == Store.BAD_GHOST, "corrupt content checksum is refused")
	var corrupt_retry := store.save(valid_bytes, identity)
	_check(not corrupt_retry.ok and corrupt_retry.code == Store.BAD_GHOST, "mismatched existing blob is never replaced")
	_check(FileAccess.get_file_as_bytes(saved.path) == corrupt_bytes, "corrupt existing bytes are preserved")

	var oversize_digest := "0".repeat(64)
	var oversize_path := "user://ghosts/" + oversize_digest + ".ghost"
	var oversize := PackedByteArray()
	oversize.resize(Ghost.MAX_SERIALIZED_BYTES + 1)
	_write_bytes(oversize_path, oversize)
	var too_large := store.load(oversize_digest, identity)
	_check(not too_large.ok and too_large.code == Store.FILE_TOO_LARGE, "oversize blob is refused before decoding")

	var misplaced_digest := "1".repeat(64)
	var misplaced_path := "user://ghosts/" + misplaced_digest + ".ghost"
	_write_bytes(misplaced_path, valid_bytes)
	var misplaced := store.load(misplaced_digest, identity)
	_check(not misplaced.ok and misplaced.code == Store.CHECKSUM_MISMATCH, "path/content digest mismatch is refused")

	var unreadable_path := other.path
	OS.execute("chmod", ["000", ProjectSettings.globalize_path(unreadable_path)])
	var unreadable := store.load(other.sha256, other_identity)
	OS.execute("chmod", ["600", ProjectSettings.globalize_path(unreadable_path)])
	_check(not unreadable.ok and unreadable.code == Store.READ_FAILED, "unreadable blob is reported explicitly")

	var failure_identity := identity.duplicate(true)
	failure_identity["course_id"] = "course.failure"
	var failure_capture := Ghost.capture(failure_identity, 120, _transforms(75.0))
	var failing_fs := Store.FileSystem.new()
	failing_fs.injected_failure_stage = "before_publish"
	var failing_store := Store.new(failing_fs)
	var failed := failing_store.save(failure_capture["bytes"], failure_identity)
	var expected_failure_path := "user://ghosts/" + str(failure_capture["sha256"]) + ".ghost"
	_check(not failed.ok and failed.code == Store.WRITE_FAILED, "deliberate pre-publication failure is explicit")
	_check(not FileAccess.file_exists(expected_failure_path), "failed staging does not publish a blob")
	_check(_transient_count() == 0, "failed staging cleans its stage and lock")
	failing_fs.injected_failure_stage = ""
	var failure_retry := failing_store.save(failure_capture["bytes"], failure_identity)
	_check(failure_retry.ok, "retry after deliberate failure succeeds")

	var after_identity := identity.duplicate(true)
	after_identity["course_id"] = "course.after_publish"
	var after_capture := Ghost.capture(after_identity, 120, _transforms(100.0))
	var after_fs := Store.FileSystem.new()
	after_fs.injected_failure_stage = "after_publish"
	var after_failure := Store.new(after_fs).save(after_capture["bytes"], after_identity)
	_check(not after_failure.ok and after_failure.code == Store.WRITE_FAILED, "post-publication dependency failure is explicit")
	var after_digest := Ghost.content_digest(after_capture["bytes"])
	var after_path := "user://ghosts/" + after_digest + ".ghost"
	_check(FileAccess.file_exists(after_path), "post-publication failure preserves immutable blob")
	# RaceWorld would publish the entry through ProfileSession only after this
	# point. Simulating that later transaction failing must not remove the blob.
	_check(Store.new().load(after_digest, after_identity).ok, "later profile transaction failure leaves blob usable")
	after_fs.injected_failure_stage = ""
	_check(Store.new(after_fs).save(after_capture["bytes"], after_identity).ok, "post-publication retry verifies and reuses blob")

	var invalid_dependency := Store.new("not a filesystem")
	var dependency_save := invalid_dependency.save(valid_bytes, identity)
	var dependency_load := invalid_dependency.load(saved.sha256, identity)
	_check(not dependency_save.ok and dependency_save.code == Store.INVALID_ARGUMENT, "invalid save dependency is refused")
	_check(not dependency_load.ok and dependency_load.code == Store.INVALID_ARGUMENT, "invalid load dependency is refused")
	_check(_transient_count() == 0, "no staging or lock artifacts remain")
	_finish()


func _finish() -> void:
	print("GHOST_STORE_SUMMARY " + JSON.stringify({"pass": _failures == 0, "checks": _checks, "failures": _failures}))
	quit(0 if _failures == 0 else 1)


func _identity() -> Dictionary:
	return {
		"mode": "time_attack",
		"course_id": "course.lab",
		"course_revision": "revision-1",
		"car_id": "car.sparrow",
		"configuration": "stock",
		"configuration_hash": "a".repeat(64),
		"assists": "standard",
		"handling_revision": "handling-1",
		"engine_revision": "engine-1",
	}


func _transforms(p_offset: float) -> Array:
	return [
		Transform3D(Basis(), Vector3(p_offset, 0.0, 0.0)),
		Transform3D(Basis(), Vector3(p_offset + 1.0, 0.0, 0.0)),
		Transform3D(Basis(), Vector3(p_offset + 2.0, 0.0, 0.0)),
	]


func _write_bytes(p_path: String, p_bytes: PackedByteArray) -> void:
	var file := FileAccess.open(p_path, FileAccess.WRITE)
	if file == null:
		push_error("test could not write " + p_path)
		return
	file.store_buffer(p_bytes)
	file.flush()
	file.close()


func _remove_test_tree() -> void:
	var path := ProjectSettings.globalize_path("user://ghosts")
	if DirAccess.dir_exists_absolute(path):
		DirAccess.remove_absolute(path)


func _artifact_count() -> int:
	var directory := DirAccess.open(ProjectSettings.globalize_path("user://ghosts"))
	if directory == null:
		return 0
	directory.set_include_hidden(true)
	var count := 0
	for name in directory.get_files():
		if name.ends_with(".ghost"):
			count += 1
	return count


func _transient_count() -> int:
	var directory := DirAccess.open(ProjectSettings.globalize_path("user://ghosts"))
	if directory == null:
		return 0
	directory.set_include_hidden(true)
	var count := 0
	for name in directory.get_files():
		if ".stage-" in name:
			count += 1
	for name in directory.get_directories():
		if name.ends_with(".lock"):
			count += 1
	return count


func _check(p_condition: bool, p_label: String) -> void:
	_checks += 1
	if p_condition:
		print("GHOST_STORE_CASE " + JSON.stringify({"pass": true, "case": p_label}))
	else:
		_failures += 1
		print("GHOST_STORE_CASE " + JSON.stringify({"pass": false, "case": p_label}))
