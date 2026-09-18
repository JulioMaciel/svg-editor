extends "res://tests/framework/test_case.gd"
## Picker: priority vertex > edge > face, and NONE on empty space (pan=0, zoom=1, cell=24).
## Also: gradient axis handle hit-testing (nearest_gradient_handle, see below) — stop-marker/
## axis-line hit-testing was removed along with on-canvas stop editing (stops are edited in the
## floating GradientPanel now, not on the shape itself).


func test_picks_vertex_near_point() -> void:
	var doc := AssetDocument.new()
	var v := doc.vertices.add(Vector2i(1, 0))  # screen (24, 0)
	var hit := Picker.pick(doc, Vector2(25, 1), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(hit["id"], v)


## The optional `allow` predicate restricts candidates without changing default (unbound) behavior
## -- e.g. so a caller can prioritize an edit-scoped vertex over a geometrically closer one.
func test_pick_with_allow_predicate_skips_disallowed_vertex() -> void:
	var doc := AssetDocument.new()
	var close := doc.vertices.add(Vector2(1.0, 0.0))   # screen (24, 0) -- exactly on the query point
	var far := doc.vertices.add(Vector2(1.2, 0.0))     # screen (28.8, 0) -- still within tolerance
	var allow_only_far := func(kind: int, id: int) -> bool: return kind == SelectionModel.Kind.VERTEX and id == far
	var hit := Picker.pick(doc, Vector2(24, 0), Vector2.ZERO, 1.0, 24.0, 9.0, allow_only_far)
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(hit["id"], far)
	assert_ne(hit["id"], close)


func test_picks_edge_when_no_vertex() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))   # screen (0,0)-(96,0)
	var e := doc.edges.add(a, b, doc.layers.order()[0])
	var hit := Picker.pick(doc, Vector2(48, 2), Vector2.ZERO, 1.0, 24.0, 9.0)  # midpoint, off vertices
	assert_eq(hit["kind"], SelectionModel.Kind.EDGE)
	assert_eq(hit["id"], e)


func test_picks_face_inside() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))   # triangle screen (0,0)(96,0)(96,96)
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.GREEN)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.FACE)
	assert_eq(hit["id"], f)


## Bug: face hit-testing used the straight loop polygon unconditionally, so a curved boundary
## side's bulge (extending past the straight chord) was never pickable even with curved_faces on --
## exactly what the fill/outline actually render. Square a(0,0) b(4,0) c(4,4) d(0,4), screen cell 24;
## side a-b bowed upward (QUAD, cp1 offset (0,-3) cells off the chord midpoint) so the curve's apex
## reaches world y=-1.5 (screen -36) at x=2, well past the straight square's own top edge at y=0.
## The query point sits at world (2, -0.5) -- screen (48, -12) -- inside the curved boundary (between
## the bow and the square's far side) but outside the straight loop polygon entirely, and >9 screen
## px from the curve itself so it doesn't get claimed as an EDGE pick instead.
func test_picks_face_in_curved_boundary_bulge() -> void:
	var doc := AssetDocument.new()
	doc.curved_faces = true
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var d := doc.vertices.add(Vector2i(0, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c, d]), doc.layers.order()[0], Color.GREEN)
	var eid := doc.edges.add(a, b, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.0, -3.0)
	var hit := Picker.pick(doc, Vector2(48, -12), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.FACE)
	assert_eq(hit["id"], f)


func test_none_on_empty_space() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))
	var hit := Picker.pick(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_hidden_layer_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	doc.layers.set_visible(layer, false)
	# point inside the (now hidden) triangle but >9px from any vertex
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_hidden_shape_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	doc.faces.set_hidden(f, true)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_hidden_shape_edge_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var e := doc.edges.add(a, b, layer)
	doc.edges.set_hidden(e, true)
	var hit := Picker.pick(doc, Vector2(48, 2), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


## Bug: a vertex owned ONLY by a fully-hidden shape's own edges/faces was always pickable
## regardless (nearest_vertex had no visibility check at all, unlike nearest_edge/topmost_face) --
## so Shape mode's vertex-first flood (TopologyOps.connected_component) could select an entirely
## invisible shape just by clicking its corner. TopologyOps.set_shape_hidden hides both the face
## and its boundary edges, same as the Layers panel's eye toggle does.
func test_hidden_shape_vertex_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	TopologyOps.set_shape_hidden(doc, f, true)
	var hit := Picker.pick(doc, Vector2(0, 0), Vector2.ZERO, 1.0, 24.0, 9.0)  # exactly on vertex a
	assert_eq(hit["kind"], Picker.NONE)


## A vertex SHARED between a hidden shape and a visible one must stay pickable -- only a vertex
## owned EXCLUSIVELY by hidden/locked geometry should ever be excluded.
func test_shared_vertex_still_picked_when_one_owner_visible() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var hidden_f := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	TopologyOps.set_shape_hidden(doc, hidden_f, true)
	var d := doc.vertices.add(Vector2i(0, 4))
	doc.faces.add(PackedInt32Array([a, d, c]), layer, Color.BLUE)  # shares vertex a (and c), visible
	var hit := Picker.pick(doc, Vector2(0, 0), Vector2.ZERO, 1.0, 24.0, 9.0)  # vertex a
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(hit["id"], a)


func test_locked_layer_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	doc.layers.set_locked(layer, true)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_locked_layer_edge_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(a, b, layer)
	doc.layers.set_locked(layer, true)
	var hit := Picker.pick(doc, Vector2(48, 2), Vector2.ZERO, 1.0, 24.0, 9.0)  # edge midpoint
	assert_eq(hit["kind"], Picker.NONE)


## A "Group" is a sub-layer (see CLAUDE.md "Groups are sub-layers") -- locking it is just locking
## that sub-layer, already covered by the ordinary locked-layer check nearest_edge/topmost_face use.
func test_locked_group_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f1 := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	var d := doc.vertices.add(Vector2i(20, 0))
	var e := doc.vertices.add(Vector2i(24, 0))
	var g := doc.vertices.add(Vector2i(24, 4))
	doc.faces.add(PackedInt32Array([d, e, g]), layer, Color.BLUE)
	var sub_id := TopologyOps.create_group(doc, layer, [f1, doc.faces.ids()[1]], "")
	doc.layers.set_locked(sub_id, true)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


## A locked Group's own boundary edges are unpickable too, not just its faces -- edges have no
## standalone-shape concept anymore (every edge belongs to a face's loop), so this now groups two
## ordinary FACE shapes instead of two standalone lines.
func test_locked_group_edge_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, layer, Color.GREEN)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 2, layer, Color.BLUE)
	var sub_id := TopologyOps.create_group(doc, layer, [f1, f2], "")
	doc.layers.set_locked(sub_id, true)
	var hit := Picker.pick(doc, Vector2(96, 48), Vector2.ZERO, 1.0, 24.0, 9.0)  # f1's right boundary edge (grid x=4, screen 96), midpoint y
	assert_eq(hit["kind"], Picker.NONE)


func test_picks_curved_edge_along_its_bow_not_chord() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0])
	var edge := doc.edges.get_edge(e)
	edge.curve = EdgeData.CurveKind.QUAD
	edge.cp1 = Vector2(0, 3)  # control point at grid (4,3); the curve itself peaks halfway there,
	# at grid (4,1.5) -> screen (96,36) (a quadratic bezier's midpoint is 1/4 p0 + 1/2 p1 + 1/4 p2)
	var on_chord := Picker.pick(doc, Vector2(96, 2), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(on_chord["kind"], Picker.NONE)  # the chord itself is empty now — the edge bowed away
	var on_bow := Picker.pick(doc, Vector2(96, 36), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(on_bow["kind"], SelectionModel.Kind.EDGE)
	assert_eq(on_bow["id"], e)


func test_nearest_curve_handle_straight_edge_is_chord_midpoint() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0])
	var hit := Picker.nearest_curve_handle(doc, Vector2(96, 0), Vector2.ZERO, 1.0, 24.0, 9.0, [e])  # midpoint (4,0)
	assert_eq(hit["edge_id"], e)
	assert_eq(hit["handle_idx"], 0)


func test_nearest_curve_handle_respects_scope() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	doc.edges.add(a, b, doc.layers.order()[0])
	var hit := Picker.nearest_curve_handle(doc, Vector2(96, 0), Vector2.ZERO, 1.0, 24.0, 9.0, [])  # not in scope
	assert_eq(hit["edge_id"], -1)


func test_nearest_gradient_handle_hits_p0_and_p1() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.new()
	fg.p0 = Vector2(1, 1)  # screen (24,24)
	fg.p1 = Vector2(3, 1)  # screen (72,24)
	doc.faces.set_gradient(f, fg)
	var hit0 := Picker.nearest_gradient_handle(doc, Vector2(24, 24), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit0["handle_idx"], 0)
	var hit1 := Picker.nearest_gradient_handle(doc, Vector2(72, 24), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit1["handle_idx"], 1)


func test_nearest_gradient_handle_miss_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	doc.faces.set_gradient(f, FaceGradient.new())
	var hit := Picker.nearest_gradient_handle(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["handle_idx"], -1)


func test_nearest_gradient_handle_no_gradient_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var hit := Picker.nearest_gradient_handle(doc, Vector2(0, 0), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["handle_idx"], -1)


func test_nearest_curve_handle_cubic_returns_both_endpoint_anchored_handles() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0])
	var edge := doc.edges.get_edge(e)
	edge.curve = EdgeData.CurveKind.CUBIC
	edge.cp1 = Vector2(1, 2)   # abs = a + cp1 = (1,2) -> screen (24,48)
	edge.cp2 = Vector2(-1, -2) # abs = b + cp2 = (7,-2) -> screen (168,-48)
	var hit0 := Picker.nearest_curve_handle(doc, Vector2(24, 48), Vector2.ZERO, 1.0, 24.0, 9.0, [e])
	assert_eq(hit0["handle_idx"], 0)
	var hit1 := Picker.nearest_curve_handle(doc, Vector2(168, -48), Vector2.ZERO, 1.0, 24.0, 9.0, [e])
	assert_eq(hit1["handle_idx"], 1)


## Regression: nearest_curve_handle is index-generic (just loops handle_points()), so it must keep
## working unchanged once an edge carries extra "force" handles (see CLAUDE.md "Multi-handle curved
## edges") beyond the usual 1 (QUAD)/2 (CUBIC) -- here 3 total on a QUAD's single slot.
func test_nearest_curve_handle_finds_extra_handle_among_three() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0])
	var edge := doc.edges.get_edge(e)
	edge.curve = EdgeData.CurveKind.QUAD
	edge.cp1 = Vector2(0, 2)              # abs = (4,2) -> screen (96,48)
	edge.extra_cp1.append(Vector2(0, 5))  # abs = (4,5) -> screen (96,120)
	var hit := Picker.nearest_curve_handle(doc, Vector2(96, 120), Vector2.ZERO, 1.0, 24.0, 9.0, [e])
	assert_eq(hit["edge_id"], e)
	assert_eq(hit["handle_idx"], 1)


func _line_doc(stroke_width: float, hidden := false, layer_hidden := false) -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	if layer_hidden:
		doc.layers.set_visible(layer, false)
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(10, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, stroke_width, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	doc.lines.set_hidden(lid, hidden)
	return {"doc": doc, "lid": lid}


## Chord runs screen (0,0)-(240,0) at cell_px=24/zoom=1. A click 40px off the chord is well outside
## nearest_edge's own small tolerance but still inside a 4.0-world-wide band (half-width 48 screen px).
func test_nearest_line_hits_inside_the_stroke_band_not_just_the_skeleton() -> void:
	var setup := _line_doc(4.0)
	var doc: AssetDocument = setup["doc"]
	var hit := Picker.nearest_line(doc, Vector2(120, 40), Vector2.ZERO, 1.0, 24.0, 0.0)
	assert_eq(hit, setup["lid"])


func test_nearest_line_misses_past_the_band() -> void:
	var setup := _line_doc(4.0)
	var doc: AssetDocument = setup["doc"]
	var hit := Picker.nearest_line(doc, Vector2(120, 60), Vector2.ZERO, 1.0, 24.0, 0.0)
	assert_eq(hit, -1)


func test_nearest_line_ignores_a_hidden_line() -> void:
	var setup := _line_doc(4.0, true)
	var doc: AssetDocument = setup["doc"]
	var hit := Picker.nearest_line(doc, Vector2(120, 40), Vector2.ZERO, 1.0, 24.0, 0.0)
	assert_eq(hit, -1)


func test_nearest_line_ignores_a_line_on_a_hidden_layer() -> void:
	var setup := _line_doc(4.0, false, true)
	var doc: AssetDocument = setup["doc"]
	var hit := Picker.nearest_line(doc, Vector2(120, 40), Vector2.ZERO, 1.0, 24.0, 0.0)
	assert_eq(hit, -1)


func test_nearest_line_respects_allow_predicate() -> void:
	var setup := _line_doc(4.0)
	var doc: AssetDocument = setup["doc"]
	var deny_all := func(id: int) -> bool: return false
	var hit := Picker.nearest_line(doc, Vector2(120, 40), Vector2.ZERO, 1.0, 24.0, 0.0, deny_all)
	assert_eq(hit, -1)


## pick() tries vertex > edge > line > face -- a click deep in a Line's own band (too far from the
## chord/vertices for vertex/edge tolerance to win) lands on the LINE, matching the draw order
## ruling (a Line paints above its layer's faces).
func test_pick_finds_a_line_inside_its_band() -> void:
	var setup := _line_doc(4.0)
	var doc: AssetDocument = setup["doc"]
	var hit := Picker.pick(doc, Vector2(120, 40), Vector2.ZERO, 1.0, 24.0, 6.0)
	assert_eq(hit["kind"], SelectionModel.Kind.LINE)
	assert_eq(hit["id"], setup["lid"])


## A cutting Hole paints nothing, so it is never picked, and a click inside it falls through its
## parent to whatever actually shows there (.claude/docs/HOLES.md -- this used to select the
## invisible hole face itself).
func test_topmost_face_passes_through_a_cutting_hole() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var under := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 1, base, Color.BLUE)  # cells 7..9
	var donut := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 6, top, Color.RED)  # cells 2..14
	var hole := TopologyOps.add_hole(doc, donut)  # cells 5..11, alpha 0 -- cutting
	var center := Vector2(8, 8) * 24.0
	assert_eq(Picker.topmost_face(doc, center, Vector2.ZERO, 1.0, 24.0), under)
	var on_ring := Vector2(3, 8) * 24.0
	assert_eq(Picker.topmost_face(doc, on_ring, Vector2.ZERO, 1.0, 24.0), donut)
	assert_ne(Picker.topmost_face(doc, center, Vector2.ZERO, 1.0, 24.0), hole)


func test_a_recolored_hole_is_an_ordinary_pickable_face_again() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var donut := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 6, layer, Color.RED)
	var hole := TopologyOps.add_hole(doc, donut)
	doc.faces.set_fill(hole, Color.GREEN)  # opaque: no longer cutting
	assert_eq(Picker.topmost_face(doc, Vector2(8, 8) * 24.0, Vector2.ZERO, 1.0, 24.0), hole)
