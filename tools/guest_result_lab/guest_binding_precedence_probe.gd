extends SceneTree
const RaceScene := preload("res://scenes/race.tscn")
const Presentation := preload("res://src/presentation/flow_scene.gd")
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	Presentation.selected_profile_slot = 0
	var world := RaceScene.instantiate() as RaceWorld
	var session := ProfileSession.new("user://precedence.json", "", "player_one", "precedence-probe")
	world.bind_solo_profile(session, ProfileSchemaV2.default_profile())
	var refusal: bool = not world.bind_guest_profile()
	root.add_child(world)
	# Only after add_child: NOTIFICATION_READY enables physics processing for a
	# script that overrides _physics_process, so an earlier call has no effect
	# (docs/evidence/lab-pacing-nan-gate-20261208.md).
	world.set_physics_process(false)
	await process_frame
	var settled: bool = world._ticks_advanced == 0
	var saved_ok: bool = world.setup_error.is_empty() and world._solo_profile_session == session and not world._solo_profile.is_empty() and world.flow.snapshot()["profile_persistence"] == GameFlow.ProfilePersistence.SAVED
	world.free()
	Presentation.selected_profile_slot = 1
	var guest := RaceScene.instantiate() as RaceWorld
	var guest_bound: bool = guest.bind_guest_profile()
	root.add_child(guest)
	guest.set_physics_process(false)
	await process_frame
	settled = settled and guest._ticks_advanced == 0
	var guest_ok: bool = guest.setup_error.is_empty() and guest.flow.snapshot()["profile_persistence"] == GameFlow.ProfilePersistence.MEMORY_ONLY
	var post_init_refusal: bool = not guest.bind_guest_profile()
	guest.free()
	var ok := saved_ok and refusal and guest_bound and guest_ok and post_init_refusal and settled
	print("GUEST_BINDING_PRECEDENCE ", JSON.stringify({"pass": ok, "saved_preserved": saved_ok, "bound_saved_rejected_guest": refusal, "guest_explicit": guest_bound and guest_ok, "post_init_refused": post_init_refusal, "settle_ran_no_tick": settled}))
	quit(0 if ok else 1)
