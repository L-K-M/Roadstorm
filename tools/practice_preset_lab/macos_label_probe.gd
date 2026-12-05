extends SceneTree
func _initialize() -> void:
	var name := DisplayServer.get_name()
	var layout := DisplayServer.keyboard_get_current_layout()
	var valid := name.to_lower() == "macos" and layout >= 0
	for code in [Key.KEY_W, Key.KEY_Y, Key.KEY_Z, Key.KEY_ESCAPE]:
		var expected := OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(code))
		var actual := PracticeKeyboardPreset.label_for_physical(code)
		print("LABEL_PROBE ", JSON.stringify({"code": code, "expected": expected, "actual": actual}))
		valid = valid and not expected.is_empty() and expected == actual
	print("DISPLAY_PROBE ", JSON.stringify({"display": name, "layout_index": layout, "pass": valid}))
	quit(0 if valid else 1)
