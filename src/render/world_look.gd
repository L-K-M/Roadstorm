class_name WorldLook
extends RefCounted
## Owns the single shared world material and turns a theme into shader
## uniforms and an Environment with the sky.

const WORLD_SHADER := preload("res://src/render/flat_world.gdshader")
const SKY_SHADER := preload("res://src/render/sky.gdshader")
const SHADOW_SHADER := preload("res://src/render/shadow.gdshader")

static var _world: ShaderMaterial
static var _shadow_mesh: ArrayMesh


static func setup_shadow(shadow: MeshInstance3D) -> void:
	if _shadow_mesh == null:
		_shadow_mesh = _make_shadow_mesh()
	shadow.mesh = _shadow_mesh
	var sm := ShaderMaterial.new()
	sm.shader = SHADOW_SHADER
	shadow.material_override = sm
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _make_shadow_mesh() -> ArrayMesh:
	# Decagon with an opaque core fading to a transparent rim.
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var n := 10
	var inner := Vector2(0.85, 2.05)
	var outer := Vector2(1.25, 2.6)
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var i0 := Vector3(cos(a0) * inner.x, 0.0, sin(a0) * inner.y)
		var i1 := Vector3(cos(a1) * inner.x, 0.0, sin(a1) * inner.y)
		var o0 := Vector3(cos(a0) * outer.x, 0.0, sin(a0) * outer.y)
		var o1 := Vector3(cos(a1) * outer.x, 0.0, sin(a1) * outer.y)
		for v in [Vector3.ZERO, i0, i1]:
			verts.push_back(v)
			cols.push_back(Color(0, 0, 0, 1))
		for v in [i0, o0, o1, i0, o1, i1]:
			verts.push_back(v)
		cols.push_back(Color(0, 0, 0, 1))
		cols.push_back(Color(0, 0, 0, 0))
		cols.push_back(Color(0, 0, 0, 0))
		cols.push_back(Color(0, 0, 0, 1))
		cols.push_back(Color(0, 0, 0, 0))
		cols.push_back(Color(0, 0, 0, 1))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func world_material() -> ShaderMaterial:
	if _world == null:
		_world = ShaderMaterial.new()
		_world.shader = WORLD_SHADER
	return _world


## A separate instance for things that change colour at runtime (brake
## lights) but must match the world lighting.
static func make_world_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WORLD_SHADER
	return m


static func apply_lighting(mat: ShaderMaterial, theme: Dictionary) -> void:
	var l: Dictionary = theme.light
	mat.set_shader_parameter("sun_direction", (l.sun_dir as Vector3).normalized())
	mat.set_shader_parameter("sun_color", l.sun)
	mat.set_shader_parameter("sun_strength", l.sun_strength)
	mat.set_shader_parameter("sky_ambient", l.sky_ambient)
	mat.set_shader_parameter("ground_ambient", l.ground_ambient)
	mat.set_shader_parameter("ambient_strength", l.ambient_strength)
	mat.set_shader_parameter("fog_color", theme.sky.horizon)
	mat.set_shader_parameter("fog_near", l.fog_near)
	mat.set_shader_parameter("fog_far", l.fog_far)


static func apply(theme: Dictionary) -> void:
	apply_lighting(world_material(), theme)
	# The material outlives a race and is also used by the galleries.
	world_material().set_shader_parameter("weather_air", Vector3.ZERO)
	world_material().set_shader_parameter("cover", Vector3.ZERO)
	world_material().set_shader_parameter("power_count", 0)
	world_material().set_shader_parameter("rain_count", 0)
	world_material().set_shader_parameter("deposit", Vector3(0.94, 0.62, 0.30))


static func make_environment(theme: Dictionary) -> Environment:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	apply_sky(sky_mat, theme)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	return env


static func apply_sky(sky_mat: ShaderMaterial, theme: Dictionary) -> void:
	var s: Dictionary = theme.sky
	var l: Dictionary = theme.light
	sky_mat.set_shader_parameter("zenith_color", s.zenith)
	sky_mat.set_shader_parameter("upper_color", s.upper)
	sky_mat.set_shader_parameter("horizon_color", s.horizon)
	sky_mat.set_shader_parameter("below_color", s.below)
	sky_mat.set_shader_parameter("sun_direction", (l.sun_dir as Vector3).normalized())
	sky_mat.set_shader_parameter("sun_disc_color", s.sun_disc)
	sky_mat.set_shader_parameter("sun_glow", s.sun_glow)
	sky_mat.set_shader_parameter("bands", s.bands)
	sky_mat.set_shader_parameter("far_color", s.far)
	sky_mat.set_shader_parameter("near_color", s.near)
	sky_mat.set_shader_parameter("far_height", s.far_height)
	sky_mat.set_shader_parameter("near_height", s.near_height)
	sky_mat.set_shader_parameter("snow_line", s.snow_line)
	sky_mat.set_shader_parameter("snow_color", s.snow)
	sky_mat.set_shader_parameter("cloud_color", s.clouds)
	sky_mat.set_shader_parameter("cloud_amount", s.cloud_amount)
	sky_mat.set_shader_parameter("star_amount", s.stars)
	sky_mat.set_shader_parameter("seed", s.seed)


## The sky and light of `a` blended toward `b` (0..1), for drives that cross
## from one stage's look into the next. Values that cannot blend (the
## mountain seed, band count) switch halfway.
static func mix_themes(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	return {"sky": _mix_dict(a.sky, b.sky, t), "light": _mix_dict(a.light, b.light, t)}


## Numeric look values that select a shape rather than an amount: blending
## them would redraw the mountains (seed) or the gradient steps (bands) on
## every frame of the blend.
const SWITCH_KEYS := ["seed", "bands"]


static func _mix_dict(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for k: Variant in b.keys():
		var vb: Variant = b[k]
		var va: Variant = a.get(k, vb)
		if typeof(va) != typeof(vb) or k in SWITCH_KEYS:
			out[k] = vb if t >= 0.5 else va
			continue
		match typeof(vb):
			TYPE_COLOR:
				out[k] = (va as Color).lerp(vb, t)
			TYPE_FLOAT:
				out[k] = lerpf(va, vb, t)
			TYPE_VECTOR3:
				out[k] = (va as Vector3).lerp(vb, t)
			_:
				out[k] = vb if t >= 0.5 else va
	return out
