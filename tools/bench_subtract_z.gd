extends SceneTree
## Perf + sanity check for Subtract Z (ShapeSubtract.plan_z) against every grid asset in the REAL
## store, with the WHOLE asset selected -- the case it exists for (a converted SVG's hidden overdraw).
## A plan runs on every debounced slider tick, so its cost decides whether the panel feels live.
## Reports what it trims, what it keeps as is (a Border, a Stroke, a ring that will not rebuild
## exactly) and the vertex count after Apply on a scratch copy -- the cheapest way to see, on real
## art, what a trim would do without opening the editor. See .claude/docs/SUBTRACT.md "Subtract Z".
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script res://tools/bench_subtract_z.gd


func _initialize() -> void:
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store failed to parse")
		quit(1)
		return
	print("%-24s | %7s | %6s | %7s | %11s | %s" % ["asset", "plan ms", "faces", "trimmed", "vertices", "notes"])
	var slowest := 0.0
	for key in store.all_keys():
		var doc := store.materialize(key)
		if doc == null or doc.is_svg() or doc.faces.size() < 2:
			continue
		var all: Array[int] = []
		for fid in doc.faces.ids():
			all.append(fid)
		var t0 := Time.get_ticks_usec()
		var p := ShapeSubtract.plan_z(doc, all, ShapeSubtract.Z_DEFAULT_AREA)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		slowest = maxf(slowest, ms)
		var after := doc.vertices.size()
		if bool(p["changed"]):
			var res := AssetDocument.new()
			res.restore(doc.snapshot())
			ShapeSubtract.apply(res, p)
			after = res.vertices.size()
		var notes: Array[String] = []
		if not String(p["refusal"]).is_empty():
			notes.append(String(p["refusal"]).left(50))
		for k in ["vanished", "discarded", "kept_border", "kept_stroke", "kept_complex"]:
			if int(p.get(k, 0)) > 0:
				notes.append("%d %s" % [int(p[k]), k])
		print("%-24s | %7.1f | %6d | %7d | %5d>%-5d | %s" % [str(key).left(24), ms, doc.faces.size(),
			(p["faces"] as Array).size(), doc.vertices.size(), after, ", ".join(notes)])
	print("slowest plan %.1f ms" % slowest)
	quit(0)
