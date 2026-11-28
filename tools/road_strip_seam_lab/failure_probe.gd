extends SceneTree
## Deliberate failing-assertion proof for the road-strip seam laboratory.
##
## It runs the same banked-bend pipeline at one segment per chunk, twice: once
## with the real chunk collision stage, where the collision-only seam slivers
## must support every exact shared-row pose, and once with no collision stage
## at all, where the same real five-ray GroundSupportProbe must report a centre
## miss at every pose. Those two outcomes are real seam evidence, and the
## deliberate failing assertion at the end is what makes the run exit 3, so the
## wrapper can prove a failing check is detectable. The no-stage half also
## proves the validator's zero-miss gate is not vacuous.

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
		_report(probe)
		return
	var document = RoadSourceDocument.parse_document(parsed)["document"]
	var table = RoadArcSampler.build_uniform_table(document, SPACING_M)["table"]
	var frame_table = RoadTransportFrame.build_open_frame_table(table)["frame_table"]
	var bake = RoadStripBaker.bake_open_strip(
		frame_table, {RoadStripBaker.OPTION_MAX_SEGMENTS_PER_CHUNK: 1}
	)
	probe.assert_check(bool(bake.get("ok", false)), "bake ok at one segment per chunk")
	if not bool(bake.get("ok", false)):
		_report(probe)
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

	var stage := Node3D.new()
	stage.name = "SeamProbeStage"
	root.add_child(stage)
	for chunk in bake["chunks"]:
		var static_body := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		collision.shape = chunk.shape
		static_body.add_child(collision)
		stage.add_child(static_body)
	await _await_frames(SETTLE_FRAMES)
	var supported_misses := _count_center_misses(frames, body, box, config)
	probe.equal(supported_misses, 0, "real chunk stage supports every shared-row pose")

	stage.get_parent().remove_child(stage)
	stage.free()
	await _await_frames(SETTLE_FRAMES)
	var bare_misses := _count_center_misses(frames, body, box, config)
	probe.assert_check(bare_misses > 0, "no collision stage produces centre misses")
	probe.equal(
		bare_misses,
		_count_poses(frames),
		"every pose misses without a collision stage"
	)
	# The deliberate failure, so the wrapper can prove a failing check exits
	# nonzero. The seam evidence above is what makes it more than a boolean.
	probe.assert_check(false, "deliberate failure: a failing assertion must fail the run")

	body.get_parent().remove_child(body)
	body.free()
	_report(probe)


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


func _await_frames(count: int) -> void:
	for _i in range(count):
		await physics_frame


func _report(probe: Probe) -> void:
	var report := {
		"checks": probe.checks,
		"checks_total": probe.checks,
		"checks_failed": probe.failures.size(),
		"failed": probe.failures.size(),
		"failures": probe.failures,
		"pass": probe.failures.is_empty(),
	}
	print("ROAD_STRIP_SEAM_LAB_FAILURE_PROBE ", JSON.stringify(report))
	print(
		"CHECKS_TOTAL=", probe.checks,
		" CHECKS_FAILED=", probe.failures.size(),
		" FAILED=", probe.failures.size()
	)
	quit(3 if not bool(report["pass"]) else 0)
