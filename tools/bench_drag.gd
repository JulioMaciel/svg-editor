extends SceneTree
## Perf regression check for the live-drag hot path (see CLAUDE.md "The per-frame draw path must stay
## linear"). For every asset in the REAL store, times the model-side work that one mouse-motion event
## costs while dragging -- run it before and after anything touching the draw or resync path:
##   pair    -- ToolContext.emit_live_change()'s Shape Instance / layer Instance resync
##   bounds  -- TopologyQueries.boundary_edge_ids over every face (CanvasView._draw_faces_and_edges)
##   points  -- edges.find_between per loop side over every face (ViewCurveSampler.ring_points)
##   owning  -- TopologyQueries.face_owning_edge once (EditTool._shape_edges_for, per motion event)
##   vlock   -- ShapeComponentOps.instance_locked_vertices once (CanvasView._draw_vertices)
##
## `model-fps` is the ceiling this work alone imposes, before any actual drawing. As of the 2026-09
## indexing pass the worst real asset sits at ~1.7ms/frame; it was ~21.6ms (single-digit real FPS)
## when find_between and the vertex-lock predicates were still linear scans.
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/bench_drag.gd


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
		if doc == null:
			continue
		var reps := 20

		var t0 := Time.get_ticks_usec()
		for i in reps:
			ShapeComponentOps.resync_shape_instances(doc)
			ComponentOps.resync_instances(doc)
		var pair := float(Time.get_ticks_usec() - t0) / float(reps)

		t0 = Time.get_ticks_usec()
		for i in reps:
			for fid in doc.faces.ids():
				TopologyQueries.boundary_edge_ids(doc, fid)
		var bounds := float(Time.get_ticks_usec() - t0) / float(reps)

		t0 = Time.get_ticks_usec()
		for i in reps:
			for fid in doc.faces.ids():
				var f := doc.faces.get_face(fid)
				var n := f.loop.size()
				for j in n:
					doc.edges.find_between(int(f.loop[j]), int(f.loop[(j + 1) % n]))
		var points := float(Time.get_ticks_usec() - t0) / float(reps)

		var any_edge: int = doc.edges.ids()[0] if doc.edges.size() > 0 else -1
		t0 = Time.get_ticks_usec()
		for i in reps:
			TopologyQueries.face_owning_edge(doc, any_edge)
		var owning := float(Time.get_ticks_usec() - t0) / float(reps)

		t0 = Time.get_ticks_usec()
		for i in reps:
			var locked := ShapeComponentOps.instance_locked_vertices(doc)
			for vid in doc.vertices.ids():
				var _hit := locked.has(vid)
		var vlock := float(Time.get_ticks_usec() - t0) / float(reps)

		var total: float = pair + bounds + points + owning + vlock
		rows.append({
			"key": key, "v": doc.vertices.size(), "e": doc.edges.size(), "f": doc.faces.size(),
			"pair": pair, "bounds": bounds, "points": points, "owning": owning,
			"vlock": vlock, "total": total,
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["total"] > b["total"])
	print("asset                    v    e    f |     pair   bounds   points   owning    vlock |  per-frame  model-fps")
	for r in rows:
		var ms: float = r["total"] / 1000.0
		print("%-22s %4d %4d %4d | %8.0f %8.0f %8.0f %8.0f %8.0f | %7.2f ms %8.0f" % [
			r["key"], r["v"], r["e"], r["f"],
			r["pair"], r["bounds"], r["points"], r["owning"], r["vlock"], ms,
			(1000.0 / ms) if ms > 0.0 else 0.0])
	quit(0)
