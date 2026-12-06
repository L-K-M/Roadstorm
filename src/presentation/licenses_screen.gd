class_name LicensesScreen
extends Control
## Offline reader for the committed engine notice index and project notices.
##
## Only res:// files are read. The lab injects the document loader and index
## text before entering the tree to prove failures without editing licenses/.

signal back_requested

const INDEX_PATH := "res://licenses/notices/index.json"
const INVENTORY_PATH := "res://licenses/GODOT-COPYRIGHT-INVENTORY.txt"
const GODOT_LICENSE_PATH := "res://licenses/GODOT-LICENSE-MIT.txt"
const PROJECT_LICENSE_PATH := "res://LICENSE"
const CC0_PATH := "res://licenses/CC0-1.0-legalcode.txt"
const FONT_PATH := "res://assets/fonts/roadstorm_ui.ttf"
const MENU_PATH := "res://scenes/main_menu.tscn"
const MAX_INDEX_BYTES := 1024 * 1024
const MAX_NOTICE_BYTES := 512 * 1024
const EXPECTED_INVENTORY_SHA256 := "cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d"
const EXPECTED_PROJECT_SHA256 := "6b0382b16279f26ff69014300541967a356a666eb0b91b422f6862f6b7dad17e"
const EXPECTED_GODOT_SHA256 := "b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80"
const EXPECTED_CC0_SHA256 := "a2010f343487d3f7618affe54f789f5487602331c0a8d03f49e9a7c547cf0499"
const CC0_NOTICE := "Original Roadstorm Racer! game art, audio, learned model weights, and authored datasets: To the extent that applicable rights exist and can be waived, the contributor(s) who control them dedicate the original game art, audio, learned model artifacts, and authored datasets to the public domain under the Creative Commons CC0 1.0 Universal Public Domain Dedication, https://creativecommons.org/publicdomain/zero/1.0/. This dedication covers only rights the dedicator controls. It is not a warranty of originality or freedom from third-party claims, and it does not resolve trademark, privacy, or publicity rights."
const KIND_LABELS := {"component": "Component", "font-mark": "Font / mark"}
## Build identity: the project version plus the exact source commit that
## `git archive` substitutes into the stamp (assets/branding/.gitattributes).
## A working-tree run keeps the placeholder and is shown as unstamped.
const BUILD_STAMP_PATH := "res://assets/branding/build_stamp.json"
const BUILD_STAMP_SCHEMA := "roadstorm.build_stamp.v1"
const VERSION_SETTING := "application/config/version"
const MAX_BUILD_STAMP_BYTES := 4096
const SHORT_COMMIT_LENGTH := 12

@onready var _back_button: Button = %BackButton
@onready var _status: Label = %Status
@onready var _scroll: ScrollContainer = %Scroll
@onready var _entries: VBoxContainer = %Entries
@onready var _build_identity: Label = %BuildIdentity

## Test seams are assigned before add_child; production uses committed resources.
var _resource_loader: Callable
var _index_text_override := ""
var _entry_statuses: Array[Dictionary] = []
var _visible_entry_count := 0


func _ready() -> void:
	_build_identity.text = describe_build(str(ProjectSettings.get_setting(VERSION_SETTING, "")), _read_build_stamp())["text"]
	var font := load(FONT_PATH) as FontFile
	if font == null:
		_status.text = "ERROR: committed UI font is missing. No system fallback is permitted."
		_back_button.grab_focus()
		return
	font.allow_system_fallback = false
	_back_button.pressed.connect(_on_back_pressed)
	back_requested.connect(_return_to_menu)
	_load_documents()


static func _read_build_stamp() -> String:
	var file := FileAccess.open(BUILD_STAMP_PATH, FileAccess.READ)
	if file == null:
		return ""
	var bytes := file.get_buffer(MAX_BUILD_STAMP_BYTES + 1)
	file.close()
	if bytes.size() > MAX_BUILD_STAMP_BYTES:
		return ""
	return bytes.get_string_from_utf8()


## Pure formatter for the footer. Returns {"state", "version", "commit",
## "build_id", "text"}; state is "stamped", "unstamped" or "invalid". Only
## glyphs present in the committed UI font are used.
static func describe_build(version: String, stamp_text: String) -> Dictionary:
	var shown_version := version.strip_edges()
	if shown_version.is_empty():
		shown_version = "unversioned"
	var result := {"state": "invalid", "version": shown_version, "commit": "", "build_id": shown_version, "text": ""}
	var parser := JSON.new()
	if stamp_text.is_empty() or parser.parse(stamp_text) != OK or not parser.data is Dictionary:
		result["text"] = "Build %s (build stamp missing or invalid: no source commit)" % shown_version
		return result
	var stamp: Dictionary = parser.data
	if str(stamp.get("schema", "")) != BUILD_STAMP_SCHEMA:
		result["text"] = "Build %s (build stamp missing or invalid: no source commit)" % shown_version
		return result
	var commit := str(stamp.get("source_commit", ""))
	if commit.begins_with("$Format:"):
		result["state"] = "unstamped"
		result["text"] = "Build %s (unstamped source build: no source commit)" % shown_version
		return result
	if commit.length() != 40 or not _is_lower_hex(commit):
		result["text"] = "Build %s (build stamp missing or invalid: no source commit)" % shown_version
		return result
	result["state"] = "stamped"
	result["commit"] = commit
	result["build_id"] = "%s+%s" % [shown_version, commit.substr(0, SHORT_COMMIT_LENGTH)]
	result["text"] = "Build %s | source commit %s" % [result["build_id"], commit]
	return result


static func _is_lower_hex(value: String) -> bool:
	for index in value.length():
		if not "0123456789abcdef".contains(value[index]):
			return false
	return true


static func _read_committed(path: String) -> Dictionary:
	if not path.begins_with("res://licenses/") and path != PROJECT_LICENSE_PATH:
		return _document_error(path, "forbidden_path")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _document_error(path, "missing")
	var length := file.get_length()
	var limit := MAX_INDEX_BYTES if path == INDEX_PATH else MAX_NOTICE_BYTES
	if length > limit:
		file.close()
		return _document_error(path, "oversized")
	var bytes := file.get_buffer(limit + 1)
	file.close()
	return _decode_document(path, bytes, limit)


static func _decode_document(path: String, bytes: PackedByteArray, limit: int) -> Dictionary:
	if bytes.size() > limit:
		return _document_error(path, "oversized")
	if bytes.has(0) or not _valid_utf8(bytes):
		return _document_error(path, "corrupt")
	var text := bytes.get_string_from_utf8()
	if bytes.size() != text.to_utf8_buffer().size():
		return _document_error(path, "corrupt")
	return {"ok": true, "text": text, "sha256": _sha256(bytes), "bytes": bytes.size()}


static func _valid_utf8(bytes: PackedByteArray) -> bool:
	var index := 0
	while index < bytes.size():
		var first := bytes[index]
		if first < 0x80:
			index += 1
			continue
		var count := 0
		var code := 0
		if first >= 0xC2 and first <= 0xDF:
			count = 1
			code = first & 0x1F
		elif first >= 0xE0 and first <= 0xEF:
			count = 2
			code = first & 0x0F
		elif first >= 0xF0 and first <= 0xF4:
			count = 3
			code = first & 0x07
		else:
			return false
		if index + count >= bytes.size():
			return false
		for offset in range(1, count + 1):
			var continuation := bytes[index + offset]
			if continuation & 0xC0 != 0x80:
				return false
			code = (code << 6) | (continuation & 0x3F)
		if (count == 2 and code < 0x800) or (count == 3 and code < 0x10000):
			return false
		if code > 0x10FFFF or (code >= 0xD800 and code <= 0xDFFF):
			return false
		index += count + 1
	return true


static func _document_error(path: String, code: String) -> Dictionary:
	var explanations := {
		"missing": "missing from committed resources",
		"oversized": "exceeds the per-document size limit",
		"corrupt": "is not valid UTF-8 text or contains NUL",
		"forbidden_path": "is outside the committed license resources",
	}
	return {"ok": false, "text": "", "code": code, "message": "%s: %s" % [path, explanations.get(code, code)]}


func _load_documents() -> void:
	for child in _entries.get_children():
		_entries.remove_child(child)
		child.queue_free()
	_entry_statuses.clear()
	_visible_entry_count = 0
	var index_doc: Dictionary = _read_committed(INDEX_PATH) if _index_text_override.is_empty() else _injected_index_document()
	if not index_doc["ok"]:
		_add_error("Notice index", index_doc)
	else:
		var parser := JSON.new()
		if parser.parse(index_doc["text"]) != OK:
			_add_error("Notice index", {"code": "corrupt", "message": "Notice index is not valid JSON."})
			return
		var parsed: Variant = parser.data
		if not parsed is Dictionary:
			_add_error("Notice index", {"code": "corrupt", "message": "Notice index is not valid JSON."})
		else:
			_load_index(parsed)
	# These are deliberately separate from the 69 indexed records: every card
	# has its own failure status and is never silently filtered out.
	_add_project_card("Roadstorm Racer! original software - Unlicense", PROJECT_LICENSE_PATH, EXPECTED_PROJECT_SHA256)
	_add_text_card("Roadstorm Racer! original assets - CC0 notice", CC0_NOTICE)
	_add_project_card("Creative Commons CC0 1.0 Universal legal code", CC0_PATH, EXPECTED_CC0_SHA256)
	_add_project_card("Godot Engine - MIT / Expat", GODOT_LICENSE_PATH, EXPECTED_GODOT_SHA256)
	_add_project_card("Godot Engine copyright and bundled-license inventory", INVENTORY_PATH, EXPECTED_INVENTORY_SHA256)
	var failures := _entry_statuses.filter(func(entry: Dictionary) -> bool: return not entry["ok"])
	if failures.is_empty():
		_status.text = "%d notices shown offline. All committed notices loaded." % _visible_entry_count
	else:
		_status.text = "%d notices shown offline. WARNING: %d failed; no failed notice is omitted." % [_visible_entry_count, failures.size()]
	_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35) if not failures.is_empty() else Color(0.7, 0.9, 0.7))
	_scroll.scroll_vertical = 0
	_scroll.grab_focus()


func _injected_index_document() -> Dictionary:
	return {"ok": true, "text": _index_text_override}


func _load_index(index: Dictionary) -> void:
	if int(index.get("schema_version", 0)) != 1 or str(index.get("source", "")) != INVENTORY_PATH.trim_prefix("res://") or str(index.get("source_sha256", "")) != EXPECTED_INVENTORY_SHA256:
		_add_error("Notice index", {"code": "corrupt", "message": "Notice index schema, source or inventory hash is invalid."})
		return
	var records: Variant = index.get("records")
	if not records is Array or records.is_empty():
		_add_error("Notice index", {"code": "corrupt", "message": "Notice index has no records."})
		return
	var seen: Dictionary = {}
	for value in records:
		if not value is Dictionary:
			_add_error("Notice index", {"code": "corrupt", "message": "Notice index contains a non-object record."})
			continue
		var record: Dictionary = value
		var destination: String = str(record.get("destination", ""))
		var identity: String = "%s %s (%s) - %s" % [record.get("platform", "?"), KIND_LABELS.get(record.get("kind"), "Unknown"), _display_name(str(record.get("record", "?"))), record.get("license", "?")]
		if not destination.begins_with("licenses/notices/") or ".." in destination or seen.has(destination):
			_add_error(identity, {"code": "corrupt", "message": "Invalid or duplicate destination: %s" % destination})
			continue
		seen[destination] = true
		var expected := str(record.get("sha256", ""))
		if expected.length() != 64 or not _is_hex(expected):
			_add_error(identity, {"code": "corrupt", "message": "Invalid registered SHA-256 for %s." % destination})
			continue
		var document: Dictionary = _resource_loader.call("res://" + destination) if _resource_loader.is_valid() else _read_committed("res://" + destination)
		if not document.get("ok", false):
			_add_error(identity, document)
			continue
		if str(document.get("sha256", "")) != expected:
			_add_error(identity, {"code": "corrupt", "message": "SHA-256 mismatch for %s. Registered notice was not rendered." % destination})
			continue
		_add_text_card(identity, document["text"], "%s / SHA-256 %s" % [destination, expected], record)
	if int(index.get("record_count", -1)) != records.size():
		_add_error("Notice index count", {"code": "corrupt", "message": "Index record_count does not match records array."})


func _add_project_card(title: String, path: String, expected_hash: String) -> void:
	var document: Dictionary = _resource_loader.call(path) if _resource_loader.is_valid() else _read_committed(path)
	if not document.get("ok", false):
		_add_error(title, document)
		return
	if str(document.get("sha256", "")) != expected_hash:
		_add_error(title, {"code": "corrupt", "message": "SHA-256 mismatch for %s. Expected %s." % [path, expected_hash]})
		return
	_add_text_card(title, document["text"], "%s / SHA-256 %s" % [path, expected_hash])


func _add_text_card(title: String, text: String, source := "", _record: Dictionary = {}) -> void:
	var card := VBoxContainer.new()
	card.name = "Notice%03d" % _visible_entry_count
	card.add_theme_constant_override("separation", 6)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var heading := Label.new()
	heading.text = title
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.add_theme_font_size_override("font_size", 18)
	heading.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
	card.add_child(heading)
	var metadata := Label.new()
	metadata.text = source
	metadata.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	metadata.add_theme_font_size_override("font_size", 12)
	card.add_child(metadata)
	var body := Label.new()
	body.text = _readable_text(text)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(body)
	_entries.add_child(card)
	_visible_entry_count += 1
	var missing := _missing_codepoints(text)
	_entry_statuses.append({"ok": true, "title": title, "sha256": str(source).get_slice("SHA-256 ", 1), "unsupported_codepoints": missing})
	if not missing.is_empty():
		var policy := Label.new()
		policy.text = "Glyph policy: the committed UI font lacks %d character(s). Each is shown as (U+XXXX) above; original codepoints: %s. No system font is used." % [missing.size(), ", ".join(missing.map(func(code: int) -> String: return "U+%04X" % code))]
		policy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		policy.add_theme_font_size_override("font_size", 12)
		policy.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
		card.add_child(policy)


func _add_error(title: String, document: Dictionary) -> void:
	var card := VBoxContainer.new()
	card.name = "Error%03d" % _entry_statuses.size()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 18)
	heading.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
	card.add_child(heading)
	var message := Label.new()
	message.text = "ERROR [%s]: %s" % [document.get("code", "unknown"), document.get("message", "Notice unavailable.")]
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
	card.add_child(message)
	_entries.add_child(card)
	_entry_statuses.append({"ok": false, "title": title, "code": document.get("code", "unknown"), "message": document.get("message", "")})


func _display_name(identity: String) -> String:
	return identity.replace("_", " ").capitalize()


func _readable_text(text: String) -> String:
	var missing := _missing_codepoints(text)
	if missing.is_empty():
		return text
	var readable := text
	for code in missing:
		readable = readable.replace(String.chr(code), "(U+%04X)" % code)
	return readable


func _missing_codepoints(text: String) -> Array[int]:
	var font := load(FONT_PATH) as FontFile
	var result: Array[int] = []
	for index in text.length():
		var code := text.unicode_at(index)
		if code > 32 and not font.has_char(code) and not result.has(code):
			result.append(code)
	return result


func _is_hex(value: String) -> bool:
	for index in value.length():
		if not "0123456789abcdef".contains(value[index].to_lower()):
			return false
	return true


static func _sha256(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func _return_to_menu() -> void:
	get_tree().change_scene_to_file(MENU_PATH)


func _on_back_pressed() -> void:
	back_requested.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	var amount := float(_scroll.size.y) * 0.9
	match event.keycode:
		KEY_UP: _scroll.scroll_vertical -= int(48)
		KEY_DOWN: _scroll.scroll_vertical += int(48)
		KEY_PAGEUP: _scroll.scroll_vertical -= int(amount)
		KEY_PAGEDOWN: _scroll.scroll_vertical += int(amount)
		KEY_HOME: _scroll.scroll_vertical = 0
		KEY_END: _scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
		_: return
	get_viewport().set_input_as_handled()
