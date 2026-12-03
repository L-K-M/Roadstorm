extends SceneTree
## Pinned-Godot proof that the committed TTF loads directly as a FontFile,
## exposes the authored inventory and metrics, and executes draw calls without
## fallback fonts. The shell runner also supplies a wrong-expectation control.

const EXPECTED_GLYPH_COUNT := 83
const EXPECTED_CMAP_COUNT := 82
const EXPECTED_ASCENT := 800.0
const EXPECTED_DESCENT := 200.0
const EXPECTED_CAP_HEIGHT := 700
const EXPECTED_X_HEIGHT := 500
const EXPECTED_CHARACTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 .,:;-/()%+'?!_°\"[]|"
const REPRESENTATIVE_STRINGS := [
	"Roadstorm Racer!",
	"M0 shell - Driving Lab (graybox) is playable; other modes are not implemented yet.",
	"Driving Lab (graybox)",
	"Quit",
	"km/h",
	"GRIP",
	"DRIFT ENTRY",
	"SUSTAINED DRIFT",
	"RECOVERY",
	"AIRBORNE",
	"QUALIFYING DRIFT",
	"REVERSE",
	"Esc - back to menu",
	"SUSTAINED DRIFT -999°",
	"125% stress",
	"\"Roadstorm\" GRIP minimum",
	"ERROR [licenses]: RESULTS  |  Attempt 2",
]

var _checks := 0
var _failed := 0


class ProofCanvas extends Node2D:
	var font: Font
	var strings: Array[String] = []
	var draw_count := 0

	func _draw() -> void:
		var y := 24.0
		for text in strings:
			draw_string(font, Vector2(24.0, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 24, Color(0.97, 0.98, 0.99, 1.0))
			y += 38.0
			draw_count += 1


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[font-lab] PASS: ", description)
	else:
		_failed += 1
		print("[font-lab] FAIL: ", description)


func _run() -> void:
	var expected_glyph_count := EXPECTED_GLYPH_COUNT
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--expected-glyph-count="):
			expected_glyph_count = argument.trim_prefix("--expected-glyph-count=").to_int()

	var manifest_text := FileAccess.get_file_as_string("res://assets/fonts/roadstorm_ui_manifest.json")
	_check(not manifest_text.is_empty(), "font manifest is present")
	var manifest_value = JSON.parse_string(manifest_text)
	_check(manifest_value is Dictionary, "font manifest parses as JSON")
	if not manifest_value is Dictionary:
		_finish()
		return
	var manifest: Dictionary = manifest_value
	var font_record: Dictionary = manifest.get("font", {})
	_check(int(font_record.get("glyph_count", -1)) == EXPECTED_GLYPH_COUNT, "manifest records the expected glyph count")
	_check(int(font_record.get("cmap_character_count", -1)) == EXPECTED_CMAP_COUNT, "manifest records the expected cmap count")
	_check(int(font_record.get("ascender", -1)) == int(EXPECTED_ASCENT), "manifest records the expected ascender")
	_check(int(font_record.get("descender", 1)) == -int(EXPECTED_DESCENT), "manifest records the expected descender")

	var loaded = load("res://assets/fonts/roadstorm_ui.ttf")
	_check(loaded is FontFile, "TTF loads as FontFile")
	if not loaded is FontFile:
		_finish()
		return
	var font := loaded as FontFile
	font.allow_system_fallback = false
	_check(font.get_font_name() == "Roadstorm Geometric UI", "FontFile family metadata is unique")
	_check(font.get_font_style_name() == "Regular", "FontFile style metadata is Regular")
	_check(font.get_supported_chars().length() == EXPECTED_CMAP_COUNT, "FontFile supported-character count matches expectation")
	_check(is_equal_approx(font.get_ascent(1000), EXPECTED_ASCENT), "FontFile ascent is 800/1000 em")
	_check(is_equal_approx(font.get_descent(1000), EXPECTED_DESCENT), "FontFile descent is 200/1000 em")
	_check(is_equal_approx(font.get_height(1000), 1000.0), "FontFile default line height is 1000/1000 em")
	_check(not font.is_allow_system_fallback(), "FontFile system fallback is disabled")
	_check(font.get_fallbacks().is_empty(), "FontFile has no fallback fonts")
	_check(font.get_string_size("111", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 1000).x == font.get_string_size("000", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 1000).x, "digits use coherent tabular advances")

	var missing: Array[String] = []
	var resolved_glyph_indices := {0: true}
	for character in EXPECTED_CHARACTERS:
		var codepoint := character.unicode_at(0)
		var glyph_index := font.get_glyph_index(32, codepoint, 0)
		resolved_glyph_indices[glyph_index] = true
		if not font.has_char(codepoint) or glyph_index == 0:
			missing.append(character)
	_check(missing.is_empty(), "every required character has a non-.notdef glyph")
	_check(resolved_glyph_indices.size() == expected_glyph_count, "resolved authored glyph inventory matches expectation")
	if not missing.is_empty():
		print("[font-lab] missing characters: ", JSON.stringify(missing))

	var canvas := ProofCanvas.new()
	canvas.font = font
	canvas.strings.assign(REPRESENTATIVE_STRINGS)
	root.add_child(canvas)
	canvas.queue_redraw()
	await process_frame
	await process_frame
	_check(canvas.draw_count == REPRESENTATIVE_STRINGS.size(), "all representative strings execute FontFile draw calls")
	canvas.queue_free()
	_finish()


func _finish() -> void:
	if _failed == 0:
		print("FONT_LAB_PASS checks=", _checks, " failed=", _failed)
		quit(0)
	else:
		print("FONT_LAB_FAIL checks=", _checks, " failed=", _failed)
		quit(3)
