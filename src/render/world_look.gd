class_name WorldLook
extends RefCounted
## Owns the single shared world material and turns a theme into shader
## uniforms and an Environment with the sky.

const WORLD_SHADER := preload("res://src/render/flat_world.gdshader")
const SKY_SHADER := preload("res://src/render/sky.gdshader")

static var _world: ShaderMaterial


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


static func make_environment(theme: Dictionary) -> Environment:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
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
