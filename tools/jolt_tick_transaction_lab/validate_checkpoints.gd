extends SceneTree

const Car := preload("res://src/simulation/car_state.gd")
const Rules := preload("res://src/race/race_rules.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	_run()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("CHECKPOINT_FIELDS_FAIL ", label)

func _seed(object: Object) -> Dictionary:
	var values := {}
	for property in object.get_property_list():
		var name := str(property["name"])
		if (int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var old: Variant = object.get(name)
		var value: Variant
		match typeof(old):
			TYPE_BOOL: value = not old
			TYPE_INT: value = int(old) + 17
			TYPE_FLOAT: value = float(old) + 1.25
			TYPE_STRING: value = "sentinel_" + name
			TYPE_STRING_NAME: value = StringName("sentinel_" + name)
			TYPE_VECTOR2: value = Vector2(1.25, -2.5)
			_:
				check(false, "unsupported script-field type for " + name)
				continue
		object.set(name, value)
		values[name] = value
	return values

func _run() -> void:
	var original := Car.new()
	var car_values := _seed(original)
	check(car_values.size() >= 15, "car field inventory is nonempty")
	var restored := Car.new()
	restored.assign_from(original)
	for name in car_values:
		check(restored.get(name) == car_values[name], "car field copied: " + name)
	var rules := Rules.new()
	var state = rules._get_or_create_state("tracked")
	var rule_values := _seed(state)
	check(rule_values.size() >= 25, "rules field inventory is nonempty")
	rules._last_decisions = {"previous": 9}
	var decisions = rules._last_decisions
	var checkpoint := Rules.TickCheckpoint.new()
	rules.checkpoint_tick(checkpoint)
	_seed(state)
	rules._car_states.erase("tracked")
	rules._get_or_create_state("new")
	rules._last_decisions = {"changed": 10}
	rules.restore_tick(checkpoint)
	check(rules._car_states.has("tracked") and rules._car_states["tracked"] == state and not rules._car_states.has("new"),
		"rule membership and state identity restored")
	check(is_same(rules._last_decisions, decisions), "decision dictionary identity restored")
	for name in rule_values:
		check(state.get(name) == rule_values[name], "rule field restored: " + name)
	print("CHECKPOINT_FIELDS_SUMMARY ", JSON.stringify({"checks": checks, "failed": failures.size(), "failures": failures, "car_fields": car_values.size(), "rule_fields": rule_values.size(), "pass": failures.is_empty()}))
	quit(0 if failures.is_empty() else 1)
