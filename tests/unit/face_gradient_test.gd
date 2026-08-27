extends "res://tests/framework/test_case.gd"
## FaceGradient: stop add/remove/set (sort + clamp), JSON round-trip, to_gradient, uv_for
## linear/radial + t-clamping, make_default geometry, handle_points, clone independence,
## axis_t/point_at/stop_points (shared projection math for rendering + on-canvas stop editing).


func test_add_stop_sorts_by_offset() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(1.0, Color.BLACK)
	fg.add_stop(0.0, Color.WHITE)
	fg.add_stop(0.5, Color.RED)
	assert_eq(fg.stops[0].offset, 0.0)
	assert_eq(fg.stops[1].offset, 0.5)
	assert_eq(fg.stops[2].offset, 1.0)


func test_add_stop_clamps_offset() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	var idx := fg.add_stop(2.0, Color.RED)
	assert_eq(fg.stops[idx].offset, 1.0)
	idx = fg.add_stop(-1.0, Color.BLUE)
	assert_eq(fg.stops[idx].offset, 0.0)


func test_remove_stop_below_two_is_noop() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.WHITE)
	fg.add_stop(1.0, Color.BLACK)
	fg.remove_stop(0)
	assert_eq(fg.stops.size(), 2)


func test_remove_stop_above_two_removes() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.WHITE)
	fg.add_stop(0.5, Color.RED)
	fg.add_stop(1.0, Color.BLACK)
	fg.remove_stop(1)
	assert_eq(fg.stops.size(), 2)
	assert_eq(fg.stops[0].offset, 0.0)
	assert_eq(fg.stops[1].offset, 1.0)


func test_set_stop_reclamps_and_resorts() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.WHITE)
	fg.add_stop(0.5, Color.BLACK)
	fg.set_stop(0, 2.0, Color.RED)  # clamps to 1.0, unambiguous new max
	assert_eq(fg.stops[fg.stops.size() - 1].offset, 1.0)
	assert_eq(fg.stops[fg.stops.size() - 1].color, Color.RED)


func test_move_point_sets_p0_or_p1() -> void:
	var fg := FaceGradient.new()
	fg.move_point(0, Vector2(3, 4))
	fg.move_point(1, Vector2(5, 6))
	assert_eq(fg.p0, Vector2(3, 4))
	assert_eq(fg.p1, Vector2(5, 6))


func test_handle_points_returns_p0_p1() -> void:
	var fg := FaceGradient.new()
	fg.p0 = Vector2(1, 1)
	fg.p1 = Vector2(2, 2)
	assert_eq(fg.handle_points(), PackedVector2Array([Vector2(1, 1), Vector2(2, 2)]))


func test_to_gradient_builds_offsets_and_colors() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	var g := fg.to_gradient()
	assert_eq(g.offsets, PackedFloat32Array([0.0, 1.0]))
	assert_eq(g.colors[0], Color.RED)
	assert_eq(g.colors[1], Color.BLUE)


func test_uv_for_linear_projects_and_clamps() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.LINEAR
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(10, 0)
	assert_eq(fg.uv_for(Vector2(5, 0)).x, 0.5)
	assert_eq(fg.uv_for(Vector2(-5, 0)).x, 0.0)  # clamped
	assert_eq(fg.uv_for(Vector2(20, 0)).x, 1.0)  # clamped


func test_axis_t_linear_projects_and_clamps() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.LINEAR
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(10, 0)
	assert_eq(fg.axis_t(Vector2(5, 0)), 0.5)
	assert_eq(fg.axis_t(Vector2(-5, 0)), 0.0)
	assert_eq(fg.axis_t(Vector2(20, 0)), 1.0)


## A short axis (x=1 -> x=3) through a wide 4x4 square (x:0..4) must split it into three clean
## vertical strips -- before (x<=1), band (1<=x<=3), after (x>=3) -- so the caller can flat-fill the
## two clamped strips and texture only the (now genuinely affine) middle one. See
## FaceGradient.clip_linear_regions's own doc comment for why this matters: a per-vertex clamped
## UV interpolated across a triangle straddling x=1 or x=3 is NOT the same as the true "ramp then
## flat" function.
func test_clip_linear_regions_splits_wide_square_into_three_strips() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.LINEAR
	fg.p0 = Vector2(1, 0)
	fg.p1 = Vector2(3, 0)
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var regions := fg.clip_linear_regions(square)
	var before: PackedVector2Array = regions["before"]
	var band: PackedVector2Array = regions["band"]
	var after: PackedVector2Array = regions["after"]
	assert_eq(before.size(), 4)
	assert_eq(band.size(), 4)
	assert_eq(after.size(), 4)
	for p in before:
		assert_true(p.x <= 1.0001)
	for p in band:
		assert_true(p.x >= 0.9999 and p.x <= 3.0001)
	for p in after:
		assert_true(p.x >= 2.9999)


## The whole polygon already sits within [0,1] along the axis -- no crossing exists, so before/
## after must come back empty and band must be the untouched input (nothing to clip).
func test_clip_linear_regions_whole_polygon_inside_band() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.LINEAR
	fg.p0 = Vector2(-10, 0)
	fg.p1 = Vector2(10, 0)
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var regions := fg.clip_linear_regions(square)
	assert_empty(regions["before"])
	assert_empty(regions["after"])
	assert_eq(regions["band"], square)


## A zero-length axis (p0 == p1) has no well-defined crossing line -- falls back to treating the
## whole polygon as the band (matching axis_t's own "degenerate axis -> t=0 everywhere" fallback)
## rather than dividing by zero.
func test_clip_linear_regions_degenerate_axis_returns_whole_polygon_as_band() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.LINEAR
	fg.p0 = Vector2(2, 2)
	fg.p1 = Vector2(2, 2)
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var regions := fg.clip_linear_regions(square)
	assert_empty(regions["before"])
	assert_empty(regions["after"])
	assert_eq(regions["band"], square)


func test_axis_t_radial_is_distance_ratio() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.RADIAL
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(10, 0)
	assert_eq(fg.axis_t(Vector2(5, 0)), 0.5)
	assert_eq(fg.axis_t(Vector2(100, 0)), 1.0)


func test_point_at_lerps_between_p0_and_p1() -> void:
	var fg := FaceGradient.new()
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(10, 4)
	assert_eq(fg.point_at(0.0), Vector2(0, 0))
	assert_eq(fg.point_at(1.0), Vector2(10, 4))
	assert_eq(fg.point_at(0.5), Vector2(5, 2))


func test_stop_points_one_per_stop_at_its_offset() -> void:
	var fg := FaceGradient.new()
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(10, 0)
	fg.stops.clear()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(0.25, Color.GREEN)
	fg.add_stop(1.0, Color.BLUE)
	var pts := fg.stop_points()
	assert_eq(pts.size(), 3)
	assert_eq(pts[0], Vector2(0, 0))
	assert_eq(pts[1], Vector2(2.5, 0))
	assert_eq(pts[2], Vector2(10, 0))


func test_uv_for_radial_stays_in_unit_range() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.RADIAL
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(5, 0)
	var far := fg.uv_for(Vector2(100, 0))
	assert_true(far.x >= 0.0 and far.x <= 1.0)
	assert_true(far.y >= 0.0 and far.y <= 1.0)


## Regression for the "radial gradient renders as a flat outer-color fill" bug: a first cut of
## uv_for collapsed RADIAL direction to a fixed ray (only encoding distance, never angle), so two
## points at the same radius but different directions got the IDENTICAL uv — losing the
## information CanvasView's per-pixel texture sample needs to land on the right spot in the baked
## (genuinely 2D radially-symmetric) gradient texture.
func test_uv_for_radial_preserves_direction_not_just_distance() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.RADIAL
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(4, 0)
	var right := fg.uv_for(Vector2(2, 0))  # same radius (2), different directions
	var up := fg.uv_for(Vector2(0, 2))
	var down := fg.uv_for(Vector2(0, -2))
	assert_ne(right, up)
	assert_ne(up, down)


## Regression, the direct proof of the rendering fix: within the radius, uv_for must be affine in
## world position (a pure scale+translate) so CanvasView's per-VERTEX-only linear interpolation
## (draw_colored_polygon has no per-pixel access to uv_for) reconstructs the true value at every
## interior point, not just at the polygon's own vertices.
func test_uv_for_radial_is_affine_within_radius() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.RADIAL
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(10, 0)
	var a := Vector2(3, 1)
	var b := Vector2(-2, 4)
	var interpolated := fg.uv_for(a).lerp(fg.uv_for(b), 0.5)
	var direct := fg.uv_for(a.lerp(b, 0.5))
	assert_lt(interpolated.distance_to(direct), 0.0001)


## Regression, the exact reported symptom: a bbox-derived default radial gradient's own CENTER
## must map to the first stop's uv (0.5, 0.5) -- not the outer-ring uv the pre-fix ray-collapse
## bug produced everywhere once a polygon's corners exceeded the default radius.
func test_default_radial_gradient_center_maps_to_first_stop_uv() -> void:
	var fg := FaceGradient.make_default(FaceGradient.Kind.RADIAL, [], Rect2(Vector2.ZERO, Vector2(4, 4)))
	var center := fg.p0  # make_default centers p0 on the bbox
	assert_eq(fg.uv_for(center), Vector2(0.5, 0.5))


func test_json_round_trip() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.RADIAL
	fg.stops.clear()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	fg.p0 = Vector2(1, 2)
	fg.p1 = Vector2(3, 4)
	var d := fg.to_json()
	var fg2 := FaceGradient.from_json(d)
	assert_eq(fg2.kind, FaceGradient.Kind.RADIAL)
	assert_eq(fg2.stops.size(), 2)
	assert_eq(fg2.stops[0].color, Color.RED)
	assert_eq(fg2.stops[1].color, Color.BLUE)
	assert_eq(fg2.p0, Vector2(1, 2))
	assert_eq(fg2.p1, Vector2(3, 4))


func test_clone_is_independent() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.WHITE)
	fg.add_stop(1.0, Color.BLACK)
	var fg2 := fg.clone()
	fg2.stops[0].color = Color.RED
	fg2.p0 = Vector2(9, 9)
	assert_eq(fg.stops[0].color, Color.WHITE)
	assert_ne(fg.p0, fg2.p0)


func test_make_default_linear_spans_bbox_horizontally() -> void:
	var bbox := Rect2(Vector2(0, 0), Vector2(4, 2))
	var fg := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], bbox)
	assert_eq(fg.p0, Vector2(0, 1))
	assert_eq(fg.p1, Vector2(4, 1))
	assert_eq(fg.stops.size(), 2)


func test_make_default_radial_centers_with_half_width_radius() -> void:
	var bbox := Rect2(Vector2(0, 0), Vector2(4, 2))
	var fg := FaceGradient.make_default(FaceGradient.Kind.RADIAL, [], bbox)
	assert_eq(fg.p0, Vector2(2, 1))
	assert_eq(fg.p1, Vector2(4, 1))


func test_make_default_clones_template_stops() -> void:
	var template: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.YELLOW)]
	var fg := FaceGradient.make_default(FaceGradient.Kind.LINEAR, template, Rect2(Vector2.ZERO, Vector2(2, 2)))
	assert_eq(fg.stops.size(), 2)
	assert_eq(fg.stops[0].color, Color.GREEN)
	fg.stops[0].color = Color.RED
	assert_eq(template[0].color, Color.GREEN)


func test_next_stop_offset_below_two_stops_falls_back_to_half() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	assert_eq(fg.next_stop_offset(), 0.5)
	fg.add_stop(0.2, Color.RED)
	assert_eq(fg.next_stop_offset(), 0.5)


func test_next_stop_offset_two_stops_is_the_midpoint() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	assert_eq(fg.next_stop_offset(), 0.5)


## The largest gap wins, not the first or last -- here 0.0-0.2 (0.2), 0.2-0.9 (0.7), 0.9-1.0 (0.1),
## so the midpoint of the middle gap (0.55) is the sensible place for a new stop.
func test_next_stop_offset_picks_the_largest_gaps_midpoint() -> void:
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(0.2, Color.GREEN)
	fg.add_stop(0.9, Color.BLUE)
	fg.add_stop(1.0, Color.BLACK)
	assert_eq(fg.next_stop_offset(), 0.55)


func test_axis_t_inner_border_is_distance_to_boundary_ratio() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.INNER_BORDER
	fg.p0 = Vector2(2, 2)
	fg.p1 = Vector2(3, 2)  # width = 1
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	assert_eq(fg.axis_t(Vector2(0, 2), square), 0.0)  # on the boundary
	assert_eq(fg.axis_t(Vector2(0.5, 2), square), 0.5)  # half a width deep
	assert_eq(fg.axis_t(Vector2(1, 2), square), 1.0)  # exactly a width deep


func test_axis_t_inner_border_clamps_beyond_width() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.INNER_BORDER
	fg.p0 = Vector2(2, 2)
	fg.p1 = Vector2(2.5, 2)  # width = 0.5
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	assert_eq(fg.axis_t(Vector2(2, 2), square), 1.0)  # 2 deep, way past a 0.5 width


## The whole point of picking fixed-width-band over shape-normalized-radial: a point at a concave
## notch's corner must read the same t as a point mid-edge at the same true distance-to-boundary --
## band thickness stays constant regardless of local shape width, unlike a center-distance-ratio
## metric which would pinch near a notch.
func test_axis_t_inner_border_hugs_concave_corner() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.INNER_BORDER
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(1, 0)  # width = 1
	# An L-shape: a 6x6 square with a 3x3 notch bitten out of its top-right corner.
	var l_shape := PackedVector2Array([
		Vector2(0, 0), Vector2(6, 0), Vector2(6, 3), Vector2(3, 3), Vector2(3, 6), Vector2(0, 6),
	])
	var mid_edge := fg.axis_t(Vector2(3, 0.5), l_shape)  # 0.5 deep from the bottom edge
	var near_notch := Vector2(3, 3) - Vector2(1, 1).normalized() * 0.5  # 0.5 deep from the inner (concave) corner
	var at_notch_corner := fg.axis_t(near_notch, l_shape)
	assert_lt(absf(mid_edge - at_notch_corner), 0.0001)


func test_make_default_inner_border_sets_width_from_bbox() -> void:
	var bbox := Rect2(Vector2(0, 0), Vector2(4, 2))
	var fg := FaceGradient.make_default(FaceGradient.Kind.INNER_BORDER, [], bbox)
	assert_eq(fg.p0, Vector2(2, 1))
	assert_lt(absf(fg.p0.distance_to(fg.p1) - 2.0 * 0.15), 0.0001)


func test_json_round_trip_inner_border() -> void:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.INNER_BORDER
	fg.stops.clear()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	fg.p0 = Vector2(1, 2)
	fg.p1 = Vector2(3, 4)
	var d := fg.to_json()
	var fg2 := FaceGradient.from_json(d)
	assert_eq(fg2.kind, FaceGradient.Kind.INNER_BORDER)
	assert_eq(fg2.p0, Vector2(1, 2))
	assert_eq(fg2.p1, Vector2(3, 4))
