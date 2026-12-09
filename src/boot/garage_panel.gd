class_name GaragePanel
extends VBoxContainer
## Focused player-facing Garage controls. Profile I/O remains in MainMenu.

signal mutation_requested(category: int, level: int)
signal paint_requested(paint_index: int)

const Loadout := preload("res://src/progression/loadout.gd")
const Livery := preload("res://src/presentation/car_livery.gd")

var _heading: Label
var _summary: Label
var _status: Label
var _category_labels: Dictionary = {}
var _buy_buttons: Dictionary = {}
var _equip_buttons: Dictionary = {}
var _paint_buttons: Array[Button] = []


func _init() -> void:
	name = "Garage"
	add_theme_constant_override("separation", 4)
	_heading = _label("Garage", 24)
	_summary = _label("", 20)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.custom_minimum_size.x = 640
	_status = _label("", 20)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 640
	for category in [Loadout.Category.ENGINE, Loadout.Category.TIRES, Loadout.Category.CHASSIS]:
		_build_category(category)
	_build_paint()


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	add_child(label)
	return label


func _build_category(category: int) -> void:
	var category_name: String = Loadout.CATEGORY_NAMES[category]
	var row := HBoxContainer.new()
	row.name = category_name.capitalize()
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	var label := Label.new()
	label.custom_minimum_size.x = 300
	label.add_theme_font_size_override("font_size", 20)
	row.add_child(label)
	_category_labels[category] = label
	var buy := Button.new()
	buy.add_theme_font_size_override("font_size", 22)
	buy.focus_mode = Control.FOCUS_ALL
	buy.pressed.connect(func() -> void: mutation_requested.emit(category, -1))
	row.add_child(buy)
	_buy_buttons[category] = buy
	_equip_buttons[category] = []
	for level in range(Loadout.MAX_LEVEL + 1):
		var equip := Button.new()
		equip.add_theme_font_size_override("font_size", 22)
		equip.text = "Equip %d" % level
		equip.focus_mode = Control.FOCUS_ALL
		equip.toggle_mode = true
		equip.pressed.connect(func() -> void: mutation_requested.emit(category, level))
		row.add_child(equip)
		_equip_buttons[category].append(equip)


func _build_paint() -> void:
	var row := HBoxContainer.new()
	row.name = "Paint"
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	var label := Label.new()
	label.text = "Free paint"
	label.custom_minimum_size.x = 300
	label.add_theme_font_size_override("font_size", 20)
	row.add_child(label)
	for index in Loadout.PAINT_COUNT:
		var button := Button.new()
		button.add_theme_font_size_override("font_size", 22)
		button.text = str(index + 1)
		button.focus_mode = Control.FOCUS_ALL
		button.toggle_mode = true
		button.pressed.connect(func() -> void: paint_requested.emit(index))
		row.add_child(button)
		_paint_buttons.append(button)


func refresh(profile: Dictionary, car_id: String, display_name: String, writable: bool) -> void:
	_heading.text = "Garage: " + display_name
	var resolved := Loadout.resolve(profile, car_id, Loadout.Context.SHOWROOM)
	if not resolved.ok:
		_status.text = "Garage unavailable: " + resolved.message
		return
	var entry: Dictionary = profile["upgrades"][car_id]
	var equipped: Dictionary = entry["equipped"]
	var purchased: Dictionary = entry["purchased"]
	var effects: Dictionary = resolved.effects
	var engine: Dictionary = effects["engine"]
	var tires: Dictionary = effects["tires"]
	_summary.text = "Engine %d: acceleration x%.2f, top speed x%.3f\nTires %d: grip damping x%.2f, drift exit /%.2f" % [
		int(equipped["engine"]), float(engine["acceleration_multiplier"]),
		float(engine["top_speed_cap_multiplier"]), int(equipped["tires"]),
		float(tires["grip_lateral_damping_multiplier"]), float(tires["drift_exit_blend_seconds_divisor"]),
	]
	for category in [Loadout.Category.ENGINE, Loadout.Category.TIRES, Loadout.Category.CHASSIS]:
		var category_name: String = Loadout.CATEGORY_NAMES[category]
		var pending: bool = category == Loadout.Category.CHASSIS
		_category_labels[category].text = "%s %d (owned %d)%s" % [
			category_name.capitalize(), int(equipped[category_name]), int(purchased[category_name]),
			" - pending" if pending else "",
		]
		var buy: Button = _buy_buttons[category]
		var next_level := int(purchased[category_name]) + 1
		buy.disabled = pending or not writable or next_level > Loadout.MAX_LEVEL
		buy.text = "Max owned" if next_level > Loadout.MAX_LEVEL else "Buy %d: %d cr" % [next_level, Loadout.PRICE_BY_LEVEL[next_level]]
		if pending:
			buy.text = "Physics pending"
		for level in Loadout.MAX_LEVEL + 1:
			var equip: Button = _equip_buttons[category][level]
			var is_equipped := int(equipped[category_name]) == level
			equip.text = "Equipped %d" % level if is_equipped else "Equip %d" % level
			equip.set_pressed_no_signal(is_equipped)
			equip.disabled = not writable or level > int(purchased[category_name]) or (pending and level > 0)
	var paints: Array = Livery.PAINTS.get(car_id, [])
	for index in _paint_buttons.size():
		var button := _paint_buttons[index]
		button.set_pressed_no_signal(index == int(entry["paint_index"]))
		button.disabled = not writable
		button.text = str(paints[index].get("name", index)).capitalize() if index < paints.size() else str(index + 1)
		button.icon = _paint_swatch(Color.html(str(paints[index]["hex"]))) if index < paints.size() else null


func _paint_swatch(color: Color) -> ImageTexture:
	var swatch := Image.create_empty(16, 12, false, Image.FORMAT_RGBA8)
	swatch.fill(Color(0.043, 0.063, 0.114))
	swatch.fill_rect(Rect2i(1, 1, 14, 10), color)
	return ImageTexture.create_from_image(swatch)


func focus_first() -> void:
	for category: int in _buy_buttons:
		var buttons: Array = [_buy_buttons[category]]
		buttons.append_array(_equip_buttons[category])
		for button: Button in buttons:
			if not button.disabled:
				button.grab_focus()
				return


func set_status(text: String) -> void:
	_status.text = text
