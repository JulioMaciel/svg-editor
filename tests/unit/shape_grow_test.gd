extends "res://tests/framework/test_case.gd"
## ShapeGrow: the first selected shape grows over the shapes linked to it through shared vertex ids,
## exactly and in place -- see .claude/docs/TOPOLOGY_OPS.md "Grow".


## One vertex per cell position, shared by every shape that names it.
var _at: Dictionary[Vector2, int] = {}


func before_test() -> void:
	_at.clear()


func _v(doc: AssetDocument, p: Vector2) -> int:
	if not _at.has(p):
		_at[p] = doc.vertices.add(p)
	return _at[p]


## A face through `pts` on `layer`, reusing the vertex (and edge) already at a shared position.
func _face(doc: AssetDocument, layer: int, pts: Array) -> int:
	var ids := PackedInt32Array()
	for p: Vector2 in pts:
		ids.append(_v(doc, p))
	for i in ids.size():
		TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.BROWN)


func _square(doc: AssetDocument, layer: int, x0: float, y0: float = 0.0, s: float = 4.0) -> int:
	return _face(doc, layer, [Vector2(x0, y0), Vector2(x0 + s, y0), Vector2(x0 + s, y0 + s), Vector2(x0, y0 + s)])


func _positions(doc: AssetDocument, fid: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in doc.faces.get_face(fid).loop:
		out.append(doc.vertices.get_pos(v))
	return out


func _area(doc: AssetDocument, fid: int) -> float:
	return absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))))


func _curve(doc: AssetDocument, a: Vector2, b: Vector2, cp1: Vector2, cp2: Vector2) -> int:
	var eid := doc.edges.find_between(_at[a], _at[b])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = cp1
	e.cp2 = cp2
	return eid


func _grow(doc: AssetDocument, fids: Array[int], delete_others: bool) -> int:
	var p := ShapeGrow.plan(doc, fids)
	assert_eq(p["refusal"], "")
	return ShapeGrow.apply(doc, p, delete_others)


func test_two_squares_sharing_a_side_keep_mode_leaves_the_other() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	doc.faces.get_face(a).name = "Body"
	var b_loop := doc.faces.get_face(b).loop.duplicate()
	var p := ShapeGrow.plan(doc, [a, b] as Array[int])
	assert_eq(p["refusal"], "")
	assert_eq(int(p["seams"]), 1)
	assert_eq(ShapeGrow.apply(doc, p, false), a)
	assert_eq(_positions(doc, a), [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4),
		Vector2(0, 4)] as Array[Vector2])
	assert_eq(doc.faces.get_face(a).name, "Body", "the keeper keeps its identity")
	assert_true(absf(_area(doc, a) - 32.0) < 1e-4)
	assert_eq(doc.faces.size(), 2, "keep mode leaves the other shape")
	assert_eq(doc.faces.get_face(b).loop, b_loop, "untouched")
	assert_ne(doc.edges.find_between(_at[Vector2(4, 0)], _at[Vector2(4, 4)]), -1, "the other still owns the seam")
	assert_eq(doc.vertices.size(), 6, "nothing minted")


func test_delete_mode_leaves_only_the_grown_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	assert_eq(_grow(doc, [a, b] as Array[int], true), a)
	assert_eq(doc.faces.ids(), [a] as Array[int])
	assert_eq(doc.edges.find_between(_at[Vector2(4, 0)], _at[Vector2(4, 4)]), -1, "the seam is gone")
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.vertices.size(), 6)
	var orphans := OrphanScan.scan(doc)
	assert_empty(orphans["edges"])
	assert_empty(orphans["vertices"])
	assert_true(absf(_area(doc, a) - 32.0) < 1e-4)


## C touches only B, and the selection lists C before B: the first shape still takes all three.
func test_a_chain_grows_the_first_over_all_of_it() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var c := _square(doc, layer, 8.0)
	var p := ShapeGrow.plan(doc, [a, c, b] as Array[int])
	assert_eq(p["refusal"], "")
	assert_eq(int(p["seams"]), 2)
	assert_eq(ShapeGrow.apply(doc, p, true), a)
	assert_eq(doc.faces.ids(), [a] as Array[int])
	assert_eq(_positions(doc, a), [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(12, 0), Vector2(12, 4),
		Vector2(8, 4), Vector2(4, 4), Vector2(0, 4)] as Array[Vector2])
	assert_true(absf(_area(doc, a) - 48.0) < 1e-4)


func test_the_first_selected_is_the_one_that_grows() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	assert_eq(_grow(doc, [b, a] as Array[int], false), b)
	assert_true(absf(_area(doc, b) - 32.0) < 1e-4)
	assert_true(absf(_area(doc, a) - 16.0) < 1e-4, "the other is untouched")


## A seam of two sides: its middle vertex is inside the union, so delete mode removes it.
func test_a_multi_side_seam_drops_its_inner_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _face(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 2), Vector2(4, 4), Vector2(0, 4)])
	var b := _face(doc, layer, [Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4), Vector2(4, 2)])
	var p := ShapeGrow.plan(doc, [a, b] as Array[int])
	assert_eq(int(p["seams"]), 2)
	ShapeGrow.apply(doc, p, true)
	assert_eq(doc.vertices.size(), 6, "the seam's middle vertex went with it")
	assert_false(doc.faces.get_face(a).loop.has(_at[Vector2(4, 2)]))
	assert_true(absf(_area(doc, a) - 32.0) < 1e-4)


func test_curves_are_kept_and_a_curved_seam_joins_exactly() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var outer := _curve(doc, Vector2(8, 0), Vector2(8, 4), Vector2(1, 1), Vector2(1, -1))
	_curve(doc, Vector2(4, 0), Vector2(4, 4), Vector2(1, 1), Vector2(1, -1))
	var want := _area(doc, a) + _area(doc, b)
	assert_eq(_grow(doc, [a, b] as Array[int], true), a)
	assert_true(doc.edges.get_edge(outer).is_curved(), "a kept side keeps its curve")
	assert_true(absf(_area(doc, a) - want) < 1e-3, "the union covers exactly both")


func test_a_shape_wound_the_other_way_still_joins() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _face(doc, layer, [Vector2(4, 0), Vector2(4, 4), Vector2(8, 4), Vector2(8, 0)])
	assert_eq(_grow(doc, [a, b] as Array[int], true), a)
	assert_eq(_positions(doc, a), [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4),
		Vector2(0, 4)] as Array[Vector2], "walked the way the keeper winds")


func test_delete_mode_moves_the_outline_onto_the_keepers_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, other, 4.0)
	_grow(doc, [a, b] as Array[int], true)
	var loop := doc.faces.get_face(a).loop
	for i in loop.size():
		var eid := doc.edges.find_between(loop[i], loop[(i + 1) % loop.size()])
		assert_eq(doc.edges.get_edge(eid).layer, layer)


func test_refuses_shapes_that_share_no_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var c := _square(doc, layer, 20.0)
	assert_contains(ShapeGrow.plan(doc, [a, c] as Array[int])["refusal"], "shares no vertex")
	assert_contains(ShapeGrow.plan(doc, [a, b, c] as Array[int])["refusal"], "f%d" % c, "names the unlinked one")


func test_refuses_shapes_touching_only_at_a_corner() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0, 4.0)
	assert_contains(ShapeGrow.plan(doc, [a, b] as Array[int])["refusal"], "pinch")


## Four strips framing a 4x4 hole: their union is a ring, which the grid model can't hold.
func test_refuses_a_union_with_a_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var top := _face(doc, layer, [Vector2(0, 0), Vector2(12, 0), Vector2(12, 4), Vector2(8, 4), Vector2(4, 4), Vector2(0, 4)])
	var right := _face(doc, layer, [Vector2(8, 4), Vector2(12, 4), Vector2(12, 8), Vector2(8, 8)])
	var bottom := _face(doc, layer, [Vector2(0, 8), Vector2(4, 8), Vector2(8, 8), Vector2(12, 8), Vector2(12, 12), Vector2(0, 12)])
	var left := _face(doc, layer, [Vector2(0, 4), Vector2(4, 4), Vector2(4, 8), Vector2(0, 8)])
	assert_contains(ShapeGrow.plan(doc, [top, right, bottom, left] as Array[int])["refusal"], "hole")
	assert_eq(ShapeGrow.plan(doc, [top, right, bottom] as Array[int])["refusal"], "", "three of them are fine")


func test_refuses_overlapping_shapes_and_a_second_grow() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var inside := _face(doc, layer, [Vector2(4, 0), Vector2(4, 4), Vector2(2, 2)])
	assert_contains(ShapeGrow.plan(doc, [a, inside] as Array[int])["refusal"], "overlap")
	var b := _square(doc, layer, 4.0)
	_grow(doc, [a, b] as Array[int], false)
	assert_contains(ShapeGrow.plan(doc, [a, b] as Array[int])["refusal"], "overlap", "already grown over")


func test_refuses_borders_components_compounds_and_locked_layers() -> void:
	for flavour: String in ["border", "master", "instance", "part", "locked"]:
		_at.clear()
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var a := _square(doc, layer, 0.0)
		var b := _square(doc, layer, 4.0)
		var c := _face(doc, layer, [Vector2(20, 0), Vector2(21, 0), Vector2(21, 1)])
		var fa := doc.faces.get_face(a)
		match flavour:
			"border": doc.faces.get_face(c).border_of = a
			"master": fa.component_master = true
			"instance": fa.instance_of = c
			"part": fa.part_of = c
			"locked": doc.layers.set_locked(layer, true)
		assert_ne(ShapeGrow.plan(doc, [a, b] as Array[int])["refusal"], "", flavour)


func test_refusals_change_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	_square(doc, layer, 4.0)
	var far := _square(doc, layer, 20.0)
	var before := doc.to_json()
	for fids: Array[int] in [[] as Array[int], [a] as Array[int], [a, far] as Array[int]]:
		var p := ShapeGrow.plan(doc, fids)
		assert_ne(p["refusal"], "", str(fids))
		assert_eq(ShapeGrow.apply(doc, p, true), -1)
	assert_eq(doc.to_json(), before)
	assert_ne(ShapeGrow.plan(null, [a] as Array[int])["refusal"], "")
