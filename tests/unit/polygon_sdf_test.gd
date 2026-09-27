extends "res://tests/framework/test_case.gd"
## PolygonSdf: pure distance math, no Node/GPU needed — fully headless-testable, unlike the shader
## pass it feeds (see game_preview_renderer_test.gd's own header comment).

var SQUARE := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])


func test_polygon_signed_distance_negative_at_center() -> void:
	# Center of a 4x4 square is 2 units from every edge; inside -> negative.
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, 2), SQUARE), -2.0)


func test_polygon_signed_distance_positive_outside() -> void:
	# 1 unit directly above the top edge (y=0); outside -> positive.
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, -1), SQUARE), 1.0)


func test_polygon_signed_distance_zero_on_boundary() -> void:
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, 0), SQUARE), 0.0)


func test_polygon_signed_distance_degenerate_polygon_never_wins() -> void:
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, 2), PackedVector2Array([Vector2(0, 0)])), INF)


func test_union_signed_distance_picks_nearest_polygon() -> void:
	var far_square := PackedVector2Array([Vector2(100, 100), Vector2(104, 100), Vector2(104, 104), Vector2(100, 104)])
	var d := PolygonSdf.union_signed_distance(Vector2(2, 2), [SQUARE, far_square])
	assert_eq(d, -2.0)  # the near square's own signed distance wins the min()


func test_union_signed_distance_of_empty_list_is_infinite() -> void:
	assert_eq(PolygonSdf.union_signed_distance(Vector2(2, 2), []), INF)


## bake()/bake_color() precompute bboxes and pass them to union_signed_distance/nearest_polygon_index
## as a perf-only pruning hint (see PolygonSdf._bbox_distance_lower_bound's exactness proof) --
## these tests pass bboxes explicitly and assert IDENTICAL results to the no-bboxes case, covering
## exactly the scenario that pruning could break if the proof were wrong: two overlapping polygons
## where the pruned one would otherwise still need full evaluation.
func test_union_signed_distance_with_bboxes_matches_without_for_far_polygon() -> void:
	var far_square := PackedVector2Array([Vector2(100, 100), Vector2(104, 100), Vector2(104, 104), Vector2(100, 104)])
	var polys: Array[PackedVector2Array] = [SQUARE, far_square]
	var bboxes: Array[Rect2] = [Rect2(0, 0, 4, 4), Rect2(100, 100, 4, 4)]
	assert_eq(PolygonSdf.union_signed_distance(Vector2(2, 2), polys, bboxes), -2.0)


func test_union_signed_distance_with_bboxes_still_evaluates_both_when_p_inside_both_bboxes() -> void:
	# A point inside BOTH polygons -- both bboxes give a lower bound of 0 (no useful pruning bound),
	# so pruning must never skip either; min() must still see both real values. Inner is a strict
	# subset of outer, so the union's true boundary is outer's alone -- outer's own (more negative,
	# since p is farther from IT and inner contributes nothing new) distance correctly wins.
	var outer := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
	var inner := PackedVector2Array([Vector2(3, 3), Vector2(7, 3), Vector2(7, 7), Vector2(3, 7)])
	var polys: Array[PackedVector2Array] = [outer, inner]
	var bboxes: Array[Rect2] = [Rect2(0, 0, 10, 10), Rect2(3, 3, 4, 4)]
	assert_eq(PolygonSdf.union_signed_distance(Vector2(5, 5), polys, bboxes), -5.0)


func test_nearest_polygon_index_with_bboxes_matches_without() -> void:
	var far_square := PackedVector2Array([Vector2(100, 100), Vector2(104, 100), Vector2(104, 104), Vector2(100, 104)])
	var polys: Array[PackedVector2Array] = [SQUARE, far_square]
	var bboxes: Array[Rect2] = [Rect2(0, 0, 4, 4), Rect2(100, 100, 4, 4)]
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, -3), polys, bboxes), 0)
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(102, 102), polys, bboxes), 1)


func test_nearest_polygon_index_with_bboxes_topmost_containing_still_wins_on_overlap() -> void:
	var trunk := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 10), Vector2(0, 10)])
	var canopy := PackedVector2Array([Vector2(-2, -2), Vector2(10, -2), Vector2(10, 0.5), Vector2(-2, 0.5)])
	var polys: Array[PackedVector2Array] = [trunk, canopy]
	var bboxes: Array[Rect2] = [Rect2(0, 0, 4, 10), Rect2(-2, -2, 12, 2.5)]
	# Both bboxes contain (2, 0.25) -- pruning must not interfere with the topmost-wins rule.
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, 0.25), polys, bboxes), 1)


func test_bake_produces_requested_dimensions() -> void:
	var img := PolygonSdf.bake([SQUARE], 8, 6, 1.0)
	assert_eq(img.get_width(), 8)
	assert_eq(img.get_height(), 6)


func test_bake_center_pixel_encodes_well_below_half() -> void:
	# Cell (2,2)'s center (2.5,2.5) is deep inside SQUARE (signed distance -1.5) -> encoded < 0.5.
	var img := PolygonSdf.bake([SQUARE], 4, 4, 1.0)
	var enc: float = img.get_pixel(2, 2).r
	assert_lt(enc, 0.5)


func test_bake_far_outside_pixel_clamps_to_one() -> void:
	var wide := PolygonSdf.bake([SQUARE], 20, 20, 1.0)
	var far_enc: float = wide.get_pixel(19, 19).r
	assert_eq(far_enc, 1.0)


func test_bake_cell_size_scales_texel_to_world_mapping() -> void:
	# cell_size=0.5 -> texel (0,0)'s center samples world (0.25,0.25) instead of (0.5,0.5); at 8x8
	# resolution over the same 4x4-unit SQUARE that test_bake_center_pixel_encodes_well_below_half
	# covers at 4x4/cell_size=1.0, texel (4,4) (center (2.25,2.25)) is the equivalent "just inside"
	# sample point.
	var img := PolygonSdf.bake([SQUARE], 8, 8, 1.0, 0.5)
	var enc: float = img.get_pixel(4, 4).r
	assert_lt(enc, 0.5)


func test_bake_color_cell_size_scales_texel_to_world_mapping() -> void:
	var far_square := PackedVector2Array([Vector2(16, 0), Vector2(20, 0), Vector2(20, 4), Vector2(16, 4)])
	# Texel (8,1) at cell_size=1.0 (ignored) would sample world (8.5,1.5) -> closer to SQUARE (RED).
	# At cell_size=2.0 it samples world (17,3) -> inside far_square instead (BLUE) — a scaling bug
	# would silently pass RED here, so this (unlike a same-either-way pick) actually catches it.
	var img := PolygonSdf.bake_color([SQUARE, far_square], [Color.RED, Color.BLUE], 10, 2, 2.0)
	assert_eq(img.get_pixel(8, 1), Color(0, 0, 1, 1))


func test_nearest_polygon_index_of_empty_list_is_negative_one() -> void:
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, 2), []), -1)


func test_nearest_polygon_index_nearest_boundary_fallback_when_outside_all() -> void:
	var far_square := PackedVector2Array([Vector2(100, 100), Vector2(104, 100), Vector2(104, 104), Vector2(100, 104)])
	# Point outside both polygons; nearer to SQUARE's own boundary -> falls back to SQUARE.
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, -3), [SQUARE, far_square]), 0)


func test_nearest_polygon_index_containment_wins_over_boundary_proximity() -> void:
	# Regression test (DEVLOG 2026-07-18 (19)): a point genuinely inside a small polygon but near a
	# large NON-containing neighbor's own boundary must still resolve to the polygon that actually
	# contains it, not whichever edge happens to be geometrically closer -- the bug that deformed
	# the tree trunk asset (canopy "stole" trunk-interior pixels near their shared boundary).
	var trunk := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 10), Vector2(0, 10)])
	var canopy := PackedVector2Array([Vector2(-2, -2), Vector2(10, -2), Vector2(10, 0.5), Vector2(-2, 0.5)])
	# (2,1) is inside trunk only; canopy's bottom edge (y=0.5) is only 0.5 away -- closer than
	# trunk's own top edge (y=0, distance 1.0) -- so boundary-proximity-only would wrongly pick canopy.
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, 1), [trunk, canopy]), 0)


func test_nearest_polygon_index_topmost_containing_polygon_wins_on_overlap() -> void:
	var trunk := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 10), Vector2(0, 10)])
	var canopy := PackedVector2Array([Vector2(-2, -2), Vector2(10, -2), Vector2(10, 0.5), Vector2(-2, 0.5)])
	# (2,0.25) is inside BOTH -- canopy is later in doc/z-order (painter's algorithm: last-drawn
	# wins), matching CanvasView/FaceBoundarySampler's own paint order.
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, 0.25), [trunk, canopy]), 1)


func test_bake_color_produces_requested_dimensions() -> void:
	var img := PolygonSdf.bake_color([SQUARE], [Color.RED], 8, 6)
	assert_eq(img.get_width(), 8)
	assert_eq(img.get_height(), 6)


func test_bake_color_empty_polygons_is_fully_transparent() -> void:
	var img := PolygonSdf.bake_color([], [], 4, 4)
	assert_eq(img.get_pixel(0, 0), Color(0, 0, 0, 0))


func test_bake_color_with_pattern_image_samples_pattern_not_flat_color() -> void:
	var pattern := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pattern.set_pixel(0, 0, Color.RED)
	pattern.set_pixel(1, 0, Color.GREEN)
	pattern.set_pixel(0, 1, Color.BLUE)
	pattern.set_pixel(1, 1, Color.YELLOW)
	var patterns: Array[Image] = [pattern]
	var scales: Array[float] = [2.0]
	var img := PolygonSdf.bake_color([SQUARE], [Color.WHITE], 4, 4, 1.0, patterns, scales)
	assert_eq(img.get_pixel(0, 0), Color.RED)
	assert_eq(img.get_pixel(1, 0), Color.GREEN)
	assert_eq(img.get_pixel(0, 1), Color.BLUE)


func test_bake_color_pattern_uv_wraps_at_tile_boundary() -> void:
	var pattern := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pattern.set_pixel(0, 0, Color.RED)
	pattern.set_pixel(1, 0, Color.GREEN)
	pattern.set_pixel(0, 1, Color.BLUE)
	pattern.set_pixel(1, 1, Color.YELLOW)
	var patterns: Array[Image] = [pattern]
	var scales: Array[float] = [2.0]
	var img := PolygonSdf.bake_color([SQUARE], [Color.WHITE], 4, 4, 1.0, patterns, scales)
	# Texel (2,0) is one full 2-unit tile past texel (0,0) -- the pattern repeats, so it reads the
	# same RED corner again instead of running off the 2x2 source image.
	assert_eq(img.get_pixel(2, 0), Color.RED)


## `uv_offsets` (TerrainWrap's own compensation for a wrapped duplicate polygon) shifts which part
## of the pattern a given world point samples -- same texel that reads GREEN with no offset (see
## test_bake_color_pattern_uv_wraps_at_tile_boundary above) reads RED once shifted by one full
## pattern pixel's worth of world space at this scale (pattern tiling=2.0, a 2x2 source image, so 1
## world unit == 1 pattern pixel here).
func test_bake_color_uv_offsets_shifts_pattern_sampling() -> void:
	var pattern := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pattern.set_pixel(0, 0, Color.RED)
	pattern.set_pixel(1, 0, Color.GREEN)
	pattern.set_pixel(0, 1, Color.BLUE)
	pattern.set_pixel(1, 1, Color.YELLOW)
	var patterns: Array[Image] = [pattern]
	var scales: Array[float] = [2.0]
	var uv_offsets: Array[Vector2] = [Vector2(1.0, 0.0)]
	var img := PolygonSdf.bake_color([SQUARE], [Color.WHITE], 4, 4, 1.0, patterns, scales, [], uv_offsets)
	assert_eq(img.get_pixel(1, 0), Color.RED)


## Omitting `uv_offsets` entirely must reproduce today's behavior byte-for-byte -- every polygon
## samples at its own unshifted world point, same as before this parameter existed.
func test_bake_color_omitted_uv_offsets_matches_previous_behavior() -> void:
	var pattern := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pattern.set_pixel(0, 0, Color.RED)
	pattern.set_pixel(1, 0, Color.GREEN)
	var patterns: Array[Image] = [pattern]
	var scales: Array[float] = [2.0]
	var img := PolygonSdf.bake_color([SQUARE], [Color.WHITE], 4, 4, 1.0, patterns, scales)
	assert_eq(img.get_pixel(1, 0), Color.GREEN)


func test_bake_color_null_pattern_entry_falls_back_to_flat_color() -> void:
	var patterns: Array[Image] = [null]
	var scales: Array[float] = [2.0]
	var img := PolygonSdf.bake_color([SQUARE], [Color.RED], 4, 4, 1.0, patterns, scales)
	assert_eq(img.get_pixel(0, 0), Color(1, 0, 0, 1))


func test_bake_color_omitted_pattern_args_matches_previous_behavior() -> void:
	var img := PolygonSdf.bake_color([SQUARE], [Color.RED], 4, 4)
	assert_eq(img.get_pixel(0, 0), Color(1, 0, 0, 1))


func test_bake_color_paint_callable_overrides_flat_color() -> void:
	var paint: Array[Callable] = [func(p: Vector2) -> Color: return Color(p.x / 4.0, 0.0, 0.0, 1.0)]
	var img := PolygonSdf.bake_color([SQUARE], [Color.BLUE], 4, 4, 1.0, [], [], paint)
	# Texel (2,2)'s own world point (2.5,2.5) -> the closure's r channel should be 2.5/4.0 (allowing
	# for RGBA8's own 1/255 quantization).
	assert_lt(absf(img.get_pixel(2, 2).r - 2.5 / 4.0), 0.01)
	assert_eq(img.get_pixel(2, 2).b, 0.0)  # not the flat BLUE fallback


## When BOTH a valid paint callable AND a pattern image apply to the same face (a gradient-tinted
## face with a linked hand-painted texture, 2026-08-18 -- see CLAUDE.md "Hand-painted texture
## fill"), they COMPOSITE: the pattern is sampled, then multiplied component-wise by paint's color
## at that point -- reverses the old "paint wins outright" priority this same scenario used to hit
## (back when a face could never actually have both set at once).
func test_bake_color_paint_and_pattern_composite_when_both_present() -> void:
	var pattern := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pattern.fill(Color.GREEN)  # (0, 1, 0, 1)
	var patterns: Array[Image] = [pattern]
	var scales: Array[float] = [2.0]
	var paint: Array[Callable] = [func(_p: Vector2) -> Color: return Color.RED]  # (1, 0, 0, 1)
	var img := PolygonSdf.bake_color([SQUARE], [Color.BLUE], 4, 4, 1.0, patterns, scales, paint)
	# component-wise GREEN * RED = BLACK (opaque) -- neither channel survives the multiply.
	assert_eq(img.get_pixel(0, 0), Color(0, 0, 0, 1))


## The real-world shape of the composite above: AtlasExportCoordinator bakes a gradient-tinted
## face's pattern NEUTRAL (white) specifically so this multiply reproduces the tint exactly, with
## no darkening from the pattern's own color.
func test_bake_color_neutral_white_pattern_reproduces_paint_color_exactly() -> void:
	var pattern := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pattern.fill(Color.WHITE)
	var patterns: Array[Image] = [pattern]
	var scales: Array[float] = [2.0]
	var paint: Array[Callable] = [func(_p: Vector2) -> Color: return Color(0.2, 0.4, 0.6, 1.0)]
	var img := PolygonSdf.bake_color([SQUARE], [Color.BLUE], 4, 4, 1.0, patterns, scales, paint)
	assert_eq(img.get_pixel(0, 0), Color(0.2, 0.4, 0.6, 1.0))


func test_bake_color_omitted_paint_arg_matches_previous_behavior() -> void:
	var img := PolygonSdf.bake_color([SQUARE], [Color.RED], 4, 4)
	assert_eq(img.get_pixel(0, 0), Color(1, 0, 0, 1))


## An entry that isn't a valid Callable (the default-constructed `Callable()`, what a caller pads a
## short `paint` array with) falls back to flat color exactly like a missing/short array does --
## `Callable` has no `null`, so this guards the `.is_valid()` check specifically, not `!= null`.
func test_bake_color_invalid_callable_entry_falls_back_to_flat_color() -> void:
	var paint: Array[Callable] = [Callable()]
	var img := PolygonSdf.bake_color([SQUARE], [Color.RED], 4, 4, 1.0, [], [], paint)
	assert_eq(img.get_pixel(0, 0), Color(1, 0, 0, 1))


## The 2026-08-16 dark-fringe fix: a `paint` callable returning a partially-transparent color (a real
## gradient stop, e.g. EdgeGradient's tip_fade) must be stored PREMULTIPLIED (rgb * a), not straight —
## `GamePreviewRenderer`'s shader relies on this to keep filter_linear from bleeding a transparent
## texel's own arbitrary underlying RGB into a neighboring opaque one (DEVLOG (10)'s old bug,
## reintroduced by real per-pixel alpha and fixed the same general way — see that file's own doc
## comment and DEVLOG 2026-08-16).
func test_bake_color_stores_paint_alpha_premultiplied() -> void:
	var paint: Array[Callable] = [func(_p: Vector2) -> Color: return Color(1.0, 0.4, 0.2, 0.5)]
	var img := PolygonSdf.bake_color([SQUARE], [Color.BLUE], 4, 4, 1.0, [], [], paint)
	var got := img.get_pixel(0, 0)
	assert_lt(absf(got.r - 0.5), 0.01)   # 1.0 * 0.5
	assert_lt(absf(got.g - 0.2), 0.01)   # 0.4 * 0.5
	assert_lt(absf(got.b - 0.1), 0.01)   # 0.2 * 0.5
	assert_lt(absf(got.a - 0.5), 0.01)   # alpha itself stays straight


## A fully-transparent paint result must premultiply down to (0,0,0,0) regardless of its own nominal
## RGB -- this specific case (an arbitrary-colored but wholly-invisible texel) is exactly what used to
## bleed a dark/wrong-colored fringe into a neighboring opaque texel under bilinear filtering.
func test_bake_color_fully_transparent_paint_premultiplies_to_black() -> void:
	var paint: Array[Callable] = [func(_p: Vector2) -> Color: return Color(1.0, 1.0, 1.0, 0.0)]
	var img := PolygonSdf.bake_color([SQUARE], [Color.BLUE], 4, 4, 1.0, [], [], paint)
	assert_eq(img.get_pixel(0, 0), Color(0, 0, 0, 0))


func test_bake_color_picks_nearest_faces_own_color_not_a_blend() -> void:
	var far_square := PackedVector2Array([Vector2(16, 0), Vector2(20, 0), Vector2(20, 4), Vector2(16, 4)])
	var img := PolygonSdf.bake_color([SQUARE, far_square], [Color.RED, Color.BLUE], 20, 4)
	# Deep inside SQUARE -> RED, no blend toward BLUE or toward transparent.
	assert_eq(img.get_pixel(2, 2), Color(1, 0, 0, 1))
	# Deep inside far_square -> BLUE.
	assert_eq(img.get_pixel(18, 2), Color(0, 0, 1, 1))
	# Just outside SQUARE (closer to it than to far_square) still reads SQUARE's own RED, not
	# transparent/black — this is the whole point: color never degrades near a boundary.
	assert_eq(img.get_pixel(5, 2), Color(1, 0, 0, 1))


## --- Hole subtraction (added for the SVG asset kind) --------------------------------------------
## A letter counter or donut middle cannot be drawn by a union of polygons. `holes[i]` is subtracted
## from `polygons[i]` PER SHAPE -- see .claude/docs/SVG_ASSETS.md.

func _ring(a: Vector2, b: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])


func test_omitting_holes_reproduces_the_previous_behaviour_exactly() -> void:
	# Every pre-existing caller passes no holes; the added parameter must change nothing for them.
	var polys: Array[PackedVector2Array] = [_ring(Vector2.ZERO, Vector2(10, 10))]
	var p := Vector2(5, 5)
	assert_eq(PolygonSdf.union_signed_distance(p, polys),
		PolygonSdf.union_signed_distance(p, polys, [], []))


func test_a_point_inside_a_hole_reads_as_outside_the_shape() -> void:
	var polys: Array[PackedVector2Array] = [_ring(Vector2.ZERO, Vector2(10, 10))]
	var holes: Array = [[_ring(Vector2(3, 3), Vector2(7, 7))]]
	assert_lt(PolygonSdf.union_signed_distance(Vector2(5, 5), polys), 0.0)
	assert_gt(PolygonSdf.union_signed_distance(Vector2(5, 5), polys, [], holes), 0.0)


func test_the_band_between_hole_and_edge_stays_inside() -> void:
	var polys: Array[PackedVector2Array] = [_ring(Vector2.ZERO, Vector2(10, 10))]
	var holes: Array = [[_ring(Vector2(3, 3), Vector2(7, 7))]]
	assert_lt(PolygonSdf.union_signed_distance(Vector2(1.5, 5), polys, [], holes), 0.0)


func test_distance_at_a_hole_rim_is_the_true_distance_to_that_rim() -> void:
	# What keeps a hole's edge as crisp as the silhouette's, rather than smeared.
	var polys: Array[PackedVector2Array] = [_ring(Vector2.ZERO, Vector2(10, 10))]
	var holes: Array = [[_ring(Vector2(3, 3), Vector2(7, 7))]]
	var d := PolygonSdf.union_signed_distance(Vector2(5, 4), polys, [], holes)
	assert_lt(absf(d - 1.0), 0.001)


func test_a_hole_does_not_punch_through_an_unrelated_shape_beneath_it() -> void:
	# The reason subtraction is per shape and not a second global union: shape 0 is a plain disc that
	# happens to sit under shape 1's hole.
	var polys: Array[PackedVector2Array] = [
		_ring(Vector2(2, 2), Vector2(8, 8)),
		_ring(Vector2.ZERO, Vector2(10, 10)),
	]
	var holes: Array = [[], [_ring(Vector2(3, 3), Vector2(7, 7))]]
	assert_lt(PolygonSdf.union_signed_distance(Vector2(5, 5), polys, [], holes), 0.0)


func test_several_holes_in_one_shape_all_subtract() -> void:
	var polys: Array[PackedVector2Array] = [_ring(Vector2.ZERO, Vector2(20, 10))]
	var holes: Array = [[_ring(Vector2(2, 2), Vector2(6, 8)), _ring(Vector2(12, 2), Vector2(16, 8))]]
	assert_gt(PolygonSdf.union_signed_distance(Vector2(4, 5), polys, [], holes), 0.0)
	assert_gt(PolygonSdf.union_signed_distance(Vector2(14, 5), polys, [], holes), 0.0)
	assert_lt(PolygonSdf.union_signed_distance(Vector2(9, 5), polys, [], holes), 0.0)


func test_nearest_polygon_index_skips_a_shape_at_a_point_inside_its_hole() -> void:
	# The colour pass must agree with the distance pass, or the hole rim fringes with the holed
	# shape's own colour.
	var polys: Array[PackedVector2Array] = [
		_ring(Vector2(2, 2), Vector2(8, 8)),
		_ring(Vector2.ZERO, Vector2(10, 10)),
	]
	var holes: Array = [[], [_ring(Vector2(3, 3), Vector2(7, 7))]]
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(5, 5), polys, [], holes), 0)
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(5, 5), polys), 1)


func test_bake_renders_a_hole_as_outside() -> void:
	var polys: Array[PackedVector2Array] = [_ring(Vector2.ZERO, Vector2(10, 10))]
	var holes: Array = [[_ring(Vector2(3, 3), Vector2(7, 7))]]
	var img := PolygonSdf.bake(polys, 10, 10, 4.0, 1.0, holes)
	# Encoding is 0.5 at the boundary, below 0.5 inside, above outside.
	assert_gt(img.get_pixel(5, 5).r, 0.5, "the hole centre must encode as outside")
	assert_lt(img.get_pixel(1, 5).r, 0.5, "the band must still encode as inside")


func test_bake_color_leaves_a_hole_to_whatever_lies_beneath() -> void:
	var polys: Array[PackedVector2Array] = [
		_ring(Vector2(2, 2), Vector2(8, 8)),
		_ring(Vector2.ZERO, Vector2(10, 10)),
	]
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var holes: Array = [[], [_ring(Vector2(3, 3), Vector2(7, 7))]]
	var img := PolygonSdf.bake_color(polys, colors, 10, 10, 1.0, [], [], [], [], holes)
	assert_gt(img.get_pixel(5, 5).r, 0.5, "should show the shape underneath, not the holed one")
	assert_lt(img.get_pixel(5, 5).b, 0.5)


## Two abutting rectangles sharing a vertical seam at world x=1.75 -- deliberately NOT on a coarse
## texel edge, so where the bake puts the seam reveals which grid actually resolved it.
func _seam_polygons(seam_x: float) -> Array[PackedVector2Array]:
	return [
		PackedVector2Array([Vector2(0, 0), Vector2(seam_x, 0), Vector2(seam_x, 1), Vector2(0, 1)]),
		PackedVector2Array([Vector2(seam_x, 0), Vector2(4, 0), Vector2(4, 1), Vector2(seam_x, 1)]),
	]


func test_bake_color_defaults_to_one_hard_winner_per_texel() -> void:
	# The historical behaviour every prior caller relies on: no blending anywhere, seam included.
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var img := PolygonSdf.bake_color(_seam_polygons(1.6), colors, 4, 1)
	for x in 4:
		var c := img.get_pixel(x, 0)
		assert_true(c == Color(1, 0, 0, 1) or c == Color(0, 0, 1, 1),
			"texel %d blended without being asked to: %s" % [x, c])


func test_bake_color_edge_samples_blends_only_the_seam_texel() -> void:
	# Texel 1 spans world x 1..2, so the seam at 1.6 crosses it; its 2x2 sub-samples land at x=1.25
	# (red) and x=1.75 (blue) -> a half-and-half average. Its neighbours are wholly one side each,
	# and must stay EXACTLY their own colour: only seam texels pay for antialiasing.
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var img := PolygonSdf.bake_color(_seam_polygons(1.6), colors, 4, 1, 1.0, [], [], [], [], [], 2)
	var seam := img.get_pixel(1, 0)
	assert_gt(seam.r, 0.4)
	assert_lt(seam.r, 0.6)
	assert_gt(seam.b, 0.4)
	assert_lt(seam.b, 0.6)
	assert_eq(img.get_pixel(0, 0), Color(1, 0, 0, 1), "a texel away from the seam must not soften")
	assert_eq(img.get_pixel(3, 0), Color(0, 0, 1, 1))


func test_bake_color_edge_samples_average_premultiplied() -> void:
	# A transparent polygon's own RGB must never leak into the average -- the same reason the stored
	# form is premultiplied at all (DEVLOG (10)'s dark fringe). Blending an opaque WHITE against a
	# transparent WHITE gives (0.5, 0.5, 0.5, 0.5) premultiplied, i.e. still white once the shader
	# un-premultiplies -- not the 0.75-alpha grey a straight-alpha average would store.
	var colors: Array[Color] = [Color(1, 1, 1, 1), Color(1, 1, 1, 0)]
	var img := PolygonSdf.bake_color(_seam_polygons(1.6), colors, 4, 1, 1.0, [], [], [], [], [], 2)
	var seam := img.get_pixel(1, 0)
	assert_gt(seam.a, 0.4)
	assert_lt(seam.a, 0.6)
	assert_true(absf(seam.r - seam.a) < 0.01, "premultiplied white stays rgb == alpha, got %s" % seam)


func test_bake_color_upscale_produces_a_finer_image_of_the_same_area() -> void:
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var img := PolygonSdf.bake_color(_seam_polygons(1.75), colors, 4, 1, 1.0, [], [], [], [], [], 2, 4)
	assert_eq(img.get_size(), Vector2i(16, 4))


func test_bake_color_upscale_resolves_the_seam_on_the_fine_grid() -> void:
	# The fast path used to bake coarse and Image.resize(INTERPOLATE_NEAREST) up, which snapped this
	# seam to the nearest COARSE texel edge (world x=2.0, fine texel 8). Resolving inside the seam
	# texel puts it where it belongs, at 1.75 -- fine texel 7 (world 1.75..2.0) is already blue.
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var img := PolygonSdf.bake_color(_seam_polygons(1.75), colors, 4, 1, 1.0, [], [], [], [], [], 2, 4)
	assert_eq(img.get_pixel(6, 0), Color(1, 0, 0, 1), "world 1.5..1.75 is still the left polygon")
	assert_eq(img.get_pixel(7, 0), Color(0, 0, 1, 1), "world 1.75..2.0 belongs to the right polygon")
	var coarse := PolygonSdf.bake_color(_seam_polygons(1.75), colors, 4, 1)
	coarse.resize(16, 4, Image.INTERPOLATE_NEAREST)
	assert_eq(coarse.get_pixel(7, 0), Color(1, 0, 0, 1), "the old nearest upscale really did snap it")


func test_bake_color_upscale_without_edge_samples_matches_the_old_nearest_upscale() -> void:
	# edge_samples defaults to 1 = no seam refinement at all, so `upscale` alone must reproduce the
	# Image.resize(INTERPOLATE_NEAREST) the fast path used to do by hand, texel for texel.
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var img := PolygonSdf.bake_color(_seam_polygons(1.75), colors, 4, 1, 1.0, [], [], [], [], [], 1, 4)
	var coarse := PolygonSdf.bake_color(_seam_polygons(1.75), colors, 4, 1)
	coarse.resize(16, 4, Image.INTERPOLATE_NEAREST)
	for y in 4:
		for x in 16:
			assert_eq(img.get_pixel(x, y), coarse.get_pixel(x, y), "texel (%d,%d)" % [x, y])


## A seam is a segment two polygons share with their interiors on OPPOSITE sides -- abutting. The
## same segment with both interiors on one side (two shapes stacked) is no seam.
func test_seam_masks_flag_only_an_abutting_shared_segment() -> void:
	var left := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var right := PackedVector2Array([Vector2(4, 4), Vector2(8, 4), Vector2(8, 0), Vector2(4, 0)])  # other winding
	var masks := PolygonSdf.seam_masks([left, right] as Array[PackedVector2Array])
	assert_eq((masks[0] as Array)[0], PackedByteArray([0, 1, 0, 0]))  # left's side (4,0)->(4,4)
	assert_eq((masks[1] as Array)[0], PackedByteArray([0, 0, 0, 1]))  # right's side (4,0)->(4,4)
	var stacked := PolygonSdf.seam_masks([left, left.duplicate()] as Array[PackedVector2Array])
	assert_eq((stacked[0] as Array)[0], PackedByteArray([0, 0, 0, 0]))


## Two shapes meeting edge to edge bake as one: a texel centred ON the seam reads deep inside, where
## the plain min-of-shapes read exactly 0 there -- the hairline crack a flush trim used to leave.
func test_bake_does_not_crack_along_an_abutting_seam() -> void:
	var left := PackedVector2Array([Vector2(0, 0), Vector2(4.5, 0), Vector2(4.5, 5), Vector2(0, 5)])
	var right := PackedVector2Array([Vector2(4.5, 0), Vector2(9, 0), Vector2(9, 5), Vector2(4.5, 5)])
	var img := PolygonSdf.bake([left, right] as Array[PackedVector2Array], 10, 6, 1.0)
	assert_lt(img.get_pixel(4, 2).r, 0.05)  # centre (4.5, 2.5) sits on the seam
	# The silhouette is unchanged: the outer rim still crosses 0.5 exactly where it did.
	var alone := PolygonSdf.bake([left] as Array[PackedVector2Array], 10, 6, 1.0)
	assert_eq(img.get_pixel(0, 2), alone.get_pixel(0, 2))
	var right_alone := PolygonSdf.bake([right] as Array[PackedVector2Array], 10, 6, 1.0)
	assert_eq(img.get_pixel(9, 5), right_alone.get_pixel(9, 5))


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.01


## A see-through face composites OVER the face beneath it, as the canvas draws it -- it used to replace
## it, which baked a translucent shading blob as a hole onto the game's ground.
func test_bake_color_composites_a_see_through_face_over_the_one_beneath() -> void:
	var polys: Array[PackedVector2Array] = [SQUARE,
		PackedVector2Array([Vector2(1, 1), Vector2(3, 1), Vector2(3, 3), Vector2(1, 3)])]
	var colors: Array[Color] = [Color(1, 0, 0, 1), Color(0, 0, 1, 0.5)]
	var c := PolygonSdf.bake_color(polys, colors, 4, 4).get_pixel(1, 1)  # centre (1.5, 1.5): both
	assert_eq(c.a, 1.0, "opaque red beneath covers it")
	assert_true(_near(c.r, 0.5) and _near(c.b, 0.5), "half blue over red, got %s" % c)
	var alone := PolygonSdf.bake_color(polys, colors, 4, 4).get_pixel(0, 0)
	assert_eq(alone, Color(1, 0, 0, 1), "only the red face shows at (0.5, 0.5)")


## A see-through face over nothing stays see-through (premultiplied).
func test_bake_color_keeps_a_see_through_face_over_nothing_translucent() -> void:
	var colors: Array[Color] = [Color(0, 0, 1, 0.5)]
	var c := PolygonSdf.bake_color([SQUARE], colors, 4, 4).get_pixel(1, 1)
	assert_true(_near(c.a, 0.5) and _near(c.b, 0.5), "got %s" % c)


## `opacity` multiplies a polygon's alpha on top of its own colour -- a layer's opacity.
func test_bake_color_opacity_scales_alpha() -> void:
	var colors: Array[Color] = [Color.RED]
	var c := PolygonSdf.bake_color([SQUARE], colors, 4, 4, 1.0, [], [], [], [], [], 1, 1,
		PackedFloat32Array([0.25])).get_pixel(1, 1)
	assert_true(_near(c.a, 0.25) and _near(c.r, 0.25), "got %s" % c)


## A strip thinner than a coarse texel, lying between two coarse centres, is invisible to the
## neighbour comparison; the footprint test must still resolve it on the fine grid.
func test_bake_color_upscale_keeps_a_detail_thinner_than_a_coarse_texel() -> void:
	var polys: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0, 0), Vector2(8, 0), Vector2(8, 8), Vector2(0, 8)]),
		PackedVector2Array([Vector2(3.05, 0), Vector2(3.2, 0), Vector2(3.2, 8), Vector2(3.05, 8)]),
	]
	var colors: Array[Color] = [Color.RED, Color.BLUE]
	var img := PolygonSdf.bake_color(polys, colors, 8, 8, 1.0, [], [], [], [], [], 2, 4)
	var c := img.get_pixel(12, 16)  # world x 3.0..3.25: sub-samples at 3.0625 and 3.1875, both blue
	assert_gt(c.b, 0.9, "the strip must survive the fast path, got %s" % c)
	assert_eq(img.get_pixel(4, 16), Color(1, 0, 0, 1), "far from it nothing changes")


## Outside every shape the nearest BOUNDARY wins, holes included: a point in an empty counter right
## by its rim takes the holed shape's colour, not that of a dot deeper in the counter whose distance
## merely beats the holed shape's far OUTER ring.
func test_nearest_polygon_index_counts_a_hole_rim_as_boundary() -> void:
	var polys: Array[PackedVector2Array] = [
		_ring(Vector2.ZERO, Vector2(10, 10)),
		_ring(Vector2(4.5, 4.5), Vector2(5.5, 5.5)),
	]
	var holes: Array = [[_ring(Vector2(2, 2), Vector2(8, 8))], []]
	var p := Vector2(5, 2.3)  # 0.3 from the hole rim, 2.2 from the dot, 2.3 from the outer ring
	assert_eq(PolygonSdf.nearest_polygon_index(p, polys, [], holes), 0)
	var index := PolygonIndex.new(polys, holes, 1.0)
	assert_eq(index.stack(p), PackedInt32Array([0]))


## Float noise either side of a rounding boundary must still meet -- including one endpoint straddling
## each of the two offset grids the old key used, which matched in neither.
func test_seam_masks_match_through_float_noise_at_every_endpoint() -> void:
	var left := PackedVector2Array([Vector2(0, 0), Vector2(1.000049, 0), Vector2(1.0, 1.99999), Vector2(0, 2)])
	var right := PackedVector2Array([Vector2(1.000051, 0), Vector2(3, 0), Vector2(3, 2), Vector2(1.0, 2.00001)])
	var masks := PolygonSdf.seam_masks([left, right] as Array[PackedVector2Array])
	assert_eq((masks[0] as Array)[0], PackedByteArray([0, 1, 0, 0]))
	assert_eq((masks[1] as Array)[0], PackedByteArray([0, 0, 0, 1]))
