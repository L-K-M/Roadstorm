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
##   * the (kind, index, GUID, name) device fingerprint, bounded GUID/name
##     validation, stored device copies, and FINGERPRINT_MISMATCH refusal of a
##     reused index presented with a different GUID;
##   * explicit replace_device() by an unowned pad preserving slot settings,
##     host status and position, including the reused-index replacement;
##   * per-slot settings defaults, validation, copy isolation, reset on leave
##     and carry on reassignment;
##   * host slot: initiating join, explicit transfer, lowest-slot succession;
##   * slot generations: incremented on every occupant change only;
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
	for group in [
		Callable(self, "_check_structure"),
		Callable(self, "_check_join_and_ownership"),
		Callable(self, "_check_leave"),
		Callable(self, "_check_reassign"),
		Callable(self, "_check_ready"),
		Callable(self, "_check_preferences"),
		Callable(self, "_check_fingerprint"),
		Callable(self, "_check_replace_device"),
		Callable(self, "_check_slot_settings"),
		Callable(self, "_check_host"),
		Callable(self, "_check_generation"),
		Callable(self, "_check_refusal_names"),
		Callable(self, "_check_deterministic_replay"),
		Callable(self, "_check_instance_independence"),
	]:
		# Each group returns true at its end. A script error aborts the group
		# without returning true, which must fail the run instead of silently
		# skipping that group's remaining checks.
		var finished: Variant = group.call()
		_check(
			finished is bool and finished,
			"group.%s.completed" % String(group.get_method()).trim_prefix("_check_"),
			"the check group aborted before finishing (script error)"
		)

	if _has_user_flag("--expect-failure"):
		_check(
			false,
			"expect_failure.deliberate",
			"--expect-failure requested: proving a failing check exits nonzero"
		)


func _check_structure() -> bool:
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
	_check(
		snapshot.get("host_slot") == PlayerRoster.NO_HOST and roster.host_slot() == PlayerRoster.NO_HOST,
		"structure.no_host_when_empty",
		str(snapshot.get("host_slot"))
	)
	for index in range(slots.size()):
		var record: Dictionary = slots[index]
		_check(
			record.get("fingerprint", null) == {} and record.get("generation", -1) == 0,
			"structure.snapshot_slot_identity_empty",
			"%d: %s" % [index, str(record)]
		)
		_check(
			record.get("settings", {}) == PlayerRoster.SlotSettings.new().to_dictionary(),
			"structure.snapshot_slot_default_settings",
			"%d: %s" % [index, str(record.get("settings"))]
		)

	# A default-constructed Device is not an implicit keyboard; the factories
	# are the supported way to name a known device.
	var default_device := PlayerRoster.Device.new()
	_check(not default_device.is_valid(), "structure.default_device_invalid", default_device.id())
	return true


func _check_join_and_ownership() -> bool:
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
	return true


func _check_leave() -> bool:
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
	return true


func _check_reassign() -> bool:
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
	return true


func _check_ready() -> bool:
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
	return true


func _check_preferences() -> bool:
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
	return true


func _check_fingerprint() -> bool:
	var pad_a := PlayerRoster.Device.gamepad(1, "lab-guid-a", "Lab Pad A")
	_check(
		pad_a.fingerprint() == {"kind": "gamepad", "index": 1, "guid": "lab-guid-a", "name": "Lab Pad A"},
		"fingerprint.gamepad_fields",
		str(pad_a.fingerprint())
	)
	var keyboard := PlayerRoster.Device.keyboard()
	_check(
		keyboard.fingerprint() == {"kind": "keyboard", "index": 0, "guid": "", "name": PlayerRoster.KEYBOARD_NAME},
		"fingerprint.keyboard_fields",
		str(keyboard.fingerprint())
	)
	_check(pad_a.is_valid(), "fingerprint.valid_gamepad", str(pad_a.to_dictionary()))
	_check(
		pad_a.matches(PlayerRoster.Device.gamepad(1, "lab-guid-a", "Renamed")),
		"fingerprint.name_not_compared",
		"same index and GUID must match"
	)
	_check(
		not pad_a.matches(PlayerRoster.Device.gamepad(1, "lab-guid-b", "Lab Pad A")),
		"fingerprint.guid_compared",
		"different GUID must not match"
	)
	_check(not pad_a.matches(PlayerRoster.Device.gamepad(2, "lab-guid-a")), "fingerprint.index_compared", "")
	_check(not pad_a.matches(null), "fingerprint.null_never_matches", "")

	# GUID and name are bounded text; a keyboard carries no GUID.
	var keyboard_with_guid := PlayerRoster.Device.keyboard()
	keyboard_with_guid.guid = "lab-guid-k"
	var invalid_devices := {
		"keyboard_guid": keyboard_with_guid,
		"guid_too_long": PlayerRoster.Device.gamepad(0, "g".repeat(PlayerRoster.MAX_GUID_LENGTH + 1)),
		"guid_control_char": PlayerRoster.Device.gamepad(0, "lab\nguid"),
		"name_too_long": PlayerRoster.Device.gamepad(0, "", "n".repeat(PlayerRoster.MAX_DEVICE_NAME_LENGTH + 1)),
		"name_control_char": PlayerRoster.Device.gamepad(0, "", "pad\u0007"),
	}
	var roster := PlayerRoster.new()
	for label in invalid_devices:
		var device: PlayerRoster.Device = invalid_devices[label]
		_check(not device.is_valid(), "fingerprint.invalid_%s" % label, str(device.to_dictionary()))
		var before := roster.snapshot()
		_check_refusal_atomic(roster, "fingerprint.join_%s" % label, before, roster.join(device), PlayerRoster.Refusal.UNKNOWN_DEVICE)
	var boundary_device := PlayerRoster.Device.gamepad(
		0,
		"g".repeat(PlayerRoster.MAX_GUID_LENGTH),
		"n".repeat(PlayerRoster.MAX_DEVICE_NAME_LENGTH)
	)
	_check(boundary_device.is_valid(), "fingerprint.bounds_inclusive", "")

	# A reused index presented with a different GUID is refused everywhere.
	var impostor := PlayerRoster.Device.gamepad(1, "lab-guid-b", "Lab Pad B")
	_check(roster.join(keyboard) == PlayerRoster.Refusal.NONE, "fingerprint.keyboard_join", "")
	_check(roster.join(pad_a) == PlayerRoster.Refusal.NONE, "fingerprint.owner_join", "")
	var before := roster.snapshot()
	_check_refusal_atomic(roster, "fingerprint.reused_join", before, roster.join(impostor), PlayerRoster.Refusal.FINGERPRINT_MISMATCH)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "fingerprint.reused_leave", before, roster.leave(impostor), PlayerRoster.Refusal.FINGERPRINT_MISMATCH)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "fingerprint.reused_reassign", before, roster.reassign(impostor, 3), PlayerRoster.Refusal.FINGERPRINT_MISMATCH)
	before = roster.snapshot()
	_check_refusal_atomic(
		roster,
		"fingerprint.reused_preference",
		before,
		roster.set_preference(impostor, PlayerRoster.ControlPreference.remap(1)),
		PlayerRoster.Refusal.FINGERPRINT_MISMATCH
	)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "fingerprint.owner_duplicate", before, roster.join(pad_a), PlayerRoster.Refusal.DUPLICATE_DEVICE)
	var record: Dictionary = roster.snapshot()["slots"][1]
	_check(record.get("fingerprint", {}).get("guid", "") == "lab-guid-a", "fingerprint.snapshot_guid", str(record))

	# Once the owner leaves, the index is free for the other controller.
	_check(roster.leave(pad_a) == PlayerRoster.Refusal.NONE, "fingerprint.owner_leaves", "")
	_check(roster.join(impostor) == PlayerRoster.Refusal.NONE, "fingerprint.freed_index_joins", "")

	# The roster stores a copy: mutating the caller's device or a returned
	# device cannot change ownership.
	var caller_device := PlayerRoster.Device.gamepad(2, "lab-guid-c")
	roster.join(caller_device)
	var slot := roster.slot_index_for_device(caller_device)
	caller_device.index = 3
	caller_device.guid = "tampered"
	_check(roster.device_at(slot).id() == "gamepad:2", "fingerprint.stored_copy_id", roster.device_at(slot).id())
	_check(roster.device_at(slot).guid == "lab-guid-c", "fingerprint.stored_copy_guid", roster.device_at(slot).guid)
	var returned := roster.device_at(slot)
	returned.guid = "tampered"
	_check(roster.device_at(slot).guid == "lab-guid-c", "fingerprint.returned_copy", roster.device_at(slot).guid)
	return true


func _check_replace_device() -> bool:
	var roster := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0, "lab-guid-a", "Lab Pad A")
	var pad1 := PlayerRoster.Device.gamepad(1, "lab-guid-b", "Lab Pad B")
	var pad2 := PlayerRoster.Device.gamepad(2, "lab-guid-c", "Lab Pad C")
	var pad3 := PlayerRoster.Device.gamepad(3, "lab-guid-d", "Lab Pad D")
	roster.join(keyboard)
	roster.join(pad0)
	roster.join(pad1)
	roster.set_preference(pad0, PlayerRoster.ControlPreference.remap(3, 0.2))
	var settings := _custom_settings()
	roster.set_slot_settings(1, settings)
	roster.set_ready(1, true)
	var settings_before := roster.slot_settings(1).to_dictionary()
	var generation_before := roster.slot_generation(1)

	var replaced := roster.replace_device(1, pad2)
	_check(replaced == PlayerRoster.Refusal.NONE, "replace.accepted", _refusal(replaced))
	_check(roster.device_at(1).matches(pad2), "replace.new_owner", roster.device_at(1).id())
	_check(roster.slot_settings(1).to_dictionary() == settings_before, "replace.settings_preserved", str(roster.slot_settings(1).to_dictionary()))
	_check(not roster.is_ready(1), "replace.ready_reset", str(roster.is_ready(1)))
	_check(roster.host_slot() == 0, "replace.host_unchanged", str(roster.host_slot()))
	_check(roster.slot_generation(1) == generation_before + 1, "replace.generation_advanced", str(roster.slot_generation(1)))
	_check(roster.slot_index_for_device(pad0) == -1, "replace.old_device_released", str(roster.slot_index_for_device(pad0)))
	_check(roster.player_count() == 3, "replace.count_unchanged", str(roster.player_count()))
	var old_preference := roster.preference_for(pad0)
	_check(old_preference != null and old_preference.mapping_id == "remap_3", "replace.old_preference_kept", str(old_preference))
	var new_preference := roster.preference_for(pad2)
	_check(
		new_preference != null and new_preference.mapping_id == PlayerRoster.GAMEPAD_DEFAULT,
		"replace.new_default_preference",
		str(new_preference)
	)

	var before := roster.snapshot()
	_check_refusal_atomic(roster, "replace.owned_elsewhere", before, roster.replace_device(1, pad1), PlayerRoster.Refusal.DEVICE_ALREADY_OWNED)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "replace.own_device", before, roster.replace_device(1, pad2), PlayerRoster.Refusal.DUPLICATE_DEVICE)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "replace.empty_slot", before, roster.replace_device(3, pad3), PlayerRoster.Refusal.EMPTY_SLOT)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "replace.invalid_slot", before, roster.replace_device(PlayerRoster.MAX_PLAYERS, pad3), PlayerRoster.Refusal.INVALID_SLOT)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "replace.null_device", before, roster.replace_device(1, null), PlayerRoster.Refusal.UNKNOWN_DEVICE)
	before = roster.snapshot()
	_check_refusal_atomic(roster, "replace.unknown_device", before, roster.replace_device(1, PlayerRoster.Device.gamepad(-1)), PlayerRoster.Refusal.UNKNOWN_DEVICE)

	# A different controller that reused another slot's index is refused.
	before = roster.snapshot()
	_check_refusal_atomic(
		roster,
		"replace.reused_index_elsewhere",
		before,
		roster.replace_device(0, PlayerRoster.Device.gamepad(1, "lab-guid-x")),
		PlayerRoster.Refusal.FINGERPRINT_MISMATCH
	)

	# A different controller that reused the target slot's own index is the
	# explicit reused-index replacement.
	var reused := PlayerRoster.Device.gamepad(2, "lab-guid-y", "Lab Pad Y")
	var reused_result := roster.replace_device(1, reused)
	_check(reused_result == PlayerRoster.Refusal.NONE, "replace.reused_index_target", _refusal(reused_result))
	_check(roster.device_at(1).guid == "lab-guid-y", "replace.reused_index_owner", roster.device_at(1).guid)
	_check(roster.slot_settings(1).to_dictionary() == settings_before, "replace.reused_settings_preserved", "")

	# The host slot keeps hosting when its device is replaced.
	var host_replace := roster.replace_device(0, pad3)
	_check(host_replace == PlayerRoster.Refusal.NONE, "replace.host_slot", _refusal(host_replace))
	_check(roster.host_slot() == 0, "replace.host_kept", str(roster.host_slot()))
	_check(roster.slot_index_for_device(keyboard) == -1, "replace.keyboard_released", "")
	return true


func _check_slot_settings() -> bool:
	var roster := PlayerRoster.new()
	_check(roster.slot_settings(0) == null, "settings.empty_slot_null", "")
	_check(roster.slot_settings(PlayerRoster.MAX_PLAYERS) == null, "settings.invalid_slot_null", "")
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0, "lab-guid-a")
	roster.join(keyboard)
	roster.join(pad0)

	var defaults := roster.slot_settings(0)
	_check(defaults != null, "settings.defaults_present", "")
	if defaults != null:
		_check(defaults.stability_assist == PlayerRoster.STABILITY_STANDARD, "settings.default_stability", defaults.stability_assist)
		_check(not defaults.auto_accelerate, "settings.default_auto_accelerate", str(defaults.auto_accelerate))
		_check(_near(defaults.steering_smoothing, PlayerRoster.DEFAULT_STEERING_SMOOTHING), "settings.default_smoothing", str(defaults.steering_smoothing))
		_check(defaults.camera_mode == PlayerRoster.CAMERA_CHASE, "settings.default_camera", defaults.camera_mode)
		_check(_near(defaults.fov_deg, PlayerRoster.DEFAULT_FOV_DEG), "settings.default_fov", str(defaults.fov_deg))
		_check(_near(defaults.hud_scale, PlayerRoster.DEFAULT_HUD_SCALE), "settings.default_hud_scale", str(defaults.hud_scale))

	var custom := _custom_settings()
	var set_result := roster.set_slot_settings(0, custom)
	_check(set_result == PlayerRoster.Refusal.NONE, "settings.set", _refusal(set_result))
	_check(roster.slot_settings(0).to_dictionary() == custom.to_dictionary(), "settings.stored", str(roster.slot_settings(0).to_dictionary()))
	_check(
		roster.slot_settings(1).to_dictionary() == PlayerRoster.SlotSettings.new().to_dictionary(),
		"settings.per_slot",
		str(roster.slot_settings(1).to_dictionary())
	)
	var stored := custom.to_dictionary()
	custom.fov_deg = 61.0
	var returned := roster.slot_settings(0)
	returned.camera_mode = "bogus"
	_check(roster.slot_settings(0).to_dictionary() == stored, "settings.copy_isolated", str(roster.slot_settings(0).to_dictionary()))

	var invalid_cases := {
		"stability": func(s: PlayerRoster.SlotSettings) -> void: s.stability_assist = "turbo",
		"camera": func(s: PlayerRoster.SlotSettings) -> void: s.camera_mode = "drone",
		"smoothing_high": func(s: PlayerRoster.SlotSettings) -> void: s.steering_smoothing = 1.5,
		"smoothing_nan": func(s: PlayerRoster.SlotSettings) -> void: s.steering_smoothing = NAN,
		"fov_low": func(s: PlayerRoster.SlotSettings) -> void: s.fov_deg = PlayerRoster.MIN_FOV_DEG - 0.1,
		"fov_high": func(s: PlayerRoster.SlotSettings) -> void: s.fov_deg = PlayerRoster.MAX_FOV_DEG + 0.1,
		"fov_inf": func(s: PlayerRoster.SlotSettings) -> void: s.fov_deg = INF,
		"hud_low": func(s: PlayerRoster.SlotSettings) -> void: s.hud_scale = 0.9,
		"hud_high": func(s: PlayerRoster.SlotSettings) -> void: s.hud_scale = 1.6,
	}
	for label in invalid_cases:
		var candidate := PlayerRoster.SlotSettings.new()
		invalid_cases[label].call(candidate)
		var before := roster.snapshot()
		_check_refusal_atomic(roster, "settings.invalid_%s" % label, before, roster.set_slot_settings(0, candidate), PlayerRoster.Refusal.INVALID_SETTINGS)
	var before_null := roster.snapshot()
	_check_refusal_atomic(roster, "settings.null", before_null, roster.set_slot_settings(0, null), PlayerRoster.Refusal.INVALID_SETTINGS)
	var before_empty := roster.snapshot()
	_check_refusal_atomic(roster, "settings.empty_slot", before_empty, roster.set_slot_settings(3, custom), PlayerRoster.Refusal.EMPTY_SLOT)
	var before_invalid := roster.snapshot()
	_check_refusal_atomic(roster, "settings.invalid_slot", before_invalid, roster.set_slot_settings(-1, custom), PlayerRoster.Refusal.INVALID_SLOT)

	var bounds := PlayerRoster.SlotSettings.new()
	bounds.steering_smoothing = 1.0
	bounds.fov_deg = PlayerRoster.MAX_FOV_DEG
	bounds.hud_scale = PlayerRoster.MAX_HUD_SCALE
	_check(roster.set_slot_settings(1, bounds) == PlayerRoster.Refusal.NONE, "settings.upper_bounds_inclusive", "")
	bounds.steering_smoothing = 0.0
	bounds.fov_deg = PlayerRoster.MIN_FOV_DEG
	bounds.hud_scale = PlayerRoster.MIN_HUD_SCALE
	_check(roster.set_slot_settings(1, bounds) == PlayerRoster.Refusal.NONE, "settings.lower_bounds_inclusive", "")

	# Settings belong to the occupant: a lobby move carries them, a leave
	# resets the freed slot to defaults.
	var moved := roster.reassign(keyboard, 3)
	_check(moved == PlayerRoster.Refusal.NONE, "settings.move", _refusal(moved))
	_check(roster.slot_settings(3).to_dictionary() == stored, "settings.carried_by_move", str(roster.slot_settings(3).to_dictionary()))
	_check(roster.slot_settings(0) == null, "settings.source_freed", "")
	roster.join(PlayerRoster.Device.gamepad(1), 0)
	_check(
		roster.slot_settings(0).to_dictionary() == PlayerRoster.SlotSettings.new().to_dictionary(),
		"settings.new_occupant_defaults",
		str(roster.slot_settings(0).to_dictionary())
	)
	roster.leave(keyboard)
	roster.join(keyboard, 3)
	_check(
		roster.slot_settings(3).to_dictionary() == PlayerRoster.SlotSettings.new().to_dictionary(),
		"settings.reset_after_leave",
		str(roster.slot_settings(3).to_dictionary())
	)
	return true


func _check_host() -> bool:
	var roster := PlayerRoster.new()
	var pads: Array[PlayerRoster.Device] = []
	for index in range(PlayerRoster.MAX_GAMEPADS):
		pads.append(PlayerRoster.Device.gamepad(index, "lab-guid-%d" % index))
	_check(roster.host_slot() == PlayerRoster.NO_HOST, "host.empty", str(roster.host_slot()))
	roster.join(pads[0], 2)
	_check(roster.host_slot() == 2, "host.initiating_slot", str(roster.host_slot()))
	roster.join(pads[1])
	roster.join(pads[2])
	roster.join(pads[3])
	_check(roster.host_slot() == 2, "host.later_joins_keep_host", str(roster.host_slot()))

	var transfer := roster.transfer_host(3)
	_check(transfer == PlayerRoster.Refusal.NONE, "host.transfer", _refusal(transfer))
	_check(roster.host_slot() == 3, "host.transferred", str(roster.host_slot()))
	_check(roster.transfer_host(3) == PlayerRoster.Refusal.NONE, "host.transfer_same_noop", "")
	var before := roster.snapshot()
	_check_refusal_atomic(roster, "host.transfer_invalid", before, roster.transfer_host(PlayerRoster.MAX_PLAYERS), PlayerRoster.Refusal.INVALID_SLOT)

	# Leaving host passes hosting to the lowest remaining occupied slot.
	roster.leave_slot(3)
	_check(roster.host_slot() == 0, "host.lowest_after_leave", str(roster.host_slot()))
	before = roster.snapshot()
	_check_refusal_atomic(roster, "host.transfer_empty", before, roster.transfer_host(3), PlayerRoster.Refusal.EMPTY_SLOT)
	roster.leave_slot(0)
	_check(roster.host_slot() == 1, "host.next_lowest", str(roster.host_slot()))
	_check(roster.snapshot().get("host_slot") == 1, "host.snapshot", str(roster.snapshot().get("host_slot")))

	# Leaving a non-host slot keeps the host; a moved host keeps hosting.
	roster.leave_slot(2)
	_check(roster.host_slot() == 1, "host.non_host_leave_keeps", str(roster.host_slot()))
	var host_device := roster.device_at(1)
	_check(roster.reassign(host_device, 3) == PlayerRoster.Refusal.NONE, "host.move", "")
	_check(roster.host_slot() == 3, "host.follows_move", str(roster.host_slot()))

	# An emptied roster has no host; the next join becomes host.
	roster.leave(host_device)
	_check(roster.host_slot() == PlayerRoster.NO_HOST, "host.none_when_empty", str(roster.host_slot()))
	roster.join(pads[3], 1)
	_check(roster.host_slot() == 1, "host.rejoin_initiates", str(roster.host_slot()))
	return true


func _check_generation() -> bool:
	var roster := PlayerRoster.new()
	var keyboard := PlayerRoster.Device.keyboard()
	var pad0 := PlayerRoster.Device.gamepad(0, "lab-guid-a")
	_check(roster.slot_generation(PlayerRoster.MAX_PLAYERS) == -1, "generation.invalid_slot", "")
	_check(roster.slot_generation(0) == 0, "generation.initial", str(roster.slot_generation(0)))
	roster.join(keyboard)
	_check(roster.slot_generation(0) == 1, "generation.join", str(roster.slot_generation(0)))
	roster.set_ready(0, true)
	roster.set_slot_settings(0, _custom_settings())
	roster.set_preference(keyboard, PlayerRoster.ControlPreference.built_in(PlayerRoster.KEYBOARD_ARROWS))
	roster.transfer_host(0)
	roster.reassign(keyboard, 0)
	_check(roster.slot_generation(0) == 1, "generation.non_occupant_changes", str(roster.slot_generation(0)))
	roster.reassign(keyboard, 2)
	_check(
		roster.slot_generation(0) == 2 and roster.slot_generation(2) == 1,
		"generation.move_both_slots",
		"%d/%d" % [roster.slot_generation(0), roster.slot_generation(2)]
	)
	roster.replace_device(2, pad0)
	_check(roster.slot_generation(2) == 2, "generation.replace", str(roster.slot_generation(2)))
	roster.leave(pad0)
	_check(roster.slot_generation(2) == 3, "generation.leave", str(roster.slot_generation(2)))
	var before := roster.snapshot()
	_check_refusal_atomic(roster, "generation.refusal_keeps", before, roster.leave_slot(2), PlayerRoster.Refusal.EMPTY_SLOT)
	return true


func _custom_settings() -> PlayerRoster.SlotSettings:
	var settings := PlayerRoster.SlotSettings.new()
	settings.stability_assist = PlayerRoster.STABILITY_STRONG
	settings.auto_accelerate = true
	settings.steering_smoothing = 0.3
	settings.camera_mode = PlayerRoster.CAMERA_HOOD
	settings.fov_deg = 90.0
	settings.hud_scale = 1.25
	return settings


func _check_refusal_names() -> bool:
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
		PlayerRoster.Refusal.FINGERPRINT_MISMATCH: "fingerprint_mismatch",
		PlayerRoster.Refusal.INVALID_SETTINGS: "invalid_settings",
	}
	for code in expected:
		_check(
			PlayerRoster.refusal_name(code) == expected[code],
			"refusal_name.%s" % str(expected[code]),
			PlayerRoster.refusal_name(code)
		)
	return true


func _check_deterministic_replay() -> bool:
	var script := _replay_script()
	var left := PlayerRoster.new()
	var right := PlayerRoster.new()
	var steps := 0
	var refusal_names: Array[String] = []
	for operation in script:
		var left_refusal := _apply_operation(left, operation)
		var right_refusal := _apply_operation(right, operation)
		refusal_names.append(PlayerRoster.refusal_name(left_refusal))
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
	# The recorded outcomes pin what the script exercises, so a replay that
	# silently stops reaching a rule fails here rather than passing as equal.
	var expected_names: Array[String] = [
		"none", "none", "none", "none", "roster_full", "duplicate_device",
		"unknown_device", "none", "out_of_range_remap", "none", "none", "none",
		"none", "device_already_owned", "none", "none", "none", "none", "none",
		"none", "none", "none", "fingerprint_mismatch", "none", "invalid_settings",
		"none", "device_already_owned", "none", "none", "empty_slot",
		"fingerprint_mismatch",
	]
	_check(refusal_names == expected_names, "replay.expected_outcomes", str(refusal_names))
	_check(left.host_slot() == 0, "replay.final_host", str(left.host_slot()))
	_measured["replay_steps"] = steps
	_measured["replay_final_player_count"] = left.player_count()
	_measured["replay_final_all_ready"] = left.all_ready()
	return true


func _check_instance_independence() -> bool:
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
	return true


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
		{"op": "join", "device": "gamepad:1@replay-guid-b"},
		{"op": "join", "device": "gamepad:1@replay-guid-x"},
		{"op": "settings", "slot": 2, "camera_mode": "hood", "fov_deg": 90.0},
		{"op": "settings", "slot": 2, "camera_mode": "drone", "fov_deg": 90.0},
		{"op": "replace", "slot": 2, "device": "gamepad:1@replay-guid-x"},
		{"op": "replace", "slot": 2, "device": "gamepad:0"},
		{"op": "transfer_host", "slot": 2},
		{"op": "leave_slot", "slot": 2},
		{"op": "transfer_host", "slot": 2},
		{"op": "leave", "device": "gamepad:3@replay-guid-z"},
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
		"settings":
			var settings := PlayerRoster.SlotSettings.new()
			settings.camera_mode = String(p_operation["camera_mode"])
			settings.fov_deg = float(p_operation["fov_deg"])
			return p_roster.set_slot_settings(int(p_operation["slot"]), settings)
		"replace":
			return p_roster.replace_device(
				int(p_operation["slot"]),
				_device_from_id(String(p_operation["device"]))
			)
		"transfer_host":
			return p_roster.transfer_host(int(p_operation["slot"]))
	return -1


## Device from a replay id: "keyboard", "gamepad:<index>" or
## "gamepad:<index>@<guid>".
func _device_from_id(p_identity: String) -> PlayerRoster.Device:
	if p_identity == "keyboard":
		return PlayerRoster.Device.keyboard()
	if p_identity.begins_with("gamepad:"):
		var parts := p_identity.substr("gamepad:".length()).split("@", true, 1)
		var guid := parts[1] if parts.size() > 1 else ""
		return PlayerRoster.Device.gamepad(int(parts[0]), guid)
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
			"Slot settings are stored, validated values only; the value set and FOV/HUD/smoothing ranges are provisional and no assist, camera or HUD behaviour is exercised.",
			"Device GUIDs and names are synthetic lab strings; no real controller GUID was read.",
			"The deliberate-failure case proves only that a failing check exits nonzero.",
			"No M3.1 acceptance claim; the coordinator independently verifies and integrates the slice.",
		],
	}
	print("PLAYER_ROSTER_RESULT ", JSON.stringify(report))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(1 if not _failures.is_empty() else 0)
