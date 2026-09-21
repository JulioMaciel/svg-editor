class_name LayerBorder
extends RefCounted
## Layer Border -- ONE generated shape per layer: the silhouette of every visible shape in the layer
## family (the layer plus its sub-layers) grown by `width` px, sent to the BACK of the layer so the
## art paints over it and only the grown rim shows. See .claude/docs/LAYER_BORDERS.md.
##
## ONE shape even when the art is in separate pieces (a belt's segments): the silhouette's first
## region is the PRIMARY face (`FaceData.layer_border`), every other region a compound PART
## (`FaceData.part_of`, .claude/docs/COMPOUND_SHAPES.md) -- one Layers-panel row, one unit for
## selection/paint/hide/move/delete. A face is always a single loop, so that link is the only way one
## shape can own disjoint outlines. The only Hole faces are GENUINE enclosed gaps in the silhouette
## (the inside of a belt ring, a donut's hole) -- never one per piece of art, and never one narrower
## than the border width itself (`_narrower_than`), which is filled in instead.
##
## Generated ONCE, never live-linked -- the deliberate opposite of the per-shape Border
## (.claude/docs/BORDER_SHAPES.md, `border_of`, resynced every tick). The user edits the shape
## freely; "Update Border" discards those edits by regenerating from the layer's own recipe
## (`LayerData.border_width_px`/`border_color`).
##
## `plan()` is pure (never mutates, pushes no history) and `apply()` commits it -- ShapeSubtract's
## split, so the shell can refuse BEFORE `begin_change()` and leave no dead undo step.
##
## Width is in export pixels (÷ AssetDocument.px_per_cell = cells), 1px by default -- 1/8..1/16 of a
## cell at this project's px/cell. That is why every ring snaps to a 0.01-cell grid (SNAP_PER_CELL)
## instead of TopologyOps.snap_decimal's 0.1: the 0.1 grid would crush a 1px rim to either 0 or
## 1.6px. The ONLY vertex-placing feature allowed below 0.1.

const DEFAULT_WIDTH_PX := 1.0
const MIN_WIDTH_PX := 0.25
const MAX_WIDTH_PX := 32.0
const WIDTH_STEP_PX := 0.25
## Snap resolution for every ring, steps per cell (see the class doc).
const SNAP_PER_CELL := 100.0
## Consecutive-duplicate strip tolerance on a raw (unsnapped) Clipper ring -- a tenth of a snap step.
const DEDUPE_EPS := 0.001
## Fit tolerance as a fraction of the width (cells), clamped to [MIN_FIT_TOL, RingRefit's own
## default] -- RingRefit.DEFAULT_TOL (0.05) is nearly the whole of a 1px rim, so a refit at that
## tolerance would visibly wobble it.
const FIT_TOL_FRACTION := 0.1
const MIN_FIT_TOL := 0.001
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
## Cross-product floor under which three consecutive ring points count as collinear (cells^2).
const COLLINEAR_EPS := 1e-9
## Name the minted primary starts from (deduped per layer, see TopologyOps.dedupe_shape_sibling_name).
const BORDER_NAME := "border"


## The layer's border PRIMARY face (`layer_border` on `layer_id` itself -- NOT a sub-layer's, which
## is that sub-layer's own border), or -1 when it has none.
static func primary_of(doc: AssetDocument, layer_id: int) -> int:
	if doc == null:
		return -1
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f != null and f.layer_border:
			return fid
	return -1


static func has_border(doc: AssetDocument, layer_id: int) -> bool:
	return primary_of(doc, layer_id) != -1


## Every face of the layer's border shape -- primary first, then its parts. Empty when none.
static func border_faces(doc: AssetDocument, layer_id: int) -> Array[int]:
	var primary := primary_of(doc, layer_id)
	if primary == -1:
		return [] as Array[int]
	return TopologyOps.compound_faces(doc, primary)


## Whether `f` belongs to ANY layer's border shape -- its primary, or one of that primary's parts.
static func is_border_member(doc: AssetDocument, f: FaceData) -> bool:
	if f == null:
		return false
	if f.layer_border:
		return true
	if f.part_of != -1:
		var primary := doc.faces.get_face(f.part_of)
		return primary != null and primary.layer_border
	return false


## `px` export pixels in grid cells for `doc`.
static func width_cells(doc: AssetDocument, px: float) -> float:
	return px / float(maxi(doc.px_per_cell, 1))


## `layer_id` plus its direct sub-layers whose OWN visibility flag is on -- the family whose art the
## border wraps. The target layer's own visibility is deliberately ignored: bordering a layer the
## user has hidden for the moment is still a meaningful request.
static func family(doc: AssetDocument, layer_id: int) -> Array[int]:
	var out: Array[int] = [layer_id]
	for cid in doc.layers.children_of(layer_id):
		var cl := doc.layers.get_layer(cid)
		if cl != null and cl.visible:
			out.append(cid)
	return out


## Whether `f` counts as art the border wraps: not hidden, not any layer's border shape, not a Hole
## (a cutting hole is taken as a hole of its PARENT's region instead), a real loop.
static func is_content_face(doc: AssetDocument, f: FaceData) -> bool:
	return f != null and not f.hidden and f.hole_of == -1 and f.loop.size() >= 3 \
		and not is_border_member(doc, f)


static func _is_content_line(l: LineData) -> bool:
	return l != null and not l.hidden and l.stroke_width > 0.0 and l.stroke_color.a > 0.0 and l.chain.size() >= 2


## "" when `layer_id` can take a border, else the reason the Layers panel flashes verbatim.
static func refusal(doc: AssetDocument, layer_id: int) -> String:
	if doc == null or doc.is_svg():
		return "Layer Border needs a grid asset"
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return "No such layer"
	if l.instance_root != -1:
		return "Instance layers are read-only"
	for lid in family(doc, layer_id):
		for fid in doc.faces.ids_in_layer(lid):
			if is_content_face(doc, doc.faces.get_face(fid)):
				return ""
		for line_id in doc.lines.ids_in_layer(lid):
			if _is_content_line(doc.lines.get_line(line_id)):
				return ""
	return "Nothing to outline in this layer"


## The painted art of `layer_id`'s family as RegionBool regions (world/grid space): every content
## face's sampled boundary with its own cutting holes as holes, plus the real band of every face
## Stroke (FaceStroke.resolve -- an OUTSIDE/CENTER stroke reaches past the fill) and every Line
## (FaceStroke.resolve_open). The border therefore wraps what is actually painted. `flatness` (cells)
## is how far a sampled curve may sit from the true one -- see CONTENT_FLATNESS_PER_TOL.
static func content_regions(doc: AssetDocument, layer_id: int, flatness: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Whole-document sweep, hoisted once -- CLAUDE.md "whole-document sweeps get a batched form".
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	for lid in family(doc, layer_id):
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if not is_content_face(doc, f):
				continue
			var ring := FaceBoundarySampler.face_polygon(doc, f, flatness)
			if ring.size() < 3:
				continue
			var holes: Array[PackedVector2Array] = []
			for hid in (cutting.get(fid, []) as Array):
				var hf := doc.faces.get_face(int(hid))
				if hf != null and hf.loop.size() >= 3:
					holes.append(FaceBoundarySampler.face_polygon(doc, hf, flatness))
			out.append(RegionBool.make(ring, holes))
			if f.has_stroke():
				_append_bands(out, FaceStroke.resolve(ring, f.stroke_width, f.stroke_align, f.stroke_join))
		for line_id in doc.lines.ids_in_layer(lid):
			var l := doc.lines.get_line(line_id)
			if not _is_content_line(l):
				continue
			var pts := FaceBoundarySampler.line_polyline(doc, l, flatness)
			_append_bands(out, FaceStroke.resolve_open(pts, l.stroke_width, l.stroke_join, l.stroke_cap))
	return out


static func _append_bands(out: Array[Dictionary], res: Dictionary) -> void:
	var outers: Array[PackedVector2Array] = res["outers"]
	var holes: Array = res["holes"]
	for i in outers.size():
		var hs: Array[PackedVector2Array] = []
		for h: PackedVector2Array in (holes[i] as Array):
			hs.append(h)
		out.append(RegionBool.make(outers[i], hs))


## PURE -- never mutates `doc`. `width_px` <= 0 reads the layer's own `border_width_px`.
##
## Returns {"refusal": String, "width_px": float, "tol": float (the fit tolerance, cells -- apply()
## mints with it as the straight-edge epsilon too), "regions": Array[Dictionary]}, each region
## {"outer": SvgSubpath, "holes": Array[SvgSubpath], "area": float} -- snapped to the 0.01 grid,
## refit to curves, mint-ready for RingRefit.mint_loop, LARGEST first (region 0 becomes the
## primary). A non-empty refusal means `regions` is empty.
##
## The silhouette is `grow(U, w)` where U is the union of the content: U = union(content),
## O = union(grow(u) for u in U). Growing each merged region (rather than each raw face) is what
## shrinks U's own holes correctly (RegionBool.grow), and the final union fuses the rims of two
## pieces closer together than 2w into one outline.
static func plan(doc: AssetDocument, layer_id: int, width_px: float = -1.0) -> Dictionary:
	var out := {"refusal": "", "width_px": 0.0, "tol": 0.0, "regions": [] as Array[Dictionary]}
	var why := refusal(doc, layer_id)
	if not why.is_empty():
		out["refusal"] = why
		return out
	var l := doc.layers.get_layer(layer_id)
	var px := width_px if width_px > 0.0 else l.border_width_px
	px = clampf(px, MIN_WIDTH_PX, MAX_WIDTH_PX)
	out["width_px"] = px
	var w := width_cells(doc, px)
	var tol := clampf(w * FIT_TOL_FRACTION, MIN_FIT_TOL, RingRefit.DEFAULT_TOL)
	out["tol"] = tol
	var step := densify_step(w, tol)

	var grown: Array[Dictionary] = []
	for r in RegionBool.union(content_regions(doc, layer_id, tol * CONTENT_FLATNESS_PER_TOL)):
		grown.append_array(RegionBool.grow(r, w))
	var silhouette := RegionBool.union(grown)
	var regions: Array[Dictionary] = out["regions"]
	for r in silhouette:
		var outer := _normalize(r["outer"])
		if outer.size() < 3:
			continue
		var hole_rings: Array[PackedVector2Array] = []
		var hole_area := 0.0
		for raw: PackedVector2Array in (r["holes"] as Array):
			var h := _normalize(raw)
			if h.size() < 3:
				continue
			var ha := absf(TopologyOps.signed_area(h))
			if ha <= MIN_AREA or _narrower_than(h, w):
				continue  # too small to read as a gap -- the silhouette just fills it in
			hole_rings.append(h)
			hole_area += ha
		var net := absf(TopologyOps.signed_area(outer)) - hole_area
		if net <= MIN_AREA:
			continue
		var hole_paths: Array[SvgSubpath] = []
		for h in hole_rings:
			hole_paths.append(_refit(h, tol, step))
		regions.append({"outer": _refit(outer, tol, step), "holes": hole_paths, "area": net})
	regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["area"]) > float(b["area"]))
	if regions.is_empty():
		out["refusal"] = "The border came out empty"
	return out


## True when `ring` (CW-positive, see `_normalize`) is narrower than `w` everywhere -- it can't hold a
## disk of diameter `w` anywhere, so shrinking it by w/2 leaves nothing. A silhouette hole that small
## (a gap barely wider than 2w before the grow, or a sliver between two pieces) reads as noise next
## to a rim of that very width, so `plan` fills it in instead of cutting it. Catches a thin-but-long
## sliver as well as a tiny speck, which an area floor alone would not.
static func _narrower_than(ring: PackedVector2Array, w: float) -> bool:
	return Geometry2D.offset_polygon(ring, -w * 0.5).is_empty()


## Strip near-duplicates and exactly-collinear points (a RegionBool.split_touching slit leaves its
## split point sitting on a straight side, which would otherwise mint as a pointless extra vertex),
## drop a zero-area ring, wind it CW-positive (TopologyOps.signed_area > 0 -- every stored grid
## loop, holes included).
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
## (`maga_cc/hood`'s border): three enclosed-gap holes with features down to ~0.001 cells refit into
## cubics whose handles overshoot into tiny loops -- and even a clean fit lost its simplicity to the
## 0.01 snap. The loops hide at the coarse `RingRefit.SAMPLE_UNIT` but the canvas samples as fine as the
## zoom asks, so `Geometry2D.triangulate_polygon` failed on the bridged fill at most zoom levels (never
## at the coarsest) and the whole border shape drew transparent. Ladder: the fit, then the fit with only
## its crossing segments straightened (`RingRefit.untangle`), each snapped to 0.01 and then left
## unsnapped; the flat ring (snapped, then verbatim -- simple by construction) is the last resort.
static func _refit(ring: PackedVector2Array, tol: float, step: float) -> SvgSubpath:
	var dense := RingRefit.densify(ring, step)
	var fitted := RingRefit.fit_ring(dense, tol)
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
## new PRIMARY face id (-1, nothing mutated, for a refused/empty plan):
##   1. records the plan's width into the layer recipe;
##   2. deletes the existing border -- EVERY `layer_border` face on the layer, not just the first, so
##      a document holding a v1 per-piece band set collapses back to one shape; delete_shape takes
##      each primary's parts and holes along;
##   3. mints region 0 as the primary (`layer_border`, name deduped from "border"), every other
##      region as a part of it (`part_of`), each region's holes as alpha-0 `hole_of` faces of THAT
##      region's own face -- all FRESH vertices (RingRefit.mint_loop), never shared with the art;
##   4. sends the whole compound to the BACK of the layer (so, sub-layers always painting above their
##      parent, behind the whole family) -- the art paints over the silhouette and only the rim shows.
## A border that was hidden stays hidden.
static func apply(doc: AssetDocument, layer_id: int, p: Dictionary) -> int:
	if not String(p.get("refusal", "")).is_empty():
		return -1
	var regions: Array = p.get("regions", [])
	var l := doc.layers.get_layer(layer_id)
	if regions.is_empty() or l == null:
		return -1
	l.border_width_px = float(p.get("width_px", l.border_width_px))
	var color := l.border_color
	# RingRefit.STRAIGHT_EPS (0.02 cells) is a third of a 1px rim -- straightening at it would shave
	# the rim visibly thinner along every gentle curve, so mint at the plan's own fit tolerance.
	var straight_eps := float(p.get("tol", RingRefit.STRAIGHT_EPS))

	var hidden := false
	for fid in doc.faces.ids_in_layer(layer_id):
		var old := doc.faces.get_face(fid)
		if old == null or not old.layer_border:
			continue
		if old.hidden:
			hidden = true
		TopologyOps.delete_shape(doc, fid)

	var primary := -1
	var stack: Array[int] = []
	for region: Dictionary in regions:
		var loop := RingRefit.mint_loop(doc, region["outer"], layer_id, straight_eps)
		if loop.size() < 3:
			continue
		var fid := doc.faces.add(loop, layer_id, color)
		var f := doc.faces.get_face(fid)
		f.hidden = hidden
		if primary == -1:
			primary = fid
			f.layer_border = true
			f.name = TopologyOps.dedupe_shape_sibling_name(doc, layer_id, fid, BORDER_NAME)
		else:
			f.part_of = primary
		stack.append(fid)
		for hp: SvgSubpath in (region["holes"] as Array):
			var hloop := RingRefit.mint_loop(doc, hp, layer_id, straight_eps)
			if hloop.size() < 3:
				continue
			# Alpha forced to 0 is load-bearing: it is what makes TopologyOps.cutting_holes_by_parent
			# count this face, so the canvas cuts it, the bake subtracts it and Picker passes through it
			# (HOLES.md "The two predicates").
			var hid := doc.faces.add(hloop, layer_id, Color(color.r, color.g, color.b, 0.0))
			var hf := doc.faces.get_face(hid)
			hf.hole_of = fid
			hf.hidden = hidden
			hf.name = TopologyOps.dedupe_hole_sibling_name(doc, fid, hid, "")
			stack.append(hid)
	# send_to_back in REVERSE keeps [primary, its holes..., part, its holes, ...] in that order.
	for i in range(stack.size() - 1, -1, -1):
		doc.faces.send_to_back(stack[i])
	return primary


## Sets the layer recipe's colour AND the fill of every face of the border shape -- geometry
## untouched, so a hand edit survives a recolour (only Update/Width regenerate). Holes keep alpha 0.
static func recolor(doc: AssetDocument, layer_id: int, c: Color) -> void:
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return
	l.border_color = c
	set_border_fills(doc, layer_id, c)


## Every face of the layer's border shape filled flat with `c` -- the live-preview half of `recolor`
## (no recipe write).
static func set_border_fills(doc: AssetDocument, layer_id: int, c: Color) -> void:
	for fid in border_faces(doc, layer_id):
		doc.faces.set_fill(fid, c)
