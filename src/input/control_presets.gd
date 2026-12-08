class_name ControlPresets
extends RefCounted
## Where a profile keeps its control presets, and the rules for changing one
## (M3.1, M8.2; docs/GAME_DESIGN.md:9 and :240). No Input, scene or
## filesystem access; messages name keys through BindingLabels. MainMenu's
## Controls panel is the only writer: it saves a `with_preset()` candidate
## through the profile session, so ProfileSchemaV2 validates every stored
## preset.
##
## Keys in a profile's `control_presets`:
## - `device:keyboard:` (KEYBOARD_KEY): the keyboard preset. It is the
##   keyboard device's own fingerprint, which the lobby and the DriveLab
##   tutorial have always read.
## - `kind:gamepad` (GAMEPAD_KEY): the controller preset, used by every
##   controller.
## - `device:gamepad:<index>:<guid>`: a preset for one controller. Only tools
##   write these; one still takes precedence for its own controller.
## A missing entry means the design defaults. Old profiles have none.
##
## Reading (`for_kind()`, `for_device()`) is the one reader for solo races,
## lobby seats and the panel. It refuses a stored entry that is damaged, is
## for the other kind of device, or binds a code no device can send
## (`can_be_pressed()`), so no race starts with an action it cannot press.
## `repaired()` is the explicit way out: the panel's Repair Saved Controls.
##
## Changing a binding (`rebind()`): every action has a primary and an
## alternate slot. A key or button that another action uses is swapped: that
## action takes the slot's previous binding. When the slot was empty and the
## other action would be left with nothing, the change is refused, so pause
## and every other action always stay bound. Some keys and buttons are kept
## for fixed functions (`refusal_for()`). Deadzone and sensitivity are never
## changed here; `restore_defaults()` keeps them too.

const Labels := preload("res://src/input/binding_labels.gd")
const KEYBOARD_KEY := "device:keyboard:"
const GAMEPAD_KEY := "kind:gamepad"
const DEVICE_PREFIX := "device:"

enum Slot { PRIMARY, ALTERNATE }

## Keyboard keys that belong to fixed functions: Enter joins the lobby and
## presses menu items, G shows or hides the Time Attack ghost.
const RESERVED_KEYS := {
	KEY_ENTER: "Enter is kept for joining and for menus.",
	KEY_KP_ENTER: "Enter is kept for joining and for menus.",
	KEY_G: "G is kept for the Time Attack ghost.",
}
## Keys that move through or press menu items. Pause opens a menu, so it
## must not use one of these, or the open menu would take the key first.
const MENU_KEYS: Array[int] = [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_TAB]
## Pad buttons outside the gameplay set: Back always asks to leave a race,
## Guide belongs to the system and the D-pad moves through menus.
const RESERVED_BUTTONS := {
	JOY_BUTTON_BACK: "Back is kept for leaving a race.",
	JOY_BUTTON_GUIDE: "Guide belongs to the system.",
	JOY_BUTTON_DPAD_UP: "The D-pad is kept for menus.",
	JOY_BUTTON_DPAD_DOWN: "The D-pad is kept for menus.",
	JOY_BUTTON_DPAD_LEFT: "The D-pad is kept for menus.",
	JOY_BUTTON_DPAD_RIGHT: "The D-pad is kept for menus.",
}
## Highest button of the standard Xbox-style layout (D-pad right).
const LAST_STANDARD_BUTTON := JOY_BUTTON_DPAD_RIGHT
## Godot reports pad buttons 0 to JOY_BUTTON_MAX - 1 (127): the SDL layout's
## 21 and raw buttons of unmapped controllers. A stored code at or above this
## can never be pressed.
const PAD_BUTTON_LIMIT := JOY_BUTTON_MAX
## The keyboard codes a physical key can report: members of Godot 4.7.2's
## Key enum, inclusive ranges, in the engine's key name table (the codes
## OS.get_keycode_string() names and OS.find_keycode_from_string() maps back;
## tests/input/test_control_remap.gd checks them against the engine).
## Printable keys first (Space to `, { to ~, Yen, Section), then the named
## special keys, KEY_SPECIAL | offset. Not listed: KEY_NONE; KEY_SPECIAL,
## only the base of the special range; KEY_UNKNOWN, the engine's code for a
## key it cannot identify, which names no one key and would bind any such
## key at once; every unassigned code below KEY_CODE_MASK; and four named
## keys that no desktop platform delivers as keycode or physical_keycode
## (engine 4.7.2 sources):
## - KEY_GLOBE and KEY_KEYBOARD: only the iOS driver maps them
##   (drivers/apple_embedded/key_mapping_apple_embedded.mm);
## - KEY_SYSREQ: only the iOS driver and macOS's Key-to-character output
##   table (platform/macos/key_mapping_macos.mm keycode_map) list it; no
##   Windows, X11 or Wayland map and no macOS input map produces it;
## - KEY_BACKTAB: X11 and Wayland map Shift+Tab to it and then rewrite both
##   codes to KEY_TAB before dispatch (platform/linuxbsd/x11/
##   display_server_x11.cpp, platform/linuxbsd/wayland/wayland_thread.cpp);
##   macOS lists it only in its Key-to-character output table
##   (platform/macos/key_mapping_macos.mm keycode_map); Windows never maps it.
const KEY_CODE_RANGES := [
	[KEY_SPACE, KEY_QUOTELEFT], [KEY_BRACELEFT, KEY_ASCIITILDE], [KEY_YEN, KEY_YEN], [KEY_SECTION, KEY_SECTION],
	[KEY_ESCAPE, KEY_TAB], [KEY_BACKSPACE, KEY_PRINT], [KEY_CLEAR, KEY_F35], [KEY_MENU, KEY_HYPER], [KEY_HELP, KEY_HELP],
	[KEY_BACK, KEY_VOLUMEUP], [KEY_MEDIAPLAY, KEY_LAUNCHF], [KEY_JIS_EISU, KEY_JIS_KANA], [KEY_KP_MULTIPLY, KEY_KP_9],
]


## A stored or default preset and where it came from: "device" (the
## device's own entry), "profile" (the profile's preset for the kind) or
## "default". `ok` is false, with a message, for a stored entry that cannot
## be used; `key` names that entry.
class Lookup extends RefCounted:
	var ok := false
	var preset: BindingPreset = null
	var source := ""
	var key := ""
	var message := ""


## The outcome of one change. `changed` is false for a successful no-op.
class Change extends RefCounted:
	var ok := false
	var changed := false
	var preset: BindingPreset = null
	var message := ""


## An unsealed next-generation profile candidate, or a refusal.
class Candidate extends RefCounted:
	var ok := false
	var profile: Dictionary = {}
	var message := ""


static func key_for_kind(kind: PlayerRoster.Device.DeviceKind) -> String:
	return KEYBOARD_KEY if kind == PlayerRoster.Device.DeviceKind.KEYBOARD else GAMEPAD_KEY


## The fingerprint key of one device, as the lobby has always built it.
static func fingerprint(device: PlayerRoster.Device) -> String:
	return DEVICE_PREFIX + device.id() + ":" + device.guid


## The preset `device` uses: its own entry, else the profile's preset for its
## kind, else the defaults.
static func for_device(profile: Variant, device: PlayerRoster.Device) -> Lookup:
	var own := _stored(profile, fingerprint(device), device.kind, "device")
	if own != null:
		return own
	return for_kind(profile, device.kind)


## The profile's preset for a device kind (the one the Controls panel edits),
## or the defaults.
static func for_kind(profile: Variant, kind: PlayerRoster.Device.DeviceKind) -> Lookup:
	var stored := _stored(profile, key_for_kind(kind), kind, "profile")
	if stored != null:
		return stored
	var lookup := Lookup.new()
	lookup.ok = true
	lookup.preset = BindingPreset.for_device(kind)
	lookup.source = "default"
	return lookup


## Presets stored for single controllers (tools only).
static func device_gamepad_keys(profile: Variant) -> Array[String]:
	var keys: Array[String] = []
	var presets: Variant = (profile as Dictionary).get("control_presets") if profile is Dictionary else null
	if presets is Dictionary:
		for key: Variant in presets:
			if String(key).begins_with(DEVICE_PREFIX + "gamepad:"):
				keys.append(String(key))
	return keys


## `profile` with `preset` stored as its preset for that kind, one generation
## later and unsealed. The caller saves it through its ProfileSession, which
## seals and validates it. A preset that is not complete and conflict free
## (every action bound, pause included, no code twice) is refused here.
static func with_preset(profile: Dictionary, preset: BindingPreset) -> Candidate:
	var candidate := Candidate.new()
	if preset == null or _validated(preset) == null:
		candidate.message = "the control preset is incomplete or binds one key or button twice"
		return candidate
	var presets: Variant = profile.get("control_presets")
	if not presets is Dictionary or not (profile.get("generation") is int or profile.get("generation") is float):
		candidate.message = "the profile has no control preset table or generation"
		return candidate
	var next := profile.duplicate(true)
	next["control_presets"][key_for_kind(preset.device_kind)] = preset.to_dictionary()
	next["generation"] = int(profile["generation"]) + 1
	next["checksum"] = ""
	candidate.ok = true
	candidate.profile = next
	return candidate


## Whether a `kind` device can ever send `code`: a key in KEY_CODE_RANGES,
## or a pad button index below PAD_BUTTON_LIMIT. Pure arithmetic, so checking
## an invalid code never asks the engine to name it (naming one that is not a
## Unicode code point logs a parsing error). Keys and buttons that the panel
## merely reserves (Enter, G, Back, the D-pad, buttons beyond the standard
## layout) can be pressed, so a tools-written preset may still use them.
static func can_be_pressed(kind: PlayerRoster.Device.DeviceKind, code: int) -> bool:
	if kind != PlayerRoster.Device.DeviceKind.KEYBOARD:
		return code >= 0 and code < PAD_BUTTON_LIMIT
	for range_pair: Array in KEY_CODE_RANGES:
		if code >= int(range_pair[0]) and code <= int(range_pair[1]):
			return true
	return false


## The first binding of `preset` that no device can send, described, or "".
static func unpressable_reason(preset: BindingPreset) -> String:
	var keyboard := preset.device_kind == PlayerRoster.Device.DeviceKind.KEYBOARD
	for action: Variant in preset.bindings:
		for code: Variant in preset.bindings[action]:
			if not can_be_pressed(preset.device_kind, int(code)):
				return "%s is bound to %s code %d, which no %s can send" % [
					Labels.action_name(String(action)), "key" if keyboard else "button", int(code), "keyboard" if keyboard else "controller"]
	return ""


## Every stored entry a race or lobby seat would refuse, keyboard first, then
## the controller preset, then single-controller entries in key order.
static func unusable_entries(profile: Variant) -> Array[Lookup]:
	var found: Array[Lookup] = []
	var keyboard := _stored(profile, KEYBOARD_KEY, PlayerRoster.Device.DeviceKind.KEYBOARD, "profile")
	if keyboard != null and not keyboard.ok:
		found.append(keyboard)
	var keys: Array[String] = [GAMEPAD_KEY]
	var devices := device_gamepad_keys(profile)
	devices.sort()
	keys.append_array(devices)
	for key in keys:
		var stored := _stored(profile, key, PlayerRoster.Device.DeviceKind.GAMEPAD, "profile" if key == GAMEPAD_KEY else "device")
		if stored != null and not stored.ok:
			found.append(stored)
	return found


## `profile` with every unusable entry repaired, one generation later and
## unsealed: the keyboard and controller presets go back to the default
## bindings (keeping a stored deadzone and sensitivity that are valid), and an
## entry for one controller is removed, so that controller uses the
## controller preset again. Usable entries are untouched. Refused when there
## is nothing to repair.
static func repaired(profile: Dictionary) -> Candidate:
	var candidate := Candidate.new()
	var broken := unusable_entries(profile)
	if broken.is_empty():
		candidate.message = "the saved controls need no repair"
		return candidate
	if not (profile.get("generation") is int or profile.get("generation") is float):
		candidate.message = "the profile has no generation"
		return candidate
	var next := profile.duplicate(true)
	var done: Array[String] = []
	for entry in broken:
		var presets: Dictionary = next["control_presets"]
		if entry.key == KEYBOARD_KEY or entry.key == GAMEPAD_KEY:
			var kind := PlayerRoster.Device.DeviceKind.KEYBOARD if entry.key == KEYBOARD_KEY else PlayerRoster.Device.DeviceKind.GAMEPAD
			presets[entry.key] = _defaults_keeping_tuning(presets[entry.key], kind).to_dictionary()
			done.append("%s reset to the defaults" % entry_name(entry.key))
		else:
			presets.erase(entry.key)
			done.append("%s removed" % entry_name(entry.key))
	next["generation"] = int(profile["generation"]) + 1
	next["checksum"] = ""
	candidate.ok = true
	candidate.profile = next
	candidate.message = "Repaired: %s." % "; ".join(done)
	return candidate


## How messages name a stored entry.
static func entry_name(key: String) -> String:
	if key == KEYBOARD_KEY:
		return "the saved keyboard controls"
	if key == GAMEPAD_KEY:
		return "the saved controller controls"
	return "the saved controls for one controller (%s)" % key


## Why `code` cannot be bound to `action` on a `kind` device, or "".
static func refusal_for(kind: PlayerRoster.Device.DeviceKind, action: String, code: int) -> String:
	if kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
		if not can_be_pressed(kind, code):
			return "That key cannot be identified."
		if RESERVED_KEYS.has(code):
			return String(RESERVED_KEYS[code])
		if code == KEY_ESCAPE and action != "pause":
			return "Esc is kept for pausing and for cancelling."
		if action == "pause" and code in MENU_KEYS:
			return "Pause cannot use a key that moves through or presses menu items."
		return ""
	if code < 0 or code > LAST_STANDARD_BUTTON:
		return "That button is not on the standard controller layout."
	if RESERVED_BUTTONS.has(code):
		return String(RESERVED_BUTTONS[code])
	if action == "pause" and code == JOY_BUTTON_A:
		return "Pause cannot use A, which presses menu items."
	return ""


## Bind `code` to `action` in `slot`. A code another action uses is swapped
## (see the class comment). Refusals change nothing.
static func rebind(preset: BindingPreset, action: String, slot: Slot, code: int) -> Change:
	var source := _validated(preset)
	if source == null or not source.bindings.has(action):
		return _refused("Unknown control or invalid preset.")
	var kind := source.device_kind
	var refusal := refusal_for(kind, action, code)
	if not refusal.is_empty():
		return _refused(refusal)
	var bindings := _bindings_copy(source)
	var own: Array = bindings[action]
	var index := mini(int(slot), own.size())
	var previous: int = own[index] if index < own.size() else -1
	var title := Labels.action_name(action)
	var label := Labels.code_label(kind, code)
	if previous == code or (own.has(code) and previous == -1):
		return _unchanged(source, "%s keeps %s." % [title, label])
	var owner := _owner_of(bindings, code)
	var message := "%s: %s." % [title, label]
	if owner == action:
		own[own.find(code)] = previous
		own[index] = code
		message = "%s: %s and %s swapped places." % [title, label, Labels.code_label(kind, previous)]
	elif not owner.is_empty():
		var theirs: Array = bindings[owner]
		var their_name := Labels.action_name(owner)
		if previous == -1:
			if theirs.size() == 1:
				return _refused("%s is the only binding of %s. Give %s another binding first." % [label, their_name, their_name])
			theirs.erase(code)
			message = "%s: %s, taken from %s." % [title, label, their_name]
		else:
			var swap_refusal := refusal_for(kind, owner, previous)
			if not swap_refusal.is_empty():
				return _refused("%s cannot take %s in a swap. %s" % [their_name, Labels.code_label(kind, previous), swap_refusal])
			theirs[theirs.find(code)] = previous
			message = "%s: %s. %s takes %s." % [title, label, their_name, Labels.code_label(kind, previous)]
		_place(own, index, code)
	else:
		_place(own, index, code)
	return _changed(source, bindings, message)


## Keep only the primary binding of `action`.
static func clear_alternates(preset: BindingPreset, action: String) -> Change:
	var source := _validated(preset)
	if source == null or not source.bindings.has(action):
		return _refused("Unknown control or invalid preset.")
	var title := Labels.action_name(action)
	if (source.bindings[action] as Array).size() <= 1:
		return _unchanged(source, "%s has no alternate binding." % title)
	var bindings := _bindings_copy(source)
	bindings[action] = [int(bindings[action][0])]
	return _changed(source, bindings, "%s: alternate cleared." % title)


## The design default bindings for the preset's kind, with its own deadzone
## and sensitivity.
static func restore_defaults(preset: BindingPreset) -> Change:
	var source := _validated(preset)
	if source == null:
		return _refused("Invalid preset.")
	var defaults := BindingPreset.for_device(source.device_kind)
	if _bindings_copy(defaults) == _bindings_copy(source):
		return _unchanged(source, "These are already the default bindings.")
	return _changed(source, _bindings_copy(defaults), "Default bindings restored.")


static func _stored(profile: Variant, key: String, kind: PlayerRoster.Device.DeviceKind, source: String) -> Lookup:
	var presets: Variant = (profile as Dictionary).get("control_presets") if profile is Dictionary else null
	if not presets is Dictionary or not (presets as Dictionary).has(key):
		return null
	var lookup := Lookup.new()
	lookup.source = source
	lookup.key = key
	var stored: Variant = presets[key]
	var expected_kind := "keyboard" if kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad"
	if not stored is Dictionary or stored.get("schema") != BindingPreset.SCHEMA or stored.get("device_kind") != expected_kind:
		lookup.message = "%s cannot be used: they are damaged or for a %s" % [entry_name(key), "controller" if expected_kind == "keyboard" else "keyboard"]
		return lookup
	var deadzone: Variant = stored.get("deadzone")
	var sensitivity: Variant = stored.get("sensitivity")
	if not stored.get("bindings") is Dictionary or not (deadzone is int or deadzone is float) or not (sensitivity is int or sensitivity is float):
		lookup.message = "%s cannot be used: they are incomplete" % entry_name(key)
		return lookup
	var preset := BindingPreset.from_bindings(kind, stored["bindings"], float(deadzone), float(sensitivity))
	if preset == null:
		lookup.message = "%s cannot be used: an action is unbound or a code is bound twice" % entry_name(key)
		return lookup
	var unpressable := unpressable_reason(preset)
	if not unpressable.is_empty():
		lookup.message = "%s cannot be used: %s" % [entry_name(key), unpressable]
		return lookup
	lookup.ok = true
	lookup.preset = preset
	return lookup


## The default bindings for `kind`, with `stored`'s deadzone and sensitivity
## when they are valid numbers, else the default ones.
static func _defaults_keeping_tuning(stored: Variant, kind: PlayerRoster.Device.DeviceKind) -> BindingPreset:
	var defaults := BindingPreset.for_device(kind)
	if not stored is Dictionary:
		return defaults
	var deadzone: Variant = stored.get("deadzone")
	var sensitivity: Variant = stored.get("sensitivity")
	if not (deadzone is int or deadzone is float) or not (sensitivity is int or sensitivity is float):
		return defaults
	var tuned := BindingPreset.from_bindings(kind, _bindings_copy(defaults), float(deadzone), float(sensitivity))
	return tuned if tuned != null else defaults


static func _validated(preset: BindingPreset) -> BindingPreset:
	if preset == null:
		return null
	return BindingPreset.from_bindings(preset.device_kind, preset.bindings, preset.deadzone, preset.sensitivity)


static func _bindings_copy(preset: BindingPreset) -> Dictionary:
	var copy: Dictionary = {}
	for action: Variant in preset.bindings:
		var codes: Array = []
		for code: Variant in preset.bindings[action]:
			codes.append(int(code))
		copy[action] = codes
	return copy


static func _owner_of(bindings: Dictionary, code: int) -> String:
	for action: Variant in bindings:
		if (bindings[action] as Array).has(code):
			return String(action)
	return ""


static func _place(codes: Array, index: int, code: int) -> void:
	if index < codes.size():
		codes[index] = code
	else:
		codes.append(code)


static func _changed(source: BindingPreset, bindings: Dictionary, message: String) -> Change:
	var preset := BindingPreset.from_bindings(source.device_kind, bindings, source.deadzone, source.sensitivity)
	if preset == null:
		return _refused("That change would leave the controls incomplete.")
	var change := Change.new()
	change.ok = true
	change.changed = true
	change.preset = preset
	change.message = message
	return change


static func _unchanged(source: BindingPreset, message: String) -> Change:
	var change := Change.new()
	change.ok = true
	change.preset = source
	change.message = message
	return change


static func _refused(message: String) -> Change:
	var change := Change.new()
	change.message = message
	return change
