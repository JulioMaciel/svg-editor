class_name AtlasBake
extends RefCounted
## ONE asset's bake, pure: AssetDocument -> the SDF + colour control images Atlas Export packs.
## Shared by AtlasExportCoordinator (per cache miss; `bake` runs on a WorkerThreadPool worker) and
## AssetPreviewRenderer (the headless "what the game will show"), so a preview IS the export's own
## bake rather than a hand-kept imitation of it -- the preview used to set up its own dims, bake its
## SDF 4x coarser than the shipped one and skip TerrainWrap, so none of those paths could be seen
## without launching the game.
##
## Two halves: `prepare` (main thread: geometry, frame, densities) and `bake` (no Node/Viewport/
## autoload access -- safe on a worker). The coordinator adds what only it can make between the two:
## the GPU-baked pattern images and the colour variants.

## Floor on the SDF's encoded spread, in RENDER texels. The spread is nominally one grid cell
## (GamePreviewRenderer.SDF_SPREAD_CELLS), but past a 256-cell frame one cell is under 4 render texels
## and the field saturates within a texel or two of the edge, which bilinear reconstruction cannot
## recover. The shader never needs the spread's unit -- its antialiasing band is `fwidth` of the very
## distance it decodes, so a per-asset scale cancels -- so a wider spread for a huge asset is free.
const MIN_SPREAD_TEXELS := 4.0


## The job `bake` runs for `doc`: its export frame (`bounds`), the sampled geometry (`built`,
## StrokeBoundarySampler's dictionary, seam-wrapped for a terrain), the three bake resolutions
## (packing `bake_*`, shipped SDF `sdf_render_*`, colour `color_bake_*`), the SDF `spread`, and
## whether the colour pass needs its full density (`needs_hi_res_color`). The caller sets
## `variant_colors` (one `colors` array per colour-variant image; `prepare` fills in just the asset's
## own) and, for a textured asset, `pattern_images`/`pattern_uv_scale`.
##
## `max_side` (0 = none) caps every image the bake makes at that many pixels a side -- a bake TEST's
## rule (CLAUDE.md "Headless render": 128). The packing dims shrink until the larger of the two
## finer passes fits, so the job keeps the export's own shape, just coarser.
static func prepare(doc: AssetDocument, max_side: int = 0) -> Dictionary:
	var bounds := ExportBounds.compute(doc)
	var dims := GamePreviewRenderer.sdf_bake_dims(bounds.size.x, bounds.size.y)
	if max_side > 0:
		var finest := maxi(GamePreviewRenderer.SDF_RENDER_MULTIPLIER, GamePreviewRenderer.COLOR_BAKE_MULTIPLIER)
		dims = _capped_dims(dims, bounds.size, maxi(1, max_side / finest))
	var color_dims := GamePreviewRenderer.color_bake_dims(dims)
	var sdf_dims := GamePreviewRenderer.hi_res_sdf_dims(dims)
	var render_cell: float = minf(float(sdf_dims["cell_size"]), float(color_dims["cell_size"]))
	var spread := spread_for(float(sdf_dims["cell_size"]))
	# Curves are sampled at the density of the finest pass that will read them.
	var built := StrokeBoundarySampler.build(doc, -Vector2(bounds.position), 1.0 / maxf(render_cell, 0.0001))
	var is_terrain := doc.render_category == AssetClassNaming.RENDER_CATEGORY_TERRAIN and doc.tile_period > 0
	if is_terrain:
		# Seam-wrap the baked geometry so the SDF/color bake genuinely tiles the plane instead of
		# fading/repeating out at the patch edge -- see TerrainWrap's own doc comment and
		# .claude/docs/TERRAINS.md. Margin is the SDF's own spread (the only distance PolygonSdf.bake
		# actually reconstructs) plus a little headroom.
		built = TerrainWrap.wrap(built, float(doc.tile_period), spread + 0.5)
	var needs_hi_res := _any_valid(built["paint"])
	for rid: int in (built["pattern_recipe_ids"] as Array[int]):
		if rid != -1:
			needs_hi_res = true
	return {
		"bounds": bounds, "built": built, "is_terrain": is_terrain, "spread": spread,
		"bake_w": dims["bake_w"], "bake_h": dims["bake_h"], "cell_size": dims["cell_size"],
		"sdf_render_w": sdf_dims["bake_w"], "sdf_render_h": sdf_dims["bake_h"],
		"sdf_render_cell_size": sdf_dims["cell_size"],
		"color_bake_w": color_dims["bake_w"], "color_bake_h": color_dims["bake_h"],
		"color_cell_size": color_dims["cell_size"],
		"needs_hi_res_color": needs_hi_res,
		"variant_colors": [built["colors"]] as Array[Array],
	}


## The SDF's encoded spread for a bake whose render texel is `render_cell_size` cells: one grid cell,
## widened to MIN_SPREAD_TEXELS render texels where a cell is fewer.
static func spread_for(render_cell_size: float) -> float:
	return maxf(GamePreviewRenderer.SDF_SPREAD_CELLS, MIN_SPREAD_TEXELS * render_cell_size)


## Runs `job` (`prepare`'s, plus the caller's `variant_colors`/patterns): ONE SDF -- every colour
## variant shares the asset's geometry, so baking it per variant only repeated the costliest pass --
## and one colour image per `variant_colors` entry. Returns `{"sdf", "colors": Array[Image], "sdf_ms",
## "color_ms"}`, self-timed with thread-local clock reads only.
##
## The SDF always bakes at `sdf_render_*` (GamePreviewRenderer.hi_res_sdf_dims): a thin stroke needs
## the real texel density whatever its fill. `needs_hi_res_color` picks the colour pass's own
## resolution: true bakes directly at `color_bake_*` (a real gradient/pattern's spatial detail); false
## resolves the flat fills at the packing dims and hands `PolygonSdf.bake_color` the
## COLOR_BAKE_MULTIPLIER as its `upscale` -- 16x fewer texels tested, same output dims, seams and
## thin detail still resolved on the fine grid (see bake_color).
static func bake(job: Dictionary) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var built: Dictionary = job["built"]
	var polygons: Array[PackedVector2Array] = built["polygons"]
	var holes: Array = built.get("holes", [])
	var paint: Array[Callable] = built["paint"]
	var uv_offsets: Array[Vector2] = built.get("uv_offsets", [] as Array[Vector2])
	var opacity: PackedFloat32Array = built.get("opacity", PackedFloat32Array())
	var pattern_images: Array[Image] = job.get("pattern_images", [] as Array[Image])
	var pattern_uv_scale: Array[float] = job.get("pattern_uv_scale", [] as Array[float])
	var sdf := PolygonSdf.bake(polygons, job["sdf_render_w"], job["sdf_render_h"], job["spread"],
		job["sdf_render_cell_size"], holes)
	var t1 := Time.get_ticks_msec()
	var images: Array[Image] = []
	for colors: Array[Color] in (job["variant_colors"] as Array):
		if job["needs_hi_res_color"]:
			images.append(PolygonSdf.bake_color(polygons, colors, job["color_bake_w"], job["color_bake_h"],
				job["color_cell_size"], pattern_images, pattern_uv_scale, paint, uv_offsets, holes,
				GamePreviewRenderer.COLOR_EDGE_SAMPLES, 1, opacity))
		else:
			images.append(PolygonSdf.bake_color(polygons, colors, job["bake_w"], job["bake_h"],
				job["cell_size"], pattern_images, pattern_uv_scale, paint, uv_offsets, holes,
				GamePreviewRenderer.COLOR_EDGE_SAMPLES, GamePreviewRenderer.COLOR_BAKE_MULTIPLIER, opacity))
	var t2 := Time.get_ticks_msec()
	return {"sdf": sdf, "colors": images, "sdf_ms": t1 - t0, "color_ms": t2 - t1}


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


## `paint` is index-parallel -- one INVALID Callable per flat fill -- so "is it empty" is never the
## question, only "is any entry valid". Checking emptiness sent every flat asset down the 16x dense
## colour path: 89s of a 111s preview render of maga5.5_grid (2026-09-24).
static func _any_valid(paint: Array[Callable]) -> bool:
	for c in paint:
		if c.is_valid():
			return true
	return false
