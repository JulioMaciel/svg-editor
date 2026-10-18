extends SceneTree
## Mirror Shape timing on the REAL store (.claude/docs/MIRROR.md): for every asset, the hover
## preview (`ShapeMirror.preview` -- clone + mirror + ghost, what one popup hover costs) and the
## commit (`ShapeMirror.mirror`) for two targets: the biggest single shape, and the whole asset (the
## Layer-mode worst case). Prints the slowest assets last.
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/bench_mirror.gd


func _initialize() -> void:
	DebugLog.sandbox("user://bench_logs")  # never write into the live _logs/
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		print("store failed to parse")
		quit(1)
		return
	var rows: Array[Array] = []
	for key in store.all_keys():
		var doc := store.materialize(key)
		if doc == null or doc.faces.size() == 0:
			continue
		var whole := ScaleOps.whole_document_target(doc)
		var biggest := _biggest_shape(doc)
		var shape := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, biggest)
		var t_shape := _time_preview(doc, shape)
		var t_whole := _time_preview(doc, whole)
		var t0 := Time.get_ticks_usec()
		var res := ShapeMirror.mirror(doc, whole, TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
		var t_commit := float(Time.get_ticks_usec() - t0) / 1000.0
		rows.append([t_whole, key, doc.faces.size(), t_shape, t_commit, res])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for r in rows:
		var res: Dictionary = r[5]
		print("%-40s faces=%5d  shape preview %7.1f ms  whole preview %8.1f ms  whole commit %8.1f ms  (%s, spliced %d paired %d copied %d removed %d complex %d)" % [
			r[1], r[2], r[3], r[0], r[4], res["refusal"] if not String(res["refusal"]).is_empty() else "ok",
			res["spliced"], res["paired"], res["copied"], res["removed"], res["skipped_complex"]])
	quit(0)


func _biggest_shape(doc: AssetDocument) -> int:
	var best := -1
	var best_n := -1
	for fid in doc.faces.ids():
		var n := doc.faces.get_face(fid).loop.size()
		if n > best_n:
			best_n = n
			best = fid
	return best


func _time_preview(doc: AssetDocument, target: Dictionary) -> float:
	var t0 := Time.get_ticks_usec()
	ShapeMirror.preview(doc, target, TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
	return float(Time.get_ticks_usec() - t0) / 1000.0
