class_name Precipitation
extends MultiMeshInstance3D
## The mesh holds a fixed distribution of seeds, independent of the view.
## The vertex shader moves them and chooses the nearest repeat of each seed.

const FIELD := preload("res://src/render/precipitation.gdshader")
const COUNT := 5800
const RADIUS := 34.0
var _material := ShaderMaterial.new()
var _effect: CircuitWeather.Effect


func _init(effect := CircuitWeather.Effect.NONE) -> void:
	_effect = effect
	name = "Precipitation" if effect == CircuitWeather.Effect.NONE else "Gusts"
	var mb := MeshBuilder.new()
	mb.quad(Vector3(-1, -1, 0), Vector3(-1, 1, 0), Vector3(1, 1, 0), Vector3(1, -1, 0), Color.WHITE)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mb.commit()
	batch.instance_count = COUNT
	batch.visible_instance_count = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 815
	for i in COUNT:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	multimesh = batch
	custom_aabb = AABB(-Vector3.ONE * RADIUS, Vector3.ONE * RADIUS * 2.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material.shader = FIELD
	_material.set_shader_parameter("radius", RADIUS)
	_material.set_shader_parameter("effect", effect)
	material_override = _material


func update_field(world: RaceWorld, seconds: float) -> void:
	var air := world.weather.air
	var strength := air.x + air.y + air.z
	if _effect != CircuitWeather.Effect.NONE:
		strength = CircuitWeather.density(_effect, world.player.body.hit.s / world.path.length, strength)
		air = Vector3.UP * strength
	visible = strength > 0.005
	if not visible:
		return
	# Only the culling bounds travel with the camera.
	global_position = world.camera.global_position
	var hit := world.player.body.hit
	var portal := _shelter(world.path, hit.index)
	visible = portal != Vector4.ZERO
	if not visible:
		return
	multimesh.visible_instance_count = int(COUNT * strength)
	_material.set_shader_parameter("seconds", seconds)
	_material.set_shader_parameter("mix_air", air / strength)
	_material.set_shader_parameter("portal", portal)
	_material.set_shader_parameter("road_plane", Vector4(hit.up.x, hit.up.y, hit.up.z, -hit.up.dot(hit.center)))


## Inside the field there can be at most one portal on the authored roads.
## Clip at its cross-section, even if the camera and car straddle it.
static func _shelter(path: RoadPath, index: int) -> Vector4:
	var stride := TrackBuilder.RING_STRIDE
	index -= index % stride
	var inside := (path.flags[index] & RoadPath.Flag.TUNNEL) != 0
	var reach := ceili((RADIUS + 22.0) / RoadPath.STEP)
	for step in range(stride, reach + stride, stride):
		for side: int in [-1, 1]:
			var i := path.wrap_index(index + side * step)
			if ((path.flags[i] & RoadPath.Flag.TUNNEL) != 0) == inside:
				continue
			# TrackBuilder places the portal on the last covered ring.
			if inside:
				i = path.wrap_index(i - side * stride)
			var normal := path.fwd[i] * (side if inside else -side)
			normal.y = 0.0
			return Vector4(normal.x, normal.y, normal.z, -normal.dot(path.pos[i]))
	return Vector4.ZERO if inside else Vector4(0, 0, 0, 1)
