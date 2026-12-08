class_name ControlsPanel
extends Control
## The Controls screen of the main menu's profile settings (M3.1, M6.5,
## M8.2; docs/GAME_DESIGN.md:9 and :240).
##
## It shows and remaps every BindingPreset action of the profile's keyboard
## preset and of its controller preset (ControlPresets). Select a binding,
## then press the new key or button. Esc (keyboard) or Back (controller)
## cancels, and so does a five-second wait; Esc binds only on the Pause row,
## where it is the default. A binding another action uses swaps with it
## (ControlPresets.rebind()). Restore Defaults asks for a second press.
##
## The panel never writes. Each change is a complete validated preset that
## `preset_change_requested` hands to MainMenu, which saves it through the
## profile session and calls `refresh()` with the saved or unchanged profile.
## Read-only (Guest, or a profile that is unsaved or read-only), it shows the
## bindings races use and changes nothing.
##
## Saved controls that cannot be used (ControlPresets.unusable_entries(), for
## example from tools) stop solo races and lobby seats. The panel then names
## each such entry and offers only Repair Saved Controls, which asks for a
## second press and hands MainMenu `repair_requested`: MainMenu saves
## ControlPresets.repaired(). Bindings stay disabled until the repair, and a
## read-only profile cannot repair.
##
## Navigation: the panel replaces the menu while open. Arrows, Tab, Enter and
## Space work as in every menu, and Esc closes. A controller moves with the
## D-pad or left stick (Godot's ui_* actions); A presses and B closes here,
## because the project's ui_accept has no pad binding.

signal preset_change_requested(preset: BindingPreset, summary: String)
signal close_requested
signal repair_requested

const ControlPresetsScript := preload("res://src/input/control_presets.gd")
const Labels := preload("res://src/input/binding_labels.gd")
const LISTEN_TIMEOUT_S := 5.0
const KEYBOARD := PlayerRoster.Device.DeviceKind.KEYBOARD
const GAMEPAD := PlayerRoster.Device.DeviceKind.GAMEPAD
const NOT_LISTENING := -1
const EMPTY_SLOT_TEXT := "-"
const RESTORE_TEXT := "Restore Defaults"
const RESTORE_CONFIRM_TEXT := "Confirm Restore Defaults"
const REPAIR_TEXT := "Repair Saved Controls"
const REPAIR_CONFIRM_TEXT := "Confirm Repair"
const FIXED_PAD_TEXT := "Steer: left stick. Accelerate: RT. Brake / Reverse: LT. These are fixed."
const HELP_TEXT := "Select a binding, then press the new key or button. A binding that another control uses swaps with it. Esc or Back cancels, or wait 5 seconds."

## Displayed presets, the saved state: DeviceKind -> BindingPreset.
var _presets: Dictionary = {}
var _writable := false
var _listen_kind := NOT_LISTENING
var _listen_action := ""
var _listen_slot := ControlPresetsScript.Slot.PRIMARY
var _listen_left_s := 0.0
## The kind whose Restore Defaults is armed, or NOT_LISTENING.
var _restore_armed := NOT_LISTENING
## Stored entries races refuse (ControlPresets.Lookup); empty when all work.
var _unusable: Array = []
var _repair_armed := false
var _note: Label
var _repair_button: Button
var _status: Label
var _slot_buttons: Dictionary = {}
var _clear_buttons: Dictionary = {}
var _restore_buttons: Dictionary = {}
var _close_button: Button


func _init() -> void:
	name = "Controls"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.color = Color(0.043, 0.063, 0.114)
	add_child(background)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	center.add_child(body)
	var title := Label.new()
	title.text = "Controls"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	body.add_child(title)
	_note = _wrapped_label(body, "Note")
	_repair_button = Button.new()
	_repair_button.name = "Repair"
	_repair_button.text = REPAIR_TEXT
	_repair_button.custom_minimum_size = Vector2(280, 36)
	_repair_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_repair_button.visible = false
	_repair_button.pressed.connect(_on_repair_pressed)
	body.add_child(_repair_button)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 40)
	body.add_child(columns)
	columns.add_child(_build_column(KEYBOARD))
	columns.add_child(_build_column(GAMEPAD))
	_status = _wrapped_label(body, "Status")
	var help := _wrapped_label(body, "Help")
	help.text = HELP_TEXT
	help.add_theme_font_size_override("font_size", 14)
	_close_button = Button.new()
	_close_button.name = "Close"
	_close_button.text = "Close"
	_close_button.custom_minimum_size = Vector2(200, 36)
	_close_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_close_button.pressed.connect(func() -> void: close_requested.emit())
	body.add_child(_close_button)
	for kind in [KEYBOARD, GAMEPAD]:
		_presets[kind] = BindingPreset.for_device(kind)
	_update_texts()


## Show `profile`'s presets. `writable` allows changes; `note` says where
## they are saved, or why they cannot be.
func refresh(profile: Dictionary, writable: bool, note: String) -> void:
	_end_listen()
	_restore_armed = NOT_LISTENING
	_repair_armed = false
	_writable = writable
	for kind in [KEYBOARD, GAMEPAD]:
		var found := ControlPresetsScript.for_kind(profile, kind)
		# An unusable preset shows the defaults that the repair restores.
		_presets[kind] = found.preset if found.ok else BindingPreset.for_device(kind)
	_unusable = ControlPresetsScript.unusable_entries(profile)
	if not _unusable.is_empty():
		var problems: Array[String] = []
		for entry: ControlPresetsScript.Lookup in _unusable:
			problems.append(entry.message[0].to_upper() + entry.message.substr(1) + ".")
		var action := "Press %s twice: it resets the keyboard or controller controls to the defaults shown and removes a broken entry for one controller. Nothing else changes until then." % REPAIR_TEXT
		if not _writable:
			action = "This profile cannot be changed now, so they cannot be repaired here."
		_status.text = "Races refuse these saved controls. %s %s" % [" ".join(problems), action]
	if not ControlPresetsScript.device_gamepad_keys(profile).is_empty():
		note += " A preset stored for one specific controller still applies to that controller."
	_note.text = note
	var repair_focused := _repair_button.has_focus()
	_update_texts()
	# A finished repair hides its button; focus moves on rather than vanish.
	if repair_focused and not _repair_button.visible:
		focus_first()


func set_status(text: String) -> void:
	_status.text = text


func status_text() -> String:
	return _status.text


func is_listening() -> bool:
	return _listen_kind != NOT_LISTENING


func open() -> void:
	visible = true
	focus_first()


func focus_first() -> void:
	if _repair_button.visible and not _repair_button.disabled:
		_repair_button.grab_focus()
		return
	for button: Button in _slot_buttons.values():
		if not button.disabled:
			button.grab_focus()
			return
	_close_button.grab_focus()


func slot_button(kind: PlayerRoster.Device.DeviceKind, action: String, slot: ControlPresetsScript.Slot) -> Button:
	return _slot_buttons.get(_key(kind, action, slot))


func clear_button(kind: PlayerRoster.Device.DeviceKind, action: String) -> Button:
	return _clear_buttons.get(_key(kind, action))


func restore_button(kind: PlayerRoster.Device.DeviceKind) -> Button:
	return _restore_buttons.get(kind)


func close_button() -> Button:
	return _close_button


func repair_button() -> Button:
	return _repair_button


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if is_listening():
		_listen_input(event)
		return
	if event is InputEventJoypadButton and event.pressed:
		var pad := event as InputEventJoypadButton
		if pad.button_index == JOY_BUTTON_A:
			var focus := get_viewport().gui_get_focus_owner()
			if focus is BaseButton and is_ancestor_of(focus):
				get_viewport().set_input_as_handled()
				if not (focus as BaseButton).disabled:
					(focus as BaseButton).pressed.emit()
		elif pad.button_index == JOY_BUTTON_B:
			get_viewport().set_input_as_handled()
			close_requested.emit()
	elif event is InputEventKey and event.pressed and not event.echo and _key_code(event) == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close_requested.emit()


func _process(delta: float) -> void:
	if not is_listening():
		return
	_listen_left_s -= delta
	if _listen_left_s <= 0.0:
		_cancel_listen("No key or button in %d seconds. Nothing changed." % int(LISTEN_TIMEOUT_S))


## While listening every key, pad button and click belongs to the panel.
func _listen_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed:
			get_viewport().set_input_as_handled()
			_cancel_listen("Cancelled. Nothing changed.")
		return
	if event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
		if not event.pressed or event.echo:
			return
		var code := _key_code(event)
		if _listen_kind == GAMEPAD:
			_cancel_listen("Cancelled: the Controller column takes controller buttons.")
		elif code == KEY_ESCAPE and _listen_action != "pause":
			_cancel_listen("Cancelled. Nothing changed.")
		else:
			_apply(ControlPresetsScript.rebind(_presets[_listen_kind], _listen_action, _listen_slot, code))
		return
	if event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		if not event.pressed:
			return
		var button: int = (event as InputEventJoypadButton).button_index
		if _listen_kind == KEYBOARD:
			_cancel_listen("Cancelled: the Keyboard column takes keys.")
		elif button == JOY_BUTTON_BACK:
			_cancel_listen("Cancelled. Nothing changed.")
		else:
			_apply(ControlPresetsScript.rebind(_presets[_listen_kind], _listen_action, _listen_slot, button))


func _on_slot_pressed(kind: PlayerRoster.Device.DeviceKind, action: String, slot: ControlPresetsScript.Slot) -> void:
	_restore_armed = NOT_LISTENING
	_repair_armed = false
	if not _editable():
		return
	_listen_kind = kind
	_listen_action = action
	_listen_slot = slot
	_listen_left_s = LISTEN_TIMEOUT_S
	var what := "key" if kind == KEYBOARD else "controller button"
	var cancel := "Back cancels"
	if kind == KEYBOARD:
		cancel = "Esc binds Esc here; wait 5 seconds to cancel" if action == "pause" else "Esc cancels"
	_status.text = "Press the new %s for %s (%s). %s." % [
		what, Labels.action_name(action), "primary" if slot == ControlPresetsScript.Slot.PRIMARY else "alternate", cancel]
	_update_texts()


func _on_clear_pressed(kind: PlayerRoster.Device.DeviceKind, action: String) -> void:
	_restore_armed = NOT_LISTENING
	_repair_armed = false
	if _editable():
		_apply(ControlPresetsScript.clear_alternates(_presets[kind], action))


func _on_restore_pressed(kind: PlayerRoster.Device.DeviceKind) -> void:
	_repair_armed = false
	if not _editable():
		return
	if _restore_armed != kind:
		_restore_armed = kind
		_status.text = "Press %s again to restore the default %s bindings." % [RESTORE_CONFIRM_TEXT, "keyboard" if kind == KEYBOARD else "controller"]
		_update_texts()
		return
	_restore_armed = NOT_LISTENING
	_apply(ControlPresetsScript.restore_defaults(_presets[kind]))


## The first press arms; the second asks MainMenu to save the repair.
func _on_repair_pressed() -> void:
	_restore_armed = NOT_LISTENING
	if not _writable or _unusable.is_empty():
		return
	if not _repair_armed:
		_repair_armed = true
		_status.text = "Press %s to reset the unusable saved controls listed above." % REPAIR_CONFIRM_TEXT
		_update_texts()
		return
	_repair_armed = false
	_update_texts()
	repair_requested.emit()


## Bindings change only on a writable profile whose saved controls all work.
func _editable() -> bool:
	return _writable and _unusable.is_empty()


## A refused or unchanged result only reports; a change goes to MainMenu.
func _apply(change: ControlPresetsScript.Change) -> void:
	_end_listen()
	if not change.ok:
		_status.text = "Not changed: " + change.message
	elif not change.changed:
		_status.text = change.message
	_update_texts()
	if change.ok and change.changed:
		preset_change_requested.emit(change.preset, change.message)


func _cancel_listen(message: String) -> void:
	_end_listen()
	_status.text = message
	_update_texts()


func _end_listen() -> void:
	_listen_kind = NOT_LISTENING
	_listen_action = ""
	_listen_left_s = 0.0


func _update_texts() -> void:
	for kind in [KEYBOARD, GAMEPAD]:
		var preset: BindingPreset = _presets[kind]
		for action: String in preset.bindings:
			var codes: Array = preset.bindings[action]
			for slot: int in [ControlPresetsScript.Slot.PRIMARY, ControlPresetsScript.Slot.ALTERNATE]:
				var button: Button = _slot_buttons[_key(kind, action, slot)]
				button.disabled = not _editable()
				if is_listening() and kind == _listen_kind and action == _listen_action and slot == _listen_slot:
					button.text = "Press a key" if kind == KEYBOARD else "Press a button"
				elif slot < codes.size():
					button.text = Labels.binding_label(preset, action, slot)
				else:
					button.text = EMPTY_SLOT_TEXT
			# Tools may store up to four bindings; the panel shows the extra count.
			if codes.size() > 2:
				var alternate: Button = _slot_buttons[_key(kind, action, ControlPresetsScript.Slot.ALTERNATE)]
				alternate.text += " +%d" % (codes.size() - 2)
			(_clear_buttons[_key(kind, action)] as Button).disabled = not _editable() or codes.size() <= 1
		var restore: Button = _restore_buttons[kind]
		restore.text = RESTORE_CONFIRM_TEXT if _restore_armed == kind else RESTORE_TEXT
		restore.disabled = not _editable()
	_repair_button.visible = not _unusable.is_empty()
	_repair_button.disabled = not _writable
	_repair_button.text = REPAIR_CONFIRM_TEXT if _repair_armed else REPAIR_TEXT


func _build_column(kind: PlayerRoster.Device.DeviceKind) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.name = "Keyboard" if kind == KEYBOARD else "Controller"
	column.add_theme_constant_override("separation", 4)
	var heading := Label.new()
	heading.text = column.name
	heading.add_theme_font_size_override("font_size", 18)
	column.add_child(heading)
	var actions: Array[String] = BindingPreset.KEYBOARD_ACTIONS if kind == KEYBOARD else BindingPreset.GAMEPAD_ACTIONS
	for action in actions:
		var row := HBoxContainer.new()
		row.name = action
		row.add_theme_constant_override("separation", 4)
		column.add_child(row)
		var label := Label.new()
		label.text = Labels.action_name(action)
		label.custom_minimum_size.x = 190
		row.add_child(label)
		for slot: int in [ControlPresetsScript.Slot.PRIMARY, ControlPresetsScript.Slot.ALTERNATE]:
			var button := Button.new()
			button.name = "Primary" if slot == ControlPresetsScript.Slot.PRIMARY else "Alternate"
			button.custom_minimum_size = Vector2(140, 32)
			button.pressed.connect(_on_slot_pressed.bind(kind, action, slot))
			row.add_child(button)
			_slot_buttons[_key(kind, action, slot)] = button
		var clear := Button.new()
		clear.name = "Clear"
		clear.text = "Clear"
		clear.tooltip_text = "Remove the alternate binding"
		clear.custom_minimum_size = Vector2(80, 32)
		clear.pressed.connect(_on_clear_pressed.bind(kind, action))
		row.add_child(clear)
		_clear_buttons[_key(kind, action)] = clear
	if kind == GAMEPAD:
		var fixed := Label.new()
		fixed.text = FIXED_PAD_TEXT
		fixed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fixed.custom_minimum_size.x = 460
		fixed.add_theme_font_size_override("font_size", 14)
		column.add_child(fixed)
	var restore := Button.new()
	restore.name = "RestoreDefaults"
	restore.custom_minimum_size = Vector2(260, 34)
	restore.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	restore.pressed.connect(_on_restore_pressed.bind(kind))
	column.add_child(restore)
	_restore_buttons[kind] = restore
	return column


func _wrapped_label(parent: Container, label_name: String) -> Label:
	var label := Label.new()
	label.name = label_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 1100
	parent.add_child(label)
	return label


static func _key(kind: int, action: String, slot := -1) -> String:
	return "%d/%s" % [kind, action] if slot < 0 else "%d/%s/%d" % [kind, action, slot]


static func _key_code(event: InputEventKey) -> int:
	return event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
