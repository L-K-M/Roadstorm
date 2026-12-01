extends SceneTree
## Validate the committed corpus, whole-group splits, and deterministic replay.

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


func _equivalent(p_left: Variant, p_right: Variant) -> bool:
	# JSON parsing changes integer types to floats, and Godot's float serializer
	# can move the final binary64 digit on a round trip. Counts remain exact;
	# replay numeric fields allow only a tight relative round-trip tolerance.
	if (typeof(p_left) == TYPE_INT or typeof(p_left) == TYPE_FLOAT) and (typeof(p_right) == TYPE_INT or typeof(p_right) == TYPE_FLOAT):
		var left := float(p_left)
		var right := float(p_right)
		return absf(left - right) <= 1.0e-12 * maxf(1.0, maxf(absf(left), absf(right)))
	if typeof(p_left) != typeof(p_right):
		return false
	if p_left is Dictionary:
		if p_left.size() != p_right.size():
			return false
		for key in p_left:
			if not p_right.has(key) or not _equivalent(p_left[key], p_right[key]):
				return false
		return true
	if p_left is Array:
		if p_left.size() != p_right.size():
			return false
		for index in range(p_left.size()):
			if not _equivalent(p_left[index], p_right[index]):
				return false
		return true
	return p_left == p_right


func _read_records(p_path: String, p_checks: Checks) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	var file := FileAccess.open(p_path, FileAccess.READ)
	if file == null:
		p_checks.check(false, "cannot open " + p_path)
		return records
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			records.append(parsed)
		else:
			p_checks.check(false, "non-object JSON line")
	file.close()
	return records


func _init() -> void:
	var cases: Array[Checks] = []
	for name in ["manifest_and_engine", "record_contract", "minimum_and_balanced_coverage", "temporal_links", "scenario_family_opportunities", "disjoint_split_manifests", "first_scenario_replay", "negative_contract_probe"]:
		var item := Checks.new()
		item.name = name
		cases.append(item)
	var records := _read_records(CORPUS, cases[1])
	if records.is_empty():
		cases[1].check(false, "corpus is empty")
		_finish(cases, 0)
		return
	cases[0].check(FileAccess.file_exists("res://tools/demonstration_lab/schema.json"), "JSON schema exists")
	var version: Dictionary = Engine.get_version_info()
	cases[0].check(String(version["string"]).begins_with("4.7.2") and String(version.get("hash", "")).begins_with("ed1daf0bf"), "pinned engine")
	var schema = JSON.parse_string(FileAccess.get_file_as_string("res://tools/demonstration_lab/schema.json"))
	cases[0].check(schema is Dictionary and schema.get("properties", {}).get("schema", {}).get("const", "") == Contract.SCHEMA, "schema identifier agrees")
	var meta = JSON.parse_string(FileAccess.get_file_as_string(CORPUS + ".meta.json"))
	cases[0].check(meta is Dictionary, "metadata parses")
	if not (meta is Dictionary):
		_finish(cases, records.size())
		return
	cases[0].check(meta.get("corpus_sha256", "") == Contract.file_sha256(CORPUS), "metadata corpus hash")
	cases[0].check(FileAccess.get_file_as_bytes(CORPUS).size() < 100000000, "corpus below GitHub 100 MB file limit")
	cases[0].check(Generator.SEEDS.size() % Generator.SPLIT_NAMES.size() == 0, "seed matrix divides evenly across splits")
	cases[0].check(int(meta.get("transitions", -1)) == records.size(), "metadata transition count")
	cases[0].check(meta.get("godot", {}).get("hash", "") == version.get("hash", ""), "metadata engine")
	cases[0].check(int(meta.get("scenario_count", -1)) == Generator.SEEDS.size() * Generator.FAMILIES.size() * 9, "metadata scenario count")
	cases[0].check(int(meta.get("scenario_group_count", -1)) == Generator.SEEDS.size() * Generator.FAMILIES.size(), "metadata group count")
	cases[0].check(int(meta.get("teacher_refusals", -1)) == 0 and int(meta.get("rejected_steps", -1)) == 0 and int(meta.get("contract_failures", -1)) == 0, "generation had no failures")
	var coverage := {}
	var group_counts := {}
	var scenario_counts := {}
	var decisions := {}
	var family_decisions := {}
	var scenario_decisions := {}
	var expected_group := ""
	var expected_pair := ""
	var expected_tick := -1
	var scenario_start := 0
	for index in range(records.size()):
		var row: Dictionary = records[index]
		var error := Contract.validate(row)
		cases[1].check(error.is_empty(), "record %d: %s" % [index + 1, error])
		var pair := "%s/%s" % [row["difficulty"], row["personality"]]
		coverage[pair] = int(coverage.get(pair, 0)) + 1
		var group := str(row.get("scenario_id", ""))
		group_counts[group] = int(group_counts.get(group, 0)) + 1
		var scenario := "%s/%s" % [group, pair]
		scenario_counts[scenario] = int(scenario_counts.get(scenario, 0)) + 1
		decisions[row["planner_decision"]] = int(decisions.get(row["planner_decision"], 0)) + 1
		var family := str(row.get("scenario_family", ""))
		var fkey := "%s/%s" % [family, row["planner_decision"]]
		family_decisions[fkey] = int(family_decisions.get(fkey, 0)) + 1
		if not scenario_decisions.has(scenario):
			scenario_decisions[scenario] = {}
		var scenario_counts_by_decision: Dictionary = scenario_decisions[scenario]
		scenario_counts_by_decision[row["planner_decision"]] = int(scenario_counts_by_decision.get(row["planner_decision"], 0)) + 1
		if group != expected_group or pair != expected_pair:
			expected_tick = -1
			scenario_start = index
			cases[3].check(int(row["episode_step"]) == 0 and int(row["tick"]) == 0, "scenario starts at tick/step zero: " + group + "/" + pair)
		else:
			cases[3].check(int(row["episode_step"]) == index - scenario_start, "episode steps contiguous")
			cases[3].check(int(row["tick"]) == expected_tick, "pre-action ticks contiguous")
			cases[3].check(int(row["next_observation"]["sampled_tick"]) == expected_tick + 12, "bridge consumes exactly one decision")
		expected_tick = int(row["next_observation"]["sampled_tick"])
		expected_group = group
		expected_pair = pair
	cases[1].check(_equivalent(meta.get("decisions", {}), decisions), "metadata decision counts")
	cases[1].check(_equivalent(meta.get("coverage", {}), coverage), "metadata coverage counts")
	cases[2].check(records.size() >= Generator.MIN_TRANSITIONS, "at least 20,000 legal transitions")
	for difficulty in Generator.DIFFICULTIES:
		for personality in Generator.PERSONALITIES:
			var pair := "%s/%s" % [difficulty, personality]
			cases[2].check(int(coverage.get(pair, 0)) == Generator.SEEDS.size() * Generator.FAMILIES.size() * Generator.DEFAULT_STEPS, "balanced transitions for " + pair)
	for seed in Generator.SEEDS:
		for family in Generator.FAMILIES:
			var group := "%d/%s" % [seed, family]
			cases[2].check(int(group_counts.get(group, 0)) == 9 * Generator.DEFAULT_STEPS, "complete group " + group)
			for difficulty in Generator.DIFFICULTIES:
				for personality in Generator.PERSONALITIES:
					var scenario := "%s/%s/%s" % [group, difficulty, personality]
					cases[2].check(int(scenario_counts.get(scenario, 0)) == Generator.DEFAULT_STEPS, "complete scenario " + scenario)
	for decision in decisions:
		cases[4].check(decision in ["follow_line", "overtake_left", "overtake_right", "defend", "recover", "follow_leader"], "known decision: " + str(decision))
	cases[4].check(int(decisions.get("follow_line", 0)) > 0, "follow-line decisions represented")
	cases[4].check(int(decisions.get("recover", 0)) > 0, "recovery decisions represented")
	cases[4].check(_equivalent(meta.get("scenario_decisions", {}), scenario_decisions), "metadata per-scenario decision counts")
	var expected_gaps: Array[Dictionary] = []
	var expected_by_family := {"slower_lead": ["overtake_left", "overtake_right"],
		"faster_pursuer": ["defend"], "off_line_recovery": ["recover"]}
	for scenario in scenario_decisions:
		var parts := String(scenario).split("/")
		if parts.size() < 2:
			cases[4].check(false, "invalid scenario identity: " + scenario)
			continue
		var family: String = parts[1]
		var counts: Dictionary = scenario_decisions[scenario]
		if not expected_by_family.has(family):
			cases[4].check(false, "unknown scenario family: " + family)
			continue
		for decision in expected_by_family[family]:
			if int(counts.get(decision, 0)) == 0:
				expected_gaps.append({"scenario": scenario, "family": family, "missing_decision": decision})
	cases[4].check(_equivalent(meta.get("opportunity_gaps", []), expected_gaps), "metadata explicitly records every missing family opportunity")
	for family in Generator.FAMILIES:
		cases[4].check(int(family_decisions.get("%s/recover" % family, 0)) + int(family_decisions.get("%s/overtake_left" % family, 0)) + int(family_decisions.get("%s/overtake_right" % family, 0)) + int(family_decisions.get("%s/defend" % family, 0)) + int(family_decisions.get("%s/follow_line" % family, 0)) + int(family_decisions.get("%s/follow_leader" % family, 0)) > 0, "family represented: " + family)
	var manifest: Dictionary = meta.get("manifest", {})
	cases[5].check(manifest.get("schema", "") == "roadstorm.demonstrations.splits.v3", "split manifest schema")
	var group_owner := {}
	var seed_owner := {}
	var split_rows := {}
	cases[5].check(manifest.get("groups", {}).size() == Generator.SEEDS.size() * Generator.FAMILIES.size(), "manifest covers every scenario group")
	for group in manifest.get("groups", {}):
		var entry: Dictionary = manifest["groups"][group]
		cases[5].check(entry.get("rank_sha256", "") == Contract.string_sha256(group), "manifest group rank: " + group)
		cases[5].check(entry.get("split", "") in Generator.SPLIT_NAMES, "manifest group split: " + group)
	for split_name in Generator.SPLIT_NAMES:
		var split: Dictionary = manifest.get("splits", {}).get(split_name, {})
		var split_path: String = split.get("path", "")
		cases[5].check(not split_path.is_empty() and FileAccess.file_exists(split_path), "split file exists: " + split_name)
		var rows := _read_records(split_path, cases[5])
		split_rows[split_name] = rows
		cases[5].check(rows.size() == int(split.get("transitions", -1)), "split count: " + split_name)
		cases[5].check(Contract.file_sha256(split_path) == split.get("corpus_sha256", ""), "split hash: " + split_name)
		cases[5].check(FileAccess.get_file_as_bytes(split_path).size() == int(split.get("corpus_bytes", -1)), "split bytes: " + split_name)
		var seeds := {}
		var seed_group_counts := {}
		var groups := {}
		var pairs := {}
		var families := {}
		for row in rows:
			var group := str(row.get("scenario_id", ""))
			groups[group] = true
			var seed := int(row["scenario_seed"])
			seeds[seed] = true
			seed_group_counts[seed] = int(seed_group_counts.get(seed, 0)) + 1
			var pair := "%s/%s" % [row["difficulty"], row["personality"]]
			pairs[pair] = int(pairs.get(pair, 0)) + 1
			var family := str(row.get("scenario_family", ""))
			families[family] = int(families.get(family, 0)) + 1
			if group_owner.has(group):
				cases[5].check(group_owner[group] == split_name, "group appears in only one split: " + group)
			else:
				group_owner[group] = split_name
				if seed_owner.has(seed):
					cases[5].check(seed_owner[seed] == split_name, "seed appears in only one split: " + str(seed))
				else:
					seed_owner[seed] = split_name
		cases[5].check(groups.size() == Generator.SEEDS.size() / Generator.SPLIT_NAMES.size() * Generator.FAMILIES.size(), "whole groups per split: " + split_name)
		cases[5].check(seeds.size() == Generator.SEEDS.size() / Generator.SPLIT_NAMES.size(), "seed count per split: " + split_name)
		for seed in seed_group_counts:
			cases[5].check(int(seed_group_counts[seed]) == Generator.FAMILIES.size() * 9 * Generator.DEFAULT_STEPS, "all families for seed %d in %s" % [seed, split_name])
		var actual_seed_list := seeds.keys()
		actual_seed_list.sort()
		cases[5].check(_equivalent(actual_seed_list, split.get("scenario_seeds", [])), "actual split seed list: " + split_name)
		cases[5].check(pairs.size() == 9, "all difficulty/personality pairs per split: " + split_name)
		cases[5].check(families.size() == Generator.FAMILIES.size(), "all scenario families per split: " + split_name)
		cases[5].check(_equivalent(split.get("scenario_family_counts", {}), families), "manifest family counts: " + split_name)
		var expected_groups := []
		var expected_seeds := {}
		for group in manifest.get("groups", {}):
			if String(manifest["groups"][group]["split"]) == split_name:
				expected_groups.append(group)
				expected_seeds[int(manifest["groups"][group]["scenario_seed"])] = true
		expected_groups.sort()
		var expected_seed_list := expected_seeds.keys()
		expected_seed_list.sort()
		cases[5].check(split.get("groups", []) == expected_groups, "manifest group list: " + split_name)
		cases[5].check(_equivalent(split.get("scenario_seeds", []), expected_seed_list), "manifest seed list: " + split_name)
		cases[5].check(_equivalent(split.get("difficulty_personality_counts", {}), pairs), "manifest pair counts: " + split_name)
		for pair in pairs:
			cases[5].check(int(pairs[pair]) == Generator.SEEDS.size() / Generator.SPLIT_NAMES.size() * Generator.FAMILIES.size() * Generator.DEFAULT_STEPS, "balanced split pair %s/%s" % [split_name, pair])
		for family in Generator.FAMILIES:
			cases[5].check(int(families.get(family, 0)) == Generator.SEEDS.size() / Generator.SPLIT_NAMES.size() * 9 * Generator.DEFAULT_STEPS, "balanced split family %s/%s" % [split_name, family])
	cases[5].check(seed_owner.size() == Generator.SEEDS.size(), "manifest covers every seed exactly once")
	var combined: Array[Dictionary] = []
	for split_name in Generator.SPLIT_NAMES:
		for row in split_rows.get(split_name, []):
			combined.append(row)
	# Observation IDs repeat across independently reset scenarios. Include the
	# scenario and pair in the sort key so equal IDs do not make ordering ambiguous.
	combined.sort_custom(func(a, b): return _row_key(a) < _row_key(b))
	var corpus_sorted := records.duplicate()
	corpus_sorted.sort_custom(func(a, b): return _row_key(a) < _row_key(b))
	cases[5].check(JSON.stringify(combined) == JSON.stringify(corpus_sorted), "manifests exactly partition the corpus")
	var replay: Array[Dictionary] = Generator.Collector.new().scenario(Generator.SEEDS[0], "rookie", "cautious", "slower_lead", Generator.DEFAULT_STEPS)
	for index in range(mini(replay.size(), Generator.DEFAULT_STEPS)):
		cases[6].check(_equivalent(replay[index], records[index]), "replay record %d" % index)
	cases[6].check(replay.size() == Generator.DEFAULT_STEPS, "replay produced the committed prefix length")
	var mutations: Array[Dictionary] = []
	var bad_schema := records[0].duplicate(true)
	bad_schema["schema"] = "wrong"
	mutations.append(bad_schema)
	var bad_feature := records[0].duplicate(true)
	bad_feature["observation"]["feature_vector"][0] = 2.0
	mutations.append(bad_feature)
	var bad_action := records[0].duplicate(true)
	bad_action["action"][0] = -2.0
	mutations.append(bad_action)
	var bad_mask := records[0].duplicate(true)
	bad_mask["observation"]["masks"]["neighbor_slots"] = []
	mutations.append(bad_mask)
	var bad_absent := records[0].duplicate(true)
	var absent_slot := 0
	while absent_slot < 4 and float(bad_absent["observation"]["masks"]["neighbor_slots"][absent_slot]) != 0.0:
		absent_slot += 1
	if absent_slot < 4:
		bad_absent["observation"]["feature_vector"][27 + absent_slot * 6] = 0.25
		mutations.append(bad_absent)
	var bad_temporal := records[0].duplicate(true)
	bad_temporal["next_observation"]["sampled_tick"] = int(bad_temporal["observation"]["sampled_tick"])
	mutations.append(bad_temporal)
	var bad_decision := records[0].duplicate(true)
	bad_decision["planner_decision"] = "invented"
	mutations.append(bad_decision)
	var bad_group := records[0].duplicate(true)
	bad_group["scenario_id"] = "99999/slower_lead"
	mutations.append(bad_group)
	var missing_id := records[0].duplicate(true)
	missing_id.erase("scenario_id")
	mutations.append(missing_id)
	var missing_family := records[0].duplicate(true)
	missing_family.erase("scenario_family")
	mutations.append(missing_family)
	for index in range(mutations.size()):
		var mutation: Dictionary = mutations[index]
		var mutation_error := Contract.validate(mutation)
		cases[7].check(not mutation_error.is_empty(), "negative contract input %d rejected: %s" % [index, mutation_error])
	_finish(cases, records.size())


func _row_key(p_row: Dictionary) -> String:
	return "%s/%s/%s/%08d" % [p_row.get("scenario_id", ""), p_row.get("difficulty", ""), p_row.get("personality", ""), int(p_row.get("episode_step", -1))]


func _finish(p_cases: Array[Checks], p_count: int) -> void:
	var checks := 0
	var failed := 0
	var passed := 0
	for index in range(p_cases.size()):
		var item: Checks = p_cases[index]
		checks += item.checks
		failed += item.failures.size()
		if item.failures.is_empty():
			passed += 1
		print("DEMONSTRATION_VALIDATION_CASE " + JSON.stringify(item.result()))
	print("DEMONSTRATION_VALIDATION_SUMMARY " + JSON.stringify({"pass": failed == 0,
		"cases": p_cases.size(), "cases_passed": passed, "checks": checks,
		"checks_failed": failed, "transitions": p_count}))
	quit(0 if failed == 0 else 1)
