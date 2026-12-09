extends SceneTree
## ci-timeout: 120
## A pending race result lives only in memory, so the menu's Quit needs a
## second press while one exists. The first press must not quit, must say what
## would be lost, and the guard must clear once the result is resolved.

const MENU := preload("res://scenes/main_menu.tscn")
const PendingResults := preload("res://src/save/pending_result_store.gd")
const Session := preload("res://src/save/profile_session.gd")
const Store := preload("res://src/save/profile_store.gd")
const MIN_CHECKS := 18
## Literal rather than the menu constant, so the old menu fails a check
## instead of failing to parse.
const CONFIRM_TEXT := "Quit and Lose Unsaved Result"

var _checks := 0
var _folder := ""
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var intentional_failure := "--intentional-failure" in OS.get_cmdline_user_args()
	var folder := "user://quit-guard-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_folder = folder
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	PendingResults.export_directory = folder.path_join("exports")
	var primary := folder.path_join("profile.json")
	var session := Session.new(primary, primary + ".bak", "player_one", "quit-guard")
	var candidate := Store.serialize_profile(ProfileSchemaV2.default_profile("player_one", "Quit Guard", 1)).profile
	var frozen := PendingResults.freeze("quick_race", session, candidate, {"event_id": "event-000000000001"}, {"detail": "10 credits"})
	var registered := PendingResults.register(frozen.record, "write_failed", "injected for the quit guard test")
	_check(frozen.ok and registered.ok, "pending result registered")
	FlowScene.selected_profile_slot = 1
	var menu := MENU.instantiate() as MainMenuPlaceholder
	menu._primary_path = primary
	menu._backup_path = primary + ".bak"
	root.add_child(menu)
	current_scene = menu
	await process_frame
	var quit_text: String = menu._quit_button.text
	menu._on_quit_pressed()
	# A real quit would end the run after this frame; these checks run first.
	_check(PendingResults.has_pending(), "first Quit press keeps the pending result")
	_check(menu._quit_button.text == CONFIRM_TEXT, "first Quit press asks for confirmation")
	_check(menu._pending_status.text.contains("Quitting now loses"), "banner explains what Quit would lose")
	if not _failures.is_empty():
		# The old handler already asked the tree to quit with code 0; report
		# now and override that code before the frame ends.
		_finish()
		return
	AppQuit.install(self)
	await process_frame
	var quit_handler := root.get_node("AppQuit") as AppQuit
	quit_handler.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	var dialog := quit_handler.get_node_or_null("PendingResultQuit") as ConfirmationDialog
	_check(not quit_handler._requested and PendingResults.has_pending(), "system close keeps the pending result")
	_check(dialog != null and dialog.visible, "system close shows the confirmation from any scene")
	if dialog == null:
		_finish()
		return
	quit_handler.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_check(not quit_handler._requested and dialog.visible, "repeat system close cannot confirm")
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	_check(not dialog.visible and PendingResults.has_pending(), "cancel keeps the result and dismisses the prompt")
	quit_handler.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_check(dialog.visible, "a later close offers the choice again")
	menu._on_pending_export_pressed()
	_check(PendingResults.has_pending() and menu._quit_button.text == quit_text, "another pending action disarms Quit")
	menu._on_quit_pressed()
	_check(menu._quit_button.text == CONFIRM_TEXT, "Quit can be armed again after it was disarmed")
	menu._on_profile_slot_selected(2)
	_check(menu._selected_slot == 1 and menu._quit_button.text == quit_text, "a refused profile switch disarms Quit")
	menu._on_quit_pressed()
	_check(menu._quit_button.text == CONFIRM_TEXT, "Quit arms again after the refused switch")
	var digest := PendingResults.pending_digest()
	menu._on_pending_discard_pressed()
	menu._on_pending_discard_pressed()
	_check(not PendingResults.has_pending() and digest != "", "confirmed discard clears the result")
	_check(menu._quit_button.text == quit_text, "Quit returns to normal once nothing is pending")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(not quit_handler._requested, "confirmation for a cleared result does not quit")
	if intentional_failure:
		_check(false, "deliberate failure probe")
	current_scene = null
	menu.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	var renewed := PendingResults.register(frozen.record, "write_failed", "injected again")
	_check(renewed.ok, "a pending result can be offered for explicit quit")
	quit_handler.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(quit_handler._requested, "Quit Anyway enters the ordinary shutdown path")
	_finish(quit_handler._requested)


func _finish(shutdown_requested := false) -> void:
	_remove_tree(ProjectSettings.globalize_path(_folder))
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("PENDING_QUIT_GUARD ", JSON.stringify({"pass": passed, "checks": _checks, "failed": _failures.size(), "failures": _failures}))
	if not passed or not shutdown_requested:
		quit(0 if passed else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func _remove_tree(path: String) -> void:
	if not path.begins_with(ProjectSettings.globalize_path("user://")) or not DirAccess.dir_exists_absolute(path):
		return
	for directory in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(directory))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
