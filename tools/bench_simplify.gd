extends SceneTree
## Perf check for ShapeSimplify.plan -- COLD (the first call against a fresh Cache, paying the full
## CurveReduce.build()) vs WARM (a later call against the SAME Cache at a different strength, a
## CurveReduce.at() replay). Warm is what decides whether dragging the Strength slider is smooth or a
## freeze; cold is what a single geometry change costs before the cache can help at all -- also what
## FitCanvas's own one-shot whole-document plans pay every time, since they pass no cache.
##
##   Godot_v4.7.1-stable_win64.exe --headless --script tools/bench_simplify.gd


func _circle(doc: AssetDocument, layer: int, radius: float, n: int) -> int:
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(doc.vertices.add(Vector2(cos(a), sin(a)) * radius))
	for i in n:
		doc.edges.add(ids[i], ids[(i + 1) % n], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _initialize() -> void:
	DebugLog.sandbox("user://bench_logs")  # never write into the live _logs/
	print("  n | cold ms | warm60 ms | warm90 ms | after@90 | cold ms/anchor")
	for n: int in [64, 128, 256, 512, 1024, 2000]:
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		# Radius grows with n so the per-side length stays comparable to a real over-anchored
		# import rather than collapsing to sub-tolerance noise.
		var fid := _circle(doc, layer, 2.0 * float(n) / TAU, n)
		var cache := ShapeSimplify.Cache.new()

		var t0 := Time.get_ticks_usec()
		ShapeSimplify.plan(doc, [fid] as Array[int], 30.0, cache)
		var cold_ms := float(Time.get_ticks_usec() - t0) / 1000.0

		var t1 := Time.get_ticks_usec()
		ShapeSimplify.plan(doc, [fid] as Array[int], 60.0, cache)
		var warm60_ms := float(Time.get_ticks_usec() - t1) / 1000.0

		var t2 := Time.get_ticks_usec()
		var p90 := ShapeSimplify.plan(doc, [fid] as Array[int], 90.0, cache)
		var warm90_ms := float(Time.get_ticks_usec() - t2) / 1000.0

		print("%4d | %7.1f | %9.3f | %9.3f | %8d | %.4f" % [
			n, cold_ms, warm60_ms, warm90_ms, int(p90["after"]), cold_ms / float(n)])
	quit(0)
