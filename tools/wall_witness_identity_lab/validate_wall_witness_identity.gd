extends SceneTree
## Real Jolt regressions for RaceWorldPhysics.Session._bind_contact.
## No collision results, normals, points or identities are injected.

const WorldPhysics := preload("res://src/race/race_world_physics.gd")
const HULL := Vector3(1.8, 1.0, 3.8)
const MAX_CONTACTS := WorldPhysics.MAX_CONTACTS_PER_SEGMENT

var checks := 0
var failures: Array[String] = []
var case_id := ""
var metrics: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("WALL_IDENTITY_FAIL [%s] %s" % [case_id, label])

func _run() -> void:
	_check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Jolt backend selected")
	await _distinct_shapes_case()
	await _diagonal_walls_case()
	print("WALL_IDENTITY_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.wall_witness_identity.v1", "physics": "Jolt Physics",
		"engine_version": Engine.get_version_info().string, "checks": checks,
		"failed": failures.size(), "failures": failures, "pass": failures.is_empty(),
		"metrics": metrics, "injected_physics": false,
	}))
	quit(0 if failures.is_empty() else 1)

func _distinct_shapes_case() -> void:
	case_id = "distinct_shapes"
	var world := _world()
	var wall := _wall(world, Vector3(2.5, 0.5, 0.0), Vector3(1, 3, 12))
	_add_shape(wall, Vector3(0, 0, 30), Vector3(1, 3, 2))
	var car_data := _car(world, Vector3(1, 0.5, 0))
	var car: CharacterBody3D = car_data[0]
	var hull: BoxShape3D = car_data[1]
	await _settle()
	var config := _config()
	var session := WorldPhysics.Session.new(car, hull, config)
	var before := _body_snapshot(car)
	var plan := session.plan(Transform3D(car.basis, car.global_position + Vector3(0.2, 0, 0)))
	var contacts := _raw_contacts(car, plan.segments[0], config) if not plan.segments.is_empty() else []
	metrics[case_id] = {
		"status": plan.status, "reason": plan.reason,
		"raw_contacts": contacts, "segments": _segment_records(plan.segments),
		"body_before": before, "body_after": _body_snapshot(car),
	}
	_check(not contacts.is_empty(), "independent real-Jolt witness query returns contacts")
	_check(not contacts.is_empty() and contacts[0]["collider_id"] == wall.get_instance_id() \
		and contacts[0]["shape_index"] == 0, "real query contacts the near shape; remote second shape is installed")
	_check(plan.status == WorldPhysics.Status.PLANNED, "plan accepts the witnessed wall stop: " + plan.reason)
	if plan.segments.is_empty():
		world.queue_free()
		await process_frame
		return
	var segment: WorldPhysics.PathSegment = plan.segments[0]
	_check(segment.contact and segment.fraction > 0 and segment.fraction < 1, "real motion produces a fractional contact")
	_check(segment.collider_id == wall.get_instance_id(), "witness uses the actual indexed wall collider")
	_check(segment.shape_index == 0, "witness uses the actual near shape index")
	_check(segment.contact_normal.is_equal_approx(Vector3.LEFT), "normal opposes the blocked motion along -X")
	_check(absf(segment.contact_point.x - 2.0) < 0.0001, "point lies on the near wall face")
	_check(segment.contact_point.y > -0.5 and segment.contact_point.z > -6 and segment.contact_point.z < 6,
		"point lies within the near shape bounds")
	_check_witness_matches_raw(segment, contacts, "near-shape")
	_check(_body_snapshot(car) == before, "planning is nonmutating for pose and collision mask")
	var repeated := WorldPhysics.PathSegment.new()
	repeated.from_transform = segment.from_transform
	repeated.motion_m = segment.motion_m
	repeated.fraction = segment.fraction
	repeated.to_transform = segment.to_transform
	repeated.contact = segment.contact
	session._bind_contact(repeated)
	_check(_segment_values(repeated) == _segment_values(segment), "repeated binding yields identical witness fields")
	var commit := session.commit()
	metrics[case_id]["commit_status"] = commit.status
	metrics[case_id]["commit_reason"] = commit.reason
	_check(commit.status == WorldPhysics.Status.COMMITTED \
		or (plan.status == WorldPhysics.Status.REFUSED_MOTION_BOUND and commit.status == WorldPhysics.Status.REFUSED_STALE_PLAN),
		"commit preserves the existing planned-or-refused motion boundary")
	if commit.status == WorldPhysics.Status.COMMITTED:
		_check(commit.wall_contacts.size() == 1 and commit.wall_contacts[0].shape_index == 0,
			"committed wall witness retains the corrected shape identity")
		_check(car.global_transform.is_equal_approx(plan.accepted_transform), "commit applies only the accepted motion")
	world.queue_free()
	await process_frame

func _diagonal_walls_case() -> void:
	case_id = "diagonal_selected_index"
	var world := _world()
	# One course body owns distinct X and Z corner shapes. If Jolt exposes both
	# shape hits, the most-opposed X normal must carry the X shape's identity.
	var corner_wall := _wall(world, Vector3(0, 0.5, 2.5), Vector3(12, 3, 1))
	_add_shape(corner_wall, Vector3(2.5, 0, -2.5), Vector3(1, 3, 12))
	var car_data := _car(world, Vector3(1, 0.5, 1))
	var car: CharacterBody3D = car_data[0]
	var hull: BoxShape3D = car_data[1]
	await _settle()
	var config := _config()
	config.substep_max_length_m = 0.5
	var session := WorldPhysics.Session.new(car, hull, config)
	var before := _body_snapshot(car)
	var motion := Vector3(0.22, 0, 0.209)
	var plan := WorldPhysics.Plan.new()
	var segment := WorldPhysics.PathSegment.new()
	segment.from_transform = car.global_transform
	segment.motion_m = motion
	segment.to_transform = Transform3D(car.basis, car.global_position + motion)
	segment.fraction = 1.0
	segment.contact = true
	plan.segments.append(segment)
	session._bind_contact(segment)
	var contacts := _raw_contacts(car, segment, config)
	metrics[case_id] = {
		"seam_direct": true, "cast_motion_used": false, "motion": motion,
		"raw_contacts": contacts, "segments": _segment_records(plan.segments),
		"x_wall_id": corner_wall.get_instance_id(), "z_wall_id": corner_wall.get_instance_id(),
	}
	_check(segment.contact, "real test_move binds the explicit multi-contact segment")
	if segment.contact:
		var expected := _expected_contact(contacts, segment.motion_m)
		_check(not expected.is_empty(), "a most-opposed real contact exists")
		if not expected.is_empty():
			_check(segment.contact_normal.is_equal_approx(expected["normal"]), "chosen normal is the most opposed real normal")
			_check(segment.contact_point.is_equal_approx(expected["point"]), "chosen point belongs to the same indexed contact")
			_check(segment.collider_id == expected["collider_id"], "chosen collider matches the chosen normal index")
			_check(segment.shape_index == expected["shape_index"], "chosen shape matches the chosen normal index")
			_check_witness_matches_raw(segment, contacts, "selected")
		_check(_body_snapshot(car) == before, "multi-contact binding is nonmutating")
		metrics[case_id]["expected"] = expected
		metrics[case_id]["selected_index_differs_from_zero"] = not expected.is_empty() \
			and (expected["collider_id"] != contacts[0]["collider_id"] or expected["shape_index"] != contacts[0]["shape_index"])
		_check(not expected.is_empty() and expected["index"] > 0 and expected["shape_index"] == 1,
			"most-opposed real contact is a nonzero selected index on the second shape")
		_check(contacts.size() >= 2 and contacts[0]["shape_index"] == 0 and contacts[-1]["shape_index"] == 1,
			"real Jolt query exposes multiple contacts spanning distinct shape indices")
	else:
		_check(false, "real test_move binds the explicit multi-contact segment")
	world.queue_free()
	await process_frame

func _check_witness_matches_raw(segment: WorldPhysics.PathSegment, contacts: Array, label: String) -> void:
	for contact in contacts:
		if contact["collider_id"] == segment.collider_id and contact["shape_index"] == segment.shape_index:
			_check(segment.contact_normal.is_equal_approx(contact["normal"]), label + ": normal matches independent indexed query")
			_check(segment.contact_point.is_equal_approx(contact["point"]), label + ": point matches independent indexed query")
			return
	_check(false, label + ": witness identity exists in independent indexed query")

func _expected_contact(contacts: Array, motion: Vector3) -> Dictionary:
	var expected := {}
	for contact in contacts:
		if expected.is_empty() or contact["normal"].dot(motion) < expected["normal"].dot(motion):
			expected = contact
	return expected

func _raw_contacts(car: CharacterBody3D, segment: WorldPhysics.PathSegment, config: WorldPhysics.Config) -> Array:
	var direction := segment.motion_m.normalized()
	var old_mask := car.collision_mask
	car.collision_mask = config.static_collision_mask
	var collision := KinematicCollision3D.new()
	var hit := car.test_move(Transform3D(segment.to_transform.basis,
		segment.to_transform.origin - direction * 0.02), direction * 0.04, collision, 0.0, false, MAX_CONTACTS)
	car.collision_mask = old_mask
	var records: Array = []
	if hit:
		for index in range(collision.get_collision_count()):
			var collider := collision.get_collider(index)
			records.append({
				"index": index, "collider_id": collider.get_instance_id() if collider != null else -1,
				"shape_index": collision.get_collider_shape_index(index),
				"normal": collision.get_normal(index), "point": collision.get_position(index),
				"dot_motion": collision.get_normal(index).dot(segment.motion_m),
			})
	return records

func _world() -> Node3D:
	var viewport := SubViewport.new()
	viewport.world_3d = World3D.new()
	viewport.size = Vector2i(16, 16)
	root.add_child(viewport)
	var world := Node3D.new()
	viewport.add_child(world)
	return world

func _wall(world: Node3D, center: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = center
	_add_shape(wall, Vector3.ZERO, size)
	world.add_child(wall)
	return wall

func _add_shape(wall: StaticBody3D, offset: Vector3, size: Vector3) -> void:
	var node := CollisionShape3D.new()
	node.position = offset
	var shape := BoxShape3D.new()
	shape.size = size
	node.shape = shape
	wall.add_child(node)

func _car(world: Node3D, center: Vector3) -> Array:
	var car := CharacterBody3D.new()
	car.collision_layer = 2
	car.collision_mask = 0
	car.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	car.position = center
	var node := CollisionShape3D.new()
	var hull := BoxShape3D.new()
	hull.size = HULL
	node.shape = hull
	car.add_child(node)
	world.add_child(car)
	return [car, hull]

func _settle() -> void:
	await physics_frame
	await physics_frame

func _config() -> WorldPhysics.Config:
	var config := WorldPhysics.Config.new()
	config.hull_size_m = HULL
	return config

func _body_snapshot(car: CharacterBody3D) -> Array:
	return [car.global_transform, car.collision_layer, car.collision_mask, car.get_velocity()]

func _segment_values(segment: WorldPhysics.PathSegment) -> Array:
	return [segment.from_transform, segment.to_transform, segment.motion_m, segment.fraction,
		segment.contact, segment.contact_point, segment.contact_normal, segment.collider_id, segment.shape_index]

func _segment_records(segments: Array) -> Array:
	var records: Array = []
	for segment in segments:
		records.append({
			"fraction": segment.fraction, "contact": segment.contact,
			"normal": segment.contact_normal, "point": segment.contact_point,
			"collider_id": segment.collider_id, "shape_index": segment.shape_index,
			"accepted_motion": segment.motion_m * segment.fraction,
		})
	return records
