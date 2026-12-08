extends SceneTree
## Offline reader, negative controls and menu integration checks.

const Screen := preload("res://src/presentation/licenses_screen.gd")
const PackedScreen := preload("res://scenes/licenses.tscn")
const INDEX_PATH := "res://licenses/notices/index.json"
const EXPECTED_INDEXED_NOTICES := 72
const EXPECTED_VISIBLE_NOTICES := EXPECTED_INDEXED_NOTICES + 5
const ProjectNoticePaths := [Screen.PROJECT_LICENSE_PATH, Screen.CC0_PATH, Screen.GODOT_LICENSE_PATH, Screen.INVENTORY_PATH]
var checks := 0
var failures: Array[String] = []
var index: Dictionary = {}
var real_loader: Callable
var spawned: Array[Node] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		print("[licenses-lab] FAIL: ", message)


func _run() -> void:
	root.content_scale_size = Vector2i(960, 540)
	real_loader = Callable(Screen, "_read_committed")
	index = JSON.parse_string(FileAccess.get_file_as_string(INDEX_PATH))
	_check(index is Dictionary and index.get("record_count") == EXPECTED_INDEXED_NOTICES, "committed index contains all expected records")
	await _verify_committed()
	await _verify_negative_controls()
	await _verify_navigation()
	await _verify_menu()
	for node in spawned:
		if is_instance_valid(node) and node.get_script() == Screen:
			node._resource_loader = Callable()
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		if is_instance_valid(node):
			node.free()
	spawned.clear()
	real_loader = Callable()
	await process_frame
	await process_frame
	if is_instance_valid(current_scene):
		var final_scene := current_scene
		root.remove_child(final_scene)
		if is_instance_valid(final_scene):
			final_scene.free()
	await process_frame
	current_scene = null
	var passed := failures.is_empty()
	print("LICENSES_HEADLESS_SUMMARY ", JSON.stringify({"pass": passed, "checks": checks, "checks_failed": failures.size(), "failures": failures, "indexed_records": index.get("record_count", -1)}))
	quit(0 if passed else 1)


func _spawn_screen(loader: Callable = Callable(), index_text := "") -> Control:
	var screen := PackedScreen.instantiate() as Control
	if loader.is_valid():
		screen._resource_loader = loader
	screen._index_text_override = index_text
	root.add_child(screen)
	spawned.append(screen)
	await process_frame
	await process_frame
	return screen


func _verify_committed() -> void:
	var screen := await _spawn_screen()
	var ok_count := 0
	var rendered_titles := []
	for entry in screen._entry_statuses:
		if entry["ok"]:
			ok_count += 1
			rendered_titles.append(entry["title"])
	_check(ok_count == EXPECTED_VISIBLE_NOTICES, "all indexed and project notices load")
	_check(screen._visible_entry_count == EXPECTED_VISIBLE_NOTICES, "all full-text cards created")
	_check(screen._entry_statuses.size() == EXPECTED_VISIBLE_NOTICES, "no extra or missing status rows")
	_check(screen._status.text.contains("All committed notices loaded"), "success status is explicit")
	for record in index["records"]:
		var title := "%s %s (%s) - %s" % [record["platform"], Screen.KIND_LABELS[record["kind"]], record["record"].replace("_", " ").capitalize(), record["license"]]
		_check(rendered_titles.has(title), "registered name shown: " + record["destination"])
		var document: Dictionary = real_loader.call("res://" + record["destination"])
		var card: Node = screen._entries.get_node_or_null("Notice%03d" % rendered_titles.find(title))
		var expected_body: Label = card.get_child(2)
		if expected_body.text != screen._readable_text(document["text"]):
			print("TEXTDBG ", expected_body.text.substr(0, 150), " EXPECT ", screen._readable_text(document["text"]).substr(0, 150))
		_check(expected_body.text == screen._readable_text(document["text"]), "full text rendered: " + record["record"])
		_check(document["sha256"] == record["sha256"], "index SHA-256 verified: " + record["record"])
	for path in ProjectNoticePaths:
		_check(real_loader.call(path)["ok"], "project document readable: " + path)
	var policy: String = _all_text(screen)
	_check(policy.contains("No system font is used"), "explicit unsupported-glyph policy present")
	_check(not screen.theme.default_font.allow_system_fallback and screen.theme.default_font.get_fallbacks().is_empty(), "committed font without fallbacks")
	_check(screen._readable_text("A\u2019B") == "A(U+2019)B", "unsupported character has readable codepoint escape")
	_check(screen._entry_statuses.any(func(entry: Dictionary) -> bool: return entry["ok"] and not entry.get("unsupported_codepoints", []).is_empty()), "real notices disclose unsupported codepoints")
	_check(screen._missing_codepoints("ABC 123") == [], "supported characters remain unchanged")


func _verify_negative_controls() -> void:
	var target: String = "res://" + index["records"][0]["destination"]
	var original: Dictionary = real_loader.call(target)
	for mode in ["missing", "corrupt", "oversized"]:
		var loader := func(path: String) -> Dictionary:
			if path != target:
				return real_loader.call(path)
			if mode == "missing":
				return {"ok": false, "code": "missing", "message": "injected missing notice"}
			if mode == "oversized":
				return {"ok": false, "code": "oversized", "message": "injected oversized notice"}
			var text: String = original["text"]
			text[0] = "X"
			return {"ok": true, "text": text, "sha256": Screen._sha256(text.to_utf8_buffer())}
		var screen := await _spawn_screen(loader)
		var errors: Array[Dictionary] = screen._entry_statuses.filter(func(entry: Dictionary) -> bool: return not entry["ok"])
		_check(errors.size() == 1 and errors[0]["code"] == mode, "negative %s has distinct failure" % mode)
		_check(errors.size() == 1 and errors[0]["title"].contains("Icu 4c"), "negative %s identifies the registered notice" % mode)
		_check(screen._visible_entry_count == EXPECTED_VISIBLE_NOTICES - 1, "negative %s retains all other notices" % mode)
		_check(screen._status.text.contains("WARNING: 1 failed"), "negative %s visibly warns" % mode)
		if mode != "corrupt":
			_check(_all_text(screen).contains("injected"), "negative %s explains the injected error" % mode)
		else:
			_check(_all_text(screen).contains("SHA-256 mismatch"), "corrupt hash mismatch is explained")
	# Exercise the production byte decoder at and beyond the real size boundary
	# without writing outside committed resources or changing licenses/.
	var oversized := Screen.new()
	var huge := "x".repeat(Screen.MAX_NOTICE_BYTES + 1).to_utf8_buffer()
	_check(Screen._decode_document(target, huge, Screen.MAX_NOTICE_BYTES)["code"] == "oversized", "production decoder rejects oversized bytes")
	_check(Screen._decode_document(target, "abc".to_utf8_buffer(), 2)["code"] == "oversized", "exact size boundary enforced")
	_check(Screen._decode_document(target, "ab".to_utf8_buffer(), 2)["ok"], "bytes at size limit accepted")
	_check(Screen._decode_document(target, PackedByteArray([0xff, 0xfe]), 20)["code"] == "corrupt", "production decoder rejects invalid UTF-8")
	_check(Screen._decode_document(target, PackedByteArray([0x61, 0x00, 0x62]), 20)["code"] == "corrupt", "production decoder rejects NUL")
	_check(Screen._decode_document(target, PackedByteArray([0x61, 0xef, 0xbf, 0xbd, 0x62]), 20)["ok"], "production decoder accepts valid UTF-8 replacement character")
	_check(Screen._decode_document(target, "valid text".to_utf8_buffer(), 20)["ok"], "production decoder accepts valid UTF-8")

	var malformed: String = "{\"schema_version\":1,\"records\":["
	var screen := await _spawn_screen(Callable(), malformed)
	_check(screen._entry_statuses.any(func(entry: Dictionary) -> bool: return not entry["ok"] and entry.get("code", "") == "corrupt"), "malformed index refused")
	var wrong_count: Dictionary = index.duplicate(true)
	wrong_count["record_count"] = 68
	screen = await _spawn_screen(Callable(), JSON.stringify(wrong_count))
	_check(screen._entry_statuses.any(func(entry: Dictionary) -> bool: return entry["title"] == "Notice index count"), "count mismatch refused visibly")
	var wrong_inventory: Dictionary = index.duplicate(true)
	wrong_inventory["source_sha256"] = "0".repeat(64)
	screen = await _spawn_screen(Callable(), JSON.stringify(wrong_inventory))
	_check(screen._entry_statuses.size() == 6 and not screen._entry_statuses[0]["ok"], "wrong inventory hash refuses the whole index")
	var bad_path: Dictionary = index.duplicate(true)
	bad_path["records"] = [bad_path["records"][0].duplicate()]
	bad_path["record_count"] = 1
	bad_path["records"][0]["destination"] = "user://notice.txt"
	screen = await _spawn_screen(Callable(), JSON.stringify(bad_path))
	_check(screen._entry_statuses.any(func(entry: Dictionary) -> bool: return entry.get("code", "") == "corrupt" and str(entry["message"]).contains("destination")), "non-committed destination refused")
	_check(oversized._read_committed("user://roadstorm-profile.json")["code"] == "forbidden_path", "production reader rejects user files")
	oversized.free()
	await process_frame


func _verify_navigation() -> void:
	var screen := await _spawn_screen()
	_check(screen._back_button.text == "Back to Menu", "Back button label")
	_check(screen._scroll.focus_mode == Control.FOCUS_ALL, "scroll container keyboard focusable")
	_check(screen._back_button.is_visible_in_tree(), "back control visible")
	_check(screen._scroll.get_v_scroll_bar().max_value > screen._scroll.size.y, "all notices require scrolling")
	screen._scroll.scroll_vertical = int(screen._scroll.get_v_scroll_bar().max_value)
	var end_position: int = screen._scroll.scroll_vertical
	var event := InputEventKey.new()
	event.keycode = KEY_HOME
	event.pressed = true
	screen._unhandled_key_input(event)
	_check(screen._scroll.scroll_vertical == 0, "Home scrolls to top")
	event.keycode = KEY_END
	screen._unhandled_key_input(event)
	_check(screen._scroll.scroll_vertical == end_position, "End scrolls to bottom")
	event.keycode = KEY_PAGEDOWN
	screen._unhandled_key_input(event)
	_check(screen._scroll.scroll_vertical >= end_position, "Page Down clamps at bottom")
	event.keycode = KEY_PAGEUP
	screen._unhandled_key_input(event)
	_check(screen._scroll.scroll_vertical < end_position, "Page Up scrolls upward")
	var back_count := [0]
	screen.back_requested.connect(func() -> void: back_count[0] += 1)
	event.keycode = KEY_ESCAPE
	screen._unhandled_key_input(event)
	_check(back_count[0] == 1, "Escape requests Back to Menu")
	screen._on_back_pressed()
	_check(back_count[0] == 2, "Back button action requests menu")


func _verify_menu() -> void:
	change_scene_to_file(Screen.MENU_PATH)
	await process_frame
	await process_frame
	var menu := current_scene as Control
	_check(menu._licenses_button.text == "Licenses", "main menu Licenses button")
	_check(menu._licenses_button.is_visible_in_tree(), "Licenses button visible")
	_check(menu._join_button.text == "Practice" and menu._practice_button.text == "Local Multiplayer Lobby"
		and menu._tutorial_button.text == "Tutorial", "Practice, local lobby and Tutorial buttons retained")
	var snapshot: Dictionary = FlowScene.profile_snapshot.duplicate(true)
	var profile_path := ProjectSettings.globalize_path("user://roadstorm-profile.json")
	var profile_before := FileAccess.get_file_as_bytes(profile_path) if FileAccess.file_exists(profile_path) else PackedByteArray()
	var profile_existed := FileAccess.file_exists(profile_path)
	menu._licenses_button.pressed.emit()
	await process_frame
	await process_frame
	_check(get_current_scene() != null and get_current_scene().get_script() == Screen, "Licenses button changes to license scene")
	_check(FlowScene.profile_snapshot == snapshot, "Licenses navigation does not mutate profile snapshot")
	_check(FileAccess.file_exists(profile_path) == profile_existed and FileAccess.get_file_as_bytes(profile_path) == profile_before, "Licenses navigation creates no profile write")
	await _verify_return_from_screen()


func _verify_return_from_screen() -> void:
	var screen := get_current_scene() as Control
	screen.back_requested.emit()
	await process_frame
	await process_frame
	await process_frame
	_check(get_current_scene() != null and get_current_scene().scene_file_path == Screen.MENU_PATH, "Back to Menu restores actual menu")
	var menu := get_current_scene() as Control
	_check(menu.get_node_or_null("Center/Panel/LicensesButton") is Button, "restored menu still has Licenses")
	_check(menu.get_node_or_null("Center/Panel/PracticeButton") is Button, "restored menu still has Practice")


func _all_text(node: Node) -> String:
	var result := ""
	if node is Label or node is Button:
		result += (node as Control).text + "\n"
	for child in node.get_children():
		result += _all_text(child)
	return result
