extends "res://tests/framework/test_case.gd"
## SdfComposite is the CPU mirror of the shipped crisp-edge shader, and it is what both
## tools/sim_game_shader.gd and AssetPreviewRenderer render through -- so a silent drift here turns
## every headless visual check into a lie. These pin the three terms independently (coverage ramp,
## bilinear reconstruction, the composite itself) against hand-computed values rather than against
## a golden image, so a failure says WHICH term moved.

const EPS := 0.002
## The SDF page is 8 bits a texel (FORMAT_L8), so a distance round-trips through 1/255 of the encoded range --
## `(1/255) * 2 * SDF_SPREAD_CELLS` in cells. Anything tighter would be testing 8-bit rounding.
const DISTANCE_EPS := 2.0 * GamePreviewRenderer.SDF_SPREAD_CELLS / 255.0


## An image whose red channel is a constant, in the encoding PolygonSdf.bake writes:
## 0.5 at the boundary, below inside, above outside.
func _sdf_image(distance_cells: float, w: int = 4, h: int = 4) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var r := 0.5 + distance_cells / (2.0 * GamePreviewRenderer.SDF_SPREAD_CELLS)
	img.fill(Color(r, r, r, 1.0))
	return img


## A flat, fully opaque color page. bake_color writes premultiplied color; at alpha 1 that is the
## color itself, which is what the un-premultiply step in compose() has to give back unchanged.
func _color_image(c: Color, w: int = 4, h: int = 4) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return img


func _assert_near(actual: float, expected: float, what: String) -> void:
	assert_lt(absf(actual - expected), EPS, "%s: got %f, expected %f" % [what, actual, expected])


func _assert_color_near(actual: Color, expected: Color, what: String) -> void:
	_assert_near(actual.r, expected.r, what + ".r")
	_assert_near(actual.g, expected.g, what + ".g")
	_assert_near(actual.b, expected.b, what + ".b")


func test_coverage_is_one_half_exactly_on_the_boundary() -> void:
	_assert_near(SdfComposite.coverage(0.0, 0.1), 0.5, "coverage at d=0")


func test_coverage_saturates_either_side_of_the_ramp() -> void:
	assert_eq(SdfComposite.coverage(-1.0, 0.1), 1.0, "well inside is fully covered")
	assert_eq(SdfComposite.coverage(1.0, 0.1), 0.0, "well outside is not covered at all")


## The ramp is aa wide on each side; just past it the term must already be saturated, which is what
## keeps a shape's edge from bleeding at high zoom.
func test_coverage_ramps_only_within_aa_of_the_boundary() -> void:
	assert_eq(SdfComposite.coverage(-0.2, 0.1), 1.0, "one aa inside")
	assert_eq(SdfComposite.coverage(0.2, 0.1), 0.0, "one aa outside")
	assert_lt(SdfComposite.coverage(0.05, 0.1), 0.5, "just outside is less than half covered")
	assert_gt(SdfComposite.coverage(-0.05, 0.1), 0.5, "just inside is more than half covered")


func test_bilinear_interpolates_between_neighbouring_texels() -> void:
	var img := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color(0.0, 0.0, 0.0, 1.0))
	img.set_pixel(1, 0, Color(1.0, 1.0, 1.0, 1.0))
	_assert_near(SdfComposite.bilinear(img, Vector2(0.5, 0.5)).r, 0.5, "midpoint")
	_assert_near(SdfComposite.bilinear(img, Vector2(0.25, 0.5)).r, 0.0, "first texel centre")
	_assert_near(SdfComposite.bilinear(img, Vector2(0.75, 0.5)).r, 1.0, "second texel centre")


## Outside the [0,1] uv range the sampler clamps -- compose() reads one step past the edge to measure
## fwidth, so an unclamped read there would wrap and produce a bogus antialiasing width.
func test_bilinear_clamps_outside_the_image() -> void:
	var img := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color(0.0, 0.0, 0.0, 1.0))
	img.set_pixel(1, 0, Color(1.0, 1.0, 1.0, 1.0))
	_assert_near(SdfComposite.bilinear(img, Vector2(-5.0, 0.5)).r, 0.0, "far left clamps")
	_assert_near(SdfComposite.bilinear(img, Vector2(5.0, 0.5)).r, 1.0, "far right clamps")


func test_distance_decodes_the_bake_encoding() -> void:
	for expected in [0.0, -0.5, 0.5]:
		var d := SdfComposite.distance(_sdf_image(expected), Vector2(0.5, 0.5))
		assert_lt(absf(d - expected), DISTANCE_EPS,
				"distance at %f: got %f" % [expected, d])


func test_compose_paints_the_fill_where_the_sdf_says_inside() -> void:
	var out := SdfComposite.compose(_sdf_image(-1.0), _color_image(Color(1.0, 0.0, 0.0, 1.0)),
			Vector2i(8, 8), Color(0.0, 0.0, 1.0, 1.0))
	assert_eq(out.get_size(), Vector2i(8, 8), "output honours the requested size")
	_assert_color_near(out.get_pixel(4, 4), Color(1.0, 0.0, 0.0, 1.0), "interior")


func test_compose_leaves_the_background_where_the_sdf_says_outside() -> void:
	var bg := Color(0.0, 0.0, 1.0, 1.0)
	var out := SdfComposite.compose(_sdf_image(1.0), _color_image(Color(1.0, 0.0, 0.0, 1.0)),
			Vector2i(8, 8), bg)
	_assert_color_near(out.get_pixel(4, 4), bg, "exterior")


## The color page is premultiplied; a half-transparent fill must come back at full strength after the
## un-premultiply, with its own alpha applied once (not twice) through the coverage term.
func test_compose_un_premultiplies_the_color_page() -> void:
	var premultiplied := Color(0.5, 0.0, 0.0, 0.5)  # opaque red at alpha 0.5
	var out := SdfComposite.compose(_sdf_image(-1.0), _color_image(premultiplied),
			Vector2i(4, 4), Color.BLACK)
	_assert_color_near(out.get_pixel(2, 2), Color(0.5, 0.0, 0.0, 1.0), "half-covered red over black")


## The uv rects are what let one packed atlas asset be addressed inside a shared page; sampling the
## left half of a two-tone page must never pick up the right half's color. The page is 8 texels wide
## so that a 4-pixel output samples texel centres well clear of the seam -- at 2 texels, bilinear
## reconstruction legitimately blends the two halves everywhere and there is nothing to assert.
func test_compose_samples_only_the_requested_uv_rect() -> void:
	var color := Image.create(8, 1, false, Image.FORMAT_RGBA8)
	for x in 8:
		color.set_pixel(x, 0, Color(1.0, 0.0, 0.0, 1.0) if x < 4 else Color(0.0, 1.0, 0.0, 1.0))
	var left := SdfComposite.compose(_sdf_image(-1.0), color, Vector2i(4, 4), Color.BLACK,
			Rect2(0.0, 0.0, 1.0, 1.0), Rect2(0.0, 0.0, 0.5, 1.0))
	var right := SdfComposite.compose(_sdf_image(-1.0), color, Vector2i(4, 4), Color.BLACK,
			Rect2(0.0, 0.0, 1.0, 1.0), Rect2(0.5, 0.0, 0.5, 1.0))
	_assert_color_near(left.get_pixel(2, 2), Color(1.0, 0.0, 0.0, 1.0), "left half is red")
	_assert_color_near(right.get_pixel(2, 2), Color(0.0, 1.0, 0.0, 1.0), "right half is green")


func test_compose_survives_a_null_image() -> void:
	var out := SdfComposite.compose(null, null, Vector2i(3, 3), Color.BLACK)
	assert_eq(out.get_size(), Vector2i(3, 3), "still returns an image of the requested size")


## The shader samples filter_linear_mipmap, so the mirror picks a level by texels per output pixel:
## level 0 alone when magnified, a coarser one when minified.
func test_lod_follows_texels_per_output_pixel() -> void:
	var img := Image.create(64, 32, false, Image.FORMAT_RGBA8)
	assert_eq(SdfComposite.lod(img, Vector2.ONE, Vector2i(128, 64)), 0.0)
	assert_eq(SdfComposite.lod(img, Vector2.ONE, Vector2i(64, 32)), 0.0)
	assert_true(absf(SdfComposite.lod(img, Vector2.ONE, Vector2i(16, 8)) - 2.0) < 1e-4)


## A mip level is the box average of the level above -- a fine checker reads as its mean grey.
func test_a_minified_checker_averages_instead_of_aliasing() -> void:
	var checker := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			checker.set_pixel(x, y, Color.WHITE if (x + y) % 2 == 0 else Color.BLACK)
	var mips := SdfComposite.mip_chain(checker)
	assert_eq(mips[1].get_size(), Vector2i(8, 8))
	var c := SdfComposite.trilinear(mips, Vector2(0.5, 0.5), 1.0)
	assert_true(absf(c.r - 0.5) < 0.02, "got %s" % c)
