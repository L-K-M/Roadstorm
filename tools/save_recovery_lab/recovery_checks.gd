class_name SaveRecoveryChecks
extends RefCounted
## Real-filesystem J40 acceptance checks. No mocks for publication or locks.

const Recovery = preload("res://src/save/snapshot_recovery.gd")
const Lock = preload("res://src/save/profile_lock.gd")
const Store = preload("res://src/save/profile_store.gd")
const Schema = preload("res://src/save/profile_schema_v2.gd")
const ID := "player_one"

class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var rows: Array = []
	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

var scratch := ""
var serial := 0
var cases: Array[Case] = []
var current: Case

func run_all(intentional_failure := false) -> Dictionary:
	scratch = ProjectSettings.globalize_path("res://../j40-scratch")
	_remove_tree(scratch)
	DirAccess.make_dir_recursive_absolute(scratch)
	_run("generation_table", _generation_table)
	_run("invalid_and_bounded_slots", _invalid_and_bounded_slots)
	_run("conflict_read_only_and_explicit_resolution", _conflict_read_only_and_explicit_resolution)
	_run("conflict_without_older_and_lower_conflict", _conflict_without_older_and_lower_conflict)
	_run("identity_and_marker_refusals", _identity_and_marker_refusals)
	_run("promotion_failure_retry", _promotion_failure_retry)
	_run("promotion_preserves_displaced_evidence", _promotion_preserves_displaced_evidence)
	_run("promotion_preservation_failures", _promotion_preservation_failures)
	_run("lock_contention_release_and_identity", _lock_contention_release_and_identity)
	_run("stale_verdicts_and_reclaim", _stale_verdicts_and_reclaim)
	_run("lock_invalid_records_and_process_probe", _lock_invalid_records_and_process_probe)
	_run("lease_guard_and_observed_slots", _lease_guard_and_observed_slots)
	_run("explicit_primary_and_backup_resolution", _explicit_primary_and_backup_resolution)
	_run("stale_reclaim_races", _stale_reclaim_races)
	_run("backup_selected_promotion_interruption", _backup_selected_promotion_interruption)
	_run("conflict_resolution_interruption", _conflict_resolution_interruption)
	_run("retry_marker_and_older_primary", _retry_marker_and_older_primary)
	var total := 0
	var failures := 0
	var failure_names: Array[String] = []
	for entry in cases:
		total += entry.checks
		failures += entry.failures.size()
		if not entry.failures.is_empty():
			failure_names.append(entry.name)
		print("SAVE_RECOVERY_CASE ", JSON.stringify({"name": entry.name, "checks": entry.checks, "failed": entry.failures.size(), "failures": entry.failures, "rows": entry.rows}))
	if intentional_failure:
		current = Case.new()
		current.name = "deliberate_failure"
		_conflict_read_only_and_explicit_resolution()
		current.check(false, "deliberate nonzero fail probe")
		print("SAVE_RECOVERY_CASE ", JSON.stringify({"name": current.name, "checks": current.checks, "failed": current.failures.size(), "deliberate": true}))
		failures += 1
	var summary := {"cases": cases.size() + (1 if intentional_failure else 0), "checks": total + (1 if intentional_failure else 0), "failed": failures, "failure_cases": failure_names, "pass": failures == 0}
	print("SAVE_RECOVERY_SUMMARY ", JSON.stringify(summary))
	_remove_tree(scratch)
	return summary

func _run(name: String, method: Callable) -> void:
	current = Case.new()
	current.name = name
	serial += 1
	method.call()
	cases.append(current)

func _generation_table() -> void:
	var rows := [
		["primary_newest", _profile(3), _profile(2), _profile(1), 3, "primary", false],
		["complete_newer_temp", _profile(1), _profile(3), _profile(2), 3, "temp", true],
		["newer_backup", _profile(2), "{bad", _profile(4), 4, "backup", true],
		["identical_all_primary_tie", _profile(4), _profile(4), _profile(4), 4, "primary", false],
		["identical_temp_backup_tie", _profile(2), _profile(5), _profile(5), 5, "temp", true],
		["invalid_primary_older_backup", "{bad", _profile(3), _profile(1), 3, "temp", true],
		["absent_primary_newer_temp", null, _profile(6), _profile(5), 6, "temp", true],
		["all_invalid_except_backup", "{bad", "{\"x\":1}", _profile(2), 2, "backup", true],
	]
	var row_results := []
	for row in rows:
		var folder := _folder("table-" + row[0])
		var primary := folder.path_join("profile.json")
		var backup := primary + ".bak"
		var lease := _acquire(primary)
		_write_slot(primary, row[1])
		_write_slot(primary + ".tmp", row[2])
		_write_slot(backup, row[3])
		var result := Recovery.new().recover(primary, ID, lease, backup)
		current.check(result.ok and result.writable, row[0] + " usable writable")
		current.check(result.generation == row[4], row[0] + " exact generation")
		current.check(result.selected_slot == row[5], row[0] + " exact selected slot")
		current.check(result.promoted == row[6], row[0] + " exact promotion result")
		current.check(result.code == Recovery.OK, row[0] + " exact code")
		current.check(result.profile.get("generation") == row[4], row[0] + " exact profile generation")
		if row[6]:
			current.check(_read(primary) == Store.serialize_profile(result.profile).message, row[0] + " exact canonical primary publication")
		if row[0] == "complete_newer_temp":
			current.check(_read(backup) == row[3], "newer temp keeps newer valid prior backup active")
		row_results.append({"row": row[0], "generation": result.generation, "slot": result.selected_slot, "promoted": result.promoted, "code": result.code})
		lease.release()
	current.rows = row_results

func _invalid_and_bounded_slots() -> void:
	var folder := _folder("bounded")
	var primary := folder.path_join("profile.json")
	var backup := primary + ".bak"
	var lease := _acquire(primary)
	var oversized := "x".repeat(Store.MAX_TEXT_LENGTH + 1)
	_write(primary + ".tmp", oversized)
	_write(primary, _profile(2))
	_write(backup, _profile(1))
	var result := Recovery.new().recover(primary, ID, lease, backup)
	current.check(result.ok and result.generation == 2 and result.selected_slot == "primary", "oversized temp ignored, exact older primary")
	current.check(result.slots[1]["read_code"] == Store.FILE_TOO_LARGE, "oversized temp uses bounded store read code")
	_write(primary, "{bad")
	_write(primary + ".tmp", oversized)
	_write(backup, oversized)
	result = Recovery.new().recover(primary, ID, lease, backup)
	current.check(not result.ok and result.code == Recovery.NO_VALID_SNAPSHOT, "all invalid/too-large slots fail closed")
	current.check(_read(primary) == "{bad" and _read(primary + ".tmp") == oversized, "invalid evidence retained byte-for-byte")
	lease.release()
	var empty := _folder("empty").path_join("profile.json")
	var empty_lease := _acquire(empty)
	result = Recovery.new().recover(empty, ID, empty_lease)
	current.check(not result.ok and result.code == Recovery.NOT_FOUND, "all absent slots exact not_found")
	empty_lease.release()

func _conflict_read_only_and_explicit_resolution() -> void:
	var folder := _folder("conflict")
	var primary := folder.path_join("profile.json")
	var backup := primary + ".bak"
	var lease := _acquire(primary)
	var a := _profile(5, 100)
	var b := _profile(5, 200)
	_write(primary, a)
	_write(primary + ".tmp", b)
	_write(backup, _profile(3, 30))
	var recovery := Recovery.new()
	var result := recovery.recover(primary, ID, lease, backup)
	current.check(result.ok and not result.writable and result.read_only, "conflict exposes read-only state")
	current.check(result.code == Recovery.CONFLICT and result.generation == 3, "conflict exact code and older generation")
	current.check(result.profile["credits"] == 30 and result.selected_slot == "backup", "conflict never chooses conflicting credits/unlocks")
	current.check(result.conflicts.size() == 1 and result.conflicts[0]["generation"] == 5, "exact conflict generation")
	current.check(FileAccess.file_exists(primary + Recovery.MARKER_SUFFIX), "open conflict marker persisted")
	current.check(result.quarantined_paths.size() == 2, "both conflicting candidates preserved")
	current.check(_read(primary) == a and _read(primary + ".tmp") == b, "conflict originals not silently replaced")
	var rerun := recovery.recover(primary, ID, lease, backup)
	current.check(rerun.read_only and rerun.generation == 3 and not rerun.writable, "rerun cannot clear read-only")
	current.check(rerun.quarantined_paths.size() == 2, "rerun reuses bounded conflict evidence")
	var wrong_generation := recovery.resolve_conflict(primary, ID, 4, "temp", lease, backup)
	current.check(not wrong_generation.ok and wrong_generation.code == Recovery.CONFLICT, "wrong generation cannot resolve")
	var resolved := recovery.resolve_conflict(primary, ID, 5, "temp", lease, backup)
	current.check(resolved.ok and resolved.generation == 5 and resolved.profile["credits"] == 200, "explicit selected candidate only")
	current.check(resolved.quarantined_paths.size() == 1 and not FileAccess.file_exists(primary + Recovery.MARKER_SUFFIX), "explicit resolution moves evidence then clears marker")
	current.check(_read(primary) == b, "explicit winner published")
	var after := recovery.recover(primary, ID, lease, backup)
	current.check(after.ok and after.writable and after.generation == 5, "resolved state returns to writable")
	lease.release()

func _conflict_without_older_and_lower_conflict() -> void:
	var folder := _folder("conflict-no-older")
	var primary := folder.path_join("profile.json")
	var lease := _acquire(primary)
	_write(primary, _profile(5, 100))
	_write(primary + ".tmp", _profile(5, 200))
	var result := Recovery.new().recover(primary, ID, lease)
	current.check(not result.ok and result.code == Recovery.CONFLICT and not result.writable, "conflict without older has no usable winner")
	current.check(result.generation == 0 and result.profile.is_empty(), "no fabricated profile at conflict")
	lease.release()
	var lower := _folder("lower-conflict").path_join("profile.json")
	lease = _acquire(lower)
	_write(lower, _profile(6))
	_write(lower + ".tmp", _profile(4, 1))
	_write(lower + ".bak", _profile(4, 2))
	result = Recovery.new().recover(lower, ID, lease)
	current.check(result.ok and result.read_only and result.generation == 6, "lower conflict still fail-closed with highest unambiguous state")
	current.check(not result.promoted and _read(lower) == _profile(6), "lower conflict does not promote")
	lease.release()

func _identity_and_marker_refusals() -> void:
	var folder := _folder("identity").path_join("profile.json")
	var lease := _acquire(folder)
	_write(folder, _profile(2))
	_write(folder + ".tmp", _profile_for("player_two", 3))
	var result := Recovery.new().recover(folder, ID, lease)
	current.check(not result.ok and result.code == Recovery.IDENTITY_MISMATCH, "identity mismatch exact refusal")
	current.check(result.profile.is_empty() and _read(folder + ".tmp").contains("player_two"), "identity evidence retained and not adopted")
	lease.release()
	var marker := _folder("marker").path_join("profile.json")
	lease = _acquire(marker)
	_write(marker, _profile(7))
	_write(marker + Recovery.MARKER_SUFFIX, "{\"version\":1,\"status\":\"open\"}")
	result = Recovery.new().recover(marker, ID, lease)
	current.check(not result.ok and result.code == Recovery.CONFLICT and not result.writable, "open marker without complete current evidence fails closed")
	_write(marker + Recovery.MARKER_SUFFIX, "not-json")
	result = Recovery.new().recover(marker, ID, lease)
	current.check(not result.ok and result.code == Recovery.CONFLICT, "malformed marker fails closed")
	lease.release()

func _promotion_failure_retry() -> void:
	var primary := _folder("promotion-failure").path_join("profile.json")
	var backup := primary + ".bak"
	var lease := _acquire(primary)
	var old := _profile(1)
	var newer := _profile(3)
	_write(primary, old)
	_write(backup, _profile(0.5) if false else "")
	_write(primary + ".tmp", newer)
	var result := Recovery.new().recover(primary, ID, lease, backup, null, "primary_rename")
	current.check(not result.ok and result.code == Recovery.PROMOTION_FAILED, "deliberate publication failure exact code")
	current.check(_read(primary) == old and _read(primary + ".tmp") == newer, "failed promotion preserves both slots")
	current.check(not FileAccess.file_exists(primary + ".publish.tmp"), "failed publication cleans its private temp")
	result = Recovery.new().recover(primary, ID, lease, backup)
	current.check(result.ok and result.generation == 3 and result.promoted, "retry promotes complete newer temp")
	current.check(_read(primary) == newer and _read(backup) == old, "retry backup is exact previous primary")
	lease.release()

func _promotion_preserves_displaced_evidence() -> void:
	var recovery := Recovery.new()
	var raw_primary := _folder("preserve-raw-invalid").path_join("profile.json")
	var raw_backup := raw_primary + ".bak"
	var raw_lease := _acquire(raw_primary)
	var raw_bytes := PackedByteArray([0x50, 0x52, 0x49, 0x4d, 0xff, 0x00, 0x0a])
	_write_bytes(raw_primary, raw_bytes)
	_write(raw_primary + ".tmp", _profile(2))
	_write(raw_backup, _profile(1))
	var raw_result := recovery.recover(raw_primary, ID, raw_lease, raw_backup)
	current.check(raw_result.ok and raw_result.promoted, "raw non-UTF8 primary can be quarantined")
	current.check(_retained_raw_bytes(raw_result.quarantined_paths, raw_bytes), "raw invalid bytes retained without decoding")
	raw_lease.release()

	var primary := _folder("preserve-invalid-primary").path_join("profile.json")
	var backup := primary + ".bak"
	var lease := _acquire(primary)
	var corrupt: String = "PRIMARY-CORRUPT-EVIDENCE\n" + String.chr(0) + String.chr(255)
	var older := _profile(1, 10)
	_write(primary, corrupt)
	_write(primary + ".tmp", _profile(2, 20))
	_write(backup, older)
	var result := recovery.recover(primary, ID, lease, backup)
	current.check(result.ok and result.promoted and result.generation == 2, "invalid primary promotes newer temp")
	current.check(_read(primary) == _profile(2, 20), "newer temp replaces invalid primary")
	current.check(_read(backup) == older, "valid prior backup is not replaced by corrupt primary")
	current.check(_retained_bytes(result.quarantined_paths, corrupt), "invalid primary retained byte-exactly")
	current.check(_retained_bytes(result.quarantined_paths, older), "displaced valid backup retained byte-exactly")
	var retry := recovery.recover(primary, ID, lease, backup)
	current.check(retry.ok and not retry.promoted and retry.generation == 2, "same live lease accepts completed promotion")
	current.check(_read(primary) == _profile(2, 20) and _read(backup) == older, "same-lease retry retains published state")
	lease.release()

	primary = _folder("preserve-valid-primary").path_join("profile.json")
	backup = primary + ".bak"
	lease = _acquire(primary)
	var previous := _profile(2, 20)
	var superseded := _profile(1, 10)
	_write(primary, previous)
	_write(primary + ".tmp", _profile(3, 30))
	_write(backup, superseded)
	result = recovery.recover(primary, ID, lease, backup)
	current.check(result.ok and result.promoted and result.generation == 3, "valid primary promotes newer temp")
	current.check(_read(primary) == _profile(3, 30), "newest valid temp is primary")
	current.check(_read(backup) == previous, "newest valid prior generation remains active backup")
	current.check(_retained_bytes(result.quarantined_paths, previous), "displaced valid primary retained")
	current.check(_retained_bytes(result.quarantined_paths, superseded), "overwritten older backup retained")
	lease.release()

	primary = _folder("preserve-newest-prior-backup").path_join("profile.json")
	backup = primary + ".bak"
	lease = _acquire(primary)
	var middle := _profile(3, 30)
	_write(primary, _profile(2, 20))
	_write(primary + ".tmp", _profile(4, 40))
	_write(backup, middle)
	result = recovery.recover(primary, ID, lease, backup)
	current.check(result.ok and result.promoted and result.generation == 4, "temp newer than both prior slots promotes")
	current.check(_read(backup) == middle, "newest valid prior backup is not regressed to older primary")
	current.check(_retained_bytes(result.quarantined_paths, middle) and _retained_bytes(result.quarantined_paths, _profile(2, 20)), "both displaced prior generations remain retained")
	lease.release()

	primary = _folder("preserve-publication-retry").path_join("profile.json")
	backup = primary + ".bak"
	lease = _acquire(primary)
	_write(primary, corrupt)
	_write(primary + ".tmp", _profile(4, 40))
	_write(backup, older)
	result = recovery.recover(primary, ID, lease, backup, null, "primary_rename")
	current.check(not result.ok and result.code == Recovery.PROMOTION_FAILED, "preserved publication failure exact result")
	current.check(_read(primary) == corrupt and _read(primary + ".tmp") == _profile(4, 40), "publication failure retains originals")
	current.check(_retained_bytes(result.quarantined_paths, corrupt) and _retained_bytes(result.quarantined_paths, older), "publication failure retains displaced evidence")
	result = recovery.recover(primary, ID, lease, backup)
	current.check(result.ok and result.promoted and _read(primary) == _profile(4, 40), "publication retry succeeds")
	current.check(_read(backup) == older and _retained_bytes(result.quarantined_paths, corrupt), "retry retains valid backup and corrupt evidence")
	lease.release()

func _promotion_preservation_failures() -> void:
	for stage in ["quarantine_temp_write", "quarantine_rename"]:
		var primary := _folder("preserve-fail-" + stage).path_join("profile.json")
		var backup := primary + ".bak"
		var lease := _acquire(primary)
		var corrupt: String = "CORRUPT-" + str(stage)
		_write(primary, corrupt)
		_write(primary + ".tmp", _profile(2))
		_write(backup, _profile(1))
		var result := Recovery.new().recover(primary, ID, lease, backup, null, stage)
		current.check(not result.ok and result.code == Recovery.QUARANTINE_FAILED, stage + " exact failure result")
		current.check(_read(primary) == corrupt and _read(primary + ".tmp") == _profile(2) and _read(backup) == _profile(1), stage + " leaves all active evidence unchanged")
		if stage == "quarantine_rename":
			var pending: Array[String] = []
			for path in DirAccess.get_files_at(primary.get_base_dir()):
				if path.begins_with("profile.json.recovery-") and path.ends_with(".tmp"):
					pending.append(primary.get_base_dir().path_join(path))
			current.check(_retained_raw_bytes(pending, corrupt.to_utf8_buffer()), "interrupted quarantine rename retains complete pending bytes")
		result = Recovery.new().recover(primary, ID, lease, backup)
		current.check(result.ok and result.promoted and _retained_bytes(result.quarantined_paths, corrupt), stage + " retry preserves and promotes")
		lease.release()
	var primary := _folder("preserve-oversized").path_join("profile.json")
	var backup := primary + ".bak"
	var lease := _acquire(primary)
	var oversized := "x".repeat(Store.MAX_TEXT_LENGTH + 1)
	_write(primary, oversized)
	_write(primary + ".tmp", _profile(2))
	_write(backup, _profile(1))
	var result := Recovery.new().recover(primary, ID, lease, backup)
	current.check(not result.ok and result.code == Recovery.QUARANTINE_FAILED, "oversized displaced primary fails closed")
	current.check(_read(primary) == oversized and _read(backup) == _profile(1), "oversized evidence is not replaced")
	lease.release()

	primary = _folder("preserve-unreadable").path_join("profile.json")
	backup = primary + ".bak"
	lease = _acquire(primary)
	_write(primary, "{bad")
	_write(primary + ".tmp", _profile(2))
	_write(backup, _profile(1))
	var unreadable := _UnreadableBackup.new()
	result = Recovery.new().recover(primary, ID, lease, backup, unreadable)
	current.check(not result.ok and result.code == Recovery.SLOT_UNREADABLE and result.read_only, "unreadable displaced backup fails closed")
	current.check(_read(primary) == "{bad" and _read(backup) == _profile(1), "unreadable backup evidence is not replaced")
	lease.release()

	primary = _folder("preserve-unresolved-evidence").path_join("profile.json")
	backup = primary + ".bak"
	lease = _acquire(primary)
	var corrupt := "UNRESOLVED-EVIDENCE"
	var digest := Schema.sha256_text(corrupt)
	var evidence_base := primary + ".recovery-" + digest.substr(0, 16)
	_write(evidence_base, "pre-existing different evidence")
	_write(evidence_base + ".tmp", "partial pending evidence")
	_write(primary, corrupt)
	_write(primary + ".tmp", _profile(2))
	_write(backup, _profile(1))
	result = Recovery.new().recover(primary, ID, lease, backup)
	current.check(result.ok and result.promoted, "promotion succeeds beside unresolved evidence")
	current.check(_read(evidence_base) == "pre-existing different evidence", "different existing evidence is never overwritten")
	current.check(_read(evidence_base + ".tmp") == "partial pending evidence", "partial pending evidence is never deleted")
	current.check(_retained_bytes(result.quarantined_paths, corrupt), "new unique evidence path retains exact primary")
	current.check(evidence_base not in result.quarantined_paths, "unresolved destination is not reported as preserved source")
	lease.release()

class _UnreadableBackup extends Recovery.FileSystem:
	func read_file(path: String) -> Dictionary:
		if path.ends_with(".bak"):
			return {"code": Store.READ_FAILED, "text": ""}
		return super.read_file(path)

func _retained_bytes(paths: Array[String], expected: String) -> bool:
	return _retained_raw_bytes(paths, expected.to_utf8_buffer())

func _retained_raw_bytes(paths: Array[String], bytes: PackedByteArray) -> bool:
	for path in paths:
		if not FileAccess.file_exists(path):
			continue
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null and file.get_length() == bytes.size() and file.get_buffer(bytes.size()) == bytes:
			file.close()
			return true
		if file != null:
			file.close()
	return false

func _lock_contention_release_and_identity() -> void:
	var primary := _folder("lock-contention").path_join("profile.json")
	var first := Lock.acquire(primary, ID, "session-a")
	var second := Lock.acquire(primary, ID, "session-b")
	current.check(first.code == Lock.OK and first.lease.is_valid(), "first atomic lock acquired")
	current.check(second.code == Lock.CONTESTED and not second.lease.ok, "contested same-profile lock read-only refusal")
	var other := Lock.acquire(primary, "player_two", "session-c")
	current.check(other.code == Lock.CONTESTED and not other.lease.ok, "cross-identity lock refusal")
	var released := first.lease.release()
	current.check(released["ok"] and released["code"] == Lock.OK, "safe owner release")
	current.check(not first.lease.release()["ok"], "double release fails closed")
	var third := Lock.acquire(primary, ID, "session-b")
	current.check(third.code == Lock.OK and third.lease.is_valid(), "released lock can be reacquired")
	current.check(not first.lease.is_valid(), "old lease cannot validate new owner")
	third.lease.release()

func _stale_verdicts_and_reclaim() -> void:
	for verdict in ["alive", "unknown", "reused", "invalid"]:
		var primary := _folder("stale-" + verdict).path_join("profile.json")
		var owner := Lock.acquire(primary, ID, "owner", Callable(), 424242)
		var contender := Lock.acquire(primary, ID, "contender", func(_record): return verdict)
		current.check(owner.code == Lock.OK and contender.code == Lock.CONTESTED, verdict + " retains lock")
		current.check(DirAccess.dir_exists_absolute(Lock.lock_path_for(primary)), verdict + " lock directory remains")
		owner.lease.release()
	var primary := _folder("stale-dead").path_join("profile.json")
	var owner := Lock.acquire(primary, ID, "owner", Callable(), 424243)
	var contender := Lock.acquire(primary, ID, "contender", func(record): return "dead" if record["pid"] == 424243 else "unknown")
	current.check(owner.code == Lock.OK and contender.code == Lock.OK, "verified dead owner reclaimed")
	current.check(contender.lease.is_valid() and not owner.lease.is_valid(), "new owner valid and old lease invalid")
	var independent := Lock.acquire(primary, ID, "independent")
	current.check(contender.lease.path == Lock.lock_path_for(primary), "reclaim retains the original lock path")
	current.check(independent.code == Lock.CONTESTED, "third writer is blocked after reclaim")
	var replacement := Lock._read_owner(Lock.lock_path_for(primary))
	current.check(replacement.get("record", {}).get("pid") == OS.get_process_id(), "reclaim records the current owner PID")
	current.check(replacement.get("record", {}).get("session_id") == "contender", "reclaim records the current session")
	if independent.lease.ok:
		independent.lease.release()
	current.check(not contender.lease.release()["ok"] == false, "replacement owner release succeeds")
	var path := _folder("stale-no-token").path_join("profile.json")
	var acquired := Lock.acquire(path, ID, "owner", Callable(), 424244)
	_write(Lock.lock_path_for(path).path_join(Lock.OWNER_FILE), "{}")
	var malformed := Lock.acquire(path, ID, "contender", func(_record): return "dead")
	current.check(malformed.code == Lock.INVALID_OWNER and not malformed.lease.ok, "dead verifier cannot bypass malformed owner")
	current.check(not acquired.lease.is_valid(), "externally malformed owner invalidates lease")

func _lock_invalid_records_and_process_probe() -> void:
	var path := _folder("lock-malformed").path_join("profile.json")
	var acquired := Lock.acquire(path, ID)
	_write(Lock.lock_path_for(path).path_join(Lock.OWNER_FILE), "{bad")
	var result := Lock.acquire(path, ID, "other", func(_record): return "dead")
	current.check(result.code == Lock.INVALID_OWNER and not result.lease.ok, "malformed owner retained")
	_write(Lock.lock_path_for(path).path_join(Lock.OWNER_FILE), "x".repeat(Lock.MAX_OWNER_BYTES + 1))
	result = Lock.acquire(path, ID, "other", func(_record): return "dead")
	current.check(result.code == Lock.INVALID_OWNER and not result.lease.ok, "oversized owner retained")
	_write(Lock.lock_path_for(path).path_join(Lock.OWNER_FILE), '{"pid":1,"pid":2}')
	result = Lock.acquire(path, ID, "other", func(_record): return "dead")
	current.check(result.code == Lock.INVALID_OWNER and not result.lease.ok, "duplicate owner keys retained")
	# Real bounded non-model process: alive refusal, then observed death.
	var process_path := _folder("lock-process").path_join("profile.json")
	var child := OS.create_process("/bin/sh", ["-c", "sleep 3"])
	current.check(child > 0, "bounded shell process spawned")
	var process_owner := Lock.acquire(process_path, ID, "child", Callable(), child)
	var alive := Lock.acquire(process_path, ID, "test", func(record): return "alive" if OS.is_process_running(int(record["pid"])) else "dead")
	current.check(alive.code == Lock.CONTESTED, "live spawned process retains lock")
	OS.execute("kill", PackedStringArray([str(child)]))
	OS.delay_msec(100)
	var dead := Lock.acquire(process_path, ID, "test", func(record): return "dead" if not OS.is_process_running(int(record["pid"])) else "alive")
	current.check(process_owner.code == Lock.OK and dead.code == Lock.OK, "observed process death permits reclaim")
	dead.lease.release()
	var file_path := _folder("lock-file").path_join("profile.json")
	DirAccess.make_dir_recursive_absolute(file_path.get_base_dir())
	_write(Lock.lock_path_for(file_path), "not a directory")
	result = Lock.acquire(file_path, ID, "test", func(_record): return "dead")
	current.check(result.code == Lock.RECLAIM_FAILED and not result.lease.ok, "non-directory lock path retained")

func _lease_guard_and_observed_slots() -> void:
	var primary := _folder("lease-guard").path_join("profile.json")
	_write(primary, _profile(2))
	_write(primary + ".tmp", _profile(3))
	var result := Recovery.new().recover(primary, ID, Lock.Lease.new())
	current.check(not result.ok and result.code == Recovery.LEASE_REQUIRED, "missing lease refused")
	var lease := Lock.acquire(primary, ID, "session")
	result = Recovery.new().recover(primary, ID, lease.lease)
	current.check(result.ok and result.promoted and result.slots.size() == 3, "valid lease promotes and reports all three slots")
	current.check(result.slots[0]["slot"] == "primary" and result.slots[1]["slot"] == "temp" and result.slots[2]["slot"] == "backup", "exact primary/temp/backup slot order")
	lease.lease.release()
	var post_release := Recovery.new().recover(primary, ID, lease.lease)
	current.check(not post_release.ok and post_release.code == Recovery.LEASE_REQUIRED, "released lease cannot recover")
	var other_primary := _folder("lease-other").path_join("profile.json")
	var other := Lock.acquire(other_primary, ID, "other")
	_write(primary + ".tmp", _profile(4))
	var wrong := Recovery.new().recover(primary, ID, other.lease)
	current.check(not wrong.ok and wrong.code == Recovery.LEASE_REQUIRED, "lease for another path refused")
	current.check(_read(primary + ".tmp") == _profile(4), "wrong-path refusal does not publish")
	other.lease.release()

func _explicit_primary_and_backup_resolution() -> void:
	for selected_slot in ["primary", "backup"]:
		var primary := _folder("explicit-" + selected_slot).path_join("profile.json")
		var backup := primary + ".bak"
		var lease := _acquire(primary)
		var a := _profile(5, 100)
		var b := _profile(5, 200)
		var c := _profile(5, 300)
		_write(primary, a)
		_write(primary + ".tmp", b)
		_write(backup, c)
		var recovery := Recovery.new()
		var conflicted := recovery.recover(primary, ID, lease, backup)
		current.check(conflicted.read_only and conflicted.conflicts[0]["slots"].size() == 3, selected_slot + " three-way conflict detected")
		var selected := recovery.resolve_conflict(primary, ID, 5, selected_slot, lease, backup)
		var expected := a if selected_slot == "primary" else c
		current.check(selected.ok and selected.selected_slot == selected_slot and selected.generation == 5, selected_slot + " explicit selection succeeds")
		current.check(selected.quarantined_paths.size() == 2 and _read(primary) == expected, selected_slot + " exact winner and two preserved losers")
		var after := recovery.recover(primary, ID, lease, backup)
		current.check(after.ok and after.writable and not after.read_only, selected_slot + " resolved recovery writable")
		lease.release()

func _stale_reclaim_races() -> void:
	# The verifier runs before the stale rename. Simulate the owner releasing
	# in that window: no lock may be invented and no stale directory removed.
	var primary := _folder("race-release").path_join("profile.json")
	var owner := Lock.acquire(primary, ID, "owner", Callable(), 500001)
	var contender := Lock.acquire(primary, ID, "contender", func(_record):
		owner.lease.release()
		return "dead")
	current.check(contender.code == Lock.STALE_NOT_VERIFIED and not contender.lease.ok, "release race refuses stale rename")
	current.check(not DirAccess.dir_exists_absolute(Lock.lock_path_for(primary)), "release race leaves no lock")
	# Simulate a replacement owner appearing in the same window. The stale
	# reclaimer must detect the replacement token and refuse the lease.
	primary = _folder("race-replacement").path_join("profile.json")
	var owner2 := Lock.acquire(primary, ID, "owner", Callable(), 500002)
	var replacement_holder: Array = []
	var racing := Lock.acquire(primary, ID, "contender", func(_record):
		owner2.lease.release()
		replacement_holder.append(Lock.acquire(primary, ID, "replacement-session", Callable(), 500003))
		return "dead")
	current.check(racing.code == Lock.STALE_NOT_VERIFIED and not racing.lease.ok, "replacement race fails closed")
	var replacement: Lock.Result = replacement_holder[0]
	current.check(replacement.code == Lock.OK and replacement.lease.is_valid(), "replacement owner survives stale reclaim race")
	replacement.lease.release()

func _backup_selected_promotion_interruption() -> void:
	for stage in ["primary_rename", "backup_rename"]:
		for valid_primary in [false, true]:
			var primary := _folder("backup-selected-%s-%s" % [stage, valid_primary]).path_join("profile.json")
			var backup := primary + ".bak"
			var lease := _acquire(primary)
			var corrupt: String = "CORRUPT-PRIMARY-" + stage
			var old_primary: String = _profile(1, 10) if valid_primary else corrupt
			var selected := _profile(3, 30)
			_write(primary, old_primary)
			_write(backup, selected)
			var recovery := Recovery.new()
			var result := recovery.recover(primary, ID, lease, backup, null, stage)
			current.check(not result.ok and result.code == Recovery.PROMOTION_FAILED, "%s valid=%s exact failure" % [stage, valid_primary])
			current.check(_read(backup) == selected, "%s valid=%s selected backup byte-safe" % [stage, valid_primary])
			current.check(_read(primary) == (selected if stage == "backup_rename" else old_primary), "%s valid=%s primary publication state" % [stage, valid_primary])
			current.check(_retained_bytes(result.quarantined_paths, old_primary), "%s valid=%s old primary retained" % [stage, valid_primary])
			var retry := Recovery.new().recover(primary, ID, lease, backup)
			current.check(retry.ok and retry.generation == 3 and retry.profile["credits"] == 30, "%s valid=%s retry has no silent regression" % [stage, valid_primary])
			var expected_backup: String = old_primary if valid_primary and stage == "primary_rename" else selected
			current.check(_read(primary) == selected and _read(backup) == expected_backup, "%s valid=%s retry keeps newest active" % [stage, valid_primary])
			lease.release()

func _conflict_resolution_interruption() -> void:
	for stage in ["conflict_primary_rename", "conflict_temp_rename", "publication_primary_rename", "marker_temp_write", "marker_rename", "marker_remove"]:
		var primary := _folder("resolve-retry-" + stage).path_join("profile.json")
		var backup := primary + ".bak"
		var lease := _acquire(primary)
		var a := _profile(5, 100)
		var b := _profile(5, 200)
		var older := _profile(3, 30)
		var third := _profile(5, 300)
		var choice := "backup" if stage == "conflict_temp_rename" else "temp"
		var other_choice := "primary" if choice == "temp" else "temp"
		var winner := third if choice == "backup" else b
		var credits := 300 if choice == "backup" else 200
		_write(primary, a)
		_write(primary + ".tmp", b)
		_write(backup, third if choice == "backup" else older)
		var recovery := Recovery.new()
		var conflicted := recovery.recover(primary, ID, lease, backup)
		current.check(conflicted.read_only, stage + " starts ambiguous read-only")
		var failed := recovery.resolve_conflict(primary, ID, 5, choice, lease, backup, null, stage)
		current.check(not failed.ok, stage + " reports interruption: " + failed.code + " " + failed.message)
		if stage == "conflict_primary_rename":
			current.check(_read(primary) == a and _read(primary + ".tmp") == b, stage + " first move retains both sources")
		if stage == "conflict_temp_rename":
			current.check(not FileAccess.file_exists(primary) and _read(primary + ".tmp") == b and _read(backup) == third, stage + " replay retains moved winner and selected source")
			current.check(_retained_bytes(failed.quarantined_paths, a), stage + " replay has byte-exact moved loser")
		if stage == "marker_rename":
			current.check(FileAccess.file_exists(primary + Recovery.MARKER_SUFFIX + ".tmp"), stage + " leaves complete resolved update")
			var pending: Variant = JSON.parse_string(_read(primary + Recovery.MARKER_SUFFIX + ".tmp"))
			current.check(pending is Dictionary and pending.get("status") == "resolved" and pending.get("selected_slot") == choice, stage + " pending marker binds explicit choice")
			_write(primary + Recovery.MARKER_SUFFIX, _read(primary + Recovery.MARKER_SUFFIX + ".tmp"))
		var changed := Recovery.new().resolve_conflict(primary, ID, 5, other_choice, lease, backup)
		current.check(not changed.ok and changed.code == Recovery.CONFLICT, stage + " changed choice refused")
		var startup := Recovery.new().recover(primary, ID, lease, backup)
		current.check(startup.code == Recovery.CONFLICT and startup.read_only and not startup.writable, stage + " interrupted startup blocks writes until cleanup")
		var actions := startup.conflicts
		current.check(actions.size() == 1 and actions[0]["generation"] == 5 and actions[0]["slots"].keys() == [choice], stage + " startup offers the unchanged explicit retry")
		var retried := Recovery.new().resolve_conflict(primary, ID, 5, choice, lease, backup)
		current.check(retried.ok and retried.generation == 5 and retried.profile["credits"] == credits, stage + " explicit retry completes")
		current.check(_read(primary) == winner and not FileAccess.file_exists(primary + Recovery.MARKER_SUFFIX), stage + " retry publishes and clears marker")
		current.check(_retained_bytes(retried.quarantined_paths, a), stage + " retry preserves loser")
		lease.release()

	# A missing slot is not proof of preservation. Require the marker-bound
	# evidence digest and reject unrelated replacement bytes.
	var primary := _folder("resolve-missing-evidence").path_join("profile.json")
	var lease := _acquire(primary)
	var a := _profile(5, 100)
	var b := _profile(5, 200)
	_write(primary, a)
	_write(primary + ".tmp", b)
	var conflicted := Recovery.new().recover(primary, ID, lease)
	var marker: Variant = JSON.parse_string(_read(primary + Recovery.MARKER_SUFFIX))
	var begun := Recovery.new().resolve_conflict(primary, ID, 5, "temp", lease, "", null, "conflict_primary_rename")
	current.check(not begun.ok and begun.code == Recovery.QUARANTINE_FAILED, "missing-slot replay records explicit choice first")
	var resolving: Variant = JSON.parse_string(_read(primary + Recovery.MARKER_SUFFIX))
	var destination: String = resolving["evidence"]["primary"]
	current.check(DirAccess.rename_absolute(primary, destination) == OK, "missing-slot replay moves the real primary")
	_write(destination, "UNRELATED-REPLACEMENT")
	var refused := Recovery.new().resolve_conflict(primary, ID, 5, "temp", lease)
	current.check(not refused.ok and refused.code == Recovery.CONFLICT, "missing slot with unrelated evidence refused")
	_write(destination, a)
	var accepted := Recovery.new().resolve_conflict(primary, ID, 5, "temp", lease)
	current.check(accepted.ok and accepted.profile["credits"] == 200, "missing slot with marker-bound evidence resumes")
	current.check(_read(destination) == a, "accepted evidence remains byte-exact")
	lease.release()

func _retry_marker_and_older_primary() -> void:
	var primary := _folder("older-primary-retained").path_join("profile.json")
	var backup := primary + ".bak"
	var lease := _acquire(primary)
	var older := _profile(3, 30)
	var temp := _profile(5, 100)
	var selected := _profile(5, 200)
	_write(primary, older)
	_write(primary + ".tmp", temp)
	_write(backup, selected)
	var recovery := Recovery.new()
	var initial := recovery.recover(primary, ID, lease)
	current.check(initial.code == Recovery.CONFLICT and initial.generation == 3, "older primary usable read-only")
	var failed := recovery.resolve_conflict(primary, ID, 5, "backup", lease, "", null, "conflict_temp_rename")
	current.check(not failed.ok, "pending choice recorded before conflict move")
	var marker_path := primary + Recovery.MARKER_SUFFIX
	var marker_text := _read(marker_path)
	var marker: Dictionary = JSON.parse_string(marker_text)
	var unrelated := primary.get_base_dir().path_join("unrelated.json")
	_write(unrelated, "unrelated retained evidence")
	marker["evidence"]["temp"] = unrelated
	_write(marker_path, JSON.stringify(marker))
	var unsafe_path := recovery.resolve_conflict(primary, ID, 5, "backup", lease)
	current.check(not unsafe_path.ok and _read(unrelated) == "unrelated retained evidence", "retry refuses an unrelated evidence destination without overwrite")
	_write(marker_path, marker_text)
	_write(primary, _profile(4, 40))
	var modified := recovery.resolve_conflict(primary, ID, 5, "backup", lease)
	current.check(not modified.ok and _read(primary) == _profile(4, 40), "retry refuses replaced unambiguous primary")
	_write(primary, older)
	var accepted := recovery.resolve_conflict(primary, ID, 5, "backup", lease)
	current.check(accepted.ok and _read(primary) == selected, "unchanged explicit selection publishes")
	current.check(_retained_bytes(accepted.quarantined_paths, older), "older displaced primary survives byte-exact")
	lease.release()


func _profile(generation: int, credits := 0) -> String:
	var profile := Schema.default_profile(ID, "Racer One", generation)
	profile["credits"] = credits
	var checked := Store.serialize_profile(profile)
	if not checked.ok:
		push_error("fixture serialization failed: " + checked.message)
	return checked.message

func _profile_for(identity: String, generation: int, credits := 0) -> String:
	var profile := Schema.default_profile(identity, "Racer One", generation)
	profile["credits"] = credits
	return Store.serialize_profile(profile).message

func _acquire(primary: String) -> Lock.Lease:
	var result := Lock.acquire(primary, ID, "test-session")
	if result.code != Lock.OK:
		push_error("fixture lock failed: " + result.message + " path=" + primary + " owner=" + _read(Lock.lock_path_for(primary).path_join(Lock.OWNER_FILE)))
	return result.lease

func _folder(name: String) -> String:
	var path := scratch.path_join(name)
	DirAccess.make_dir_recursive_absolute(path)
	return path

func _write_slot(path: String, text: Variant) -> void:
	if text == null:
		return
	_write(path, text)

func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("fixture write failed: " + path)
		return
	file.store_string(text)
	file.close()

func _write_bytes(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("fixture byte write failed: " + path)
		return
	file.store_buffer(bytes)
	file.close()

func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	var text := file.get_as_text() if file != null else ""
	if file != null:
		file.close()
	return text

func _remove_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	directory.list_dir_begin()
	var name := directory.get_next()
	while name != "":
		var child := path.path_join(name)
		if directory.current_is_dir():
			_remove_tree(child)
		else:
			DirAccess.remove_absolute(child)
		name = directory.get_next()
	directory.list_dir_end()
	DirAccess.remove_absolute(path)
