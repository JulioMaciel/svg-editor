extends "res://tests/framework/test_case.gd"
## ShapeGrow: the first shape given (the picked target) grows over the shapes linked to it -- through shared vertex ids or
## through vertices at the same position (twins) -- exactly and in place, see .claude/docs/TOPOLOGY_OPS.md
## "Grow".

const KEEP := false
const DELETE := true

## One vertex per cell position, shared by every shape that names it.
var _at: Dictionary[Vector2, int] = {}


func before_test() -> void:
	_at.clear()


func _v(doc: AssetDocument, p: Vector2) -> int:
	if not _at.has(p):
		_at[p] = doc.vertices.add(p)
	return _at[p]


## A face through `pts` on `layer`, reusing the vertex (and edge) already at a shared position.
func _face(doc: AssetDocument, layer: int, pts: PackedVector2Array) -> int:
	var ids := PackedInt32Array()
	for p in pts:
		ids.append(_v(doc, p))
	for i in ids.size():
		TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.BROWN)


## A face through `pts` on its OWN vertices and edges: a neighbour at the same positions is a twin of it
## (a flush Subtract neighbour, a Split's other half), never linked by id.
func _twin_face(doc: AssetDocument, layer: int, pts: PackedVector2Array) -> int:
	var ids := PackedInt32Array()
	for p in pts:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.BROWN)


func _twin_square(doc: AssetDocument, layer: int, x0: float, y0: float = 0.0, s: float = 4.0) -> int:
	return _twin_face(doc, layer, PackedVector2Array([Vector2(x0, y0), Vector2(x0 + s, y0), Vector2(x0 + s, y0 + s),
		Vector2(x0, y0 + s)]))


## The vertex of `fid` at `p`, or -1.
func _at_pos(doc: AssetDocument, fid: int, p: Vector2) -> int:
	for v in doc.faces.get_face(fid).loop:
		if doc.vertices.get_pos(v) == p:
			return v
	return -1


func _square(doc: AssetDocument, layer: int, x0: float, y0: float = 0.0, s: float = 4.0) -> int:
	return _face(doc, layer, PackedVector2Array([Vector2(x0, y0), Vector2(x0 + s, y0), Vector2(x0 + s, y0 + s),
		Vector2(x0, y0 + s)]))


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


func _refusal(doc: AssetDocument, fids: Array[int], delete_others: bool = KEEP) -> String:
	return ShapeGrow.plan(doc, fids, delete_others)["refusal"]


func _grow(doc: AssetDocument, fids: Array[int], delete_others: bool) -> int:
	var p := ShapeGrow.plan(doc, fids, delete_others)
	assert_eq(p["refusal"], "")
	return ShapeGrow.apply(doc, p)


func test_two_squares_sharing_a_side_keep_mode_leaves_the_other() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	doc.faces.get_face(a).name = "Body"
	var b_loop := doc.faces.get_face(b).loop.duplicate()
	var p := ShapeGrow.plan(doc, [a, b], KEEP)
	assert_eq(p["refusal"], "")
	assert_eq(int(p["seams"]), 1)
	assert_eq(ShapeGrow.apply(doc, p), a)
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
	assert_eq(_grow(doc, [a, b], DELETE), a)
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
	var p := ShapeGrow.plan(doc, [a, c, b], DELETE)
	assert_eq(p["refusal"], "")
	assert_eq(int(p["seams"]), 2)
	assert_eq(ShapeGrow.apply(doc, p), a)
	assert_eq(doc.faces.ids(), [a] as Array[int])
	assert_eq(_positions(doc, a), [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(12, 0), Vector2(12, 4),
		Vector2(8, 4), Vector2(4, 4), Vector2(0, 4)] as Array[Vector2])
	assert_true(absf(_area(doc, a) - 48.0) < 1e-4)


func test_the_first_pick_is_the_one_that_grows() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	assert_eq(_grow(doc, [b, a], KEEP), b)
	assert_true(absf(_area(doc, b) - 32.0) < 1e-4)
	assert_true(absf(_area(doc, a) - 16.0) < 1e-4, "the other is untouched")


## A 3x3 grid picked from its middle: the keeper has no side on the outline, but it still takes it.
func test_a_keeper_wholly_inside_the_others_takes_the_outline() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var grid: Array[int] = []
	for row in 3:
		for col in 3:
			grid.append(_square(doc, layer, col * 4.0, row * 4.0))
	var fids: Array[int] = [grid[4]]
	for k in grid.size():
		if k != 4:
			fids.append(grid[k])
	assert_eq(_grow(doc, fids, DELETE), grid[4])
	assert_eq(doc.faces.ids(), [grid[4]] as Array[int])
	assert_eq(doc.faces.get_face(grid[4]).loop.size(), 12)
	assert_true(absf(_area(doc, grid[4]) - 144.0) < 1e-4)


## A seam of two sides: its middle vertex is inside the union, so delete mode removes it.
func test_a_multi_side_seam_drops_its_inner_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _face(doc, layer, PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 2), Vector2(4, 4), Vector2(0, 4)]))
	var b := _face(doc, layer, PackedVector2Array([Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4), Vector2(4, 2)]))
	var p := ShapeGrow.plan(doc, [a, b], DELETE)
	assert_eq(int(p["seams"]), 2)
	ShapeGrow.apply(doc, p)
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
	assert_eq(_grow(doc, [a, b], DELETE), a)
	assert_true(doc.edges.get_edge(outer).is_curved(), "a kept side keeps its curve")
	assert_true(absf(_area(doc, a) - want) < 1e-3, "the union covers exactly both")


func test_a_shape_wound_the_other_way_still_joins() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _face(doc, layer, PackedVector2Array([Vector2(4, 0), Vector2(4, 4), Vector2(8, 4), Vector2(8, 0)]))
	assert_eq(_grow(doc, [a, b], DELETE), a)
	assert_eq(_positions(doc, a), [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4),
		Vector2(0, 4)] as Array[Vector2], "walked the way the keeper winds")


func test_delete_mode_moves_the_outline_onto_the_keepers_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, other, 4.0)
	_grow(doc, [a, b], DELETE)
	var loop := doc.faces.get_face(a).loop
	for i in loop.size():
		var eid := doc.edges.find_between(loop[i], loop[(i + 1) % loop.size()])
		assert_eq(doc.edges.get_edge(eid).layer, layer)


## Keep mode leaves the others owning their sides, so the keeper's outline would live on their layer.
func test_keep_mode_refuses_shapes_on_another_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, other, 4.0)
	assert_contains(_refusal(doc, [a, b], KEEP), "another layer")
	assert_eq(_refusal(doc, [a, b], DELETE), "")


func test_refuses_shapes_that_share_no_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	var c := _square(doc, layer, 20.0)
	assert_contains(_refusal(doc, [a, c]), "shares no vertex")
	assert_contains(_refusal(doc, [a, b, c]), "f%d" % c, "names the unlinked one")


func test_refuses_shapes_touching_only_at_a_corner() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0, 4.0)
	assert_contains(_refusal(doc, [a, b]), "pinch")


## Four strips framing a 4x4 hole: their union is a ring, so the grown shape carries the gap as a hole ring.
func test_a_union_around_a_gap_makes_a_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var top := _face(doc, layer, PackedVector2Array([Vector2(0, 0), Vector2(12, 0), Vector2(12, 4), Vector2(8, 4), Vector2(4, 4), Vector2(0, 4)]))
	var right := _face(doc, layer, PackedVector2Array([Vector2(8, 4), Vector2(12, 4), Vector2(12, 8), Vector2(8, 8)]))
	var bottom := _face(doc, layer, PackedVector2Array([Vector2(0, 8), Vector2(4, 8), Vector2(8, 8), Vector2(12, 8), Vector2(12, 12), Vector2(0, 12)]))
	var left := _face(doc, layer, PackedVector2Array([Vector2(0, 4), Vector2(4, 4), Vector2(4, 8), Vector2(0, 8)]))
	assert_eq(_refusal(doc, [top, right, bottom]), "", "three of them leave no gap")
	var p := ShapeGrow.plan(doc, [top, right, bottom, left], DELETE)
	assert_eq(p["refusal"], "")
	var verts := doc.vertices.size()
	assert_eq(ShapeGrow.apply(doc, p), top)
	var f := doc.faces.get_face(top)
	assert_eq(f.holes.size(), 1)
	var got: Array[Vector2] = []
	for v in f.holes[0]:
		got.append(doc.vertices.get_pos(v))
	got.sort()
	assert_eq(got, [Vector2(4, 4), Vector2(4, 8), Vector2(8, 4), Vector2(8, 8)] as Array[Vector2])
	assert_eq(doc.vertices.size(), verts, "nothing minted")
	assert_eq(doc.faces.size(), 1)
	var poly := FaceBoundarySampler.face_polygon(doc, f)
	var hole := FaceBoundarySampler.hole_polygons(doc, f)
	assert_true(absf(RegionBool.net_area(RegionBool.make(poly, hole)) - 128.0) < 1e-4, "144 - the 4x4 gap")
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A 10x10 donut at x0 (hole inset 3) on shared vertices, so a neighbour at the same positions is linked by id.
func _donut(doc: AssetDocument, layer: int, x0: float, size: float = 10.0, inset: float = 3.0) -> int:
	var fid := _square(doc, layer, x0, 0.0, size)
	var hole := PackedInt32Array()
	for p: Vector2 in [Vector2(x0 + inset, inset), Vector2(x0 + size - inset, inset),
			Vector2(x0 + size - inset, size - inset), Vector2(x0 + inset, size - inset)]:
		hole.append(_v(doc, p))
	for i in hole.size():
		TopologyOps.connect_vertices(doc, hole[i], hole[(i + 1) % hole.size()], layer)
	var holes: Array[PackedInt32Array] = [hole]
	doc.faces.set_holes(fid, holes)
	return fid


func test_a_holed_keeper_grows_over_a_neighbour_and_keeps_its_hole_ring() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var d := _donut(doc, layer, 0.0)
	var hole := doc.faces.get_face(d).holes[0].duplicate()
	var b := _square(doc, layer, 10.0, 0.0, 10.0)
	assert_eq(_grow(doc, [d, b], DELETE), d)
	var f := doc.faces.get_face(d)
	assert_eq(f.holes.size(), 1)
	assert_eq(f.holes[0], hole, "the very same ring")
	assert_eq(f.loop.size(), 6)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_a_shape_filling_the_hole_closes_it() -> void:
	for mode in [KEEP, DELETE]:
		_at.clear()
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var d := _donut(doc, layer, 0.0)
		var filler := _face(doc, layer, PackedVector2Array([Vector2(3, 3), Vector2(7, 3), Vector2(7, 7), Vector2(3, 7)]))
		assert_eq(_grow(doc, [d, filler], mode), d)
		var f := doc.faces.get_face(d)
		assert_false(f.has_holes(), "the filler covers the gap")
		assert_eq(doc.faces.size(), 1 if mode == DELETE else 2)
		assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))
		assert_true(absf(_area(doc, d) - 100.0) < 1e-4)


func test_a_shape_inside_the_hole_that_shares_nothing_is_unlinked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var d := _donut(doc, layer, 0.0)
	var island := _square(doc, layer, 4.0, 4.0, 2.0)
	assert_contains(_refusal(doc, [d, island]), "shares no vertex")


## Overlap is measured on the SOLID parts: a shape in another's hole overlaps nothing, one over its ring does.
func test_overlap_reads_the_solid_of_a_holed_piece() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
	var hole := PackedVector2Array([Vector2(3, 3), Vector2(7, 3), Vector2(7, 7), Vector2(3, 7)])
	var inside := PackedVector2Array([Vector2(4, 4), Vector2(6, 4), Vector2(6, 6), Vector2(4, 6)])
	var across := PackedVector2Array([Vector2(5, 5), Vector2(9, 5), Vector2(9, 9), Vector2(5, 9)])
	var polys: Array[PackedVector2Array] = [ring, inside, across]
	var holes: Array[Array] = [[hole], [], []]
	assert_eq(ShapeGrow._overlap(polys, holes, 0, 1), 0.0, "wholly in the hole")
	assert_true(absf(ShapeGrow._overlap(polys, holes, 0, 2) - (16.0 - 4.0)) < 1e-3, "16 minus the 2x2 over the hole")


func test_delete_mode_moves_an_absorbed_holes_edges_onto_the_keepers_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var a := _square(doc, layer, 0.0, 0.0, 10.0)
	var d := _donut(doc, other, 10.0)
	var hole := doc.faces.get_face(d).holes[0].duplicate()
	assert_eq(_grow(doc, [a, d], DELETE), a)
	var f := doc.faces.get_face(a)
	assert_eq(f.holes.size(), 1)
	assert_eq(f.holes[0], hole)
	for i in hole.size():
		var eid := doc.edges.find_between(hole[i], hole[(i + 1) % hole.size()])
		assert_eq(doc.edges.get_edge(eid).layer, layer)


func test_refuses_overlapping_shapes_and_a_second_grow() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var inside := _face(doc, layer, PackedVector2Array([Vector2(4, 0), Vector2(4, 4), Vector2(2, 2)]))
	assert_contains(_refusal(doc, [a, inside]), "overlap")
	var b := _square(doc, layer, 4.0)
	_grow(doc, [a, b], KEEP)
	assert_contains(_refusal(doc, [a, b]), "overlap", "already grown over")


## Review regression: B shares A's seam but also reaches into A elsewhere. No side repeats and the
## union's area always equals the sum, so only a real overlap test catches it.
func test_refuses_shapes_that_share_a_seam_but_overlap_elsewhere() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _face(doc, layer, PackedVector2Array([Vector2(4, 0), Vector2(8, 0), Vector2(8, 6), Vector2(2, 6),
		Vector2(2, 3), Vector2(4, 4)]))
	var before := doc.to_json()
	assert_contains(_refusal(doc, [a, b], DELETE), "overlap")
	assert_eq(doc.to_json(), before)


## Deleting the others takes the seam edges; a Line along one would lose its edge and its curve.
func test_delete_mode_refuses_a_line_along_a_seam() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	var b := _square(doc, layer, 4.0)
	doc.lines.add(PackedInt32Array([_at[Vector2(4, 0)], _at[Vector2(4, 4)]]), layer)
	assert_contains(_refusal(doc, [a, b], DELETE), "Line")
	assert_eq(_refusal(doc, [a, b], KEEP), "", "keep mode leaves the seam where it is")


func test_refuses_components_and_locked_layers() -> void:
	for flavour: String in ["master", "instance", "locked"]:
		_at.clear()
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var a := _square(doc, layer, 0.0)
		var b := _square(doc, layer, 4.0)
		var c := _face(doc, layer, PackedVector2Array([Vector2(20, 0), Vector2(21, 0), Vector2(21, 1)]))
		var fa := doc.faces.get_face(a)
		match flavour:

			"master": fa.component_master = true
			"instance": fa.instance_of = c
			"locked": doc.layers.set_locked(layer, true)
		assert_ne(_refusal(doc, [a, b]), "", flavour)


func test_refusals_change_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0)
	_square(doc, layer, 4.0)
	var far := _square(doc, layer, 20.0)
	var before := doc.to_json()
	for fids: Array[int] in [[] as Array[int], [a] as Array[int], [a, far] as Array[int], [a, 999] as Array[int]]:
		var p := ShapeGrow.plan(doc, fids, DELETE)
		assert_ne(p["refusal"], "", str(fids))
		assert_eq(ShapeGrow.apply(doc, p), -1)
	assert_eq(doc.to_json(), before)
	assert_ne(ShapeGrow.plan(null, [a], KEEP)["refusal"], "")


# --- twins: shapes that meet by POSITION, each on its own vertices (a flush Subtract neighbour) -------------

func test_twin_squares_grow_by_position_in_keep_mode() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	var a1 := _at_pos(doc, a, Vector2(4, 0))
	var a2 := _at_pos(doc, a, Vector2(4, 4))
	var b_loop := doc.faces.get_face(b).loop.duplicate()
	var b_seam := doc.edges.find_between(_at_pos(doc, b, Vector2(4, 4)), _at_pos(doc, b, Vector2(4, 0)))
	var p := ShapeGrow.plan(doc, [a, b], KEEP)
	assert_eq(p["refusal"], "")
	assert_eq(int(p["seams"]), 1)
	assert_eq((p["mint"] as Array).size(), 2, "the two sides leaving the seam are copied onto the keeper's corners")
	assert_eq(ShapeGrow.apply(doc, p), a)
	assert_eq(_positions(doc, a), [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4),
		Vector2(0, 4)] as Array[Vector2])
	assert_true(doc.faces.get_face(a).loop.has(a1) and doc.faces.get_face(a).loop.has(a2), "its own corners")
	assert_true(absf(_area(doc, a) - 32.0) < 1e-4)
	assert_eq(doc.faces.get_face(b).loop, b_loop, "the other is untouched")
	assert_eq(doc.edges.find_between(_at_pos(doc, b, Vector2(4, 4)), _at_pos(doc, b, Vector2(4, 0))), b_seam,
		"and still owns its seam edge")
	assert_eq(doc.edges.find_between(a1, a2), -1, "the keeper's own seam edge went: nothing owns it")
	var orphans := OrphanScan.scan(doc)
	assert_empty(orphans["edges"])
	assert_empty(orphans["vertices"])
	assert_eq(doc.vertices.size(), 8, "no vertex minted")
	assert_eq(doc.edges.size(), 9, "8, less the keeper's seam edge, plus the two copies")


func test_twin_squares_delete_mode_leaves_only_the_grown_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	assert_eq(_grow(doc, [a, b], DELETE), a)
	assert_eq(doc.faces.ids(), [a] as Array[int])
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)
	var orphans := OrphanScan.scan(doc)
	assert_empty(orphans["edges"])
	assert_empty(orphans["vertices"])
	assert_true(absf(_area(doc, a) - 32.0) < 1e-4)
	var loop := doc.faces.get_face(a).loop
	for i in loop.size():
		assert_ne(doc.edges.find_between(loop[i], loop[(i + 1) % loop.size()]), -1, "every side has its edge")


func test_twin_chain_grows_the_first_over_all_of_it() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	var c := _twin_square(doc, layer, 8.0)
	var p := ShapeGrow.plan(doc, [a, c, b], DELETE)
	assert_eq(p["refusal"], "")
	assert_eq(int(p["seams"]), 2)
	assert_eq(ShapeGrow.apply(doc, p), a)
	assert_eq(doc.faces.ids(), [a] as Array[int])
	assert_eq(_positions(doc, a), [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(12, 0), Vector2(12, 4),
		Vector2(8, 4), Vector2(4, 4), Vector2(0, 4)] as Array[Vector2])
	var orphans := OrphanScan.scan(doc)
	assert_empty(orphans["edges"])
	assert_empty(orphans["vertices"])


## A twin seam of several sides: the vertices inside the run are dropped from the keeper, with their edges.
func test_a_multi_side_twin_seam_drops_its_inner_vertices() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_face(doc, layer, PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 2), Vector2(4, 4), Vector2(0, 4)]))
	var b := _twin_face(doc, layer, PackedVector2Array([Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4), Vector2(4, 2)]))
	var mid := _at_pos(doc, a, Vector2(4, 2))
	var p := ShapeGrow.plan(doc, [a, b], KEEP)
	assert_eq(int(p["seams"]), 2)
	ShapeGrow.apply(doc, p)
	assert_false(doc.faces.get_face(a).loop.has(mid))
	assert_false(doc.vertices.has(mid), "the keeper's middle seam vertex went with its edges")
	assert_true(doc.vertices.has(_at_pos(doc, b, Vector2(4, 2))), "the other keeps its own")
	assert_true(absf(_area(doc, a) - 32.0) < 1e-4)
	var orphans := OrphanScan.scan(doc)
	assert_empty(orphans["edges"])
	assert_empty(orphans["vertices"])


## The twin seam is one shared cubic (each shape walks it the other way), a side leaving it is a cubic
## too: the union covers exactly both and the copied side keeps its curve.
func test_twin_curves_are_kept_a_curved_seam_joins_and_a_curved_side_is_copied() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	var a1 := _at_pos(doc, a, Vector2(4, 0))
	var a2 := _at_pos(doc, a, Vector2(4, 4))
	var b0 := _at_pos(doc, b, Vector2(4, 0))
	var b1 := _at_pos(doc, b, Vector2(8, 0))
	var b3 := _at_pos(doc, b, Vector2(4, 4))
	var a_seam := doc.edges.get_edge(doc.edges.find_between(a1, a2))  # stored a1 -> a2
	a_seam.curve = EdgeData.CurveKind.CUBIC
	a_seam.cp1 = Vector2(1, 1)
	a_seam.cp2 = Vector2(1, -1)
	var b_seam := doc.edges.get_edge(doc.edges.find_between(b3, b0))  # stored b3 -> b0, the other way
	b_seam.curve = EdgeData.CurveKind.CUBIC
	b_seam.cp1 = Vector2(1, -1)
	b_seam.cp2 = Vector2(1, 1)
	var top := doc.edges.get_edge(doc.edges.find_between(b0, b1))  # stored b0 -> b1
	top.curve = EdgeData.CurveKind.CUBIC
	top.cp1 = Vector2(1, -1)
	top.cp2 = Vector2(-1, -1)
	var want := _area(doc, a) + _area(doc, b)
	assert_eq(_grow(doc, [a, b], DELETE), a)
	var copy := doc.edges.get_edge(doc.edges.find_between(a1, b1))
	assert_not_null(copy, "the side leaving the seam runs between the keeper's corner and the other's")
	assert_eq(copy.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(copy.cp1, Vector2(1, -1))
	assert_eq(copy.cp2, Vector2(-1, -1))
	assert_true(absf(_area(doc, a) - want) < 1e-3, "the union covers exactly both")


## Same two corners but two different curves between them: that is a gap or an overlap, not a seam.
func test_twin_sides_over_different_curves_are_not_a_seam() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	var bow := doc.edges.get_edge(doc.edges.find_between(_at_pos(doc, a, Vector2(4, 0)), _at_pos(doc, a, Vector2(4, 4))))
	bow.curve = EdgeData.CurveKind.CUBIC
	bow.cp1 = Vector2(1, 1)
	bow.cp2 = Vector2(1, -1)
	var before := doc.to_json()
	assert_contains(_refusal(doc, [a, b], DELETE), "different curves")
	assert_contains(_refusal(doc, [a, b], KEEP), "different curves")
	assert_eq(doc.to_json(), before)


func test_twin_shapes_that_only_touch_at_a_corner_pinch() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0, 4.0)
	assert_contains(_refusal(doc, [a, b]), "pinch")


func test_twin_shapes_apart_are_still_unlinked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	var c := _twin_square(doc, layer, 20.0)
	assert_contains(_refusal(doc, [a, c]), "shares no vertex")
	assert_contains(_refusal(doc, [a, b, c]), "f%d" % c)


## A twin that reaches into its neighbour is still an overlap, however many corners they share.
func test_twin_shapes_that_share_a_seam_but_overlap_elsewhere_are_refused() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_face(doc, layer, PackedVector2Array([Vector2(4, 0), Vector2(8, 0), Vector2(8, 6), Vector2(2, 6),
		Vector2(2, 3), Vector2(4, 4)]))
	var before := doc.to_json()
	assert_contains(_refusal(doc, [a, b], DELETE), "overlap")
	assert_eq(doc.to_json(), before)


## Subtract leaves its cutter and the cut shape flush on twin vertices (exact junctions, each on its own
## id); Grow joins them back into one shape that covers exactly both, whichever was picked first.
func test_grow_joins_what_a_subtract_left_flush() -> void:
	for cutter_first: bool in [false, true]:
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)  # 4x4
		var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)  # 2x2 on its top edge
		var res := ShapeSubtract.apply(doc, ShapeSubtract.plan(doc, cutter, [target], 0.1))
		var cut: int = (res["faces"] as Array)[0]
		assert_eq(doc.faces.size(), 2)
		var fids: Array[int] = [cut, cutter]
		if cutter_first:
			fids = [cutter, cut]
		var p := ShapeGrow.plan(doc, fids, DELETE)
		assert_eq(p["refusal"], "", "cutter first: %s" % cutter_first)
		assert_eq(int(p["seams"]), 3, "the notch's three sides")
		var keep := ShapeGrow.apply(doc, p)
		assert_eq(doc.faces.ids(), [keep] as Array[int])
		assert_true(absf(_area(doc, keep) - 18.0) < 1e-3, "16 + 4 - the 2 they shared")
		var orphans := OrphanScan.scan(doc)
		assert_empty(orphans["edges"])
		assert_empty(orphans["vertices"])


func test_an_edge_already_joining_the_corners_refuses_the_copy() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	doc.edges.add(_at_pos(doc, a, Vector2(4, 0)), _at_pos(doc, b, Vector2(8, 0)), layer)
	var before := doc.to_json()
	assert_contains(_refusal(doc, [a, b], KEEP), "already joins")
	assert_eq(doc.to_json(), before)


## Two vertices of ONE shape at one position can't be told apart once positions stand for vertices.
func test_a_shape_touching_itself_is_refused() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var spike := _twin_face(doc, layer, PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 0),
		Vector2(-4, 4)]))
	var b := _twin_square(doc, layer, 4.0)
	assert_contains(_refusal(doc, [spike, b]), "touches itself")


## Deleting the others takes their twin seam edge and the original side the keeper now runs over by copy;
## a Line on either would be gapped. The keeper's own seam edge stays, and a Line may keep it.
func test_lines_on_twin_edges_in_delete_mode() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	var b0 := _at_pos(doc, b, Vector2(4, 0))
	var b3 := _at_pos(doc, b, Vector2(4, 4))
	var line := doc.lines.add(PackedInt32Array([b3, b0]), layer)  # the other's seam edge
	assert_contains(_refusal(doc, [a, b], DELETE), "Line")
	assert_eq(_refusal(doc, [a, b], KEEP), "", "keep mode leaves the other's edges alone")
	doc.lines.remove(line)
	line = doc.lines.add(PackedInt32Array([b0, _at_pos(doc, b, Vector2(8, 0))]), layer)  # the side that gets copied
	assert_contains(_refusal(doc, [a, b], DELETE), "Line")
	doc.lines.remove(line)
	var a1 := _at_pos(doc, a, Vector2(4, 0))
	var a2 := _at_pos(doc, a, Vector2(4, 4))
	doc.lines.add(PackedInt32Array([a1, a2]), layer)  # the keeper's own seam edge
	assert_eq(_refusal(doc, [a, b], DELETE), "")
	_grow(doc, [a, b], DELETE)
	assert_ne(doc.edges.find_between(a1, a2), -1, "the Line keeps its edge")
	assert_eq(doc.faces.ids(), [a] as Array[int])


func test_keep_mode_leaves_a_line_on_the_keepers_twin_seam_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _twin_square(doc, layer, 0.0)
	var b := _twin_square(doc, layer, 4.0)
	var a1 := _at_pos(doc, a, Vector2(4, 0))
	var a2 := _at_pos(doc, a, Vector2(4, 4))
	doc.lines.add(PackedInt32Array([a1, a2]), layer)
	_grow(doc, [a, b], KEEP)
	assert_ne(doc.edges.find_between(a1, a2), -1, "the Line still owns the keeper's old seam edge")
	var orphans := OrphanScan.scan(doc)
	assert_empty(orphans["edges"])
	assert_empty(orphans["vertices"])


# --- compounds: a shape with parts counts whole (the pick lands on one outline of it) ----------------------

## A 4x4 compound: the primary [0] over x0..x0+2, its part [1] over x0+2..x0+4, on their own vertices (a Split's halves).
func _compound(doc: AssetDocument, layer: int, x0: float) -> Array[int]:
	var a := _twin_face(doc, layer, PackedVector2Array([Vector2(x0, 0), Vector2(x0 + 2, 0), Vector2(x0 + 2, 4),
		Vector2(x0, 4)]))
	var b := _twin_face(doc, layer, PackedVector2Array([Vector2(x0 + 2, 0), Vector2(x0 + 4, 0), Vector2(x0 + 4, 4),
		Vector2(x0 + 2, 4)]))
	doc.faces.get_face(b).part_of = a
	return [a, b]


func test_a_compound_keeper_absorbs_its_parts_and_grows_over_a_neighbour_of_a_part() -> void:
	for delete: bool in [KEEP, DELETE]:
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var c := _compound(doc, layer, 0.0)
		var n := _twin_square(doc, layer, 4.0)  # touches the PART only
		var p := ShapeGrow.plan(doc, [c[0], n] as Array[int], delete)
		assert_eq(p["refusal"], "", "delete=%s" % delete)
		assert_eq(p["others"], [n] as Array[int], "others are shapes")
		assert_eq(ShapeGrow.apply(doc, p), c[0])
		assert_false(doc.faces.has(c[1]), "the keeper's own part is absorbed in both modes")
		assert_empty(TopologyOps.find_parts(doc, c[0]))
		assert_eq(doc.faces.has(n), not delete, "the neighbour stays only in keep mode")
		assert_true(absf(_area(doc, c[0]) - 32.0) < 1e-4)
		var orphans := OrphanScan.scan(doc)
		assert_empty(orphans["edges"])
		assert_empty(orphans["vertices"])


func test_a_part_given_as_the_target_stands_for_its_primary() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c := _compound(doc, layer, 0.0)
	var n := _twin_square(doc, layer, 4.0)
	var p := ShapeGrow.plan(doc, [c[1], n, c[0]] as Array[int], KEEP)
	assert_eq(p["refusal"], "")
	assert_eq(p["keep"], c[0])
	assert_eq(p["others"], [n] as Array[int], "the primary is not its own other")


func test_a_compound_among_the_others_stays_or_goes_whole() -> void:
	for delete: bool in [KEEP, DELETE]:
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var k := _twin_square(doc, layer, 0.0)
		var c := _compound(doc, layer, 4.0)
		assert_eq(_grow(doc, [k, c[0]] as Array[int], delete), k)
		assert_true(absf(_area(doc, k) - 32.0) < 1e-4, "delete=%s" % delete)
		assert_eq(doc.faces.has(c[0]), not delete)
		assert_eq(doc.faces.has(c[1]), not delete)


func test_an_unlinked_compound_is_named_by_its_primary() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var k := _twin_square(doc, layer, 0.0)
	var c := _compound(doc, layer, 40.0)
	assert_eq(_refusal(doc, [k, c[1]] as Array[int]),
		"f%d shares no vertex or position with the other selected shapes" % c[0])


func test_a_line_along_an_absorbed_part_seam_refuses_even_in_keep_mode() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c := _compound(doc, layer, 0.0)
	var n := _twin_square(doc, layer, 4.0)
	var b1 := _at_pos(doc, c[1], Vector2(4, 0))
	var b2 := _at_pos(doc, c[1], Vector2(4, 4))
	doc.lines.add(PackedInt32Array([b1, b2]), layer)
	assert_contains(_refusal(doc, [c[0], n] as Array[int], KEEP), "Line")
