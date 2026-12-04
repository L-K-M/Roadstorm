extends SceneTree

const RENDERER = preload("res://tools/car_visual_lab/proof_renderer.gd")
const CELL = Vector2i(360, 220)
const VIEWS = {
	"front": Vector3(0.0, 1.1, -6.0),
	"side": Vector3(6.0, 1.1, 0.0),
	"rear": Vector3(0.0, 1.1, 6.0),
	"top": Vector3(0.0, 7.0, 0.001),
}


func _initialize() -> void:
	var output := "res://evidence/proofs"
	DirAccess.make_dir_recursive_absolute(output)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/cosmetic_prep/manifest.json"))
	var sheet_images: Array[Image] = []
	var view_images: Array[Image] = []
	var part_images: Array[Image] = []
	for car: Dictionary in manifest.cars:
		var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/cosmetic_prep/%s/visual_recipe.json" % _slug(car)))
		var colors := _colors(recipe)
		var target := Vector3(0.0, float(recipe.dimensions.height_m) * 0.45, 0.0)
		for lod in [0, 2]:
			var combined := _assembly(car.lods[lod])
			var image: Image = RENDERER.render_mesh(combined, colors, VIEWS.side, target, CELL)
			sheet_images.append(image)
		if car.asset_id in ["car.balanced_starter", "car.slidewinder", "car.sparrow"]:
			var combined := _assembly(car.lods[0])
			for view in ["front", "side", "rear", "top"]:
				view_images.append(RENDERER.render_mesh(combined, colors, VIEWS[view], target, CELL))
			for part: Dictionary in car.lods[0].parts:
				var mesh := load("res://assets/cars/cosmetic_prep/" + part.path) as ArrayMesh
				part_images.append(RENDERER.render_mesh(mesh, colors, Vector3(4.0, 2.0, -4.0), Vector3.ZERO, CELL))
	RENDERER.make_contact_sheet(sheet_images, 2, CELL).save_png(output + "/cosmetic_contact_sheet.png")
	RENDERER.make_contact_sheet(view_images, 4, CELL).save_png(output + "/starter_views.png")
	RENDERER.make_contact_sheet(part_images, 3, CELL).save_png(output + "/isolated_parts.png")
	print("COSMETIC_PROOF_IMAGES=%d" % [sheet_images.size() + view_images.size() + part_images.size()])
	quit(0)


func _slug(car: Dictionary) -> String:
	return String(car.visual_recipe.path).get_base_dir().get_file()


func _colors(recipe: Dictionary) -> Dictionary:
	var colors := {}
	for material: Dictionary in recipe.materials:
		var linear: Array = material.color_linear
		colors[material.name] = Color(linear[0], linear[1], linear[2], 1.0)
	return colors


func _assembly(lod_record: Dictionary) -> ArrayMesh:
	var combined := ArrayMesh.new()
	var body := load("res://assets/cars/cosmetic_prep/" + lod_record.body_path) as ArrayMesh
	_append_mesh(combined, body, Vector3.ZERO)
	for part: Dictionary in lod_record.parts:
		var mesh := load("res://assets/cars/cosmetic_prep/" + part.path) as ArrayMesh
		var translation := Vector3(part.attachment.translation_m[0], part.attachment.translation_m[1], part.attachment.translation_m[2])
		_append_mesh(combined, mesh, translation)
	return combined


func _append_mesh(combined: ArrayMesh, mesh: ArrayMesh, translation: Vector3) -> void:
	for surface in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for index in range(vertices.size()):
			vertices[index] += translation
		arrays[Mesh.ARRAY_VERTEX] = vertices
		combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		combined.surface_set_name(combined.get_surface_count() - 1, mesh.surface_get_name(surface))
