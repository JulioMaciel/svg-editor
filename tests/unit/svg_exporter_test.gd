extends "res://tests/framework/test_case.gd"
## SvgExporter: header dimensions, scaled polygon/line coords, color, hidden-layer skip.


func _square_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.tile_period = 4
	doc.px_per_cell = 10
	return doc


func test_header_has_pixel_dimensions() -> void:
	var svg := SvgExporter.to_svg(_square_doc())
	assert_contains(svg, 'width="40"')
	assert_contains(svg, 'viewBox="0 0 40 40"')


func test_face_polygon_scaled_to_pixels() -> void:
	var doc := _square_doc()
	doc.curved_faces = false
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color(1, 0, 0, 1))
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<polygon")
	assert_contains(svg, 'points="0,0 20,0 20,20"')
	assert_contains(svg, 'fill="#ff0000"')


func test_edge_line_emitted_and_scaled() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(3, 1))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color(0, 0, 0, 1), 2)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<line")
	assert_contains(svg, 'x2="30"')
	assert_contains(svg, 'stroke-width="20"')  # width 2 cells * px_per_cell 10


func test_open_polyline_exports_lines_no_polygon() -> void:
	var doc := _square_doc()
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 2)], doc.layers.order()[0], Color.BLACK, 2)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<polygon"))
	assert_eq(svg.count("<line"), 2)


func test_curved_edge_emitted_as_path() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)  # bows the midpoint to grid (1,1) -> scaled (10,10)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, '<path d="M 0,0 Q 10,10 20,0"')
	assert_contains(svg, 'stroke-width="20"')  # width 2 cells * px_per_cell 10
	assert_false(svg.contains("<line"))


## Multi-handle curved edges (see CLAUDE.md "Multi-handle curved edges") still export as exactly
## one Q command, using the blended (averaged) control point -- no new SVG syntax needed. A QUAD
## edge with a primary cp1=(0,2) and one extra_cp1=(0,0) averages to (0,1), same as the plain
## single-handle edge above.
func test_multi_handle_curved_edge_exports_same_path_as_equivalent_single_handle() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 2)
	e.extra_cp1.append(Vector2(0, 0))  # averages with cp1 to (0,1), same bow as the plain-QUAD test
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, '<path d="M 0,0 Q 10,10 20,0"')
	assert_eq(svg.count("Q "), 1)  # still a single bezier command, no flattening/chaining


func test_sketchy_edge_emits_multi_subpath_path_not_line() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2, 0.3, 0.0, 2)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<line"))
	assert_contains(svg, "<path")
	assert_contains(svg, 'stroke-width="20"')  # width 2 cells * px_per_cell 10
	# two passes -> two "M" subpath starts in the path's "d" attribute
	var prefix := '<path d="'
	var d_start := svg.find(prefix) + prefix.length()
	var d_end := svg.find('"', d_start)
	var d := svg.substr(d_start, d_end - d_start)
	assert_eq(d.count("M "), 2)


func test_sketchy_edge_export_is_deterministic() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2, 0.3, 0.1, 1)
	var svg1 := SvgExporter.to_svg(doc)
	var svg2 := SvgExporter.to_svg(doc)
	assert_eq(svg1, svg2)


func test_sketchy_edge_parses_in_godot() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2, 0.3, 0.1, 2)
	var img := Image.new()
	var err := img.load_svg_from_string(SvgExporter.to_svg(doc), 1.0)
	assert_eq(err, OK)
	assert_gt(img.get_width(), 0)


func test_plain_edge_cap_defaults_to_round() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(3, 1))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'stroke-linecap="round"')


func test_plain_edge_cap_parametrized_from_style() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(3, 1))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2)
	doc.edges.get_edge(eid).cap = StrokeRibbon.Cap.SQUARE
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'stroke-linecap="square"')


func test_sketchy_edge_join_parametrized_from_style() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2, 0.3, 0.0, 1)
	doc.edges.get_edge(eid).join = StrokeRibbon.Join.BEVEL
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'stroke-linejoin="bevel"')


func test_dashed_edge_emits_multiple_path_segments_no_line() -> void:
	var doc := _square_doc()
	doc.px_per_cell = 10
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))  # 100px chord
	doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2, 0.0, 0.0, 1, 20.0, 20.0)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<line"))
	assert_eq(svg.count("<path"), 3)  # 100px / (20 on + 20 off) -> 3 "on" runs (0-20, 40-60, 80-100)


func test_non_dashed_edge_unaffected_by_new_fields() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(3, 1))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color(0, 0, 0, 1), 2)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<line")
	assert_false(svg.contains("<polygon"))


func test_multi_line_edge_emits_two_parallel_paths() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 2, 3.0)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<line"))
	assert_eq(svg.count("<path"), 2)


func test_curved_faces_flag_emits_path_walking_boundary() -> void:
	var doc := _square_doc()
	doc.curved_faces = true
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color(1, 0, 0, 1))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)  # only this side is curved
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, '<path d="M 0,0 Q 10,10 20,0 L 20,20 L 0,0 Z" fill="#ff0000"')
	assert_false(svg.contains("<polygon"))


func test_curved_faces_flag_off_still_emits_polygon() -> void:
	var doc := _square_doc()
	doc.curved_faces = false
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color(1, 0, 0, 1))
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<polygon")


func test_curved_geometry_parses_in_godot() -> void:
	var doc := _square_doc()
	doc.curved_faces = true
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color(0.2, 0.5, 0.9, 1.0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2)
	doc.edges.get_edge(eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(eid).cp1 = Vector2(0, 1)
	var img := Image.new()
	var err := img.load_svg_from_string(SvgExporter.to_svg(doc), 1.0)
	assert_eq(err, OK)
	assert_gt(img.get_width(), 0)


func test_exported_svg_parses_in_godot() -> void:
	# The exported SVG must load via Godot's SVG engine (thorvg) — the same path stronghold's
	# importer uses — so assets actually import into the game.
	var doc := AssetDocument.new()
	doc.tile_period = 8
	doc.px_per_cell = 16
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2i(1, 1))
	var v1 := doc.vertices.add(Vector2i(6, 1))
	var v2 := doc.vertices.add(Vector2i(6, 6))
	var v3 := doc.vertices.add(Vector2i(1, 6))
	doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, Color(0.2, 0.5, 0.9, 1.0))
	doc.edges.add(v0, v1, layer, Color.BLACK, 2)
	var img := Image.new()
	var err := img.load_svg_from_string(SvgExporter.to_svg(doc), 1.0)
	assert_eq(err, OK)
	assert_gt(img.get_width(), 0)
	assert_gt(img.get_height(), 0)


func test_reference_image_never_exported() -> void:
	# The reference is a tracing aid (canvas-only) -- the exporter walks faces/edges and must
	# never emit its embedded base64 PNG, even when one is loaded.
	var doc := _square_doc()
	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.GREEN)
	doc.reference.set_from_image(img, doc.tile_period)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<image"))
	assert_false(svg.contains(doc.reference.png_b64))


func test_no_gradient_faces_omits_defs_block() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<defs>"))


func test_linear_gradient_face_emits_defs_and_fill_url() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, fg)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<defs>")
	assert_contains(svg, '<linearGradient id="grad%d" gradientUnits="userSpaceOnUse"' % fid)
	assert_contains(svg, 'fill="url(#grad%d)"' % fid)
	assert_false(svg.contains("fill-opacity"))
	# axis scaled by px_per_cell (10): p0=(0,1) -> x1=0,y1=10 ; p1=(2,1) -> x2=20,y2=10
	assert_contains(svg, 'x1="0" y1="10" x2="20" y2="10"')


func test_radial_gradient_face_emits_cx_cy_r() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.make_default(FaceGradient.Kind.RADIAL, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, fg)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, '<radialGradient id="grad%d" gradientUnits="userSpaceOnUse"' % fid)
	assert_contains(svg, 'cx="10" cy="10" r="10"')  # center (1,1)*10, radius 1*10


func test_gradient_alpha_stop_emits_stop_opacity() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color(1, 0, 0, 1))
	fg.add_stop(1.0, Color(0, 0, 1, 0.0))
	doc.faces.set_gradient(fid, fg)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'stop-color="#ff0000" stop-opacity="1.0"')
	assert_contains(svg, 'stop-color="#0000ff" stop-opacity="0.0"')


func test_curved_face_with_gradient_also_uses_fill_url() -> void:
	var doc := _square_doc()
	doc.curved_faces = true
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<path")
	assert_contains(svg, 'fill="url(#grad%d)"' % fid)


func test_gradient_svg_parses_in_godot() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.RADIAL, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	var img := Image.new()
	var err := img.load_svg_from_string(SvgExporter.to_svg(doc), 1.0)
	assert_eq(err, OK)
	assert_gt(img.get_width(), 0)


func test_no_edge_gradients_omits_defs_block() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<defs>"))


func test_edge_gradient_emits_defs_and_stroke_url() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<defs>")
	assert_contains(svg, '<linearGradient id="gradE%d" gradientUnits="userSpaceOnUse"' % eid)
	assert_contains(svg, 'stroke="url(#gradE%d)"' % eid)
	assert_false(svg.contains("stroke-opacity"))


func test_edge_gradient_shape_emits_one_def_per_edge_not_deduped() -> void:
	var doc := _square_doc()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED, Color.BLACK, 1)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	for eid in boundary:
		var eg := EdgeGradient.new()
		eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
		doc.edges.set_gradient(eid, eg)
	var svg := SvgExporter.to_svg(doc)
	assert_eq(svg.count("<linearGradient"), boundary.size())  # one per edge, not deduped to one per shape


func test_hidden_layer_skipped() -> void:
	var doc := _square_doc()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	doc.layers.set_visible(layer, false)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<polygon"))


## A hidden parent layer must also skip its sub-layer's own content -- LayerStore.is_visible
## cascades this, and to_svg must read through it rather than a layer's raw `visible` field.
func test_hidden_parent_layer_skips_its_sub_layer() -> void:
	var doc := _square_doc()
	var parent := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(parent, "Sub")
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), sub, Color.RED)
	doc.layers.set_visible(parent, false)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<polygon"))


## `FaceData.hidden`/`EdgeData.hidden` (the Layers panel's per-shape eye toggle) now also skip
## export, not just the canvas/picker -- reverses the old "editor-only" standing decision, per a
## real bug report: a shape hidden via that toggle still rendered visible in-game (2026-08-17).
func test_hidden_face_skipped() -> void:
	var doc := _square_doc()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	doc.faces.get_face(fid).hidden = true
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<polygon"))


func test_hidden_edge_skipped() -> void:
	var doc := _square_doc()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.BLACK, 1.0)
	doc.edges.get_edge(eid).hidden = true
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<line"))


func test_layer_opacity_omitted_at_default() -> void:
	var doc := _square_doc()
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("opacity="))


func test_layer_opacity_attribute_when_less_than_one() -> void:
	var doc := _square_doc()
	doc.layers.set_opacity(doc.layers.order()[0], 0.5)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'opacity="0.5"')


## Freeform (tile_period == 0) doc: export bbox is computed from geometry, not a fixed square —
## bbox = vertex hull [2,2]-[5,5], padded by ExportBounds.SLACK_CELLS (1, no edges so no stroke-width
## padding) -> [1,1]-[6,6], a 5x5-cell frame with a non-zero origin every point is offset against.
func test_freeform_doc_export_bbox_from_geometry() -> void:
	var doc := AssetDocument.new()  # tile_period defaults to 0 (freeform)
	doc.px_per_cell = 10
	doc.curved_faces = false
	var v1 := doc.vertices.add(Vector2i(2, 2))
	var v2 := doc.vertices.add(Vector2i(5, 2))
	var v3 := doc.vertices.add(Vector2i(5, 5))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color(1, 0, 0, 1))
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'width="50"')
	assert_contains(svg, 'viewBox="0 0 50 50"')
	assert_contains(svg, 'points="10,10 40,10 40,40"')


## A freeform doc with zero geometry has no bbox to compute — falls back to a deterministic minimal
## (1x1-cell) frame rather than reusing some historical default canvas size.
func test_freeform_doc_with_no_geometry_exports_fallback_size() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 10
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'width="10"')
	assert_contains(svg, 'viewBox="0 0 10 10"')


## A fixed tile_period doc always exports the exact declared period, regardless of how little of it
## the actual geometry fills — sanity check that ExportBounds truly bypasses the bbox math here.
func test_fixed_tile_period_ignores_geometry_extent() -> void:
	var doc := _square_doc()  # tile_period=4, px_per_cell=10 -> always 40x40
	var v1 := doc.vertices.add(Vector2i(1, 1))
	var v2 := doc.vertices.add(Vector2i(2, 1))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, 'width="40"')
	assert_contains(svg, 'viewBox="0 0 40 40"')
