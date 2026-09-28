class_name AssetPreviewRenderer
extends RefCounted
## Renders ONE AssetDocument to an Image the way the game will show it, with no atlas, no export
## target dir and no scene tree -- the bake AtlasExportCoordinator performs (`AtlasBake`, the same
## code, not a copy of it), run for a single asset and composited through SdfComposite.
##
## Exists for the reference-image asset generation loop (.claude/docs/ASSET_GENERATION.md): an agent
## authoring an asset has to SEE its own output at game scale to judge "readable at very small
## scale", and CLAUDE.md forbids launching the EXE for a visual check. Deliberately reproduces the
## real pipeline rather than drawing the model directly -- what matters is what the SDF bake plus the
## crisp-edge reconstruction actually produce, which is not the same picture as the editor canvas.
## Two things it leaves out, both needing the export's own context: hand-painted patterns (a GPU bake
## through TextureBaker; a textured face shows its flat tint) and colour variants (the base colours).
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
	return finish_render(prepare_render(doc, px_per_cell, max_side), bg)


## `render`'s main-thread half (AtlasBake.prepare + the output size), for a caller that runs the rest
## on a worker (the Recycle Bin's hover preview). Hand the result to `finish_render`.
static func prepare_render(doc: AssetDocument, px_per_cell: int, max_side: int = 0) -> Dictionary:
	var job := AtlasBake.prepare(doc, max_side)
	var bounds: Rect2i = job["bounds"]
	var scale := maxi(1, px_per_cell)
	var out_size := Vector2i(maxi(1, bounds.size.x * scale), maxi(1, bounds.size.y * scale))
	if max_side > 0:
		out_size = _fit(out_size, max_side)
	return {"job": job, "out_size": out_size}


## `render`'s worker-safe half: the bake plus the composite, no Node/autoload access.
static func finish_render(prepared: Dictionary, bg: Color = DEFAULT_BG) -> Image:
	var baked := AtlasBake.bake(prepared["job"])
	return SdfComposite.compose(baked["sdf"], (baked["colors"] as Array[Image])[0], prepared["out_size"], bg)


## The bake half on its own: `{"bounds": Rect2i, "sdf": Image, "color": Image, "cell_size": float}`
## (`cell_size`: the packing texel, as Atlas Export records it). Split out so a caller can report the
## export frame (what Atlas Export would pack) without paying for the composite, and so tests can
## assert on the bake and the composite separately. `max_side`: see `render`.
static func bake(doc: AssetDocument, max_side: int = 0) -> Dictionary:
	var job := AtlasBake.prepare(doc, max_side)
	var baked := AtlasBake.bake(job)
	return {
		"bounds": job["bounds"],
		"cell_size": job["cell_size"],
		"sdf": baked["sdf"],
		"color": (baked["colors"] as Array[Image])[0],
	}


## `size` scaled down (never up) so its longest side is at most `max_side`.
static func _fit(size: Vector2i, max_side: int) -> Vector2i:
	var longest := maxi(size.x, size.y)
	if longest <= max_side:
		return size
	var f := float(max_side) / float(longest)
	return Vector2i(clampi(floori(float(size.x) * f), 1, max_side), clampi(floori(float(size.y) * f), 1, max_side))
