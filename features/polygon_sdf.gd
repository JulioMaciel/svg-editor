class_name PolygonSdf
extends RefCounted
## Pure analytic signed-distance-field math over a set of closed polygons (grid-cell space) —
## negative inside, positive outside, magnitude = distance to the nearest boundary segment. Used to
## bake a small control texture GamePreviewRenderer's crisp-edges shader pass samples at runtime
## (same "bake at author/export time, thin generic shader at runtime" split every other
## GLSL-backed feature here uses — TextureRecipe/OutlineStyle/ShaderCodegen). Reuses Godot's own
## Geometry2D.is_point_in_polygon/get_closest_point_to_segment rather than re-deriving
## point-in-polygon/point-to-segment math by hand.
##
## Analytic (from the real face-boundary geometry, via FaceBoundarySampler) rather than derived
## from a rasterized coverage mask — a raster-derived field would just re-bake the same pixel-grid
## quantization the whole feature exists to get rid of.

## Signed distance from `p` to a single closed polygon: negative inside, positive outside,
## magnitude = distance to the nearest edge segment. `poly` needs >= 2 points; a degenerate
## (<2-point) polygon can't bound anything, so it contributes no influence (+INF, never wins a min).
static func polygon_signed_distance(p: Vector2, poly: PackedVector2Array) -> float:
	var n := poly.size()
	if n < 2:
		return INF
	var best := INF
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(p, a, b)
		best = minf(best, p.distance_to(closest))
	var sign := -1.0 if Geometry2D.is_point_in_polygon(p, poly) else 1.0
	return best * sign


## Signed distance to the union of `polygons` — min() over each polygon's own signed distance is
## the exact union SDF (the "most inside, or least outside" polygon wins at every point).
## `bboxes` (optional, same index as `polygons` — see `_bbox`/`_bbox_distance_lower_bound`) lets a
## caller baking many pixels over the same polygon set skip a polygon's full O(edges) loop when it
## provably cannot beat the running minimum — see those two helpers' own doc comments for the
## exactness proof. A short/omitted `bboxes` (the default `[]`) disables pruning for any polygon past
## its length, reproducing every prior caller's exact behavior unchanged.
## `holes` (optional, same index as `polygons`) lists the polygons SUBTRACTED from each one -- a
## letter's counter, a donut's middle. Subtraction is PER SHAPE, `max(d_outer, -d_hole)`, not a
## global second union: a hole belongs to the shape that owns it, and punching it through every
## other shape that happens to pass underneath would be wrong. An omitted/short `holes` (the default
## `[]`) reproduces every prior caller's exact behavior, so a grid document bakes byte-identically.
static func union_signed_distance(p: Vector2, polygons: Array[PackedVector2Array], bboxes: Array[Rect2] = [], holes: Array = []) -> float:
	var best := INF
	for i in polygons.size():
		if i < bboxes.size():
			var lb := _bbox_distance_lower_bound(p, bboxes[i])
			# lb > 0 means `p` sits outside this polygon's own bbox, so it's outside the polygon
			# itself too (a polygon's boundary always lies within its own bbox) -- its signed distance
			# is therefore positive and >= lb, so it cannot lower an already-as-good-or-better `best`.
			# lb == 0 (p inside/on the bbox) gives no useful bound -- always fall through and evaluate.
			# Subtracting holes only ever RAISES a shape's distance, so the bound stays valid.
			if lb > 0.0 and lb >= best:
				continue
		best = minf(best, _shape_signed_distance(p, polygons[i], _holes_at(holes, i)))
	return best


## One shape's signed distance with its own holes cut out: `max(d_outer, -d_hole)` per hole, the
## standard SDF difference. Inside a hole, `-d_hole` is positive and wins, so the point reads as
## outside the shape; near the hole's rim the magnitude is the true distance to that rim, which is
## what keeps the baked edge crisp there rather than smeared.
static func _shape_signed_distance(p: Vector2, poly: PackedVector2Array, holes: Array) -> float:
	var d := polygon_signed_distance(p, poly)
	for hole: PackedVector2Array in holes:
		if hole.size() >= 3:
			d = maxf(d, -polygon_signed_distance(p, hole))
	return d


## `holes[i]` as a plain Array, tolerating a short or absent list -- lets every caller that has no
## holes pass nothing at all.
static func _holes_at(holes: Array, i: int) -> Array:
	if i >= holes.size():
		return []
	var entry: Array = holes[i]
	return entry


static func _in_any_hole(p: Vector2, holes: Array) -> bool:
	for hole: PackedVector2Array in holes:
		if hole.size() >= 3 and Geometry2D.is_point_in_polygon(p, hole):
			return true
	return false


## Axis-aligned bounding box of `poly` — pure per-pixel-culling helper (see
## `_bbox_distance_lower_bound`), not persisted or exposed beyond this file's own bake functions.
static func _bbox(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var r := Rect2(poly[0], Vector2.ZERO)
	for i in range(1, poly.size()):
		r = r.expand(poly[i])
	return r


static func _bboxes_of(polygons: Array[PackedVector2Array]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for poly in polygons:
		out.append(_bbox(poly))
	return out


## A valid LOWER BOUND on the true unsigned distance from `p` to the polygon whose bounding box is
## `bbox` — 0 whenever `p` is inside/on `bbox` (no useful bound then, since the polygon could still be
## anywhere from deeply-containing `p` to just barely missing it), else the exact distance from `p` to
## `bbox`'s own nearest edge/corner. Always a safe pruning bound: a polygon's boundary lies entirely
## within its own bbox by construction, so the true distance to the polygon can never be smaller than
## the distance to the (possibly much simpler, O(1)) bbox that contains it.
static func _bbox_distance_lower_bound(p: Vector2, bbox: Rect2) -> float:
	var dx := maxf(maxf(bbox.position.x - p.x, p.x - bbox.end.x), 0.0)
	var dy := maxf(maxf(bbox.position.y - p.y, p.y - bbox.end.y), 0.0)
	return Vector2(dx, dy).length()


## Bakes `polygons` (grid-cell space) into a `width`x`height` control image, sampled at each
## texel's center. `cell_size` (default 1.0, i.e. one texel per grid cell) scales texel index ->
## world position, so callers can supersample a small canvas into a larger control texture — a
## single-channel SDF baked 1:1 and bilinearly reconstructed visibly rounds convex corners (their
## true position lives at sub-texel precision a 1:1 bake never captures); a finer `cell_size` shrinks
## that rounding radius without changing this function's own math (see GamePreviewRenderer.
## SDF_BAKE_SUPERSAMPLE, DEVLOG 2026-07-17 (12)). Distance is clamped to +/-`spread_cells` (still in
## grid-cell units, independent of `cell_size`) and encoded to 0..1 (0.5 = the boundary itself) —
## GamePreviewRenderer's shader decodes it back to a signed distance and reconstructs a
## screen-space-consistent antialiased edge via fwidth, so `spread_cells` only needs enough headroom
## to avoid clipping right at the boundary, not to cover the whole shape.
static func bake(polygons: Array[PackedVector2Array], width: int, height: int, spread_cells: float, cell_size: float = 1.0, holes: Array = []) -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	# Precomputed ONCE for the whole bake (not per pixel) -- see union_signed_distance's own bbox
	# pruning: for a canvas with many spatially-separate polygons, this skips the O(edges) inner loop
	# entirely for every polygon that's provably too far away to matter at a given pixel.
	var bboxes := _bboxes_of(polygons)
	for y in height:
		for x in width:
			var p := Vector2((x + 0.5) * cell_size, (y + 0.5) * cell_size)
			var d := union_signed_distance(p, polygons, bboxes, holes)
			var enc := clampf(d / spread_cells * 0.5 + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(enc, enc, enc, 1.0))
	return img


## Index of the polygon whose fill "wins" at `p`, or -1 if `polygons` is empty. `polygons` is in
## document z-order (see FaceBoundarySampler._visible_faces, same order CanvasView paints faces
## in) — if `p` is actually inside one or more polygons, the LAST (topmost) containing one wins,
## matching plain painter's-algorithm overlap semantics. Only falls back to nearest-boundary-by-
## unsigned-distance when `p` is outside every polygon, to still pick a sensible color for the
## outer antialiasing halo just past the silhouette.
##
## Containment must come first: nearest-boundary-only (the original implementation) picks whichever
## polygon's edge happens to be geometrically closest regardless of whether `p` is inside it, so a
## point deep inside a large face but near a small, unrelated overlapping face's edge would steal
## that neighbor's color — visibly deforming/eating into the containing face's shape wherever two
## faces' boundaries pass close together (e.g. a trunk polygon near a canopy blob's edge). See
## DEVLOG 2026-07-18 (19).
## `bboxes` (optional, same index as `polygons`) is the same per-run-precomputed pruning input
## union_signed_distance takes — see its own doc comment for the exactness proof. Here it also skips
## the containment check outright when `p` sits outside a polygon's own bbox (a NECESSARY condition
## for containment, so `is_point_in_polygon` would always return false there anyway).
## `holes` (optional, same index as `polygons`) makes a point that falls in one of polygon i's own
## holes NOT count as contained by i -- so a pixel inside a letter's counter takes the colour of
## whatever lies beneath, not the letter's, exactly as the SDF above already makes it read as
## outside. Without this the colour pass and the distance pass would disagree, fringing the hole rim
## with the holed shape's own colour.
static func nearest_polygon_index(p: Vector2, polygons: Array[PackedVector2Array], bboxes: Array[Rect2] = [], holes: Array = []) -> int:
	for i in range(polygons.size() - 1, -1, -1):
		if i < bboxes.size() and _bbox_distance_lower_bound(p, bboxes[i]) > 0.0:
			continue
		if Geometry2D.is_point_in_polygon(p, polygons[i]) and not _in_any_hole(p, _holes_at(holes, i)):
			return i
	var best := INF
	var best_idx := -1
	for i in polygons.size():
		if i < bboxes.size() and _bbox_distance_lower_bound(p, bboxes[i]) >= best:
			continue
		var d := absf(polygon_signed_distance(p, polygons[i]))
		if d < best:
			best = d
			best_idx = i
	return best_idx


## Bakes a "which face's flat color wins here" control image — one face's color hard-wins *per baked
## texel* (never blended/averaged at bake time; see nearest_polygon_index for the topmost-containing-
## face-first selection rule), same width/height/`cell_size` grid as bake().
## Deliberately separate from the smooth SDF: GamePreviewRenderer's shader keeps the two apart so
## the outer edge can antialias smoothly while each face still reads as its own actual color at
## bake time, not a blend toward whatever a transparent/background texel happens to store (the bug
## this exists to avoid — see DEVLOG 2026-07-17 (10)). Transparent (0,0,0,0) only where `polygons`
## is empty — any real asset (at least one face) is fully opaque-colored everywhere, even far
## outside every face, which is what makes it safe for the *consuming shader* to sample this with
## bilinear filtering (GamePreviewRenderer's `color_tex`/`color_atlas`, `filter_linear` since DEVLOG
## (17)) — that only ever blends between two real face colors, never toward transparency, so it
## smooths the boundary *between* faces of the same asset without risking (10)'s bug recurring.
## `pattern_images`/`pattern_uv_scale` (both optional, same length/index as `colors` when given) let
## a face carry a real baked hand-painted-texture pattern instead of its flat `colors[idx]` swatch:
## when `pattern_images[idx]` is non-null, the winning texel is nearest-sampled from that image at
## `p / pattern_uv_scale[idx]` (wrapped into 0..1) instead of using the flat color — the same kind
## of hard, unblended per-texel pick this function already does for which face wins, just one layer
## deeper. `pattern_uv_scale = recipe.tiling / px_per_cell` mirrors CanvasView's own UV formula, so
## the shipped atlas tiles at the identical density the editor preview shows. A missing/empty array,
## or a null entry, falls back to the flat color exactly as before this parameter existed.
##
## `paint` (optional, same length/index convention as `pattern_images` — nullable-by-index via
## `Callable.is_valid()`, not `!= null`, since a `Callable` has no null): when `paint[idx]` is a
## valid `Callable(Vector2) -> Color` AND `pattern_images[idx]` is also non-null (a gradient-tinted
## face with a linked texture, 2026-08-18 — see CLAUDE.md "Hand-painted texture fill"), the two
## COMPOSITE — the pattern is sampled (same wrapped-UV math as the pattern-only case below) then
## multiplied component-wise by `paint[idx]`'s color at that point (the caller bakes `pattern_images
## [idx]` NEUTRAL/white for this case specifically, so the multiply IS the tint). With no pattern,
## `paint[idx]`'s result is used directly — the analytic per-pixel path a
## real gradient fill needs (`FaceGradient`'s `axis_t`-based sampling for a face, or a stroke's own
## cross-track model for a ribbon polygon — see `StrokeBoundarySampler`). Deliberately a `Callable`
## rather than a second typed array like `pattern_images`: a face gradient and a stroke gradient are
## genuinely different formulas, and this keeps that domain-specific math entirely out of this file
## (see the class doc comment — "no domain-class access") by letting each polygon's own builder
## close over whichever formula actually applies. Omitted/short array (the default `[]`) reproduces
## every prior call's exact behavior — no change to the pattern/flat priority below it.
##
## Stored PREMULTIPLIED (`rgb * a, a` — 2026-08-16 fix, DEVLOG): a flat/pattern fill is always opaque
## in practice, so this was a historically-safe no-op (`rgb*1 == rgb`) — but `paint`'s per-pixel
## gradient callable can now legitimately return alpha < 1 (an `EdgeGradient` with a transparent
## stop, e.g. `tip_fade`), INCLUDING for points outside a polygon's own silhouette (`paint[idx]` is
## still called for the nearest-polygon halo, same as the flat-color fallback always was — see
## `nearest_polygon_index`). Storing straight (non-premultiplied) alpha there reintroduced exactly
## DEVLOG (10)'s old dark-fringe bug: `filter_linear` bilinearly blends a transparent texel's own RGB
## right along with its alpha, and a transparent gradient stop's underlying RGB is arbitrary (often
## black, e.g. `Color("00000000")`) — blending toward that from a neighboring OPAQUE texel darkens/
## grays it, visible exactly at a seam between two different baked polygons (a real bug on a
## multi-segment gradient stroke, DEVLOG 2026-08-16). Premultiplying here is the standard fix:
## `GamePreviewRenderer`'s shader un-premultiplies once, right after its own texture sample (before
## Godot's own straight-alpha blend), so a transparent texel's contribution to a bilinear blend is
## always (0,0,0) regardless of its nominal RGB, never an arbitrary dark color.
static func bake_color(polygons: Array[PackedVector2Array], colors: Array[Color], width: int, height: int,
		cell_size: float = 1.0, pattern_images: Array[Image] = [], pattern_uv_scale: Array[float] = [],
		paint: Array[Callable] = [], uv_offsets: Array[Vector2] = [], holes: Array = []) -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	if polygons.is_empty():
		return img
	var bboxes := _bboxes_of(polygons)  # see bake()'s own comment -- precomputed once, not per pixel
	for y in height:
		for x in width:
			var p := Vector2((x + 0.5) * cell_size, (y + 0.5) * cell_size)
			var idx := nearest_polygon_index(p, polygons, bboxes, holes)
			var c: Color
			var sampler: Callable = paint[idx] if idx < paint.size() else Callable()
			var pattern: Image = pattern_images[idx] if idx < pattern_images.size() else null
			var uv_p: Vector2 = p - uv_offsets[idx] if idx < uv_offsets.size() else p
			if sampler.is_valid() and pattern != null:
				# NEW (2026-08-18): a gradient tint over a linked texture -- sample the pattern
				# (same wrapped-UV math as the pattern-only branch below) then multiply it by the
				# gradient's own per-pixel color at this point, component-wise. `pattern` was baked
				# NEUTRAL/white by the caller specifically for this case (see
				# AtlasExportCoordinator._build_pattern_arrays) so this multiply is the tint.
				var raw_scale := pattern_uv_scale[idx] if idx < pattern_uv_scale.size() else 0.0001
				var uv := uv_p / maxf(raw_scale, 0.0001)
				var px := clampi(int(fposmod(uv.x, 1.0) * pattern.get_width()), 0, pattern.get_width() - 1)
				var py := clampi(int(fposmod(uv.y, 1.0) * pattern.get_height()), 0, pattern.get_height() - 1)
				var pat_c := pattern.get_pixel(px, py)
				var tint_c: Color = sampler.call(p)
				c = Color(pat_c.r * tint_c.r, pat_c.g * tint_c.g, pat_c.b * tint_c.b, pat_c.a * tint_c.a)
			elif sampler.is_valid():
				c = sampler.call(p)
			elif pattern != null:
				var raw_scale := pattern_uv_scale[idx] if idx < pattern_uv_scale.size() else 0.0001
				var uv := uv_p / maxf(raw_scale, 0.0001)
				var px := clampi(int(fposmod(uv.x, 1.0) * pattern.get_width()), 0, pattern.get_width() - 1)
				var py := clampi(int(fposmod(uv.y, 1.0) * pattern.get_height()), 0, pattern.get_height() - 1)
				c = pattern.get_pixel(px, py)
			else:
				c = colors[idx]
			img.set_pixel(x, y, Color(c.r * c.a, c.g * c.a, c.b * c.a, c.a))
	return img
