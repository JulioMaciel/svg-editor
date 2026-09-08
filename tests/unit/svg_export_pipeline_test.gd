extends "res://tests/framework/test_case.gd"
## Deliberately an INTEGRATION suite rather than the usual one-per-source unit suite: it walks the
## whole SVG asset path end to end -- pasted SVG text -> SvgImport -> AssetDocument -> the two seam
## calls the export pipeline makes (ExportBounds.compute, StrokeBoundarySampler.build) -> the actual
## PolygonSdf SDF and colour bakes.
##
## The point is to pin the claim the whole feature rests on: an SVG asset reaches the atlas through
## the SAME pipeline as a grid asset, with no per-kind branch past those two calls. Unit suites cover
## each stage; this one covers the joins between them, which is where a shape-mismatch would hide.


## The full "user pasted this" path, up to a live document.
func _document_from(svg: String, px_per_cell: int = 16) -> AssetDocument:
	var result := SvgImport.parse(svg, px_per_cell)
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = px_per_cell
	doc.svg = result["tree"]
	return doc


## Bakes exactly the way AtlasExportCoordinator does: bounds, then geometry translated into a
## bounds-local frame, then the two images.
func _bake(doc: AssetDocument, texels_per_cell: float = 8.0) -> Dictionary:
	var bounds := ExportBounds.compute(doc)
	var built := StrokeBoundarySampler.build(doc, -Vector2(bounds.position), texels_per_cell)
	var w := int(bounds.size.x * texels_per_cell)
	var h := int(bounds.size.y * texels_per_cell)
	var cell := 1.0 / texels_per_cell
	var holes: Array = built.get("holes", [])
	return {
		"bounds": bounds,
		"built": built,
		"sdf": PolygonSdf.bake(built["polygons"], w, h, 4.0, cell, holes),
		"color": PolygonSdf.bake_color(built["polygons"], built["colors"], w, h, cell,
			[], [], built["paint"], [], holes),
		"texels_per_cell": texels_per_cell,
	}


## Whether the baked SDF says this CELL-space point is inside the silhouette. The encoding is 0.5 at
## the boundary, below inside.
func _inside(baked: Dictionary, cell_point: Vector2) -> bool:
	var bounds: Rect2i = baked["bounds"]
	var t: float = baked["texels_per_cell"]
	var img: Image = baked["sdf"]
	var px := int((cell_point.x - float(bounds.position.x)) * t)
	var py := int((cell_point.y - float(bounds.position.y)) * t)
	assert_true(px >= 0 and py >= 0 and px < img.get_width() and py < img.get_height(),
		"sample point %s fell outside the baked region %s" % [cell_point, bounds])
	return img.get_pixel(px, py).r < 0.5


func _color_at(baked: Dictionary, cell_point: Vector2) -> Color:
	var bounds: Rect2i = baked["bounds"]
	var t: float = baked["texels_per_cell"]
	var img: Image = baked["color"]
	var px := int((cell_point.x - float(bounds.position.x)) * t)
	var py := int((cell_point.y - float(bounds.position.y)) * t)
	var c := img.get_pixel(px, py)
	# bake_color premultiplies; undo it so assertions read in plain colour terms.
	return Color(c.r / c.a, c.g / c.a, c.b / c.a, c.a) if c.a > 0.001 else c


# --- the basic path ------------------------------------------------------------------------------

func test_a_pasted_square_bakes_into_the_atlas_pipeline() -> void:
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect x="16" y="16" width="32" height="32" fill="#ff0000"/></svg>')
	var baked := _bake(doc)
	assert_size(baked["built"]["polygons"], 1)
	assert_true(_inside(baked, Vector2(2, 2)), "the rect centre must bake as inside")
	assert_false(_inside(baked, Vector2(0.2, 0.2)), "outside the rect must bake as outside")
	var c := _color_at(baked, Vector2(2, 2))
	assert_gt(c.r, 0.9)
	assert_lt(c.g, 0.1)


func test_the_baked_region_matches_the_geometry_not_the_svg_canvas() -> void:
	# A 64x64 SVG holding a 32x32 rect at 16,16 is 2 cells of art at 16 px per cell -- the export
	# region follows the art plus the standard slack, not the document's declared size.
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect x="16" y="16" width="32" height="32" fill="#ff0000"/></svg>')
	assert_eq(ExportBounds.compute(doc), Rect2i(0, 0, 4, 4))


func test_painter_order_is_preserved_through_the_bake() -> void:
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect x="0" y="0" width="64" height="64" fill="#ff0000"/>'
		+ '<rect x="16" y="16" width="32" height="32" fill="#0000ff"/></svg>')
	var baked := _bake(doc)
	assert_gt(_color_at(baked, Vector2(2, 2)).b, 0.9, "the later rect must win where they overlap")
	assert_gt(_color_at(baked, Vector2(0.5, 0.5)).r, 0.9, "the earlier rect shows where it does not")


# --- holes, an SVG import's real ring pair, or (below) a grid TopologyOps.add_hole -----------------

func test_a_donut_bakes_with_a_real_hole() -> void:
	# One path, two rings wound opposite ways: the standard way every authoring tool emits a hole.
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<path fill="#00ff00" d="M0 0 L64 0 L64 64 L0 64 Z M16 48 L48 48 L48 16 L16 16 Z"/></svg>')
	var baked := _bake(doc)
	assert_true(_inside(baked, Vector2(0.5, 0.5)), "the ring itself must be inside")
	assert_false(_inside(baked, Vector2(2, 2)), "the donut hole must bake as OUTSIDE")


func test_a_hole_shows_the_shape_beneath_it_rather_than_the_holed_shape() -> void:
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect x="16" y="16" width="32" height="32" fill="#ff0000"/>'
		+ '<path fill="#0000ff" d="M0 0 L64 0 L64 64 L0 64 Z M16 48 L48 48 L48 16 L16 16 Z"/></svg>')
	var baked := _bake(doc)
	assert_gt(_color_at(baked, Vector2(2, 2)).r, 0.9, "the hole must reveal the red rect")
	assert_gt(_color_at(baked, Vector2(0.5, 0.5)).b, 0.9, "the ring keeps its own blue")


## The regression this feature actually fixes: before StrokeBoundarySampler's grid branch learned
## to pull a cutting Hole's own polygon out into `holes[]` (see .claude/docs/HOLES.md), a Hole face
## baked as ordinary solid SDF coverage -- only the colour pass ever read its alpha, so the exported
## SILHOUETTE was never actually cut for a grid asset (every already-SvgToGrid-converted asset baked
## wrong). Same donut shape as the SVG test above, authored as a grid shape + TopologyOps.add_hole.
func test_a_grid_donut_bakes_with_a_real_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.GREEN)
	TopologyOps.add_hole(doc, fid)
	var baked := _bake(doc)
	assert_true(_inside(baked, Vector2(4.5, 4.5)), "the ring itself must be inside")
	assert_false(_inside(baked, Vector2(8, 8)), "the grid hole must bake as OUTSIDE")


func test_a_grid_hole_shows_the_shape_beneath_it_rather_than_the_holed_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 6, layer, Color.RED)  # background, painted first
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.GREEN)
	TopologyOps.add_hole(doc, fid)
	var baked := _bake(doc)
	assert_gt(_color_at(baked, Vector2(8, 8)).r, 0.9, "the hole must reveal the red background")
	assert_gt(_color_at(baked, Vector2(4.5, 4.5)).g, 0.9, "the ring keeps its own green")


# --- strokes, which the grid model needs a derived Border face for -------------------------------

func test_a_stroked_line_bakes_as_real_geometry() -> void:
	# An open path with no fill draws nothing at all in the grid model; here the stroke IS the shape.
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<path d="M8 32 L56 32" fill="none" stroke="#ff0000" stroke-width="16"/></svg>')
	var baked := _bake(doc)
	assert_size(baked["built"]["polygons"], 1)
	assert_true(_inside(baked, Vector2(2, 2)), "the middle of the stroke must be inside")
	assert_false(_inside(baked, Vector2(2, 0.9)), "well above the stroke must be outside")


func test_paint_order_stroke_puts_the_outline_behind_the_fill() -> void:
	# The SVG equivalent of a Border: no derived face, no resync pass, arbitrary width.
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect x="16" y="16" width="32" height="32" fill="#ff0000" stroke="#0000ff"'
		+ ' stroke-width="16" paint-order="stroke fill"/></svg>')
	# The rect spans cells 1..3; a 1-cell stroke straddles that edge, so the outline is only visible
	# in the half-cell band OUTSIDE the fill (0.5..1.0). Inside the fill the fill wins, which is
	# exactly what "behind" means.
	var baked := _bake(doc)
	assert_gt(_color_at(baked, Vector2(2, 2)).r, 0.9, "the fill must still win in the middle")
	assert_gt(_color_at(baked, Vector2(1.2, 2)).r, 0.9, "the fill wins right up to its own edge")
	assert_gt(_color_at(baked, Vector2(0.75, 2)).b, 0.9, "the outline shows in the band outside it")


func test_a_stroke_extends_the_exported_region() -> void:
	var plain := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect x="16" y="16" width="32" height="32" fill="#ff0000"/></svg>')
	var stroked := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect x="16" y="16" width="32" height="32" fill="#ff0000" stroke="#000" stroke-width="16"/></svg>')
	assert_gt(ExportBounds.compute(stroked).size.x, ExportBounds.compute(plain).size.x)


# --- gradients -----------------------------------------------------------------------------------

func test_a_gradient_fill_survives_to_the_baked_colour_image() -> void:
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<defs><linearGradient id="g"><stop offset="0" stop-color="#ff0000"/>'
		+ '<stop offset="1" stop-color="#0000ff"/></linearGradient></defs>'
		+ '<rect x="0" y="0" width="64" height="64" fill="url(#g)"/></svg>')
	var baked := _bake(doc)
	var left := _color_at(baked, Vector2(0.3, 2))
	var right := _color_at(baked, Vector2(3.7, 2))
	assert_gt(left.r, right.r, "the gradient must run red to blue across the shape")
	assert_gt(right.b, left.b)


# --- the metadata that decides how the game class is generated -----------------------------------

func test_render_category_and_tile_period_apply_to_an_svg_asset_unchanged() -> void:
	# These live on AssetDocument, not on either geometry model, which is why codegen, the manifest
	# and the terrain/creature branches all work on an SVG asset for free.
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<rect width="64" height="64" fill="#888888"/></svg>')
	doc.render_category = "terrain"
	doc.tile_period = 4
	doc.terrain_family = "stone"
	var back := AssetDocument.new()
	back.from_json(doc.to_json())
	assert_true(back.is_svg())
	assert_eq(back.render_category, "terrain")
	assert_eq(ExportBounds.compute(back), Rect2i(0, 0, 4, 4))


func test_terrain_wrap_carries_svg_holes_onto_its_duplicates() -> void:
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<path fill="#00ff00" d="M0 0 L64 0 L64 64 L0 64 Z M16 48 L48 48 L48 16 L16 16 Z"/></svg>')
	doc.tile_period = 4
	var built := StrokeBoundarySampler.build(doc, Vector2.ZERO, 8.0)
	var wrapped := TerrainWrap.wrap(built, 4.0, 1.0)
	assert_has(wrapped.keys(), "holes")
	assert_size(wrapped["holes"], (wrapped["polygons"] as Array).size())
	# The originals kept their hole, and so did every wrapped duplicate.
	for entry: Array in wrapped["holes"]:
		assert_size(entry, 1)


# --- round trip ----------------------------------------------------------------------------------

func test_a_document_saved_and_reloaded_bakes_identically() -> void:
	var doc := _document_from('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">'
		+ '<path fill="#00ff00" d="M0 0 L64 0 L64 64 L0 64 Z M16 48 L48 48 L48 16 L16 16 Z"/>'
		+ '<path d="M8 32 L56 32" fill="none" stroke="#ff0000" stroke-width="8"/></svg>')
	var back := AssetDocument.new()
	back.from_json(doc.to_json())
	var a := _bake(doc)
	var b := _bake(back)
	assert_eq(a["bounds"], b["bounds"])
	assert_eq((a["sdf"] as Image).get_data(), (b["sdf"] as Image).get_data())
	assert_eq((a["color"] as Image).get_data(), (b["color"] as Image).get_data())
