extends SceneTree
## Validate committed corpus and replay its first scenario byte-for-byte.

const Contract := preload("res://tools/demonstration_lab/corpus_contract.gd")
const Generator := preload("res://tools/demonstration_lab/generate_corpus.gd")
const CORPUS := "res://tools/demonstration_lab/classic_demonstrations.jsonl"


class Checks extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	func check(p_ok: bool, p_message: String) -> void:
		checks += 1
		if not p_ok:
			failures.append(p_message)
	func result() -> Dictionary:
		return {"case": name, "checks": checks, "checks_failed": failures.size(),
			"pass": failures.is_empty(), "failures": failures.duplicate()}


func _init() -> void:
	var cases: Array[Checks] = []
	for name in ["manifest_and_engine", "record_contract", "coverage_and_temporal_links", "first_scenario_replay"]:
		var item := Checks.new()
		item.name = name
		cases.append(item)
	var file := FileAccess.open(CORPUS, FileAccess.READ)
	cases[0].check(file != null, "corpus file opens")
	if file == null:
		_finish(cases, 0)
		return
	cases[0].check(file.get_length() > 0, "corpus is nonempty")
	cases[0].check(FileAccess.file_exists("res://tools/demonstration_lab/schema.json"), "JSON schema exists")
	var version := String(Engine.get_version_info()["string"])
	cases[0].check(String(Engine.get_version_info().get("hash", "")).begins_with("ed1daf0bf") and int(Engine.get_version_info().get("major", 0)) == 4 and int(Engine.get_version_info().get("minor", 0)) == 7 and int(Engine.get_version_info().get("patch", 0)) == 2, "pinned engine")
	var schema_text := FileAccess.get_file_as_string("res://tools/demonstration_lab/schema.json")
	var schema = JSON.parse_string(schema_text)
	cases[0].check(schema is Dictionary and schema.get("properties", {}).get("schema", {}).get("const", "") == Contract.SCHEMA, "schema identifier agrees")
	var meta = JSON.parse_string(FileAccess.get_file_as_string(CORPUS + ".meta.json"))
	cases[0].check(meta is Dictionary, "metadata parses")
	var records: Array[Dictionary] = []
	var coverage := {}
	var expected_tick := -1
	var expected_seed := -1
	var expected_difficulty := ""
	var expected_personality := ""
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var parsed = JSON.parse_string(line)
		if not (parsed is Dictionary):
			cases[1].check(false, "line is not an object")
			continue
		records.append(parsed)
		var error := Contract.validate(parsed)
		cases[1].check(error.is_empty(), "record %d: %s" % [records.size(), error])
		var key := "%d/%s/%s" % [parsed["scenario_seed"], parsed["difficulty"], parsed["personality"]]
		coverage[key] = int(coverage.get(key, 0)) + 1
		if expected_seed >= 0 and (int(parsed["scenario_seed"]) != expected_seed or str(parsed["difficulty"]) != expected_difficulty or str(parsed["personality"]) != expected_personality):
			expected_tick = -1
		if expected_tick < 0:
			cases[2].check(int(parsed["episode_step"]) == 0 and int(parsed["tick"]) == 0, "scenario starts at tick/step zero")
		else:
			cases[2].check(int(parsed["tick"]) == expected_tick, "pre-action ticks are contiguous")
			cases[2].check(int(parsed["next_observation"]["sampled_tick"]) > expected_tick, "next observation advances")
			cases[2].check(int(parsed["next_observation"]["sampled_tick"]) - expected_tick <= 12, "bridge consumes at most one decision")
		expected_tick = int(parsed["next_observation"]["sampled_tick"])
		expected_seed = int(parsed["scenario_seed"])
		expected_difficulty = str(parsed["difficulty"])
		expected_personality = str(parsed["personality"])
	if meta is Dictionary:
		cases[0].check(meta.get("corpus_sha256", "") == Contract.file_sha256(CORPUS), "metadata corpus hash")
		cases[0].check(int(meta.get("transitions", -1)) == records.size(), "metadata transition count")
		cases[0].check(meta.get("godot", {}).get("hash", "") == Engine.get_version_info().get("hash", ""), "metadata engine")
	cases[1].check(records.size() > 0, "has transitions")
	for seed in Generator.SEEDS:
		for difficulty in Generator.DIFFICULTIES:
			for personality in Generator.PERSONALITIES:
				cases[2].check(coverage.has("%d/%s/%s" % [seed, difficulty, personality]), "scenario coverage %d/%s/%s" % [seed, difficulty, personality])
	var replay: Array[Dictionary] = Generator.Collector.new().scenario(Generator.SEEDS[0], "rookie", "cautious", Generator.DEFAULT_STEPS)
	var replay_count := mini(replay.size(), records.size())
	for index in range(replay_count):
		cases[3].check(JSON.stringify(JSON.parse_string(JSON.stringify(replay[index]))) == JSON.stringify(JSON.parse_string(JSON.stringify(records[index]))), "replay record %d" % index)
	cases[3].check(replay_count > 0, "replay produced records")
	_finish(cases, records.size())


func _finish(p_cases: Array[Checks], p_count: int) -> void:
	var checks := 0
	var failed := 0
	var passed := 0
	for item in p_cases:
		checks += item.checks
		failed += item.failures.size()
		passed += 1 if item.failures.is_empty() else 0
		print("DEMONSTRATION_VALIDATION_CASE " + JSON.stringify(item.result()))
	print("DEMONSTRATION_VALIDATION_SUMMARY " + JSON.stringify({"pass": failed == 0,
		"cases": p_cases.size(), "cases_passed": passed, "checks": checks,
		"checks_failed": failed, "transitions": p_count}))
	quit(0 if failed == 0 else 1)
