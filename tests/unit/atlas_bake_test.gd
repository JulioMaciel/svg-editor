extends "res://tests/framework/test_case.gd"
## AtlasBake -- ONE asset's bake, the code both Atlas Export and AssetPreviewRenderer run.


func _square_doc(fill: Color) -> AssetDocument:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, [Vector2i(1, 1), Vector2i(5, 1), Vector2i(5, 5), Vector2i(1, 5)],
			layer, fill)
	return doc


## `paint` is index-parallel -- one INVALID Callable per flat fill -- so only a valid entry may choose
## the dense color path. Checking emptiness instead baked every flat asset 16x denser (2026-09-24).
func test_only_a_valid_paint_callable_selects_the_dense_color_path() -> void:
	assert_false(AtlasBake._any_valid([Callable(), Callable()] as Array[Callable]))
	assert_false(AtlasBake._any_valid([] as Array[Callable]))
	var c := func(_p: Vector2) -> Color: return Color.RED
	assert_true(AtlasBake._any_valid([Callable(), c] as Array[Callable]))


## One cell, until a cell is fewer than MIN_SPREAD_TEXELS render texels.
func test_spread_is_a_cell_widened_to_a_texel_floor() -> void:
	assert_eq(AtlasBake.spread_for(1.0 / 32.0), GamePreviewRenderer.SDF_SPREAD_CELLS)
	assert_eq(AtlasBake.spread_for(1.25), AtlasBake.MIN_SPREAD_TEXELS * 1.25)


func test_prepare_uses_the_export_dims() -> void:
	var doc := _square_doc(Color.RED)
	var job := AtlasBake.prepare(doc)
	var bounds: Rect2i = job["bounds"]
	var dims := GamePreviewRenderer.sdf_bake_dims(bounds.size.x, bounds.size.y)
	assert_eq(job["bake_w"], dims["bake_w"])
	assert_eq(job["sdf_render_w"], int(dims["bake_w"]) * GamePreviewRenderer.SDF_RENDER_MULTIPLIER)
	assert_eq(job["color_bake_w"], int(dims["bake_w"]) * GamePreviewRenderer.COLOR_BAKE_MULTIPLIER)
	assert_false(job["needs_hi_res_color"], "a flat asset takes the fast colour path")


## A terrain's geometry is seam-wrapped before the bake; anything else is not.
func test_prepare_wraps_a_terrain_only() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, [Vector2i(0, 0), Vector2i(4, 0), Vector2i(4, 4), Vector2i(0, 4)],
			layer, Color.GREEN)
	doc.tile_period = 4
	var plain := AtlasBake.prepare(doc)
	assert_size((plain["built"] as Dictionary)["polygons"], 1)
	doc.render_category = AssetClassNaming.RENDER_CATEGORY_TERRAIN
	var terrain := AtlasBake.prepare(doc)
	assert_true(terrain["is_terrain"])
	assert_size((terrain["built"] as Dictionary)["polygons"], 9, "the fill plus its 8 wrapped copies")


## One SDF however many variants; one colour image per variant, each in its own colours.
func test_bake_makes_one_sdf_and_one_colour_image_per_variant() -> void:
	var job := AtlasBake.prepare(_square_doc(Color.RED))
	job["variant_colors"] = [[Color.RED] as Array[Color], [Color.BLUE] as Array[Color]] as Array[Array]
	var baked := AtlasBake.bake(job)
	var sdf: Image = baked["sdf"]
	assert_eq(sdf.get_size(), Vector2i(job["sdf_render_w"], job["sdf_render_h"]))
	var colors: Array[Image] = baked["colors"]
	assert_size(colors, 2)
	var mid := colors[0].get_size() / 2
	assert_eq(colors[0].get_pixelv(mid), Color.RED)
	assert_eq(colors[1].get_pixelv(mid), Color.BLUE)


## A layer's opacity reaches the baked colour -- it used to be dropped, baking the layer solid.
func test_layer_opacity_reaches_the_colour_page() -> void:
	var doc := _square_doc(Color.RED)
	doc.layers.set_opacity(doc.layers.order()[0], 0.5)
	var baked := AtlasBake.bake(AtlasBake.prepare(doc))
	var c := (baked["colors"] as Array[Image])[0]
	var px := c.get_pixelv(c.get_size() / 2)
	assert_lt(absf(px.a - 0.5), 0.01, "got %s" % px)


func test_max_side_caps_both_passes() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, [Vector2i(0, 0), Vector2i(30, 0), Vector2i(30, 30), Vector2i(0, 30)],
			layer, Color.RED)
	var job := AtlasBake.prepare(doc, 64)
	assert_true(int(job["sdf_render_w"]) <= 64 and int(job["color_bake_w"]) <= 64)
