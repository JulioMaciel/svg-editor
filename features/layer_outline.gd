class_name LayerOutline
extends RefCounted
## Layer Outline -- a generated silhouette behind a layer's art: every visible shape in the layer family
## (the layer plus its sub-layers) unioned and grown by the recipe's ring widths, sent to the BACK of the
## layer so the art paints over it and only the grown rim shows. See .claude/docs/LAYER_OUTLINES.md.
##
## The RECIPE (`LayerData.outline`, a OutlineRecipe) decides everything: the rings (each wraps the one
## before it, its own width and colour), the corner style, what happens to an enclosed gap, a merge
## distance and a minimum piece size applied to the art first, which sources count, and how smooth the
## fitted curves are. What the outline WRAPS is OutlineContent's; the rim is built here.
##
## ONE SHAPE PER SEPARATE PIECE of each ring's silhouette (a belt's segments that do not touch get one
## outline shape each), every one flagged `FaceData.layer_outline` and stamped with its `layer_outline_ring`
## -- a grid shape is one connected piece, never a compound of disjoint outlines (the user's rule,
## 2026-09-26; this used to be one compound for the whole layer). A GENUINE enclosed gap in a piece (the
## inside of a belt ring, a donut's hole) is a HOLE RING of that piece's one face (`FaceData.holes`,
## .claude/docs/HOLES.md) -- no seams, no compound (until 2026-10-10 the grid had no holes and such a piece was split
## into the touching parts of a `part_of` compound); a gap the recipe's gap rule fills (by default one narrower than
## the ring's own width, `RegionBool.narrower_than`) is filled in instead.
##
## Generated ONCE, never live-linked (unlike a face's outline, which is resolved at draw/bake time). The user edits the shape
## freely; "Update Outline" discards those edits by regenerating from the layer's own recipe.
##
## `plan()` is pure (never mutates, pushes no history) and `apply()` commits it -- ShapeSubtract's
## split, so the shell can refuse BEFORE `begin_change()` and leave no dead undo step; the Layer Outline
## panel's live ghost is the same `plan()`.
##
## Width is in export pixels (÷ AssetDocument.px_per_cell = cells), 1px by default -- 1/8..1/16 of a
## cell at this project's px/cell. That is why every ring snaps to a 0.01-cell grid (SNAP_PER_CELL)
## instead of TopologyOps.snap_decimal's 0.1: the 0.1 grid would crush a 1px rim to either 0 or
## 1.6px. The ONLY vertex-placing feature allowed below 0.1.

## Snap resolution for every ring, steps per cell (see the class doc).
const SNAP_PER_CELL := 100.0
## Consecutive-duplicate strip tolerance on a raw (unsnapped) Clipper ring -- a tenth of a snap step.
const DEDUPE_EPS := 0.001
## Fit tolerance as a fraction of the width (cells), clamped to [MIN_FIT_TOL, RingRefit's own
## default] -- RingRefit.DEFAULT_TOL (0.05) is nearly the whole of a 1px rim, so a refit at that
## tolerance would visibly wobble it. At the recipe's default Smoothness; see `fit_tol`.
const FIT_TOL_FRACTION := 0.1
const MIN_FIT_TOL := 0.001
## The recipe's Smoothness slider spans the fit tolerance (and its upper clamp) from 1/this to this
## times the default, exactly the default in the middle.
const SMOOTHNESS_RANGE := 5.0

## How closely curved content is sampled, as a fraction of the fit tolerance (FaceBoundarySampler's
## adaptive `flatness`). Its fixed CURVE_STEPS (12) leaves ~0.01 cells of chord sag on a typical bow
## -- more than a 1px rim's fit tolerance, so the silhouette would trace the art's polygonal
## approximation (and need dozens of extra anchors to do it); a fixed higher count instead paid 4x
## the points on every big shape, and the unions are linear in them.
const CONTENT_FLATNESS_PER_TOL := 0.25
## Longest side a ring keeps before the fit, as a multiple of the rim width -- see `_refit`.
const DENSIFY_STEP_PER_WIDTH := 1.0
## Sampling density (px per cell) a refit ring must triangulate at -- 16x RingRefit.SAMPLE_UNIT, i.e.
## the canvas at ~1000 px/cell, past any zoom that shows a 1px rim's own features.
const SIMPLE_CHECK_UNIT := 1024.0
## Rings (and whole regions, by net area) under this many cells^2 are Clipper/snap slivers.
const MIN_AREA := 1e-4
## How far a band's inner edge lies UNDER the art it wraps (px) -- the overlap that hides the seam between them.
const BAND_UNDERLAP_PX := 1.0
## Cross-product floor under which three consecutive ring points count as collinear (cells^2).
const COLLINEAR_EPS := 1e-9
## Name each innermost-ring outline shape starts from (deduped per layer: outline, outline_2, ... -- see
## TopologyOps.dedupe_shape_sibling_name); a further ring's is `ring_name`.
const OUTLINE_NAME := "outline"


## The name the shapes of ring `ring` start from: `outline` for the rim next to the art,
## `outline_ring_2`, `outline_ring_3`, ... for each ring wrapped around it.
static func ring_name(ring: int) -> String:
	return OUTLINE_NAME if ring <= 0 else "%s_ring_%d" % [OUTLINE_NAME, ring + 1]


## Every outline shape's PRIMARY face on `layer_id` itself (`layer_outline` -- NOT a sub-layer's, which is
## that sub-layer's own outline), in paint order. One per separate piece of a ring's silhouette; `ring`
## -1 is every ring, otherwise just that one.
static func primaries_of(doc: AssetDocument, layer_id: int, ring: int = -1) -> Array[int]:
	var out: Array[int] = []
	if doc == null:
		return out
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f != null and f.layer_outline and (ring == -1 or f.layer_outline_ring == ring):
			out.append(fid)
	return out


## The layer's first outline primary (paint order), or -1 when it has none.
static func primary_of(doc: AssetDocument, layer_id: int) -> int:
	var all := primaries_of(doc, layer_id)
	return all[0] if not all.is_empty() else -1


static func has_outline(doc: AssetDocument, layer_id: int) -> bool:
	return primary_of(doc, layer_id) != -1


## Every face of every outline shape of the layer (of ring `ring`, -1 = all) -- each primary followed by
## its parts. Empty when none.
static func outline_faces(doc: AssetDocument, layer_id: int, ring: int = -1) -> Array[int]:
	var out: Array[int] = []
	for primary in primaries_of(doc, layer_id, ring):
		out.append_array(TopologyOps.compound_faces(doc, primary))
	return out


## Whether `f` belongs to ANY layer's outline shape -- its primary, or one of that primary's parts.
static func is_outline_member(doc: AssetDocument, f: FaceData) -> bool:
	if f == null:
		return false
	if f.layer_outline:
		return true
	if f.part_of != -1:
		var primary := doc.faces.get_face(f.part_of)
		return primary != null and primary.layer_outline
	return false


## The ring an outline shape's face belongs to -- a part reads it through its primary. 0 for a face that
## is no outline member at all.
static func ring_of(doc: AssetDocument, f: FaceData) -> int:
	if f == null:
		return 0
	if f.layer_outline:
		return f.layer_outline_ring
	if f.part_of != -1:
		var primary := doc.faces.get_face(f.part_of)
		if primary != null and primary.layer_outline:
			return primary.layer_outline_ring
	return 0


## `px` export pixels in grid cells for `doc`.
static func width_cells(doc: AssetDocument, px: float) -> float:
	return px / float(maxi(doc.px_per_cell, 1))


## `px_squared` export pixels^2 in grid cells^2 for `doc`.
static func area_cells(doc: AssetDocument, px_squared: float) -> float:
	var ppc := float(maxi(doc.px_per_cell, 1))
	return px_squared / (ppc * ppc)


## "" when `layer_id` can take an outline under `recipe` (null = the layer's own), else the reason, worded
## for the status line and the panel's report -- it names the layer, since neither says which one it is.
static func refusal(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe = null) -> String:
	if doc == null or doc.is_svg():
		return "Layer Outline needs a grid asset"
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return "No such layer"
	if l.instance_root != -1:
		return "Instance layers are read-only"
	var rcp := recipe if recipe != null else l.outline
	if OutlineContent.has_content(doc, layer_id, rcp):
		return ""
	if OutlineContent.only_excluded(doc, layer_id, rcp):
		return "Every shape in '%s' is excluded from its outline" % l.name
	return "Nothing to outline in '%s'" % l.name


## The fit tolerance (cells) for a rim `w` cells wide at `smoothness` (OutlineRecipe's 0..1): the
## original `w x FIT_TOL_FRACTION` clamped to [MIN_FIT_TOL, RingRefit.DEFAULT_TOL] at the default
## (0.5), looser or tighter by up to SMOOTHNESS_RANGE x either side of it -- the upper clamp moves with
## it, or a smooth setting would just hit the ceiling.
static func fit_tol(w: float, smoothness: float) -> float:
	var loosen := pow(SMOOTHNESS_RANGE, (smoothness - OutlineRecipe.DEFAULT_SMOOTHNESS) * 2.0)
	return clampf(w * FIT_TOL_FRACTION * loosen, MIN_FIT_TOL, RingRefit.DEFAULT_TOL * loosen)


## The flatness (cells) the art's curves are sampled to for recipe `rcp`: a quarter of the FINEST ring's fit
## tolerance (CONTENT_FLATNESS_PER_TOL). `plan` samples at it, and the Layer Outline panel sizes the art at
## it (`OutlineContent.stats`) to judge whether a plan is affordable unasked.
static func content_flatness(doc: AssetDocument, rcp: OutlineRecipe) -> float:
	var finest := INF
	for ring in rcp.rings:
		finest = minf(finest, fit_tol(width_cells(doc, ring.width_px), rcp.smoothness))
	return finest * CONTENT_FLATNESS_PER_TOL



## PURE -- never mutates `doc`. `recipe` null reads the layer's own (`LayerData.outline`); anything else is
## a draft (the panel's), run through `normalized()` first.
##
## Returns {"refusal": String, "recipe": OutlineRecipe (the normalized copy this plan is FOR --
## apply() records it on the layer), "regions": Array[Dictionary]}, each region {"outer": SvgSubpath,
## "holes": Array[SvgSubpath], "area": float (net of the holes), "ring": int, "tol": float} -- snapped to the 0.01
## grid, refit to curves, mint-ready for RingRefit.mint_loop with `tol` (the fit tolerance, cells) as the
## straight-edge epsilon too. `ring` is the recipe ring it belongs to; a region is one separate piece of that
## ring's silhouette (one outline SHAPE each), its `holes` the gaps the recipe keeps. Regions come ring 0 first,
## each ring's largest first. A non-empty refusal means `regions` is empty.
##
## The silhouette of a ring is `grow(S, w)` where S is what it wraps: for ring 0 the art U = union(content)
## (closed by the merge distance, minus pieces under the minimum size), for every further ring the
## previous ring's silhouette with its gaps already filtered. O = union(grow(s) for s in S). Growing each
## merged region (rather than each raw face) is what shrinks S's own holes correctly (RegionBool.grow), and
## the final union fuses the rims of two pieces closer together than 2w into one outline.
static func plan(doc: AssetDocument, layer_id: int, recipe: OutlineRecipe = null) -> Dictionary:
	return plan_source(doc, OutlineSource.of_layer(layer_id), recipe)


## `plan` for ANY OutlineSource -- a layer's family (the Layer Outline) or an explicit set of faces and Lines (a
## selection's silhouette, Expand to Shapes): the same pure generator, so every outline is planned alike. `recipe`
## null reads the source's own default (the layer's recipe; the factory one for a face set); anything else is a
## draft. `clamp` runs it through `normalized()` first (the recipe's widths clamp to 0.25-32 px) -- pass false only
## for a recipe built to be exact (Expand to Shapes wants the outline's own width).
static func plan_source(doc: AssetDocument, source: OutlineSource, recipe: OutlineRecipe = null,
		clamp: bool = true) -> Dictionary:
	var out := {"refusal": "", "recipe": null, "regions": [] as Array[Dictionary], "cracks": 0,
		"band_fallbacks": 0}
	var why := source.refusal(doc, recipe)
	if not why.is_empty():
		out["refusal"] = why
		return out
	var base := recipe if recipe != null else source.default_recipe(doc)
	var rcp := base.normalized() if clamp else base
	out["recipe"] = rcp
	var art := RegionBool.union(source.collect(doc, rcp, content_flatness(doc, rcp)))
	var planned := plan_regions(doc, art, rcp)
	out["refusal"] = planned["refusal"]
	out["regions"] = planned["regions"]
	out["cracks"] = planned["cracks"]
	out["band_fallbacks"] = planned["band_fallbacks"]
	return out


## The second half of `plan_source`: `art` (the unioned regions of what is wrapped) reshaped by the recipe's merge
## distance and minimum piece size, then each ring grown, gap-filtered and refit.
## Returns {"refusal": String, "regions": Array[Dictionary], "cracks": int} -- `plan`'s own contract for all three
## (`cracks`: how many cracks of the rim `CrackSeal` bridged, over every ring).
static func plan_regions(doc: AssetDocument, art: Array[Dictionary], rcp: OutlineRecipe) -> Dictionary:
	var out := {"refusal": "", "regions": [] as Array[Dictionary], "cracks": 0, "band_fallbacks": 0}
	var jt := FaceOutline.geometry_join(rcp.join)
	var widths: Array[float] = []
	var tols: Array[float] = []
	var finest := INF
	for ring in rcp.rings:
		var w := width_cells(doc, ring.width_px)
		var tol := fit_tol(w, rcp.smoothness)
		widths.append(w)
		tols.append(tol)
		finest = minf(finest, tol)

	art = OutlineContent.close(art, width_cells(doc, rcp.merge_px) * 0.5, RegionBool.arc_detail(finest))
	var current := OutlineContent.drop_small(art, area_cells(doc, rcp.min_piece_px2))
	if current.is_empty() and not art.is_empty():
		out["refusal"] = "Every piece of art is smaller than the minimum piece size"
		return out
	var gap_up_to := width_cells(doc, rcp.gap_fill_px)
	var crack_up_to := width_cells(doc, rcp.cracks_px)
	var flat: Array[Dictionary] = out["regions"]
	var underlap := width_cells(doc, BAND_UNDERLAP_PX) if rcp.band else 0.0
	for k in rcp.rings.size():
		var ring_plan := _plan_ring(current, rcp, widths[k], tols[k], jt, gap_up_to, crack_up_to, underlap)
		out["cracks"] = int(out["cracks"]) + int(ring_plan["cracks"])
		out["band_fallbacks"] = int(out["band_fallbacks"]) + int(ring_plan["fallbacks"])
		for r: Dictionary in (ring_plan["regions"] as Array):
			r["ring"] = k
			r["tol"] = tols[k]
			flat.append(r)
		current = ring_plan["silhouette"]
	if flat.is_empty():
		out["refusal"] = "The outline came out empty"
	return out


## One ring: `source` (what it wraps) grown by `w` cells and unioned, its gaps filtered by the recipe's gap
## rule, then refit at `tol`. Returns {"regions": Array[Dictionary] (see `plan`, `ring`/`tol` still to be set),
## "silhouette": Array[Dictionary], "cracks": int, "fallbacks": int} -- the silhouette as the NEXT ring grows it: the grown regions
## with the cracks sealed and the filtered gaps already dropped.
static func _plan_ring(source: Array[Dictionary], rcp: OutlineRecipe, w: float, tol: float, jt: int,
		gap_up_to: float, crack_up_to: float, underlap: float = 0.0) -> Dictionary:
	var step := densify_step(w, tol)
	var detail := RegionBool.arc_detail(tol)
	var grown: Array[Dictionary] = []
	for r in source:
		grown.append_array(RegionBool.grow(r, w, jt, detail))
	var silhouette := RegionBool.union(grown)
	var bridges := 0
	var mouth := crack_mouth(rcp, w, crack_up_to)
	if mouth > 0.0:
		var sealed := _seal_cracks(silhouette, mouth, w * CrackSeal.MIN_DEPTH_PER_WIDTH, step)
		bridges = int(sealed["bridges"])
		if bridges > 0:
			silhouette = RegionBool.union(sealed["regions"])  # a bridge can reach a neighbouring piece
	if rcp.gap_fill == OutlineRecipe.GapFill.FILL_ALL:
		silhouette = _solid(silhouette)
	var kept: Array[Dictionary] = []
	for r in silhouette:
		var outer := _normalize(r["outer"])
		if outer.size() < 3:
			continue
		var hole_rings: Array[PackedVector2Array] = []
		for raw: PackedVector2Array in (r["holes"] as Array):
			var h := _normalize(raw)
			if h.size() >= 3 and _keeps_gap(h, w, rcp, gap_up_to):
				hole_rings.append(h)
		kept.append(RegionBool.make(outer, hole_rings))
	var fallbacks := 0
	var regions: Array[Dictionary] = []
	if underlap > 0.0:
		regions = _refit_regions(_band(kept, source, w, tol, jt, detail, underlap), tol, step, true)
		if regions.is_empty() and not kept.is_empty():
			regions = _refit_regions(kept, tol, step, false)  # a band that does not hold (its rings cross) mints solid
			fallbacks = 1
	else:
		regions = _refit_regions(kept, tol, step, false)
	regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["area"]) > float(b["area"]))
	return {"regions": regions, "silhouette": kept, "cracks": bridges, "fallbacks": fallbacks}


## `regions` (outer + kept gaps, normalized) as plan regions: the rim and each gap refit ONCE (the face's hole rings follow
## the same curves a neighbouring ring grown from this one would), a region of no area dropped. `checked` (a band's pieces)
## also demands the refit rings still describe a region (`HoleFit.rings_fit`) -- an empty result then means "it does not hold".
static func _refit_regions(regions: Array[Dictionary], tol: float, step: float, checked: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for region in regions:
		var area := RegionBool.net_area(region)
		if area <= MIN_AREA:
			continue
		var hole_paths: Array[SvgSubpath] = []
		for h: PackedVector2Array in (region["holes"] as Array):
			hole_paths.append(_refit(h, tol, step))
		var outer_path := _refit(region["outer"], tol, step)
		if checked:
			var sampled: Array[PackedVector2Array] = []
			for hp in hole_paths:
				sampled.append(RingRefit.sample_ring(hp))
			if not HoleFit.rings_fit(RingRefit.sample_ring(outer_path), sampled):
				return [] as Array[Dictionary]
		out.append({"outer": outer_path, "holes": hole_paths, "area": area})
	return out


## The BAND of a ring: the silhouette `kept` minus what the ring wraps (`source`) eroded by `underlap`, so the band's inner
## edge lies a hair UNDER the art (no crack between them, and a translucent art shows only that margin of the rim colour).
## One region per separate piece of the band: a belt's art gives its outer rim AND the rim round its gap; a gap the rule
## filled is no hole. Normalized like `kept`; `underlap` is capped at half the ring so a thin rim keeps a body.
static func _band(kept: Array[Dictionary], source: Array[Dictionary], w: float, tol: float, jt: int, detail: float,
		underlap: float) -> Array[Dictionary]:
	var under := clampf(maxf(underlap, 2.0 * tol), 0.0, 0.5 * w)
	var cuts: Array[Dictionary] = []
	for s in source:
		for c in RegionBool.shrink(s, under, jt, detail):
			cuts.append(RegionBool.with_key(c))
	var out: Array[Dictionary] = []
	for piece in RegionBool.difference(kept, cuts):
		var outer := _normalize(piece["outer"])
		if outer.size() < 3:
			continue
		var holes: Array[PackedVector2Array] = []
		for raw: PackedVector2Array in (piece["holes"] as Array):
			var h := _normalize(raw)
			if h.size() >= 3 and absf(TopologyOps.signed_area(h)) > MIN_AREA:
				holes.append(h)
		out.append(RegionBool.make(outer, holes))
	return out


## The widest crack opening (cells) a ring of width `w` bridges under `rcp`; 0 = cracks off. AUTO scales with the
## ring (a wider rim hides a wider crack), UP_TO is the recipe's own size (`up_to`, already in cells).
static func crack_mouth(rcp: OutlineRecipe, w: float, up_to: float) -> float:
	match rcp.cracks:
		OutlineRecipe.Cracks.AUTO:
			return CrackSeal.AUTO_MOUTH_PER_WIDTH * w
		OutlineRecipe.Cracks.UP_TO:
			return up_to
		_:
			return 0.0


## Every region of `regions` with its cracks bridged (`CrackSeal.seal_region`): {"regions", "bridges"}.
static func _seal_cracks(regions: Array[Dictionary], mouth: float, min_depth: float, step: float) -> Dictionary:
	var out: Array[Dictionary] = []
	var bridges := 0
	for r in regions:
		var res := CrackSeal.seal_region(r, mouth, min_depth, step)
		bridges += int(res["bridges"])
		out.append(res["region"])
	return {"regions": out, "bridges": bridges}


## Whether the enclosed gap `h` of a silhouette stays open under the recipe's gap rule. AUTO: a gap the
## rim itself could not hold a disk in (narrower than the ring's width `w` -- a gap barely wider than 2w
## before the grow, or a sliver between two pieces, is noise next to a rim of that very width) fills in.
## UP_TO: the same test at the recipe's own width. KEEP: only a Clipper sliver goes. FILL_ALL: none stays.
static func _keeps_gap(h: PackedVector2Array, w: float, rcp: OutlineRecipe, up_to: float) -> bool:
	if rcp.gap_fill == OutlineRecipe.GapFill.FILL_ALL:
		return false
	if absf(TopologyOps.signed_area(h)) <= MIN_AREA:
		return false
	match rcp.gap_fill:
		OutlineRecipe.GapFill.KEEP:
			return true
		OutlineRecipe.GapFill.UP_TO:
			return not RegionBool.narrower_than(h, up_to)
		_:
			return not RegionBool.narrower_than(h, w)


## `regions` with every hole filled solid -- and any island that sat in one absorbed (it would otherwise
## be a second, overlapping outline shape under the first).
static func _solid(regions: Array[Dictionary]) -> Array[Dictionary]:
	var filled: Array[Dictionary] = []
	for r in regions:
		filled.append(RegionBool.make(r["outer"]))
	return RegionBool.union(filled)


## Strip near-duplicates and exactly-collinear points (a RegionBool.split_touching slit leaves its
## split point sitting on a straight side, which would otherwise mint as a pointless extra vertex),
## drop a zero-area ring, wind it CW-positive (TopologyOps.signed_area > 0 -- every stored grid
## loop).
##
## Deliberately NOT snapped here (ShapeSubtract._normalize_ring snaps first): at a 1px rim's fit
## tolerance, pre-snap rounding noise is as large as the tolerance itself and the fitter ends up
## chasing it. The 0.01 snap happens after the fit, on anchors only (`_refit`).
static func _normalize(ring: PackedVector2Array) -> PackedVector2Array:
	var deduped := _drop_collinear(RingRefit.drop_near_duplicates(ring, DEDUPE_EPS))
	if deduped.size() < 3 or absf(TopologyOps.signed_area(deduped)) <= 0.0:
		return PackedVector2Array()
	if TopologyOps.signed_area(deduped) < 0.0:
		deduped.reverse()
	return deduped


## Every point that sits exactly on the segment between its neighbours removed (cross product ~0 AND
## pointing the same way, so a genuine hairpin spike is never mistaken for a straight run). The
## threshold is far below any real curve sample's bend, so it only ever catches true collinearity.
static func _drop_collinear(ring: PackedVector2Array) -> PackedVector2Array:
	var pts := ring
	var changed := true
	while changed and pts.size() > 3:
		changed = false
		var n := pts.size()
		for i in n:
			var a := pts[(i + n - 1) % n]
			var b := pts[i]
			var c := pts[(i + 1) % n]
			var ab := b - a
			var bc := c - b
			if absf(ab.cross(bc)) <= COLLINEAR_EPS and ab.dot(bc) > 0.0:
				pts.remove_at(i)
				changed = true
				break
	return pts


## Longest ring side kept before the fit (cells): one rim width, never finer than 4x the fit
## tolerance. The fit cost is linear in the densified point count (~0.1 ms per point in BezierFit),
## so a step tied to the TOLERANCE made a big asset's silhouette tens of thousands of points and a
## multi-second Update; the rim width is fine enough to pin a straight side against bowing.
static func densify_step(w: float, tol: float) -> float:
	return maxf(w * DENSIFY_STEP_PER_WIDTH, tol * 4.0)


## ShapeSubtract._refit at this feature's own tolerance and snap grid: densify (RingRefit.densify --
## without it BezierFit only checks a flattened chord at its two ends and a 1px rim wobbles by its
## own width between them), refit to the fewest cubics, snap anchors back onto 0.01 (rounding
## absorbed into the handles), else the flat ring.
##
## The result must come back SIMPLE, judged on what `mint_loop` will actually store (`_minted_ring`) at
## `SIMPLE_CHECK_UNIT`, or it is not taken (ShapeSubtract._refit's rule). Real bug, 2026-09-20
## (`maga_cc/hood`'s outline): three enclosed-gap holes with features down to ~0.001 cells refit into
## cubics whose handles overshoot into tiny loops -- and even a clean fit lost its simplicity to the
## 0.01 snap. The loops hide at the coarse `RingRefit.SAMPLE_UNIT` but the canvas samples as fine as the
## zoom asks, so `Geometry2D.triangulate_polygon` failed on the bridged fill at most zoom levels (never
## at the coarsest) and the whole outline shape drew transparent. Ladder: the fit, then the fit with only
## its crossing segments straightened (`RingRefit.untangle`), each snapped to 0.01 and then left
## unsnapped; the flat ring (snapped, then verbatim -- simple by construction) is the last resort.
##
## The fit itself is `RimFit.fit` first -- straight sides stay one exact straight segment and every curve
## between them is fitted alone, which is what keeps a rounded rim round a boxy shape symmetric -- and
## the whole-ring `RingRefit.fit_ring` for a ring with no long straight run (a circle of art) or when
## RimFit declines.
static func _refit(ring: PackedVector2Array, tol: float, step: float) -> SvgSubpath:
	var dense := RingRefit.densify(ring, step)
	var fitted := RimFit.fit(dense, step, tol)
	if fitted == null:
		fitted = RingRefit.fit_ring(dense, tol)
	if fitted != null:
		var candidates: Array[SvgSubpath] = [fitted]
		var untangled := RingRefit.untangle(fitted, dense, SIMPLE_CHECK_UNIT)
		if untangled != null and untangled != fitted:
			candidates.append(untangled)
		for candidate in candidates:
			var snapped := RingRefit.snap_anchors(candidate, SNAP_PER_CELL)
			if snapped != null and _is_simple(snapped, tol):
				return snapped
			if _is_simple(candidate, tol):
				return candidate
	var flat := PackedVector2Array()
	for p in ring:
		flat.append(RingRefit.snap_point(p, SNAP_PER_CELL))
	flat = RingRefit.drop_near_duplicates(flat, 0.0)
	return RingRefit.straight_subpath(flat if RingRefit.is_simple_ring(flat) else ring)


## `sp` as `mint_loop(..., straight_eps)` will store it, sampled at `SIMPLE_CHECK_UNIT`: a side whose
## controls sit within `straight_eps` of its chord mints STRAIGHT (its handles dropped), which
## `SvgSubpath.sample` would still bow -- so this is the sample to judge simplicity on, never that one.
static func _minted_ring(sp: SvgSubpath, straight_eps: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := sp.anchors.size()
	for i in n:
		var j := (i + 1) % n
		var p0 := sp.anchors[i]
		var p1 := sp.anchors[j]
		var c0 := p0 + sp.out_handles[i]
		var c1 := p1 + sp.in_handles[j]
		pts.append(p0)
		if RingRefit.is_flat_segment(p0, c0, c1, p1, straight_eps):
			continue
		var seg := Bezier.flatten_cubic(p0, c0, c1, p1, SIMPLE_CHECK_UNIT)
		for k in range(1, seg.size() - 1):
			pts.append(seg[k])
	return pts


## The renderer's own criterion (ear clipping, `RingRefit.is_simple_ring`) on `_minted_ring`.
static func _is_simple(sp: SvgSubpath, straight_eps: float) -> bool:
	return RingRefit.is_simple_ring(_minted_ring(sp, straight_eps))


## Commits `p` (from `plan`, ideally computed immediately beforehand) onto `layer_id` and returns the
## LARGEST new ring-0 outline shape's primary face id (-1, nothing mutated, for a refused/empty plan):
##   1. records the plan's recipe on the layer;
##   2. deletes the existing outline -- EVERY outline shape on the layer, every ring (every `layer_outline`
##      primary; delete_shape takes each one's parts along);
##   3. mints one outline SHAPE per plan region of each ring (`layer_outline`, the ring in
##      `layer_outline_ring`, name deduped from `ring_name`: outline, outline_2, ..., outline_ring_2, ...), a
##      kept gap a hole ring of its face -- all FRESH vertices (RingRefit.mint_loop), never shared with the
##      art, filled with the ring's colour;
##   4. sends them all to the BACK of the layer (so, sub-layers always painting above their parent,
##      behind the whole family), the outermost ring furthest back -- the art paints over the silhouette
##      and only the rim shows.
## A ring whose old shapes were hidden stays hidden (a ring that is new comes up visible).
static func apply(doc: AssetDocument, layer_id: int, p: Dictionary) -> int:
	if not String(p.get("refusal", "")).is_empty():
		return -1
	var regions: Array = p.get("regions", [])
	var rcp: OutlineRecipe = p.get("recipe")
	var l := doc.layers.get_layer(layer_id)
	if regions.is_empty() or l == null or rcp == null:
		return -1
	l.outline = rcp.duplicate()

	var hidden_rings := _delete_outline(doc, layer_id)
	var by_ring: Array[Array] = []
	for k in rcp.rings.size():
		by_ring.append([])
	for region: Dictionary in regions:
		by_ring[clampi(int(region.get("ring", 0)), 0, rcp.rings.size() - 1)].append(region)

	var first := -1
	var stack: Array[int] = []
	for k in range(rcp.rings.size() - 1, -1, -1):  # outermost first: minted first = furthest back
		var minted := OutlineMint.mint_ring(doc, layer_id, by_ring[k], rcp.rings[k].color, ring_name(k),
			bool(hidden_rings.get(k, false)))
		for fid in minted:
			var f := doc.faces.get_face(fid)
			f.layer_outline = true
			f.layer_outline_ring = k
			if k == 0 and first == -1:
				first = fid
		stack.append_array(minted)
	# send_to_back in REVERSE keeps the minted order (outermost ring first, then the largest shape first).
	for i in range(stack.size() - 1, -1, -1):
		doc.faces.send_to_back(stack[i])
	return first


## Deletes every outline shape on `layer_id` -- every flagged primary, whatever its ring, with its parts --
## and returns which rings had a hidden one ({ring: true}) so a regeneration can keep them hidden.
static func _delete_outline(doc: AssetDocument, layer_id: int) -> Dictionary[int, bool]:
	var hidden_rings: Dictionary[int, bool] = {}
	for fid in doc.faces.ids_in_layer(layer_id):
		var old := doc.faces.get_face(fid)
		if old == null or not old.layer_outline:
			continue
		if old.hidden:
			hidden_rings[old.layer_outline_ring] = true
		TopologyOps.delete_shape(doc, fid)
	return hidden_rings


## Deletes the layer's whole outline -- every ring -- and returns how many outline shapes went. The recipe
## stays on the layer (re-adding the outline comes back with it).
static func remove(doc: AssetDocument, layer_id: int) -> int:
	var count := primaries_of(doc, layer_id).size()
	_delete_outline(doc, layer_id)
	return count


## Turns the layer's outline into ORDINARY shapes: every outline primary loses `layer_outline` and its ring, so the layer
## has no outline any more and the shapes are plain (listed in the Layers panel, untouched by Update / Remove, wrapped as
## art by the next Add). Geometry, fill, stacking, hidden state and names are untouched, so the canvas looks exactly as it
## did. The recipe stays on the layer, like `remove`. Returns the released primaries in paint order.
static func release(doc: AssetDocument, layer_id: int) -> Array[int]:
	var out := primaries_of(doc, layer_id)
	for fid in out:
		var f := doc.faces.get_face(fid)
		f.layer_outline = false
		f.layer_outline_ring = 0
	return out


## Sets ring `ring`'s colour in the layer's recipe AND the fill of every face of that ring's outline
## shapes -- geometry untouched, so a hand edit survives a recolour (only Update/Apply regenerate).
static func recolor_ring(doc: AssetDocument, layer_id: int, ring: int, c: Color) -> void:
	var l := doc.layers.get_layer(layer_id)
	if l == null or ring < 0 or ring >= l.outline.rings.size():
		return
	l.outline.rings[ring].color = c
	set_ring_fills(doc, layer_id, ring, c)


## Every face of ring `ring`'s outline shapes filled flat with `c` -- the live-preview half of
## `recolor_ring` (no recipe write).
static func set_ring_fills(doc: AssetDocument, layer_id: int, ring: int, c: Color) -> void:
	for fid in outline_faces(doc, layer_id, ring):
		doc.faces.set_fill(fid, c)
