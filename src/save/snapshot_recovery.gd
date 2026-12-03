class_name SnapshotRecovery
## Bounded primary/temp/backup recovery for one profile identity (J40).
##
## The caller must hold ProfileLock's lease for primary_path across recover(),
## promotion and subsequent ProfileStore writes. This component does not create
## or implicitly acquire that lease. No progression is merged or repaired.

const Store = preload("res://src/save/profile_store.gd")
const Lock = preload("res://src/save/profile_lock.gd")
const Schema = preload("res://src/save/profile_schema_v2.gd")
const PRIMARY := "primary"
const TEMP := "temp"
const BACKUP := "backup"
const SLOT_ORDER: Array[String] = [PRIMARY, TEMP, BACKUP]
const OK := "ok"
const NOT_FOUND := "not_found"
const READ_ONLY := "read_only"
const CONFLICT := "conflict"
const IDENTITY_MISMATCH := "identity_mismatch"
const NO_VALID_SNAPSHOT := "no_valid_snapshot"
const PROMOTION_FAILED := "promotion_failed"
const QUARANTINE_FAILED := "quarantine_failed"
const INVALID_ARGUMENT := "invalid_argument"
const LEASE_REQUIRED := "lease_required"
const MARKER_SUFFIX := ".recovery-conflict.json"
const MAX_MARKER_BYTES := 16384

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var profile: Dictionary = {}
	var selected_slot := ""
	var generation := 0
	var writable := false
	var promoted := false
	var read_only := false
	var conflicts: Array[Dictionary] = []
	var slots: Array[Dictionary] = []
	var quarantined_paths: Array[String] = []
	var marker_path := ""

class FileSystem extends Store.FileSystem:
	## Same-directory publication. The selected temp is copied, never consumed
	## before success. Displaced slots must already have byte-exact evidence
	## copies. A valid prior backup is left in place when the primary is invalid.
	## Flush/close and rename are not a cross-platform power-loss guarantee.
	func publish_recovered(primary_path: String, backup_path: String, temp_path: String, new_text: String, old_text: String, injected_failure_stage := "") -> Error:
		var primary_tmp := primary_path + ".publish.tmp"
		var backup_tmp := backup_path + ".publish.tmp"
		_remove_if_present(primary_tmp)
		_remove_if_present(backup_tmp)
		var source := FileAccess.open(temp_path, FileAccess.READ)
		if source == null or source.get_length() > Store.MAX_TEXT_LENGTH:
			if source != null:
				source.close()
			return ERR_CANT_CREATE
		# Read before replacing backup: the selected slot may itself be backup.
		var buffer := source.get_buffer(Store.MAX_TEXT_LENGTH + 1)
		source.close()
		if buffer.size() > Store.MAX_TEXT_LENGTH:
			return ERR_CANT_CREATE
		var source_check := Store.parse_profile(buffer.get_string_from_utf8())
		if not source_check.ok or Store.serialize_profile(source_check.profile).message != new_text:
			return ERR_CANT_CREATE
		if not old_text.is_empty():
			if _write_recovery_temp(backup_tmp, old_text, "backup", injected_failure_stage) != 0:
				return ERR_CANT_CREATE
			if injected_failure_stage == "backup_rename":
				_remove_if_present(backup_tmp)
				return ERR_CANT_CREATE
			if DirAccess.rename_absolute(backup_tmp, backup_path) != 0:
				_remove_if_present(backup_tmp)
				return ERR_CANT_CREATE
		var target := FileAccess.open(primary_tmp, FileAccess.WRITE)
		if target == null:
			return ERR_CANT_CREATE
		target.store_buffer(buffer)
		target.flush()
		var failed := target.get_error() != 0
		target.close()
		if failed:
			_remove_if_present(primary_tmp)
			return ERR_CANT_CREATE
		if injected_failure_stage == "primary_rename":
			_remove_if_present(primary_tmp)
			return ERR_CANT_CREATE
		if DirAccess.rename_absolute(primary_tmp, primary_path) != 0:
			_remove_if_present(primary_tmp)
			return ERR_CANT_CREATE
		return 0

	func _write_recovery_temp(path: String, text: String, prefix: String, injected: String) -> Error:
		if injected == prefix + "_temp_write":
			return ERR_CANT_CREATE
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return ERR_CANT_CREATE
		file.store_string(text)
		file.flush()
		var failed := file.get_error() != 0
		file.close()
		if failed:
			return ERR_CANT_CREATE
		return 0

## expected_profile_id is mandatory. A mismatching valid snapshot is evidence,
## never a profile to adopt. lease must be this primary path's valid Lease.
func recover(primary_path: String, expected_profile_id: String, lease: ProfileLock.Lease, backup_path := "", filesystem: Variant = null, injected_failure_stage := "") -> Result:
	var result := Result.new()
	if not _valid_arguments(primary_path, expected_profile_id, lease):
		result.code = INVALID_ARGUMENT
		result.message = "valid paths, expected profile ID and lease are required"
		return result
	if backup_path.is_empty():
		backup_path = primary_path + ".bak"
	if not lease.is_valid() or lease.identity != expected_profile_id or lease.path != Lock.lock_path_for(primary_path):
		result.code = LEASE_REQUIRED
		result.message = "matching live per-profile lease required"
		return result
	var fs: Variant = filesystem if filesystem != null else FileSystem.new()
	if not (fs is Store.FileSystem):
		result.code = INVALID_ARGUMENT
		result.message = "recovery filesystem must extend ProfileStore.FileSystem"
		return result
	var temp_path := primary_path + ".tmp"
	var paths := {PRIMARY: primary_path, TEMP: temp_path, BACKUP: backup_path}
	var by_generation := {}
	var valid_count := 0
	var mismatches := 0
	for slot in SLOT_ORDER:
		var path: String = paths[slot]
		var read: Dictionary = fs.read_file(path)
		var entry := {"slot": slot, "path": path, "read_code": read["code"], "text": str(read.get("text", "")), "valid": false, "canonical": "", "digest": _text_digest(str(read.get("text", "")))}
		if read["code"] == Store.OK:
			var checked := Store.parse_profile(read["text"])
			entry["parse_code"] = checked.code
			if checked.ok:
				if checked.profile["profile_id"] != expected_profile_id:
					mismatches += 1
					entry["identity"] = checked.profile["profile_id"]
					entry["generation"] = checked.profile["generation"]
				else:
					var canonical := Store.serialize_profile(checked.profile)
					entry["valid"] = true
					entry["canonical"] = canonical.message
					entry["digest"] = Schema.sha256_text(canonical.message)
					entry["profile"] = checked.profile
					entry["generation"] = checked.profile["generation"]
					valid_count += 1
					if not by_generation.has(entry["generation"]):
						by_generation[entry["generation"]] = []
					by_generation[entry["generation"]].append(entry)
		result.slots.append(entry)
	if mismatches > 0:
		result.code = IDENTITY_MISMATCH
		result.message = "valid snapshot profile identity differs from expected %s; all slots retained" % expected_profile_id
		return result
	if valid_count == 0:
		result.code = NOT_FOUND if _all_absent(result.slots) else NO_VALID_SNAPSHOT
		result.message = "no valid snapshot for expected profile identity"
		return result
	var generations := by_generation.keys()
	generations.sort()
	generations.reverse()
	for generation in generations:
		var candidates: Array = by_generation[generation]
		if _distinct_count(candidates) > 1:
			result.conflicts.append(_conflict_record(int(generation), candidates))
	var marker_path := primary_path + MARKER_SUFFIX
	result.marker_path = marker_path
	if not result.conflicts.is_empty():
		var quarantine := _write_conflict_marker(result, expected_profile_id, lease.token)
		if not quarantine.ok:
			result.code = quarantine.code
			result.message = quarantine.message
			return result
		result.code = CONFLICT
		result.message = "conflicting valid generations preserved; read-only until explicit resolution"
		result.read_only = true
		var conflict_generations := {}
		for conflict in result.conflicts:
			conflict_generations[conflict["generation"]] = true
		for generation in generations:
			if conflict_generations.has(generation):
				continue
			var older := _preferred(by_generation[generation])
			result.ok = true
			result.profile = older["profile"]
			result.selected_slot = older["slot"]
			result.generation = older["generation"]
			result.writable = false
			return result
		return result
	var existing_marker := _read_marker(marker_path)
	if not existing_marker.is_empty():
		# An open marker can survive a crash before all evidence copies finish.
		# Never clear it implicitly or expose a winner.
		if existing_marker.get("status") != "resolved":
			result.code = CONFLICT
			result.message = "unresolved conflict marker retained; explicit resolution required"
			return result
		var current := _marker_slots_match(existing_marker, result.slots)
		if not current:
			result.code = CONFLICT
			result.message = "resolved marker no longer matches retained evidence; read-only refusal"
			return result
	var selected: Dictionary = _preferred(by_generation[generations[0]])
	if selected["slot"] == PRIMARY:
		return _usable(result, selected, false)
	var preservation := _preserve_promotion_evidence(result, paths, injected_failure_stage)
	if not preservation["ok"]:
		result.code = QUARANTINE_FAILED
		result.message = preservation["message"]
		return result
	# The active backup must remain the newest valid usable prior generation,
	# not merely the previous primary. Invalid primary bytes never enter it.
	var old_text := _newest_prior_text(selected, paths, result.slots)
	var publication: Error = fs.publish_recovered(primary_path, backup_path, selected["path"], selected["canonical"], old_text, injected_failure_stage)
	if publication != 0:
		result.code = PROMOTION_FAILED
		result.message = "same-directory promotion failed (%s); slots retained" % error_string(publication)
		return result
	if not lease.is_valid():
		result.code = LEASE_REQUIRED
		result.message = "lease lost during publication; do not write"
		return result
	return _usable(result, selected, true)

## Explicit, caller-confirmed choice. No merging or repair. The marker and all
## active slots must still match its recorded evidence. Conflicts other than the
## selected slot are renamed to unique evidence paths, then the marker is removed.
func resolve_conflict(primary_path: String, expected_profile_id: String, generation: int, selected_slot: String, lease: ProfileLock.Lease, backup_path := "", filesystem: Variant = null) -> Result:
	var result := Result.new()
	if selected_slot not in [PRIMARY, TEMP, BACKUP] or not _valid_arguments(primary_path, expected_profile_id, lease):
		result.code = INVALID_ARGUMENT
		return result
	if not lease.is_valid() or lease.path != Lock.lock_path_for(primary_path) or lease.identity != expected_profile_id:
		result.code = LEASE_REQUIRED
		return result
	var fs: Variant = filesystem if filesystem != null else FileSystem.new()
	if not (fs is Store.FileSystem):
		result.code = INVALID_ARGUMENT
		return result
	var marker_path := primary_path + MARKER_SUFFIX
	var marker := _read_marker(marker_path)
	if marker.is_empty() or marker.get("status") != "open" or marker.get("generation") != generation:
		result.code = CONFLICT
		result.message = "no matching open conflict marker"
		return result
	var paths := {PRIMARY: primary_path, TEMP: primary_path + ".tmp", BACKUP: primary_path + ".bak" if backup_path.is_empty() else backup_path}
	var expected: Dictionary = {}
	for conflict in marker.get("conflicts", []):
		if int(conflict.get("generation", -1)) == generation:
			expected = conflict.get("slots", {})
	var selected := {}
	for slot in SLOT_ORDER:
		if not expected.has(slot):
			continue
		var read: Dictionary = fs.read_file(paths[slot])
		var digest := _text_digest(str(read.get("text", "")))
		if not expected.has(slot) or read["code"] != Store.OK or digest != expected[slot]:
			result.code = CONFLICT
			result.message = "conflict evidence changed for %s; refusing resolution" % slot
			return result
		var checked := Store.parse_profile(read["text"])
		if not checked.ok or checked.profile["profile_id"] != expected_profile_id or int(checked.profile["generation"]) != generation:
			result.code = CONFLICT
			result.message = "selected evidence no longer validates"
			return result
		if slot == selected_slot:
			selected = {"slot": slot, "profile": checked.profile, "canonical": Store.serialize_profile(checked.profile).message, "generation": generation, "path": paths[slot]}
	if selected.is_empty():
		result.code = INVALID_ARGUMENT
		return result
	for slot in SLOT_ORDER:
		if slot == selected_slot or not expected.has(slot):
			continue
		var source: String = paths[slot]
		var destination := _evidence_path(source, str(expected[slot]))
		if DirAccess.rename_absolute(source, destination) != 0:
			result.code = QUARANTINE_FAILED
			result.message = "could not preserve conflicting %s; marker retained" % slot
			return result
		result.quarantined_paths.append(destination)
	if selected_slot != PRIMARY:
		var old := ""
		if selected_slot == BACKUP:
			old = Store.serialize_profile(selected["profile"]).message
		var publication: Error = fs.publish_recovered(primary_path, paths[BACKUP], selected["path"], selected["canonical"], old)
		if publication != 0:
			result.code = PROMOTION_FAILED
			result.message = "explicit selection promotion failed; marker and evidence retained"
			return result
	if not lease.is_valid():
		result.code = LEASE_REQUIRED
		return result
	if DirAccess.remove_absolute(marker_path) != 0:
		result.code = QUARANTINE_FAILED
		result.message = "selection published but marker removal failed; read-only until explicit retry"
		return result
	return _usable(result, selected, selected_slot != PRIMARY)

static func _usable(result: Result, selected: Dictionary, promoted: bool) -> Result:
	result.ok = true
	result.code = OK
	result.profile = selected["profile"]
	result.selected_slot = selected["slot"]
	result.generation = selected["generation"]
	result.promoted = promoted
	result.writable = true
	result.message = "selected %s generation %d" % [selected["slot"], selected["generation"]]
	return result

static func _valid_arguments(primary: String, identity: String, lease: ProfileLock.Lease) -> bool:
	return not primary.is_empty() and lease != null and RegEx.create_from_string(Store.ID_PATTERN).search(identity) != null

static func _all_absent(slots: Array) -> bool:
	for entry in slots:
		if entry["read_code"] != Store.NOT_FOUND:
			return false
	return true

static func _slot_entry(path: String, slots: Array) -> Dictionary:
	for entry in slots:
		if entry["path"] == path:
			return entry
	return {}

static func _newest_prior_text(selected: Dictionary, paths: Dictionary, slots: Array) -> String:
	var newest: Dictionary = {}
	for slot in [PRIMARY, BACKUP]:
		var entry: Dictionary = _slot_entry(paths[slot], slots)
		if not entry.get("valid", false) or slot == selected["slot"] or int(entry["generation"]) >= int(selected["generation"]):
			continue
		if newest.is_empty() or int(entry["generation"]) > int(newest["generation"]):
			newest = entry
	return "" if newest.is_empty() else newest["canonical"]

## Preserve every displaced active byte before publication can replace it.
## Absence needs no copy. Unreadable/oversized evidence cannot be inspected
## within the store bound, so promotion refuses rather than risk losing it.
static func _preserve_promotion_evidence(result: Result, paths: Dictionary, injected: String) -> Dictionary:
	for slot in [PRIMARY, BACKUP]:
		var entry: Dictionary = _slot_entry(paths[slot], result.slots)
		if entry["read_code"] == Store.NOT_FOUND:
			continue
		if entry["read_code"] != Store.OK:
			return {"ok": false, "message": "cannot preserve %s evidence (%s); promotion refused" % [slot, entry["read_code"]]}
		var destination := _quarantine_bytes(paths[slot], injected)
		if destination.is_empty():
			return {"ok": false, "message": "could not preserve %s bytes; promotion refused and active slots retained" % slot}
		result.quarantined_paths.append(destination)
	return {"ok": true}

## Raw bytes, not decoded text or canonical JSON, are the retained evidence.
## Matching final files are reused on retry. Complete private temps can finish
## an interrupted rename; partial/mismatched files are never deleted.
static func _quarantine_bytes(source: String, injected: String) -> String:
	if not FileAccess.file_exists(source):
		return ""
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null or file.get_length() > Store.MAX_TEXT_LENGTH:
		if file != null:
			file.close()
		return ""
	var bytes := file.get_buffer(Store.MAX_TEXT_LENGTH + 1)
	var read_error := file.get_error()
	file.close()
	if (read_error != 0 and read_error != ERR_FILE_EOF) or bytes.size() > Store.MAX_TEXT_LENGTH:
		return ""
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty():
		hash.update(bytes)
	var digest := hash.finish().hex_encode()
	var candidate := _evidence_path(source, digest, ".recovery-")
	var index := 1
	while index <= 1024:
		var temporary := candidate + ".tmp"
		if FileAccess.file_exists(candidate):
			if _file_has_bytes(candidate, bytes):
				return candidate
			candidate = source + ".recovery-" + digest.substr(0, 16) + "-" + str(index)
			index += 1
			continue
		if FileAccess.file_exists(temporary):
			if not _file_has_bytes(temporary, bytes):
				candidate = source + ".recovery-" + digest.substr(0, 16) + "-" + str(index)
				index += 1
				continue
		else:
			if injected == "quarantine_temp_write":
				return ""
			var target := FileAccess.open(temporary, FileAccess.WRITE)
			if target == null:
				return ""
			target.store_buffer(bytes)
			target.flush()
			var failed := target.get_error() != 0
			target.close()
			if failed:
				return ""
		if injected == "quarantine_rename":
			return ""
		if DirAccess.rename_absolute(temporary, candidate) == 0:
			return candidate
		candidate = source + ".recovery-" + digest.substr(0, 16) + "-" + str(index)
		index += 1
	return ""

static func _file_has_bytes(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() != bytes.size():
		if file != null:
			file.close()
		return false
	var observed := file.get_buffer(bytes.size())
	var read_error := file.get_error()
	file.close()
	return (read_error == 0 or read_error == ERR_FILE_EOF) and observed == bytes

static func _distinct_count(candidates: Array) -> int:
	var seen := {}
	for entry in candidates:
		seen[entry["digest"]] = true
	return seen.size()

static func _preferred(candidates: Array) -> Dictionary:
	for slot in SLOT_ORDER:
		for entry in candidates:
			if entry["slot"] == slot:
				return entry
	return candidates[0]

static func _conflict_record(generation: int, candidates: Array) -> Dictionary:
	var slots := {}
	for entry in candidates:
		slots[entry["slot"]] = entry["digest"]
	return {"generation": generation, "slots": slots, "payload_digests": candidates.map(func(entry): return entry["digest"])}

static func _write_conflict_marker(result: Result, identity: String, token: String) -> Dictionary:
	var record := {"version": 1, "status": "open", "profile_id": identity, "owner_token": token, "generation": result.conflicts[0]["generation"], "conflicts": result.conflicts, "message": "read-only until explicit resolve_conflict"}
	var path := result.marker_path
	if FileAccess.file_exists(path):
		var old := _read_marker(path)
		if old.is_empty() or old.get("status") != "open" or old.get("profile_id") != identity or not _same_conflicts(old.get("conflicts", []), record["conflicts"]):
			return {"ok": false, "code": QUARANTINE_FAILED, "message": "existing conflict marker cannot be replaced"}
		# Finish evidence copies interrupted after marker creation.
	if not FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return {"ok": false, "code": QUARANTINE_FAILED, "message": "could not create fail-closed conflict marker"}
		file.store_string(JSON.stringify(record, "\t") + "\n")
		file.flush()
		var failed := file.get_error() != 0
		file.close()
		if failed:
			return {"ok": false, "code": QUARANTINE_FAILED, "message": "could not flush conflict marker"}
	# Preserve complete copies before doing anything else. Unique destinations
	# make interruption/re-execution safe; originals remain active evidence.
	var copy_failed := false
	for conflict in result.conflicts:
		for entry in result.slots:
			if entry["valid"] and int(entry["generation"]) == int(conflict["generation"]):
				var destination := _copy_evidence(entry["path"], entry["digest"], entry["canonical"])
				if destination.is_empty():
					copy_failed = true
					continue
				result.quarantined_paths.append(destination)
	if copy_failed:
		return {"ok": false, "code": QUARANTINE_FAILED, "message": "conflict evidence copy failed; marker retained"}
	return {"ok": true}

static func _same_conflicts(left: Array, right: Array) -> bool:
	if left.size() != right.size():
		return false
	for index in range(left.size()):
		if int(left[index].get("generation", -1)) != int(right[index].get("generation", -2)):
			return false
		if JSON.stringify(left[index].get("slots", {})) != JSON.stringify(right[index].get("slots", {})):
			return false
	return true

static func _text_digest(text: String) -> String:
	return "" if text.is_empty() else Schema.sha256_text(text)

static func _copy_evidence(source: String, digest: String, canonical: String) -> String:
	var base := source + ".conflict-" + digest.substr(0, 16)
	var candidate := base
	var index := 1
	while FileAccess.file_exists(candidate):
		var existing := FileAccess.open(candidate, FileAccess.READ)
		if existing == null:
			return ""
		var text := existing.get_as_text()
		existing.close()
		if text == canonical:
			return candidate
		if index >= 1024:
			return ""
		candidate = base + "-" + str(index)
		index += 1
	var file := FileAccess.open(candidate, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(canonical)
	file.flush()
	var failed := file.get_error() != 0
	file.close()
	return "" if failed else candidate

static func _evidence_path(source: String, digest: String, prefix := ".conflict-") -> String:
	var base := source + prefix + digest.substr(0, 16)
	var candidate := base
	var index := 1
	while FileAccess.file_exists(candidate):
		candidate = base + "-" + str(index)
		index += 1
	return candidate

static func _read_marker(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_MARKER_BYTES:
		if file != null:
			file.close()
		return {"status": "invalid"}
	var text := file.get_as_text()
	file.close()
	var parser := JSON.new()
	if parser.parse(text) != 0:
		return {"status": "invalid"}
	var parsed: Variant = parser.data
	if not parsed is Dictionary:
		return {"status": "invalid"}
	return parsed

static func _marker_slots_match(marker: Dictionary, slots: Array) -> bool:
	for conflict in marker.get("conflicts", []):
		var expected: Dictionary = conflict.get("slots", {})
		for entry in slots:
			if expected.has(entry["slot"]) and entry.get("digest", "") != expected[entry["slot"]]:
				return false
	return true
