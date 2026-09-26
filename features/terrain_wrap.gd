class_name TerrainWrap
extends RefCounted
## Duplicates border-touching polygons of a terrain doc's baked geometry at the 8 tile-period
## offsets, so PolygonSdf.bake/bake_color see geometry that genuinely tiles the plane instead of
## fading out at the patch edge — see .claude/docs/TERRAINS.md for the full rationale (the SDF's
## `1 - smoothstep(-aa, aa, d)` coverage crosses zero exactly at an untreated face's own boundary,
## which IS the patch edge for a full-square terrain fill, so every exported patch would render
## with a soft transparent rim without this). Mirrors the same 8-copy ±period offsets the canvas's
## own seam-ghost preview already draws (`CanvasView._draw_tiling_ghosts`) — this is that same
## wraparound, applied to the actual bake instead of just the preview.
##
## Pure Dictionary -> Dictionary transform over `StrokeBoundarySampler.build`'s own output shape
## (`polygons`/`colors`/`paint`/`pattern_recipe_ids`/`tint_target`, index-parallel) — no Image/
## Node/RenderingServer dependency, so it's headless-unit-testable like PolygonSdf itself. Called
## by AtlasExportCoordinator only when `doc.render_category == RENDER_CATEGORY_TERRAIN` (which
## itself requires `tile_period > 0`, enforced before this is ever reached).
##
## Only polygons whose bbox actually reaches within `margin` of the period square's own edge are
## duplicated — an interior polygon's copies can never influence a texel near the seam, and
## wrapping every polygon unconditionally would be pure cost (the bake is O(pixels × segments), and
## naive wrapping multiplies polygon count by 9).
##
## A duplicate's `paint` callable (gradient/vertex-color sampler) is compensated to sample the
## ORIGINAL callable at `p - offset` — since `offset` is an exact multiple of `period`, this makes
## the duplicate's baked color at any point identical to what a true infinite periodic tiling of
## the original gradient would produce there (the same compensation a real translate-then-resample
## would need). A flat-color polygon (`paint[i]` invalid) needs no compensation — `colors[idx]` is
## position-independent — so its duplicates just carry `Callable()` through unchanged. Pattern
## fills are compensated the same way, but via the returned `uv_offsets` array instead (patterns
## are sampled in `PolygonSdf.bake_color` itself, not through a `paint` callable) — see
## `PolygonSdf.bake_color`'s own `uv_offsets` parameter.

## The 8 neighbor offsets (in period units) a border-touching polygon is duplicated at — same set
## `CanvasView._draw_tiling_ghosts` draws for the live preview.
const _NEIGHBOR_OFFSETS: Array[Vector2] = [
	Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1),
	Vector2(-1, 0), Vector2(1, 0),
	Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1),
]


## `built` is `StrokeBoundarySampler.build`'s return dict. `period` is the doc's own
## `tile_period` (grid cells). `margin` is how close (grid cells) to the period square's edge a
## polygon's bbox must reach to count as border-touching — callers should pass at least the bake's
## own SDF spread (`GamePreviewRenderer.SDF_SPREAD_CELLS`) plus a texel or two of headroom, so nothing
## just inside the spread band is missed.
##
## Returns a new dict with the same keys as `built` plus `uv_offsets: Array[Vector2]` — index-parallel
## with `polygons`, zero for every original entry, the wrap offset for every duplicate. Each polygon's
## duplicates come RIGHT AFTER it, so they keep its place in paint order: the colour pass's
## topmost-containing-wins rule then paints a wrapped copy of a low shape under a higher original on
## the opposite edge, as a true tiling would. (Appending every duplicate after every original put a
## wrapped low shape over whatever sat above it there.)
static func wrap(built: Dictionary, period: float, margin: float) -> Dictionary:
	var polygons: Array[PackedVector2Array] = built["polygons"]
	var colors: Array[Color] = built["colors"]
	var paint: Array[Callable] = built["paint"]
	var pattern_recipe_ids: Array[int] = built["pattern_recipe_ids"]
	var tint_target: Array[bool] = built["tint_target"]
	# Always empty for a grid document; an SVG one can have real holes (see .claude/docs/
	# SVG_ASSETS.md), and they have to be carried AND offset onto every wrapped duplicate -- a
	# duplicate that lost its holes would tile as a solid blob against a holed original.
	var holes: Array = built.get("holes", [])
	# Short/empty = 1.0 (an SVG document's), carried the same way.
	var opacity: PackedFloat32Array = built.get("opacity", PackedFloat32Array())

	var out_polygons: Array[PackedVector2Array] = []
	var out_colors: Array[Color] = []
	var out_paint: Array[Callable] = []
	var out_pattern_recipe_ids: Array[int] = []
	var out_tint_target: Array[bool] = []
	var out_holes: Array = []
	var out_opacity := PackedFloat32Array()
	var uv_offsets: Array[Vector2] = []

	for i in polygons.size():
		var poly: PackedVector2Array = polygons[i]
		var own_holes: Array = holes[i] if i < holes.size() else []
		var own_opacity := opacity[i] if i < opacity.size() else 1.0
		out_polygons.append(poly)
		out_colors.append(colors[i])
		out_paint.append(paint[i])
		out_pattern_recipe_ids.append(pattern_recipe_ids[i])
		out_tint_target.append(tint_target[i])
		out_holes.append(own_holes)
		out_opacity.append(own_opacity)
		uv_offsets.append(Vector2.ZERO)
		if poly.is_empty() or not _touches_border(poly, period, margin):
			continue
		var orig_paint: Callable = paint[i]
		for n in _NEIGHBOR_OFFSETS:
			var world_o: Vector2 = n * period
			var dup := PackedVector2Array()
			dup.resize(poly.size())
			for k in poly.size():
				dup[k] = poly[k] + world_o
			out_polygons.append(dup)
			out_colors.append(colors[i])
			out_pattern_recipe_ids.append(pattern_recipe_ids[i])
			out_tint_target.append(tint_target[i])
			out_opacity.append(own_opacity)
			var dup_holes: Array = []
			for hole: PackedVector2Array in own_holes:
				var moved := PackedVector2Array()
				moved.resize(hole.size())
				for k in hole.size():
					moved[k] = hole[k] + world_o
				dup_holes.append(moved)
			out_holes.append(dup_holes)
			if orig_paint.is_valid():
				out_paint.append(func(p: Vector2) -> Color: return orig_paint.call(p - world_o))
			else:
				out_paint.append(Callable())
			uv_offsets.append(world_o)

	return {
		"polygons": out_polygons, "holes": out_holes, "colors": out_colors, "paint": out_paint,
		"pattern_recipe_ids": out_pattern_recipe_ids, "tint_target": out_tint_target,
		"opacity": out_opacity, "uv_offsets": uv_offsets,
	}


static func _touches_border(poly: PackedVector2Array, period: float, margin: float) -> bool:
	var b := _bbox(poly)
	return b.position.x < margin or b.position.y < margin \
		or b.position.x + b.size.x > period - margin \
		or b.position.y + b.size.y > period - margin


static func _bbox(poly: PackedVector2Array) -> Rect2:
	var b := Rect2(poly[0], Vector2.ZERO)
	for i in range(1, poly.size()):
		b = b.expand(poly[i])
	return b
