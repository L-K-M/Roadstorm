extends SceneTree
## Fail-closed control: the contact recipe with car-car collision removed must
## not publish. Exit 1 is the expected result; the runner requires that refusal.

const Lab := preload("res://tools/jolt_eight_car_lab/jolt_eight_car_lab.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	var sampled: Dictionary = ArcSampler.build_uniform_table(parsed.document, 2.0)
	var built: Dictionary = TransportFrame.build_closed_frame_table(sampled.table)
	var baked: Dictionary = Baker.bake(built.frame_table)
	var lab = Lab.build(self, built.frame_table, baked.scene)
	var scenario := Lab.Scenario.new()
	scenario.id = "failure_probe_collision_suppressed"
	scenario.max_ticks = 60
	scenario.collision_enabled = false
	var result: Dictionary = await lab.run(self, scenario)
	var refused: bool = not bool(result.pass) and result.events.is_empty() \
		and result.failure.is_empty() and int(result.steps) == 480
	print("JOLT_EIGHT_FAILURE_PROBE ", JSON.stringify({
		"pass": refused, "expected_validator_refusal": true,
		"events": result.events.size(), "steps": result.steps, "ticks": result.ticks,
	}))
	print("CHECKS_TOTAL=1 CHECKS_FAILED=", 0 if refused else 1)
	lab.root.free()
	quit(0 if refused else 1)
