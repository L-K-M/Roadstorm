class_name ArcadeRushRecords
extends RefCounted
## Stores the fastest successful standing-start run for each event binding.

const STOCK_LEVELS := {"engine": 0, "tires": 0, "chassis": 0}
const STYLE_REVISION := "roadstorm.arcade_rush.style.pending.v1"
const MAX_SEQUENCE := 999_999_999_999


static func record(profile: Dictionary, timer: ArcadeRushTimer, event_id: String) -> Dictionary:
	if timer == null or timer.state != ArcadeRushTimer.State.SUCCEEDED:
		return {"ok": false, "message": "Only a successful Arcade Rush can set a best time."}
	var checked := ProfileSchemaV2.validate(profile)
	if not checked.ok:
		return {"ok": false, "message": checked.message}
	var current := checked.profile
	if current["applied_transaction_ids"].has(event_id):
		return {"ok": true, "message": "Run already recorded."}
	var sequence := int(current["next_event_sequence"])
	if sequence >= MAX_SEQUENCE or event_id != "event-%012d" % sequence:
		return {"ok": false, "message": "Arcade Rush record belongs to a stale event."}
	var binding := timer.reference_binding
	if not current["unlocked_car_ids"].has(binding["car_id"]):
		return {"ok": false, "message": "Arcade Rush records require a car from your garage."}
	var rule_revision := JSON.stringify([ArcadeRushTimer.SCHEMA, timer.reference_revision, timer.budgets_ms]).sha256_text()
	var key := "ar1." + JSON.stringify([binding, rule_revision, STYLE_REVISION], "", true).sha256_text()
	var time_ms := TimeAttackRecords.milliseconds_for(timer.clock_us)
	var records: Dictionary = current["records"]
	if records.has(key) and time_ms >= int(records[key]["time_ms"]):
		return {"ok": true, "message": "Existing personal best retained."}
	if not records.has(key) and records.size() >= ProfileSchemaV2.MAX_RECORDS:
		return {"ok": false, "message": "Record book is full."}
	var next := current.duplicate(true)
	next["records"][key] = {
		"car_id": binding["car_id"], "configuration_hash": JSON.stringify(STOCK_LEVELS).sha256_text(), "assists": binding["assists"],
		"course_revision": binding["course_revision"], "handling_revision": binding["handling_revision"],
		"timer_rule_revision": rule_revision, "style_rule_revision": STYLE_REVISION,
		"time_ms": time_ms, "event_sequence": sequence,
	}
	next["applied_transaction_ids"].append(event_id)
	next["next_event_sequence"] = sequence + 1
	next["checksum"] = ""
	var sealed := ProfileSchemaV2.seal(next)
	if not sealed.ok:
		return {"ok": false, "message": sealed.message}
	return {"ok": true, "profile": sealed.profile, "message": "Personal best saved."}
