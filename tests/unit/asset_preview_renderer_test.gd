extends "res://tests/framework/test_case.gd"
## AssetPreviewRenderer is what the asset-generation loop looks at instead of launching the EXE
## (.claude/docs/ASSET_GENERATION.md), so these pin that it really reproduces the export bake:
## the same export frame Atlas Export would pack, and a picture whose colors are the asset's own.
## Both asset kinds are covered, because the renderer only touches the two seam calls
## (ExportBounds.compute / AtlasBoundarySampler.build) that answer identically for each.

const EPS := 0.02
const BG := Color(0.0, 0.0, 1.0, 1.0)

const Fx := preload("res://tests/framework/holes_fixture.gd")


func _svg_square_doc(a: Vector2, b: Vector2, fill: Color) -> AssetDocument:
	var doc := AssetDocument.new()
	doc.make_svg()
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(a)
	sp.add_anchor(Vector2(b.x, a.y))
	sp.add_anchor(b)
	sp.add_anchor(Vector2(a.x, b.y))
	var n := doc.svg.get_node(id)
	n.subpaths = [sp]
	n.fill = fill
	return doc


func _grid_square_doc(fill: Color) -> AssetDocument:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, [Vector2i(1, 1), Vector2i(4, 1), Vector2i(4, 4), Vector2i(1, 4)],
			layer, fill)
	return doc


## The pixel at a CELL-space point, for an image rendered at `px_per_cell` over `bounds`.
func _pixel_at(img: Image, bounds: Rect2i, px_per_cell: int, cell_point: Vector2) -> Color:
	var x := int((cell_point.x - bounds.position.x) * px_per_cell)
	var y := int((cell_point.y - bounds.position.y) * px_per_cell)
	return img.get_pixel(clampi(x, 0, img.get_width() - 1), clampi(y, 0, img.get_height() - 1))


func _assert_color_near(actual: Color, expected: Color, what: String) -> void:
	var delta := maxf(maxf(absf(actual.r - expected.r), absf(actual.g - expected.g)),
			absf(actual.b - expected.b))
	assert_lt(delta, EPS, "%s: got %s, expected %s" % [what, actual, expected])


func test_render_sizes_the_image_to_the_export_frame() -> void:
	var doc := _svg_square_doc(Vector2(1, 1), Vector2(3, 3), Color.RED)
	var bounds := ExportBounds.compute(doc)
	var img := AssetPreviewRenderer.render(doc, 8, BG)
	assert_eq(img.get_size(), Vector2i(bounds.size.x * 8, bounds.size.y * 8),
			"px_per_cell scales the export frame, so the preview is the frame the atlas would pack")


func test_render_paints_the_shape_and_leaves_the_background_elsewhere() -> void:
	var doc := _svg_square_doc(Vector2(1, 1), Vector2(3, 3), Color.RED)
	var bounds := ExportBounds.compute(doc)
	var img := AssetPreviewRenderer.render(doc, 16, BG)
	_assert_color_near(_pixel_at(img, bounds, 16, Vector2(2, 2)), Color.RED, "inside the square")
	_assert_color_near(img.get_pixel(0, 0), BG, "the frame corner is outside the shape")


## The export frame grows by ExportBounds' own slack, so the shape can never touch the frame edge --
## if it did, the SDF would have no room to encode distance and the edge would harden.
func test_render_keeps_slack_around_the_shape() -> void:
	var doc := _svg_square_doc(Vector2(1, 1), Vector2(3, 3), Color.RED)
	var bounds := ExportBounds.compute(doc)
	assert_lt(bounds.position.x, 1, "frame starts left of the shape")
	assert_gt(bounds.position.x + bounds.size.x, 3, "frame ends right of the shape")


func test_render_works_for_a_grid_document_too() -> void:
	var doc := _grid_square_doc(Color.GREEN)
	var bounds := ExportBounds.compute(doc)
	var img := AssetPreviewRenderer.render(doc, 16, BG)
	_assert_color_near(_pixel_at(img, bounds, 16, Vector2(2.5, 2.5)), Color.GREEN, "inside the face")
	_assert_color_near(img.get_pixel(0, 0), BG, "the frame corner is outside the shape")


func test_render_of_an_empty_document_is_all_background() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	var img := AssetPreviewRenderer.render(doc, 8, BG)
	assert_gt(img.get_width(), 0, "an empty document still renders a minimum frame")
	_assert_color_near(img.get_pixel(0, 0), BG, "nothing to paint")


func test_bake_reports_the_frame_and_both_control_images() -> void:
	var doc := _svg_square_doc(Vector2(1, 1), Vector2(3, 3), Color.RED)
	var baked := AssetPreviewRenderer.bake(doc)
	var bounds: Rect2i = baked["bounds"]
	var sdf: Image = baked["sdf"]
	var color: Image = baked["color"]
	assert_eq(bounds, ExportBounds.compute(doc), "the frame is ExportBounds', unmodified")
	assert_gt(sdf.get_width(), 0, "an sdf was baked")
	# Both images are the export's own: exact integer multiples of the packing dims -- the invariant that
	# lets the real export share one atlas packing between the two texture sets.
	var dims := GamePreviewRenderer.sdf_bake_dims(bounds.size.x, bounds.size.y)
	assert_eq(sdf.get_size(), Vector2i(dims["bake_w"], dims["bake_h"]) * GamePreviewRenderer.SDF_RENDER_MULTIPLIER,
			"the SDF is the SHIPPED one, at SDF_RENDER_MULTIPLIER")
	assert_eq(color.get_size(), Vector2i(dims["bake_w"], dims["bake_h"]) * GamePreviewRenderer.COLOR_BAKE_MULTIPLIER,
			"the colour page is at COLOR_BAKE_MULTIPLIER")


## px_per_cell is the OUTPUT scale only; it must not reach the bake, or a zoomed preview would show
## a differently-sampled shape rather than the same shape larger.
func test_output_scale_does_not_change_the_baked_geometry() -> void:
	var doc := _svg_square_doc(Vector2(1, 1), Vector2(3, 3), Color.RED)
	var small := AssetPreviewRenderer.render(doc, 8, BG)
	var large := AssetPreviewRenderer.render(doc, 32, BG)
	assert_eq(large.get_width(), small.get_width() * 4, "four times the pixels per cell")
	var bounds := ExportBounds.compute(doc)
	_assert_color_near(_pixel_at(small, bounds, 8, Vector2(2, 2)),
			_pixel_at(large, bounds, 32, Vector2(2, 2)), "the same cell reads the same color")


## `max_side` caps every image a bake test makes -- the SDF bake, the colour bake and the composite
## -- at that many pixels a side (CLAUDE.md "Headless render": 128 for any bake test).
func test_max_side_caps_every_image_and_still_paints_the_shape() -> void:
	var doc := _svg_square_doc(Vector2(1, 1), Vector2(30, 30), Color.RED)
	var baked := AssetPreviewRenderer.bake(doc, 64)
	assert_lt((baked["sdf"] as Image).get_width() - 1, 64)
	assert_lt((baked["color"] as Image).get_width() - 1, 64)
	var img := AssetPreviewRenderer.render(doc, 16, BG, 64)
	assert_lt(maxi(img.get_width(), img.get_height()) - 1, 64)
	_assert_color_near(img.get_pixel(img.get_width() / 2, img.get_height() / 2), Color.RED, "the middle")


## The Recycle Bin preview runs `render` in two halves (main-thread prepare, worker finish); the
## halves must be `render` itself, not a second copy that can drift.
func test_prepare_then_finish_render_is_render() -> void:
	var doc := _grid_square_doc(Color.RED)
	var whole := AssetPreviewRenderer.render(doc, 16, BG, 128)
	var prepared := AssetPreviewRenderer.prepare_render(doc, 16, 128)
	var split := AssetPreviewRenderer.finish_render(prepared, BG)
	assert_eq(split.get_size(), whole.get_size())
	assert_eq(split.get_data(), whole.get_data())


## Worker-safe: the finish half is what the Recycle Bin runs on a WorkerThreadPool task.
func test_finish_render_runs_on_a_worker() -> void:
	var doc := _grid_square_doc(Color.RED)
	var prepared := AssetPreviewRenderer.prepare_render(doc, 16, 128)
	var out: Array[Image] = []
	var tid := WorkerThreadPool.add_task(func() -> void: out.append(AssetPreviewRenderer.finish_render(prepared, BG)))
	WorkerThreadPool.wait_for_task_completion(tid)
	assert_size(out, 1)
	_assert_color_near(out[0].get_pixel(out[0].get_width() / 2, out[0].get_height() / 2), Color.RED, "the middle")


## End to end (HOLES.md "Bake"): a grid face's hole ring reaches the SDF bake, so the hole composites as the
## background -- transparent through the shape -- while the ring around it stays the shape's own colour.
func test_a_grid_holes_hole_is_transparent_in_the_render() -> void:
	var doc := AssetDocument.new()
	Fx.donut(doc, doc.layers.order()[0], Vector2i(1, 1), 12, 4, Color.RED)
	var bounds := ExportBounds.compute(doc)
	var img := AssetPreviewRenderer.render(doc, 8, BG, 128)
	var ppc := float(img.get_width()) / float(bounds.size.x)
	var hole_px := Vector2((7.0 - bounds.position.x) * ppc, (7.0 - bounds.position.y) * ppc)
	var ring_px := Vector2((3.0 - bounds.position.x) * ppc, (7.0 - bounds.position.y) * ppc)
	_assert_color_near(img.get_pixel(int(hole_px.x), int(hole_px.y)), BG, "the middle of the hole shows the background")
	_assert_color_near(img.get_pixel(int(ring_px.x), int(ring_px.y)), Color.RED, "the ring around it is the fill")
