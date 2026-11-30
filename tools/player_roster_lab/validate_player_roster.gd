extends SceneTree
## Headless player-roster laboratory for the M3.1 ownership/preference slice.
##
## Run from an isolated project copy after importing resources:
##   godot --headless --fixed-fps 60 --path <project> \
##       --script res://tools/player_roster_lab/validate_player_roster.gd
##   godot ... -- --expect-failure
##
## Exercises `src/input/player_roster.gd`:
##   * device identity: one keyboard device, distinct gamepads, unknown devices;
##   * join into the lowest free slot and into a caller-selected free slot;
##   * duplicate join, fifth-join overflow, invalid slot and occupied slot;
##   * leave by device and by slot, unknown/unowned device refusal;
##   * reassignment, same-slot no-op, and refusal to steal an owned device;
##   * per-slot ready transitions, all-ready semantics, and ready reset on
##     join/reassign;
##   * per-device control preference: built-in ids, remap ids, deadzone range,
##     atomic refusal, default assignment, leave/rejoin persistence, copy
##     isolation;
##   * deterministic replay of one recorded operation script against two fresh
##     instances, comparing the refusal and the full snapshot after every step;
##   * instance independence.
##
## `--expect-failure` deliberately records a failure so the nonzero exit path is
## observable. The bounded wrapper tools/player_roster_lab/run_player_roster_lab.sh
## runs the pass case and this proof.
##
## Scope: pure headless component checks only. No real device enumeration or
## hotplug, no keyboard/gamepad event routing, no scene/UI wiring, no save/load,
## no car selection and no `OneSlotControls` integration. No M3.1 acceptance
## claim; rendering, real device discovery and the integrated menu flow are
## separate.

const ROSTER_SCRIPT_PATH := "res://src/input/player_roster.gd"
const RosterScript := preload("res://src/input/player_roster.gd")

const EXPECTED_MAJOR := 4
const EXPECTED_MINOR := 7
const EXPECTED_PATCH := 2
const EXPECTED_STATUS := "stable"
const EXPECTED_BUILD := "official"
const EXPECTED_COMMIT_PREFIX := "ed1daf0bf"

const TOLERANCE := 1e-9

var _checks := 0
var _failures: Array[String] = []
var _measured: Dictionary = {}
var _finished := false


func _initialize() -> void:
	print("[player-roster-lab] engine ", Engine.get_version_info()["string"])
	_check_engine()

	if not ResourceLoader.exists(ROSTER_SCRIPT_PATH):
		_record_failure("resource.exists", "missing %s" % ROSTER_SCRIPT_PATH)
		_finish()
		return

	_run_checks()
	_finish()


# --- Check groups -----------------------------------------------------------


func _run_checks() -> void:
	_check_structure()
	_check_join_and_ownership()
	_check_leave()
	_check_reassign()
	_check_ready()
	_check_preferences()
	_check_refusal_names()
	_check_deterministic_replay()
	_check_instance_independence()

	if _has_user_flag("--expect-failure"):
		_check(
			false,
			"expect_failure.deliberate",
			"--expect-failure requested: proving a failing check exits nonzero"
		)


func _check_structure() -> void:
	var roster := PlayerRoster.new()
	_check(roster != null, "structure.instance_created", str(roster))
	var as_object: Object = roster
	_check(
		as_object is RefCounted and not (as_object is Node),
		"structure.refcounted_not_node",
		str(roster)
	)
	_check(
		roster.get_script() == RosterScript,
		"structure.script_attached",
		str(roster.get_script())
	)
	_check(roster.slot_count() == PlayerRoster.MAX_PLAYERS, "structure.slot_count", str(roster.slot_count()))
	_check(roster.player_count() == 0, "structure.player_count_empty", str(roster.player_count()))
	_check(
		roster.free_slot_count() == PlayerRoster.MAX_PLAYERS,
		"structure.free_slot_count_empty",
		str(roster.free_slot_count())
	)
	_check(not roster.all_ready(), "structure.all_ready_empty", str(roster.all_ready()))

	var snapshot := roster.snapshot()
	_check(
		snapshot.get("schema") == PlayerRoster.SNAPSHOT_SCHEMA,
		"structure.snapshot_schema",
		str(snapshot.get("schema"))
	)
	var slots: Array = snapshot.get("slots", [])
	_check(slots.size() == PlayerRoster.MAX_PLAYERS, "structure.snapshot_slots", str(slots.size()))
	for index in range(slots.size()):
		var record: Dictionary = slots[index]
		_check(
			record.get("device", "?") == "" and record.get("ready", true) == false,
			"structure.snapshot_slot_empty",
			"%d: %s" % [index, str(record)]
		)
	_check(
		snapshot.get("player_count") == 0 and snapshot.get("all_ready") == false,
		"structure.snapshot_counts",
		str(snapshot)
	)

	# A default-constructed Device is not an implicit keyboard; the factories
	# are the supported way to name a known device.
	var default_device := PlayerRoster.Device.new()
	_check(not default_device.is_valid(), "structure.default_device_invalid", default_device.id())


func _check_join_and_ownership() -> void:
	var roster := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0)
	var pad1 := PlayerRoster.Device.gamepad(1)
	var pad2 := PlayerRoster.Device.gamepad(2)
	var pad3 := PlayerRoster.Device.gamepad(3)

	var join_keyboard := roster.join(keyboard)
	_check(join_keyboard == PlayerRoster.Refusal.NONE, "join.keyboard", _refusal(join_keyboard))
	_check(roster.slot_index_for_device(keyboard) == 0, "join.keyboard_slot", str(roster.slot_index_for_device(keyboard)))
	_check(roster.device_at(0).id() == "keyboard", "join.keyboard_device", roster.device_at(0).id())
	_check(roster.player_count() == 1, "join.keyboard_count", str(roster.player_count()))

	var join_pad0 := roster.join(pad0)
	_check(join_pad0 == PlayerRoster.Refusal.NONE, "join.pad0", _refusal(join_pad0))
	var join_pad1 := roster.join(pad1)
	_check(join_pad1 == PlayerRoster.Refusal.NONE, "join.pad1", _refusal(join_pad1))
	var join_pad2 := roster.join(pad2)
	_check(join_pad2 == PlayerRoster.Refusal.NONE, "join.pad2", _refusal(join_pad2))
	_check(roster.slot_index_for_device(pad0) == 1, "join.pad0_slot", str(roster.slot_index_for_device(pad0)))
	_check(roster.slot_index_for_device(pad1) == 2, "join.pad1_slot", str(roster.slot_index_for_device(pad1)))
	_check(roster.slot_index_for_device(pad2) == 3, "join.pad2_slot", str(roster.slot_index_for_device(pad2)))
	_check(roster.player_count() == 4, "join.full_count", str(roster.player_count()))
	_check(roster.free_slot_count() == 0, "join.full_free", str(roster.free_slot_count()))

	# Fifth join: the roster is full even though pad3 is a known, unowned device.
	var before := roster.snapshot()
	var overflow := roster.join(pad3)
	_check_refusal_atomic(roster, "join.fifth", before, overflow, PlayerRoster.Refusal.ROSTER_FULL)

	before = roster.snapshot()
	var duplicate_keyboard := roster.join(keyboard)
	_check_refusal_atomic(roster, "join.duplicate_keyboard", before, duplicate_keyboard, PlayerRoster.Refusal.DUPLICATE_DEVICE)

	before = roster.snapshot()
	var duplicate_pad := roster.join(pad0)
	_check_refusal_atomic(roster, "join.duplicate_pad", before, duplicate_pad, PlayerRoster.Refusal.DUPLICATE_DEVICE)

	before = roster.snapshot()
	var unknown_low := roster.join(PlayerRoster.Device.gamepad(-1))
	_check_refusal_atomic(roster, "join.unknown_low", before, unknown_low, PlayerRoster.Refusal.UNKNOWN_DEVICE)

	before = roster.snapshot()
	var unknown_high := roster.join(PlayerRoster.Device.gamepad(PlayerRoster.MAX_GAMEPADS))
	_check_refusal_atomic(roster, "join.unknown_high", before, unknown_high, PlayerRoster.Refusal.UNKNOWN_DEVICE)

	before = roster.snapshot()
	var unknown_null := roster.join(null)
	_check_refusal_atomic(roster, "join.unknown_null", before, unknown_null, PlayerRoster.Refusal.UNKNOWN_DEVICE)

	# Caller-selected free slot, occupied target and invalid targets.
	var selected := PlayerRoster.new()
	var selected_empty := selected.leave_slot(0)
	_check(selected_empty == PlayerRoster.Refusal.EMPTY_SLOT, "join.selected_empty", _refusal(selected_empty))
	var selected_join := selected.join(pad0)
	_check(selected_join == PlayerRoster.Refusal.NONE, "join.selected_lowest", _refusal(selected_join))
	_check(selected.slot_index_for_device(pad0) == 0, "join.selected_lowest_slot", str(selected.slot_index_for_device(pad0)))

	var occupied := PlayerRoster.new()
	occupied.join(pad0)
	occupied.join(pad1)
	before = occupied.snapshot()
	var occupied_refusal := occupied.join(pad2, 0)
	_check_refusal_atomic(occupied, "join.slot_occupied", before, occupied_refusal, PlayerRoster.Refusal.SLOT_OCCUPIED)

	before = occupied.snapshot()
	var invalid_high := occupied.join(pad2, PlayerRoster.MAX_PLAYERS)
	_check_refusal_atomic(occupied, "join.slot_invalid_high", before, invalid_high, PlayerRoster.Refusal.INVALID_SLOT)

	before = occupied.snapshot()
	var invalid_low := occupied.join(pad2, -2)
	_check_refusal_atomic(occupied, "join.slot_invalid_low", before, invalid_low, PlayerRoster.Refusal.INVALID_SLOT)

	# A free caller-selected slot is honoured.
	var targeted := PlayerRoster.new()
	targeted.join(pad0)
	targeted.join(pad1)
	targeted.leave_slot(1)
	var targeted_join := targeted.join(pad2, 1)
	_check(targeted_join == PlayerRoster.Refusal.NONE, "join.slot_targeted", _refusal(targeted_join))
	_check(targeted.slot_index_for_device(pad2) == 1, "join.slot_targeted_index", str(targeted.slot_index_for_device(pad2)))
	_check(targeted.device_at(0).id() == "gamepad:0", "join.slot_targeted_other", targeted.device_at(0).id())


func _check_leave() -> void:
	var roster := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0)
	roster.join(keyboard)
	roster.join(pad0)

	var leave_pad0 := roster.leave(pad0)
	_check(leave_pad0 == PlayerRoster.Refusal.NONE, "leave.device", _refusal(leave_pad0))
	_check(roster.device_at(1) == null, "leave.device_cleared", str(roster.device_at(1)))
	_check(roster.player_count() == 1, "leave.device_count", str(roster.player_count()))

	var before := roster.snapshot()
	var unowned := roster.leave(pad0)
	_check_refusal_atomic(roster, "leave.unowned", before, unowned, PlayerRoster.Refusal.DEVICE_NOT_OWNED)

	before = roster.snapshot()
	var unknown := roster.leave(PlayerRoster.Device.gamepad(9))
	_check_refusal_atomic(roster, "leave.unknown", before, unknown, PlayerRoster.Refusal.UNKNOWN_DEVICE)

	before = roster.snapshot()
	var null_device := roster.leave(null)
	_check_refusal_atomic(roster, "leave.null", before, null_device, PlayerRoster.Refusal.UNKNOWN_DEVICE)

	var empty_slot := roster.leave_slot(1)
	_check(empty_slot == PlayerRoster.Refusal.EMPTY_SLOT, "leave.empty_slot", _refusal(empty_slot))
	var invalid_slot := roster.leave_slot(99)
	_check(invalid_slot == PlayerRoster.Refusal.INVALID_SLOT, "leave.invalid_slot", _refusal(invalid_slot))
	var leave_slot_zero := roster.leave_slot(0)
	_check(leave_slot_zero == PlayerRoster.Refusal.NONE, "leave.slot", _refusal(leave_slot_zero))
	_check(roster.player_count() == 0, "leave.all_gone", str(roster.player_count()))
	_check(not roster.all_ready(), "leave.all_ready_empty", str(roster.all_ready()))


func _check_reassign() -> void:
	var roster := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0)
	var pad1 := PlayerRoster.Device.gamepad(1)
	var pad3 := PlayerRoster.Device.gamepad(3)
	roster.join(keyboard)
	roster.join(pad0)
	roster.join(pad1)

	var reassign_free := roster.reassign(pad0, 3)
	_check(reassign_free == PlayerRoster.Refusal.NONE, "reassign.free", _refusal(reassign_free))
	_check(roster.device_at(1) == null, "reassign.source_cleared", str(roster.device_at(1)))
	_check(roster.device_at(3).id() == "gamepad:0", "reassign.target_owned", roster.device_at(3).id())
	_check(roster.player_count() == 3, "reassign.count", str(roster.player_count()))

	var reassign_back := roster.reassign(pad0, 1)
	_check(reassign_back == PlayerRoster.Refusal.NONE, "reassign.back", _refusal(reassign_back))
	_check(roster.device_at(1).id() == "gamepad:0", "reassign.back_owned", roster.device_at(1).id())

	var reassign_keyboard := roster.reassign(keyboard, 3)
	_check(reassign_keyboard == PlayerRoster.Refusal.NONE, "reassign.keyboard", _refusal(reassign_keyboard))
	_check(roster.device_at(3).id() == "keyboard", "reassign.keyboard_owned", roster.device_at(3).id())

	# A target owned by a different device must not be stolen.
	var before := roster.snapshot()
	var steal := roster.reassign(pad0, 3)
	_check_refusal_atomic(roster, "reassign.steal", before, steal, PlayerRoster.Refusal.DEVICE_ALREADY_OWNED)

	before = roster.snapshot()
	var unowned := roster.reassign(pad3, 2)
	_check_refusal_atomic(roster, "reassign.unowned", before, unowned, PlayerRoster.Refusal.DEVICE_NOT_OWNED)

	before = roster.snapshot()
	var invalid := roster.reassign(pad0, PlayerRoster.MAX_PLAYERS)
	_check_refusal_atomic(roster, "reassign.invalid_slot", before, invalid, PlayerRoster.Refusal.INVALID_SLOT)

	before = roster.snapshot()
	var unknown := roster.reassign(null, 2)
	_check_refusal_atomic(roster, "reassign.null", before, unknown, PlayerRoster.Refusal.UNKNOWN_DEVICE)

	# Same-slot reassignment is a successful no-op.
	var same := roster.reassign(pad0, 1)
	_check(same == PlayerRoster.Refusal.NONE, "reassign.same_slot", _refusal(same))
	_check(roster.device_at(1).id() == "gamepad:0", "reassign.same_slot_owned", roster.device_at(1).id())

	# Reassignment clears the destination slot's ready state.
	var ready := PlayerRoster.new()
	ready.join(keyboard)
	ready.set_ready(0, true)
	var ready_move := ready.reassign(keyboard, 2)
	_check(ready_move == PlayerRoster.Refusal.NONE, "reassign.ready_move", _refusal(ready_move))
	_check(not ready.is_ready(2), "reassign.ready_cleared", str(ready.is_ready(2)))


func _check_ready() -> void:
	var roster := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0)
	roster.join(keyboard)
	roster.join(pad0)

	_check(not roster.is_ready(0), "ready.initial_0", str(roster.is_ready(0)))
	_check(not roster.is_ready(1), "ready.initial_1", str(roster.is_ready(1)))
	_check(not roster.all_ready(), "ready.initial_all", str(roster.all_ready()))

	var set_ready_0 := roster.set_ready(0, true)
	_check(set_ready_0 == PlayerRoster.Refusal.NONE, "ready.set_0", _refusal(set_ready_0))
	_check(roster.is_ready(0), "ready.is_0", str(roster.is_ready(0)))
	_check(not roster.all_ready(), "ready.partial_all", str(roster.all_ready()))

	var set_ready_1 := roster.set_ready(1, true)
	_check(set_ready_1 == PlayerRoster.Refusal.NONE, "ready.set_1", _refusal(set_ready_1))
	_check(roster.all_ready(), "ready.all_true", str(roster.all_ready()))

	var clear_ready_0 := roster.set_ready(0, false)
	_check(clear_ready_0 == PlayerRoster.Refusal.NONE, "ready.clear_0", _refusal(clear_ready_0))
	_check(not roster.all_ready(), "ready.all_false_after_clear", str(roster.all_ready()))

	var before := roster.snapshot()
	var empty := roster.set_ready(2, true)
	_check_refusal_atomic(roster, "ready.empty_slot", before, empty, PlayerRoster.Refusal.EMPTY_SLOT)
	var ready_invalid := roster.set_ready(99, true)
	_check(ready_invalid == PlayerRoster.Refusal.INVALID_SLOT, "ready.invalid_slot", _refusal(ready_invalid))

	# A remaining ready player keeps the roster all-ready; emptying it does not.
	roster.set_ready(0, true)
	roster.set_ready(1, true)
	roster.leave(keyboard)
	_check(roster.player_count() == 1, "ready.remaining_count", str(roster.player_count()))
	_check(roster.all_ready(), "ready.remaining_all", str(roster.all_ready()))
	roster.leave(pad0)
	_check(not roster.all_ready(), "ready.empty_all", str(roster.all_ready()))

	# Joining after a leave starts unready.
	var rejoin := PlayerRoster.new()
	rejoin.join(keyboard)
	rejoin.set_ready(0, true)
	rejoin.leave(keyboard)
	var rejoin_join := rejoin.join(keyboard)
	_check(rejoin_join == PlayerRoster.Refusal.NONE, "ready.rejoin", _refusal(rejoin_join))
	_check(not rejoin.is_ready(0), "ready.rejoin_cleared", str(rejoin.is_ready(0)))


func _check_preferences() -> void:
	var roster := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0)
	var pad1 := PlayerRoster.Device.gamepad(1)
	roster.join(keyboard)
	roster.join(pad0)

	var keyboard_default := roster.preference_for(keyboard)
	_check(keyboard_default != null, "preference.keyboard_default_present", str(keyboard_default))
	if keyboard_default != null:
		_check(keyboard_default.mapping_id == PlayerRoster.KEYBOARD_WASD, "preference.keyboard_default_mapping", keyboard_default.mapping_id)
		_check(_near(keyboard_default.deadzone, PlayerRoster.DEFAULT_DEADZONE), "preference.keyboard_default_deadzone", str(keyboard_default.deadzone))

	var pad_default := roster.preference_for(pad0)
	_check(pad_default != null, "preference.pad_default_present", str(pad_default))
	if pad_default != null:
		_check(pad_default.mapping_id == PlayerRoster.GAMEPAD_DEFAULT, "preference.pad_default_mapping", pad_default.mapping_id)
		_check(_near(pad_default.deadzone, PlayerRoster.DEFAULT_DEADZONE), "preference.pad_default_deadzone", str(pad_default.deadzone))

	_check(roster.preference_for(pad1) == null, "preference.unjoined_absent", str(roster.preference_for(pad1)))

	var set_remap := roster.set_preference(pad0, PlayerRoster.ControlPreference.remap(0, 0.25))
	_check(set_remap == PlayerRoster.Refusal.NONE, "preference.set_remap", _refusal(set_remap))
	var remap := roster.preference_for(pad0)
	_check(remap != null and remap.mapping_id == "remap_0", "preference.remap_mapping", str(remap))
	_check(remap != null and _near(remap.deadzone, 0.25), "preference.remap_deadzone", str(remap))

	var set_builtin := roster.set_preference(keyboard, PlayerRoster.ControlPreference.built_in(PlayerRoster.KEYBOARD_ARROWS, 0.1))
	_check(set_builtin == PlayerRoster.Refusal.NONE, "preference.set_builtin", _refusal(set_builtin))
	var arrows := roster.preference_for(keyboard)
	_check(arrows != null and arrows.mapping_id == PlayerRoster.KEYBOARD_ARROWS, "preference.builtin_mapping", str(arrows))
	_check(arrows != null and _near(arrows.deadzone, 0.1), "preference.builtin_deadzone", str(arrows))

	var before := roster.snapshot()
	var out_of_range_high := roster.set_preference(pad0, PlayerRoster.ControlPreference.remap(PlayerRoster.MAX_REMAPS, 0.25))
	_check_refusal_atomic(roster, "preference.remap_high", before, out_of_range_high, PlayerRoster.Refusal.OUT_OF_RANGE_REMAP)

	before = roster.snapshot()
	var out_of_range_low := roster.set_preference(pad0, PlayerRoster.ControlPreference.remap(-1, 0.25))
	_check_refusal_atomic(roster, "preference.remap_low", before, out_of_range_low, PlayerRoster.Refusal.OUT_OF_RANGE_REMAP)

	before = roster.snapshot()
	var unknown_mapping := roster.set_preference(pad0, PlayerRoster.ControlPreference.built_in("bogus", 0.25))
	_check_refusal_atomic(roster, "preference.unknown_mapping", before, unknown_mapping, PlayerRoster.Refusal.UNKNOWN_MAPPING)

	before = roster.snapshot()
	var malformed_remap := roster.set_preference(pad0, PlayerRoster.ControlPreference.built_in("remap_x", 0.25))
	_check_refusal_atomic(roster, "preference.malformed_remap", before, malformed_remap, PlayerRoster.Refusal.UNKNOWN_MAPPING)

	before = roster.snapshot()
	var deadzone_high := roster.set_preference(pad0, PlayerRoster.ControlPreference.remap(0, 1.0))
	_check_refusal_atomic(roster, "preference.deadzone_high", before, deadzone_high, PlayerRoster.Refusal.INVALID_DEADZONE)

	before = roster.snapshot()
	var deadzone_low := roster.set_preference(pad0, PlayerRoster.ControlPreference.remap(0, -0.1))
	_check_refusal_atomic(roster, "preference.deadzone_low", before, deadzone_low, PlayerRoster.Refusal.INVALID_DEADZONE)

	before = roster.snapshot()
	var deadzone_nan := roster.set_preference(pad0, PlayerRoster.ControlPreference.remap(0, NAN))
	_check_refusal_atomic(roster, "preference.deadzone_nan", before, deadzone_nan, PlayerRoster.Refusal.INVALID_DEADZONE)

	before = roster.snapshot()
	var null_preference := roster.set_preference(pad0, null)
	_check_refusal_atomic(roster, "preference.null", before, null_preference, PlayerRoster.Refusal.INVALID_PREFERENCE)

	before = roster.snapshot()
	var unknown_device := roster.set_preference(PlayerRoster.Device.gamepad(99), PlayerRoster.ControlPreference.remap(0, 0.2))
	_check_refusal_atomic(roster, "preference.unknown_device", before, unknown_device, PlayerRoster.Refusal.UNKNOWN_DEVICE)

	# A refused preference call leaves the stored preference unchanged.
	var stored := roster.preference_for(pad0)
	_check(stored != null and stored.mapping_id == "remap_0", "preference.refusal_kept", str(stored))

	# Preference persists across leave and rejoin.
	roster.leave(pad0)
	var after_leave := roster.preference_for(pad0)
	_check(after_leave != null and after_leave.mapping_id == "remap_0", "preference.leave_persists", str(after_leave))
	roster.join(pad0)
	var after_rejoin := roster.preference_for(pad0)
	_check(after_rejoin != null and after_rejoin.mapping_id == "remap_0", "preference.rejoin_persists", str(after_rejoin))

	# A preference set before the first join is not overwritten by the default.
	var early := PlayerRoster.new()
	var before_join := early.set_preference(pad1, PlayerRoster.ControlPreference.remap(1, 0.4))
	_check(before_join == PlayerRoster.Refusal.NONE, "preference.before_join", _refusal(before_join))
	early.join(pad1)
	var early_preference := early.preference_for(pad1)
	_check(early_preference != null and early_preference.mapping_id == "remap_1", "preference.before_join_kept", str(early_preference))
	_check(early_preference != null and _near(early_preference.deadzone, 0.4), "preference.before_join_deadzone", str(early_preference))

	# The returned preference is a copy, so mutating it cannot change the roster.
	var copy := roster.preference_for(pad0)
	if copy != null:
		copy.mapping_id = "bogus"
		copy.deadzone = 0.99
	var after_copy := roster.preference_for(pad0)
	_check(after_copy != null and after_copy.mapping_id == "remap_0", "preference.copy_isolated", str(after_copy))

	# Preferences are per device, not shared between devices.
	_check(roster.preference_for(keyboard).mapping_id == PlayerRoster.KEYBOARD_ARROWS, "preference.per_device_keyboard", roster.preference_for(keyboard).mapping_id)
	_check(roster.preference_for(pad0).mapping_id == "remap_0", "preference.per_device_pad", roster.preference_for(pad0).mapping_id)


func _check_refusal_names() -> void:
	var expected := {
		PlayerRoster.Refusal.NONE: "none",
		PlayerRoster.Refusal.ROSTER_FULL: "roster_full",
		PlayerRoster.Refusal.DUPLICATE_DEVICE: "duplicate_device",
		PlayerRoster.Refusal.UNKNOWN_DEVICE: "unknown_device",
		PlayerRoster.Refusal.SLOT_OCCUPIED: "slot_occupied",
		PlayerRoster.Refusal.INVALID_SLOT: "invalid_slot",
		PlayerRoster.Refusal.EMPTY_SLOT: "empty_slot",
		PlayerRoster.Refusal.DEVICE_NOT_OWNED: "device_not_owned",
		PlayerRoster.Refusal.DEVICE_ALREADY_OWNED: "device_already_owned",
		PlayerRoster.Refusal.UNKNOWN_MAPPING: "unknown_mapping",
		PlayerRoster.Refusal.OUT_OF_RANGE_REMAP: "out_of_range_remap",
		PlayerRoster.Refusal.INVALID_DEADZONE: "invalid_deadzone",
		PlayerRoster.Refusal.INVALID_PREFERENCE: "invalid_preference",
	}
	for code in expected:
		_check(
			PlayerRoster.refusal_name(code) == expected[code],
			"refusal_name.%s" % str(expected[code]),
			PlayerRoster.refusal_name(code)
		)


func _check_deterministic_replay() -> void:
	var script := _replay_script()
	var left := PlayerRoster.new()
	var right := PlayerRoster.new()
	var steps := 0
	for operation in script:
		var left_refusal := _apply_operation(left, operation)
		var right_refusal := _apply_operation(right, operation)
		_check(
			left_refusal == right_refusal,
			"replay.refusal_match.%d" % steps,
			"left=%s right=%s" % [
				PlayerRoster.refusal_name(left_refusal),
				PlayerRoster.refusal_name(right_refusal),
			]
		)
		var left_snapshot := left.snapshot()
		var right_snapshot := right.snapshot()
		_check(
			left_snapshot == right_snapshot,
			"replay.snapshot_match.%d" % steps,
			"step %d diverged" % steps
		)
		steps += 1
	_check(steps == script.size(), "replay.steps", "%d of %d" % [steps, script.size()])
	_measured["replay_steps"] = steps
	_measured["replay_final_player_count"] = left.player_count()
	_measured["replay_final_all_ready"] = left.all_ready()


func _check_instance_independence() -> void:
	var left := PlayerRoster.new()
	var right := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	left.join(keyboard)
	_check(right.player_count() == 0, "independence.right_empty", str(right.player_count()))
	_check(right.slot_index_for_device(keyboard) == -1, "independence.right_no_owner", str(right.slot_index_for_device(keyboard)))
	_check(not right.all_ready(), "independence.right_not_ready", str(right.all_ready()))
	var right_join := right.join(keyboard)
	_check(right_join == PlayerRoster.Refusal.NONE, "independence.right_join", _refusal(right_join))
	_check(left.player_count() == 1 and right.player_count() == 1, "independence.both_count", "%d/%d" % [left.player_count(), right.player_count()])


# --- Replay script and operation application --------------------------------


func _replay_script() -> Array:
	return [
		{"op": "join", "device": "keyboard"},
		{"op": "join", "device": "gamepad:0"},
		{"op": "join", "device": "gamepad:1"},
		{"op": "join", "device": "gamepad:2"},
		{"op": "join", "device": "gamepad:3"},
		{"op": "join", "device": "keyboard"},
		{"op": "join", "device": "gamepad:9"},
		{"op": "preference", "device": "gamepad:0", "mapping_id": "remap_0", "deadzone": 0.3},
		{"op": "preference", "device": "gamepad:1", "mapping_id": "remap_8", "deadzone": 0.2},
		{"op": "ready", "slot": 0, "ready": true},
		{"op": "ready", "slot": 1, "ready": true},
		{"op": "ready", "slot": 2, "ready": true},
		{"op": "reassign", "device": "gamepad:2", "slot": 3},
		{"op": "reassign", "device": "keyboard", "slot": 3},
		{"op": "leave", "device": "gamepad:1"},
		{"op": "join", "device": "gamepad:3"},
		{"op": "leave_slot", "slot": 0},
		{"op": "reassign", "device": "gamepad:3", "slot": 0},
		{"op": "preference", "device": "gamepad:3", "mapping_id": "keyboard_arrows", "deadzone": 0.05},
		{"op": "leave", "device": "gamepad:3"},
		{"op": "join", "device": "gamepad:3"},
	]


func _apply_operation(p_roster: PlayerRoster, p_operation: Dictionary) -> int:
	match String(p_operation["op"]):
		"join":
			return p_roster.join(_device_from_id(String(p_operation["device"])))
		"join_slot":
			return p_roster.join(
				_device_from_id(String(p_operation["device"])),
				int(p_operation["slot"])
			)
		"leave":
			return p_roster.leave(_device_from_id(String(p_operation["device"])))
		"leave_slot":
			return p_roster.leave_slot(int(p_operation["slot"]))
		"reassign":
			return p_roster.reassign(
				_device_from_id(String(p_operation["device"])),
				int(p_operation["slot"])
			)
		"ready":
			return p_roster.set_ready(int(p_operation["slot"]), bool(p_operation["ready"]))
		"preference":
			var preference := PlayerRoster.ControlPreference.built_in(
				String(p_operation["mapping_id"]),
				float(p_operation["deadzone"])
			)
			return p_roster.set_preference(_device_from_id(String(p_operation["device"])), preference)
	return -1


func _device_from_id(p_identity: String) -> PlayerRoster.Device:
	if p_identity == "keyboard":
		return PlayerRoster.Device.keyboard()
	if p_identity.begins_with("gamepad:"):
		return PlayerRoster.Device.gamepad(int(p_identity.substr("gamepad:".length())))
	return PlayerRoster.Device.gamepad(PlayerRoster.MAX_GAMEPADS)


# --- Harness helpers --------------------------------------------------------


func _refusal(p_code: int) -> String:
	return PlayerRoster.refusal_name(p_code)


func _check_refusal_atomic(
	p_roster: PlayerRoster,
	p_label: String,
	p_before: Dictionary,
	p_refusal: int,
	p_expected: int
) -> void:
	_check(
		p_refusal == p_expected,
		p_label + ".refusal",
		"expected %s, got %s" % [
			PlayerRoster.refusal_name(p_expected),
			PlayerRoster.refusal_name(p_refusal),
		]
	)
	_check(
		p_roster.snapshot() == p_before,
		p_label + ".atomic",
		"a refused operation changed roster state"
	)


func _near(p_a: float, p_b: float, p_tolerance: float = TOLERANCE) -> bool:
	return absf(p_a - p_b) <= p_tolerance


func _has_user_flag(p_flag: String) -> bool:
	return p_flag in OS.get_cmdline_user_args()


func _check(p_ok: bool, p_label: String, p_detail: String = "") -> void:
	_checks += 1
	if not p_ok:
		if p_detail.is_empty():
			_failures.append(p_label)
		else:
			_failures.append("%s (%s)" % [p_label, p_detail])
		printerr("[player-roster-lab] FAIL: ", p_label, " ", p_detail)


func _record_failure(p_label: String, p_detail: String) -> void:
	_check(false, p_label, p_detail)


func _check_engine() -> void:
	var version: Dictionary = Engine.get_version_info()
	_check(version["major"] == EXPECTED_MAJOR, "engine.major", str(version["major"]))
	_check(version["minor"] == EXPECTED_MINOR, "engine.minor", str(version["minor"]))
	_check(version["patch"] == EXPECTED_PATCH, "engine.patch", str(version["patch"]))
	_check(version["status"] == EXPECTED_STATUS, "engine.status", str(version["status"]))
	_check(version["build"] == EXPECTED_BUILD, "engine.build", str(version["build"]))
	_check(
		String(version["hash"]).begins_with(EXPECTED_COMMIT_PREFIX),
		"engine.commit",
		str(version["hash"])
	)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	var report := {
		"schema": "roadstorm.player_roster_lab.validation.v1",
		"component": ROSTER_SCRIPT_PATH,
		"engine_version": Engine.get_version_info(),
		"checks_total": _checks,
		"checks_failed": _failures.size(),
		"failures": _failures,
		"measured": _measured,
		"limitations": [
			"Pure headless component checks only; no real device enumeration, hotplug or physical controller verification.",
			"No keyboard/gamepad event routing, scene/UI wiring, save/load, car selection or integrated menu flow.",
			"No OneSlotControls integration; the roster stores a deadzone preference but does not configure the normalizer.",
			"Remap ids use a provisional MAX_REMAPS bound pending the M3 remap catalog; default mappings and the default deadzone are provisional.",
			"The deliberate-failure case proves only that a failing check exits nonzero.",
			"No M3.1 acceptance claim; the coordinator independently verifies and integrates the slice.",
		],
	}
	print("PLAYER_ROSTER_RESULT ", JSON.stringify(report))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(1 if not _failures.is_empty() else 0)
