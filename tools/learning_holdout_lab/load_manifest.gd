class_name HoldoutManifestLoader
extends RefCounted
## Strict loader for the preregistered M4B v2 27-row holdout contract.
##
## The committed identity check is used by the real runner. Focused tests may
## validate a private synthetic manifest with non-holdout seeds by passing
## require_committed_identity=false; all structural and seed-disjointness rules
## still apply.

const DEFAULT_PATH := "res://tools/learning_holdout_lab/m4b_holdout_v2.json"
const SCHEMA := "roadstorm.learning_holdout.m4b3.v1"
const COMMITTED_SHA256 := "43eb08dc330c467440e0ac26059aeb1885d878c0551f001a59a883e1ee7bf59e"
const ROW_COUNT := 27
const FAMILIES := ["slower_lead", "faster_pursuer", "off_line_recovery"]
const DIFFICULTIES := ["rookie", "racer", "expert"]
const PERSONALITIES := ["cautious", "balanced", "assertive"]
const TRAIN_CORPUS := "res://tools/demonstration_lab/classic_demonstrations.jsonl.train.jsonl"
const VALIDATION_CORPUS := "res://tools/demonstration_lab/classic_demonstrations.jsonl.validation.jsonl"
const REQUIRED_REVISIONS := {
	"observation": "ai_shared_v2",
	"normalization": "ai_shared_v2_norm",
	"reward": "roadstorm.reward.m4b3_conditioned.v1",
	"action": "roadstorm.intent_action.v2",
	"pace_parameterization": "roadstorm.classic_planner.top_speed_envelope.v1",
	"actor_export": "roadstorm.learning_pilot.actor.intent.v2",
}

static var _corpus_seeds: Dictionary = {}


static func canonical_sha256(document: Dictionary) -> String:
	var payload := document.duplicate(true)
	payload.erase("manifest_sha256")
	# Godot's JSON parser represents every number as float, while the
	# preregistration's canonical Python JSON preserves lexical integers.
	# Restore only the schema's known integer fields before serialization.
	_restore_integer_fields(payload)
	_sanitize_nonfinite(payload)
	var canonical := JSON.stringify(payload, "", true, true)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(canonical.to_utf8_buffer())
	return context.finish().hex_encode()


static func _restore_integer_fields(document: Dictionary) -> void:
	if document.has("experiment_iteration") and _finite(document["experiment_iteration"]):
		document["experiment_iteration"] = int(document["experiment_iteration"])
	var engine: Variant = document.get("engine")
	if engine is Dictionary and engine.has("physics_hz") and _finite(engine["physics_hz"]):
		engine["physics_hz"] = int(engine["physics_hz"])
	var counts: Variant = document.get("expected_counts")
	if counts is Dictionary:
		for key in counts.keys():
			if _finite(counts[key]):
				counts[key] = int(counts[key])
	var scenarios: Variant = document.get("scenarios")
	if scenarios is Array:
		for value in scenarios:
			if not (value is Dictionary):
				continue
			var row: Dictionary = value
			for key in ["seed", "station_m", "first_opponent_gap_m"]:
				if row.has(key) and _finite(row[key]):
					row[key] = int(row[key])
	var disjoint: Variant = document.get("seed_disjointness")
	if disjoint is Dictionary:
		_restore_integer_array(disjoint.get("training_seeds"))
		for key in ["committed_train", "committed_validation"]:
			var corpus: Variant = disjoint.get(key)
			if corpus is Dictionary:
				_restore_integer_array(corpus.get("seeds"))


static func _restore_integer_array(value: Variant) -> void:
	if not (value is Array):
		return
	for index in value.size():
		if _finite(value[index]):
			value[index] = int(value[index])


static func load(path: String = DEFAULT_PATH, require_committed_identity: bool = true) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _error("manifest_open", "holdout manifest does not exist: %s" % path)
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return _error("manifest_parse", "holdout manifest root must be an object")
	return validate_document(parsed, require_committed_identity)


static func validate_document(document: Dictionary, require_committed_identity: bool = true) -> Dictionary:
	if str(document.get("schema", "")) != SCHEMA:
		return _error("manifest_schema", "schema must be %s" % SCHEMA)
	var expected_digest := str(document.get("manifest_sha256", ""))
	if expected_digest.length() != 64 or not _is_sha256(expected_digest):
		return _error("manifest_digest", "manifest_sha256 must be a lowercase SHA-256")
	var actual_digest := canonical_sha256(document)
	if actual_digest != expected_digest:
		return _error("manifest_digest", "canonical manifest digest mismatch")
	if require_committed_identity and actual_digest != COMMITTED_SHA256:
		return _error("committed_identity", "manifest is not the exact committed 27-row contract")
	if int(document.get("experiment_iteration", -1)) != 3:
		return _error("manifest_iteration", "experiment_iteration must be 3")
	var plan_error := _verify_hash_entry(document.get("plan"), "plan")
	if not plan_error.is_empty():
		return _error("plan_digest", plan_error)
	var revisions: Variant = document.get("revisions")
	if not (revisions is Dictionary):
		return _error("manifest_revisions", "revisions must be an object")
	for key in REQUIRED_REVISIONS:
		if str(revisions.get(key, "")) != str(REQUIRED_REVISIONS[key]):
			return _error("manifest_revisions", "unsupported revision %s" % key)
	var engine: Variant = document.get("engine")
	if not (engine is Dictionary) or str(engine.get("version", "")) != "4.7.2.stable.official.ed1daf0bf":
		return _error("manifest_engine", "pinned Godot version is absent or different")
	if str(engine.get("physics", "")) != "Jolt Physics" or str(engine.get("renderer", "")) != "GL Compatibility":
		return _error("manifest_engine", "physics/renderer contract mismatch")
	if int(engine.get("physics_hz", -1)) != 60:
		return _error("manifest_engine", "physics_hz must be 60")
	var fixture: Variant = document.get("course_and_fixture")
	if not (fixture is Dictionary):
		return _error("manifest_fixture", "course_and_fixture must be an object")
	if str(fixture.get("course_id", "")) != "riviera_run" \
			or str(fixture.get("course_slice", "")) != "learning_bridge_lab.slice_1000m" \
			or str(fixture.get("participant_id", "")) != "sparrow.0" \
			or not _number_equal(fixture.get("length_m"), 1000.0) \
			or not bool(fixture.get("one_lap", false)):
		return _error("manifest_fixture", "committed course/fixture identity mismatch")
	var fixture_hash_error := _verify_hash_entry(fixture.get("bridge_fixture"), "bridge_fixture")
	if not fixture_hash_error.is_empty():
		return _error("fixture_digest", fixture_hash_error)
	var course_hash_error := _verify_hash_entry(fixture.get("course"), "course")
	if not course_hash_error.is_empty():
		return _error("fixture_digest", course_hash_error)
	var recipes: Variant = fixture.get("car_recipes")
	if not (recipes is Array) or recipes.size() != 3:
		return _error("manifest_fixture", "three committed car recipes are required")
	for recipe in recipes:
		var recipe_error := _verify_hash_entry(recipe, "car_recipe")
		if not recipe_error.is_empty():
			return _error("fixture_digest", recipe_error)
	var pin_error := _verify_hash_entry(engine.get("pin"), "engine pin")
	if not pin_error.is_empty():
		return _error("engine_digest", pin_error)
	var placement_contract: Variant = document.get("placement_contract")
	if not (placement_contract is Dictionary) or bool(placement_contract.get("seed_parity_traffic_arrangement", true)):
		return _error("manifest_placement_contract", "seed-parity placement must be disabled")
	if not _number_equal(placement_contract.get("off_corridor_magnitude_m"), 0.8):
		return _error("manifest_placement_contract", "off-corridor magnitude must be 0.8 m")
	var expected_counts: Variant = document.get("expected_counts")
	if not (expected_counts is Dictionary) \
			or int(expected_counts.get("rows", -1)) != ROW_COUNT \
			or int(expected_counts.get("per_family", -1)) != 9 \
			or int(expected_counts.get("per_difficulty", -1)) != 9 \
			or int(expected_counts.get("per_personality", -1)) != 9 \
			or int(expected_counts.get("evaluation_rows", -1)) != 81:
		return _error("manifest_counts", "expected count contract mismatch")
	var raw_scenarios: Variant = document.get("scenarios")
	if not (raw_scenarios is Array) or raw_scenarios.size() != ROW_COUNT:
		return _error("manifest_rows", "holdout must contain exactly 27 rows")
	var scenarios: Array[Dictionary] = []
	var ids := {}
	var seeds := {}
	var family_counts := {}
	var difficulty_counts := {}
	var personality_counts := {}
	for index in raw_scenarios.size():
		var raw: Variant = raw_scenarios[index]
		if not (raw is Dictionary):
			return _error("manifest_row", "row %d is not an object" % index)
		var row: Dictionary = raw
		var failure := _validate_row(row, index)
		if not failure.is_empty():
			return _error("manifest_row", failure)
		var id := str(row["id"])
		var seed := int(row["seed"])
		if ids.has(id):
			return _error("duplicate_id", "duplicate scenario id: %s" % id)
		if seeds.has(seed):
			return _error("duplicate_seed", "duplicate scenario seed: %d" % seed)
		ids[id] = true
		seeds[seed] = true
		family_counts[str(row["family"])] = int(family_counts.get(str(row["family"]), 0)) + 1
		difficulty_counts[str(row["difficulty"])] = int(difficulty_counts.get(str(row["difficulty"]), 0)) + 1
		personality_counts[str(row["personality"])] = int(personality_counts.get(str(row["personality"]), 0)) + 1
		scenarios.append(row.duplicate(true))
	for family in FAMILIES:
		if int(family_counts.get(family, 0)) != 9:
			return _error("family_count", "%s count must be nine" % family)
	for difficulty in DIFFICULTIES:
		if int(difficulty_counts.get(difficulty, 0)) != 9:
			return _error("difficulty_count", "%s count must be nine" % difficulty)
	for personality in PERSONALITIES:
		if int(personality_counts.get(personality, 0)) != 9:
			return _error("personality_count", "%s count must be nine" % personality)
	if require_committed_identity:
		for index in ROW_COUNT:
			var expected_seed := 9907 + index * 37
			if int(scenarios[index]["seed"]) != expected_seed \
					or str(scenarios[index]["id"]) != "m4b3.holdout.%d" % expected_seed:
				return _error("committed_identity", "row %d does not match the committed id/seed sequence" % index)
	var disjoint := _validate_disjointness(document, seeds)
	if not bool(disjoint.get("ok", false)):
		return disjoint
	return {"ok": true, "manifest": document.duplicate(true), "scenarios": scenarios,
		"sha256": actual_digest, "family_counts": family_counts,
		"difficulty_counts": difficulty_counts, "personality_counts": personality_counts,
		"corpus_seed_count": disjoint["corpus_seed_count"]}


static func _validate_row(row: Dictionary, index: int) -> String:
	var id := str(row.get("id", ""))
	if id.is_empty():
		return "row %d has an empty id" % index
	if not _integer(row.get("seed"), 0):
		return "row %d seed must be a nonnegative integer" % index
	if str(row.get("family", "")) not in FAMILIES:
		return "row %d has an unknown family" % index
	if str(row.get("difficulty", "")) not in DIFFICULTIES:
		return "row %d has an unknown difficulty" % index
	if str(row.get("personality", "")) not in PERSONALITIES:
		return "row %d has an unknown personality" % index
	if not _finite(row.get("station_m")):
		return "row %d station_m must be finite" % index
	var station := float(row["station_m"])
	if station <= 0.0 or station >= 1000.0:
		return "row %d station_m must be inside the 1000 m fixture" % index
	if not _finite(row.get("first_opponent_gap_m")) or float(row["first_opponent_gap_m"]) <= 0.0:
		return "row %d first_opponent_gap_m must be finite and positive" % index
	var expected_direction := "behind" if str(row["family"]) == "faster_pursuer" else "ahead"
	if str(row.get("first_opponent_gap_direction", "")) != expected_direction:
		return "row %d gap direction must be %s" % [index, expected_direction]
	var has_corridor := row.has("corridor_fraction")
	var has_edge := row.has("off_corridor_edge_m")
	if has_corridor == has_edge:
		return "row %d must contain exactly one placement field" % index
	if has_corridor:
		if str(row["family"]) == "off_line_recovery":
			return "row %d off_line_recovery cannot use on-corridor placement" % index
		if not _finite(row["corridor_fraction"]) or absf(float(row["corridor_fraction"])) > 1.0:
			return "row %d corridor_fraction must be finite and in [-1,1]" % index
	else:
		if str(row["family"]) != "off_line_recovery":
			return "row %d non-recovery family cannot use off-corridor placement" % index
		if not _finite(row["off_corridor_edge_m"]) or float(row["off_corridor_edge_m"]) == 0.0:
			return "row %d off_corridor_edge_m must be finite and nonzero" % index
		if not _number_equal(absf(float(row["off_corridor_edge_m"])), 0.8):
			return "row %d off_corridor_edge_m magnitude must be exactly 0.8" % index
	return ""


static func _validate_disjointness(document: Dictionary, holdout_seeds: Dictionary) -> Dictionary:
	var spec: Variant = document.get("seed_disjointness")
	if not (spec is Dictionary):
		return _error("seed_disjointness", "seed_disjointness must be an object")
	var training_seeds: Variant = spec.get("training_seeds")
	if not (training_seeds is Array) or training_seeds.size() != 2:
		return _error("seed_disjointness", "training seed list is absent or incomplete")
	var corpus_seeds := {}
	for value in training_seeds:
		if not _integer(value, 0):
			return _error("seed_disjointness", "training seeds must be nonnegative integers")
		var seed := int(value)
		corpus_seeds[seed] = true
		if holdout_seeds.has(seed):
			return _error("seed_leak", "holdout seed %d is a training seed" % seed)
	for key in ["committed_train", "committed_validation"]:
		var entry: Variant = spec.get(key)
		if not (entry is Dictionary):
			return _error("seed_disjointness", "%s corpus entry is absent" % key)
		var path := str(entry.get("path", ""))
		var expected_hash := str(entry.get("sha256", ""))
		var expected_seeds: Variant = entry.get("seeds")
		if path.is_empty() or expected_hash.length() != 64 or not (expected_seeds is Array):
			return _error("seed_disjointness", "%s corpus contract is incomplete" % key)
		var actual_hash := FileAccess.get_sha256(path)
		if actual_hash != expected_hash:
			return _error("corpus_digest", "%s SHA-256 mismatch" % key)
		var parsed_seeds := _read_corpus_seeds(path)
		if parsed_seeds.is_empty():
			return _error("corpus_seeds", "%s contains no scenario seeds" % key)
		var declared := {}
		for value in expected_seeds:
			if not _integer(value, 0):
				return _error("seed_disjointness", "%s declared seeds must be integers" % key)
			declared[int(value)] = true
		if parsed_seeds != declared:
			return _error("corpus_seeds", "%s declared seeds do not match actual rows" % key)
		for seed in parsed_seeds:
			corpus_seeds[seed] = true
			if holdout_seeds.has(seed):
				return _error("seed_leak", "holdout seed %d appears in %s" % [seed, key])
	var overlap: Variant = spec.get("overlap")
	if not (overlap is Array) or not overlap.is_empty():
		return _error("seed_disjointness", "declared overlap must be empty")
	return {"ok": true, "corpus_seed_count": corpus_seeds.size()}


static func _read_corpus_seeds(path: String) -> Dictionary:
	if _corpus_seeds.has(path):
		return _corpus_seeds[path].duplicate()
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var seeds := {}
	var line_number := 0
	while not file.eof_reached():
		var line := file.get_line()
		line_number += 1
		if line.is_empty():
			continue
		var row: Variant = JSON.parse_string(line)
		if not (row is Dictionary) or not _integer(row.get("scenario_seed"), 0):
			file.close()
			return {}
		seeds[int(row["scenario_seed"])] = true
	file.close()
	_corpus_seeds[path] = seeds.duplicate()
	return seeds


static func _verify_hash_entry(value: Variant, label: String) -> String:
	if not (value is Dictionary):
		return "%s hash entry is absent" % label
	var entry: Dictionary = value
	var path := str(entry.get("path", ""))
	var expected := str(entry.get("sha256", ""))
	if path.is_empty() or expected.length() != 64 or not FileAccess.file_exists(path):
		return "%s hash entry is incomplete" % label
	if FileAccess.get_sha256(path) != expected:
		return "%s SHA-256 mismatch: %s" % [label, path]
	return ""


static func _sanitize_nonfinite(value: Variant) -> void:
	if value is Dictionary:
		for key in value.keys():
			if typeof(value[key]) in [TYPE_INT, TYPE_FLOAT] and not is_finite(float(value[key])):
				value[key] = null
			else:
				_sanitize_nonfinite(value[key])
	elif value is Array:
		for index in value.size():
			if typeof(value[index]) in [TYPE_INT, TYPE_FLOAT] and not is_finite(float(value[index])):
				value[index] = null
			else:
				_sanitize_nonfinite(value[index])


static func _finite(value: Variant) -> bool:
	if not (typeof(value) in [TYPE_INT, TYPE_FLOAT]):
		return false
	return is_finite(float(value))


static func _integer(value: Variant, minimum: int) -> bool:
	if not _finite(value):
		return false
	var number := float(value)
	return number >= float(minimum) and is_equal_approx(number, floorf(number))


static func _number_equal(value: Variant, expected: float) -> bool:
	return _finite(value) and absf(float(value) - expected) <= 1.0e-9


static func _is_sha256(value: String) -> bool:
	if value.length() != 64:
		return false
	for index in 64:
		if not "0123456789abcdef".contains(value[index]):
			return false
	return true


static func _error(code: String, detail: String) -> Dictionary:
	return {"ok": false, "error": code, "detail": detail}
