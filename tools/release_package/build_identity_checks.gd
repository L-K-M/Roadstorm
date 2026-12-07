extends SceneTree
## Headless checks for the build identifier shown in the Licenses screen.
##
## Run through tools/release_package/run_build_identity_check.sh, which stages
## and imports a private project copy first. User arguments (after `--`):
##   --expect stamped|unstamped   state the project's own stamp must have
##   --expect-commit <sha>        exact 40-hex commit a stamped build must show
##   --probe-failure              deliberately assert a wrong footer; must fail
##
## Output: one `[build-identity] PASS|FAIL <name>` line per check, then
## `[build-identity] summary checks=<n> failed=<m>`. Exit 0 only when every
## check passed.

const LICENSES_SCENE := "res://scenes/licenses.tscn"
const FONT_PATH := "res://assets/fonts/roadstorm_ui.ttf"
const COMMIT := "0123456789abcdef0123456789abcdef01234567"

var _checks := 0
var _failures := 0


func _initialize() -> void:
	var options := _parse_args(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr("[build-identity] usage error: %s" % options["error"])
		quit(2)
		return
	_check_formatter()
	await _check_scene(options)
	print("[build-identity] summary checks=%d failed=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _parse_args(args: PackedStringArray) -> Dictionary:
	var options := {"expect": "", "expect_commit": "", "probe_failure": false}
	var index := 0
	while index < args.size():
		var arg := args[index]
		if arg == "--probe-failure":
			options["probe_failure"] = true
		elif arg == "--expect" and index + 1 < args.size():
			index += 1
			options["expect"] = args[index]
		elif arg == "--expect-commit" and index + 1 < args.size():
			index += 1
			options["expect_commit"] = args[index]
		else:
			return {"error": "unknown argument %s" % arg}
		index += 1
	if not ["", "stamped", "unstamped"].has(options["expect"]):
		return {"error": "--expect needs stamped or unstamped"}
	return options


func _check(ok: bool, name: String, detail := "") -> void:
	_checks += 1
	if ok:
		print("[build-identity] PASS %s" % name)
		return
	_failures += 1
	printerr("[build-identity] FAIL %s %s" % [name, detail])


func _stamp(commit: String, schema := "roadstorm.build_stamp.v1") -> String:
	return JSON.stringify({"schema": schema, "source_commit": commit, "source_commit_date": "2026-12-06T00:00:00+00:00"})


func _check_formatter() -> void:
	var stamped := LicensesScreen.describe_build("0.1.0-dev", _stamp(COMMIT))
	_check(stamped["state"] == "stamped", "stamped_state", str(stamped))
	_check(stamped["build_id"] == "0.1.0-dev+0123456789ab", "stamped_build_id", str(stamped["build_id"]))
	_check(stamped["commit"] == COMMIT, "stamped_commit", str(stamped["commit"]))
	_check(str(stamped["text"]).contains(COMMIT) and str(stamped["text"]).contains("0.1.0-dev+0123456789ab"), "stamped_text_shows_build_and_commit", str(stamped["text"]))

	var unstamped := LicensesScreen.describe_build("0.1.0-dev", _stamp("$Format:%H$"))
	_check(unstamped["state"] == "unstamped", "placeholder_is_unstamped", str(unstamped))
	_check(unstamped["commit"] == "" and unstamped["build_id"] == "0.1.0-dev", "unstamped_has_no_commit", str(unstamped))
	_check(str(unstamped["text"]).contains("unstamped"), "unstamped_text_says_so", str(unstamped["text"]))

	var invalid_cases := {
		"empty_stamp": "",
		"malformed_json": "{\"schema\": ",
		"array_json": "[1, 2]",
		"wrong_schema": _stamp(COMMIT, "roadstorm.build_stamp.v0"),
		"short_commit": _stamp(COMMIT.substr(0, 39)),
		"upper_hex_commit": _stamp(COMMIT.to_upper()),
		"non_hex_commit": _stamp(COMMIT.substr(0, 39) + "g"),
	}
	for name in invalid_cases:
		var result := LicensesScreen.describe_build("0.1.0-dev", invalid_cases[name])
		_check(result["state"] == "invalid" and result["commit"] == "" and str(result["text"]).contains("invalid"), "invalid_%s" % name, str(result))

	var unversioned := LicensesScreen.describe_build("  ", _stamp(COMMIT))
	_check(unversioned["build_id"] == "unversioned+0123456789ab", "empty_version_is_labelled", str(unversioned))

	var font := load(FONT_PATH) as FontFile
	var samples := {"stamped": stamped, "unstamped": unstamped, "invalid": LicensesScreen.describe_build("0.1.0-dev", ""), "unversioned": unversioned}
	for sample in samples:
		var result: Dictionary = samples[sample]
		var text := str(result["text"])
		var missing: Array[String] = []
		for index in text.length():
			var code := text.unicode_at(index)
			if code > 32 and font != null and not font.has_char(code):
				missing.append("U+%04X" % code)
		_check(font != null and missing.is_empty(), "glyph_coverage_%s" % sample, ", ".join(missing))


func _check_scene(options: Dictionary) -> void:
	var packed := load(LICENSES_SCENE) as PackedScene
	_check(packed != null, "licenses_scene_loads")
	if packed == null:
		return
	var stamp_text := FileAccess.get_file_as_string(LicensesScreen.BUILD_STAMP_PATH)
	var version := str(ProjectSettings.get_setting(LicensesScreen.VERSION_SETTING, ""))
	var expected := LicensesScreen.describe_build(version, stamp_text)
	# A SemVer pre-release (release tags are "v" + this version; see
	# tools/release_package/README.md "Version scheme").
	_check(RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+-[0-9A-Za-z.-]+$").search(version) != null, "project_version_is_prerelease", version)
	if not str(options["expect"]).is_empty():
		_check(expected["state"] == options["expect"], "project_stamp_state_%s" % options["expect"], str(expected["state"]))
	if not str(options["expect_commit"]).is_empty():
		_check(expected["commit"] == options["expect_commit"], "project_stamp_commit", "%s != %s" % [expected["commit"], options["expect_commit"]])
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(LicensesScreen.INDEX_PATH))
	var indexed := int(index.get("record_count", -1)) if index is Dictionary else -1
	# The same layouts the Licenses lab renders: full HD and the 960x540 quarter view.
	for size in [Vector2i(1920, 1080), Vector2i(960, 540)]:
		var viewport := SubViewport.new()
		viewport.size = size
		root.add_child(viewport)
		var screen := packed.instantiate()
		viewport.add_child(screen)
		await process_frame
		await process_frame
		var tag := "%dx%d" % [size.x, size.y]
		var label := screen.get_node_or_null("Margin/Column/BuildIdentity") as Label
		_check(label != null, "footer_label_present_%s" % tag)
		if label != null:
			var shown := label.text
			if options["probe_failure"]:
				shown += " (deliberately altered by --probe-failure)"
			_check(shown == expected["text"], "footer_matches_project_stamp", "shown=%s expected=%s" % [shown, expected["text"]])
			var rect := label.get_global_rect()
			_check(Rect2(Vector2.ZERO, Vector2(size)).encloses(rect), "footer_inside_viewport_%s" % tag, str(rect))
			_check(label.size.y + 0.1 >= label.get_combined_minimum_size().y, "footer_not_undersized_%s" % tag, "%s < %s" % [label.size.y, label.get_combined_minimum_size().y])
			var scroll := screen.get_node("Margin/Column/Scroll") as Control
			_check(not scroll.get_global_rect().intersects(rect), "footer_clear_of_notice_list_%s" % tag, "%s vs %s" % [scroll.get_global_rect(), rect])
			_check(scroll.size.y > label.size.y, "notice_list_keeps_most_height_%s" % tag, "%s" % scroll.size.y)
			print("[build-identity] footer=%s" % label.text)
		var statuses: Array = screen._entry_statuses
		var failed := statuses.filter(func(entry: Dictionary) -> bool: return not entry["ok"])
		_check(indexed > 0 and statuses.size() == indexed + 5 and failed.is_empty(), "all_notices_still_load_%s" % tag, "rows=%d indexed=%d failed=%d" % [statuses.size(), indexed, failed.size()])
		viewport.queue_free()
		await process_frame
