class_name LayerBorder
extends RefCounted
## Layer Border -- a generated band `width` px wide wrapped around the union of every visible shape
## in a layer family (the layer plus its sub-layers), with real Hole faces where the artwork is, so
## the band never paints underneath it. See .claude/docs/LAYER_BORDERS.md.
##
## Generated ONCE, never live-linked -- the deliberate opposite of the per-shape Border
## (.claude/docs/BORDER_SHAPES.md, `border_of`, resynced every tick). A band is an ordinary face
## tagged `FaceData.layer_border`; the user edits it freely, and "Update Border" discards those edits
## by regenerating from the layer's own recipe (`LayerData.border_width_px`/`border_color`).
##
## `plan()` is pure (never mutates, pushes no history) and `apply()` commits it -- ShapeSubtract's
## split, so the shell can refuse BEFORE `begin_change()` and leave no dead undo step.
##
## Width is in export pixels (÷ AssetDocument.px_per_cell = cells), 1px by default -- 1/8..1/16 of a
## cell at this project's px/cell. That is why every band ring snaps to a 0.01-cell grid
## (SNAP_PER_CELL) instead of TopologyOps.snap_decimal's 0.1: the 0.1 grid would crush a 1px band to
## either 0 or 1.6px. The ONLY vertex-placing feature allowed below 0.1.

const DEFAULT_WIDTH_PX := 1.0
const MIN_WIDTH_PX := 0.25
const MAX_WIDTH_PX := 32.0
const WIDTH_STEP_PX := 0.25
## Snap resolution for every band ring, steps per cell (see the class doc).
const SNAP_PER_CELL := 100.0
## Consecutive-duplicate strip tolerance on a raw (unsnapped) Clipper ring -- a tenth of a snap step.
const DEDUPE_EPS := 0.001
## Fit tolerance as a fraction of the band width (cells), clamped to [MIN_FIT_TOL, RingRefit's own
## default] -- RingRefit.DEFAULT_TOL (0.05) is nearly the whole width of a 1px band, so a refit at
## that tolerance would visibly wobble the band.
const FIT_TOL_FRACTION := 0.1
const MIN_FIT_TOL := 0.001
## Samples per curved content edge. FaceBoundarySampler.CURVE_STEPS (12) leaves ~0.01 cells of chord
## sag on a typical bow -- more than a 1px band's fit tolerance, so the band would trace the art's
## polygonal approximation (and need dozens of extra anchors to do it) instead of its true curve.
const CONTENT_CURVE_STEPS := 48
## Longest side (in units of the fit tolerance) a ring keeps before the fit -- see `_refit`.
const DENSIFY_STEPS_PER_TOL := 4.0
## Rings (and whole regions, by net area) under this many cells^2 are Clipper/snap slivers.
const MIN_AREA := 1e-4
## Cross-product floor under which three consecutive ring points count as collinear (cells^2).
const COLLINEAR_EPS := 1e-9
## Name every minted band starts from (deduped per layer, see TopologyOps.dedupe_shape_sibling_name).
const BAND_NAME := "border"


## Every `layer_border` face on `layer_id` itself (NOT its sub-layers -- a sub-layer's own band is
## its own layer's border), paint order.
static func faces_of(doc: AssetDocument, layer_id: int) -> Array[int]:
	var out: Array[int] = []
	if doc == null:
		return out
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f != null and f.layer_border:
			out.append(fid)
	return out


static func has_border(doc: AssetDocument, layer_id: int) -> bool:
	if doc == null:
		return false
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f != null and f.layer_border:
			return true
	return false


## `px` export pixels in grid cells for `doc`.
static func width_cells(doc: AssetDocument, px: float) -> float:
	return px / float(maxi(doc.px_per_cell, 1))


## `layer_id` plus its direct sub-layers whose OWN visibility flag is on -- the family whose art the
## band wraps. The target layer's own visibility is deliberately ignored: bordering a layer the user
## has hidden for the moment is still a meaningful request.
static func family(doc: AssetDocument, layer_id: int) -> Array[int]:
	var out: Array[int] = [layer_id]
	for cid in doc.layers.children_of(layer_id):
		var cl := doc.layers.get_layer(cid)
		if cl != null and cl.visible:
			out.append(cid)
	return out


## Whether `f` counts as art the band wraps: not hidden, not any layer's band, not a Hole (a
## cutting hole is taken as a hole of its PARENT's region instead), a real loop.
static func is_content_face(f: FaceData) -> bool:
	return f != null and not f.hidden and not f.layer_border and f.hole_of == -1 and f.loop.size() >= 3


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
			if is_content_face(doc.faces.get_face(fid)):
				return ""
		for line_id in doc.lines.ids_in_layer(lid):
			if _is_content_line(doc.lines.get_line(line_id)):
				return ""
	return "Nothing to outline in this layer"


## The painted art of `layer_id`'s family as RegionBool regions (world/grid space): every content
## face's sampled boundary with its own cutting holes as holes, plus the real band of every face
## Stroke (FaceStroke.resolve -- an OUTSIDE/CENTER stroke reaches past the fill) and every Line
## (FaceStroke.resolve_open). The outline therefore wraps what is actually painted.
static func content_regions(doc: AssetDocument, layer_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Whole-document sweep, hoisted once -- CLAUDE.md "whole-document sweeps get a batched form".
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	for lid in family(doc, layer_id):
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if not is_content_face(f):
				continue
			var ring := FaceBoundarySampler.face_polygon(doc, f, CONTENT_CURVE_STEPS)
			if ring.size() < 3:
				continue
			var holes: Array[PackedVector2Array] = []
			for hid in (cutting.get(fid, []) as Array):
				var hf := doc.faces.get_face(int(hid))
				if hf != null and hf.loop.size() >= 3:
					holes.append(FaceBoundarySampler.face_polygon(doc, hf, CONTENT_CURVE_STEPS))
			out.append(RegionBool.make(ring, holes))
			if f.has_stroke():
				_append_bands(out, FaceStroke.resolve(ring, f.stroke_width, f.stroke_align, f.stroke_join))
		for line_id in doc.lines.ids_in_layer(lid):
			var l := doc.lines.get_line(line_id)
			if not _is_content_line(l):
				continue
			var pts := FaceBoundarySampler.line_polyline(doc, l, CONTENT_CURVE_STEPS)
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
## {"outer": SvgSubpath, "holes": Array[SvgSubpath]} -- snapped to the 0.01 grid, refit to curves,
## mint-ready for RingRefit.mint_loop. A non-empty refusal means `regions` is empty.
##
## The band is `grow(U, w) - U` where U is the union of the content: U = union(content),
## O = union(grow(u) for u in U), band = O - U. Growing each merged region (rather than each raw
## face) is what shrinks U's own holes correctly (RegionBool.grow), and the final union is what
## fuses the bands of two shapes closer together than 2w.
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

	var u := RegionBool.union(content_regions(doc, layer_id))
	var grown: Array[Dictionary] = []
	for r in u:
		grown.append_array(RegionBool.grow(r, w))
	var band := RegionBool.difference(RegionBool.union(grown), u)

	var tol := clampf(w * FIT_TOL_FRACTION, MIN_FIT_TOL, RingRefit.DEFAULT_TOL)
	out["tol"] = tol
	var regions: Array[Dictionary] = out["regions"]
	for r in band:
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
			if ha <= MIN_AREA:
				continue
			hole_rings.append(h)
			hole_area += ha
		if absf(TopologyOps.signed_area(outer)) - hole_area <= MIN_AREA:
			continue
		var hole_paths: Array[SvgSubpath] = []
		for h in hole_rings:
			hole_paths.append(_refit(h, tol))
		regions.append({"outer": _refit(outer, tol), "holes": hole_paths})
	if regions.is_empty():
		out["refusal"] = "The border came out empty"
	return out


## Strip near-duplicates and exactly-collinear points (a RegionBool.split_touching slit leaves its
## split point sitting on a straight side, which would otherwise mint as a pointless extra vertex),
## drop a zero-area ring, wind it CW-positive (TopologyOps.signed_area > 0 -- every stored grid
## loop, holes included).
##
## Deliberately NOT snapped here (ShapeSubtract._normalize_ring snaps first): at a 1px band's fit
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


## ShapeSubtract._refit at this feature's own tolerance and snap grid: densify (RingRefit.densify --
## without it BezierFit only checks a flattened chord at its two ends and a 1px band wobbles by its
## own width between them), refit to the fewest cubics, snap anchors back onto 0.01 (rounding
## absorbed into the handles), else the flat ring verbatim.
static func _refit(ring: PackedVector2Array, tol: float) -> SvgSubpath:
	var fitted := RingRefit.fit_ring(RingRefit.densify(ring, tol * DENSIFY_STEPS_PER_TOL), tol)
	if fitted != null:
		var snapped := RingRefit.snap_anchors(fitted, SNAP_PER_CELL)
		if snapped != null:
			return snapped
	var flat := RingRefit.snap_anchors(RingRefit.straight_subpath(ring), SNAP_PER_CELL)
	return flat if flat != null else RingRefit.straight_subpath(ring)


## Commits `p` (from `plan`, ideally computed immediately beforehand) onto `layer_id`: records the
## plan's width into the layer recipe, deletes every existing band (its Holes ride along through
## TopologyOps.delete_shape), mints one band face per region plus one transparent Hole face per hole
## ring -- all FRESH vertices (RingRefit.mint_loop), never shared with the art -- and sends the lot
## to the BACK of the layer, bands and their holes behind every content face. The back matters for
## more than looks: `Picker.topmost_face` has no hole awareness, and a Hole face covers exactly the
## art's footprint, so left in front it would swallow every click meant for the art.
##
## A band that was hidden stays hidden. Returns the new band face ids, paint order; empty (and
## nothing mutated) for a refused/empty plan.
static func apply(doc: AssetDocument, layer_id: int, p: Dictionary) -> Array[int]:
	var minted: Array[int] = []
	if not String(p.get("refusal", "")).is_empty():
		return minted
	var regions: Array = p.get("regions", [])
	var l := doc.layers.get_layer(layer_id)
	if regions.is_empty() or l == null:
		return minted
	l.border_width_px = float(p.get("width_px", l.border_width_px))
	var color := l.border_color
	# RingRefit.STRAIGHT_EPS (0.02 cells) is a third of a 1px band -- straightening at it would shave
	# the band visibly thinner along every gentle curve, so mint at the plan's own fit tolerance.
	var straight_eps := float(p.get("tol", RingRefit.STRAIGHT_EPS))

	var hidden := false
	for fid in faces_of(doc, layer_id):
		var old := doc.faces.get_face(fid)
		if old != null and old.hidden:
			hidden = true
		TopologyOps.delete_shape(doc, fid)

	var stack: Array[int] = []
	for region: Dictionary in regions:
		var loop := RingRefit.mint_loop(doc, region["outer"], layer_id, straight_eps)
		if loop.size() < 3:
			continue
		var fid := doc.faces.add(loop, layer_id, color)
		var f := doc.faces.get_face(fid)
		f.layer_border = true
		f.hidden = hidden
		f.name = TopologyOps.dedupe_shape_sibling_name(doc, layer_id, fid, BAND_NAME)
		minted.append(fid)
		stack.append(fid)
		for hp: SvgSubpath in (region["holes"] as Array):
			var hloop := RingRefit.mint_loop(doc, hp, layer_id, straight_eps)
			if hloop.size() < 3:
				continue
			# Alpha forced to 0 is load-bearing: it is what makes TopologyOps.cutting_holes_by_parent
			# count this face, so the canvas and the bake both cut it (HOLES.md "The two predicates").
			var hid := doc.faces.add(hloop, layer_id, Color(color.r, color.g, color.b, 0.0))
			var hf := doc.faces.get_face(hid)
			hf.hole_of = fid
			hf.hidden = hidden
			hf.name = TopologyOps.dedupe_hole_sibling_name(doc, fid, hid, "")
			stack.append(hid)
	# send_to_back in REVERSE keeps [band1, its holes..., band2, ...] in that order at the back.
	for i in range(stack.size() - 1, -1, -1):
		doc.faces.send_to_back(stack[i])
	return minted


## Sets the layer recipe's colour AND every current band's fill -- geometry untouched, so a hand
## edit of the band survives a recolour (only Update/Width regenerate). Hole faces keep alpha 0.
static func recolor(doc: AssetDocument, layer_id: int, c: Color) -> void:
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return
	l.border_color = c
	set_band_fills(doc, layer_id, c)


## Every band on `layer_id` filled flat with `c` -- the live-preview half of `recolor` (no recipe
## write), also used to restore the originals on cancel.
static func set_band_fills(doc: AssetDocument, layer_id: int, c: Color) -> void:
	for fid in faces_of(doc, layer_id):
		doc.faces.set_fill(fid, c)
