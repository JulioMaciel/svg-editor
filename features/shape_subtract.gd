class_name ShapeSubtract
extends RefCounted
## Boolean-subtracts the FRONT-most selected shape's area from every other selected shape -- see
## .claude/docs/SUBTRACT.md. `plan()` is pure (mutates nothing, pushes no history) and drives BOTH
## the live canvas preview and `apply()`, so what the preview shows and what Apply commits can never
## drift apart -- the same single-implementation guarantee FaceStroke.resolve gives canvas-vs-bake,
## applied here to a preview-vs-commit pair. The split itself is SvgMerge.plan + SvgWeld.apply
## ported to the grid model.
##
## Scope is the raw FACE selection, not a pair of layers: the cutter is whichever selected face is
## front-most in paint order (`hull_faces`' own "topmost wins" rule), the targets are the rest. An
## Illustrator "Minus Front", which is the shape the editing intent actually has -- cutting whole
## layers forced the user to build a throwaway layer just to hold one cutter.
##
## `plan_z` is the second mode (the toolbar's "Subtract Z" button): EVERY selected shape loses what
## the selected shapes IN FRONT of it cover -- an Illustrator Pathfinder "Trim". The rendering comes
## out unchanged, since only already-hidden overdraw is removed; that is the whole point, and it is
## why a see-through or hidden shape never cuts there (`_z_cutter`) even though any shape may cut
## here. It returns the same dictionary `plan` does, so the preview, the panel and `apply` are
## shared verbatim.
##
## The cutter is never touched -- only the targets are replaced. Every result region is a brand-new
## face with FRESHLY MINTED vertices (never a doomed original's id, the rule hull_faces/split_face/
## add_border/add_hole all share); the source donates fill/gradient(cloned)/stroke/pattern/
## tint_target/hidden/layer/z-slot but NOT name/side tags/use_parent_name (the parent-name-pattern
## collision, see CLAUDE.md), and is deleted via TopologyOps.delete_shape LAST so its own Border and
## Holes ride along.
##
## Curves survive the cut. Clipper has no bezier boolean, so the op runs on FaceBoundarySampler's
## flattened rings -- but every surviving region is refit back to the fewest CUBIC edges within
## tolerance through RingRefit before it is minted, and a fit that drifts too far falls back to the
## flat ring. A bowed shape cut by a bowed cutter therefore stays bowed and stays cheap; a
## straight-edged one round-trips byte-identically through BezierFit's own all-corner fast path.
##
## A cutter fully enclosed in a target face becomes a real Hole (`hole_of`, transparent fill so
## TopologyOps.cutting_holes_by_parent counts it) -- reusing HOLES.md's machinery rather than
## inventing an even-odd face. A target's own EXISTING cutting holes are folded into the cut set so a
## donut stays a donut; a recolored (non-cutting) hole is left alone. The CUTTER's own cutting holes
## are keyholed OUT of the cut area (SvgFlatten.bridged_polygon), so a donut cutter leaves the
## donut's middle behind instead of cutting through it.

## The slider's span, cells^2 -- GridFilter._face_area's own units. Absolute floor on a region's NET
## area (its own area minus its own holes' area); hole rings are exempt (dropping a small hole would
## ADD fill, the opposite of "ignore this region"). MAX_AREA reaches into the hundreds because a
## foreground-perforated backdrop (fringe/tassels over a solid arch, a real Subtract Z case,
## 2026-09-19) legitimately fragments into many disconnected leftover slivers -- correct geometry,
## not a bug, but exactly what a user wants this floor to sweep away; the panel's own slider is
## log-mapped over [MIN_AREA, MAX_AREA] (`ShapeSubtractPanel._slider_to_area`) since a fixed linear
## step could not reach both a 0.5-cell sliver and a 500-cell one at once.
const MIN_AREA := 0.001
const MAX_AREA := 1000.0
const DEFAULT_AREA := 0.1
## Hard degeneracy floor for a HOLE ring, NOT the user slider -- a sub-hundredth-cell hole is a
## snap_decimal artifact, not authored intent.
const MIN_HOLE_AREA := 0.01
## Consecutive-duplicate strip tolerance after snap_decimal -- half a decimal cell, so two corners
## that snapped onto the same 0.1 point collapse and nothing real does. RingRefit.drop_near_duplicates'
## own idiom at a grid-appropriate tolerance.
const DEDUPE_EPS := 0.05
## Net-area equality tolerance for `plan_z`'s no-op guard, cells^2 -- RegionBool.AREA_EPS' own scale.
const AREA_EPS := 1e-6
## `_normalize_simple`'s finer fallback grid, steps per cell -- LayerBorder's own 0.01 resolution.
const FINE_PER_CELL := 100.0
## `_normalize_simple`'s unsnapped last resort dedupe tolerance -- only exact/near-exact repeats.
const RAW_DEDUPE_EPS := 1e-4
## `_refit`'s second attempt runs at this fraction of RingRefit.DEFAULT_TOL -- tight enough to stop
## a cubic overshooting across a thin neck, still loose enough to keep the curve.
const TIGHT_FIT_FRACTION := 0.25
## Subtract Z: how far, in the asset's own baked texels, every front shape is SHRUNK before it cuts,
## so each trimmed shape keeps a band that far under the shape covering it (`underlapped`). Without it
## a trimmed shape only ABUTS the one in front, and a union SDF reads 0 along an abutting seam -- the
## bake cracks a hairline there wherever the shape behind used to fill in underneath. It is also what
## lets the new cut edges and the junctions be approximated freely: they all sit that deep under a
## front shape (see BoundaryStitch).
const Z_UNDERLAP_TEXELS := 2.0
## A cut stretch is simplified within this fraction of the underlap, so snapping (<= 0.07 cells) plus
## simplification stays well inside it.
const Z_CUT_EPS_FRACTION := 0.25
## Z mode's own area-slider default: the floor. Every region Z keeps is VISIBLE by construction (it is
## what nothing in front covers), so dropping one changes the art; at the old 0.1 cells² default a
## trim of a fitted 19x31-cell asset dropped 76 visible slivers of up to ~6 texels² each.
const Z_DEFAULT_AREA := MIN_AREA
## Z's hole floor: a hole is either the shape's own cutout (visible -- dropping it ADDS fill) or a
## shrunk front shape enclosed by it (hidden), so only a degenerate ring is dropped.
const Z_MIN_HOLE_AREA := 1e-4
## `apply`'s straightness tolerance for a stitched (exact) entry: only a side whose handles are
## genuinely zero -- an original straight side, a cut stretch -- is stored STRAIGHT.
const EXACT_STRAIGHT_EPS := 1e-9


## Splits the raw FACE selection into the one cutter and its targets:
## {"cutter": int (-1 when none), "targets": Array[int] (paint order)}.
##
## The cutter is the FRONT-most selected face in TRUE paint order -- layer by layer
## (`doc.layers.order()`), then within a layer by z-slot (`doc.faces.ids_in_layer`), which is
## FaceBoundarySampler._visible_faces'/CanvasView's own draw iteration, so "front-most" means what
## the user sees on top rather than whatever `FaceStore.ids()` happens to enumerate (that one is
## insertion order and ignores both layer order and place_behind). A cutting Hole is skipped: a hole
## is a void, it has no area to cut with. Any other face may cut -- a Border/Hole/Instance included,
## since the cutter is read-only and so can never desync. The targets are every OTHER selected face
## passing `_is_target`.
static func candidates(doc: AssetDocument, face_ids: Array[int]) -> Dictionary:
	var out := {"cutter": -1, "targets": [] as Array[int]}
	if doc == null or doc.is_svg() or face_ids.is_empty():
		return out
	var picked: Dictionary[int, bool] = {}
	for fid in face_ids:
		picked[fid] = true
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var ordered: Array[int] = []
	var cutter := -1
	for lid in doc.layers.order():  # bottom layer first
		for fid in doc.faces.ids_in_layer(lid):  # back to front within the layer
			if not picked.has(fid):
				continue
			var f := doc.faces.get_face(fid)
			if f == null or f.loop.size() < 3:
				continue
			ordered.append(fid)
			if not _is_cutting_hole(doc, fid, cutting):
				cutter = fid  # last one wins -- front-most
	if cutter == -1:
		return out
	var targets: Array[int] = []
	for fid in ordered:
		if fid != cutter and _is_target(doc, fid):
			targets.append(fid)
	out["cutter"] = cutter
	out["targets"] = targets
	return out


## How many of `face_ids` could take part at all -- the CHEAP enablement gate, with no paint-order
## scan, because editor_shell calls it on every SelectionModel.changed emission and Shape-mode
## click-select emits once PER id (see CLAUDE.md "the per-frame draw path must stay linear" for the
## same trap on the draw side). `candidates()` is the precise form, used only when a plan is built.
static func eligible_count(doc: AssetDocument, face_ids: Array[int]) -> int:
	if doc == null or doc.is_svg():
		return 0
	var n := 0
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.loop.size() >= 3:
			n += 1
	return n


## Eligible as something to CUT: a real loop, not a Border (`border_of != -1`), not a Hole
## (`hole_of != -1` -- handled as its parent's own cut instead, see `plan`), not a Shape Component
## master/instance, not on a locked layer. hull_candidate_faces' exact refusal set
## (features/topology_ops.gd:2742) plus the lock check, for the same reason: each is either
## derived/seeded from another face or rewritten every tick, so replacing it directly would
## immediately desync.
static func _is_target(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return false
	if f.border_of != -1 or f.hole_of != -1 or f.component_master or f.instance_of != -1:
		return false
	# A compound member (.claude/docs/COMPOUND_SHAPES.md) -- replacing one outline via delete_shape
	# would take a primary's every sibling with it. hull_candidate_faces refuses it the same way.
	if TopologyOps.is_compound_member(doc, fid):
		return false
	if doc.layers.is_locked(f.layer):
		return false
	return true


## "" when the selection is runnable, else a short human-readable reason the PANEL shows verbatim.
## THE shared predicate -- `plan` calls it, the panel displays it, `apply` re-checks it. Deliberately
## a reason STRING rather than a bool (the deliberate deviation from split_candidate_face/
## hull_candidate_faces, both of which only gate a button): a greyed-out button cannot say that the
## front shape happens to be a locked-layer sibling rather than a cutter.
static func refusal(doc: AssetDocument, face_ids: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "Subtract needs a grid asset"
	if eligible_count(doc, face_ids) < 2:
		return "Select 2+ shapes -- the front one cuts the rest"
	var c := candidates(doc, face_ids)
	if int(c["cutter"]) == -1:
		return "The front shape can't cut (it's a hole)"
	if (c["targets"] as Array[int]).is_empty():
		return "Nothing left to cut -- the other shapes are locked or can't be replaced"
	if cutter_polygon(doc, int(c["cutter"])).size() < 3:
		return "The front shape has nothing to cut with"
	return ""


## The cutter's area, world (grid-cell) space, sampled through FaceBoundarySampler.face_polygon so a
## bowed cutter cuts its true bulge, with its OWN cutting holes keyholed out
## (SvgFlatten.bridged_polygon -- a zero-width bridge, which Clipper treats as the hole it is). A
## donut cutter therefore leaves the donut's middle behind.
static func cutter_polygon(doc: AssetDocument, cutter_fid: int) -> PackedVector2Array:
	var f := doc.faces.get_face(cutter_fid)
	if f == null or f.loop.size() < 3:
		return PackedVector2Array()
	var outer := FaceBoundarySampler.face_polygon(doc, f)
	var holes: Array[PackedVector2Array] = []
	for hid in (TopologyOps.cutting_holes_by_parent(doc).get(cutter_fid, []) as Array):
		var hf := doc.faces.get_face(int(hid))
		if hf != null and hf.loop.size() >= 3:
			holes.append(FaceBoundarySampler.face_polygon(doc, hf))
	if holes.is_empty():
		return outer
	return SvgFlatten.bridged_polygon(outer, holes)


static func _is_cutting_hole(doc: AssetDocument, fid: int, cutting: Dictionary) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.hole_of == -1:
		return false
	var siblings: Array = cutting.get(f.hole_of, [])
	return siblings.has(fid)


## PURE -- never mutates `doc`, pushes no history. Drives the live preview AND Apply.
##
## Returns {"refusal": String, "cutter": int, "targets": Array[int], "min_area": float,
## "faces": Array[Dictionary], "changed": bool, "flattened": int, "refit": int, "outers": int,
## "holes": int, "discarded": int, "vanished": int}. Each faces[i] is
## {"fid": int, "outers": Array[SvgSubpath], "outer_rings": Array[PackedVector2Array],
## "holes": Array (Array[SvgSubpath] per outer), "hole_rings": Array, "curved": bool,
## "vanished": bool} -- subpaths already CW-normalized, refit, snapped onto the 0.1 grid and
## thresholded, and every *_rings entry sampled FROM its own subpath so the preview and the commit
## cannot describe different geometry.
##
## A face the cutter does not touch NEVER enters "faces" -- that alone is the no-op guard, and it is
## what keeps a curved target face the cutter misses from being pointlessly re-minted or stripped of
## its Border.
static func plan(doc: AssetDocument, face_ids: Array[int], min_area: float) -> Dictionary:
	var out := {
		"refusal": "", "cutter": -1, "targets": [] as Array[int],
		"min_area": min_area, "faces": [] as Array[Dictionary], "changed": false,
		"flattened": 0, "refit": 0, "outers": 0, "holes": 0, "discarded": 0, "vanished": 0,
	}
	var why := refusal(doc, face_ids)
	if not why.is_empty():
		out["refusal"] = why
		return out

	var c := candidates(doc, face_ids)
	var cutter: int = c["cutter"]
	var targets: Array[int] = c["targets"]
	out["cutter"] = cutter
	out["targets"] = targets

	# Whole-document sweep, hoisted ONCE outside every loop -- CLAUDE.md "whole-document sweeps get
	# a batched form".
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var cut_poly := cutter_polygon(doc, cutter)
	var cut_bbox := _bbox(cut_poly)

	for fid in targets:
		var f := doc.faces.get_face(fid)
		var poly := FaceBoundarySampler.face_polygon(doc, f)
		var poly_bbox := _bbox(poly)
		var curved := _has_curved_boundary(doc, f)

		var cut: Array[PackedVector2Array] = []
		if poly_bbox.intersects(cut_bbox):
			cut.append(cut_poly)
		# Fold this face's own EXISTING cutting holes into the cut set -- a donut stays a donut: the
		# old hole face dies with the target in delete_shape, and its ring comes back out of the
		# difference to be re-minted fresh below.
		for hid in (cutting.get(fid, []) as Array):
			var hf := doc.faces.get_face(int(hid))
			if hf != null:
				cut.append(FaceBoundarySampler.face_polygon(doc, hf))

		if cut.is_empty():
			continue  # bbox-rejected against the cutter: zero Clipper calls

		var pieces := FaceStroke.difference([poly], cut)
		if pieces.size() == 1 and pieces[0] == poly:
			continue  # the cutter's bbox overlapped but its geometry didn't

		_add_entry(out, fid, _classify(pieces), min_area, curved)

	out["changed"] = not (out["faces"] as Array).is_empty()
	return out


## One target's classified regions -> a `faces[]` entry plus every roll-up counter, shared verbatim
## by `plan` and `plan_z` so the two can never describe a result differently.
static func _add_entry(out: Dictionary, fid: int, cls: Dictionary, min_area: float,
		curved: bool) -> void:
	var entry := _finish_regions(cls, min_area, curved, out)
	entry["fid"] = fid
	entry["curved"] = curved
	entry["vanished"] = (entry["outers"] as Array).is_empty()
	if bool(entry["vanished"]):
		out["vanished"] = int(out["vanished"]) + 1
	out["outers"] = int(out["outers"]) + (entry["outers"] as Array).size()
	for h in (entry["holes"] as Array):
		out["holes"] = int(out["holes"]) + (h as Array).size()
	(out["faces"] as Array).append(entry)


# --- Subtract Z: every shape trimmed by the ones in FRONT of it -----------------------------------
# An Illustrator Pathfinder "Trim" over the same selection: the rendering is unchanged (nothing that
# was visible is removed, nothing hidden is kept), the overdraw underneath it is not. The one-cutter
# `plan` above answers a different question and is left exactly as it was.

## The selection split for Z mode: {"ordered": Array[int] (back -> front, every pickable face),
## "targets": Array[int] (the subset that may be REPLACED)}. Same TRUE-paint-order sweep
## `candidates` uses -- layer by layer (`doc.layers.order()`), then z-slot within a layer
## (`doc.faces.ids_in_layer`) -- because "in front of" is exactly what this op is scoped by.
static func candidates_z(doc: AssetDocument, face_ids: Array[int]) -> Dictionary:
	var out := {"ordered": [] as Array[int], "targets": [] as Array[int]}
	if doc == null or doc.is_svg() or face_ids.is_empty():
		return out
	var picked: Dictionary[int, bool] = {}
	for fid in face_ids:
		picked[fid] = true
	var ordered: Array[int] = []
	var targets: Array[int] = []
	for lid in doc.layers.order():  # bottom layer first
		for fid in doc.faces.ids_in_layer(lid):  # back to front within the layer
			if not picked.has(fid):
				continue
			var f := doc.faces.get_face(fid)
			if f == null or f.loop.size() < 3:
				continue
			ordered.append(fid)
			if _is_target(doc, fid):
				targets.append(fid)
	out["ordered"] = ordered
	out["targets"] = targets
	return out


## True when `fid` really HIDES what is behind it, which is the only thing that may cut in Z mode --
## the whole point of the op is that the rendering does not change. So: not a cutting hole (a void
## covers nothing), actually drawn (`TopologyOps.face_visible`, the shared predicate), on a
## fully-opaque layer (`get_opacity`, CanvasView's own read -- see `_draw_faces_and_edges`), and
## opaquely painted. A gradient answers from its stops, since it overrides `fill` entirely. Unlike
## the one-cutter `plan`, a see-through shape is skipped rather than cutting: trimming what shows
## through it would visibly change the art.
static func _z_cutter(doc: AssetDocument, fid: int, cutting: Dictionary) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return false
	if _is_cutting_hole(doc, fid, cutting):
		return false
	if not TopologyOps.face_visible(doc, fid):
		return false
	if doc.layers.get_opacity(f.layer) < 1.0:
		return false
	if f.gradient != null:
		for stop in f.gradient.stops:
			if stop.color.a < 1.0:
				return false
		return true
	return f.fill.a >= 1.0


## One cutter as a RegionBool region -- its outer ring plus its OWN cutting holes, so a donut in
## front leaves whatever shows through its middle standing. `cutter_polygon`'s content, kept as an
## (outer, holes) pair instead of a keyhole because RegionBool re-keyholes every operand itself.
static func cutter_region(doc: AssetDocument, fid: int, cutting: Dictionary) -> Dictionary:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return RegionBool.make(PackedVector2Array())
	var holes: Array[PackedVector2Array] = []
	for hid in (cutting.get(fid, []) as Array):
		var hf := doc.faces.get_face(int(hid))
		if hf != null and hf.loop.size() >= 3:
			holes.append(FaceBoundarySampler.face_polygon(doc, hf))
	return RegionBool.make(FaceBoundarySampler.face_polygon(doc, f), holes)


## `refusal`'s Z twin -- same contract (a reason STRING the panel shows verbatim, "" when runnable).
static func refusal_z(doc: AssetDocument, face_ids: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "Subtract needs a grid asset"
	if eligible_count(doc, face_ids) < 2:
		return "Select 2+ shapes -- each one cuts the ones behind it"
	var c := candidates_z(doc, face_ids)
	var ordered: Array[int] = c["ordered"]
	var targets: Array[int] = c["targets"]
	if targets.is_empty():
		return "Nothing left to cut -- the other shapes are locked or can't be replaced"
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	for fid in ordered:
		if _z_cutter(doc, fid, cutting):
			return ""
	return "Nothing can cut -- the shapes in front are hidden or see-through"


## PURE, and returns the SAME dictionary shape `plan` does (with `cutter` left at -1, since there is
## no single one), so the canvas ghost, the panel report and `apply` all work on it unchanged.
##
## Walks the selection back to front, accumulating the opaque cutter regions seen so far: each
## target loses the area every SELECTED shape in front of it covers. The front-most shape is cut by
## nothing and so never enters `faces` at all -- the same "an untouched face is absent from the plan"
## no-op guard `plan` has.
##
## Cuts run through `RegionBool.difference`, NOT `FaceStroke.difference`: the latter iterates ring by
## ring and silently treats a hole ring as a standalone polygon the moment an intermediate result
## grows one (see features/region_bool.gd's class doc), which overlapping front cutters make routine
## rather than exotic. Polygons are sampled ONCE per picked face and bbox-tested before any Clipper
## call, so a selection whose shapes don't overlap costs N^2 rect tests and nothing else.
##
## The render must not change (.claude/docs/SUBTRACT.md "The render must not change"): every front
## shape cuts SHRUNK by the underlap (`underlapped`), so a trimmed shape keeps a band under it instead
## of abutting it; a result is rebuilt by BoundaryStitch, which keeps the shape's own untouched edges
## exactly and only approximates the (hidden) cut; a shape with a Border or a Stroke, or whose result
## will not rebuild, is left whole and counted (`kept_border`/`kept_stroke`/`kept_complex`).
static func plan_z(doc: AssetDocument, face_ids: Array[int], min_area: float) -> Dictionary:
	var out := {
		"refusal": "", "cutter": -1, "targets": [] as Array[int],
		"min_area": min_area, "faces": [] as Array[Dictionary], "changed": false,
		"flattened": 0, "refit": 0, "outers": 0, "holes": 0, "discarded": 0, "vanished": 0,
		"exact": 0, "kept_border": 0, "kept_stroke": 0, "kept_complex": 0,
	}
	var why := refusal_z(doc, face_ids)
	if not why.is_empty():
		out["refusal"] = why
		return out

	var c := candidates_z(doc, face_ids)
	var ordered: Array[int] = c["ordered"]
	# Whole-document sweeps, hoisted ONCE outside every loop -- CLAUDE.md "whole-document sweeps get a
	# batched form".
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var borders := TopologyOps.borders_by_parent(doc)
	var targets: Array[int] = []
	var is_target: Dictionary[int, bool] = {}
	for fid in (c["targets"] as Array[int]):
		# Replacing a shape re-mints it, and delete_shape takes its Border along -- the outline around
		# human's ears and braid vanished. A Stroke would stroke the new cut edge too. Either way the
		# render would change, which Z promises it will not: such a shape cuts, but is never trimmed.
		if borders.has(fid):
			out["kept_border"] = int(out["kept_border"]) + 1
			continue
		if doc.faces.get_face(fid).has_stroke():
			out["kept_stroke"] = int(out["kept_stroke"]) + 1
			continue
		targets.append(fid)
		is_target[fid] = true
	out["targets"] = targets
	var under := underlap_for(doc)
	# Front-to-back, so "everything already seen" is exactly "everything in front of this face".
	var in_front: Array[Dictionary] = []
	var in_front_boxes: Array[Rect2] = []
	for i in range(ordered.size() - 1, -1, -1):
		var fid: int = ordered[i]
		if is_target.has(fid) and not in_front.is_empty():
			_plan_z_face(doc, fid, in_front, in_front_boxes, cutting, min_area, under, out)
		if _z_cutter(doc, fid, cutting):
			var region := cutter_region(doc, fid, cutting)
			if (region["outer"] as PackedVector2Array).size() >= 3:
				for shrunk in underlapped(region, under):
					in_front.append(RegionBool.with_key(shrunk))  # keyholed once, cut against every shape behind
					in_front_boxes.append(RegionBool.bbox(shrunk["outer"]))

	out["changed"] = not (out["faces"] as Array).is_empty()
	return out


## One Z target: cut by every accumulated front region whose bbox touches it, plus its own existing
## cutting holes (a donut stays a donut, `plan`'s own rule). Appends an entry only when the result
## actually differs from what the face already is.
##
## The target's own holes go in ONCE, as `before`'s own `holes` -- NEVER also appended to `cuts` as
## a second, flat cutter operand. `RegionBool.difference` already keyholes `before` (bridging each
## hole into the subject ring) before the FIRST cut, so by the time a later cut's own bbox reaches
## that area the hole is already gone from every surviving piece; subtracting the same hole ring a
## second time then means clipping against an operand whose boundary exactly RETRACES part of the
## piece's own boundary (that's precisely where the hole was carved from) -- a degenerate coincident-
## edge case Clipper resolves unpredictably, and it can eat far more area than the hole itself (down
## to a leftover sliver on real geometry). Pinned by
## shape_subtract_test.gd::test_z_a_targets_own_hole_is_not_subtracted_twice.
static func _plan_z_face(doc: AssetDocument, fid: int, in_front: Array[Dictionary],
		in_front_boxes: Array[Rect2], cutting: Dictionary, min_area: float, under: float,
		out: Dictionary) -> void:
	var f := doc.faces.get_face(fid)
	var poly := FaceBoundarySampler.face_polygon(doc, f)
	if poly.size() < 3:
		return
	var poly_box := RegionBool.bbox(poly)
	var cuts: Array[Dictionary] = []
	for i in in_front.size():
		if poly_box.intersects(in_front_boxes[i], true):
			cuts.append(in_front[i])
	if cuts.is_empty():
		return  # nothing in front of it overlaps: zero Clipper calls

	var own_holes: Array[PackedVector2Array] = []
	var sources: Array[Dictionary] = [BoundaryStitch.source(doc, f.loop)]
	for hid in (cutting.get(fid, []) as Array):
		var hf := doc.faces.get_face(int(hid))
		if hf != null and hf.loop.size() >= 3:
			own_holes.append(FaceBoundarySampler.face_polygon(doc, hf))
			sources.append(BoundaryStitch.source(doc, hf.loop))

	var before := RegionBool.make(poly, own_holes)
	var pieces := RegionBool.difference([before], cuts)
	if _same_area(pieces, RegionBool.net_area(before)):
		return  # the bboxes overlapped but the geometry did not -- `plan`'s own no-op guard

	var texel := under / Z_UNDERLAP_TEXELS
	var entry := _stitched_entry(pieces, sources, min_area, under * Z_CUT_EPS_FRACTION, texel * texel)
	if not entry.is_empty():
		_commit_stitched(out, fid, entry)
		return
	# A ring that will not rebuild exactly: leave the shape as it is. Refitting it instead (plain
	# Subtract's path) moves edges that show -- maga5.5_grid's 77-hole outline lost 6.5 cells² of
	# visible art that way -- and Z never trades the art for overdraw.
	out["kept_complex"] = int(out["kept_complex"]) + 1


## The underlap for `doc` in cells: Z_UNDERLAP_TEXELS of its own base bake (`sdf_bake_dims` of its
## export frame) -- a quarter cell on a fitted <=32-cell asset, several cells on a huge unfitted one,
## always the same few texels of the finished sprite.
static func underlap_for(doc: AssetDocument) -> float:
	var frame := ExportBounds.compute(doc)
	var dims := GamePreviewRenderer.sdf_bake_dims(frame.size.x, frame.size.y)
	var cell_size: float = dims["cell_size"]
	return Z_UNDERLAP_TEXELS * cell_size


## `region` shrunk by `delta`: its outer ring eroded, its holes grown, the grown holes UNIONED before
## they are cut away. Not `RegionBool.grow(r, -delta)`: that grows each hole on its own, and on a
## line-art outline the grown holes overlap one another -- an overlap of two hole rings is filled
## under the nonzero rule, so the "shrunk" cutter gained area and trimmed art that shows (tried on
## maga5.5_grid, 2026-09-24). A part thinner than 2 * delta vanishes: nothing under a thin line is
## trimmed at all, which is the safe way round.
static func underlapped(region: Dictionary, delta: float) -> Array[Dictionary]:
	if delta <= 0.0:
		return [region] as Array[Dictionary]
	var rings: Array[PackedVector2Array] = []
	for piece in Geometry2D.offset_polygon(RegionBool.positive(region["outer"]), -delta, Geometry2D.JOIN_MITER):
		if piece.size() >= 3:
			rings.append(piece)
	var subjects := RegionBool.classify(rings)
	if subjects.is_empty():
		return subjects
	var grown: Array[Dictionary] = []
	for h: PackedVector2Array in (region["holes"] as Array):
		if h.size() < 3:
			continue
		for piece in Geometry2D.offset_polygon(RegionBool.positive(h), delta, Geometry2D.JOIN_MITER):
			if piece.size() >= 3:
				grown.append(RegionBool.make(piece))
	if grown.is_empty():
		return subjects
	return RegionBool.difference(subjects, RegionBool.union(grown))


## One Z target's result regions rebuilt with BoundaryStitch -- the shape's own untouched boundary kept
## exactly, only the (hidden) cut stretches approximated. Thresholded on the flat net area exactly like
## `_finish_regions`, with Z's hole floor. A ring that will not rebuild but covers no more than
## `drop_area` (one baked texel -- a speck the 0.1 grid collapses) is dropped as invisible; any bigger
## one makes the whole result {} and the caller leaves the shape untrimmed.
static func _stitched_entry(pieces: Array[Dictionary], sources: Array[Dictionary], min_area: float,
		cut_eps: float, drop_area: float) -> Dictionary:
	var outers: Array[SvgSubpath] = []
	var outer_rings: Array[PackedVector2Array] = []
	var holes: Array = []
	var hole_rings: Array = []
	var discarded := 0
	var curved := false
	for region in pieces:
		var outer: PackedVector2Array = region["outer"]
		var kept_holes: Array[PackedVector2Array] = []
		var hole_area := 0.0
		for h: PackedVector2Array in (region["holes"] as Array):
			var ha := absf(TopologyOps.signed_area(h))
			if h.size() >= 3 and ha > Z_MIN_HOLE_AREA:
				kept_holes.append(h)
				hole_area += ha
		if absf(TopologyOps.signed_area(outer)) - hole_area < min_area:
			discarded += 1
			continue
		var osp := _stitch_cw(outer, sources, cut_eps)
		if osp == null:
			if absf(TopologyOps.signed_area(outer)) <= drop_area:
				discarded += 1
				continue
			return {}
		var hsps: Array[SvgSubpath] = []
		var hrings: Array[PackedVector2Array] = []
		for h in kept_holes:
			var hsp := _stitch_cw(h, sources, cut_eps)
			if hsp == null:
				if absf(TopologyOps.signed_area(h)) <= drop_area:
					continue
				return {}
			hsps.append(hsp)
			hrings.append(RingRefit.sample_ring(hsp))
			curved = curved or RingRefit.is_curved(hsp)
		outers.append(osp)
		outer_rings.append(RingRefit.sample_ring(osp))
		holes.append(hsps)
		hole_rings.append(hrings)
		curved = curved or RingRefit.is_curved(osp)
	return {"outers": outers, "outer_rings": outer_rings, "holes": holes, "hole_rings": hole_rings,
		"discarded": discarded, "curved": curved}


## BoundaryStitch.stitch on the 0.1 grid, wound this repo's CW-positive way (`_normalize_ring`'s rule,
## outers and holes alike).
static func _stitch_cw(ring: PackedVector2Array, sources: Array[Dictionary], cut_eps: float) -> SvgSubpath:
	var sp := BoundaryStitch.stitch(ring, sources, 10.0, cut_eps)
	if sp == null:
		return null
	if TopologyOps.signed_area(RingRefit.sample_ring(sp)) < 0.0:
		sp = sp.reversed()
	return sp


## Adds a stitched entry and its roll-up counters -- `_add_entry`'s twin for the exact path. `exact`
## tells `apply` to mint without RingRefit's straightness tolerance: a source curve that merely LOOKS
## straight must come back as the curve it was.
static func _commit_stitched(out: Dictionary, fid: int, entry: Dictionary) -> void:
	entry["fid"] = fid
	entry["exact"] = true
	entry["vanished"] = (entry["outers"] as Array).is_empty()
	out["discarded"] = int(out["discarded"]) + int(entry["discarded"])
	if bool(entry["vanished"]):
		out["vanished"] = int(out["vanished"]) + 1
	out["outers"] = int(out["outers"]) + (entry["outers"] as Array).size()
	for h in (entry["holes"] as Array):
		out["holes"] = int(out["holes"]) + (h as Array).size()
	if bool(entry["curved"]):
		out["refit"] = int(out["refit"]) + 1
	out["exact"] = int(out["exact"]) + 1
	(out["faces"] as Array).append(entry)


## True when `pieces` still covers exactly `area` -- i.e. nothing was actually removed. Area rather
## than a ring compare: Clipper renumbers and re-orients its output even when it changes nothing.
static func _same_area(pieces: Array[Dictionary], area: float) -> bool:
	if pieces.size() != 1:
		return false
	return absf(RegionBool.net_area(pieces[0]) - area) <= AREA_EPS


static func _has_curved_boundary(doc: AssetDocument, f: FaceData) -> bool:
	var n := f.loop.size()
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var eid := doc.edges.find_between(va, vb)
		if eid == -1:
			continue
		var e := doc.edges.get_edge(eid)
		if e != null and e.is_curved():
			return true
	return false


static func _bbox(ring: PackedVector2Array) -> Rect2:
	if ring.is_empty():
		return Rect2()
	var r := Rect2(ring[0], Vector2.ZERO)
	for p in ring:
		r = r.expand(p)
	return r


## `pieces` (raw Geometry2D.clip_polygons output) split into outer rings and the holes inside them.
## Goes through SvgFlatten.split_outers_and_holes -- NEVER a fourth copy of ring classification, the
## rule .claude/docs/STROKES.md states for FaceStroke.resolve -- plus one local repair pass for that
## function's documented all-clockwise escape branch (features/svg_flatten.gd:425-430).
##
## Why the repair can be proved unnecessary and is kept anyway: is_polygon_clockwise(p) is true
## exactly when TopologyOps.signed_area(p) < 0 (the two shoelaces differ by a constant factor), and
## Clipper2 re-orients its OWN output -- outers positive, holes negative -- rather than preserving
## input orientation. So a difference that returns anything returns at least one positive-area ring,
## which split_outers_and_holes reads as an outer, and the escape branch never fires. That branch
## exists for offset_polygon, which DOES preserve input orientation (which is why FaceStroke.resolve
## needs it and this does not). The repair costs O(outers^2) point-in-polygon on a list that is
## almost always 1-3 long, and it is the difference between "a fully enclosed cutter becomes a real
## hole" and "it silently becomes a second face stacked on top". Pinned by
## shape_subtract_test.gd::test_enclosed_cutter_becomes_a_hole.
static func _classify(pieces: Array[PackedVector2Array]) -> Dictionary:
	var cls := SvgFlatten.split_outers_and_holes(pieces)
	var outers: Array[PackedVector2Array] = cls["outers"]
	var holes: Array = cls["holes"]
	if outers.size() >= 2:
		var all_empty := true
		for h in holes:
			if not (h as Array).is_empty():
				all_empty = false
				break
		if all_empty:
			_repair_enclosed_outers(outers, holes)
	return {"outers": outers, "holes": holes}


static func _repair_enclosed_outers(outers: Array[PackedVector2Array], holes: Array) -> void:
	var n := outers.size()
	var reassigned: Dictionary[int, bool] = {}
	for i in n:
		if reassigned.has(i) or outers[i].is_empty():
			continue
		var best_j := -1
		var best_area := INF
		for j in n:
			if i == j or reassigned.has(j):
				continue
			if Geometry2D.is_point_in_polygon(outers[i][0], outers[j]):
				var area := absf(TopologyOps.signed_area(outers[j]))
				if area < best_area and area > absf(TopologyOps.signed_area(outers[i])):
					best_area = area
					best_j = j
		if best_j != -1:
			(holes[best_j] as Array).append(outers[i])
			reassigned[i] = true
	if reassigned.is_empty():
		return
	var new_outers: Array[PackedVector2Array] = []
	var new_holes: Array = []
	for i in n:
		if reassigned.has(i):
			continue
		new_outers.append(outers[i])
		new_holes.append(holes[i])
	outers.clear()
	outers.append_array(new_outers)
	holes.clear()
	holes.append_array(new_holes)


## Normalizes winding (CW-positive, outers AND holes alike -- a hole face's stored loop is
## CW-positive like every other grid face), snaps to the decimal grid, dedupes, drops anything under
## threshold, and THEN refits what survives back to curves.
##
## Order matters and is the one thing not to shuffle: normalize -> threshold -> refit. Snapping can
## shrink a ring below the floor, so thresholding pre-snap would mint a shape whose real area is
## under the user's limit; and thresholding on the FLAT ring keeps the slider's meaning independent
## of whether a fit happened to succeed, with RingRefit's own area-drift gate bounding how far the
## fit can move it afterwards.
##
## Returns {"outers": Array[SvgSubpath], "outer_rings": Array[PackedVector2Array], "holes": Array,
## "hole_rings": Array}, all index-parallel; `plan_out`'s discarded/refit/flattened counters are
## updated in place.
static func _finish_regions(cls: Dictionary, min_area: float, curved_in: bool,
		plan_out: Dictionary) -> Dictionary:
	var raw_outers: Array[PackedVector2Array] = cls["outers"]
	var raw_holes: Array = cls["holes"]
	var outers: Array[SvgSubpath] = []
	var outer_rings: Array[PackedVector2Array] = []
	var holes: Array = []
	var hole_rings: Array = []
	var any_curve := false
	for i in raw_outers.size():
		var outer_norm := _normalize_simple(raw_outers[i])
		var outer: PackedVector2Array = outer_norm["ring"]
		if outer.size() < 3:
			continue
		var region_holes: Array[PackedVector2Array] = []
		var hole_grids: Array[float] = []
		var hole_area := 0.0
		for raw_hole in (raw_holes[i] as Array):
			var hole_norm := _normalize_simple(raw_hole)
			var hole: PackedVector2Array = hole_norm["ring"]
			if hole.size() < 3:
				continue
			var ha := absf(TopologyOps.signed_area(hole))
			if ha <= MIN_HOLE_AREA:
				continue
			region_holes.append(hole)
			hole_grids.append(float(hole_norm["per_cell"]))
			hole_area += ha
		var net_area := absf(TopologyOps.signed_area(outer)) - hole_area
		if net_area < min_area:
			plan_out["discarded"] = int(plan_out["discarded"]) + 1
			continue
		var outer_path := _refit(outer, float(outer_norm["per_cell"]))
		var hole_paths: Array[SvgSubpath] = []
		var sampled_holes: Array[PackedVector2Array] = []
		for h in region_holes.size():
			var hp := _refit(region_holes[h], hole_grids[h])
			hole_paths.append(hp)
			sampled_holes.append(RingRefit.sample_ring(hp))
		outers.append(outer_path)
		outer_rings.append(RingRefit.sample_ring(outer_path))
		holes.append(hole_paths)
		hole_rings.append(sampled_holes)
		if RingRefit.is_curved(outer_path):
			any_curve = true
		else:
			for hp in hole_paths:
				if RingRefit.is_curved(hp):
					any_curve = true
					break
	if not outers.is_empty():
		if any_curve:
			plan_out["refit"] = int(plan_out["refit"]) + 1
		elif curved_in:
			# The face WAS bowed and came back straight -- the fit was refused or drifted, which is
			# the only remaining way a curve is lost. The panel warns about exactly this count.
			plan_out["flattened"] = int(plan_out["flattened"]) + 1
	return {"outers": outers, "outer_rings": outer_rings, "holes": holes, "hole_rings": hole_rings}


## One normalized ring -> the mint-ready subpath: refit to the fewest cubics within tolerance, then
## snapped back onto `per_cell`'s vertex grid (the 0.1 grid by default; see `_normalize_simple` for
## the finer fallback) with the rounding absorbed into the handles. Falls back to the flat ring
## whenever the fit is refused (degenerate, or drifted past RingRefit's area gate), so this never
## returns null and the caller never branches on "did it curve".
##
## A fit must also come back SIMPLE (`RingRefit.is_simple_ring` on its own sample) or it is not
## taken. Real bug, 2026-09-19: across a thin neck -- a hood's arch, where the inner and outer rims
## run a fraction of a cell apart -- BezierFit's cubics stay within tolerance of the flat ring yet
## overshoot across the neighbouring rim, and the minted loop self-intersected. Nothing downstream
## tolerates that: the canvas's ear-clipping fill failed outright (the whole shape "lost its
## colour", flickering back only at the zoom levels whose curve sampling happened to dodge the
## crossing), and a Stroke/pick/hole bridge would all inherit it. A tighter tolerance usually keeps
## the curve and clears the neck; when neither does, `RingRefit.untangle` straightens ONLY the
## segments taking part in a crossing (that hood's main body crossed at every tolerance -- flattening
## all of it would have traded ~165 curved anchors for ~350 straight ones); the flat ring -- simple
## by construction, `_normalize_simple` made sure -- is the last resort, counted in `flattened` like
## any other lost curve.
static func _refit(ring: PackedVector2Array, per_cell: float = 10.0) -> SvgSubpath:
	var first_fit: SvgSubpath = null
	for tol: float in [RingRefit.DEFAULT_TOL, RingRefit.DEFAULT_TOL * TIGHT_FIT_FRACTION]:
		var fitted := RingRefit.fit_ring(ring, tol)
		if fitted == null:
			continue
		if first_fit == null:
			first_fit = fitted
		var sp := _snap_fit(fitted, per_cell)
		if sp != null and RingRefit.is_simple_ring(RingRefit.sample_ring(sp)):
			return sp
	if first_fit != null:
		var untangled := _snap_fit(RingRefit.untangle(first_fit, ring), per_cell)
		if untangled != null and RingRefit.is_simple_ring(RingRefit.sample_ring(untangled)):
			return untangled
	return RingRefit.straight_subpath(ring)


## `sp`'s anchors onto `per_cell`'s grid (`per_cell <= 0`: left exactly where the fit put them).
static func _snap_fit(sp: SvgSubpath, per_cell: float) -> SvgSubpath:
	if sp == null:
		return null
	return RingRefit.snap_anchors(sp, per_cell) if per_cell > 0.0 else sp


## `raw` normalized (`_normalize_ring`) onto the coarsest vertex grid that keeps it SIMPLE:
## {"ring": PackedVector2Array, "per_cell": float}. The 0.1 grid first -- every ordinary result
## stays byte-identical -- then 0.01 (LayerBorder's own resolution), then unsnapped, since Clipper's
## own output is simple. Snapping moves every point up to half a grid step, so a neck narrower than
## one step (real case: two slivers of a trimmed hood backing, 2026-09-19) collapses into crossing
## or overlapping edges on the 0.1 grid. A ring too degenerate to survive the 0.1 snap at all
## (fewer than 3 points) is returned as-is -- that is a sliver `_finish_regions` drops, not one to
## rescue at a finer grid. Every Subtract vertex is already off the INTEGER grid, so the finer
## fallback changes nothing about which vertices EditTool treats as locked.
static func _normalize_simple(raw: PackedVector2Array) -> Dictionary:
	var ring := _normalize_ring(raw, DEDUPE_EPS)
	if ring.size() < 3 or RingRefit.is_simple_ring(ring):
		return {"ring": ring, "per_cell": 10.0}
	var fine := _normalize_ring(raw, DEDUPE_EPS * 0.1, FINE_PER_CELL)
	if fine.size() >= 3 and RingRefit.is_simple_ring(fine):
		return {"ring": fine, "per_cell": FINE_PER_CELL}
	return {"ring": _normalize_ring(raw, RAW_DEDUPE_EPS, 0.0), "per_cell": 0.0}


## Snap every point to 1/`per_cell` of a cell (snap_decimal at the default 10.0; `per_cell <= 0`
## skips snapping entirely), then drop consecutive (and wrap-around) near-duplicates at `eps` --
## RingRefit.drop_near_duplicates' shape at a grid-appropriate tolerance -- then normalize winding to
## this repo's CW-positive convention (TopologyOps.signed_area > 0).
static func _normalize_ring(ring: PackedVector2Array, eps: float,
		per_cell: float = 10.0) -> PackedVector2Array:
	var snapped := PackedVector2Array()
	for p in ring:
		snapped.append(RingRefit.snap_point(p, per_cell) if per_cell > 0.0 else p)
	var deduped := RingRefit.drop_near_duplicates(snapped, eps)
	if deduped.size() < 3:
		return deduped
	if absf(TopologyOps.signed_area(deduped)) <= 0.0:
		return PackedVector2Array()
	if TopologyOps.signed_area(deduped) < 0.0:
		deduped.reverse()
	return deduped


## Commits `p` (a plan from `plan`, ideally re-derived by the caller immediately beforehand -- see
## editor_shell._on_subtract_apply_requested, since a slider drag can beat the panel's debounce).
## Re-validates every face id before minting anything, so a stale plan is a clean no-op rather than a
## partial mutation (SvgWeld.apply's "reject the whole group rather than partially mutate" rule).
## Returns {"faces": Array[int] (new OUTER face ids, mint order), "holes": Array[int],
## "removed": Array[int] (deleted originals), "vanished": int}.
static func apply(doc: AssetDocument, p: Dictionary) -> Dictionary:
	var empty := {"faces": [] as Array[int], "holes": [] as Array[int], "removed": [] as Array[int], "vanished": 0}
	if not String(p.get("refusal", "")).is_empty():
		return empty
	var entries: Array = p.get("faces", [])
	if entries.is_empty():
		return empty

	# Reject the whole plan rather than partially mutate -- SvgWeld.apply's rule.
	for entry in entries:
		var f := doc.faces.get_face(int(entry["fid"]))
		if f == null:
			return empty

	var new_faces: Array[int] = []
	var new_holes: Array[int] = []
	var removed: Array[int] = []
	var vanished := 0

	for entry in entries:
		var fid: int = entry["fid"]
		var f := doc.faces.get_face(fid)
		var layer := f.layer
		var fill := f.fill
		var gradient: FaceGradient = f.gradient
		var pattern_recipe := f.pattern_recipe
		var tint_target := f.tint_target
		var hidden := f.hidden
		var stroke_width := f.stroke_width
		var stroke_color := f.stroke_color
		var stroke_align := f.stroke_align
		var stroke_join := f.stroke_join

		var outers: Array[SvgSubpath] = entry["outers"]
		var holes: Array = entry["holes"]
		var eps := EXACT_STRAIGHT_EPS if bool(entry.get("exact", false)) else RingRefit.STRAIGHT_EPS
		for i in outers.size():
			var nfid := _mint_face(doc, outers[i], layer, fill, eps)
			if nfid == -1:
				continue
			if gradient != null:
				doc.faces.set_gradient(nfid, gradient.clone())
			if stroke_width > 0.0:
				doc.faces.set_stroke(nfid, stroke_width, stroke_color, stroke_align, stroke_join)
			var nf := doc.faces.get_face(nfid)
			nf.pattern_recipe = pattern_recipe
			nf.tint_target = tint_target
			nf.hidden = hidden
			doc.faces.place_behind(nfid, fid)
			new_faces.append(nfid)
			for hole_path: SvgSubpath in (holes[i] as Array):
				var hid := _mint_face(doc, hole_path, layer, Color(fill.r, fill.g, fill.b, 0.0), eps)
				if hid == -1:
					continue
				var hf := doc.faces.get_face(hid)
				hf.hole_of = nfid
				hf.name = "hole"
				new_holes.append(hid)

		if outers.is_empty():
			vanished += 1
		removed.append(fid)

	# Delete every original LAST -- its Border/Holes/unshared boundary edges ride along, and nothing
	# above ever reads a half-deleted face.
	for fid in removed:
		TopologyOps.delete_shape(doc, fid)

	return {"faces": new_faces, "holes": new_holes, "removed": removed, "vanished": vanished}


## Mints one fresh face from a mint-ready subpath -- fresh vertices (never a doomed original's id),
## one edge per side carrying the fitted CUBIC handles, then the face itself. The hull_faces mint
## sequence (features/topology_ops.gd:2682) with RingRefit.mint_loop standing in for its own
## vertex/edge loop, which is what puts the curve back.
static func _mint_face(doc: AssetDocument, sp: SvgSubpath, layer: int, fill: Color,
		straight_eps: float = RingRefit.STRAIGHT_EPS) -> int:
	var loop := RingRefit.mint_loop(doc, sp, layer, straight_eps)
	if loop.size() < 3:
		return -1
	return doc.faces.add(loop, layer, fill)
