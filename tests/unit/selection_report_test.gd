extends "res://tests/framework/test_case.gd"
## SelectionReport: the compact, agent-facing StatusBar "Log to Clipboard" text -- one header line,
## one row per element of the Edit mode's own unit, an `also:` id line for stray kinds, a `paths:`
## legend for owners referenced by id, and the SVG kind's nodes/anchors. See
## .claude/docs/SESSION_LOG.md "Log to Clipboard".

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
	info.time = "10:00:00"
	info.asset_key = "creatures/test"
	info.store_path = SettingsKeys.DEFAULT_STORE_PATH
	info.tool_label = "EDIT/TEST"
	info.edit_mode = mode
	info.active_layer = _head
	info.session_log = "C:/x/_logs/session_x.log"
	return info


func _report(sel: SelectionModel, mode: int) -> String:
	return SelectionReport.build(_doc, sel, _info(mode))


func _lines(text: String) -> PackedStringArray:
	return text.split("\n", false)


func _faces(ids: Array[int]) -> SelectionModel:
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array(ids), PackedInt32Array())
	return sel


# --- Header -------------------------------------------------------------------------------------

func test_header_is_one_line_with_log_file_name_only() -> void:
	var lines := _lines(_report(SelectionModel.new(), EditTool.Mode.SHAPE))
	assert_eq(lines[0], "asset=creatures/test kind=grid tool=EDIT/TEST log=session_x.log@10:00:00 active=L%d" % _head)


func test_header_adds_custom_store_and_unsaved_only_when_relevant() -> void:
	var info := _info(EditTool.Mode.SHAPE)
	info.store_path = "D:/elsewhere.svgartdb"
	info.unsaved = true
	info.session_log = ""
	var head := _lines(SelectionReport.build(_doc, SelectionModel.new(), info))[0]
	assert_contains(head, "t=10:00:00 store=D:/elsewhere.svgartdb unsaved")


func test_empty_selection_is_one_token() -> void:
	var lines := _lines(_report(SelectionModel.new(), EditTool.Mode.VERTEX))
	assert_eq(lines.size(), 2)
	assert_eq(lines[1], "selection=none")


func test_summary_counts_compound_as_one_shape() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	assert_eq(SelectionReport.summary(_doc, _faces([_eye, part])), "1 shape · 2 faces")


# --- Vertex -------------------------------------------------------------------------------------

func test_vertex_row_gives_position_owner_ids_and_a_path_legend() -> void:
	var vid: int = _doc.faces.get_face(_eye).loop[0]
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.VERTEX, vid)
	var lines := _lines(_report(sel, EditTool.Mode.VERTEX))
	assert_eq(lines.slice(1), PackedStringArray([
		"vertices 1:", "v%d 3,3 f%d" % [vid, _eye], "paths:", "f%d Body/Head/Eye[left]" % _eye]))


func test_vertex_flags_off_grid_twin_orphan() -> void:
	var vid: int = _doc.faces.get_face(_eye).loop[0]
	var twin := _doc.vertices.add(Vector2(3, 3))
	var stray := _doc.vertices.add(Vector2(3.25, 7))
	var sel := SelectionModel.new()
	sel.select_many(SelectionModel.Kind.VERTEX, PackedInt32Array([vid, stray]))
	var info := _info(EditTool.Mode.VERTEX)
	info.orphan_vertices = [stray]
	var text := SelectionReport.build(_doc, sel, info)
	assert_contains(text, "v%d 3,3 f%d twin=v%d\n" % [vid, _eye, twin])
	assert_contains(text, "v%d 3.25,7 offgrid orphan\n" % stray)


func test_rows_are_capped() -> void:
	var ids := PackedInt32Array()
	for i in SelectionReport.MAX_DETAIL + 5:
		ids.append(_doc.vertices.add(Vector2(i, 50)))
	var sel := SelectionModel.new()
	sel.select_many(SelectionModel.Kind.VERTEX, ids)
	assert_contains(_report(sel, EditTool.Mode.VERTEX), "\n+5 more\n")


func test_stray_kinds_become_one_also_line_of_id_ranges() -> void:
	var loop := _doc.faces.get_face(_eye).loop
	var edge_ids: Array[int] = []
	for i in 4:
		edge_ids.append(_doc.edges.find_between(loop[i], loop[(i + 1) % 4]))
	edge_ids.sort()
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array([loop[0]]), PackedInt32Array(edge_ids), PackedInt32Array(), PackedInt32Array())
	assert_contains(_report(sel, EditTool.Mode.VERTEX), "\nalso: e%d..%d\n" % [edge_ids[0], edge_ids[3]])


# --- Edge / Curve -------------------------------------------------------------------------------

func _eye_edge() -> int:
	var loop := _doc.faces.get_face(_eye).loop
	return _doc.edges.find_between(loop[0], loop[1])


func test_edge_row_gives_endpoints_owners_and_no_kind_when_straight() -> void:
	var eid := _eye_edge()
	var e := _doc.edges.get_edge(eid)
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var text := _report(sel, EditTool.Mode.EDGE)
	assert_contains(text, "\nedges 1:\ne%d v%d-v%d f%d\npaths:\n" % [eid, e.a, e.b, _eye])


func test_curved_edge_row_names_its_kind() -> void:
	var eid := _eye_edge()
	_doc.edges.get_edge(eid).curve = EdgeData.CurveKind.QUAD
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var text := _report(sel, EditTool.Mode.CURVE)
	assert_contains(text, " f%d QUAD\n" % _eye)
	assert_false(text.contains("cp1"))


# --- Face / Shape -------------------------------------------------------------------------------

func test_face_row_is_id_then_path() -> void:
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.FACE, _eye)
	var lines := _lines(_report(sel, EditTool.Mode.FACE))
	assert_eq(lines.slice(1), PackedStringArray(["faces 1:", "f%d Body/Head/Eye[left]" % _eye]))


func test_face_row_marks_a_compound_part() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.FACE, part)
	assert_contains(_report(sel, EditTool.Mode.FACE), "\nf%d part_of=f%d Body/Head/Eye[left]\n" % [part, _eye])


func test_shape_mode_groups_parts_and_omits_implied_ids() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	var sel := SelectionModel.new()
	var comp := TopologyQueries.connected_component(_doc, SelectionModel.Kind.FACE, _eye)
	sel.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]), PackedInt32Array(comp["faces"]), PackedInt32Array())
	var lines := _lines(_report(sel, EditTool.Mode.SHAPE))
	assert_eq(lines.slice(1), PackedStringArray(["shapes 1:", "f%d parts=f%d Body/Head/Eye[left]" % [_eye, part]]))


func test_shape_mode_flags_a_partially_selected_compound() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	assert_contains(_report(_faces([part]), EditTool.Mode.SHAPE), "parts=f%d partial=1/2 " % part)


func test_non_edit_tool_falls_back_to_shapes() -> void:
	assert_contains(_report(_faces([_other]), -1), "\nshapes 1:\nf%d Body/Head/Shape 2\n" % _other)


# --- Layer --------------------------------------------------------------------------------------

func test_layer_mode_lists_layers_only() -> void:
	_doc.layers.set_locked(_head, true)
	var lines := _lines(_report(_faces([_eye, _other]), EditTool.Mode.LAYER))
	assert_eq(lines.slice(1), PackedStringArray(["layers 1:", "L%d locked Body/Head" % _head]))


func test_layer_mode_marks_panel_rows() -> void:
	var info := _info(EditTool.Mode.LAYER)
	info.panel_layer_ids = [_body]
	assert_contains(SelectionReport.build(_doc, SelectionModel.new(), info), "\nL%d panel Body\n" % _body)


func test_panel_layer_rows_get_their_own_section_outside_layer_mode() -> void:
	var info := _info(EditTool.Mode.SHAPE)
	info.panel_layer_ids = [_body]
	assert_contains(SelectionReport.build(_doc, SelectionModel.new(), info), "\npanel layers 1:\nL%d Body\n" % _body)


# --- Lines --------------------------------------------------------------------------------------

func test_selected_line_gets_a_row_in_any_mode() -> void:
	var pts: Array[Vector2] = [Vector2(0, 20), Vector2(4, 20)]
	var lid := TopologyOps.add_line(_doc, pts, _head, 1.0, Color.BLACK, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.LINE, lid)
	var lines := _lines(_report(sel, EditTool.Mode.VERTEX))
	assert_eq(lines.slice(1), PackedStringArray(["lines 1:", "ln%d Body/Head/Line 1" % lid]))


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
	doc.svg.get_node(p).visible = false
	var sel := SvgSelection.new()
	sel.select_many(PackedInt32Array([p]))
	sel.select_anchor_only(p, SvgSelection.anchor_key(0, 2))
	var lines := _lines(SelectionReport.build_svg(doc, sel, _info(-1)))
	assert_contains(lines[0], "kind=svg")
	assert_eq(lines.slice(1), PackedStringArray([
		"nodes 1:", "n%d PATH hidden Root/Path" % p, "anchors n%d 1: Root/Path" % p, "s0a2 10,10"]))


# --- Verbose-log trail --------------------------------------------------------------------------

func test_header_marks_verbose() -> void:
	var info := _info(EditTool.Mode.SHAPE)
	info.verbose = true
	assert_true(_lines(SelectionReport.build(_doc, SelectionModel.new(), info))[0].ends_with(" verbose active=L%d" % _head))


func test_trail_is_none_when_nothing_is_selected() -> void:
	assert_eq(SelectionReport.trail(_doc, SelectionModel.new(), EditTool.Mode.VERTEX), "none")


func test_trail_lists_the_mode_unit_then_stray_kinds() -> void:
	var loop := _doc.faces.get_face(_eye).loop
	var eid := _doc.edges.find_between(loop[0], loop[1])
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array([loop[0]]), PackedInt32Array([eid]), PackedInt32Array(), PackedInt32Array())
	assert_eq(SelectionReport.trail(_doc, sel, EditTool.Mode.VERTEX), "v%d also=e%d" % [loop[0], eid])
	assert_eq(SelectionReport.trail(_doc, sel, EditTool.Mode.EDGE), "e%d also=v%d" % [eid, loop[0]])


func test_trail_shape_mode_lists_primaries_only() -> void:
	var part := TopologyOps.add_default_shape(_doc, Vector2i(6, 4), 1, _head, Color.RED)
	_doc.faces.get_face(part).part_of = _eye
	var comp := TopologyQueries.connected_component(_doc, SelectionModel.Kind.FACE, _eye)
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]), PackedInt32Array(comp["faces"]), PackedInt32Array())
	assert_eq(SelectionReport.trail(_doc, sel, EditTool.Mode.SHAPE), "f%d" % _eye)


func test_trail_layer_mode_lists_layers_lines_and_panel_rows() -> void:
	var pts: Array[Vector2] = [Vector2(0, 20), Vector2(4, 20)]
	var lid := TopologyOps.add_line(_doc, pts, _head, 1.0, Color.BLACK, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	var sel := SelectionModel.new()
	sel.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([_eye, _other]), PackedInt32Array([lid]))
	assert_eq(SelectionReport.trail(_doc, sel, EditTool.Mode.LAYER, [_body]),
		"L%d ln%d panel=L%d" % [_head, lid, _body])


func test_svg_trail_lists_nodes_and_anchors() -> void:
	var sel := SvgSelection.new()
	assert_eq(SelectionReport.svg_trail(sel), "none")
	sel.select_many(PackedInt32Array([5, 6, 7]))
	sel.select_anchor_only(5, SvgSelection.anchor_key(0, 3))
	assert_eq(SelectionReport.svg_trail(sel), "n5..7 anchors=n5:s0a3")


func test_faces_on_a_hole_edge_name_the_holed_face() -> void:
	var doc := AssetDocument.new()
	var d := preload("res://tests/framework/holes_fixture.gd").donut(doc, doc.layers.order()[0], Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	var e := doc.edges.get_edge(doc.edges.find_between(hole[0], hole[1]))
	assert_eq(SelectionReport._faces_on_edge(doc, e), [int(d["face"])])
