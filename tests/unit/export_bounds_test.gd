extends "res://tests/framework/test_case.gd"
## ExportBounds: tile_period>0 short-circuits to the exact declared period (byte-identical to the
## old fixed-canvas behavior); a freeform (tile_period==0) doc computes its export region from real
## geometry — vertex hull + curved-edge sample overshoot, padded by half the widest stroke width
## plus flat slack, rounded outward to whole cells.


func test_tile_period_short_circuits_ignoring_geometry() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 16
	doc.vertices.add(Vector2i(100, 100))  # far outside [0,16] -- must be ignored entirely
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(0, 0, 16, 16))


func test_empty_freeform_doc_falls_back_to_minimal_region() -> void:
	var doc := AssetDocument.new()
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(0, 0, ExportBounds.EMPTY_FALLBACK_CELLS, ExportBounds.EMPTY_FALLBACK_CELLS))


## No edges -> zero stroke-width padding, just the flat SLACK_CELLS(1) margin on a degenerate
## (0-height) straight hull.
func test_bbox_position_reflects_content_left_of_origin() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(-5, -3))
	doc.vertices.add(Vector2i(-1, -3))
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(-6, -4, 6, 2))


## A curved edge's sampled bow pushes the bbox past what the straight vertex hull alone would give —
## compared directly against the same edge left straight.
func test_bbox_widened_by_curved_edge_bow() -> void:
	var straight_doc := AssetDocument.new()
	var sv1 := straight_doc.vertices.add(Vector2i(0, 0))
	var sv2 := straight_doc.vertices.add(Vector2i(4, 0))
	straight_doc.edges.add(sv1, sv2, straight_doc.layers.order()[0], Color.BLACK, 1)
	var straight_bounds := ExportBounds.compute(straight_doc)
	assert_eq(straight_bounds, Rect2i(-2, -2, 8, 4))

	var curved_doc := AssetDocument.new()
	var v1 := curved_doc.vertices.add(Vector2i(0, 0))
	var v2 := curved_doc.vertices.add(Vector2i(4, 0))
	var eid := curved_doc.edges.add(v1, v2, curved_doc.layers.order()[0], Color.BLACK, 1)
	var e := curved_doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 4)  # bows the chord midpoint from (2,0) toward (2,4) -- peak curve y = 2
	var curved_bounds := ExportBounds.compute(curved_doc)
	assert_eq(curved_bounds, Rect2i(-2, -2, 8, 6))
	assert_gt(curved_bounds.size.y, straight_bounds.size.y)


## Padding is half the widest edge's stroke width (already grid-cell units, same as the width value
## itself -- no px_per_cell conversion needed anymore) plus the flat SLACK_CELLS margin. A 2.0-cell-
## wide stroke -> exactly 1 cell of half-width padding, chosen so the total (1.0 + SLACK_CELLS 1.0
## = 2.0) is a whole number with no rounding slack.
func test_padding_scales_with_widest_edge_width() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 10
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 2.0)
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(-2, -2, 14, 4))


func test_translate_shifts_every_polygon_point() -> void:
	var polygons: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 2)]),
		PackedVector2Array([Vector2(5, 5), Vector2(6, 5)]),
	]
	var shifted := ExportBounds.translate(polygons, Vector2(-1, -2))
	assert_eq(shifted[0], PackedVector2Array([Vector2(-1, -2), Vector2(1, -2), Vector2(1, 0)]))
	assert_eq(shifted[1], PackedVector2Array([Vector2(4, 3), Vector2(5, 3)]))
