class_name PendingResultStore
extends RefCounted
## Application-scoped, memory-only owner of at most one race result whose
## profile publication failed.
##
## Static state survives scene changes; a process exit loses the record, which
## the persistence design allows for a result that was never acknowledged.
## Every write and read deep-copies plain data only: no Node, RefCounted,
## session or simulation reference is ever retained. ProfileSession, ProfileStore
## and SnapshotRecovery stay the only disk and conflict authorities; this store
## never rebases a candidate or bumps a generation.

const Store = preload("res://src/save/profile_store.gd")
const Schema = preload("res://src/save/profile_schema_v2.gd")
const Session = preload("res://src/save/profile_session.gd")
const Reconcile = preload("res://src/save/pending_result_reconcile.gd")

const RECORD_SCHEMA := "roadstorm.pending_result.v1"
const EXPORT_SCHEMA := "roadstorm.pending_result_export.v1"
const DEFAULT_EXPORT_DIRECTORY := "user://pending-results"
const RETRY_SESSION_ID := "pending-retry"
const MODE_QUICK_RACE := "quick_race"
const MODE_CAREER := "career"
const MODE_TIME_ATTACK := "time_attack"
const MODE_ARCADE_RUSH := "arcade_rush"
const MODES := [MODE_QUICK_RACE, MODE_CAREER, MODE_TIME_ATTACK, MODE_ARCADE_RUSH]
const MAX_PLAIN_DEPTH := 16
const EXPORT_NAME_ATTEMPTS := 8

const SAVED := "saved"
const ALREADY_SAVED := "already_saved"
const NO_PENDING := "no_pending"
const PENDING_EXISTS := "pending_exists"
const INVALID_RECORD := "invalid_record"
const DIGEST_MISMATCH := "digest_mismatch"
const PROFILE_MISSING := "profile_missing"
const PROFILE_CREATED_ELSEWHERE := "profile_created_elsewhere"
const EXPORTED := "exported"
const EXPORT_FAILED := "export_failed"
const DISCARDED := "discarded"

const RECORD_KEYS := ["schema", "profile_id", "primary_path", "backup_path", "mode", "event",
	"base_generation", "base_canonical", "base_digest", "candidate", "candidate_canonical",
	"candidate_digest", "candidate_generation", "summary", "last_error_code", "last_error_message", "attempts"]


class Outcome extends RefCounted:
	## True only when the operation reached its stated goal. A retry is ok only
	## after the exact frozen candidate is confirmed on disk.
	var ok := false
	var code := ""
	var message := ""
	var record: Dictionary = {}
	## Retry only: the recovered profile and the fresh session that proved it.
	## The caller may adopt them; this store does not keep either.
	var profile: Dictionary = {}
	var session: ProfileSession = null
	## Export only: absolute path of the new file.
	var path := ""


## Test seam: CI points exports at a per-run scratch folder.
static var export_directory := DEFAULT_EXPORT_DIRECTORY
static var _record: Dictionary = {}


static func has_pending() -> bool:
	return not _record.is_empty()


static func pending() -> Dictionary:
	return _record.duplicate(true)


## Identity of the pending result without copying it; empty when none.
static func pending_digest() -> String:
	return str(_record.get("candidate_digest", ""))


## Freeze the publication about to be attempted. The session supplies the
## optimistic base it will compare against; the candidate must already be the
## exact sealed profile the session will receive.
static func freeze(mode: String, session: ProfileSession, candidate: Dictionary, event: Dictionary, summary: Dictionary) -> Outcome:
	if session == null:
		return _outcome(false, INVALID_RECORD, "a bound profile session is required")
	var sealed := Store.serialize_profile(candidate)
	if not sealed.ok:
		return _outcome(false, sealed.code, "candidate cannot be sealed: " + sealed.message)
	var record := {
		"schema": RECORD_SCHEMA,
		"profile_id": session.profile_id,
		"primary_path": session.primary_path,
		"backup_path": session.backup_path,
		"mode": mode,
		"event": event.duplicate(true),
		"base_generation": session.baseline_generation,
		"base_canonical": session.baseline_text,
		"base_digest": "" if session.baseline_text.is_empty() else Schema.sha256_text(session.baseline_text),
		"candidate": sealed.profile,
		"candidate_canonical": sealed.message,
		"candidate_digest": Schema.sha256_text(sealed.message),
		"candidate_generation": int(sealed.profile["generation"]),
		"summary": summary.duplicate(true),
		"last_error_code": "",
		"last_error_message": "",
		"attempts": 0,
	}
	var invalid := _record_error(record)
	if not invalid.is_empty():
		return _outcome(false, INVALID_RECORD, invalid)
	var result := _outcome(true, "frozen", "publication frozen before the save attempt")
	result.record = record
	return result


## Retain a frozen record after its first publication attempt failed.
static func register(frozen: Dictionary, error_code: String, error_message: String) -> Outcome:
	if has_pending():
		return _outcome(false, PENDING_EXISTS, "another unsaved result is already pending")
	var record := frozen.duplicate(true)
	record["last_error_code"] = error_code
	record["last_error_message"] = error_message
	record["attempts"] = 1
	var invalid := _record_error(record)
	if not invalid.is_empty():
		return _outcome(false, INVALID_RECORD, invalid)
	_record = record
	var result := _outcome(true, "registered", "unsaved result retained in memory")
	result.record = pending()
	return result


## Reload through a fresh session and classify the disk against the frozen
## base and candidate. Writes only the exact candidate over an unchanged base.
## Every other state keeps the record and explains why.
static func retry(filesystem: Variant = null) -> Outcome:
	if not has_pending():
		return _outcome(false, NO_PENDING, "no unsaved result is pending")
	var record := pending()
	var session := Session.new(str(record["primary_path"]), str(record["backup_path"]), str(record["profile_id"]), RETRY_SESSION_ID, filesystem)
	var loaded := session.load()
	var base_absent := str(record["base_canonical"]).is_empty()
	if loaded.code == Store.NOT_FOUND:
		if not base_absent:
			return _hold(PROFILE_MISSING, "The saved profile is missing; the result was not written to a new profile.")
		return _publish(session, record)
	if not loaded.ok or not loaded.writable:
		return _hold(loaded.code, "The profile is not writable (%s): %s" % [loaded.code, loaded.message])
	var recovered := Store.serialize_profile(loaded.profile)
	if base_absent:
		if recovered.ok and recovered.message == str(record["candidate_canonical"]):
			return _acknowledge(ALREADY_SAVED, "This result was already saved.", loaded.profile, session)
		return _hold(PROFILE_CREATED_ELSEWHERE, "Another save created this profile after the race started; the result was not merged.")
	var base := Store.parse_profile(str(record["base_canonical"]))
	if not base.ok:
		return _hold(base.code, "The retained starting profile cannot be read: " + base.message)
	var classifier := Reconcile.new()
	var created := classifier.create_from_trusted_derivation(base.profile, record["candidate"])
	if not created.ok:
		return _hold(created.code, "The retained result cannot be checked: " + created.message)
	var decision := classifier.reconcile(loaded.profile, Reconcile.RecoveryStatus.COMPLETE_WRITABLE)
	match decision.decision:
		Reconcile.ALREADY_APPLIED:
			return _acknowledge(ALREADY_SAVED, "This result was already saved.", loaded.profile, session)
		Reconcile.RETRY:
			return _publish(session, record)
	return _hold(decision.code, _hold_message(decision.code, loaded.generation))


static func export_pending() -> Outcome:
	if not has_pending():
		return _outcome(false, NO_PENDING, "no unsaved result is pending")
	var record := pending()
	var document := {
		"schema": EXPORT_SCHEMA,
		"exported_unix_time": int(Time.get_unix_time_from_system()),
		"candidate_digest": record["candidate_digest"],
		"last_error": {"code": record["last_error_code"], "message": record["last_error_message"]},
		"record": record,
	}
	var text := JSON.stringify(document, "\t", true) + "\n"
	var invalid := _export_error(text, record)
	if not invalid.is_empty():
		return _outcome(false, EXPORT_FAILED, invalid)
	var directory := ProjectSettings.globalize_path(export_directory)
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return _outcome(false, EXPORT_FAILED, "could not create the export folder " + directory)
	var event: Dictionary = record["event"]
	var event_id := str(event.get("event_id", "event"))
	var path := ""
	for _attempt in EXPORT_NAME_ATTEMPTS:
		var name := ("pending-result-%s-%s-%d-%s.json" % [record["profile_id"], event_id, int(document["exported_unix_time"]),
			Crypto.new().generate_random_bytes(6).hex_encode()]).validate_filename()
		var candidate_path := directory.path_join(name)
		if not FileAccess.file_exists(candidate_path):
			path = candidate_path
			break
	if path.is_empty():
		return _outcome(false, EXPORT_FAILED, "could not choose an unused export file name")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _outcome(false, EXPORT_FAILED, "could not create %s (%s)" % [path, error_string(FileAccess.get_open_error())])
	file.store_string(text)
	file.flush()
	var write_failed := file.get_error() != OK
	file.close()
	if write_failed or FileAccess.get_file_as_string(path) != text:
		return _outcome(false, EXPORT_FAILED, "the export file %s could not be verified" % path)
	var result := _outcome(true, EXPORTED, "Result exported to " + path)
	result.path = path
	result.record = record
	return result


## The only discard path. The caller passes the digest it showed the player so
## a different record can never be discarded by a stale confirmation.
static func discard(candidate_digest: String) -> Outcome:
	if not has_pending():
		return _outcome(false, NO_PENDING, "no unsaved result is pending")
	if candidate_digest != str(_record["candidate_digest"]):
		return _outcome(false, DIGEST_MISMATCH, "the confirmation does not match the pending result")
	var result := _outcome(true, DISCARDED, "Unsaved result discarded.")
	result.record = pending()
	_record = {}
	return result


static func _publish(session: ProfileSession, record: Dictionary) -> Outcome:
	var saved := session.save(record["candidate"])
	if saved.ok and saved.writable:
		var check := Store.serialize_profile(saved.profile)
		if check.ok and check.message == str(record["candidate_canonical"]):
			return _acknowledge(SAVED, "Result saved.", saved.profile, session)
		return _hold(DIGEST_MISMATCH, "The published profile does not match the retained result.")
	return _hold(saved.code, "Save failed again (%s): %s" % [saved.code, saved.message])


static func _acknowledge(code: String, message: String, profile: Dictionary, session: ProfileSession) -> Outcome:
	var result := _outcome(true, code, message)
	result.record = pending()
	result.profile = profile.duplicate(true)
	result.session = session
	_record = {}
	return result


static func _hold(code: String, message: String) -> Outcome:
	_record["attempts"] = int(_record["attempts"]) + 1
	_record["last_error_code"] = code
	_record["last_error_message"] = message
	var result := _outcome(false, code, message)
	result.record = pending()
	return result


static func _hold_message(code: String, generation: int) -> String:
	match code:
		Reconcile.HOLD_CURRENT_NEWER:
			return "Another save advanced this profile to generation %d after the race started. The result was not merged." % generation
		Reconcile.HOLD_CURRENT_CONFLICTING:
			return "This profile changed (generation %d) after the race started. The result was not merged." % generation
		Reconcile.HOLD_CURRENT_STALE:
			return "The saved profile (generation %d) is older than the race's starting point." % generation
	return "The result cannot be saved over the current profile (%s)." % code


static func _record_error(record: Dictionary) -> String:
	if record.size() != RECORD_KEYS.size():
		return "record must contain exactly the pending-result fields"
	for key: String in RECORD_KEYS:
		if not record.has(key):
			return "record is missing " + key
	if not _is_plain(record, 0):
		return "record must hold plain data only"
	if record["schema"] != RECORD_SCHEMA or str(record["mode"]) not in MODES:
		return "record schema or mode is not supported"
	for key: String in ["profile_id", "primary_path", "backup_path", "base_canonical", "base_digest", "candidate_canonical", "candidate_digest", "last_error_code", "last_error_message"]:
		if typeof(record[key]) != TYPE_STRING:
			return key + " must be a string"
	for key: String in ["event", "summary", "candidate"]:
		if typeof(record[key]) != TYPE_DICTIONARY:
			return key + " must be an object"
	var checked := Store.serialize_profile(record["candidate"])
	if not checked.ok or checked.message != record["candidate_canonical"] \
			or Schema.sha256_text(checked.message) != record["candidate_digest"] \
			or int(checked.profile["generation"]) != int(record["candidate_generation"]):
		return "candidate does not match its canonical text and digest"
	if str(checked.profile["profile_id"]) != record["profile_id"]:
		return "candidate belongs to another profile"
	if not str(record["base_canonical"]).is_empty() and Schema.sha256_text(record["base_canonical"]) != record["base_digest"]:
		return "base digest does not match its canonical text"
	return ""


static func _export_error(text: String, record: Dictionary) -> String:
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary or parsed.get("schema") != EXPORT_SCHEMA or not parsed.get("record") is Dictionary:
		return "export document does not round-trip as JSON"
	var exported: Dictionary = parsed["record"]
	if exported.get("candidate_canonical") != record["candidate_canonical"] or parsed.get("candidate_digest") != record["candidate_digest"]:
		return "export document lost the candidate"
	var candidate := Store.parse_profile(str(exported["candidate_canonical"]))
	if not candidate.ok or Schema.sha256_text(str(exported["candidate_canonical"])) != record["candidate_digest"]:
		return "exported candidate does not validate"
	return ""


static func _is_plain(value: Variant, depth: int) -> bool:
	if depth > MAX_PLAIN_DEPTH:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return true
		TYPE_ARRAY:
			for item: Variant in value:
				if not _is_plain(item, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key: Variant in value:
				if typeof(key) != TYPE_STRING or not _is_plain(value[key], depth + 1):
					return false
			return true
	return false


static func _outcome(ok: bool, code: String, message: String) -> Outcome:
	var result := Outcome.new()
	result.ok = ok
	result.code = code
	result.message = message
	return result
