extends SceneTree
## Deliberate failing-assertion proof for the road-strip seam laboratory.
##
## It runs the real banked-bend pipeline at one segment per chunk twice: once
## with the real chunk collision stage, where the collision-only seam slivers
## must support every exact shared-row pose, and once with no collision stage
## at all, where the same real five-ray GroundSupportProbe must report a centre
## miss at every pose. It then repeats the contrast with the new swept-driving
## scenario: the probe body is really translated along the road at 10 m/s, one
## sample per 60 Hz tick, with and without the chunk stage. Those outcomes are
## real seam evidence, and the deliberate failing assertions are what make the
## run exit 3, so the wrapper can prove a failing check is detectable. The
## no-stage halves also prove the validator's zero-miss gates are not vacuous.

const RoadSourceDocument := preload("res://src/course/road_source.gd")
const RoadArcSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const RoadStripBaker := preload("res://src/course/road_strip_baker.gd")
const GroundSupportProbe := preload("res://src/simulation/ground_support_probe.gd")

const FIXTURE_PATH := "res://tools/road_frame_lab/fixtures/road_frame_open_banked_bend.json"
const SPACING_M := 2.0
const LATERAL_FRACTIONS := [-0.4, -0.2, 0.0, 0.2, 0.4]
const HEIGHT_ABOVE_M := 0.5
const SETTLE_FRAMES := 10
const DESTROY_FRAMES := 8
const SWEPT_SPEED_MPS := 10.0
const SWEPT_FPS := 60.0


class Probe extends RefCounted:
	var checks := 0
	var failures: Array[String] = []

	func assert_check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		assert_check(
			actual == expected,
			"%s (got %s expected %s)" % [message, str(actual), str(expected)]
		)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var probe := Probe.new()
	probe.assert_check(true, "control assertion passes")

	var text := FileAccess.get_file_as_string(FIXTURE_PATH)
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if typeof(parsed) != TYPE_DICTIONARY:
		probe.assert_check(false, "banked-bend fixture is readable JSON")
		_report(probe, {})
		return
	var document = RoadSourceDocument.parse_document(parsed)["document"]
	var table = RoadArcSampler.build_uniform_table(document, SPACING_M)["table"]
	var frame_table = RoadTransportFrame.build_open_frame_table(table)["frame_table"]
	var bake = RoadStripBaker.bake_open_strip(
		frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 1}
	)
	probe.assert_check(bool(bake.get("ok", false)), "bake ok at one segment per chunk")
	if not bool(bake.get("ok", false)):
		_report(probe, {})
		return

	var frames: Array = frame_table.frames
	var config := GroundSupportProbe.Config.new()
	var box := BoxShape3D.new()
	box.size = config.hull_size_m
	var body := CharacterBody3D.new()
	body.name = "SeamProbeBody"
	body.collision_layer = 1
	body.collision_mask = 1
	var body_shape := CollisionShape3D.new()
	body_shape.shape = box
	body.add_child(body_shape)
	root.add_child(body)

	var evidence := {
		"fixed_pose_poses": _count_poses(frames),
		"swept_ticks": 0,
	}

	# Fixed-pose contrast: the real chunk stage supports every exact shared-row
	# pose; with no stage every pose misses.
	var stage := _build_stage(bake["chunks"])
	await _await_frames(SETTLE_FRAMES)
	var supported_misses := _count_center_misses(frames, body, box, config)
	probe.equal(supported_misses, 0, "real chunk stage supports every shared-row pose")
	evidence["fixed_pose_supported_misses"] = supported_misses

	_stage_remove(stage)
	await _await_frames(SETTLE_FRAMES)
	var bare_misses := _count_center_misses(frames, body, box, config)
	probe.assert_check(bare_misses > 0, "no collision stage produces centre misses")
	probe.equal(
		bare_misses,
		_count_poses(frames),
		"every pose misses without a collision stage"
	)
	evidence["fixed_pose_bare_misses"] = bare_misses
	# The deliberate failure, so the wrapper can prove a failing check exits
	# nonzero. The seam evidence above is what makes it more than a boolean.
	probe.assert_check(false, "deliberate failure: fixed-pose failing assertion must fail the run")

	# Swept-driving contrast: the body really moves along the road at 10 m/s and
	# the probe samples every 60 Hz tick. With the chunk stage every tick is
	# supported; with no stage every tick misses.
	stage = _build_stage(bake["chunks"])
	await _await_frames(SETTLE_FRAMES)
	var swept_supported := await _swept_counts(body, box, config, frames)
	probe.equal(
		int(swept_supported["center_miss_count"]),
		0,
		"real chunk stage supports every swept tick"
	)
	probe.equal(
		int(swept_supported["ungrounded_count"]),
		0,
		"real chunk stage leaves no swept tick ungrounded"
	)
	probe.equal(
		int(swept_supported["rejected_count"]),
		0,
		"real chunk stage refuses no swept probe"
	)
	evidence["swept_ticks"] = int(swept_supported["tick_count"])
	evidence["swept_supported_misses"] = int(swept_supported["center_miss_count"])
	evidence["swept_supported_ungrounded"] = int(swept_supported["ungrounded_count"])

	_stage_remove(stage)
	await _await_frames(SETTLE_FRAMES)
	var swept_bare := await _swept_counts(body, box, config, frames)
	probe.assert_check(
		int(swept_bare["center_miss_count"]) > 0,
		"no collision stage produces swept centre misses"
	)
	probe.equal(
		int(swept_bare["center_miss_count"]),
		int(swept_bare["tick_count"]),
		"every swept tick misses without a collision stage"
	)
	evidence["swept_bare_misses"] = int(swept_bare["center_miss_count"])
	probe.assert_check(
		false,
		"deliberate failure: swept-driving failing assertion must fail the run"
	)

	body.get_parent().remove_child(body)
	body.free()
	_report(probe, evidence)


func _build_stage(chunks: Array) -> Node3D:
	var stage := Node3D.new()
	stage.name = "SeamProbeStage"
	root.add_child(stage)
	for chunk in chunks:
		var static_body := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		collision.shape = chunk.shape
		static_body.add_child(collision)
		stage.add_child(static_body)
	return stage


func _stage_remove(stage: Node3D) -> void:
	if stage == null or not is_instance_valid(stage):
		return
	var parent := stage.get_parent()
	if parent != null:
		parent.remove_child(stage)
	stage.free()


func _count_poses(frames: Array) -> int:
	var count := 0
	for i in range(1, frames.size() - 1):
		count += LATERAL_FRACTIONS.size()
	return count


func _count_center_misses(
	frames: Array,
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config
) -> int:
	var misses := 0
	for i in range(1, frames.size() - 1):
		var frame: Dictionary = frames[i]
		var pos: Vector3 = frame["position"]
		var right: Vector3 = frame["right"]
		var forward: Vector3 = frame["forward"]
		var width: float = float(frame["width_m"])
		for f in LATERAL_FRACTIONS:
			var origin := pos + right * (float(f) * width) + Vector3(0.0, HEIGHT_ABOVE_M, 0.0)
			var result := GroundSupportProbe.probe(
				body, box, config, Transform3D(Basis.IDENTITY, origin)
			)
			if result.status == GroundSupportProbe.Status.OK and not result.center_supported:
				misses += 1
	return misses


func _swept_counts(
	body: CharacterBody3D,
	box: BoxShape3D,
	config: GroundSupportProbe.Config,
	frames: Array
) -> Dictionary:
	var tick_m := SWEPT_SPEED_MPS / SWEPT_FPS
	var total_length := float(frames[frames.size() - 1]["s"])
	var tick_count := int(total_length / tick_m)
	var center_miss_count := 0
	var ungrounded_count := 0
	var rejected_count := 0
	for tick in range(tick_count):
		var s := float(tick) * tick_m
		body.global_transform = _pose_at(frames, s)
		await physics_frame
		var result := GroundSupportProbe.probe(body, box, config, body.global_transform)
		if result.status != GroundSupportProbe.Status.OK:
			rejected_count += 1
		else:
			if not result.center_supported:
				center_miss_count += 1
			if not result.grounded:
				ungrounded_count += 1
	return {
		"tick_count": tick_count,
		"center_miss_count": center_miss_count,
		"ungrounded_count": ungrounded_count,
		"rejected_count": rejected_count,
	}


func _pose_at(frames: Array, s: float) -> Transform3D:
	var index := 0
	for i in range(frames.size() - 1):
		if float(frames[i]["s"]) <= s and s <= float(frames[i + 1]["s"]):
			index = i
			break
	var a: Dictionary = frames[index]
	var b: Dictionary = frames[index + 1]
	var sa := float(a["s"])
	var sb := float(b["s"])
	var t := 0.0
	if sb > sa:
		t = clampf((s - sa) / (sb - sa), 0.0, 1.0)
	var position: Vector3 = (a["position"] as Vector3).lerp(b["position"], t)
	var right: Vector3 = (a["right"] as Vector3).lerp(b["right"], t)
	var forward: Vector3 = (a["forward"] as Vector3).lerp(b["forward"], t)
	forward = forward.normalized()
	right = (right - forward * right.dot(forward)).normalized()
	var up: Vector3 = right.cross(forward)
	var basis := Basis(right, up, -forward)
	return Transform3D(basis, position + up * HEIGHT_ABOVE_M)


func _await_frames(count: int) -> void:
	for _i in range(count):
		await physics_frame


func _report(probe: Probe, evidence: Dictionary) -> void:
	var report := {
		"checks": probe.checks,
		"checks_total": probe.checks,
		"checks_failed": probe.failures.size(),
		"failed": probe.failures.size(),
		"failures": probe.failures,
		"pass": probe.failures.is_empty(),
		"evidence": evidence,
	}
	print("ROAD_STRIP_SEAM_LAB_FAILURE_PROBE ", JSON.stringify(report))
	print(
		"CHECKS_TOTAL=", probe.checks,
		" CHECKS_FAILED=", probe.failures.size(),
		" FAILED=", probe.failures.size()
	)
	quit(3 if not bool(report["pass"]) else 0)
