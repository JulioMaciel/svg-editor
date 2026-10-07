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
##
## The per-point functions below are the REFERENCE; `bake`/`bake_color` answer the same questions
## through a per-bake `PolygonIndex`, which must agree with them exactly (polygon_index_test.gd).

## `bake_color`'s index reach, grid cells: past this, a texel outside every polygon falls back to the
## index's full nearest-polygon scan. Any value is exact; one cell is the SDF spread, the band where a
## halo colour actually shows.
const COLOR_INDEX_REACH := 1.0

## Quantization of a seam's endpoints, per cell -- see `seam_masks`.
const SEAM_KEY_PER_CELL := 1e4
## A seam endpoint coordinate this close (in quanta) to the rounding boundary between two grid values
## is also looked up under the other one -- so float noise either side of that boundary still meets.
const SEAM_PROBE := 0.25

## `bake_color`'s front-to-back composite stops once this much alpha is covered.
const OPAQUE_ALPHA := 0.9999
## Half a texel's diagonal, per texel side: a boundary this close to a texel's centre crosses its
## footprint (`bake_color`'s thin-detail test).
const FOOTPRINT_RADIUS := 0.7072
## The SDF control image's format -- see `bake`.
const SDF_FORMAT := Image.FORMAT_L8


## Signed distance from `p` to a single closed polygon: negative inside, positive outside,
## magnitude = distance to the nearest edge segment. `poly` needs >= 2 points; a degenerate
## (<2-point) polygon can't bound anything, so it contributes no influence (+INF, never wins a min).
## `mask` (optional, one byte per segment, segment i = poly[i] -> poly[i + 1]) leaves the flagged
## segments out of the magnitude on the SHAPE's interior side of this ring -- inside the ring for an
## outer ring, outside it for a hole (`mask_outside`) -- see `seam_masks`.
static func polygon_signed_distance(p: Vector2, poly: PackedVector2Array,
		mask: PackedByteArray = PackedByteArray(), mask_outside: bool = false) -> float:
	var n := poly.size()
	if n < 2:
		return INF
	var inside := Geometry2D.is_point_in_polygon(p, poly)
	var masked := not mask.is_empty() and inside != mask_outside
	var best := INF
	for i in n:
		if masked and i < mask.size() and mask[i] == 1:
			continue
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(p, a, b)
		best = minf(best, p.distance_to(closest))
	return -best if inside else best


## Per polygon, per ring (0 = its outer ring, k = its hole k - 1), one byte per boundary segment: 1
## where the segment is a SEAM -- another polygon has the very same segment with its interior on the
## OTHER side, so the two abut there and the union has no boundary at all.
##
## Why: the union SDF is the min over shapes, and each shape's distance counts its own boundary, so
## along an abutting seam it reads 0 on both sides -- the bake cracks a hairline wherever two shapes
## meet edge to edge (Subtract's flush trim, a Split's two halves). Left out of each shape's INSIDE
## distance, a seam is no boundary: a point beside it is as deep as the rest of the union around it.
## Only an exactly shared segment is a seam (both sides sampled from the same curve piece, which is
## what Subtract's junction splits guarantee); a segment shared with the interior on the SAME side (two
## shapes stacked) is not. Endpoints are matched on a 1 / SEAM_KEY_PER_CELL grid; a coordinate within
## SEAM_PROBE of a rounding boundary is also looked up across it (`_seam_coords`), so float noise on
## either side of one still matches -- for every endpoint at once, which the two offset grids this
## replaced could not do (one endpoint straddling each grid's boundary matched in neither).
static func seam_masks(polygons: Array[PackedVector2Array], holes: Array = []) -> Array:
	var masks: Array = []
	var rings_of: Array = []
	var table: Dictionary = {}  # Vector4i key -> [code, ...]
	var probes: Array = []  # [code, a, b] per segment
	for i in polygons.size():
		var rings: Array[PackedVector2Array] = [polygons[i]]
		for h: PackedVector2Array in _holes_at(holes, i):
			rings.append(h)
		rings_of.append(rings)
		var ring_masks: Array[PackedByteArray] = []
		for r in rings.size():
			var ring := rings[r]
			var m := PackedByteArray()
			m.resize(ring.size())
			ring_masks.append(m)
			var n := ring.size()
			if n < 3:
				continue
			# Which side of each directed segment the SHAPE is on: the ring's own interior side for the
			# outer ring, the other side for a hole.
			var side := (1.0 if _shoelace(ring) > 0.0 else -1.0) * (1.0 if r == 0 else -1.0)
			for k in n:
				var a := ring[k]
				var b := ring[(k + 1) % n]
				if a.distance_squared_to(b) <= 0.0:
					continue
				var code := [i, r, k, side]
				var key := _seam_key(Vector2i(_seam_coords(a.x)[0], _seam_coords(a.y)[0]),
					Vector2i(_seam_coords(b.x)[0], _seam_coords(b.y)[0]))
				var list: Array = table.get(key, [])
				list.append(code)
				table[key] = list
				probes.append([code, a, b])
		masks.append(ring_masks)
	for probe: Array in probes:
		var code: Array = probe[0]
		for key in _seam_probe_keys(probe[1], probe[2]):
			for other: Array in table.get(key, []):
				if int(other[0]) == int(code[0]):
					continue
				if _interior_normal(rings_of, code).dot(_interior_normal(rings_of, other)) < 0.0:
					_flag(masks, code)
					_flag(masks, other)
	return masks


## Sets segment `code`'s byte -- read, write, store back: a packed array out of an Array is a copy.
static func _flag(masks: Array, code: Array) -> void:
	var rings: Array = masks[int(code[0])]
	var m: PackedByteArray = rings[int(code[1])]
	m[int(code[2])] = 1
	rings[int(code[1])] = m


## Order-free key of a segment whose endpoints are already on the seam grid.
static func _seam_key(qa: Vector2i, qb: Vector2i) -> Vector4i:
	if qb.x < qa.x or (qb.x == qa.x and qb.y < qa.y):
		var t := qa
		qa = qb
		qb = t
	return Vector4i(qa.x, qa.y, qb.x, qb.y)


## `v` on the seam grid first, then -- only when `v` sits within SEAM_PROBE quanta of the rounding
## boundary -- the grid value on the boundary's other side.
static func _seam_coords(v: float) -> PackedInt32Array:
	var s := v * SEAM_KEY_PER_CELL
	var q := roundi(s)
	var frac := s - float(q)
	if frac > 0.5 - SEAM_PROBE:
		return PackedInt32Array([q, q + 1])
	if frac < SEAM_PROBE - 0.5:
		return PackedInt32Array([q, q - 1])
	return PackedInt32Array([q])


## Every key segment a -> b may have been filed under by a noisy twin: each combination of its
## endpoints' `_seam_coords` (just one key unless a coordinate sits near a rounding boundary).
static func _seam_probe_keys(a: Vector2, b: Vector2) -> Array[Vector4i]:
	var out: Array[Vector4i] = []
	for ax in _seam_coords(a.x):
		for ay in _seam_coords(a.y):
			for bx in _seam_coords(b.x):
				for by in _seam_coords(b.y):
					out.append(_seam_key(Vector2i(ax, ay), Vector2i(bx, by)))
	return out


## The normal of segment `code` ([polygon, ring, index, side]) pointing into its shape.
static func _interior_normal(rings_of: Array, code: Array) -> Vector2:
	var ring: PackedVector2Array = (rings_of[int(code[0])] as Array)[int(code[1])]
	var k: int = code[2]
	var d := ring[(k + 1) % ring.size()] - ring[k]
	return Vector2(-d.y, d.x) * float(code[3])


static func _shoelace(ring: PackedVector2Array) -> float:
	var s := 0.0
	var n := ring.size()
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s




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
## `masks` (optional, `seam_masks`' shape) leaves every seam out of each shape's inside distance.
static func union_signed_distance(p: Vector2, polygons: Array[PackedVector2Array], bboxes: Array[Rect2] = [],
		holes: Array = [], masks: Array = []) -> float:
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
		var ring_masks: Array = masks[i] if i < masks.size() else []
		best = minf(best, _shape_signed_distance(p, polygons[i], _holes_at(holes, i), ring_masks))
	return best


## One shape's signed distance with its own holes cut out: `max(d_outer, -d_hole)` per hole, the
## standard SDF difference. Inside a hole, `-d_hole` is positive and wins, so the point reads as
## outside the shape; near the hole's rim the magnitude is the true distance to that rim, which is
## what keeps the baked edge crisp there rather than smeared. `ring_masks` (optional, [outer mask,
## hole masks...]) leaves seams out of the distance on the shape's inside -- see `seam_masks`.
static func _shape_signed_distance(p: Vector2, poly: PackedVector2Array, holes: Array,
		ring_masks: Array = []) -> float:
	var d := polygon_signed_distance(p, poly, _ring_mask(ring_masks, 0))
	for h in holes.size():
		var hole: PackedVector2Array = holes[h]
		if hole.size() >= 3:
			d = maxf(d, -polygon_signed_distance(p, hole, _ring_mask(ring_masks, h + 1), true))
	return d


static func _ring_mask(ring_masks: Array, r: int) -> PackedByteArray:
	if r >= ring_masks.size():
		return PackedByteArray()
	return ring_masks[r]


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
## Single-channel (SDF_FORMAT, L8): the field is one number per texel, and the RGBA8 it used to be
## stored as cost four times the page memory and VRAM for three copies of it and a constant alpha.
## `get_pixel(...).r` and the shader's `.r` read it unchanged.
static func bake(polygons: Array[PackedVector2Array], width: int, height: int, spread_cells: float, cell_size: float = 1.0, holes: Array = []) -> Image:
	var img := Image.create(width, height, false, SDF_FORMAT)
	# Built ONCE for the whole bake: the same answer union_signed_distance gives, clamped to the spread
	# (all the encoding below keeps), without walking every polygon and edge per pixel -- see
	# PolygonIndex. The brute-force reference was 25s for one 77-hole line-art outline at base
	# resolution, and Atlas Export renders the SDF 16x denser (2026-09-24). Seams between shapes that
	# abut edge to edge are left out of the inside distance (`seam_masks`), so they do not crack.
	var index := PolygonIndex.new(polygons, holes, spread_cells, seam_masks(polygons, holes))
	for y in height:
		for x in width:
			var p := Vector2((x + 0.5) * cell_size, (y + 0.5) * cell_size)
			var d := index.signed_distance(p, spread_cells)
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
## Outside every polygon the nearest BOUNDARY wins, holes included (`boundary_distance`): a point in
## an empty counter takes the colour of the rim it sits against, not of whichever other shape's outer
## ring happens to be nearer than the holed shape's own far outline -- that tinted the antialiased
## rim of every empty hole.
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
		var d := boundary_distance(p, polygons[i], _holes_at(holes, i))
		if d < best:
			best = d
			best_idx = i
	return best_idx


## Unsigned distance from `p` to a shape's whole boundary -- its outer ring and every hole ring.
static func boundary_distance(p: Vector2, poly: PackedVector2Array, holes: Array = []) -> float:
	var d := absf(polygon_signed_distance(p, poly))
	for hole: PackedVector2Array in holes:
		if hole.size() >= 3:
			d = minf(d, absf(polygon_signed_distance(p, hole)))
	return d


## Whether polygon `i` hides what lies beneath it everywhere -- `opaque`'s byte, where an empty or
## short `opaque` reads as opaque.
static func is_opaque(opaque: PackedByteArray, i: int) -> bool:
	return i >= opaque.size() or opaque[i] == 1


## Every polygon whose fill shows at `p`, topmost first: the polygons containing `p` (their holes
## excluded) down to and including the first OPAQUE one (`is_opaque`), so a see-through fill composites
## over whatever lies beneath it instead of replacing it. Outside every polygon, just the nearest one
## (`nearest_polygon_index`'s halo rule). With every polygon opaque (an empty `opaque`), this is
## exactly `[nearest_polygon_index(...)]`.
static func color_stack(p: Vector2, polygons: Array[PackedVector2Array], bboxes: Array[Rect2] = [],
		holes: Array = [], opaque: PackedByteArray = PackedByteArray()) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(polygons.size() - 1, -1, -1):
		if i < bboxes.size() and _bbox_distance_lower_bound(p, bboxes[i]) > 0.0:
			continue
		if Geometry2D.is_point_in_polygon(p, polygons[i]) and not _in_any_hole(p, _holes_at(holes, i)):
			out.append(i)
			if is_opaque(opaque, i):
				return out
	if out.is_empty():
		var n := nearest_polygon_index(p, polygons, bboxes, holes)
		if n != -1:
			out.append(n)
	return out


## Bakes a "which faces' colour shows here" control image, same width/height/`cell_size` grid as
## bake(). Per texel, `color_stack` picks the polygons that show (see it for the topmost-containing-
## face-first rule) and their colours are composited front to back -- an opaque topmost face simply
## wins, which is every texel of an all-opaque asset, byte-identical to the one-winner bake this was.
## A see-through face (alpha < 1, or a layer `opacity` < 1) is composited OVER what lies beneath it,
## as the canvas draws it; it used to replace it, so a translucent shading blob baked as a hole
## showing the game's ground through the body.
## Deliberately separate from the smooth SDF: GamePreviewRenderer's shader keeps the two apart so
## the outer edge can antialias smoothly while each face still reads as its own actual color at
## bake time, not a blend toward whatever a transparent/background texel happens to store (the bug
## this exists to avoid — see DEVLOG 2026-07-17 (10)). Outside every face the nearest one's colour
## fills the halo, so an opaque asset is opaque-coloured everywhere, which is what makes it safe for
## the *consuming shader* to sample this with bilinear filtering (GamePreviewRenderer's
## `color_tex`/`color_atlas`, `filter_linear` since DEVLOG (17)) — that only ever blends between two
## real face colors, never toward transparency, so it smooths the boundary *between* faces of the
## same asset without risking (10)'s bug recurring.
## `opacity` (optional, index-parallel, short = 1) multiplies each polygon's resolved alpha --
## AtlasBoundarySampler's per-entry layer opacity.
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
## real gradient fill needs (`FaceGradient`'s `axis_t`-based sampling for a face, or an outline's own
## cross-track model for a ribbon polygon — see `AtlasBoundarySampler`). Deliberately a `Callable`
## rather than a second typed array like `pattern_images`: a face gradient and an outline gradient are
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
## multi-segment gradient outline, DEVLOG 2026-08-16). Premultiplying here is the standard fix:
## `GamePreviewRenderer`'s shader un-premultiplies once, right after its own texture sample (before
## Godot's own straight-alpha blend), so a transparent texel's contribution to a bilinear blend is
## always (0,0,0) regardless of its nominal RGB, never an arbitrary dark color.
## `edge_samples` (default 1 = the historical hard-nearest bake, byte-identical) antialiases the
## boundaries BETWEEN two polygons: a texel whose 3x3 neighborhood doesn't all resolve to the same
## winning polygon is resolved `edge_samples`^2 times over its own footprint and averaged in
## PREMULTIPLIED space instead of taking one hard winner. This is the only antialiasing internal
## seams can get -- `bake`'s SDF is a UNION, so every boundary interior to the silhouette (an outline
## shape's rim against the shape it sits behind, a ferrule against a handle, a shading blob) is erased
## from it and reaches the game through THIS texture alone; hard-nearest there is what made a
## hand-authored grid asset read as pixel art in-game while an SVG asset -- whose visible content is
## outline ribbons that DO survive the union -- came out smooth. See .claude/docs/
## PREVIEW_CRISP_EDGES.md "Internal seams". Only boundary texels pay the extra samples; a flat
## interior still resolves exactly once.
## `upscale` (default 1) returns an image `upscale` times finer than `width`x`height` on both axes,
## resolving the boundary texels above at that finer grid while filling each interior texel's whole
## block from its ONE resolved color. Strictly for the flat-fill fast path (see
## AtlasExportCoordinator._bake_job's `needs_hi_res_color`), which used to bake coarse and
## `Image.resize(INTERPOLATE_NEAREST)` up -- that quantized every internal seam to the coarse grid,
## the single biggest source of the stair-stepping above. The block fill is exact only because a
## flat fill has zero spatial frequency; never pass `upscale > 1` alongside a gradient/pattern
## (`paint`/`pattern_images`) fill, whose color genuinely varies within a coarse texel.
## With `upscale > 1` a coarse texel is ALSO resolved at the fine grid when any boundary crosses its
## footprint, even though its neighbours all agree: a detail thinner than a coarse texel (a Line, a
## hachure on a big asset) fits between their centres, so no neighbour ever sees it -- and since the
## SDF is a union, the colour page is the only place internal detail exists, so it was simply gone.
static func bake_color(polygons: Array[PackedVector2Array], colors: Array[Color], width: int, height: int,
		cell_size: float = 1.0, pattern_images: Array[Image] = [], pattern_uv_scale: Array[float] = [],
		paint: Array[Callable] = [], uv_offsets: Array[Vector2] = [], holes: Array = [],
		edge_samples: int = 1, upscale: int = 1, opacity: PackedFloat32Array = PackedFloat32Array()) -> Image:
	var up := maxi(1, upscale)
	var samples := maxi(1, edge_samples)
	var img := Image.create(width * up, height * up, false, Image.FORMAT_RGBA8)
	if polygons.is_empty():
		return img
	var footprint := cell_size * FOOTPRINT_RADIUS
	var thin_test := up > 1 and samples > 1
	# See bake()'s own comment -- color_stack's answer from one per-bake index. Its reach must cover
	# the footprint test, which is exact only within it.
	var index := PolygonIndex.new(polygons, holes,
		maxf(COLOR_INDEX_REACH, footprint) if thin_test else COLOR_INDEX_REACH)
	var fill := _Fill.new(colors, pattern_images, pattern_uv_scale, paint, uv_offsets, opacity)
	var opaque := fill.opaque_flags(polygons.size())
	# One stack per COARSE texel, resolved once up front (flat: texel t's is data[starts[t]..starts[t+1]]):
	# it doubles as the "is this texel on a seam between two polygons" test below, so the expensive
	# supersampling only runs where it changes anything (a perimeter, not an area).
	var count := width * height
	var starts := PackedInt32Array()
	starts.resize(count + 1)
	var data := PackedInt32Array()
	for y in height:
		for x in width:
			var p := Vector2((x + 0.5) * cell_size, (y + 0.5) * cell_size)
			starts[y * width + x] = data.size()
			data.append_array(index.stack(p, opaque))
	starts[count] = data.size()
	var sub := cell_size / float(up)
	for y in height:
		for x in width:
			var t := y * width + x
			var p := Vector2((x + 0.5) * cell_size, (y + 0.5) * cell_size)
			var fine := samples > 1 and (_stack_varies(starts, data, width, height, x, y)
				or (thin_test and index.boundary_within(p, footprint)))
			if not fine:
				var flat := fill.composite(p, data, starts[t], starts[t + 1])
				for by in up:
					for bx in up:
						img.set_pixel(x * up + bx, y * up + by, flat)
				continue
			for by in up:
				for bx in up:
					var acc := Color(0.0, 0.0, 0.0, 0.0)
					for sy in samples:
						for sx in samples:
							var sp := Vector2(
								x * cell_size + (bx + (sx + 0.5) / float(samples)) * sub,
								y * cell_size + (by + (sy + 0.5) / float(samples)) * sub)
							var s := index.stack(sp, opaque)
							acc += fill.composite(sp, s, 0, s.size())
					img.set_pixel(x * up + bx, y * up + by, acc * (1.0 / float(samples * samples)))
	return img


## True when any of the 8 neighbors of coarse texel (x, y) resolves to a different colour stack than
## (x, y) itself -- i.e. a polygon-to-polygon seam passes through this texel's own footprint, so a
## single hard pick would draw it as a pixel-grid stair step. Out-of-bounds neighbors are skipped
## rather than counted as different: the bake rect's own border sits in the nearest-polygon halo,
## which is uniform by construction. `starts`/`data`: bake_color's flat per-texel stacks.
static func _stack_varies(starts: PackedInt32Array, data: PackedInt32Array, width: int, height: int,
		x: int, y: int) -> bool:
	var here := starts[y * width + x]
	var n := starts[y * width + x + 1] - here
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := x + dx
			var ny := y + dy
			if nx < 0 or ny < 0 or nx >= width or ny >= height:
				continue
			var there := starts[ny * width + nx]
			if starts[ny * width + nx + 1] - there != n:
				return true
			for k in n:
				if data[there + k] != data[here + k]:
					return true
	return false


## The colour side of `bake_color`: what each polygon paints at a point, and the front-to-back
## composite of a stack of them.
class _Fill extends RefCounted:
	var colors: Array[Color]
	var pattern_images: Array[Image]
	var pattern_uv_scale: Array[float]
	var paint: Array[Callable]
	var uv_offsets: Array[Vector2]
	var opacity: PackedFloat32Array

	func _init(p_colors: Array[Color], p_pattern_images: Array[Image], p_pattern_uv_scale: Array[float],
			p_paint: Array[Callable], p_uv_offsets: Array[Vector2], p_opacity: PackedFloat32Array) -> void:
		colors = p_colors
		pattern_images = p_pattern_images
		pattern_uv_scale = p_pattern_uv_scale
		paint = p_paint
		uv_offsets = p_uv_offsets
		opacity = p_opacity

	## One byte per polygon, 1 where its fill provably hides what lies beneath it: a flat colour at full
	## alpha and full opacity. A gradient, vertex colour or pattern can carry alpha anywhere, so it
	## never counts -- the stack walks on beneath it and the composite simply stops once it is covered.
	func opaque_flags(n: int) -> PackedByteArray:
		var out := PackedByteArray()
		out.resize(n)
		for i in n:
			var solid := i < colors.size() and colors[i].a >= 1.0
			if i < paint.size() and paint[i].is_valid():
				solid = false
			if i < pattern_images.size() and pattern_images[i] != null:
				solid = false
			if i < opacity.size() and opacity[i] < 1.0:
				solid = false
			out[i] = 1 if solid else 0
		return out

	## Straight colour polygon `idx` paints at `p`, its opacity applied.
	func at(p: Vector2, idx: int) -> Color:
		var c := PolygonSdf._color_at(p, idx, colors, pattern_images, pattern_uv_scale, paint, uv_offsets)
		if idx >= 0 and idx < opacity.size():
			c.a *= opacity[idx]
		return c

	## Premultiplied front-to-back "over" of `s[from..to)` (topmost first) at `p`. A one-entry stack is
	## exactly that entry's premultiplied colour.
	func composite(p: Vector2, s: PackedInt32Array, from: int, to: int) -> Color:
		var acc := Color(0.0, 0.0, 0.0, 0.0)
		for k in range(from, to):
			acc += PolygonSdf._premultiplied(at(p, s[k])) * (1.0 - acc.a)
			if acc.a >= PolygonSdf.OPAQUE_ALPHA:
				break
		return acc


## The fill color polygon `idx` contributes at world point `p` — the gradient-over-pattern composite,
## gradient-only, pattern-only and flat-swatch branches bake_color has always had, factored out so
## both the one-sample and the supersampled path resolve a color identically. Straight (NOT
## premultiplied) alpha — see `_premultiplied`, applied by the caller once per stored texel.
static func _color_at(p: Vector2, idx: int, colors: Array[Color], pattern_images: Array[Image],
		pattern_uv_scale: Array[float], paint: Array[Callable], uv_offsets: Array[Vector2]) -> Color:
	if idx < 0:
		return Color(0.0, 0.0, 0.0, 0.0)
	var sampler: Callable = paint[idx] if idx < paint.size() else Callable()
	var pattern: Image = pattern_images[idx] if idx < pattern_images.size() else null
	var uv_p: Vector2 = p - uv_offsets[idx] if idx < uv_offsets.size() else p
	if sampler.is_valid() and pattern != null:
		# NEW (2026-08-18): a gradient tint over a linked texture -- sample the pattern
		# (same wrapped-UV math as the pattern-only branch below) then multiply it by the
		# gradient's own per-pixel color at this point, component-wise. `pattern` was baked
		# NEUTRAL/white by the caller specifically for this case (see
		# AtlasExportCoordinator._build_pattern_arrays) so this multiply is the tint.
		var pat_c := _pattern_texel(pattern, uv_p, idx, pattern_uv_scale)
		var tint_c: Color = sampler.call(p)
		return Color(pat_c.r * tint_c.r, pat_c.g * tint_c.g, pat_c.b * tint_c.b, pat_c.a * tint_c.a)
	if sampler.is_valid():
		return sampler.call(p)
	if pattern != null:
		return _pattern_texel(pattern, uv_p, idx, pattern_uv_scale)
	return colors[idx]


## One hard (nearest, wrapped-UV) texel of polygon `idx`'s linked pattern image at world point
## `uv_p` — `pattern_uv_scale = recipe.tiling / px_per_cell`, mirroring CanvasView's own UV formula.
static func _pattern_texel(pattern: Image, uv_p: Vector2, idx: int, pattern_uv_scale: Array[float]) -> Color:
	var raw_scale := pattern_uv_scale[idx] if idx < pattern_uv_scale.size() else 0.0001
	var uv := uv_p / maxf(raw_scale, 0.0001)
	var px := clampi(int(fposmod(uv.x, 1.0) * pattern.get_width()), 0, pattern.get_width() - 1)
	var py := clampi(int(fposmod(uv.y, 1.0) * pattern.get_height()), 0, pattern.get_height() - 1)
	return pattern.get_pixel(px, py)


## `rgb * a, a` — the storage form every texel of a baked color page takes, so `filter_linear` can
## only ever blend a transparent texel's contribution toward (0,0,0) instead of its own arbitrary
## underlying RGB (DEVLOG (10)'s dark fringe). See bake_color's own doc comment.
static func _premultiplied(c: Color) -> Color:
	return Color(c.r * c.a, c.g * c.a, c.b * c.a, c.a)
