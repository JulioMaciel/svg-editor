extends SceneTree
## Perf check for FaceOutline against every grid asset of the REAL store -- the cost of an outline on every face of
## an asset, MITER (the plain Clipper call, the baseline) against ROUND (its arcs refined, `FaceOutline._detail`).
## The outlines are stamped in memory only; nothing is written.
##
##   Godot_v4.7.1-stable_win64.exe --headless --path . --script res://tools/bench_outline.gd
##   ... -- --width 0.25   (outline width in cells, default 0.25)
##   ... -- --min 5        (only assets whose ROUND bake takes at least this many ms are listed)
##
## Per asset: the bake entry (`AtlasBoundarySampler.build`, what an atlas export pays) and the canvas entry
## (`FaceOutline.resolve` over each face's own boundary ring, what a redraw pays on a cache miss), each for MITER and
## ROUND, plus the band vertex counts. Acceptance (2026-10-06): ROUND <= 1.5x MITER, MITER unchanged.


func _stamp(doc: AssetDocument, width: float, join: int) -> void:
	for fid in doc.faces.ids():
		doc.faces.set_outline(fid, width, Color.BLACK, FaceData.OutlineAlign.OUTSIDE, join)


func _bake_ms(doc: AssetDocument) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var built := AtlasBoundarySampler.build(doc)
	return {"ms": float(Time.get_ticks_usec() - t0) / 1000.0, "polygons": (built["polygons"] as Array).size()}


func _canvas_ms(doc: AssetDocument, width: float, join: int) -> Dictionary:
	var rings: Array[PackedVector2Array] = []
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.loop.size() >= 3:
			rings.append(FaceBoundarySampler.face_polygon(doc, f))
	var points := 0
	var t0 := Time.get_ticks_usec()
	for ring in rings:
		var res := FaceOutline.resolve(ring, width, FaceData.OutlineAlign.OUTSIDE, join)
		for outer: PackedVector2Array in (res["outers"] as Array):
			points += outer.size()
	return {"ms": float(Time.get_ticks_usec() - t0) / 1000.0, "points": points}


func _initialize() -> void:
	DebugLog.sandbox("user://bench_logs")  # never write into the live _logs/
	var args := OS.get_cmdline_user_args()
	var width := 0.25
	var min_ms := 0.0
	var at := args.find("--width")
	if at != -1 and at + 1 < args.size():
		width = float(args[at + 1])
	at = args.find("--min")
	if at != -1 and at + 1 < args.size():
		min_ms = float(args[at + 1])
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store failed to parse")
		quit(1)
		return
	print("width %s cells, OUTSIDE" % width)
	print("%-24s | %5s | %9s %9s %5s | %9s %9s %5s | %9s %9s" % ["asset", "faces", "bake MITER", "bake ROUND", "x",
		"cnv MITER", "cnv ROUND", "x", "pts MITER", "pts ROUND"])
	var total_m := 0.0
	var total_r := 0.0
	for key in store.all_keys():
		var doc := store.materialize(key)
		if doc == null or doc.is_svg() or doc.faces.size() == 0:
			continue
		_stamp(doc, width, FaceData.OutlineJoin.MITER)
		var bake_m := _bake_ms(doc)
		var cnv_m := _canvas_ms(doc, width, FaceData.OutlineJoin.MITER)
		_stamp(doc, width, FaceData.OutlineJoin.ROUND)
		var bake_r := _bake_ms(doc)
		var cnv_r := _canvas_ms(doc, width, FaceData.OutlineJoin.ROUND)
		total_m += float(bake_m["ms"]) + float(cnv_m["ms"])
		total_r += float(bake_r["ms"]) + float(cnv_r["ms"])
		if float(bake_r["ms"]) < min_ms:
			continue
		print("%-24s | %5d | %9.1f %9.1f %5.2f | %9.1f %9.1f %5.2f | %9d %9d" % [key.left(24), doc.faces.size(),
			bake_m["ms"], bake_r["ms"], float(bake_r["ms"]) / maxf(float(bake_m["ms"]), 0.001),
			cnv_m["ms"], cnv_r["ms"], float(cnv_r["ms"]) / maxf(float(cnv_m["ms"]), 0.001),
			cnv_m["points"], cnv_r["points"]])
	print("total  MITER %.1f ms   ROUND %.1f ms   x%.2f" % [total_m, total_r, total_r / maxf(total_m, 0.001)])
	quit(0)
