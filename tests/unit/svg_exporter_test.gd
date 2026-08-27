extends "res://tests/framework/test_case.gd"
## SvgExporter: header dimensions, scaled polygon/path coords, color, hidden-layer skip. An edge has
## no visible stroke of its own anymore (see CLAUDE.md / .claude/docs/BORDER_SHAPES.md) -- every
## visible shape is a face's own fill, so the exporter only ever emits `<polygon>`/`<path>` for
## faces (an ordinary shape, a ribbon-shape line, or a Border).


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


## Add-Line's ribbon-shape face (TopologyOps.add_line_shape) exports exactly like any other face --
## a plain filled polygon, no stroke of its own.
func test_ribbon_shape_line_exports_as_ordinary_polygon() -> void:
	var doc := _square_doc()
	doc.curved_faces = false
	var fid := TopologyOps.add_line_shape(doc, [Vector2(0, 0), Vector2(4, 0)], doc.layers.order()[0], Color.BLACK)
	assert_ne(fid, -1)
	var svg := SvgExporter.to_svg(doc)
	assert_contains(svg, "<polygon")
	assert_contains(svg, 'fill="#000000"')
	assert_false(svg.contains("<line"))


## A Border face (TopologyOps.add_border) is an ordinary face too -- exports as its own polygon,
## painted behind its parent (order in the SVG source follows z-order, parent-before-border since
## the border was inserted one step back).
func test_border_face_exports_as_its_own_polygon() -> void:
	var doc := _square_doc()
	doc.curved_faces = false
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 1, layer, Color.RED)
	TopologyOps.add_border(doc, fid)
	var svg := SvgExporter.to_svg(doc)
	assert_eq(svg.count("<polygon"), 2)


func test_curved_faces_flag_emits_path_walking_boundary() -> void:
	var doc := _square_doc()
	doc.curved_faces = true
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color(1, 0, 0, 1))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])  # only this side is curved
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
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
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
	var img := Image.new()
	var err := img.load_svg_from_string(SvgExporter.to_svg(doc), 1.0)
	assert_eq(err, OK)
	assert_gt(img.get_width(), 0)
	assert_gt(img.get_height(), 0)


func test_reference_image_never_exported() -> void:
	# The reference is a tracing aid (canvas-only) -- the exporter walks faces and must never emit
	# its embedded base64 PNG, even when one is loaded.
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


## No SVG primitive exists for a polygon-hugging inset band -- falls back to a flat fill using the
## last stop's (base/interior) color instead, same "silently drop what pure vector can't express"
## precedent this exporter already has for hand-painted textures.
func test_inner_border_gradient_face_falls_back_to_flat_last_stop_color() -> void:
	var doc := _square_doc()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.INNER_BORDER
	fg.stops.clear()
	fg.add_stop(0.0, Color(1, 0, 0, 1))
	fg.add_stop(1.0, Color(0, 1, 0, 1))
	fg.p0 = Vector2(1, 1)
	fg.p1 = Vector2(1.3, 1)
	doc.faces.set_gradient(fid, fg)
	var svg := SvgExporter.to_svg(doc)
	assert_false(svg.contains("<defs>"))
	assert_false(svg.contains("url(#grad%d)" % fid))
	assert_contains(svg, 'fill="#00ff00" fill-opacity="1.0"')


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


## `FaceData.hidden` (the Layers panel's per-shape eye toggle) now also skips export, not just the
## canvas/picker -- reverses the old "editor-only" standing decision, per a real bug report: a shape
## hidden via that toggle still rendered visible in-game (2026-08-17).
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
## bbox = vertex hull [2,2]-[5,5], padded by ExportBounds.SLACK_CELLS (flat, 1 cell) -> [1,1]-[6,6],
## a 5x5-cell frame with a non-zero origin every point is offset against.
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
