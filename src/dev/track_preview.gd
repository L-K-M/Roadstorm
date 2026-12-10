extends Node3D
## Renders a track from a series of viewpoints, one per frame. Use with
## --write-movie to capture stills. Frame 0 is a top-down overview.
## `track_id` is a circuit id or "stage:<level>,<index>" for a Coast Run
## stage (built at the run's starting position).

var track_id := "palm_bay"
## (s, ortho size, 0) for a close top-down debug view on frame 1.
var debug_view := Vector3.ZERO
var _path: RoadPath
var _cam: Camera3D
var _frame := 0
var _views: Array = []
var _theme: Dictionary


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var def: Dictionary
	var options := {"seed": 7}
	if track_id.begins_with("stage:"):
		var li := track_id.get_slice(":", 1).split(",")
		var lv := int(li[0])
		var idx := int(li[1])
		var start := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, 10.0, 0.0))
		def = StageGenerator.make(lv, idx, 0 if lv == 0 else -1, start)
		_path = StageGenerator.make_path(def, start)
		_theme = StageGenerator.stage_theme(lv, idx)
		options = {"seed": 7, "start_line": false, "base_level": CoastRun.RUN_BASE}
	else:
		def = TrackLibrary.get_track(track_id)
		_path = TrackLibrary.make_path(def)
		_theme = Themes.get_theme(def.theme)
	options["landmarks"] = def.get("landmarks", [])
	var t1 := Time.get_ticks_msec()
	var theme := _theme
	WorldLook.apply(theme)
	var builder := TrackBuilder.new()
	var root := builder.build(_path, theme, options)
	var t2 := Time.get_ticks_msec()
	add_child(root)
	if track_id.begins_with("stage:"):
		_add_branches(def)
	var tris := 0
	for c in root.get_children():
		if c is MeshInstance3D:
			tris += (c as MeshInstance3D).mesh.get_faces().size() / 3
	print("preview %s: length %.0f m, path %d ms, mesh %d ms, %d triangles" % [track_id, _path.length, t1 - t0, t2 - t1, tris])
	var we := WorldEnvironment.new()
	we.environment = WorldLook.make_environment(theme)
	add_child(we)
	_cam = Camera3D.new()
	_cam.far = 2200.0
	_cam.near = 0.25
	_cam.fov = 62.0
	add_child(_cam)
	_cam.make_current()
	var n := 10
	for k in n:
		_views.push_back(_path.length * float(k) / float(n))
	if not _path.closed:
		# The approach to the fork (or the goal) and the split itself.
		_views[n - 2] = _path.length - 330.0
		_views[n - 1] = _path.length - 90.0
		_views.push_back(_path.length - 30.0)


## Both roads out of a stage's fork, built as a Coast Run builds them, so the
## views of the split show the junction.
func _add_branches(def: Dictionary) -> void:
	if StageGenerator.is_final(int(def.level)):
		return
	var end := _path.end_transform()
	var paths: Array = []
	var defs: Array = []
	for side in [-1, 1]:
		var lv := int(def.level) + 1
		var idx := int(def.index) + (0 if side < 0 else 1)
		var start := StageGenerator.branch_start(end, side)
		var bd := StageGenerator.make(lv, idx, side, start)
		defs.push_back(bd)
		paths.push_back(StageGenerator.make_path(bd, start))
	for k in 2:
		var bd: Dictionary = defs[k]
		var root := TrackBuilder.new().build(paths[k], StageGenerator.stage_theme(int(bd.level), int(bd.index)), {
			"seed": 7, "landmarks": bd.landmarks, "obstacles": [_path, paths[1 - k]],
			"start_line": false, "base_level": CoastRun.RUN_BASE})
		add_child(root)


func _process(_delta: float) -> void:
	_apply_view()
	_frame += 1


func _apply_view() -> void:
	if _frame == 0:
		var mn := Vector3(INF, 0, INF)
		var mx := Vector3(-INF, 0, -INF)
		for v in _path.pos:
			mn = mn.min(v)
			mx = mx.max(v)
		var c := (mn + mx) * 0.5
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.size = maxf(mx.x - mn.x, mx.z - mn.z) * 1.15
		_cam.far = 4000.0
		WorldLook.world_material().set_shader_parameter("fog_far", 100000.0)
		WorldLook.world_material().set_shader_parameter("fog_near", 99000.0)
		_cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(c.x, 1500.0, c.z))
		return
	if _frame == 1:
		WorldLook.apply(_theme)
	if _frame == 1 and debug_view != Vector3.ZERO:
		var p := _path.point_at(debug_view.x, 0.0)
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.size = debug_view.y
		_cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), p + Vector3(0, 300, 0))
		return
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam.far = 2200.0
	var s: float = _views[(_frame - 1) % _views.size()]
	var f := _path.frame_at(s, 0.0)
	var ahead := _path.point_at(s + 40.0, 0.0, 1.0)
	var eye := f.origin + Vector3(0.0, 4.0, 0.0) + f.basis.z * 9.0
	_cam.global_transform = Transform3D(Basis.looking_at(ahead - eye, Vector3.UP), eye)
