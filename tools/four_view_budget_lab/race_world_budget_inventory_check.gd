extends SceneTree
## ci-timeout: 300
## Headless guard for the frozen four-view budget (PLAN M3.5).
##
## The dummy renderer counts no draws or triangles, so this check cannot
## measure a frame. It builds each catalogued course's four-player RaceWorld
## exactly as the windowed lab does, counts its content with
## `RaceWorldBudgetInventory` and compares the counts with the `inventory`
## block of the ceiling file:
## - content counts (triangles, shadow-caster triangles, draw units,
##   instances) may not exceed the frozen value by more than the file's
##   tolerance; past that, the frozen four-view measurement no longer covers
##   the content and the desktop lab must be rerun and the ceilings refrozen;
## - per-view duplication guards must hold exactly: one WorldEnvironment, one
##   directional light, one camera and one SubViewport per panel, no 3D camera
##   on the root viewport, no transparent or alpha-clipped surface and no
##   geometry without countable triangles beyond the frozen counts;
## - every frozen key must be present, and with the default course list every
##   frozen course must be measured;
## - the transparency classifier must still recognise known transparent,
##   alpha-clipped and opaque materials (controls built here, so a broken
##   classifier cannot report a clean zero).
##
## Options: --ceilings=PATH (default budget_ceilings.json), --courses=a,b,
## --print (also print each course's measured inventory as JSON for
## refreezing). Prints `RACE_WORLD_BUDGET_INVENTORY {...}`; exits 1 on any
## failed check.

const Ceilings := preload("res://tools/four_view_budget_lab/race_world_budget_ceilings.gd")
const RaceScene := preload("res://scenes/race.tscn")
const PLAYERS := 4
const GROWTH_KEYS: Array[String] = ["triangles", "shadow_caster_triangles", "draw_units", "geometry_instances", "unranged_triangles"]
const AT_MOST_KEYS: Array[String] = ["transparent_surfaces", "alpha_clip_surfaces", "unmeasured_geometry_instances", "omni_and_spot_lights"]
const Inventory := preload("res://tools/four_view_budget_lab/race_world_budget_inventory.gd")

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(p_ok: bool, p_message: String) -> void:
	_checks += 1
	if not p_ok:
		_failures.append(p_message)


func _run() -> void:
	var path := Ceilings.DEFAULT_PATH
	var courses: Array[String] = []
	courses.assign(RaceWorldBudgetLab.COURSE_IDS)
	var print_inventory := false
	var all_courses := true
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--ceilings="):
			path = argument.trim_prefix("--ceilings=")
		elif argument.begins_with("--courses="):
			all_courses = false
			courses.clear()
			for item in argument.trim_prefix("--courses=").split(",", false):
				courses.append(item if item.begins_with("course.") else "course." + item)
		elif argument == "--print":
			print_inventory = true
		else:
			push_error("unknown option " + argument)
			quit(2)
			return
	var loaded := Ceilings.load_file(path)
	_check(bool(loaded["ok"]), "ceiling file: " + str(loaded.get("error", "")))
	var frozen: Dictionary = loaded.get("ceilings", {}).get("inventory", {})
	var tolerance := float(frozen.get("growth_tolerance", 0.0))
	var started := Time.get_ticks_msec()
	_check_classifier()
	if all_courses:
		for course_id: String in frozen.get("courses", {}):
			_check(courses.has(course_id), "%s: frozen but not a lab course, so never measured" % course_id)
	for course_id in courses:
		var measured := await _measure(course_id)
		if measured.is_empty():
			continue
		if print_inventory:
			print("RACE_WORLD_BUDGET_INVENTORY_COURSE " + JSON.stringify({"course_id": course_id, "inventory": measured}))
		_judge(course_id, measured, frozen.get("courses", {}).get(course_id, {}), tolerance)
	var passed := _failures.is_empty() and _checks > 0
	print("RACE_WORLD_BUDGET_INVENTORY " + JSON.stringify({
		"checks": _checks, "failed": _failures.size(), "failures": _failures, "pass": passed,
		"ceilings": path, "courses": courses.size(), "elapsed_ms": Time.get_ticks_msec() - started,
		"real_renderer": false, "measures_frames": false,
	}))
	quit(0 if passed else 1)


func _measure(p_course_id: String) -> Dictionary:
	var made := {}
	var config := RaceWorldBudgetAutopilot.make_config(p_course_id, PLAYERS, RaceWorldBudgetLab.CAR_ID, [], made)
	_check(config != null, "%s: local config: %s" % [p_course_id, str(made.get("error", ""))])
	if config == null:
		return {}
	var race := RaceScene.instantiate() as RaceWorld
	race.local_config = config
	root.add_child(race)
	race.set_physics_process(false)
	race.set_process(false)
	var ready := race._initialized and race.setup_error.is_empty()
	_check(ready, "%s: RaceWorld setup: %s" % [p_course_id, race.setup_error])
	var measured := RaceWorldBudgetInventory.measure(race) if ready else {}
	race.queue_free()
	await process_frame
	await process_frame
	return measured


func _judge(p_course_id: String, p_measured: Dictionary, p_frozen: Dictionary, p_tolerance: float) -> void:
	_check(not p_frozen.is_empty(), "%s: no frozen inventory" % p_course_id)
	if p_frozen.is_empty():
		return
	for key in GROWTH_KEYS:
		var limit := int(floor(float(p_frozen.get(key, -1)) * (1.0 + p_tolerance)))
		_check(p_frozen.has(key) and int(p_measured[key]) <= limit,
			"%s: %s %d exceeds the frozen %s plus %.0f%% (%d); rerun the desktop four-view lab and refreeze"
			% [p_course_id, key, int(p_measured[key]), str(p_frozen.get(key, "none")), p_tolerance * 100.0, limit])
	for key in AT_MOST_KEYS:
		if not p_frozen.has(key):
			_check(false, "%s: %s is not frozen" % [p_course_id, key])
			continue
		_check(int(p_measured[key]) <= int(p_frozen[key]),
			"%s: %s %d exceeds the frozen %d" % [p_course_id, key, int(p_measured[key]), int(p_frozen[key])])
	_check(int(p_measured["world_environments"]) == 1, "%s: %d WorldEnvironment nodes, expected one shared" % [p_course_id, int(p_measured["world_environments"])])
	_check(int(p_measured["directional_lights"]) == 1, "%s: %d directional lights, expected one sun" % [p_course_id, int(p_measured["directional_lights"])])
	_check(int(p_measured["sub_viewports"]) == PLAYERS, "%s: %d SubViewports for %d panels" % [p_course_id, int(p_measured["sub_viewports"]), PLAYERS])
	_check(int(p_measured["cameras"]) == PLAYERS and int(p_measured["current_cameras"]) == PLAYERS,
		"%s: %d cameras (%d current) for %d panels" % [p_course_id, int(p_measured["cameras"]), int(p_measured["current_cameras"]), PLAYERS])
	_check(not bool(p_measured["root_viewport_3d_camera"]), "%s: the root viewport has a 3D camera and would draw the world again" % p_course_id)
	for key in ["sun_shadow_enabled", "sun_shadow_splits", "sun_shadow_max_distance_m"]:
		var same := p_frozen.has(key) and (bool(p_measured[key]) == bool(p_frozen[key]) if key == "sun_shadow_enabled"
			else is_equal_approx(float(p_measured[key]), float(p_frozen[key])))
		_check(same, "%s: %s is %s, the measured budget used %s" % [p_course_id, key, str(p_measured[key]), str(p_frozen.get(key, "none"))])


## Controls for RaceWorldBudgetInventory.material_pass(): each material is
## built here with a known pass. The opaque shader mirrors course_look.gd's
## road shader header (blend_mix, depth_draw_opaque, no ALPHA).
func _check_classifier() -> void:
	var opaque_code := "shader_type spatial;\nrender_mode blend_mix, depth_draw_opaque, cull_back;\nvoid fragment() { ALBEDO = vec3(1.0); }\n"
	var cases := [
		["course-style blend_mix shader", _shader(opaque_code), Inventory.Pass.OPAQUE],
		["shader writing ALPHA", _shader("shader_type spatial;\nvoid fragment() { ALBEDO = vec3(1.0); ALPHA = 0.5; }\n"), Inventory.Pass.TRANSPARENT],
		["shader reading ALPHA", _shader("shader_type spatial;\nvoid fragment() { ALBEDO = vec3(ALPHA); }\n"), Inventory.Pass.TRANSPARENT],
		["ALPHA only in comments", _shader("shader_type spatial;\n// ALPHA = 0.5;\n/* ALPHA */\nvoid fragment() { ALBEDO = vec3(1.0); }\n"), Inventory.Pass.OPAQUE],
		["ALPHA with a scissor threshold", _shader("shader_type spatial;\nvoid fragment() { ALPHA = 0.5; ALPHA_SCISSOR_THRESHOLD = 0.5; }\n"), Inventory.Pass.ALPHA_CLIP],
		["blend_add shader", _shader("shader_type spatial;\nrender_mode blend_add;\nvoid fragment() { ALBEDO = vec3(1.0); }\n"), Inventory.Pass.TRANSPARENT],
		["screen texture read", _shader("shader_type spatial;\nuniform sampler2D screen : hint_screen_texture;\nvoid fragment() { ALBEDO = texture(screen, SCREEN_UV).rgb; }\n"), Inventory.Pass.TRANSPARENT],
		["depth texture read", _shader("shader_type spatial;\nuniform sampler2D depth : hint_depth_texture;\nvoid fragment() { ALBEDO = vec3(texture(depth, SCREEN_UV).r); }\n"), Inventory.Pass.TRANSPARENT],
		["default StandardMaterial3D", StandardMaterial3D.new(), Inventory.Pass.OPAQUE],
		["StandardMaterial3D alpha", _standard(func(m: StandardMaterial3D) -> void: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA), Inventory.Pass.TRANSPARENT],
		["StandardMaterial3D alpha scissor", _standard(func(m: StandardMaterial3D) -> void: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR), Inventory.Pass.ALPHA_CLIP],
		["StandardMaterial3D additive", _standard(func(m: StandardMaterial3D) -> void: m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD), Inventory.Pass.TRANSPARENT],
		["StandardMaterial3D refraction", _standard(func(m: StandardMaterial3D) -> void: m.refraction_enabled = true), Inventory.Pass.TRANSPARENT],
		["opaque material with a transparent next pass", _standard(func(m: StandardMaterial3D) -> void: m.next_pass = _shader("shader_type spatial;\nvoid fragment() { ALPHA = 0.5; }\n")), Inventory.Pass.TRANSPARENT],
		["a chain of 17 opaque materials", _opaque_chain(17), Inventory.Pass.TRANSPARENT],
	]
	for case: Array in cases:
		var got := Inventory.material_pass(case[1])
		_check(got == case[2], "transparency classifier: %s is %s, expected %s" % [case[0], Inventory.Pass.keys()[got], Inventory.Pass.keys()[case[2]]])
	var faded := MeshInstance3D.new()
	faded.transparency = 0.5
	_check(Inventory.instance_pass(faded) == Inventory.Pass.TRANSPARENT, "transparency classifier: an instance with transparency 0.5 is not transparent")
	faded.free()


func _shader(p_code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = p_code
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


## Opaque materials linked by next_pass, longer than the classifier follows.
func _opaque_chain(p_length: int) -> StandardMaterial3D:
	var first := StandardMaterial3D.new()
	var last := first
	for _link in range(p_length - 1):
		last.next_pass = StandardMaterial3D.new()
		last = last.next_pass as StandardMaterial3D
	return first


func _standard(p_setup: Callable) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	p_setup.call(material)
	return material
