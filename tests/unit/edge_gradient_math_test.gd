extends "res://tests/framework/test_case.gd"
## Pure per-point stroke-gradient color math (`EdgeGradientMath`) -- relocated from
## `canvas_view_test.gd` (2026-08-16) when the math itself was lifted out of `CanvasView` so both the
## live canvas and the game-atlas bake share one implementation. These test the functions directly,
## with no `CanvasView` instance needed at all.


## --- cross_track_t ------------------------------------------------------------------------------

## Regression: an earlier version projected onto a single fixed axis through the edge's own midpoint
## -- correct near the midpoint, but on a bent centerline a point far along the bend (even one
## sitting exactly ON the centerline) picked up whatever t that one infinite-line projection gave it,
## smearing the gradient length-wise along the whole bend instead of banding across the stroke's own
## width everywhere. Coloring is purely LOCAL: nearest-point-on-centerline + perpendicular offset
## there, so any point on the centerline itself always reads as the middle stop, however far along a
## bend it sits.
func test_cross_track_t_follows_a_bent_centerline_not_a_single_axis() -> void:
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	assert_lt(absf(EdgeGradientMath.cross_track_t(Vector2(5, 0), centerline, 4.0) - 0.5), 0.001)
	assert_lt(absf(EdgeGradientMath.cross_track_t(Vector2(10, 9), centerline, 4.0) - 0.5), 0.001)


func test_cross_track_t_offset_perpendicular_to_local_segment() -> void:
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	assert_gt(EdgeGradientMath.cross_track_t(Vector2(5, 2), centerline, 4.0), 0.9)
	assert_lt(EdgeGradientMath.cross_track_t(Vector2(5, -2), centerline, 4.0), 0.1)


## --- edge_gradient_colors -------------------------------------------------------------------------

func test_edge_gradient_colors_clamps_beyond_half_width() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var pts := PackedVector2Array([Vector2(5, -20), Vector2(5, 20)])  # far beyond half-width on either side
	var colors := EdgeGradientMath.edge_gradient_colors(pts, eg, centerline, 4.0)
	assert_eq(colors[0], Color.RED)
	assert_eq(colors[1], Color.BLUE)


func test_edge_gradient_colors_degenerate_centerline_falls_back_to_midpoint() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var colors := EdgeGradientMath.edge_gradient_colors(PackedVector2Array([Vector2(5, 5)]), eg, PackedVector2Array([Vector2(5, 5)]), 4.0)
	var col := colors[0]
	assert_lt(absf(col.r - 0.5), 0.01)
	assert_lt(absf(col.g - 0.0), 0.01)
	assert_lt(absf(col.b - 0.5), 0.01)


## --- dist_to_nearest_corner + tip_fade ------------------------------------------------------------

func test_dist_to_nearest_corner_picks_the_closer_end_for_a_point_on_the_line() -> void:
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	assert_eq(EdgeGradientMath.dist_to_nearest_corner(Vector2(2, 0), centerline), 2.0)
	assert_eq(EdgeGradientMath.dist_to_nearest_corner(Vector2(8, 0), centerline), 2.0)
	assert_eq(EdgeGradientMath.dist_to_nearest_corner(Vector2(5, 0), centerline), 5.0)


## The key difference from an arc-length metric: a point sitting OFF the centerline (e.g. a rail
## point, offset sideways by the stroke's own half-width) is genuinely CLOSER (straight-line) to the
## corner vertex than its arc-length-projected position would suggest -- this is what makes the
## fade's iso-contours circular instead of flat horizontal bands.
func test_dist_to_nearest_corner_is_euclidean_not_arc_length_for_an_off_axis_point() -> void:
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	# 3-4-5 triangle: straight-line distance to (0,0) is 5, but an arc-length metric would have
	# projected this point onto the line at x=3 (a shorter, and different, arc-length-only distance).
	assert_eq(EdgeGradientMath.dist_to_nearest_corner(Vector2(3, 4), centerline), 5.0)


func test_tip_fade_off_leaves_a_straight_edge_uniform_along_its_length() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	# Same cross-track offset (y=2, half-width 2 -> t=1.0) at both a corner and the middle -- with
	# tip_fade off, both must land on the exact same color (no length-wise variation at all).
	var colors := EdgeGradientMath.edge_gradient_colors(
		PackedVector2Array([Vector2(0, 2), Vector2(5, 2), Vector2(10, 2)]), eg, centerline, 4.0)
	assert_eq(colors[0], colors[1])
	assert_eq(colors[1], colors[2])


func test_tip_fade_on_blends_corner_toward_first_stop_but_leaves_middle_untouched() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	eg.tip_fade = true
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(20, 0)])  # long enough the middle sits well outside the fade region
	# Both points sit exactly ON the centerline (cross_t = 0.5, the gradient's own middle sample) --
	# isolates the length-wise fade from any cross-track difference.
	var colors := EdgeGradientMath.edge_gradient_colors(
		PackedVector2Array([Vector2(0, 0), Vector2(10, 0)]), eg, centerline, 4.0)  # corner vs. middle
	assert_eq(colors[0], Color.WHITE)  # right at the corner: fully faded to the first stop
	assert_eq(colors[1], eg.to_gradient().sample(0.5))  # untouched, well outside the fade region


## Regression coverage for the "witch hat" bug: with an arc-length metric, a rail point sitting at
## the SAME arc-length as the corner (0) used to fade exactly as much as the corner itself. Half-
## width (2.0) here exactly equals fade_len (width_px(4.0) * 0.5), so this rail point sits precisely
## on the glow's own edge -- fully unfaded, unlike the dead-center point above.
func test_tip_fade_does_not_fade_a_rail_point_far_from_the_vertex_even_at_the_same_arc_length() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	eg.tip_fade = true
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(20, 0)])
	var color := EdgeGradientMath.edge_gradient_colors(PackedVector2Array([Vector2(0, 2)]), eg, centerline, 4.0)[0]
	var unfaded_t := EdgeGradientMath.cross_track_t(Vector2(0, 2), centerline, 4.0)
	assert_eq(color, eg.to_gradient().sample(unfaded_t))


## --- cap_gradient_colors --------------------------------------------------------------------------

func test_cap_gradient_colors_matches_body_cross_track_at_rail_junction() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var rail_point := Vector2(10, 2)  # end rail point, half-width 2 (width_px 4)
	var body_color := EdgeGradientMath.edge_gradient_colors(PackedVector2Array([rail_point]), eg, centerline, 4.0)[0]
	var cap_color := EdgeGradientMath.cap_gradient_colors(PackedVector2Array([rail_point]), eg, Vector2(10, 0), Vector2(1, 0), 4.0)[0]
	assert_eq(cap_color, body_color)


func test_cap_gradient_colors_tip_point_reads_as_middle_stop() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var tip := Vector2(12, 0)  # anchor (10,0) + tangent(1,0) * half(2)
	var col := EdgeGradientMath.cap_gradient_colors(PackedVector2Array([tip]), eg, Vector2(10, 0), Vector2(1, 0), 4.0)[0]
	assert_lt(absf(col.r - 0.5), 0.01)
	assert_lt(absf(col.b - 0.5), 0.01)


## No flip anywhere across the fan's own 180-degree sweep -- each successive angle's color moves the
## same direction as the last (the actual symptom of the old bug was a sharp reversal partway across).
func test_cap_gradient_colors_are_monotonic_across_the_arc() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.BLACK), FaceGradient.Stop.new(1.0, Color.WHITE)]
	var anchor := Vector2(10, 10)
	var half := 4.0
	var pts := PackedVector2Array()
	for s in range(0, 17):
		var theta := deg_to_rad(-90.0 + 180.0 * float(s) / 16.0)
		pts.append(anchor + Vector2(cos(theta), sin(theta)) * half)
	var colors := EdgeGradientMath.cap_gradient_colors(pts, eg, anchor, Vector2(1, 0), half * 2.0)
	for i in colors.size() - 1:
		assert_true(colors[i + 1].r >= colors[i].r - 0.0001)


## --- sample_ribbon_point (new, no CanvasView equivalent) ------------------------------------------

## A body point (well within the centerline's own span) uses the whole-centerline cross-track search,
## same as calling edge_gradient_colors directly would.
func test_sample_ribbon_point_body_uses_cross_track() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var p := Vector2(5, 2)
	var expected := EdgeGradientMath.edge_gradient_colors(PackedVector2Array([p]), eg, centerline, 4.0)[0]
	var got := EdgeGradientMath.sample_ribbon_point(p, eg, centerline, 4.0, Vector2(-1, 0), Vector2(1, 0),
		StrokeRibbon.Cap.ROUND, StrokeRibbon.Cap.ROUND)
	assert_eq(got, expected)


## A point past the END endpoint, with a ROUND end cap, uses the cap's own local frame (matches
## `cap_gradient_colors` called directly with that endpoint's anchor/tangent) -- this is the fix for
## the "whole-centerline search flips near a round cap" bug (DEVLOG 2026-08-15).
func test_sample_ribbon_point_past_round_cap_endpoint_uses_cap_frame_not_whole_centerline_search() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var p := Vector2(11, 2)  # past the end endpoint (10,0), along its own outward tangent (1,0)
	var expected := EdgeGradientMath.cap_gradient_colors(PackedVector2Array([p]), eg, Vector2(10, 0), Vector2(1, 0), 4.0)[0]
	var got := EdgeGradientMath.sample_ribbon_point(p, eg, centerline, 4.0, Vector2(-1, 0), Vector2(1, 0),
		StrokeRibbon.Cap.ROUND, StrokeRibbon.Cap.ROUND)
	assert_eq(got, expected)


## A BUTT-capped end has no cap fan at all -- a point past that endpoint must still resolve via the
## ordinary whole-centerline cross-track search, never the cap-frame branch.
func test_sample_ribbon_point_butt_cap_never_enters_cap_region() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var p := Vector2(11, 2)
	var expected := EdgeGradientMath.edge_gradient_colors(PackedVector2Array([p]), eg, centerline, 4.0)[0]
	var got := EdgeGradientMath.sample_ribbon_point(p, eg, centerline, 4.0, Vector2(-1, 0), Vector2(1, 0),
		StrokeRibbon.Cap.BUTT, StrokeRibbon.Cap.BUTT)
	assert_eq(got, expected)


## tip_fade still applies at a Butt corner sampled through sample_ribbon_point (the body path) --
## regression guard that routing through the new dispatcher doesn't silently drop tip_fade.
func test_sample_ribbon_point_tip_fade_still_applies_at_a_butt_corner() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	eg.tip_fade = true
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(20, 0)])
	var got := EdgeGradientMath.sample_ribbon_point(Vector2(0, 0), eg, centerline, 4.0, Vector2(-1, 0), Vector2(1, 0),
		StrokeRibbon.Cap.BUTT, StrokeRibbon.Cap.BUTT)
	assert_eq(got, Color.WHITE)


## An empty centerline (degenerate polygon) falls back to the gradient's own middle sample rather
## than indexing out of bounds.
func test_sample_ribbon_point_empty_centerline_falls_back_to_middle_stop() -> void:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var got := EdgeGradientMath.sample_ribbon_point(Vector2(5, 5), eg, PackedVector2Array(), 4.0,
		Vector2.ZERO, Vector2.ZERO, StrokeRibbon.Cap.ROUND, StrokeRibbon.Cap.ROUND)
	assert_eq(got, eg.to_gradient().sample(0.5))
