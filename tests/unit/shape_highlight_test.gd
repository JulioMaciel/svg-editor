extends "res://tests/framework/test_case.gd"
## ShapeHighlight: which Layers-panel shape rows the canvas selection lights. The rule is that a vertex or edge
## lights its owners only when it was picked on its own -- one that belongs to a shape selected whole (or to a
## selected Line) never lights a neighbour that merely touches it. See .claude/docs/LAYERS_PANEL.md "Row highlight".

## One vertex per cell position, shared by every shape that names it (like shapes meeting at a corner or a side).
var _at: Dictionary[Vector2, int] = {}


func before_test() -> void:
	_at.clear()


func _v(doc: AssetDocument, p: Vector2) -> int:
	if not _at.has(p):
		_at[p] = doc.vertices.add(p)
	return _at[p]


## A face through `pts`, reusing the vertex (and edge) already at a shared position.
func _face(doc: AssetDocument, layer: int, pts: PackedVector2Array) -> int:
	var ids := PackedInt32Array()
	for p in pts:
		ids.append(_v(doc, p))
	for i in ids.size():
		TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.BROWN)


func _square(doc: AssetDocument, layer: int, x0: float, y0: float, s: float = 4.0) -> int:
	return _face(doc, layer, PackedVector2Array([Vector2(x0, y0), Vector2(x0 + s, y0), Vector2(x0 + s, y0 + s),
		Vector2(x0, y0 + s)]))


func _id_set(ids: PackedInt32Array) -> Dictionary:
	var out: Dictionary = {}
	for id in ids:
		out[id] = true
	return out


## Seed ids of the rows `faces`/`edges`/`verts`/`lines` light, ascending.
func _lit(doc: AssetDocument, layer: int, faces: PackedInt32Array, edges: PackedInt32Array, verts: PackedInt32Array,
		lines: PackedInt32Array = PackedInt32Array()) -> Array[int]:
	var highlight := ShapeHighlight.new(doc, _id_set(faces), _id_set(edges), _id_set(verts), _id_set(lines))
	var out: Array[int] = []
	for shape in TopologyQueries.layer_shapes(doc, layer):
		if highlight.lights(shape):
			out.append(int(shape["seed_id"]))
	out.sort()
	return out


## The rows lit after a Layers-panel click on shape `fid` in Edit mode `mode` -- the selection PanelSelection
## makes for that click, fed straight to ShapeHighlight.
func _lit_after_click(doc: AssetDocument, layer: int, fid: int, mode: int) -> Array[int]:
	var r := PanelSelection.resolve(doc, [{"seed_id": fid}], mode)
	return _lit(doc, layer, r["faces"], r["edges"], r["vertices"], r["lines"])


func test_nothing_selected_lights_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square(doc, layer, 0.0, 0.0)
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array(), PackedInt32Array()), [])


# --- A row click lights exactly the clicked row, in every Edit mode ---------------------------------


## Regression (2026-10-02): clicking Shape 1 in the Layers panel also lit Shapes 4 and 5, which merely touched
## it at one corner each -- the click selects every vertex and edge of Shape 1, and each of them "owned" the
## neighbour's row. The selection itself held only Shape 1.
func test_a_row_click_does_not_light_a_neighbour_touching_one_corner() -> void:
	for mode: int in [EditTool.Mode.SHAPE, EditTool.Mode.VERTEX, EditTool.Mode.EDGE, EditTool.Mode.CURVE, EditTool.Mode.FACE]:
		var doc := AssetDocument.new()
		_at.clear()
		var layer := doc.layers.order()[0]
		var a := _square(doc, layer, 0.0, 0.0)
		var b := _square(doc, layer, 4.0, 4.0)  # shares ONE vertex, (4,4), with a
		assert_eq(_lit_after_click(doc, layer, a, mode), [a], "mode %d" % mode)
		assert_eq(_lit_after_click(doc, layer, b, mode), [b], "mode %d, the other way round" % mode)


func test_a_row_click_does_not_light_a_flush_neighbour_sharing_a_side() -> void:
	for mode: int in [EditTool.Mode.SHAPE, EditTool.Mode.VERTEX, EditTool.Mode.EDGE, EditTool.Mode.FACE]:
		var doc := AssetDocument.new()
		_at.clear()
		var layer := doc.layers.order()[0]
		var a := _square(doc, layer, 0.0, 0.0)
		_square(doc, layer, 4.0, 0.0)  # shares the side (4,0)-(4,4): one edge, two vertices
		assert_eq(_lit_after_click(doc, layer, a, mode), [a], "mode %d" % mode)


func test_two_shapes_selected_whole_both_light() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	var b := _square(doc, layer, 4.0, 4.0)
	var c := _square(doc, layer, 20.0, 20.0)
	var rows := [{"seed_id": a}, {"seed_id": b}]
	var r := PanelSelection.resolve(doc, rows, EditTool.Mode.SHAPE)
	assert_eq(_lit(doc, layer, r["faces"], r["edges"], r["vertices"]), [a, b])
	assert_false(_lit(doc, layer, r["faces"], r["edges"], r["vertices"]).has(c))


## A Shape-mode canvas click floods every linked shape in (TopologyQueries.connected_component), so the selection
## really does hold the neighbour's face -- and its row lights for that reason.
func test_a_neighbour_whose_face_is_selected_lights() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	var b := _square(doc, layer, 4.0, 4.0)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, a)
	var lit := _lit(doc, layer, PackedInt32Array(comp["faces"]), PackedInt32Array(comp["edges"]),
		PackedInt32Array(comp["vertices"]))
	assert_eq(lit, [a, b])


# --- A vertex or edge picked on its own still lights its owners -------------------------------------


func test_a_lone_vertex_on_a_shared_corner_lights_every_owner() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	var b := _square(doc, layer, 4.0, 4.0)
	_square(doc, layer, 20.0, 20.0)
	var corner := PackedInt32Array([_at[Vector2(4, 4)]])
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array(), corner), [a, b])


func test_a_lone_edge_on_a_shared_side_lights_both_owners() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	var b := _square(doc, layer, 4.0, 0.0)
	var side := PackedInt32Array([doc.edges.find_between(_at[Vector2(4, 0)], _at[Vector2(4, 4)])])
	assert_eq(_lit(doc, layer, PackedInt32Array(), side, PackedInt32Array()), [a, b])


## Some of a shape's vertices -- not all -- is a pick of its own: each selected vertex lights whoever uses it.
func test_a_partial_vertex_selection_lights_the_owners_of_each_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	var b := _square(doc, layer, 4.0, 4.0)
	var far := PackedInt32Array([_at[Vector2(0, 0)], _at[Vector2(4, 0)]])  # two corners of a, not the shared one
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array(), far), [a])
	var with_shared := PackedInt32Array([_at[Vector2(0, 0)], _at[Vector2(4, 0)], _at[Vector2(4, 4)]])
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array(), with_shared), [a, b])


## A vertex box select that happens to take in every vertex of a shape holds it whole, with no face selected.
func test_every_vertex_of_a_shape_holds_it_whole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	_square(doc, layer, 4.0, 4.0)
	var all_of_a := doc.faces.get_face(a).loop
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array(), all_of_a), [a])


## The trap in "a shape held whole explains its vertices": a shape whose every vertex is shared with a neighbour
## that is held whole must still light itself, since all of ITS vertices are selected too.
func test_a_shape_all_of_whose_vertices_are_shared_still_lights_itself() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var n1 := _square(doc, layer, -4.0, -4.0)  # touches the triangle at (0,0)
	var n2 := _square(doc, layer, 2.0, -4.0)  # touches it at (2,0)
	var n3 := _square(doc, layer, -4.0, 2.0)  # touches it at (0,2)
	var tri := _face(doc, layer, PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(0, 2)]))
	var verts := PackedInt32Array()
	for fid in [n1, n2, n3, tri]:
		verts.append_array(doc.faces.get_face(fid).loop)
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array(), verts), [n1, n2, n3, tri])


# --- Compounds and Lines ----------------------------------------------------------------------------


## Every outline of a compound (COMPOUND_SHAPES.md) lights its one row: a selected PART lights the primary's.
func test_a_selected_compound_part_lights_the_primary_row() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var primary := _square(doc, layer, 0.0, 0.0)
	var part := _square(doc, layer, 4.0, 0.0)
	doc.faces.get_face(part).part_of = primary
	var other := _square(doc, layer, 20.0, 20.0)
	var lit := _lit(doc, layer, PackedInt32Array([part]), PackedInt32Array(), PackedInt32Array())
	assert_eq(lit, [primary])
	assert_false(lit.has(other))


## A neighbour touching a compound's PART is not lit by a row click on the compound either.
func test_a_compound_row_click_does_not_light_a_neighbour_touching_a_part() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var primary := _square(doc, layer, 0.0, 0.0)
	var part := _square(doc, layer, 4.0, 0.0)
	doc.faces.get_face(part).part_of = primary
	var neighbour := _square(doc, layer, 8.0, 4.0)  # touches the part at (8,4)
	assert_eq(_lit_after_click(doc, layer, primary, EditTool.Mode.SHAPE), [primary])
	assert_false(_lit_after_click(doc, layer, primary, EditTool.Mode.VERTEX).has(neighbour))


## A Line row click selects the Line and every vertex and edge of its chain; a shape the chain only touches
## must not light for them -- but the touched vertex picked on its own still does.
func test_a_selected_line_does_not_light_a_shape_it_only_touches() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	var corner := _at[Vector2(4, 4)]
	var tip := doc.vertices.add(Vector2(8, 8))
	TopologyOps.connect_vertices(doc, corner, tip, layer)
	var line := doc.lines.add(PackedInt32Array([corner, tip]), layer)
	var r := PanelSelection.resolve(doc, [{"line_id": line}], EditTool.Mode.SHAPE)
	assert_eq(_lit(doc, layer, r["faces"], r["edges"], r["vertices"], r["lines"]), [])
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array(), PackedInt32Array([corner])), [a])


## A Line drawn along a shape's side reuses its edge (connect_vertices): selecting the Line selects that edge too.
func test_a_selected_line_along_a_shapes_side_does_not_light_the_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _square(doc, layer, 0.0, 0.0)
	var left := _at[Vector2(0, 0)]
	var right := _at[Vector2(4, 0)]
	var line := doc.lines.add(PackedInt32Array([left, right]), layer)
	var r := PanelSelection.resolve(doc, [{"line_id": line}], EditTool.Mode.SHAPE)
	assert_has(r["edges"], doc.edges.find_between(left, right))  # the shape's own top edge is selected...
	assert_eq(_lit(doc, layer, r["faces"], r["edges"], r["vertices"], r["lines"]), [])  # ...and lights nothing
	assert_eq(_lit(doc, layer, PackedInt32Array(), PackedInt32Array([doc.edges.find_between(left, right)]),
		PackedInt32Array()), [a])


func test_a_vertex_on_a_hole_ring_lights_its_shape_and_a_whole_face_selection_does_too() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var d := preload("res://tests/framework/holes_fixture.gd").donut(doc, layer, Vector2i(0, 0), 10, 3)
	var shape := {"seed_id": int(d["face"]), "member_ids": [int(d["face"])], "edge_ids": TopologyQueries.boundary_edge_ids(doc, int(d["face"]))}
	var hole_v: int = (d["hole"] as PackedInt32Array)[0]
	var lone := ShapeHighlight.new(doc, {}, {}, {hole_v: true}, {})
	assert_true(lone.lights(shape))
	var every: Dictionary = {}
	for ring in doc.faces.get_face(int(d["face"])).rings():
		for v in ring:
			every[int(v)] = true
	var some := every.duplicate()
	some.erase(hole_v)  # all but one hole corner: the outline is NOT covered whole
	assert_true(ShapeHighlight.new(doc, {}, {}, every, {}).lights(shape))
	assert_true(ShapeHighlight.new(doc, {}, {}, some, {}).lights(shape))  # each remaining vertex is picked on its own
