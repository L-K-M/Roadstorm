extends Node
## Clicks through the front end with the mouse: the title screen, the car
## page (swatches, gearbox, arrows, choose), and the course and Coast Run
## pages, which share one difficulty setting and hide what a time trial
## does not use.


func run(_args: PackedStringArray) -> int:
	var fe := FrontEnd.new()
	add_child(fe)
	await _frames(3)
	var failures := 0

	_click(fe._draw.get_global_rect().get_center())
	await _frames(1)
	failures += _expect(fe.page == FrontEnd.Page.MAIN, "a click on the title opens the main menu")

	fe._choose_mode("circuit")
	await _frames(2)
	var car0 := fe._car_index
	failures += _expect(fe._swatch_rects.size() >= 2, "the car page lays out colour swatches")
	if fe._swatch_rects.size() >= 2:
		_click(fe._swatch_rects[1].get_center())
		await _frames(1)
		failures += _expect(fe._livery == 1, "a click on the second swatch picks that colour")
	var manual := fe._manual
	_click(fe._gearbox_rect.get_center())
	await _frames(1)
	failures += _expect(fe._manual != manual, "a click on the gearbox line switches the gearbox")
	_click(_button(fe, ">").get_global_rect().get_center())
	await _frames(1)
	failures += _expect(fe._car_index == (car0 + 1) % fe._car_ids.size(), "the > button shows the next car")
	_click(_button(fe, "CHOOSE CAR").get_global_rect().get_center())
	await _frames(1)
	failures += _expect(fe.page == FrontEnd.Page.COURSE, "CHOOSE CAR opens the course page")
	failures += _expect(fe._laps_button.visible and fe._rivals_button.visible, "a circuit race shows laps and rivals")

	fe._difficulty = 0
	fe._rivals_button.pressed.emit()
	fe._show(FrontEnd.Page.COAST)
	await _frames(1)
	failures += _expect(fe._clock_button.text.ends_with("NORMAL"), "the Coast Run clock label follows RIVALS (%s)" % fe._clock_button.text)

	fe._mode = "time_trial"
	fe._show(FrontEnd.Page.COURSE)
	await _frames(1)
	failures += _expect(not fe._laps_button.visible and not fe._rivals_button.visible, "a time trial hides laps and rivals")

	fe.queue_free()
	await _frames(1)
	return failures


func _click(at: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		get_viewport().push_input(ev, true)


func _button(fe: FrontEnd, text: String) -> Button:
	for b in fe._pages[FrontEnd.Page.CAR].get_children():
		if b is Button and (b as Button).text == text:
			return b
	return null


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _expect(ok: bool, what: String) -> int:
	print(("ok: " if ok else "FAIL: ") + what)
	return 0 if ok else 1
