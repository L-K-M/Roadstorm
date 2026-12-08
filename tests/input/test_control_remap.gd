extends SceneTree
## ci-timeout: 120
## Control preset rules and every consumer of a profile's `control_presets`
## (docs/GAME_DESIGN.md:9 and :240, PLAN.md M3.1 and M8.2), without the menu:
## - defaults: a profile without presets gives solo RaceWorld exactly the keys
##   and pad buttons it hard-coded before, and the lobby and Practice their
##   defaults;
## - remapping: a rebind, the swap on conflict, the refusal when a swap would
##   leave an action unbound, reserved keys and buttons, clearing an
##   alternate and restoring defaults (deadzone and sensitivity kept);
## - pause and every other action stay bound after any single rebind;
## - an invalid preset (no pause binding, a duplicate) is refused by the
##   writer and by the profile schema;
## - a saved preset reaches solo RaceWorld's InputMap and pad mapping, the
##   lobby seats (a tools-written per-controller preset still wins for its
##   controller) and the DriveLab tutorial keyboard preset;
## - round 2: a stored preset that binds a code no device can send (KEY_NONE,
##   a key code with modifier bits, a pad button at or above JOY_BUTTON_MAX)
##   or that is for the other kind of device is refused by the one reader,
##   by solo races, lobby seats and the tutorial, while pressable codes the
##   panel only reserves still work; the repair resets exactly those entries;
## - round 3: a keyboard code is pressable only if it is a key of the
##   engine's Key enum (checked against the engine's key name table), so
##   KEY_SPECIAL, KEY_SPECIAL + 300, 0x3FFFFF, 0x110000 and KEY_UNKNOWN are
##   refused by the reader, solo races, the lobby, the tutorial and the
##   panel, without asking the engine to name an invalid code;
## - round 4: KEY_BACKTAB, KEY_SYSREQ, KEY_GLOBE and KEY_KEYBOARD, named
##   keys that no desktop platform delivers, are refused the same way, and
##   the accepted special keys are the engine's named ones without exactly
##   those four.
## Synthetic data only: no hardware, no human.
## Run with: godot --headless --path <checkout> --script tests/input/test_control_remap.gd
##
## The new scripts are loaded at run time so the tree before the change fails
## on behaviour (a missing script is a failed check), not on a parse error.

const PRESETS_PATH := "res://src/input/control_presets.gd"
const SOLO_PATH := "res://src/input/solo_race_bindings.gd"
const LABELS_PATH := "res://src/input/binding_labels.gd"
const KEYBOARD := PlayerRoster.Device.DeviceKind.KEYBOARD
const GAMEPAD := PlayerRoster.Device.DeviceKind.GAMEPAD
const KEYBOARD_KEY := "device:keyboard:"
const GAMEPAD_KEY := "kind:gamepad"
## The highest pad button Godot reports, and the first it never does.
const LAST_REPORTED_BUTTON := JOY_BUTTON_MAX - 1
const UNREPORTED_BUTTON := JOY_BUTTON_MAX
## Keyboard codes inside 1..KEY_CODE_MASK that no physical key reports: the
## special range's base, an unassigned special code, the last code below it
## and the first code past Unicode. KEY_UNKNOWN is refused by decision.
const UNASSIGNED_KEYS: Array[int] = [KEY_SPECIAL, KEY_SPECIAL + 300, 0x3FFFFF, 0x110000]
## Named keys that no desktop platform delivers as keycode or
## physical_keycode (see ControlPresets.KEY_CODE_RANGES), refused by decision.
const UNDELIVERED_KEYS: Array[int] = [KEY_BACKTAB, KEY_SYSREQ, KEY_GLOBE, KEY_KEYBOARD]
## Named special keys in the engine's table (probe: J/r3/probe), of which all
## but UNDELIVERED_KEYS are accepted.
const NAMED_SPECIAL_KEYS := 119
## RaceWorld's hard-coded keyboard actions before remapping (c951beb).
const OLD_SOLO_KEYS := {
	"race_left": [KEY_LEFT, KEY_A], "race_right": [KEY_RIGHT, KEY_D],
	"race_throttle": [KEY_UP, KEY_W], "race_brake": [KEY_DOWN, KEY_S],
	"race_handbrake": [KEY_SPACE], "race_pause": [KEY_ESCAPE],
	"race_reset": [KEY_R], "race_camera": [KEY_C], "race_rear_view": [KEY_SHIFT],
	"race_rematch": [KEY_R], "race_toggle_ghost": [KEY_G],
}
const PAD_BUTTONS := [
	JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_BACK,
	JOY_BUTTON_GUIDE, JOY_BUTTON_START, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK,
	JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_UP, 99,
]

var checks := 0
var failures: Array[String] = []
var CP: GDScript
var Solo: GDScript
var Labels: GDScript


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func _run() -> void:
	CP = load(PRESETS_PATH) if ResourceLoader.exists(PRESETS_PATH) else null
	Solo = load(SOLO_PATH) if ResourceLoader.exists(SOLO_PATH) else null
	Labels = load(LABELS_PATH) if ResourceLoader.exists(LABELS_PATH) else null
	check(CP != null and Solo != null and Labels != null, "the control preset, solo binding and label scripts exist")
	_old_solo_input_map()
	_lobby_and_practice()
	if CP != null and Solo != null and Labels != null:
		_defaults_unchanged()
		_rebind_rules()
		_reserved()
		_always_bound()
		_invalid_presets()
		_restore_and_clear()
		_labels()
		_solo_consumer()
		_unpressable()
		_unassigned_keys()
		_key_codes_match_engine()
		_repair()
	print("CONTROL_REMAP_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() and checks > 0 else 1)


func _profile(presets: Dictionary = {}) -> Dictionary:
	var profile := ProfileSchemaV2.default_profile()
	profile["control_presets"] = presets.duplicate(true)
	var sealed := ProfileSchemaV2.seal(profile)
	check(sealed.ok, "fixture profile seals: " + sealed.message)
	return sealed.profile


func _keys(preset: Dictionary) -> BindingPreset:
	return BindingPreset.from_bindings(KEYBOARD, preset, 0.15, 1.0)


func _custom_keyboard() -> BindingPreset:
	return _keys({
		"steer_left": [KEY_J], "steer_right": [KEY_L], "throttle": [KEY_I, KEY_UP],
		"brake": [KEY_K], "handbrake": [KEY_B], "camera": [KEY_V], "reset": [KEY_T],
		"rear_view": [KEY_N], "pause": [KEY_P],
	})


func _custom_pad() -> BindingPreset:
	return BindingPreset.from_bindings(GAMEPAD, {
		"handbrake": [JOY_BUTTON_LEFT_SHOULDER], "camera": [JOY_BUTTON_Y], "reset": [JOY_BUTTON_X],
		"rear_view": [JOY_BUTTON_RIGHT_SHOULDER], "pause": [JOY_BUTTON_B],
	}, 0.2, 1.5)


func _input_map_keys(action: String) -> Array:
	var codes: Array = []
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			codes.append(int((event as InputEventKey).physical_keycode))
	codes.sort()
	return codes


func _sorted(values: Array) -> Array:
	var copy := values.duplicate()
	copy.sort()
	return copy


## The old hard-coded solo actions, the regression baseline: a race on the
## base tree already has exactly these.
func _old_solo_input_map() -> void:
	if Solo == null:
		return
	Solo.from_profile(_profile()).apply_to_input_map()
	for action: String in OLD_SOLO_KEYS:
		check(_input_map_keys(action) == _sorted(OLD_SOLO_KEYS[action]), "default profile gives the old %s keys: %s" % [action, _input_map_keys(action)])


func _defaults_unchanged() -> void:
	for profile: Variant in [_profile(), {}, ProfileSchemaV2.default_profile()]:
		var bindings = Solo.from_profile(profile)
		check(bindings.error.is_empty(), "a profile without presets is accepted")
		check(bindings.keyboard.to_dictionary() == BindingPreset.keyboard_default().to_dictionary(), "a profile without presets uses the default keyboard")
		check(bindings.gamepad.to_dictionary() == BindingPreset.gamepad_default().to_dictionary(), "a profile without presets uses the default pad")
		for button: int in PAD_BUTTONS:
			check(bindings.action_for_button(button) == ControllerMap.action_for_button(button), "default pad button %d maps as before" % button)
	var lookup = CP.for_kind(_profile(), KEYBOARD)
	check(lookup.ok and lookup.source == "default", "no stored keyboard preset is reported as the default")
	var practice := PracticeKeyboardPreset.from_profile_snapshot(_profile(), true)
	check(practice.ok and practice.used_default and practice.preset.to_dictionary() == BindingPreset.keyboard_default().to_dictionary(), "Practice uses the default keyboard for an old profile")


func _rebind_rules() -> void:
	var keys := BindingPreset.keyboard_default()
	var primary: int = CP.Slot.PRIMARY
	var alternate: int = CP.Slot.ALTERNATE
	var changed = CP.rebind(keys, "throttle", primary, KEY_I)
	check(changed.ok and changed.changed and changed.preset.bindings["throttle"] == [KEY_I, KEY_UP], "a free key replaces the primary binding")
	check(keys.bindings["throttle"] == [KEY_W, KEY_UP], "rebinding returns a new preset and leaves the old one")
	var same = CP.rebind(keys, "throttle", primary, KEY_W)
	check(same.ok and not same.changed, "pressing the current key changes nothing")
	var swap = CP.rebind(keys, "throttle", primary, KEY_D)
	check(swap.ok and swap.changed and swap.preset.bindings["throttle"] == [KEY_D, KEY_UP] and swap.preset.bindings["steer_right"] == [KEY_W, KEY_RIGHT], "a used key swaps: Steer Right takes W: %s" % [swap.preset.bindings if swap.ok else swap.message])
	check(swap.message.contains("Steer Right takes W"), "the swap says what moved: " + swap.message)
	var own = CP.rebind(keys, "throttle", primary, KEY_UP)
	check(own.ok and own.preset.bindings["throttle"] == [KEY_UP, KEY_W], "an action's own alternate swaps with its primary")
	var refused = CP.rebind(keys, "handbrake", alternate, KEY_C)
	check(not refused.ok and refused.message.contains("only binding"), "moving an action's only key to an empty slot is refused: " + refused.message)
	var taken = CP.rebind(keys, "handbrake", alternate, KEY_UP)
	check(taken.ok and taken.preset.bindings["handbrake"] == [KEY_SPACE, KEY_UP] and taken.preset.bindings["throttle"] == [KEY_W], "a second binding can move to an empty alternate")
	var added = CP.rebind(keys, "camera", alternate, KEY_V)
	check(added.ok and added.preset.bindings["camera"] == [KEY_C, KEY_V], "a free key fills the alternate slot")
	var pad := BindingPreset.gamepad_default()
	var pad_swap = CP.rebind(pad, "camera", primary, JOY_BUTTON_Y)
	check(pad_swap.ok and pad_swap.preset.bindings["camera"] == [JOY_BUTTON_Y] and pad_swap.preset.bindings["reset"] == [JOY_BUTTON_X], "pad camera and reset swap")
	var pad_free = CP.rebind(pad, "handbrake", primary, JOY_BUTTON_LEFT_SHOULDER)
	check(pad_free.ok and pad_free.preset.bindings["handbrake"] == [JOY_BUTTON_LEFT_SHOULDER], "pad handbrake moves to LB")
	var tools := BindingPreset.from_bindings(KEYBOARD, keys.bindings, 0.3, 2.0)
	var kept = CP.rebind(tools, "camera", primary, KEY_V)
	check(kept.ok and is_equal_approx(kept.preset.deadzone, 0.3) and is_equal_approx(kept.preset.sensitivity, 2.0), "a rebind keeps the preset's deadzone and sensitivity")


func _reserved() -> void:
	var keys := BindingPreset.keyboard_default()
	var pad := BindingPreset.gamepad_default()
	var primary: int = CP.Slot.PRIMARY
	for case: Array in [
		["throttle", KEY_ENTER, "Enter"], ["throttle", KEY_KP_ENTER, "keypad Enter"],
		["camera", KEY_G, "G (ghost)"], ["throttle", KEY_ESCAPE, "Esc off the pause row"],
		["pause", KEY_UP, "pause on an arrow"], ["pause", KEY_SPACE, "pause on Space"],
		["pause", KEY_TAB, "pause on Tab"], ["throttle", KEY_NONE, "an unidentified key"],
	]:
		var change = CP.rebind(keys, case[0], primary, case[1])
		check(not change.ok, "keyboard refuses %s: %s" % [case[2], change.message])
	for case: Array in [
		["camera", JOY_BUTTON_BACK, "Back"], ["camera", JOY_BUTTON_GUIDE, "Guide"],
		["camera", JOY_BUTTON_DPAD_UP, "D-pad"], ["camera", JOY_BUTTON_MISC1, "a non-standard button"],
		["pause", JOY_BUTTON_A, "pause on A"],
	]:
		var change = CP.rebind(pad, case[0], primary, case[1])
		check(not change.ok, "pad refuses %s: %s" % [case[2], change.message])
	var swap_to_pause = CP.rebind(pad, "handbrake", primary, JOY_BUTTON_START)
	check(not swap_to_pause.ok and swap_to_pause.message.contains("Pause cannot use A"), "a swap that would put pause on A is refused: " + swap_to_pause.message)
	var pause_p = CP.rebind(keys, "pause", primary, KEY_P)
	check(pause_p.ok and pause_p.preset.bindings["pause"] == [KEY_P], "pause moves to a free key")
	var back = CP.rebind(pause_p.preset, "pause", primary, KEY_ESCAPE)
	check(back.ok and back.preset.bindings["pause"] == [KEY_ESCAPE], "Esc binds on the pause row")
	var pad_pause = CP.rebind(pad, "pause", primary, JOY_BUTTON_B)
	check(pad_pause.ok and pad_pause.preset.bindings["pause"] == [JOY_BUTTON_B], "pad pause moves to B")


## Every single rebind of every action and slot, with every default key and a
## spread of free keys (or every standard button), either refuses and leaves
## the preset as it was or yields a complete, duplicate-free preset in which
## pause and every other action are still bound.
func _always_bound() -> void:
	var refused := 0
	var applied := 0
	var broken := 0
	for case: Array in [
		[BindingPreset.keyboard_default(), [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_C, KEY_R, KEY_SHIFT, KEY_ESCAPE, KEY_P, KEY_Q, KEY_ENTER, KEY_G, KEY_TAB, KEY_1]],
		[BindingPreset.gamepad_default(), range(0, 21)],
	]:
		var preset: BindingPreset = case[0]
		for action: String in preset.bindings:
			for slot: int in [CP.Slot.PRIMARY, CP.Slot.ALTERNATE]:
				for code: int in case[1]:
					var change = CP.rebind(preset, action, slot, code)
					if not change.ok:
						refused += 1
						continue
					applied += 1
					var result: BindingPreset = change.preset
					var valid := BindingPreset.from_bindings(result.device_kind, result.bindings, result.deadzone, result.sensitivity) != null
					if not valid or (result.bindings["pause"] as Array).is_empty():
						broken += 1
	check(applied > 100 and refused > 20, "the sweep exercised both outcomes (%d applied, %d refused)" % [applied, refused])
	check(broken == 0, "no single rebind leaves an action or pause unbound or binds a code twice (%d broken)" % broken)


func _invalid_presets() -> void:
	var no_pause := BindingPreset.keyboard_default()
	no_pause.bindings["pause"] = []
	var candidate = CP.with_preset(_profile(), no_pause)
	check(not candidate.ok, "the writer refuses a preset without a pause binding")
	var duplicate := BindingPreset.keyboard_default()
	duplicate.bindings["camera"] = [KEY_W]
	candidate = CP.with_preset(_profile(), duplicate)
	check(not candidate.ok, "the writer refuses a preset that binds one key twice")
	var missing := BindingPreset.gamepad_default()
	missing.bindings.erase("pause")
	candidate = CP.with_preset(_profile(), missing)
	check(not candidate.ok, "the writer refuses a pad preset without pause")
	for stored: Dictionary in [no_pause.to_dictionary(), duplicate.to_dictionary()]:
		var raw := ProfileSchemaV2.default_profile()
		raw["control_presets"][KEYBOARD_KEY] = stored
		var serialized := ProfileStore.serialize_profile(raw)
		check(not serialized.ok, "the profile schema refuses a stored invalid preset")
		var lookup = CP.for_kind(raw, KEYBOARD)
		check(not lookup.ok, "reading a stored invalid preset is refused, not defaulted")
		check(not Solo.from_profile(raw).error.is_empty(), "solo RaceWorld bindings refuse a stored invalid preset")
	var good = CP.with_preset(_profile(), _custom_keyboard())
	check(good.ok and good.profile["generation"] == 2 and good.profile["control_presets"][KEYBOARD_KEY] == _custom_keyboard().to_dictionary(), "a valid preset becomes a next-generation candidate")
	var sealed := ProfileStore.serialize_profile(good.profile)
	check(sealed.ok, "the candidate passes the profile schema: " + sealed.message)
	var full := _profile()
	for index in range(ProfileSchemaV2.MAX_CONTROL_PRESETS):
		full["control_presets"]["device:gamepad:%d:tools" % index] = BindingPreset.gamepad_default().to_dictionary()
	var over = CP.with_preset(full, _custom_keyboard())
	check(over.ok and not ProfileStore.serialize_profile(over.profile).ok, "a ninth preset is refused by the profile schema on save")


func _restore_and_clear() -> void:
	var tools := BindingPreset.from_bindings(KEYBOARD, _custom_keyboard().bindings, 0.25, 1.75)
	var restored = CP.restore_defaults(tools)
	check(restored.ok and restored.changed and restored.preset.bindings == BindingPreset.keyboard_default().bindings, "restore gives the default bindings")
	check(is_equal_approx(restored.preset.deadzone, 0.25) and is_equal_approx(restored.preset.sensitivity, 1.75), "restore keeps deadzone and sensitivity")
	var again = CP.restore_defaults(BindingPreset.keyboard_default())
	check(again.ok and not again.changed, "restoring the defaults twice changes nothing")
	var cleared = CP.clear_alternates(BindingPreset.keyboard_default(), "throttle")
	check(cleared.ok and cleared.changed and cleared.preset.bindings["throttle"] == [KEY_W], "Clear keeps only the primary key")
	var single = CP.clear_alternates(BindingPreset.keyboard_default(), "pause")
	check(single.ok and not single.changed and single.preset.bindings["pause"] == [KEY_ESCAPE], "Clear never removes a primary binding")


func _labels() -> void:
	check(Labels.key_label(KEY_ESCAPE) == "Esc", "Escape is labelled Esc")
	check(Labels.key_label(KEY_R) == "R" and Labels.key_label(KEY_SHIFT) == "Shift", "keys use their names")
	for case: Array in [[JOY_BUTTON_A, "A"], [JOY_BUTTON_B, "B"], [JOY_BUTTON_X, "X"], [JOY_BUTTON_Y, "Y"], [JOY_BUTTON_START, "Start"], [JOY_BUTTON_BACK, "Back"], [JOY_BUTTON_LEFT_SHOULDER, "LB"], [JOY_BUTTON_RIGHT_SHOULDER, "RB"], [JOY_BUTTON_LEFT_STICK, "LS"]]:
		check(Labels.button_label(case[0]) == case[1], "pad button %d is %s" % case)
	check(Labels.flow_hint("pause", BindingPreset.keyboard_default()) == " (Esc)" and Labels.flow_hint("pause", BindingPreset.gamepad_default()) == " (Start)", "default pause hints")
	check(Labels.flow_hint("reset", BindingPreset.keyboard_default()) == " (R)" and Labels.flow_hint("reset", BindingPreset.gamepad_default()) == " (Y)", "default race-again hints")
	check(Labels.flow_hint("leave", BindingPreset.keyboard_default()) == " (Esc)" and Labels.flow_hint("leave", BindingPreset.gamepad_default()) == " (Back)", "default leave hints")
	check(Labels.flow_hint("leave_racing", BindingPreset.keyboard_default()) == "" and Labels.flow_hint("leave_racing", BindingPreset.gamepad_default()) == " (Back)", "default in-race leave hints")
	check(Labels.flow_hint("pause", _custom_keyboard()) == " (P)" and Labels.flow_hint("reset", _custom_pad()) == " (X)" and Labels.flow_hint("pause", _custom_pad()) == " (B)", "hints follow remapped bindings")


func _solo_consumer() -> void:
	var profile := _profile({KEYBOARD_KEY: _custom_keyboard().to_dictionary(), GAMEPAD_KEY: _custom_pad().to_dictionary()})
	var solo = Solo.from_profile(profile)
	check(solo.error.is_empty() and solo.keyboard.to_dictionary() == _custom_keyboard().to_dictionary(), "solo reads the keyboard preset")
	solo.apply_to_input_map()
	check(_input_map_keys("race_throttle") == _sorted([KEY_I, KEY_UP]) and _input_map_keys("race_pause") == [KEY_P], "solo InputMap follows the keyboard preset")
	check(_input_map_keys("race_rematch") == [KEY_T] and _input_map_keys("race_toggle_ghost") == [KEY_G], "race again follows the reset key; G stays the ghost key")
	check(solo.action_for_button(JOY_BUTTON_LEFT_SHOULDER) == ControllerMap.ACTION_HANDBRAKE and solo.action_for_button(JOY_BUTTON_A).is_empty(), "solo pad handbrake moved from A to LB")
	check(solo.action_for_button(JOY_BUTTON_B) == ControllerMap.ACTION_PAUSE and solo.action_for_button(JOY_BUTTON_START).is_empty(), "solo pad pause moved from Start to B")
	check(solo.action_for_button(JOY_BUTTON_BACK) == ControllerMap.ACTION_MENU, "Back still asks to leave")
	Solo.from_profile(_profile()).apply_to_input_map()
	check(_input_map_keys("race_throttle") == _sorted([KEY_W, KEY_UP]), "a later default race drops the remapped keys from the process-wide InputMap")


## Runs on any tree: the lobby and Practice only read stored presets.
func _lobby_and_practice() -> void:
	var profile := _profile({KEYBOARD_KEY: _custom_keyboard().to_dictionary(), GAMEPAD_KEY: _custom_pad().to_dictionary()})
	check(ProfileSchemaV2.validate(profile).ok, "a profile with both panel presets validates")
	var tools_pad := PlayerRoster.Device.gamepad(1, "tools-guid", "Tools Pad")
	var tools_preset := BindingPreset.from_bindings(GAMEPAD, {
		"handbrake": [JOY_BUTTON_RIGHT_STICK], "camera": [JOY_BUTTON_X], "reset": [JOY_BUTTON_Y],
		"rear_view": [JOY_BUTTON_RIGHT_SHOULDER], "pause": [JOY_BUTTON_START],
	}, 0.15, 1.0)
	var lobby_profile := _profile({
		KEYBOARD_KEY: _custom_keyboard().to_dictionary(), GAMEPAD_KEY: _custom_pad().to_dictionary(),
		"device:gamepad:1:tools-guid": tools_preset.to_dictionary(),
	})
	var lobby := LocalLobbyScreen.new()
	check(lobby.initialize_model(lobby_profile, _catalog("res://content/courses/catalog.json"), _catalog("res://content/cars/catalog.json")), "lobby accepts the profile")
	var keyboard := PlayerRoster.Device.keyboard()
	var pad := PlayerRoster.Device.gamepad(0, "panel-guid", "Panel Pad")
	for device in [keyboard, pad, tools_pad]:
		check(bool(lobby.attach_device(device)["ok"]), "lobby attaches %s" % device.id())
	check(lobby.router.preset_for(keyboard).to_dictionary() == _custom_keyboard().to_dictionary(), "the lobby keyboard seat uses the keyboard preset")
	check(lobby.router.preset_for(pad).to_dictionary() == _custom_pad().to_dictionary(), "a lobby pad uses the profile's controller preset")
	check(lobby.router.preset_for(tools_pad).to_dictionary() == tools_preset.to_dictionary(), "a tools-written preset still wins for its own controller")
	lobby.free()
	var old_lobby := LocalLobbyScreen.new()
	old_lobby.initialize_model(_profile(), _catalog("res://content/courses/catalog.json"), _catalog("res://content/cars/catalog.json"))
	old_lobby.attach_device(pad)
	check(old_lobby.router.preset_for(pad).to_dictionary() == BindingPreset.gamepad_default().to_dictionary(), "an old profile's lobby pad keeps the defaults")
	old_lobby.free()
	# DriveLab tutorial keyboard preset.
	var practice := PracticeKeyboardPreset.from_profile_snapshot(profile, true)
	check(practice.ok and not practice.used_default and practice.preset.to_dictionary() == _custom_keyboard().to_dictionary(), "the DriveLab tutorial reads the panel's keyboard preset")
	_lobby_unpressable()


## Runs on any tree: a lobby seat whose stored preset binds a code no device
## can send is refused, so that seat can never join without a pause.
func _lobby_unpressable() -> void:
	var keyboard := PlayerRoster.Device.keyboard()
	var pad := PlayerRoster.Device.gamepad(1, "tools-guid", "Tools Pad")
	var cases := [
		[KEYBOARD_KEY, keyboard, _with(BindingPreset.keyboard_default(), "pause", [KEY_NONE]), false, "a keyboard pause on KEY_NONE"],
		["device:gamepad:1:tools-guid", pad, _with(BindingPreset.gamepad_default(), "pause", [UNREPORTED_BUTTON]), false, "a pad pause on button %d" % UNREPORTED_BUTTON],
		[KEYBOARD_KEY, keyboard, _with(BindingPreset.keyboard_default(), "throttle", [KEY_G, KEY_ENTER]), true, "keyboard keys the panel reserves (G, Enter)"],
		["device:gamepad:1:tools-guid", pad, _with(_with(BindingPreset.gamepad_default(), "camera", [JOY_BUTTON_PADDLE1]), "rear_view", [JOY_BUTTON_DPAD_UP, LAST_REPORTED_BUTTON]), true, "pad buttons the panel reserves or does not list (Paddle 1, D-pad up, button %d)" % LAST_REPORTED_BUTTON],
	]
	for code: int in UNASSIGNED_KEYS + [KEY_UNKNOWN] + UNDELIVERED_KEYS:
		cases.append([KEYBOARD_KEY, keyboard, _with(BindingPreset.keyboard_default(), "pause", [code]), false, "a keyboard pause on key code %d, which no key sends" % code])
	for case: Array in cases:
		var profile := _profile({case[0]: case[2]})
		var lobby := LocalLobbyScreen.new()
		lobby.initialize_model(profile, _catalog("res://content/courses/catalog.json"), _catalog("res://content/cars/catalog.json"))
		var attached: Dictionary = lobby.attach_device(case[1])
		if case[3]:
			check(bool(attached["ok"]) and lobby.router.preset_for(case[1]).to_dictionary()["bindings"] == case[2]["bindings"], "a lobby seat keeps a tools-written preset with %s" % case[4])
		else:
			check(not bool(attached["ok"]) and int(attached.get("code", -1)) == LocalLobbyScreen.Code.INVALID_PROFILE, "a lobby seat refuses a stored preset with %s: %s" % [case[4], attached])
		lobby.free()


## Keyboard codes that no key sends (no key at all, KEY_UNKNOWN, or a named
## key no desktop platform delivers): the reader, solo races, the tutorial
## and the panel refuse them, and the repair lists them. Only numbers are
## used, so the engine is never asked to name one.
func _unassigned_keys() -> void:
	for code: int in UNASSIGNED_KEYS + [KEY_UNKNOWN] + UNDELIVERED_KEYS:
		check(not CP.can_be_pressed(KEYBOARD, code), "key code %d can never be pressed" % code)
		var profile := _profile({KEYBOARD_KEY: _with(BindingPreset.keyboard_default(), "pause", [code])})
		var lookup = CP.for_kind(profile, KEYBOARD)
		check(not lookup.ok and lookup.message.contains("Pause is bound to key code %d" % code), "the reader refuses a pause on key code %d: %s" % [code, lookup.message])
		check(Solo.from_profile(profile).error == lookup.message, "a solo race refuses a pause on key code %d" % code)
		var entries = CP.unusable_entries(profile)
		check(entries.size() == 1 and entries[0].key == KEYBOARD_KEY, "a pause on key code %d is offered for repair" % code)
		var practice := PracticeKeyboardPreset.from_profile_snapshot(profile, true)
		check(not practice.ok and practice.code == "invalid_preset", "the DriveLab tutorial refuses a pause on key code %d" % code)
		check(CP.refusal_for(KEYBOARD, "throttle", code) == "That key cannot be identified." and not CP.rebind(BindingPreset.keyboard_default(), "throttle", CP.Slot.PRIMARY, code).ok, "the panel never binds key code %d" % code)
	for code: int in [KEY_A, KEY_SPACE, KEY_QUOTELEFT, KEY_BRACELEFT, KEY_ASCIITILDE, KEY_YEN, KEY_SECTION, KEY_ESCAPE, KEY_TAB, KEY_BACKSPACE, KEY_ENTER, KEY_PRINT, KEY_CLEAR, KEY_F35, KEY_MENU, KEY_HELP, KEY_VOLUMEUP, KEY_MEDIAPLAY, KEY_LAUNCHF, KEY_JIS_EISU, KEY_JIS_KANA, KEY_KP_MULTIPLY, KEY_KP_9]:
		check(CP.can_be_pressed(KEYBOARD, code), "key %d (%s) can be pressed" % [code, OS.get_keycode_string(code)])
	for code: int in [97, 0x444, KEY_SPECIAL | 0x3F, KEY_SPECIAL | 0x74, KEY_SPECIAL | 0x90, KEY_CODE_MASK + 1]:
		check(not CP.can_be_pressed(KEYBOARD, code), "code %d is no key of the Key enum" % code)


## The pressable keyboard codes are exactly the engine's named keys without
## UNDELIVERED_KEYS. Every code below U+110000 except the surrogates is a
## valid code point, so OS.get_keycode_string() returns its name or the
## character without an error, and the round trip through
## OS.find_keycode_from_string() says whether the engine knows the key.
## Above that, only the accepted special codes and UNDELIVERED_KEYS are named
## here: naming an unassigned one would log a Unicode parsing error, so the
## engine's count of named special keys rests on the probe in J/r3/probe.
## Accepted and undelivered keys are disjoint, all named, and together
## that count, so the accepted ones are the named ones without those keys.
func _key_codes_match_engine() -> void:
	var ranges: Array = CP.get_script_constant_map().get("KEY_CODE_RANGES", [])
	check(not ranges.is_empty(), "the pressable keyboard codes are listed")
	if ranges.is_empty():
		return
	var mismatches: Array[int] = []
	for code in range(1, 0x110000):
		if code >= 0xD800 and code <= 0xDFFF:
			continue
		var name := OS.get_keycode_string(code)
		var named := not name.is_empty() and OS.find_keycode_from_string(name) == code
		if named != CP.can_be_pressed(KEYBOARD, code):
			mismatches.append(code)
	check(mismatches.is_empty(), "below U+110000 the pressable keys are exactly the engine's named keys: %s" % [mismatches.slice(0, 10)])
	var special := 0
	var unnamed: Array[int] = []
	for range_pair: Array in ranges:
		for code in range(int(range_pair[0]), int(range_pair[1]) + 1):
			if code < KEY_SPECIAL:
				continue
			special += 1
			var name := OS.get_keycode_string(code)
			if name.is_empty() or OS.find_keycode_from_string(name) != code:
				unnamed.append(code)
	check(special == NAMED_SPECIAL_KEYS - UNDELIVERED_KEYS.size() and unnamed.is_empty(), "the %d accepted special keys are all named by the engine: %s" % [special, unnamed])
	for code: int in UNDELIVERED_KEYS:
		var name := OS.get_keycode_string(code)
		check(not name.is_empty() and OS.find_keycode_from_string(name) == code and not CP.can_be_pressed(KEYBOARD, code), "the engine names key %d (%s), which no desktop platform delivers, and it is refused" % [code, name])


## `preset` as a stored dictionary with `action` bound to `codes`.
func _with(preset: Variant, action: String, codes: Array) -> Dictionary:
	var stored: Dictionary = preset.to_dictionary() if preset is BindingPreset else (preset as Dictionary).duplicate(true)
	stored["bindings"][action] = codes
	return stored


func _unpressable() -> void:
	check(not CP.can_be_pressed(KEYBOARD, KEY_NONE) and not CP.can_be_pressed(KEYBOARD, KEY_CODE_MASK + 1) and CP.can_be_pressed(KEYBOARD, KEY_ESCAPE), "keyboard codes: KEY_NONE and modifier bits can never be pressed")
	check(CP.can_be_pressed(GAMEPAD, LAST_REPORTED_BUTTON) and not CP.can_be_pressed(GAMEPAD, UNREPORTED_BUTTON) and not CP.can_be_pressed(GAMEPAD, -1), "pad codes: 0 to JOY_BUTTON_MAX - 1 can be pressed")
	var cases := [
		[KEYBOARD_KEY, KEYBOARD, _with(BindingPreset.keyboard_default(), "pause", [KEY_NONE]), "Pause is bound to key code 0"],
		[KEYBOARD_KEY, KEYBOARD, _with(BindingPreset.keyboard_default(), "camera", [KEY_C | KEY_MASK_SHIFT]), "Camera is bound to key code"],
		[GAMEPAD_KEY, GAMEPAD, _with(BindingPreset.gamepad_default(), "pause", [UNREPORTED_BUTTON]), "Pause is bound to button code %d" % UNREPORTED_BUTTON],
		[KEYBOARD_KEY, KEYBOARD, BindingPreset.gamepad_default().to_dictionary(), "for a controller"],
		[GAMEPAD_KEY, GAMEPAD, BindingPreset.keyboard_default().to_dictionary(), "for a keyboard"],
	]
	for case: Array in cases:
		var profile := _profile({case[0]: case[2]})
		var lookup = CP.for_kind(profile, case[1])
		check(not lookup.ok and lookup.key == case[0] and lookup.message.contains(case[3]), "the reader refuses %s: %s" % [case[3], lookup.message])
		var solo = Solo.from_profile(profile)
		check(solo.error == lookup.message, "a solo race refuses it with the same message: " + solo.error)
		var entries = CP.unusable_entries(profile)
		check(entries.size() == 1 and entries[0].key == case[0], "the entry is listed as unusable")
	# A tools-written entry for the connected pad, for the wrong kind of device.
	var pad := PlayerRoster.Device.gamepad(0, "tools-guid", "Tools Pad")
	var mismatched := _profile({"device:gamepad:0:tools-guid": BindingPreset.keyboard_default().to_dictionary()})
	var with_pad = Solo.from_profile(mismatched, pad)
	check(with_pad.error.contains("device:gamepad:0:tools-guid") and with_pad.error.contains("for a keyboard"), "a solo race with that pad refuses its mismatched entry: " + with_pad.error)
	check(Solo.from_profile(mismatched).error.is_empty(), "without that pad the entry does not stop a solo race")
	# Pressable codes that the panel only reserves keep working.
	var reserved := _profile({
		KEYBOARD_KEY: _with(BindingPreset.keyboard_default(), "throttle", [KEY_G, KEY_ENTER]),
		GAMEPAD_KEY: _with(_with(BindingPreset.gamepad_default(), "camera", [JOY_BUTTON_PADDLE1]), "rear_view", [JOY_BUTTON_DPAD_UP, LAST_REPORTED_BUTTON]),
	})
	var kept = Solo.from_profile(reserved)
	check(kept.error.is_empty() and CP.unusable_entries(reserved).is_empty(), "tools-written reserved keys and buttons still load: " + kept.error)
	kept.apply_to_input_map()
	check(_input_map_keys("race_throttle") == _sorted([KEY_G, KEY_ENTER]), "a solo race uses tools-written G and Enter for Accelerate")
	check(kept.action_for_button(JOY_BUTTON_PADDLE1) == ControllerMap.ACTION_CAMERA and kept.action_for_button(LAST_REPORTED_BUTTON) == ControllerMap.ACTION_REAR_VIEW, "a solo race uses tools-written Paddle 1 and button %d" % LAST_REPORTED_BUTTON)
	Solo.from_profile(_profile()).apply_to_input_map()
	# The DriveLab tutorial applies the same rule to its keyboard preset.
	var masked := _profile({KEYBOARD_KEY: _with(BindingPreset.keyboard_default(), "camera", [KEY_C | KEY_MASK_SHIFT])})
	var practice := PracticeKeyboardPreset.from_profile_snapshot(masked, true)
	check(not practice.ok and practice.code == "invalid_preset", "the DriveLab tutorial refuses a key code with modifier bits")


func _repair() -> void:
	var tuned := _with(BindingPreset.keyboard_default(), "pause", [KEY_NONE])
	tuned["deadzone"] = 0.3
	tuned["sensitivity"] = 1.25
	var good_device := _custom_pad().to_dictionary()
	var profile := _profile({
		KEYBOARD_KEY: tuned,
		GAMEPAD_KEY: _custom_pad().to_dictionary(),
		"device:gamepad:0:bad-guid": BindingPreset.keyboard_default().to_dictionary(),
		"device:gamepad:2:good-guid": good_device,
	})
	var entries = CP.unusable_entries(profile)
	check(entries.size() == 2 and entries[0].key == KEYBOARD_KEY and entries[1].key == "device:gamepad:0:bad-guid", "both unusable entries are listed, keyboard first")
	var fixed = CP.repaired(profile)
	check(fixed.ok and int(fixed.profile["generation"]) == int(profile["generation"]) + 1, "the repair is a next-generation candidate")
	if not fixed.ok:
		return
	var presets: Dictionary = fixed.profile["control_presets"]
	var keys = CP.for_kind(fixed.profile, KEYBOARD)
	check(keys.ok and keys.preset.bindings == BindingPreset.keyboard_default().bindings and is_equal_approx(keys.preset.deadzone, 0.3) and is_equal_approx(keys.preset.sensitivity, 1.25), "the keyboard entry gets the default bindings and keeps its deadzone and sensitivity")
	check(not presets.has("device:gamepad:0:bad-guid"), "the broken single-controller entry is removed")
	check(presets[GAMEPAD_KEY] == _custom_pad().to_dictionary() and presets["device:gamepad:2:good-guid"] == good_device, "usable entries are untouched")
	check(CP.unusable_entries(fixed.profile).is_empty() and ProfileStore.serialize_profile(fixed.profile).ok, "the repaired profile is usable and passes the profile schema")
	check(fixed.message.contains("keyboard controls reset") and fixed.message.contains("device:gamepad:0:bad-guid") and fixed.message.contains("removed"), "the repair says what it did: " + fixed.message)
	check(not CP.repaired(_profile()).ok, "a profile whose saved controls all work needs no repair")
	var controller := _profile({GAMEPAD_KEY: _with(BindingPreset.gamepad_default(), "pause", [UNREPORTED_BUTTON])})
	var pad_fixed = CP.repaired(controller)
	check(pad_fixed.ok and pad_fixed.profile["control_presets"][GAMEPAD_KEY]["bindings"] == BindingPreset.gamepad_default().to_dictionary()["bindings"], "an unusable controller preset is reset to the default buttons")


func _catalog(path: String) -> Array:
	var loaded: Dictionary = CourseCatalog.load_catalog(FileAccess.get_file_as_string(path), "res://") if path.contains("courses") else CarCatalog.load_catalog(FileAccess.get_file_as_string(path), "res://")
	return loaded.get("entries", [])
