extends Node
## The drivers and their liveries: every driver has a unique id and number,
## a four-colour livery and a known helmet pattern; there are as many
## liveries as drivers; every portrait is square and has mipmaps; every
## car builds in every driver's colours inside the triangle budget; and a
## full field is the session's driver plus the other drivers, with no two
## entrants alike.


func run(_args: PackedStringArray) -> int:
	var failures := 0
	var n := DriverLibrary.count()
	failures += _expect(n >= 1, "there is at least one driver")
	failures += _expect(DriverLibrary.liveries().size() == n, "there are as many liveries as drivers (%d)" % n)
	var ids := {}
	var numbers := {}
	for i in n:
		var d := DriverLibrary.get_driver(i)
		var id := String(d.get("id", ""))
		failures += _expect(id != "" and not ids.has(id), "driver %d has a unique id (%s)" % [i, id])
		ids[id] = true
		var number := int(d.get("number", 0))
		failures += _expect(number >= 1 and number <= 99 and not numbers.has(number), "driver %s has a unique race number (%d)" % [id, number])
		numbers[number] = true
		failures += _expect(String(d.get("name", "")) != "" and DriverLibrary.short_name(i) != "", "driver %s has a name" % id)
		var livery: Array = d.get("livery", [])
		var colours := livery.size() == 4
		for c in livery:
			colours = colours and c is Color
		failures += _expect(colours, "driver %s has a four-colour livery" % id)
		failures += _expect(String(d.get("helmet", "")) in DriverLibrary.HELMET_STYLES, "driver %s has a known helmet pattern (%s)" % [id, d.get("helmet", "")])
		failures += _expect(DriverLibrary.index_of(id) == i and DriverLibrary.livery(i) == livery and DriverLibrary.get_driver(i) == d,
			"driver %s is found by id at index %d" % [id, i])
	failures += _expect(DriverLibrary.index_of("no such driver") == 0, "an unknown driver id falls back to the first driver")

	# Portraits, where there are any: square, big enough for the large
	# view, and imported with mipmaps.
	for i in n:
		var tex := DriverLibrary.portrait(i)
		if tex == null:
			continue
		var img := tex.get_image()
		failures += _expect(img != null and img.get_width() == img.get_height() and img.get_width() >= 240 and img.has_mipmaps(),
			"the portrait of %s is square, at least 240 pixels and has mipmaps" % DriverLibrary.get_driver(i).id)

	# Every car in every driver's colours, number and helmet.
	var worst := 0
	var worst_id := ""
	var over := 0
	for id: String in CarLibrary.ids():
		var model := CarLibrary.get_spec(id).model
		for i in n:
			var mesh := CarModel.build_body(model, DriverLibrary.livery(i), int(DriverLibrary.get_driver(i).number), DriverLibrary.helmet(i)).commit()
			var tris := _triangles(mesh)
			if tris > worst:
				worst = tris
				worst_id = id
			if tris > MAX_TRIANGLES:
				over += 1
				print("FAIL: %s in the colours of %s has %d triangles" % [id, DriverLibrary.get_driver(i).id, tris])
	failures += _expect(over == 0, "every car in every driver's colours stays within %d triangles (largest: %s, %d)" % [MAX_TRIANGLES, worst_id, worst])

	# Every helmet pattern draws its accent on an open car, whatever the
	# roster uses. The shell is drawn in any case; the pattern adds one
	# accent box, ten triangles (a box has no bottom face).
	var open_model := CarLibrary.get_spec("needlefish").model
	var plain := _triangles(CarModel.build_body(open_model, DriverLibrary.livery(0), 1).commit())
	for style: String in DriverLibrary.HELMET_STYLES:
		var helmet := {"base": Color.WHITE, "accent": Color.BLACK, "trim": Color.RED, "style": style}
		var extra := _triangles(CarModel.build_body(open_model, DriverLibrary.livery(0), 1, helmet).commit()) - plain
		failures += _expect(extra == 10, "the %s helmet pattern draws its accent (%d triangles)" % [style, extra])

	# A full field: the session's driver, then the other drivers in order,
	# and factory colours for the rivals the roster cannot cover.
	Game.session = {"mode": "circuit", "track": "palm_bay", "car": "tempest", "driver": DriverLibrary.ids()[0],
		"manual": false, "laps": 3, "difficulty": 1, "opponents": 7}
	var world := RaceWorld.new()
	world.attract = true
	add_child(world)
	var seen := {}
	var field_ok := world.entrants.size() == 8
	var with_driver := 0
	var rival := 0
	for e in world.entrants:
		var want := 0
		if not e.is_player:
			want = DriverLibrary.rival_for(0, rival)
			rival += 1
		if e.driver != want or (e.driver >= 0 and seen.has(e.driver)):
			field_ok = false
		if e.driver >= 0:
			seen[e.driver] = true
			with_driver += 1
	failures += _expect(field_ok and with_driver == mini(8, n),
		"a full field is the session's driver and the others, no two alike (%d of %d entrants have a driver)" % [with_driver, world.entrants.size()])
	world.queue_free()
	return failures


const MAX_TRIANGLES := 1800


func _expect(ok: bool, what: String) -> int:
	print(("ok: " if ok else "FAIL: ") + what)
	return 0 if ok else 1


func _triangles(mesh: ArrayMesh) -> int:
	var n := 0
	for s in mesh.get_surface_count():
		n += mesh.surface_get_array_len(s) / 3
	return n
