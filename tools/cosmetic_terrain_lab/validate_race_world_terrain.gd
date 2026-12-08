extends SceneTree

const WorldScript := preload("res://src/presentation/race_world.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const Support := preload("res://tools/cosmetic_damage_visual_lab/cosmetic_damage_visual_lab_support.gd")

var _checks := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := load("res://scenes/race.tscn") as PackedScene
	if scene == null:
		_fail("race scene missing")
		_finish()
		return
	var world := scene.instantiate() as RaceWorld
	if world == null:
		_fail("race scene root is not RaceWorld")
		_finish()
		return
	world.backend_mode = WorldScript.BackendMode.JOLT
	world.cosmetic_damage_development_enabled = true
	world.cosmetic_terrain_aware_enabled = true
	var config := EventConfig.default_config()
	config.mode = "practice"
	config.participant_count = 1
	config.laps = 1
	config.configuration = "stock"
	config.finish_policy = "free_run"
	config.seeded_grid = false
	world.event_config = config
	root.add_child(world)
	# Only after add_child: NOTIFICATION_READY enables physics processing for a
	# script that overrides _physics_process, so an earlier call has no effect
	# and the settle frames would advance the race
	# (docs/evidence/lab-pacing-nan-gate-20261208.md).
	world.set_physics_process(false)
	for _frame in range(3):
		await process_frame
	await physics_frame
	_check(world._ticks_advanced == 0, "settle frames advance no race tick")
	_check(world._cosmetic_damage_controller != null, "RaceWorld creates cosmetic controller with both opt-ins")
	if world._cosmetic_damage_controller == null:
		_fail("terrain integration cannot proceed without controller")
		world.free()
		_finish()
		return
	var controller := world._cosmetic_damage_controller
	_check(controller.terrain_aware_enabled(), "RaceWorld installs terrain sampler")
	_check(world.cosmetic_development_report()["terrain_aware_enabled"], "RaceWorld report exposes terrain opt-in")
	var car := world._car_nodes[WorldScript.HUMAN_ID] as Node3D
	var point := Support.part_local_point(Support.part_record("car.sparrow", "front_bumper"))
	# Synthetic injection exercises wiring and fixed-tick sampling. This is not an
	# organically published impact from the Jolt contact feed.
	var event := Support.make_event("race-world-terrain", WorldScript.HUMAN_ID, 1, 5.0,
		point, Impact.ContactRegion.FRONT, "terrain-contact", "", Vector3.ZERO, car)
	var consumed: Dictionary = controller.consume_committed_event(event)
	_check(bool(consumed.get("ok", false)) and controller.debris_count() == 1, "synthetic injected committed cosmetic event creates one debris piece")
	var before := int(controller.snapshot()["terrain_queries"])
	controller.advance_visuals(1.0 / 60.0)
	_check(int(controller.snapshot()["terrain_queries"]) == before, "render-frame advance performs no terrain query")
	var grounded_ticks := 0
	var queried_ticks := 0
	for _tick in range(90):
		await physics_frame
		world.advance_fixed_tick()
		var snapshot := controller.snapshot()
		if int(snapshot["terrain_queries"]) > before:
			queried_ticks += 1
		before = int(snapshot["terrain_queries"])
		if not snapshot["debris"].is_empty() and snapshot["debris"][0]["support_state"] == "grounded":
			grounded_ticks += 1
	_check(queried_ticks > 0, "RaceWorld fixed ticks execute terrain sampler")
	_check(grounded_ticks > 0, "RaceWorld debris contacts real baked static road")
	_check(controller.find_children("*", "PhysicsBody3D", true, false).is_empty(), "RaceWorld terrain debris creates no physics bodies")
	world._teardown_cosmetic_damage()
	world._teardown_audio()
	world._exit_tree()
	world.queue_free()
	for _frame in range(5):
		await process_frame
	# Allow the audio server to release the stopped music playback streams.
	OS.delay_msec(250)
	_finish()


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_fail(label)
	else:
		print("RACE_WORLD_TERRAIN_CHECK_PASS ", label)


func _fail(label: String) -> void:
	_failed += 1
	push_error("RACE_WORLD_TERRAIN_CHECK_FAILED: " + label)


func _finish() -> void:
	print("RACE_WORLD_TERRAIN_SUMMARY ", JSON.stringify({"pass": _failed == 0, "checks": _checks, "checks_failed": _failed}))
	quit(0 if _failed == 0 else 1)
