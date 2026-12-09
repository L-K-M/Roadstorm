extends SceneTree
## ci-timeout: 300
## Pending race-result regression. A failed profile publication after a solo
## result must be retained in memory, offer only Retry Save, Export Result and
## Return to Menu, refuse every replay path, block profile-writing starts and
## slot switches in the menu, and be acknowledged exactly once by a later
## successful retry. Another writer's save makes retry hold; only a confirmed
## discard clears a held result.
##
## Real menu, RaceWorld, GameFlow, RaceProgress, CareerCup, ArcadeRushRecords
## and ProfileSession paths run. Quick Race and Career results are synthetic:
## ordered gate crossings are fed to RaceState instead of driving laps. The
## Arcade Rush run is driven by the existing lab driver. Write failures come
## from a filesystem seam. The store is loaded dynamically so this file
## also parses on a revision without it and fails there for behavioral reasons.

const Store = preload("res://src/save/profile_store.gd")
const Recovery = preload("res://src/save/snapshot_recovery.gd")
const Session = preload("res://src/save/profile_session.gd")
const MENU := preload("res://scenes/main_menu.tscn")
const STORE_PATH := "res://src/save/pending_result_store.gd"
const ID := "player_one"
const MIN_CHECKS := 100
const NOT_SAVED := "RESULT NOT SAVED"
const PENDING_BUTTONS := ["Retry Save", "Export Result", "Return to Menu (Esc)"]
const HOLD_CONFLICTING := "hold_current_conflicting"
const HOLD_NEWER := "hold_current_newer"
const SCENE_WAIT_FRAMES := 240
const EMPTY_TICKS_PER_LAP := 30
const RUSH_CAR_ID := "car.balanced_starter"
const RUSH_MAX_TICKS := 25000
const TIME_ATTACK_CAR_ID := "car.balanced_starter"
const TIME_ATTACK_MAX_TICKS := 39000
const GHOST_ROOT := "user://ghosts"


## Real filesystem whose publication can be switched to a reported failure.
class FaultSeam extends Recovery.FileSystem:
	var fail_writes := false
	var failed_writes := 0
	var writes := 0

	func write_bundle(primary_path: String, backup_path: String, new_text: String, old_text: String, stage := "") -> Error:
		if fail_writes:
			failed_writes += 1
			return ERR_CANT_CREATE
		writes += 1
		return super.write_bundle(primary_path, backup_path, new_text, old_text, stage)


var _user_root := ""
var _checks := 0
var _failures: Array[String] = []
var _intentional_failure := false
var _store: Variant = null
var _seam: FaultSeam = null


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			_intentional_failure = true
		else:
			printerr("unknown pending result test argument: " + argument)
			quit(2)
			return
	_user_root = "user://pending-result-ci-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_user_root)) != OK:
		printerr("PENDING_RESULT cannot create scratch " + _user_root)
		quit(2)
		return
	if ResourceLoader.exists(STORE_PATH):
		_store = load(STORE_PATH)
	_check(_store != null, "pending result store exists")
	if _store != null:
		_store.export_directory = _user_root.path_join("exports")
	_run.call_deferred()


func _run() -> void:
	await _quick_race_failure_and_retry()
	await _held_by_another_writer_then_discard()
	await _career_failure_and_retry()
	await _arcade_rush_failure_and_retry()
	# Ghost blobs live under the fixed user://ghosts/ root, which is the real
	# player directory when the canonical project runs this test. Remove only
	# files this case created, whether or not it returned early.
	var ghosts_before := _ghost_files()
	await _time_attack_failure_and_retry()
	for file in _ghost_files():
		if not ghosts_before.has(file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(GHOST_ROOT.path_join(file)))
	_store_contract()
	if _intentional_failure:
		_check(false, "deliberate failure probe")
	_remove_tree(ProjectSettings.globalize_path(_user_root))
	await create_timer(0.5).timeout
	await process_frame
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("PENDING_RESULT_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


func _quick_race_failure_and_retry() -> void:
	var primary := _profile_path("quick")
	_seam = FaultSeam.new()
	var menu := await _open_menu(primary)
	menu._on_save_pressed()
	var base := _load(primary)
	_check(base.ok and base.generation == 1, "quick: profile saved before the race")
	if not base.ok:
		return
	var base_credits := int(base.profile["credits"])
	var event_id := "event-%012d" % int(base.profile["next_event_sequence"])
	menu._quick_race_laps.select(0)
	menu._on_race_graybox_pressed()
	var world := await _await_world()
	_check(world != null and world._initialized and world._solo_profile_session != null, "quick: saved-profile Quick Race starts")
	if world == null or not world._initialized:
		return
	_finish_race(world)
	_seam.fail_writes = true
	world._submit_results()
	var accepted := world.flow.accepted_result()
	_check(accepted.get("outcome") == GameFlow.Outcome.COMPLETED and accepted.get("reward_eligible") == true, "quick: synthetic finish is an eligible completion")
	_check(_seam.failed_writes == 1, "quick: exactly one publication attempt failed")
	var record := _pending()
	_check(not record.is_empty(), "quick: failed credit save registers a pending result")
	var candidate: Dictionary = record.get("candidate", {})
	var candidate_credits := int(candidate.get("credits", -1))
	_check(record.get("mode") == "quick_race" and record.get("profile_id") == ID, "quick: record names the mode and profile")
	_check(record.get("primary_path") == primary and record.get("backup_path") == primary + ".bak", "quick: record names the slot paths")
	_check(record.get("event", {}).get("event_id") == event_id, "quick: record keeps the pre-GO event identity")
	_check(int(record.get("base_generation", -1)) == 1 and int(record.get("candidate_generation", -1)) == 2, "quick: base and candidate generations frozen")
	_check(record.get("base_canonical") == Store.serialize_profile(base.profile).message, "quick: canonical base text frozen")
	_check(candidate_credits > base_credits and candidate.get("applied_transaction_ids", []).has(event_id), "quick: sealed candidate carries the payout and receipt")
	_check(str(record.get("candidate_digest", "")).length() == 64, "quick: candidate digest recorded")
	_check(record.get("last_error_code") == Store.WRITE_FAILED and int(record.get("attempts", 0)) == 1, "quick: last error and attempt count recorded")
	_check(record.get("summary", {}).get("result", {}).get("attempt_id") == world.attempt_id, "quick: plain result summary retained")
	_check(world._results.text.contains(NOT_SAVED), "quick: results say the result is not saved")
	_check(not world._results.text.contains("credits earned"), "quick: credits are not shown as earned")
	_check(world._flow_button_texts() == PENDING_BUTTONS, "quick: results offer only Retry Save, Export Result and Return to Menu")
	var attempt := world.attempt_id
	_check(not world.rematch(), "quick: rematch() refuses while pending")
	_check(not world._results.text.is_empty() and world.flow.snapshot()["state"] == GameFlow.State.RESULTS and world.attempt_id == attempt, "quick: refused rematch keeps the results")
	_press_rematch_inputs(world)
	world._on_button("rematch")
	_check(world.flow.snapshot()["state"] == GameFlow.State.RESULTS and world.attempt_id == attempt, "quick: R, pad Y and the button path cannot rematch")
	world._on_button("next_race")
	_check(current_scene == world, "quick: a pending result also blocks direct next-course launch")
	var disk := _load(primary)
	_check(disk.ok and disk.generation == 1 and int(disk.profile["credits"]) == base_credits, "quick: disk keeps the old wallet")
	_check(int(FlowScene.profile_snapshot.get("credits", -1)) == base_credits, "quick: published wallet snapshot is not updated")
	world._on_button("export_result")
	var exports := _export_files()
	_check(exports.size() == 1, "quick: export writes one file")
	if exports.size() == 1:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(exports[0]))
		var document: Dictionary = parsed if parsed is Dictionary else {}
		var exported: Dictionary = document.get("record", {})
		_check(document.get("candidate_digest") == record.get("candidate_digest"), "quick: export holds the candidate digest")
		_check(document.get("last_error", {}).get("code") == Store.WRITE_FAILED, "quick: export holds the last error")
		_check(exported.get("event", {}).get("event_id") == event_id and Store.parse_profile(str(exported.get("candidate_canonical", ""))).ok, "quick: export holds the event and a valid candidate")
	var first_export := exports[0] if exports.size() == 1 else ""
	var first_export_hash := FileAccess.get_sha256(first_export) if not first_export.is_empty() else ""
	_check(_has_pending(), "quick: export keeps the result pending")
	world._on_button("export_result")
	exports = _export_files()
	_check(exports.size() == 2, "quick: a second export creates a new file")
	_check(not first_export.is_empty() and exports.has(first_export) and FileAccess.get_sha256(first_export) == first_export_hash, "quick: the first export is never overwritten")
	var retry := root.gui_get_focus_owner() as Button
	_check(retry != null and retry.text == "Retry Save", "quick: pending save retry receives initial focus")
	var accept_retry := InputEventJoypadButton.new()
	accept_retry.device = RaceWorld.CONTROLLER_DEVICE
	accept_retry.button_index = ControllerMap.JOY_BUTTON_A
	accept_retry.pressed = true
	root.push_input(accept_retry)
	accept_retry.pressed = false
	root.push_input(accept_retry)
	record = _pending()
	_check(not record.is_empty() and int(record.get("attempts", 0)) == 2 and _seam.failed_writes == 2, "quick: retry during the fault fails and counts the attempt")
	_check(world._results.text.contains(NOT_SAVED)
		and world._flow_button_texts() == ["Retry Save", "Export Result", "Return to Menu (Back)"],
		"quick: failed pad retry keeps pending actions and refreshes the device prompt")
	# Leave through the real deferred change_scene_to_file. Guest selection keeps
	# that scene-file menu away from the default profile paths.
	FlowScene.selected_profile_slot = 0
	_check(world.return_to_menu(), "quick: Return to Menu is allowed")
	var real_menu := (await _await_scene_file(MENU.resource_path)) as MainMenuPlaceholder
	_check(real_menu != null and real_menu._guest and _has_pending(), "quick: pending result survives the real scene change to the menu")
	if real_menu != null:
		var real_banner: Variant = real_menu.get("_pending_box")
		_check(real_banner is Control and (real_banner as Control).visible, "quick: the real menu scene shows the pending banner")
		# Guest writes nothing and stays available.
		real_menu._on_race_graybox_pressed()
		var guest := await _await_world()
		_check(guest != null and guest._initialized and guest._solo_profile_session == null, "quick: Guest Quick Race starts while pending")
	await _close_scene()
	menu = await _open_menu(primary)
	var banner: Variant = menu.get("_pending_box")
	var banner_status: Variant = menu.get("_pending_status")
	_check(banner is Control and (banner as Control).visible, "quick: menu shows the pending banner")
	_check(banner_status is Label and (banner_status as Label).text.contains("UNSAVED RACE RESULT") and (banner_status as Label).text.contains(Store.WRITE_FAILED), "quick: banner names the result and error")
	_check(menu._credits.text == "%d credits" % base_credits, "quick: menu wallet is the saved wallet")
	menu = await _expect_starts_blocked(menu, primary, "quick")
	menu._on_profile_slot_selected(2)
	_check(menu._selected_slot == 1 and menu._profile_status.text.contains("refused"), "quick: switching to another saved slot is refused")
	menu._select_profile_slot(3)
	_check(menu._selected_slot == 1, "quick: direct slot selection is refused too")
	menu._on_profile_slot_selected(0)
	_check(menu._guest and menu._selected_slot == 0, "quick: Guest stays selectable")
	menu._on_profile_slot_selected(1)
	_check(menu._selected_slot == 1 and not menu._guest, "quick: the pending result's own slot can be reselected")
	# Practice writes nothing and stays available on the saved slot.
	menu._on_practice_pressed()
	var practice := await _await_world()
	_check(practice != null and practice._initialized and practice._active_event.mode == "practice", "quick: Practice starts while pending")
	await _close_scene()
	menu = await _open_menu(primary)
	banner = menu.get("_pending_box")
	_check(banner is Control and (banner as Control).visible, "quick: banner persists across menu instances")
	var retry_button: Variant = menu.get("_pending_retry")
	if retry_button is Button:
		(retry_button as Button).pressed.emit()
	_check(_has_pending() and int(_pending().get("attempts", 0)) == 3, "quick: menu retry during the fault keeps the result")
	_seam.fail_writes = false
	var writes_before := _seam.writes
	if retry_button is Button:
		(retry_button as Button).pressed.emit()
	_check(not _has_pending(), "quick: menu retry after the fault acknowledges the result")
	_check(_seam.writes == writes_before + 1, "quick: acknowledgement wrote exactly once")
	disk = _load(primary)
	_check(disk.ok and disk.generation == 2 and int(disk.profile["credits"]) == candidate_credits, "quick: credits applied once on disk")
	_check(disk.ok and Store.serialize_profile(disk.profile).message == Store.serialize_profile(candidate).message, "quick: disk holds the exact frozen candidate")
	_check(banner is Control and not (banner as Control).visible, "quick: banner hidden after acknowledgement")
	_check(menu._credits.text == "%d credits" % candidate_credits and menu._profile_status.text.contains("Result saved"), "quick: menu shows the acknowledged wallet")
	if retry_button is Button:
		(retry_button as Button).pressed.emit()
	var again: Variant = _store.retry(_seam) if _store != null else null
	_check(again != null and not again.ok and again.code == "no_pending", "quick: a second retry has nothing to save")
	disk = _load(primary)
	_check(_seam.writes == writes_before + 1 and disk.ok and disk.generation == 2 and int(disk.profile["credits"]) == candidate_credits, "quick: repeated retry and reload do not double the credits")
	var replay := RaceProgress.complete(disk.profile, accepted, event_id, 1, 1_000_000, 0.0)
	_check(replay.get("already_applied", false) and not replay.has("profile"), "quick: the saved event cannot pay again")
	for index in menu._course_option.item_count:
		if menu._course_option.get_item_metadata(index) == "course.stormpeak_finale":
			menu._course_option.select(index)
			break
	menu._quick_race_laps.select(1)
	menu._quick_race_difficulty.select(1)
	menu._on_race_graybox_pressed()
	var next := await _await_world()
	_check(next != null and next._initialized and next._solo_event_id == "event-%012d" % (int(base.profile["next_event_sequence"]) + 1), "quick: profile events start again after acknowledgement")
	if next != null and next._initialized:
		await _next_course_from_result(next, primary)
	await _close_scene()


func _next_course_from_result(world: RaceWorld, primary: String) -> void:
	_finish_race(world)
	world._submit_results()
	var expected := world.event_config.to_dictionary()
	expected["course_id"] = "course.riviera_run"
	var reference := EventConfig.reference_event_duration("course.riviera_run", world.event_config.laps)
	expected["reference_event_seconds"] = reference.get("seconds", 0.0)
	var saved := _load(primary)
	var result_scene_id := world.get_instance_id()
	var focused := root.gui_get_focus_owner() as Button
	_check(focused != null and focused.text == "Race Riviera Run"
		and world._flow_button_texts().has("Rematch (R)"),
		"quick: the last course offers a focused action to wrap back to Riviera")
	if focused == null:
		return
	var accept := InputEventJoypadButton.new()
	accept.device = RaceWorld.CONTROLLER_DEVICE
	accept.button_index = ControllerMap.JOY_BUTTON_A
	accept.pressed = true
	root.push_input(accept)
	root.push_input(accept)
	var racer := await _await_world()
	_check(racer != null and racer.get_instance_id() != result_scene_id and racer._initialized,
		"quick: one A press changes to a fresh race scene")
	if racer == null:
		return
	_check(racer.event_config.to_dictionary() == expected,
		"quick: follow-on race changes the course and recalculates its reference duration")
	_check(saved.ok and racer._solo_profile_session != null
		and racer._solo_event_id == "event-%012d" % int(saved.profile["next_event_sequence"]),
		"quick: follow-on race keeps the saved slot and advances the event identity")
	var after := _load(primary)
	_check(saved.ok and after.ok and after.profile == saved.profile,
		"quick: the transition does not publish the completed race again")


func _held_by_another_writer_then_discard() -> void:
	var primary := _profile_path("held")
	_seam = FaultSeam.new()
	var menu := await _open_menu(primary)
	menu._on_save_pressed()
	menu._quick_race_laps.select(0)
	menu._on_race_graybox_pressed()
	var world := await _await_world()
	_check(world != null and world._initialized, "held: Quick Race starts")
	if world == null or not world._initialized:
		return
	_finish_race(world)
	_seam.fail_writes = true
	world._submit_results()
	_check(_has_pending(), "held: failed save registers a pending result")
	var other := Session.new(primary, primary + ".bak", ID, "other-writer")
	var loaded := other.load()
	var changed := loaded.profile.duplicate(true)
	changed["generation"] = int(changed["generation"]) + 1
	changed["display_name"] = "Other Writer"
	_check(loaded.ok and other.save(changed).ok, "held: another writer saves the same generation the candidate needs")
	var other_bytes := FileAccess.get_sha256(primary)
	_seam.fail_writes = false
	var writes_before := _seam.writes
	world._on_button("retry_save")
	var record := _pending()
	_check(not record.is_empty() and record.get("last_error_code") == HOLD_CONFLICTING, "held: retry over a changed base holds")
	_check(_seam.writes == writes_before and FileAccess.get_sha256(primary) == other_bytes, "held: hold writes nothing")
	_check(world._results.text.contains(NOT_SAVED) and world._results.text.contains("not merged"), "held: results explain the hold")
	_check(world._flow_button_texts() == PENDING_BUTTONS and not world.rematch(), "held: still no replay")
	loaded = other.load()
	changed = loaded.profile.duplicate(true)
	changed["generation"] = int(changed["generation"]) + 1
	_check(other.save(changed).ok, "held: another writer advances a newer generation")
	world._on_button("retry_save")
	_check(_pending().get("last_error_code") == HOLD_NEWER and _load(primary).generation == 3, "held: a newer generation holds without rebasing")
	await _close_scene()
	menu = await _open_menu(primary)
	menu = await _expect_starts_blocked(menu, primary, "held")
	var discard: Variant = menu.get("_pending_discard")
	if discard is Button:
		(discard as Button).pressed.emit()
	_check(_has_pending(), "held: one discard press does not discard")
	_check(discard is Button and (discard as Button).text.begins_with("Confirm Discard"), "held: discard asks for confirmation")
	menu._on_race_graybox_pressed()
	_check(current_scene == menu and _has_pending(), "held: an armed discard still blocks starts")
	menu = await _menu_after_start(menu, primary)
	if discard is Button:
		(discard as Button).pressed.emit()
	_check(_has_pending() and discard is Button and (discard as Button).text.begins_with("Confirm Discard"), "held: after another action the next press only re-arms")
	if discard is Button:
		(discard as Button).pressed.emit()
	_check(not _has_pending(), "held: the confirming press discards the result")
	_check(_load(primary).generation == 3, "held: discard writes nothing")
	menu._on_profile_slot_selected(2)
	_check(menu._selected_slot == 2, "held: slot switching is allowed after discard")
	menu._on_profile_slot_selected(1)
	menu._on_race_graybox_pressed()
	var next := await _await_world()
	_check(next != null and next._initialized, "held: profile events start again after discard")
	await _close_scene()


func _career_failure_and_retry() -> void:
	var primary := _profile_path("career")
	_seam = FaultSeam.new()
	var menu := await _open_menu(primary)
	menu._on_save_pressed()
	menu._on_career_pressed()
	var world := await _await_world()
	_check(world != null and world._initialized and world._active_event.mode == "career", "career: round 1 starts from the menu")
	if world == null or not world._initialized:
		return
	var started := _load(primary)
	_finish_race(world)
	_seam.fail_writes = true
	world._submit_results()
	var record := _pending()
	var token := str(world.career_context["pending_token"])
	_check(record.get("mode") == "career", "career: failed round save registers a pending result")
	_check(record.get("event", {}).get("pending_token") == token and int(record.get("event", {}).get("round_index", -1)) == 0, "career: record keeps the cup token and round")
	_check(world._results.text.contains(NOT_SAVED) and not world._results.text.contains("credits earned") and not world._results.text.contains("Next: round"), "career: results say not saved and claim no payout")
	_check(world._flow_button_texts() == PENDING_BUTTONS, "career: no Retry Round while the save is pending")
	_check(not world.rematch(), "career: rematch() refuses while pending")
	var disk := _load(primary)
	_check(disk.ok and disk.generation == started.generation and disk.profile["cups"]["cup.coastal"]["event_results"].is_empty(), "career: disk round stays pending")
	_seam.fail_writes = false
	var writes_before := _seam.writes
	world._on_button("retry_save")
	_check(not _has_pending(), "career: retry from results acknowledges the round")
	_check(world._results.text.contains("credits earned") and world._results.text.contains("Next: round 2/2") and not world._results.text.contains(NOT_SAVED), "career: results show the saved outcome after acknowledgement")
	_check(world._flow_button_texts() == ["Return to Menu (Esc)"] and not world.rematch(), "career: an acknowledged round cannot be re-driven")
	disk = _load(primary)
	var candidate: Dictionary = record.get("candidate", {})
	_check(disk.ok and disk.generation == started.generation + 1 and disk.profile["cups"]["cup.coastal"]["event_results"].size() == 1, "career: one round committed")
	_check(disk.ok and int(disk.profile["credits"]) == int(candidate.get("credits", -1)) and int(disk.profile["credits"]) > int(started.profile["credits"]), "career: round credits applied once")
	world._on_button("retry_save")
	_check(_seam.writes == writes_before + 1 and _load(primary).generation == started.generation + 1, "career: a second retry writes nothing")
	await _close_scene()


func _arcade_rush_failure_and_retry() -> void:
	# A record mode driven by the real lab driver: no credits, but the record
	# consumes the event sequence and must follow the same pending rules.
	var primary := _profile_path("rush")
	_seam = FaultSeam.new()
	var menu := await _open_menu(primary)
	menu._on_save_pressed()
	var base := _load(primary)
	_check(base.ok, "rush: profile saved before the run")
	for index in menu._car_option.item_count:
		if menu._car_option.get_item_metadata(index) == RUSH_CAR_ID:
			menu._car_option.select(index)
	menu._on_arcade_rush_pressed()
	var world := await _await_world()
	_check(world != null and world._initialized and world._arcade_rush != null, "rush: Arcade Rush starts from the menu")
	if world == null or not world._initialized or world._arcade_rush == null or not base.ok:
		await _close_scene()
		return
	world.set_physics_process(false)
	_seam.fail_writes = true
	for _tick in RUSH_MAX_TICKS:
		if world.flow.snapshot()["state"] == GameFlow.State.RESULTS or not world.last_step_error.is_empty():
			break
		world.advance_fixed_tick(world._lab_command())
	_check(world._arcade_rush.timer.state == ArcadeRushTimer.State.SUCCEEDED, "rush: the lab driver completes the run")
	var record := _pending()
	var event_id := "event-%012d" % int(base.profile["next_event_sequence"])
	_check(record.get("mode") == "arcade_rush" and record.get("event", {}).get("event_id") == event_id, "rush: failed record save registers a pending result")
	_check(world._results.text.contains(NOT_SAVED) and not world._results.text.contains("Personal best saved"), "rush: results claim no saved record")
	_check(world._flow_button_texts() == PENDING_BUTTONS, "rush: no Retry while the save is pending")
	var attempt := world.attempt_id
	_check(not world.rematch(), "rush: rematch() refuses while pending")
	_press_rematch_inputs(world)
	_check(world.flow.snapshot()["state"] == GameFlow.State.RESULTS and world.attempt_id == attempt, "rush: R and pad Y cannot start another run")
	_check(_load(primary).generation == base.generation, "rush: disk keeps the old generation")
	_seam.fail_writes = false
	world._on_button("retry_save")
	var disk := _load(primary)
	_check(not _has_pending() and world._results.text.contains("Personal best saved") and not world._results.text.contains(NOT_SAVED), "rush: retry acknowledges the record")
	_check(disk.ok and disk.generation == base.generation + 1 and disk.profile["records"].size() == 1 and int(disk.profile["next_event_sequence"]) == int(base.profile["next_event_sequence"]) + 1, "rush: one record and one sequence step on disk")
	_check(world._flow_button_texts().has("Retry (R)") and world.rematch(), "rush: a fresh run starts after acknowledgement")
	_check(world._solo_event_id == "event-%012d" % (int(base.profile["next_event_sequence"]) + 1), "rush: the next run uses the acknowledged profile's next event")
	await _close_scene()


func _time_attack_failure_and_retry() -> void:
	# A record mode that also writes a content-addressed ghost blob before the
	# profile publication. The blob is kept; the profile must not reference it
	# until the retried publication is acknowledged.
	var primary := _profile_path("time-attack")
	_seam = FaultSeam.new()
	var menu := await _open_menu(primary)
	menu._on_save_pressed()
	var base := _load(primary)
	_check(base.ok, "time attack: profile saved before the run")
	for index in menu._car_option.item_count:
		if menu._car_option.get_item_metadata(index) == TIME_ATTACK_CAR_ID:
			menu._car_option.select(index)
	menu._on_time_attack_pressed()
	var world := await _await_world()
	_check(world != null and world._initialized and world._time_attack != null, "time attack: Time Attack starts from the menu")
	if world == null or not world._initialized or world._time_attack == null or not base.ok:
		await _close_scene()
		return
	world.set_physics_process(false)
	_seam.fail_writes = true
	for _tick in TIME_ATTACK_MAX_TICKS:
		if world.flow.snapshot()["state"] == GameFlow.State.RESULTS or not world.last_step_error.is_empty():
			break
		world.advance_fixed_tick(world._lab_command())
	var timed := world._time_attack.session.snapshot()
	_check(timed["state"] == "completed", "time attack: the lab driver completes a flying lap")
	var record := _pending()
	var event_id := "event-%012d" % int(base.profile["next_event_sequence"])
	_check(record.get("mode") == "time_attack" and record.get("event", {}).get("event_id") == event_id, "time attack: failed record save registers a pending result")
	var candidate: Dictionary = record.get("candidate", {})
	var ghost_entries: Array = candidate.get("ghost_index", {}).values()
	_check(candidate.get("records", {}).size() == 1 and ghost_entries.size() == 1
		and candidate["records"].keys() == candidate["ghost_index"].keys(), "time attack: the frozen candidate carries the record and its ghost under one key")
	var ghost_path := ""
	if ghost_entries.size() == 1 and ghost_entries[0] is Dictionary:
		ghost_path = str(ghost_entries[0].get("path", ""))
	_check(not ghost_path.is_empty() and FileAccess.file_exists(ghost_path), "time attack: the ghost blob is on disk for the retry")
	_check(world._results.text.contains(NOT_SAVED) and not world._results.text.contains("Personal best and ghost saved"), "time attack: results claim no saved record")
	_check(world._flow_button_texts() == PENDING_BUTTONS, "time attack: no Retry while the save is pending")
	var attempt := world.attempt_id
	_check(not world.rematch(), "time attack: rematch() refuses while pending")
	_press_rematch_inputs(world)
	_check(world.flow.snapshot()["state"] == GameFlow.State.RESULTS and world.attempt_id == attempt, "time attack: R and pad Y cannot start another run")
	var held := _load(primary)
	_check(held.generation == base.generation and held.profile["records"].is_empty() and held.profile["ghost_index"].is_empty(), "time attack: disk keeps the old generation without the record")
	_seam.fail_writes = false
	world._on_button("retry_save")
	var disk := _load(primary)
	_check(not _has_pending() and world._results.text.contains("Personal best and ghost saved") and not world._results.text.contains(NOT_SAVED), "time attack: retry acknowledges the record")
	_check(disk.ok and disk.generation == base.generation + 1 and disk.profile["records"].size() == 1 and int(disk.profile["credits"]) == int(base.profile["credits"]), "time attack: one record and no credits on disk")
	_check(disk.ok and Store.serialize_profile(disk.profile).message == Store.serialize_profile(candidate).message, "time attack: disk holds exactly the frozen candidate")
	if disk.ok and disk.profile["ghost_index"].size() == 1:
		var loaded := TimeAttackGhostStore.new().load(disk.profile["ghost_index"].values()[0], timed["identity"])
		_check(loaded.ok, "time attack: the published ghost verifies after retry")
	else:
		_check(false, "time attack: the published profile indexes one ghost")
	_check(world._flow_button_texts().has("Retry (R)") and world.rematch(), "time attack: a fresh run starts after acknowledgement")
	await _close_scene()


func _ghost_files() -> PackedStringArray:
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(GHOST_ROOT)):
		return PackedStringArray()
	return DirAccess.get_files_at(ProjectSettings.globalize_path(GHOST_ROOT))


func _store_contract() -> void:
	if _store == null:
		_check(false, "store contract: store missing")
		return
	var primary := _profile_path("contract")
	var session := Session.new(primary, primary + ".bak", ID, "contract")
	var profile := ProfileSchemaV2.default_profile(ID, "Contract")
	profile["credits"] = 40
	var node := Node.new()
	var frozen: Variant = _store.freeze("quick_race", session, profile, {"event_id": "event-000000000001"}, {"node": node})
	node.free()
	_check(not frozen.ok, "store: object references are refused")
	frozen = _store.freeze("practice", session, profile, {"event_id": "event-000000000001"}, {})
	_check(not frozen.ok, "store: non-writing modes are refused")
	frozen = _store.freeze("quick_race", session, profile, {"event_id": "event-000000000001"}, {"detail": "40 credits"})
	_check(frozen.ok and frozen.record["base_canonical"] == "" and int(frozen.record["base_generation"]) == 0, "store: a fresh slot freezes an absent base")
	var registered: Variant = _store.register(frozen.record, Store.WRITE_FAILED, "seam")
	_check(registered.ok and _has_pending(), "store: register retains the record")
	var copy := _pending()
	copy["candidate"]["credits"] = 999
	_check(int(_pending()["candidate"]["credits"]) == 40, "store: reads are deep copies")
	var second: Variant = _store.register(frozen.record, Store.WRITE_FAILED, "seam")
	_check(not second.ok and second.code == "pending_exists", "store: at most one pending result")
	_check(not _store.discard("0".repeat(64)).ok and _has_pending(), "store: a stale confirmation cannot discard")
	var retried: Variant = _store.retry(FaultSeam.new())
	_check(retried.ok and retried.code == "saved" and not _has_pending(), "store: absent base retries as a new profile")
	_check(_load(primary).ok and int(_load(primary).profile["credits"]) == 40, "store: new profile holds the candidate")
	registered = _store.register(frozen.record, Store.WRITE_FAILED, "seam")
	retried = _store.retry(FaultSeam.new())
	_check(retried.ok and retried.code == "already_saved" and not _has_pending(), "store: an already published candidate is acknowledged without a write")
	var other := profile.duplicate(true)
	other["credits"] = 41
	frozen = _store.freeze("quick_race", Session.new(primary + ".other", primary + ".other.bak", ID, "contract"), other, {"event_id": "event-000000000001"}, {})
	registered = _store.register(frozen.record, Store.WRITE_FAILED, "seam")
	var fresh := Session.new(primary + ".other", primary + ".other.bak", ID, "contract-writer")
	_check(fresh.save(profile).ok, "store: another writer creates the slot first")
	retried = _store.retry(FaultSeam.new())
	_check(not retried.ok and retried.code == "profile_created_elsewhere" and _has_pending(), "store: an absent base never overwrites a profile created elsewhere")
	_check(_store.discard(str(_pending()["candidate_digest"])).ok and not _has_pending(), "store: the matching confirmation discards")


func _expect_starts_blocked(menu: MainMenuPlaceholder, primary: String, label: String) -> MainMenuPlaceholder:
	var before := FileAccess.get_sha256(primary)
	for entry: Array in [["Quick Race", "_on_race_graybox_pressed"], ["Time Attack", "_on_time_attack_pressed"],
			["Arcade Rush", "_on_arcade_rush_pressed"], ["Career", "_on_career_pressed"]]:
		menu.call(entry[1])
		var message: String = menu._career_refusal if entry[0] == "Career" else menu._profile_status.text
		_check(current_scene == menu and message.begins_with(entry[0] + " refused") and message.contains("unsaved"), "%s: %s start blocked" % [label, entry[0]])
		menu = await _menu_after_start(menu, primary)
	menu._name_edit.text = "Blocked Edit"
	menu._on_save_pressed()
	_check(menu._profile_status.text.begins_with("Profile save refused"), "%s: profile save blocked" % label)
	# A real paint change, which would otherwise be a valid garage save.
	menu._on_garage_paint(1)
	_check(menu._profile_status.text.begins_with("Garage save refused") and menu._garage_panel._status.text.begins_with("Not saved: Garage save refused"),
		"%s: garage save blocked" % label)
	_check(FileAccess.get_sha256(primary) == before, "%s: blocked actions write nothing" % label)
	menu._name_edit.text = str(menu._profile["display_name"])
	return menu


## A start that should have been refused may still change scenes on code
## without the gate. Leave that scene and reopen the menu so checks continue.
func _menu_after_start(menu: MainMenuPlaceholder, primary: String) -> MainMenuPlaceholder:
	await process_frame
	await process_frame
	if is_instance_valid(menu) and current_scene == menu:
		return menu
	await _await_world()
	await _close_scene()
	return await _open_menu(primary)


func _press_rematch_inputs(world: RaceWorld) -> void:
	var key := InputEventAction.new()
	key.action = "race_rematch"
	key.pressed = true
	world._unhandled_input(key)
	var pad := InputEventJoypadButton.new()
	pad.device = RaceWorld.CONTROLLER_DEVICE
	pad.button_index = ControllerMap.JOY_BUTTON_Y
	pad.pressed = true
	world._unhandled_input(pad)
	pad = pad.duplicate() as InputEventJoypadButton
	pad.pressed = false
	world._unhandled_input(pad)


## Ordered gate crossings for every participant after a few empty ticks per
## lap, so each lap has a positive time and the field is fully classified.
func _finish_race(world: RaceWorld) -> void:
	world.set_physics_process(false)
	var state := world.simulation.state
	if state.phase == RaceState.Phase.GRID:
		_check(state.begin_countdown()["ok"], "synthetic: countdown begins")
	while state.phase == RaceState.Phase.COUNTDOWN:
		state.advance_tick()
	var ordered: Array[int] = []
	for gate_index in range(1, state.gates.size()):
		ordered.append(gate_index)
	for _lap in state.laps:
		var idle := {}
		var crossing := {}
		for participant in state.participants:
			idle[participant.participant_id] = {"progress_m": 0.0, "gate_indices": []}
			crossing[participant.participant_id] = {"progress_m": 0.0, "gate_indices": ordered}
		for _tick in EMPTY_TICKS_PER_LAP:
			state.advance_tick(idle)
		state.advance_tick(crossing)
	_check(state.is_finished, "synthetic: race finished")


func _open_menu(primary: String, slot := 1) -> MainMenuPlaceholder:
	FlowScene.selected_profile_slot = slot
	var menu := MENU.instantiate() as MainMenuPlaceholder
	menu._primary_path = primary
	menu._backup_path = primary + ".bak"
	menu._filesystem = _seam
	root.add_child(menu)
	current_scene = menu
	await process_frame
	return menu


func _await_world() -> RaceWorld:
	for _frame in SCENE_WAIT_FRAMES:
		await process_frame
		var world := current_scene as RaceWorld
		if world != null and world.is_inside_tree():
			return world
	return null


func _await_scene_file(path: String) -> Node:
	for _frame in SCENE_WAIT_FRAMES:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null


func _close_scene() -> void:
	var scene := current_scene
	current_scene = null
	if scene != null:
		scene.free()
	await process_frame


func _load(primary: String) -> ProfileSession.Result:
	return Session.new(primary, primary + ".bak", ID, "pending-test-reader").load()


func _pending() -> Dictionary:
	return _store.pending() if _store != null else {}


func _has_pending() -> bool:
	return _store != null and _store.has_pending()


func _export_files() -> Array[String]:
	var folder := ProjectSettings.globalize_path(_user_root.path_join("exports"))
	var names := Array(DirAccess.get_files_at(folder)) if DirAccess.dir_exists_absolute(folder) else []
	var paths: Array[String] = []
	for file_name: String in names:
		paths.append(folder.path_join(file_name))
	return paths


func _profile_path(label: String) -> String:
	var folder := _user_root.path_join(label)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	return folder.path_join("profile.json")


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		printerr("PENDING_RESULT_FAIL ", message)


func _remove_tree(path: String) -> void:
	if not path.begins_with(ProjectSettings.globalize_path("user://")) or not DirAccess.dir_exists_absolute(path):
		return
	for directory in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(directory))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
