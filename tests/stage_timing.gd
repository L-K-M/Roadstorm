extends Node
## Times stage layout, path, geometry and upload for every stage.


func run(_args: PackedStringArray) -> int:
	var start := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, 10.0, 0.0))
	for lv in StageGenerator.LEVELS:
		for i in lv + 1:
			var t0 := Time.get_ticks_usec()
			var def := StageGenerator.make(lv, i, 0 if lv == 0 else -1, start)
			var t1 := Time.get_ticks_usec()
			var path := StageGenerator.make_path(def, start)
			var t2 := Time.get_ticks_usec()
			var b := TrackBuilder.new()
			b.generate(path, StageGenerator.stage_theme(lv, i), {"seed": 1, "landmarks": def.landmarks, "start_line": false, "base_level": 0.0})
			var t3 := Time.get_ticks_usec()
			var root := b.begin_instantiate()
			var worst := 0
			while true:
				var u0 := Time.get_ticks_usec()
				var done := b.instantiate_next(root, 6)
				worst = maxi(worst, Time.get_ticks_usec() - u0)
				if done:
					break
			var t4 := Time.get_ticks_usec()
			print("%d,%d %-16s len %5.0f m  make %4.1f ms  path %5.1f ms  generate %6.1f ms  upload %5.1f ms (worst slice %4.1f ms)" % [
				lv, i, def.name, path.length, (t1 - t0) / 1000.0, (t2 - t1) / 1000.0, (t3 - t2) / 1000.0, (t4 - t3) / 1000.0, worst / 1000.0])
			root.free()
	return 0
