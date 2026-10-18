extends "res://tests/framework/test_case.gd"
## FillLoop (split out of topology_ops_test.gd).


func _square_edges_only(doc: AssetDocument, layer: int, o: Vector2i, s: int) -> PackedInt32Array:
	# Four edges forming a square loop (no face), corners CW from top-left. Returns the corner vids.
	var v0 := doc.vertices.add(o)
	var v1 := doc.vertices.add(o + Vector2i(s, 0))
	var v2 := doc.vertices.add(o + Vector2i(s, s))
	var v3 := doc.vertices.add(o + Vector2i(0, s))
	doc.edges.add(v0, v1, layer)
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	doc.edges.add(v3, v0, layer)
	return PackedInt32Array([v0, v1, v2, v3])


func test_enclosing_loop_finds_square() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var corners := _square_edges_only(doc, layer, Vector2i(0, 0), 4)
	var loop := FillLoop.enclosing_loop(doc, Vector2(2, 2))
	var sorted_loop := loop.duplicate()
	sorted_loop.sort()
	var sorted_corners := corners.duplicate()
	sorted_corners.sort()
	assert_eq(sorted_loop, sorted_corners)


func test_enclosing_loop_empty_when_outside() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square_edges_only(doc, layer, Vector2i(0, 0), 4)
	assert_empty(FillLoop.enclosing_loop(doc, Vector2(10, 10)))


func test_enclosing_loop_picks_minimal_of_two_adjacent() -> void:
	# Two unit squares sharing the x=4 edge; a click in the left one yields the left 4-cycle only.
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(8, 0))
	var d := doc.vertices.add(Vector2i(8, 4))
	var e := doc.vertices.add(Vector2i(4, 4))
	var f := doc.vertices.add(Vector2i(0, 4))
	doc.edges.add(a, b, layer)
	doc.edges.add(b, c, layer)
	doc.edges.add(c, d, layer)
	doc.edges.add(d, e, layer)
	doc.edges.add(e, f, layer)
	doc.edges.add(f, a, layer)
	doc.edges.add(b, e, layer)  # shared middle edge
	var loop := FillLoop.enclosing_loop(doc, Vector2(2, 2))
	assert_size(loop, 4)
	var s := loop.duplicate()
	s.sort()
	assert_eq(s, PackedInt32Array([a, b, e, f]))


func test_enclosing_loop_ignores_hidden_layer() -> void:
	# A square on a hidden layer must not be found, even if it geometrically encloses p -- matches
	# Picker.nearest_edge's own layer-visibility scoping (regression: bucket-fill used to scan every
	# edge in the document unscoped, so a click over a hidden layer's leftover shape would silently
	# fill it and add the new face onto ctx.active_layer instead).
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square_edges_only(doc, layer, Vector2i(0, 0), 4)
	doc.layers.set_visible(layer, false)
	assert_empty(FillLoop.enclosing_loop(doc, Vector2(2, 2)))


func test_enclosing_loop_ignores_locked_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square_edges_only(doc, layer, Vector2i(0, 0), 4)
	doc.layers.set_locked(layer, true)
	assert_empty(FillLoop.enclosing_loop(doc, Vector2(2, 2)))
