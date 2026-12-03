class_name CarLivery
extends RefCounted

## Body-only paint application for imported stock car meshes.
##
## A painted instance owns a duplicate with its body material replaced.
## The original geometry and the glass, tire and trim materials stay intact.

const SURFACE_NAMES: Array[String] = ["body", "glass", "tire", "trim"]

## Authored sRGB paint choices. These are original Roadstorm colors, not
## samples from an external asset or provider. Index order is stable API.
const PAINTS := {
	"car.balanced_starter": [
		{"name": "comet_rose", "hex": "#FA8BBC"},
		{"name": "ember_orange", "hex": "#FF8C35"},
		{"name": "lagoon_cyan", "hex": "#54DBFC"},
		{"name": "electric_violet", "hex": "#BD9EFF"},
	],
	"car.slidewinder": [
		{"name": "rally_green", "hex": "#B4F145"},
		{"name": "teal_sweep", "hex": "#4BE0B3"},
		{"name": "cobalt_charge", "hex": "#73B6FF"},
		{"name": "hot_magenta", "hex": "#ED86D2"},
	],
	"car.sparrow": [
		{"name": "hatch_gold", "hex": "#FFD14F"},
		{"name": "sparrow_blue", "hex": "#84D8F6"},
		{"name": "spring_leaf", "hex": "#8AE26C"},
		{"name": "peach_rocket", "hex": "#FDB34B"},
	],
	"car.trailbox": [
		{"name": "rally_apricot", "hex": "#FFC05D"},
		{"name": "seafoam_rally", "hex": "#51E9AE"},
		{"name": "coral_dust", "hex": "#FFA0A0"},
		{"name": "clear_sky", "hex": "#79DDFF"},
	],
	"car.longshot": [
		{"name": "dragstrip_orange", "hex": "#FFAA48"},
		{"name": "lime_line", "hex": "#C0F759"},
		{"name": "cherry_pop", "hex": "#F989BE"},
		{"name": "violet_flare", "hex": "#C8A0FE"},
	],
	"car.meridian": [
		{"name": "grand_mint", "hex": "#73EBA9"},
		{"name": "morning_lilac", "hex": "#D39CFF"},
		{"name": "amber_arc", "hex": "#FFCA6E"},
		{"name": "coast_blue", "hex": "#75CBFF"},
	],
	"car.rook": [
		{"name": "rally_rose", "hex": "#FF94A1"},
		{"name": "yellow_banner", "hex": "#F4E84B"},
		{"name": "field_mint", "hex": "#65ED91"},
		{"name": "ice_blue", "hex": "#76E6FC"},
	],
	"car.sandhammer": [
		{"name": "sand_yellow", "hex": "#FDD45D"},
		{"name": "berry_satin", "hex": "#FF9ECA"},
		{"name": "port_cyan", "hex": "#55DDF7"},
		{"name": "palm_green", "hex": "#88EA64"},
	],
	"car.prism": [
		{"name": "prism_pink", "hex": "#FF9DF5"},
		{"name": "prism_blue", "hex": "#8CD1FF"},
		{"name": "prism_lime", "hex": "#BBF47A"},
		{"name": "prism_gold", "hex": "#FFBD61"},
	],
	"car.vortex": [
		{"name": "sunset_salmon", "hex": "#FFA988"},
		{"name": "lake_cyan", "hex": "#65ECF5"},
		{"name": "orchid_cloud", "hex": "#C69CFF"},
		{"name": "lime_fizz", "hex": "#D0FA62"},
	],
	"car.arrowhead": [
		{"name": "apricot_grid", "hex": "#FFB969"},
		{"name": "sprint_green", "hex": "#5EFAA0"},
		{"name": "frost_blue", "hex": "#8AD7FF"},
		{"name": "pink_flash", "hex": "#FB9AD5"},
	],
	"car.thunderbrick": [
		{"name": "van_coral", "hex": "#FFA095"},
		{"name": "comic_yellow", "hex": "#FDE45E"},
		{"name": "mint_flash", "hex": "#74F3CC"},
		{"name": "violet_soda", "hex": "#DB9BFF"},
	],
}

## Applies one authored paint to only the `body` surface of an imported car mesh.
##
## The mesh must have exactly the imported surface names `body`,
## `glass`, `tire` and `trim`, in any order. Validation completes before the
## instance is changed. Success returns `ok=true`; refusal returns `ok=false`
## with a stable `code` and leaves the instance untouched.
static func apply_body_paint(
	mesh_instance: MeshInstance3D,
	car_id: String,
	paint_index: int,
) -> Dictionary:
	if mesh_instance == null:
		return _failure("invalid_mesh_instance", "mesh instance is required")
	if not PAINTS.has(car_id):
		return _failure("unknown_car_id", "unknown painted car id: " + car_id)
	var choices: Array = PAINTS[car_id]
	if paint_index < 0 or paint_index >= choices.size():
		return _failure(
			"invalid_paint_index",
			"paint index %d is outside 0..%d" % [paint_index, choices.size() - 1],
		)
	if mesh_instance.mesh == null:
		return _failure("missing_mesh", "mesh instance has no mesh")
	if not mesh_instance.mesh is ArrayMesh:
		return _failure("non_array_mesh", "car paint requires an ArrayMesh")

	var source_mesh := mesh_instance.mesh as ArrayMesh
	if source_mesh.get_surface_count() != SURFACE_NAMES.size():
		return _failure(
			"surface_count_mismatch",
			"expected %d car surfaces, got %d"
			% [SURFACE_NAMES.size(), source_mesh.get_surface_count()],
		)
	var names: Array[String] = []
	var body_surface := -1
	for surface in range(source_mesh.get_surface_count()):
		var surface_name := source_mesh.surface_get_name(surface)
		names.append(surface_name)
		if surface_name == "body":
			body_surface = surface
	names.sort()
	var expected := SURFACE_NAMES.duplicate()
	expected.sort()
	if names != expected or body_surface < 0:
		return _failure(
			"surface_name_mismatch",
			"car surfaces must be exactly body, glass, tire and trim",
		)

	if mesh_instance.material_override != null:
		return _failure("instance_material_override", "a whole-car override hides body paint")
	var painted_mesh := source_mesh.duplicate() as ArrayMesh
	if painted_mesh == null:
		return _failure("mesh_duplicate_failed", "could not duplicate car mesh")
	var choice: Dictionary = choices[paint_index]
	var paint := StandardMaterial3D.new()
	paint.resource_name = "CarLivery_" + str(choice["name"])
	paint.albedo_color = Color.html(str(choice["hex"]))
	paint.roughness = 0.36
	paint.metallic = 0.12
	painted_mesh.surface_set_material(body_surface, paint)
	mesh_instance.mesh = painted_mesh
	return {
		"ok": true,
		"code": "paint_applied",
		"car_id": car_id,
		"paint_index": paint_index,
		"paint_name": choice["name"],
		"paint_hex": choice["hex"],
		"body_surface_index": body_surface,
	}


static func _failure(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error}
