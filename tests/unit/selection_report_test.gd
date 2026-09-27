extends "res://tests/framework/test_case.gd"
## SelectionReport: the StatusBar "Log to Clipboard" text -- header (asset/tool/session log), one
## detail section for the Edit mode's own unit, compact id lists for every other selected kind, and
## the SVG kind's nodes/anchors. See .claude/docs/SESSION_LOG.md "Log to Clipboard".

var _doc: AssetDocument
var _body: int
var _head: int
var _eye: int  # "Eye"[left] on Body/Head, corners (3,3)-(5,5)
var _other: int  # unnamed second shape on Body/Head -> "Shape 2"


func before_test() -> void:
	_doc = AssetDocument.new()
	_body = _doc.layers.add("Body")
	_head = _doc.layers.add_sub_layer(_body, "Head")
	_eye = TopologyOps.add_default_shape(_doc, Vector2i(4, 4), 1, _head, Color.RED)
	_doc.faces.get_face(_eye).name = "Eye"
	_doc.faces.get_face(_eye).side = "left"
	_other = TopologyOps.add_default_shape(_doc, Vector2i(10, 4), 1, _head, Color.BLUE)


func _info(mode: int) -> SelectionReport.Info:
	var info := SelectionReport.Info.new()
	info.timestamp = "2026-09-27 10:00:00"
	info.asset_key = "creatures/test"
	info.store_path = "projects/library.svgartdb"
	info.tool_label = "EDIT/TEST"
	info.edit_mode = mode
	info.active_layer = _head
	info.session_log = "_logs/session_x.log"
	return info


func _report(sel: SelectionModel, mode: int) -> String:
	return SelectionReport.build(_doc, sel, _info(mode))


func _eye_path() -> String:
	return "f%d Body/Head/Eye[left]" % _eye


# --- Header / summary ---------------------------------------------------------------------------

func test_header_names_asset_tool_layer_and_session_log() -> void:
	var text := _report(SelectionModel.new(), EditTool.Mode.SHAPE)
	assert_contains(text, "[svg-editor selection] 2026-09-27 10:00:00")
	assert_contains(text, "asset: creatures/test · grid")
	assert_contains(text, "store projects/library.svgartdb")
	assert_contains(text, "tool: EDIT/TEST · active layer: Body/Head (L%d)" % _head)
	assert_contains(text, "session log: _logs/session_x.log")


func test_empty_selection_reports_nothing_and_no_sections() -> void:
	var text := _report(SelectionModel.new(), EditTool.Mode.VERTEX)
	assert_contains(text, "selected: nothing")
	assert_false(text.contains("## vertices"))


func test_summary_counts_compound_as_one_shape() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([_eye, part]), PackedInt32Array())
	assert_eq(SelectionReport.summary(_doc, sel), "1 shape · 2 faces")


# --- Vertex -------------------------------------------------------------------------------------

func test_vertex_mode_lists_position_and_owning_shape() -> void:
	var vid: int = _doc.faces.get_face(_eye).loop[0]
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.VERTEX, vid)
	var text := _report(sel, EditTool.Mode.VERTEX)
	assert_contains(text, "## vertices (1)")
	assert_contains(text, "- v%d (3, 3)" % vid)
	assert_contains(text, "faces " + _eye_path())
	assert_false(text.contains("off 0.1 grid"))


func test_vertex_flags_off_grid_coincident_orphan() -> void:
	var vid: int = _doc.faces.get_face(_eye).loop[0]
	var twin := _doc.vertices.add(Vector2(3, 3))
	var stray := _doc.vertices.add(Vector2(3.25, 7))
	var sel := SelectionModel.new()
	sel.select_many(SelectionModel.Kind.VERTEX, PackedInt32Array([vid, stray]))
	var info := _info(EditTool.Mode.VERTEX)
	info.orphan_vertices = [stray]
	var text := SelectionReport.build(_doc, sel, info)
	assert_contains(text, "coincident v%d" % twin)
	assert_contains(text, "- v%d (3.25, 7) · off 0.1 grid · faces none · orphan" % stray)


func test_detail_rows_are_capped() -> void:
	var ids := PackedInt32Array()
	for i in SelectionReport.MAX_DETAIL + 5:
		ids.append(_doc.vertices.add(Vector2(i, 50)))
	var sel := SelectionModel.new()
	sel.select_many(SelectionModel.Kind.VERTEX, ids)
	assert_contains(_report(sel, EditTool.Mode.VERTEX), "- … 5 more")


# --- Edge / Curve -------------------------------------------------------------------------------

func _eye_edge() -> int:
	var loop := _doc.faces.get_face(_eye).loop
	return _doc.edges.find_between(loop[0], loop[1])


func test_edge_mode_lists_endpoints_kind_and_faces() -> void:
	var eid := _eye_edge()
	var e := _doc.edges.get_edge(eid)
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var text := _report(sel, EditTool.Mode.EDGE)
	assert_contains(text, "## edges (1)")
	assert_contains(text, "e%d v%d %s → v%d %s · STRAIGHT" % [eid, e.a, _p(e.a), e.b, _p(e.b)])
	assert_contains(text, "layer Body/Head (L%d)" % _head)
	assert_contains(text, "faces 1: " + _eye_path())


func test_curve_mode_adds_control_points_edge_mode_does_not() -> void:
	var eid := _eye_edge()
	var e := _doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -1)
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var curve_text := _report(sel, EditTool.Mode.CURVE)
	assert_contains(curve_text, "## curves (1)")
	assert_contains(curve_text, "QUAD · cp1 (0, -1)")
	assert_false(_report(sel, EditTool.Mode.EDGE).contains("cp1"))


func _p(vid: int) -> String:
	var p := _doc.vertices.get_pos(vid)
	return "(%s, %s)" % [String.num(p.x, 6).trim_suffix(".0"), String.num(p.y, 6).trim_suffix(".0")]


# --- Face / Shape -------------------------------------------------------------------------------

func test_face_mode_lists_loop_bbox_and_paint() -> void:
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.FACE, _eye)
	var text := _report(sel, EditTool.Mode.FACE)
	assert_contains(text, "## faces (1)")
	assert_contains(text, "- " + _eye_path())
	assert_contains(text, "loop 4 [v")
	assert_contains(text, "bbox (3, 3)-(5, 5)")
	assert_contains(text, "fill #ff0000ff")


func test_shape_mode_groups_compound_parts_and_lists_ids() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([_eye, part]), PackedInt32Array())
	var text := _report(sel, EditTool.Mode.SHAPE)
	assert_contains(text, "## shapes (1)")
	assert_contains(text, "- Body/Head/Eye[left] · seed f%d · parts f%d" % [_eye, part])
	assert_contains(text, "## faces (2): f%d f%d" % [_eye, part])
	assert_false(text.contains("partial"))


func test_shape_mode_flags_a_partially_selected_compound() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.FACE, part)
	assert_contains(_report(sel, EditTool.Mode.SHAPE), "partial 1/2 faces selected")


func test_non_edit_tool_falls_back_to_shapes() -> void:
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.FACE, _other)
	var text := _report(sel, -1)
	assert_contains(text, "## shapes (1)")
	assert_contains(text, "- Body/Head/Shape 2 · seed f%d" % _other)


# --- Layer --------------------------------------------------------------------------------------

func test_layer_mode_lists_layers_and_their_selected_shapes() -> void:
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([_eye, _other]), PackedInt32Array())
	var text := _report(sel, EditTool.Mode.LAYER)
	assert_contains(text, "## layers (1)")
	assert_contains(text, "- L%d Body/Head · sub of Body (L%d)" % [_head, _body])
	assert_contains(text, "2 shapes")
	assert_contains(text, "selected shapes: %s, f%d Body/Head/Shape 2" % [_eye_path(), _other])


func test_panel_layer_rows_get_their_own_section_outside_layer_mode() -> void:
	var info := _info(EditTool.Mode.SHAPE)
	info.panel_layer_ids = [_body]
	var text := SelectionReport.build(_doc, SelectionModel.new(), info)
	assert_contains(text, "selected: 1 panel layer")
	assert_contains(text, "## layers-panel selection (1)")
	assert_contains(text, "- L%d Body" % _body)


# --- Lines --------------------------------------------------------------------------------------

func test_selected_line_gets_a_detail_row_in_any_mode() -> void:
	var pts: Array[Vector2] = [Vector2(0, 20), Vector2(4, 20)]
	var lid := TopologyOps.add_line(_doc, pts, _head, 1.0, Color.BLACK, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.LINE, lid)
	var text := _report(sel, EditTool.Mode.VERTEX)
	assert_contains(text, "## lines (1)")
	assert_contains(text, "- ln%d Body/Head/Line 1" % lid)
	assert_contains(text, "stroke 1 #000000ff MITER BUTT")


# --- SVG kind -----------------------------------------------------------------------------------

func test_svg_report_lists_node_paths_and_anchors() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	var g := doc.svg.add(SvgNode.Kind.GROUP)
	doc.svg.get_node(g).name = "Root"
	var p := doc.svg.add(SvgNode.Kind.PATH, g)
	var sp := SvgSubpath.new()
	sp.closed = true
	for q: Vector2 in [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]:
		sp.add_anchor(q)
	doc.svg.get_node(p).subpaths = [sp]
	var sel := SvgSelection.new()
	sel.select_many(PackedInt32Array([p]))
	sel.select_anchor_only(p, SvgSelection.anchor_key(0, 2))
	var text := SelectionReport.build_svg(doc, sel, _info(-1))
	assert_contains(text, "asset: creatures/test · svg")
	assert_contains(text, "selected: 1 node · 1 anchor")
	assert_contains(text, "- n%d Root/Path · PATH · 1 subpaths · 4 anchors" % p)
	assert_contains(text, "stroke none")
	assert_contains(text, "## anchors on n%d Root/Path (1)" % p)
	assert_contains(text, "- sp0:a2 (10, 10)")
