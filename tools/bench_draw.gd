extends SceneTree
## Perf regression check for the DRAW half of the live-drag hot path -- the companion to
## tools/bench_drag.gd, which measures only the model half. For every asset in the REAL store, times
## CanvasView's per-face boundary work (curve sampling + the triangulation `CanvasDraw.face_polygon`
## caches) in the three shapes a real frame takes it:
##   still   -- a redraw with nothing changed (hover, selection, a tool overlay): pure cache hits
##   bend    -- one curve handle moved, i.e. ONE face's signature changed: the drag case
##   zoom    -- a wheel notch (1.1x): every polygon re-projects, but `_quantized_unit` keeps the
##              sample counts (and so the tessellation + triangulation) valid across most notches
## Numbers are per frame; `worst-fps` is the ceiling this work alone imposes on the slowest of the
## three, before any actual drawing. As of the 2026-09 tessellation-cache pass the worst real asset
## sits under 1ms at 400 px/cell; the same frames cost ~18ms (single-digit real FPS) when every face
## re-sampled and re-triangulated from scratch on every redraw.
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/bench_draw.gd

const ZOOMS: Array[float] = [1.0, 4.0, 16.0]  # x BASE_CELL_PX (24) -> 24 / 96 / 384 screen px per cell


func _frame(canvas: CanvasView, doc: AssetDocument) -> void:
	for fid in doc.faces.ids():
		canvas.view_face_points(doc.faces.get_face(fid), fid)


## The first curved edge in the doc, the one a "bend" frame nudges -- null if the asset has none.
func _bend_target(doc: AssetDocument) -> EdgeData:
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if e.is_curved():
			return e
	return null


func _initialize() -> void:
	DebugLog.sandbox("user://bench_logs")  # never write into the live _logs/
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store failed to parse")
		quit(1)
		return
	var rows: Array[Dictionary] = []
	for key in store.all_keys():
		var doc := store.materialize(key)
		if doc == null or doc.faces.size() == 0:
			continue
		doc.curved_faces = true  # the expensive path; a doc with it off is strictly cheaper
		var canvas := CanvasView.new()
		root.add_child(canvas)
		canvas.set_document(doc)
		var bend := _bend_target(doc)
		for z in ZOOMS:
			canvas.set_zoom(z)
			_frame(canvas, doc)  # prime the cache

			var reps := 40
			var t0 := Time.get_ticks_usec()
			for i in reps:
				_frame(canvas, doc)
			var still := float(Time.get_ticks_usec() - t0) / float(reps)

			t0 = Time.get_ticks_usec()
			for i in reps:
				if bend != null:
					bend.cp1 += Vector2(0.01, 0.0)
				_frame(canvas, doc)
			var drag := float(Time.get_ticks_usec() - t0) / float(reps)

			t0 = Time.get_ticks_usec()
			var zf := z
			for i in reps:
				zf *= 1.1 if i % 2 == 0 else 1.0 / 1.1
				canvas.set_zoom(zf)
				_frame(canvas, doc)
			var zoom := float(Time.get_ticks_usec() - t0) / float(reps)

			var worst: float = maxf(still, maxf(drag, zoom)) / 1000.0
			rows.append({
				"key": key, "px": z * CanvasCamera.BASE_CELL_PX, "f": doc.faces.size(),
				"still": still, "drag": drag, "zoom": zoom, "worst": worst,
			})
		canvas.queue_free()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["worst"] > b["worst"])
	print("asset                  px/cell  f |    still     bend     zoom |  worst-fps")
	for r in rows:
		print("%-22s %7.0f %3d | %8.0f %8.0f %8.0f | %7.2f ms %6.0f" % [
			r["key"], r["px"], r["f"], r["still"], r["drag"], r["zoom"], r["worst"],
			(1000.0 / r["worst"]) if r["worst"] > 0.0 else 0.0])
	quit(0)
