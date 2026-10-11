extends "res://tests/framework/test_case.gd"
## Trace Image's pure core: RasterQuantize (palette, labels, cleanup), RasterContour (stacked layer rings),
## RasterRingFit (staircase -> curves, real corners kept) and RasterTrace.plan (tree + pipeline round trip).
## Every image is synthetic -- the headless runner has no clipboard.

const BG := Color(0, 0, 0, 0)
const RED := Color8(200, 40, 40)
const BLUE := Color8(40, 60, 200)
const WHITE := Color8(240, 240, 240)
const DARK := Color8(20, 20, 30)


func _img(w: int, h: int, fill: Color = BG) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	return img


func _rect(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	img.fill_rect(Rect2i(x, y, w, h), c)


## A disc with a one-pixel anti-aliased rim (alpha-free colour blend), `c` over whatever is there.
func _disc(img: Image, cx: float, cy: float, r: float, c: Color) -> void:
	for y in img.get_height():
		for x in img.get_width():
			var d: float = Vector2(x + 0.5, y + 0.5).distance_to(Vector2(cx, cy))
			var cover: float = clampf(r + 0.5 - d, 0.0, 1.0)
			if cover > 0.0:
				var under: Color = img.get_pixel(x, y)
				var out: Color = under.lerp(c, cover) if under.a > 0.5 else c
				out.a = 1.0 if (under.a > 0.5 or cover >= 0.5) else 0.0
				img.set_pixel(x, y, out)


func _prep(img: Image, max_side: int = 0) -> RasterQuantize.Prepared:
	return RasterQuantize.prepare(img, max_side)


func _opts() -> RasterTrace.Options:
	return RasterTrace.Options.new()


# --- RasterQuantize ---------------------------------------------------------------------------------------------

func test_prepare_downscales_to_max_side() -> void:
	var prep := _prep(_img(200, 100, RED), 50)
	assert_eq(prep.w, 50)
	assert_eq(prep.h, 25)
	assert_eq(prep.scale, 4.0)


func test_prepare_keeps_a_small_image_at_scale_one() -> void:
	var prep := _prep(_img(20, 10, RED), 384)
	assert_eq(prep.w, 20)
	assert_eq(prep.scale, 1.0)


func test_all_zero_alpha_is_read_as_opaque() -> void:
	var img := _img(8, 8, Color(0.8, 0.2, 0.2, 0.0))
	var q := RasterQuantize.run(_prep(img), 4, 6, false)
	var labels: PackedInt32Array = q["labels"]
	assert_false(labels.has(-1))


func test_two_flat_colours_give_two_palette_entries() -> void:
	var img := _img(40, 20, RED)
	_rect(img, 20, 0, 20, 20, BLUE)
	var q := RasterQuantize.run(_prep(img), 12, 6, false)
	assert_eq((q["palette"] as PackedColorArray).size(), 2)


func test_antialiased_disc_adds_no_blend_colour() -> void:
	var img := _img(64, 64, WHITE)
	_disc(img, 32, 32, 20, RED)
	var q := RasterQuantize.run(_prep(img), 12, 6, false)
	assert_eq((q["palette"] as PackedColorArray).size(), 2)


func test_background_touching_the_border_is_dropped() -> void:
	var img := _img(40, 40, WHITE)
	_rect(img, 10, 10, 20, 20, RED)
	_rect(img, 18, 18, 4, 4, WHITE)  # an interior patch of the background colour stays
	var q := RasterQuantize.run(_prep(img), 12, 6, true)
	var labels: PackedInt32Array = q["labels"]
	assert_eq(labels[0], -1)
	assert_true(labels[20 * 40 + 20] >= 0)


func test_background_kept_when_not_asked() -> void:
	var img := _img(40, 40, WHITE)
	_rect(img, 10, 10, 20, 20, RED)
	var q := RasterQuantize.run(_prep(img), 12, 6, false)
	assert_false((q["labels"] as PackedInt32Array).has(-1))


func test_a_one_pixel_speck_merges_into_its_surroundings() -> void:
	var img := _img(40, 40, RED)
	_rect(img, 0, 0, 10, 40, BLUE)  # blue is in the palette, so the speck below is a real blue component
	_rect(img, 25, 20, 1, 1, BLUE)
	var q := RasterQuantize.run(_prep(img), 12, 6, false)
	var labels: PackedInt32Array = q["labels"]
	assert_eq(labels[20 * 40 + 25], labels[20 * 40 + 30])
	assert_ne(labels[20 * 40 + 5], labels[20 * 40 + 30])
	assert_true(int(q["merged"]) >= 1)


func test_a_one_pixel_line_merges_away() -> void:
	var img := _img(60, 40, RED)
	_rect(img, 0, 20, 60, 1, BLUE)
	var q := RasterQuantize.run(_prep(img), 12, 6, false)
	var labels: PackedInt32Array = q["labels"]
	assert_eq(labels[20 * 60 + 30], labels[0])


func test_a_two_pixel_line_survives() -> void:
	var img := _img(60, 40, RED)
	_rect(img, 0, 20, 60, 3, BLUE)
	var q := RasterQuantize.run(_prep(img), 12, 6, false)
	var labels: PackedInt32Array = q["labels"]
	assert_ne(labels[21 * 60 + 30], labels[0])


func test_quantize_is_deterministic() -> void:
	var img := _img(64, 64, WHITE)
	_disc(img, 32, 32, 20, RED)
	_disc(img, 32, 32, 8, DARK)
	var a := RasterQuantize.run(_prep(img), 6, 6, true)
	var b := RasterQuantize.run(_prep(img), 6, 6, true)
	assert_eq(a["labels"], b["labels"])
	assert_eq(a["palette"], b["palette"])


func test_colour_count_is_capped() -> void:
	var img := _img(64, 8, RED)
	for i in 8:
		_rect(img, i * 8, 0, 8, 8, Color8(i * 30, 255 - i * 30, i * 10))
	var q := RasterQuantize.run(_prep(img), 3, 6, false)
	assert_true((q["palette"] as PackedColorArray).size() <= 3)


# --- RasterContour ----------------------------------------------------------------------------------------------

func test_single_pixel_ring_is_its_four_corners_outer() -> void:
	var rank := PackedInt32Array([0])
	var layers := RasterContour.trace_levels(rank, 1, 1, 1)
	assert_eq(layers[0].size(), 1)
	var ring: PackedVector2Array = layers[0][0]
	assert_eq(ring.size(), 4)
	assert_true(RasterContour.signed_area(ring) < 0.0)
	assert_eq(absf(RasterContour.signed_area(ring)), 1.0)


func test_square_with_a_hole_gives_an_outer_and_a_hole_ring() -> void:
	var w := 7
	var rank := PackedInt32Array()
	rank.resize(w * w)
	rank.fill(0)
	rank[3 * w + 3] = -1
	var layers := RasterContour.trace_levels(rank, w, w, 1)
	assert_eq(layers[0].size(), 2)
	var signs: Array[bool] = []
	for r: PackedVector2Array in layers[0]:
		signs.append(RasterContour.signed_area(r) < 0.0)
	assert_true(signs.has(true) and signs.has(false))


func test_stacked_layers_include_everything_above() -> void:
	# rank 0 everywhere, a rank-1 block in the middle: layer 0 is the whole square, layer 1 only the block.
	var w := 8
	var rank := PackedInt32Array()
	rank.resize(w * w)
	rank.fill(0)
	for y in range(2, 5):
		for x in range(2, 5):
			rank[y * w + x] = 1
	var layers := RasterContour.trace_levels(rank, w, w, 2)
	assert_eq(layers[0].size(), 1)
	assert_eq(layers[1].size(), 1)
	assert_eq(absf(RasterContour.signed_area(layers[0][0])), 64.0)
	assert_eq(absf(RasterContour.signed_area(layers[1][0])), 9.0)


func test_diagonal_pixels_are_two_rings() -> void:
	var rank := PackedInt32Array([0, -1, -1, 0])
	var layers := RasterContour.trace_levels(rank, 2, 2, 1)
	assert_eq(layers[0].size(), 2)


func test_ring_points_are_unit_steps() -> void:
	var w := 6
	var rank := PackedInt32Array()
	rank.resize(w * w)
	rank.fill(-1)
	for y in range(1, 5):
		for x in range(1, 4):
			rank[y * w + x] = 0
	var ring: PackedVector2Array = RasterContour.trace_levels(rank, w, w, 1)[0][0]
	for i in ring.size():
		assert_eq(ring[i].distance_to(ring[(i + 1) % ring.size()]), 1.0)


# --- RasterRingFit ----------------------------------------------------------------------------------------------

func _ring_of(img: Image) -> PackedVector2Array:
	var prep := _prep(img)
	var q := RasterQuantize.run(prep, 4, 6, true)
	var labels: PackedInt32Array = q["labels"]
	var rank := PackedInt32Array()
	rank.resize(labels.size())
	for i in labels.size():
		rank[i] = 0 if labels[i] >= 0 else -1
	return RasterContour.trace_levels(rank, prep.w, prep.h, 1)[0][0]


func test_rectangle_keeps_its_four_corners() -> void:
	var img := _img(60, 40, WHITE)
	_rect(img, 10, 8, 30, 20, RED)
	var sp := RasterRingFit.fit(_ring_of(img), 0.75)
	assert_true(sp.closed)
	assert_eq(sp.size(), 4)
	assert_true(sp.is_straight())


func test_disc_collapses_to_a_few_curved_anchors() -> void:
	var img := _img(80, 80, WHITE)
	_disc(img, 40, 40, 28, RED)
	var ring := _ring_of(img)
	var sp := RasterRingFit.fit(ring, 0.75)
	assert_true(sp.closed)
	assert_true(sp.size() < ring.size() / 6)
	assert_false(sp.is_straight())


func test_fitted_disc_stays_within_tolerance_of_a_true_circle() -> void:
	var img := _img(80, 80, WHITE)
	_disc(img, 40, 40, 28, RED)
	var sp := RasterRingFit.fit(_ring_of(img), 0.75)
	var worst: float = 0.0
	for p in sp.sample(1.0):  # px coordinates
		worst = maxf(worst, absf(p.distance_to(Vector2(40, 40)) - 28.0))
	assert_true(worst < 1.5, "worst radial error %f" % worst)


func test_diagonal_edge_is_not_mistaken_for_corners() -> void:
	var img := _img(60, 60, WHITE)
	for y in 40:
		_rect(img, 10, 10 + y, y + 1, 1, RED)  # a right triangle: a 45-degree hypotenuse
	var sp := RasterRingFit.fit(_ring_of(img), 0.75)
	assert_true(sp.size() <= 6)


# --- RasterTrace.plan -------------------------------------------------------------------------------------------

func _scene() -> Image:
	var img := _img(96, 96, WHITE)
	_disc(img, 48, 48, 36, RED)
	_rect(img, 36, 30, 24, 14, BLUE)
	_disc(img, 48, 66, 6, DARK)
	return img


func test_plan_stacks_the_largest_colour_at_the_bottom() -> void:
	var res := RasterTrace.plan(_prep(_scene()), _opts(), 16)
	assert_eq(res["refusal"], "")
	var palette: PackedColorArray = res["palette"]
	assert_eq(palette.size(), 3)  # white background dropped: red, blue, dark
	assert_true(Vector3(palette[0].r - RED.r, palette[0].g - RED.g, palette[0].b - RED.b).length() < 0.02)


func test_plan_emits_one_even_odd_path_per_colour_under_one_group() -> void:
	var res := RasterTrace.plan(_prep(_scene()), _opts(), 16)
	var tree: SvgTree = res["tree"]
	assert_eq(tree.roots().size(), 1)
	var kids: PackedInt32Array = tree.children_of(tree.roots()[0])
	assert_eq(kids.size(), 3)
	for id in kids:
		assert_eq(tree.get_node(id).fill_rule, SvgNode.FillRule.EVENODD)
		assert_false(tree.get_node(id).subpaths.is_empty())


func test_plan_scales_pixels_to_cells() -> void:
	var img := _img(64, 32, RED)
	var opts := _opts()
	opts.drop_background = false  # a one-colour image is all background otherwise
	var res := RasterTrace.plan(_prep(img), opts, 16)
	var tree: SvgTree = res["tree"]
	var sp: SvgSubpath = tree.get_node(tree.children_of(tree.roots()[0])[0]).subpaths[0]
	var rect := Rect2(sp.anchors[0], Vector2.ZERO)
	for p in sp.anchors:
		rect = rect.expand(p)
	assert_eq(rect.size, Vector2(4.0, 2.0))  # 64 x 32 px at 16 px per cell


func test_downscaled_trace_keeps_the_original_extent() -> void:
	var img := _img(400, 200, RED)
	var opts := _opts()
	opts.drop_background = false
	var res := RasterTrace.plan(_prep(img, 100), opts, 16)
	var tree: SvgTree = res["tree"]
	var sp: SvgSubpath = tree.get_node(tree.children_of(tree.roots()[0])[0]).subpaths[0]
	var rect := Rect2(sp.anchors[0], Vector2.ZERO)
	for p in sp.anchors:
		rect = rect.expand(p)
	assert_eq(rect.size, Vector2(25.0, 12.5))  # 400 x 200 px at 16 px per cell


func test_plan_refuses_a_fully_transparent_background_only_image() -> void:
	var img := _img(16, 16, WHITE)
	var res := RasterTrace.plan(_prep(img), _opts(), 16)
	assert_ne(res["refusal"], "")
	assert_null(res["tree"])


func test_plan_refuses_no_image() -> void:
	var res := RasterTrace.plan(null, _opts(), 16)
	assert_ne(res["refusal"], "")


func test_plan_is_deterministic() -> void:
	var a := RasterTrace.plan(_prep(_scene()), _opts(), 16)
	var b := RasterTrace.plan(_prep(_scene()), _opts(), 16)
	assert_eq((a["tree"] as SvgTree).to_json(), (b["tree"] as SvgTree).to_json())


func test_plan_report_counts() -> void:
	var res := RasterTrace.plan(_prep(_scene()), _opts(), 16)
	var report: Dictionary = res["report"]
	assert_eq(report["colors"], 3)
	assert_eq(report["shapes"], 3)
	assert_true(int(report["rings"]) >= 3)
	assert_true(int(report["anchors"]) > 0)


func test_traced_tree_converts_to_a_grid_with_faces_and_no_orphans() -> void:
	var res := RasterTrace.plan(_prep(_scene()), _opts(), 16)
	var src := RasterTrace.as_svg_asset(res["tree"], 16)
	var conv := SvgGridPipeline.run(src)
	var grid: AssetDocument = conv["doc"]
	assert_not_null(grid)
	assert_true(grid.faces.ids().size() >= 3)
	assert_eq((conv["report"] as Dictionary).get("orphans", 0), 0)


func test_a_window_in_a_layer_becomes_a_hole_not_a_filled_island() -> void:
	# A ring of RED around a transparent window over a transparent surround: the window must stay empty.
	var img := _img(60, 60, BG)
	_rect(img, 10, 10, 40, 40, RED)
	_rect(img, 25, 25, 10, 10, BG)
	var res := RasterTrace.plan(_prep(img), _opts(), 16)
	var tree: SvgTree = res["tree"]
	var node: SvgNode = tree.get_node(tree.children_of(tree.roots()[0])[0])
	assert_eq(node.subpaths.size(), 2)  # outer + window
	var conv := SvgGridPipeline.run(RasterTrace.as_svg_asset(tree, 16))
	var grid: AssetDocument = conv["doc"]
	var holed: int = 0
	for fid in grid.faces.ids():
		if not grid.faces.get_face(fid).holes.is_empty():
			holed += 1
	assert_eq(holed, 1)


func test_coverage_matches_the_source_silhouette() -> void:
	var img := _img(96, 96, BG)
	_disc(img, 48, 48, 36, RED)
	_rect(img, 36, 30, 24, 14, BLUE)
	var res := RasterTrace.plan(_prep(img), _opts(), 16)
	var tree: SvgTree = res["tree"]
	# Rasterize the traced layers back with the engine's own polygon fill and compare opaque coverage.
	var mask := PackedByteArray()
	mask.resize(96 * 96)
	var scale: float = 16.0
	for id in tree.children_of(tree.roots()[0]):
		for sp: SvgSubpath in tree.get_node(id).subpaths:
			var poly := PackedVector2Array()
			for p in sp.sample(scale):  # `unit` = units per cell: flatten to ~0.2 px
				poly.append(p * scale)
			for y in 96:
				for x in 96:
					if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), poly):
						mask[y * 96 + x] = 1
	var inter: int = 0
	var union: int = 0
	for y in 96:
		for x in 96:
			var src_on: bool = img.get_pixel(x, y).a > 0.5
			var got_on: bool = mask[y * 96 + x] == 1
			if src_on and got_on:
				inter += 1
			if src_on or got_on:
				union += 1
	assert_true(float(inter) / float(union) > 0.95, "IoU %f" % (float(inter) / float(union)))
