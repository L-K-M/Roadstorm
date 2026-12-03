extends SceneTree
## Invalid-recipe fail-closed probe. The validator helper must reject a recipe
## with seven cars before any world or adapter call is possible.

const Validator := preload("res://tools/jolt_full_race_lab/validate_jolt_full_race_lab.gd")


func _initialize() -> void:
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/jolt_full_race_lab/recipe.json"))
	recipe.cars_per_world = 7
	var reason := Validator.validate_recipe(recipe)
	var refused := reason == "invalid car count"
	print("JOLT_FULL_FAILURE_PROBE ", JSON.stringify({
		"pass": refused, "expected_validator_refusal": true, "reason": reason,
		"worlds_created": 0, "adapter_calls": 0,
	}))
	print("CHECKS_TOTAL=1 CHECKS_FAILED=", 0 if refused else 1)
	quit(0 if refused else 1)
