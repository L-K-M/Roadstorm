extends SceneTree
## Deterministic rendered proof of the actual SpeedHud scene at 100/125/150%.
##
## Run from an isolated, imported project with the pinned graphical Godot:
##   godot --path <project> --script res://tools/hud_lab/render_speed_hud_proof.gd \
##       -- --output-dir <ignored-job-dir>/speed-hud-proof
##
## A SubViewport renders the real scene without wiring it into the race scene.
## The process may show its main window briefly and then quits; every capture
## waits for the render thread's frame-post-draw signal. This proves capture
## reproducibility, not visual approval, readability, integrated behavior or
## M5.5 acceptance.

const HUD_SCENE_PATH := "res://scenes/ui/speed_hud.tscn"
const UI_FONT_PATH := "res://assets/fonts/roadstorm_ui.ttf"
const PROOF_SIZE := Vector2i(960, 540)
const SCALES := [1.0, 1.25, 1.5]
const SCALE_SUFFIXES := ["100", "125", "150"]
const SOURCE_PATHS := [
	HUD_SCENE_PATH,
	"res://src/presentation/speed_hud.gd",
	UI_FONT_PATH,
	"res://tools/hud_lab/render_speed_hud_proof.gd",
]

var _output_dir := ""
var _viewport: SubViewport = null
var _hud: SpeedHud = null
var _failed := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output-dir="):
			_output_dir = argument.trim_prefix("--output-dir=")
	if _output_dir.is_empty():
		push_error("render_speed_hud_proof: --output-dir=<path> is required")
		quit(2)
		return
	var error := DirAccess.make_dir_recursive_absolute(_output_dir)
	if error != OK:
		push_error("render_speed_hud_proof: cannot create output directory: %s" % error_string(error))
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	root.size = PROOF_SIZE

	_viewport = SubViewport.new()
	_viewport.name = "SpeedHudProofViewport"
	_viewport.size = PROOF_SIZE
	_viewport.disable_3d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	root.add_child(_viewport)

	_hud = load(HUD_SCENE_PATH).instantiate() as SpeedHud
	if _hud == null:
		_fail("scene_did_not_instantiate", HUD_SCENE_PATH)
		_finish()
		return
	_viewport.add_child(_hud)
	await process_frame
	await process_frame

	# Exercise the public update path so every label is present in the proof.
	var state := CarState.new()
	state.velocity_m_s = Vector2(0.0, -30.0)
	state.heading_rad = 0.0
	state.grounded = true
	state.gear_index = 8
	var cue := SpeedHud.DriftCue.new(SpeedHud.DriftPhase.SUSTAINED, true, 24.6)
	if not _hud.update(state, cue, SpeedHud.SpeedUnit.KM_H):
		_fail("representative_update_rejected", "")
		_finish()
		return

	var captures: Array[Dictionary] = []
	for index in SCALES.size():
		if not _hud.set_hud_scale(float(SCALES[index])):
			_fail("scale_rejected", str(SCALES[index]))
			_finish()
			return
		await process_frame
		await RenderingServer.frame_post_draw
		var image := _viewport.get_texture().get_image()
		if image == null or image.is_empty():
			_fail("empty_render", str(SCALES[index]))
			_finish()
			return
		if image.get_size() != PROOF_SIZE:
			_fail("unexpected_render_size", "%s vs %s" % [image.get_size(), PROOF_SIZE])
			_finish()
			return
		var path := _output_dir.path_join("speed-hud-%s.png" % SCALE_SUFFIXES[index])
		var save_error := image.save_png(path)
		if save_error != OK:
			_fail("png_save_failed", "%s: %s" % [path, error_string(save_error)])
			_finish()
			return
		captures.append({
			"scale": SCALES[index],
			"path": path,
			"sha256": FileAccess.get_sha256(path),
			"width": image.get_width(),
			"height": image.get_height(),
		})

	var report := {
		"schema": "roadstorm.speed_hud.render_proof.v1",
		"status": "pass",
		"scene": HUD_SCENE_PATH,
		"font": UI_FONT_PATH,
		"engine_version": Engine.get_version_info(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"viewport_size": [PROOF_SIZE.x, PROOF_SIZE.y],
		"source_sha256": _source_hashes(),
		"captures": captures,
		"visual_approval": "not claimed; coordinator image review remains separate",
		"limitations": [
			"Static representative state only; no integrated race, animation or split-screen capture.",
			"Structural validation is separate; rendered output does not establish readability or accessibility.",
			"No M5.5 or M5 acceptance claim.",
		],
	}
	var report_file := FileAccess.open(_output_dir.path_join("speed-hud-proof.json"), FileAccess.WRITE)
	if report_file == null:
		_fail("report_open_failed", _output_dir.path_join("speed-hud-proof.json"))
		_finish()
		return
	report_file.store_string(JSON.stringify(report, "\t") + "\n")
	report_file.close()
	print("HUD_PROOF_PASS scales=3 output=", _output_dir)
	_finish()


func _source_hashes() -> Dictionary:
	var hashes := {}
	for path in SOURCE_PATHS:
		hashes[path] = FileAccess.get_sha256(path)
	return hashes


func _fail(reason: String, detail: String) -> void:
	_failed = true
	push_error("render_speed_hud_proof: %s (%s)" % [reason, detail])


func _finish() -> void:
	quit(2 if _failed else 0)
