extends SceneTree
func _initialize() -> void:
	var name := DisplayServer.get_name()
	var layout := DisplayServer.keyboard_get_current_layout()
	var valid := name.to_lower() == "macos" and layout >= 0
	# Layout-dependent letters follow the active layout; Escape is always "Esc".
	for code in [Key.KEY_W, Key.KEY_Y, Key.KEY_Z, Key.KEY_ESCAPE]:
		var expected := "Esc" if code == Key.KEY_ESCAPE else OS.get_keycode_string(DisplayServer.keyboard_get_label_from_physical(code))
		var actual := BindingLabels.key_label(code)
		print("LABEL_PROBE ", JSON.stringify({"code": code, "expected": expected, "actual": actual}))
		valid = valid and not expected.is_empty() and expected == actual
	print("DISPLAY_PROBE ", JSON.stringify({"display": name, "layout_index": layout, "pass": valid}))
	quit(0 if valid else 1)
