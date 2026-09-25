class_name AssetPreviewRenderer
extends RefCounted
## Renders ONE AssetDocument to an Image the way the game will show it, with no atlas, no export
## target dir and no scene tree -- the bake AtlasExportCoordinator performs, run for a single asset
## and composited through SdfComposite.
##
## Exists for the reference-image asset generation loop (.claude/docs/ASSET_GENERATION.md): an agent
## authoring an asset has to SEE its own output at game scale to judge "readable at very small
## scale", and CLAUDE.md forbids launching the EXE for a visual check. Deliberately reproduces the
## real pipeline rather than drawing the model directly -- what matters is what the SDF bake plus the
## crisp-edge reconstruction actually produce, which is not the same picture as the editor canvas.
##
## Pure logic: no UI, no Settings autoload, no file IO. Model-agnostic, because it only touches the
## two seam calls (ExportBounds.compute / StrokeBoundarySampler.build) that both asset kinds answer
## identically -- see CLAUDE.md "An asset has a kind".

## A mid-brown ground, so partial coverage at the silhouette edge is actually visible in the PNG
## instead of fading into white. Same value tools/sim_game_shader.gd composites over.
const DEFAULT_BG := Color(0.35, 0.22, 0.14)


## `px_per_cell` is OUTPUT pixels per grid cell -- the game's own tile scale, not the document's
## `px_per_cell` (which is an SVG-import unit) and not the bake density (which comes from
## GamePreviewRenderer.sdf_bake_dims). A 3-cell-wide asset at 32 renders 96px wide.
## `max_side` (optional, 0 = none) caps every image this makes -- the SDF bake, the colour bake and
## the composite -- at that many pixels on its longest side: a bake TEST's rule (128, CLAUDE.md
## "Headless render"), since an unfitted converted asset otherwise composites 10k px wide and its
## colour bake alone ran ~4 minutes.
static func render(doc: AssetDocument, px_per_cell: int, bg: Color = DEFAULT_BG, max_side: int = 0) -> Image:
	var baked := bake(doc, max_side)
	var bounds: Rect2i = baked["bounds"]
	var scale := maxi(1, px_per_cell)
	var out_size := Vector2i(maxi(1, bounds.size.x * scale), maxi(1, bounds.size.y * scale))
	if max_side > 0:
		out_size = _fit(out_size, max_side)
	return SdfComposite.compose(baked["sdf"], baked["color"], out_size, bg)


## The bake half on its own: `{"bounds": Rect2i, "sdf": Image, "color": Image, "cell_size": float}`.
## Split out so a caller can report the export frame (what Atlas Export would pack) without paying
## for the composite, and so tests can assert on the bake and the composite separately. `max_side`:
## see `render`.
static func bake(doc: AssetDocument, max_side: int = 0) -> Dictionary:
	var bounds := ExportBounds.compute(doc)
	var dims := GamePreviewRenderer.sdf_bake_dims(bounds.size.x, bounds.size.y)
	if max_side > 0:
		dims = _capped_dims(dims, bounds.size, max_side)
	var bake_w: int = dims["bake_w"]
	var bake_h: int = dims["bake_h"]
	var cell: float = dims["cell_size"]
	# Curve flatness is driven by the density actually being baked at, so pass the real value rather
	# than the 1.0 default -- an under-sampled curve bakes visible facets.
	var built := StrokeBoundarySampler.build(doc, -Vector2(bounds.position), 1.0 / cell)
	var polygons: Array[PackedVector2Array] = built["polygons"]
	var colors: Array[Color] = built["colors"]
	var paint: Array[Callable] = built["paint"]
	var holes: Array = built.get("holes", [])
	var sdf := PolygonSdf.bake(polygons, bake_w, bake_h, GamePreviewRenderer.SDF_SPREAD_CELLS, cell, holes)
	return {
		"bounds": bounds,
		"cell_size": cell,
		"sdf": sdf,
		"color": _bake_color(polygons, colors, paint, holes, bake_w, bake_h, cell, max_side),
	}


## `dims` (GamePreviewRenderer.sdf_bake_dims' shape) coarsened until its longest side is at most
## `max_side` -- the same frame at a larger cell size.
static func _capped_dims(dims: Dictionary, cells: Vector2i, max_side: int) -> Dictionary:
	if maxi(int(dims["bake_w"]), int(dims["bake_h"])) <= max_side:
		return dims
	var cell := float(maxi(cells.x, cells.y)) / float(max_side)
	return {
		"bake_w": clampi(roundi(float(cells.x) / cell), 1, max_side),
		"bake_h": clampi(roundi(float(cells.y) / cell), 1, max_side),
		"cell_size": cell,
	}


## `size` scaled down (never up) so its longest side is at most `max_side`.
static func _fit(size: Vector2i, max_side: int) -> Vector2i:
	var longest := maxi(size.x, size.y)
	if longest <= max_side:
		return size
	var f := float(max_side) / float(longest)
	return Vector2i(clampi(floori(float(size.x) * f), 1, max_side), clampi(floori(float(size.y) * f), 1, max_side))


## The color control texture, at GamePreviewRenderer.COLOR_BAKE_MULTIPLIER times the SDF's own
## resolution either way -- mirroring AtlasExportCoordinator._bake_job's `needs_hi_res_color` split.
## A flat-fill-only asset (which is every generated one, and most hand-authored ones) resolves its
## winners on the coarse grid and only supersamples the seams between them; only a gradient or
## pattern fill, whose color genuinely varies within a coarse texel, pays for the full dense bake.
static func _bake_color(polygons: Array[PackedVector2Array], colors: Array[Color],
		paint: Array[Callable], holes: Array, bake_w: int, bake_h: int, cell: float,
		max_side: int = 0) -> Image:
	var mult := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	if max_side > 0:
		mult = clampi(max_side / maxi(bake_w, bake_h), 1, mult)
	var edge := GamePreviewRenderer.COLOR_EDGE_SAMPLES
	# `paint` is index-parallel with `polygons` -- one entry per polygon, an INVALID Callable for every
	# flat fill -- so "is it empty" is never the question; AtlasExportCoordinator asks "is any entry
	# valid". Checking emptiness sent every flat asset down the 16x dense path: 89s of a 111s preview
	# render of maga5.5_grid (2026-09-24).
	if not _any_valid(paint):
		return PolygonSdf.bake_color(polygons, colors, bake_w, bake_h, cell,
				[], [], paint, [], holes, edge, mult)
	return PolygonSdf.bake_color(polygons, colors, bake_w * mult, bake_h * mult, cell / float(mult),
			[], [], paint, [], holes, edge, 1)


static func _any_valid(paint: Array[Callable]) -> bool:
	for c in paint:
		if c.is_valid():
			return true
	return false
