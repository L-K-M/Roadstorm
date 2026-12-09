extends Node3D
## Lays out every scenery prop on a grid for visual checks. Run with
##   godot --path . --resolution 1280x720 --write-movie out.png --fixed-fps 4 --quit-after 6 -- --gallery
## Frame 0 shows the whole grid; later frames step through rows up close.

const COLS := 6
const SPACING := 34.0

var _cam := Camera3D.new()
var _frame := 0
var _count := 0


func _ready() -> void:
	var theme := Themes.get_theme("coast")
	WorldLook.apply(theme)
	var we := WorldEnvironment.new()
	we.environment = WorldLook.make_environment(theme)
	add_child(we)
	var mat := WorldLook.world_material()
	var entries := _entries()
	_count = entries.size()
	var ground := MeshBuilder.new()
	var rows := int(ceil(float(_count) / COLS))
	var w := COLS * SPACING
	var d := rows * SPACING
	ground.quad_raw(Vector3(-20, 0, -20), Vector3(w, 0, -20), Vector3(w, 0, d), Vector3(-20, 0, d), Color("6fb84a"))
	var gm := MeshInstance3D.new()
	gm.mesh = ground.commit()
	gm.material_override = mat
	add_child(gm)
	for i in entries.size():
		var mb := MeshBuilder.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 1234 + i
		var pos := Vector3(float(i % COLS) * SPACING, 0.0, float(i / COLS) * SPACING)
		mb.xform = Transform3D(Basis.IDENTITY, pos)
		(entries[i][1] as Callable).call(mb, rng)
		var mi := MeshInstance3D.new()
		mi.mesh = mb.commit()
		mi.material_override = mat
		add_child(mi)
		var label := Label3D.new()
		label.text = "%s (%d tris)" % [entries[i][0], mb.triangle_count()]
		label.position = pos + Vector3(0, 0.2, 12)
		label.pixel_size = 0.06
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		add_child(label)
		print("%-16s %4d triangles" % [entries[i][0], mb.triangle_count()])
	_cam.far = 3000.0
	add_child(_cam)
	_cam.make_current()


## [name, Callable(mb, rng)] for every prop to show.
func _entries() -> Array:
	var out: Array = [
		["palm", Props.palm], ["pine", Props.pine], ["tree", func(mb, r): Props.tree(mb, r)],
		["autumn_tree", Props.autumn_tree], ["bush", Props.bush], ["rock", func(mb, r): Props.rock(mb, r)],
		["cactus", Props.cactus], ["villa", Props.villa], ["umbrella", Props.umbrella],
		["billboard", Props.billboard], ["sailboat", Props.sailboat], ["chalet", Props.chalet],
		["barn", Props.barn], ["tower", func(mb, r): Props.tower(mb, r, false)],
		["streetlight", func(mb, r): Props.streetlight(mb, r, false)], ["neon", Props.neon],
		["windmill", Props.windmill], ["lighthouse", Props.lighthouse],
	]
	if ClassDB.class_exists("PropsExtra") or ResourceLoader.exists("res://src/track/props_extra.gd"):
		var extra: GDScript = load("res://src/track/props_extra.gd")
		if extra != null and extra.has_method("catalog"):
			out.append_array(extra.call("catalog"))
	return out


func _process(_delta: float) -> void:
	var rows := int(ceil(float(_count) / COLS))
	if _frame == 0:
		var c := Vector3(COLS * SPACING * 0.5, 0, rows * SPACING * 0.5)
		_cam.look_at_from_position(c + Vector3(-60, 140, 200), c, Vector3.UP)
	else:
		var row := (_frame - 1) % rows
		var c := Vector3(COLS * SPACING * 0.5 - SPACING * 0.5, 4.0, float(row) * SPACING)
		_cam.look_at_from_position(c + Vector3(0, 18, 70), c + Vector3(0, 4, 0), Vector3.UP)
	_frame += 1
