extends SceneTree
## Perf check for ShapeSimplify.plan -- the reducer runs on EVERY debounced slider tick over EVERY
## selected face, so its cost against loop size decides whether dragging the Strength slider is
## smooth or a freeze. AnchorReduce's evidence array grows by concatenation as anchors fold together,
## and _max_deviation is O(|evidence| x DENSE_STEPS) per ladder rung, so the shape of this curve is
## the thing to watch: super-linear growth means MAX_ANCHORS is letting through loops that hang.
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
	print("  n |  strength |   plan ms |   after | ms per anchor")
	for n: int in [64, 128, 256, 512, 1024, 2000]:
		for strength: float in [30.0, 60.0]:
			var doc := AssetDocument.new()
			var layer := doc.layers.order()[0]
			# Radius grows with n so the per-side length stays comparable to a real over-anchored
			# import rather than collapsing to sub-tolerance noise.
			var fid := _circle(doc, layer, 2.0 * float(n) / TAU, n)
			var t0 := Time.get_ticks_usec()
			var p := ShapeSimplify.plan(doc, [fid] as Array[int], strength)
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			print("%4d | %9.0f | %9.1f | %7d | %.4f" % [
				n, strength, ms, int(p["after"]), ms / float(n)])
	quit(0)
