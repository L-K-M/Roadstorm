extends SceneTree
## Deliberate refusal probe. Exit 3 means every required atomic refusal occurred.

const CarLivery := preload("res://src/presentation/car_livery.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var source := load("res://assets/cars/starter/comet/comet_lod0.obj") as ArrayMesh
	var passed := source != null
	if source == null:
		printerr("FAILURE_PROBE_FAILED real starter mesh did not import")
		quit(1)
		return

	var instance := MeshInstance3D.new()
	instance.mesh = source
	var original_mesh := instance.mesh
	var original_materials := _materials(original_mesh)
	passed = passed and _refused(
		CarLivery.apply_body_paint(instance, "car.not_a_starter", 0),
		"unknown_car_id",
		"unknown car id",
	)
	passed = passed and _refused(
		CarLivery.apply_body_paint(instance, "car.balanced_starter", -1),
		"invalid_paint_index",
		"negative paint index",
	)
	passed = passed and _refused(
		CarLivery.apply_body_paint(instance, "car.balanced_starter", 4),
		"invalid_paint_index",
		"oversized paint index",
	)
	passed = passed and _refused(
		CarLivery.apply_body_paint(null, "car.balanced_starter", 0),
		"invalid_mesh_instance",
		"null mesh instance",
	)
	passed = passed and instance.mesh == original_mesh
	passed = passed and _materials(instance.mesh) == original_materials

	var wrong := MeshInstance3D.new()
	wrong.mesh = _procedural_wrong_surface_mesh()
	var wrong_mesh := wrong.mesh
	var wrong_materials := _materials(wrong_mesh)
	passed = passed and _refused(
		CarLivery.apply_body_paint(wrong, "car.balanced_starter", 0),
		"surface_count_mismatch",
		"wrong surface count",
	)
	passed = passed and wrong.mesh == wrong_mesh
	passed = passed and _materials(wrong.mesh) == wrong_materials

	wrong.free()
	instance.free()
	if not passed:
		printerr("FAILURE_PROBE_FAILED atomic refusal check")
		quit(1)
		return
	print("FAILURE_PROBE_PASS expected_refusals=6 atomic=true")
	quit(3)


func _refused(result: Dictionary, code: String, label: String) -> bool:
	if bool(result.get("ok", true)) or str(result.get("code", "")) != code:
		printerr("FAILURE_PROBE_FAILED %s expected=%s got=%s" % [label, code, str(result.get("code", "missing"))])
		return false
	return true


func _materials(mesh: Mesh) -> Array:
	var materials: Array = []
	for surface in range(mesh.get_surface_count()):
		materials.append(mesh.surface_get_material(surface))
	return materials


func _procedural_wrong_surface_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(0.0, 0.0, 0.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0),
	])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, "hood")
	return mesh
