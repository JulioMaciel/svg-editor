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
## FLUSH AND EXACT (both modes, `_plan_exact`): a trimmed shape and the shape that cut it share NO
## area, and meet along the cutter's own curve. Clipper has no curves, so the cut runs on
## FaceBoundarySampler's sampled rings -- but every result ring is rebuilt by BoundaryStitch from the
## SOURCE shapes' own sides (the target's untouched edges, and along the cut the cutter's edges),
## split exactly where one hands over to the other. Every shape left standing (the cutter itself, a
## shape kept whole) is split at those same junctions in `apply()` (`splits`, via
## TopologyOps.split_edge_exact) -- the same sub-curves, computed by the same call, so both sides of
## every seam sample identically on the canvas and in the bake, and nothing can show through. A
## junction is a new vertex on the cutter too; the curve through it is the same curve.
##
## Every result region is a brand-new face with FRESHLY MINTED vertices (never a doomed original's
## id, the rule hull_faces/split_face/add_border/add_hole all share); the source donates
## fill/gradient(cloned)/stroke/pattern/tint_target/hidden/layer/z-slot but NOT name/side
## tags/use_parent_name (the parent-name-pattern collision, see CLAUDE.md), and is deleted via
## TopologyOps.delete_shape LAST so its own Border and Holes ride along.
##
## A cutter fully enclosed in a target face becomes a real Hole (`hole_of`, transparent fill so
## TopologyOps.cutting_holes_by_parent counts it) -- reusing HOLES.md's machinery rather than
## inventing an even-odd face. A target's own EXISTING cutting holes stay holes (they are its own
## region's holes, rebuilt from their own loops); a recolored (non-cutting) hole is left alone. The
## CUTTER's own cutting holes are cut out of the cut area, so a donut cutter leaves the donut's middle
## behind instead of cutting through it.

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
## Hard degeneracy floor for a HOLE ring, NOT the user slider.
const MIN_HOLE_AREA := 0.01
## Consecutive-duplicate strip tolerance after snap_decimal -- half a decimal cell, so two corners
## that snapped onto the same 0.1 point collapse and nothing real does. RingRefit.drop_near_duplicates'
## own idiom at a grid-appropriate tolerance. (The refit fallback only.)
const DEDUPE_EPS := 0.05
## Net-area equality tolerance for the no-op guard, cells^2 -- RegionBool.AREA_EPS' own scale.
const AREA_EPS := 1e-6
## `_normalize_simple`'s finer fallback grid, steps per cell -- LayerBorder's own 0.01 resolution.
const FINE_PER_CELL := 100.0
## `_normalize_simple`'s unsnapped last resort dedupe tolerance -- only exact/near-exact repeats.
const RAW_DEDUPE_EPS := 1e-4
## `_refit`'s second attempt runs at this fraction of RingRefit.DEFAULT_TOL -- tight enough to stop
## a cubic overshooting across a thin neck, still loose enough to keep the curve.
const TIGHT_FIT_FRACTION := 0.25
## Z mode's own area-slider default: the floor. Every region Z keeps is VISIBLE by construction (it is
## what nothing in front covers), so dropping one changes the art; at the old 0.1 cells² default a
## trim of a fitted 19x31-cell asset dropped 76 visible slivers of up to ~6 texels² each.
const Z_DEFAULT_AREA := MIN_AREA
## Z's hole floor: a hole is either the shape's own cutout (visible -- dropping it ADDS fill) or a
## front shape enclosed by it (hidden), so only a degenerate ring is dropped.
const Z_MIN_HOLE_AREA := 1e-4
## The largest ring (cells²) an unrebuildable result may drop as a speck -- see `_plan_exact`.
const SPECK_MAX_AREA := 0.01
## `apply`'s straightness tolerance for a stitched (exact) entry: only a side whose handles are
## genuinely zero -- an original straight side, a straight piece of one -- is stored STRAIGHT.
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
## master/instance nor inside a Component layer tree, not on a locked layer. hull_candidate_faces'
## refusal set plus the lock and tree checks, for the same reason: each is either derived/seeded from
## another face or addressed by id from somewhere else, so replacing it directly would desync it.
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
	if ComponentOps.in_component_tree(doc, f.layer):
		return false
	return true


## True when `fid` survives Apply and may still gain junction vertices on its own sides
## (`TopologyOps.split_edge_exact`) -- everything `_is_target` protects except a hole or a compound
## member, whose sides can take a vertex without anything re-deriving them. A face WITH a Border
## is refused too: `resync_borders` tracks its parent index for index and freezes on a loop-size
## change. A refused face still cuts; its seams then match only to curve-sampling precision.
static func _splittable(doc: AssetDocument, fid: int, borders: Dictionary) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return false
	if f.border_of != -1 or borders.has(fid) or f.component_master or f.instance_of != -1:
		return false
	if doc.layers.is_locked(f.layer) or ComponentOps.in_component_tree(doc, f.layer):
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


static func _empty_plan(min_area: float) -> Dictionary:
	return {
		"refusal": "", "cutter": -1, "targets": [] as Array[int],
		"min_area": min_area, "faces": [] as Array[Dictionary], "changed": false,
		"flattened": 0, "refit": 0, "outers": 0, "holes": 0, "discarded": 0, "vanished": 0,
		"exact": 0, "kept_border": 0, "kept_stroke": 0, "kept_complex": 0,
		"splits": [] as Array[Dictionary],
	}


## PURE -- never mutates `doc`, pushes no history. Drives the live preview AND Apply.
##
## Returns {"refusal": String, "cutter": int, "targets": Array[int], "min_area": float,
## "faces": Array[Dictionary], "changed": bool, "flattened": int, "refit": int, "outers": int,
## "holes": int, "discarded": int, "vanished": int, "exact": int, "splits": Array[Dictionary], ...}.
## Each faces[i] is {"fid": int, "outers": Array[SvgSubpath], "outer_rings":
## Array[PackedVector2Array], "holes": Array (Array[SvgSubpath] per outer), "hole_rings": Array,
## "curved": bool, "vanished": bool, "exact": bool} -- subpaths CW-normalized and thresholded, and
## every *_rings entry sampled FROM its own subpath so the preview and the commit cannot describe
## different geometry. Each splits[i] is {"fid", "va", "vb", "points", "curves"} -- a surviving
## face's side split at the new junctions (see `apply`).
##
## A face the cutter does not touch NEVER enters "faces" -- that alone is the no-op guard, and it is
## what keeps a curved target face the cutter misses from being pointlessly re-minted or stripped of
## its Border.
static func plan(doc: AssetDocument, face_ids: Array[int], min_area: float) -> Dictionary:
	var out := _empty_plan(min_area)
	var why := refusal(doc, face_ids)
	if not why.is_empty():
		out["refusal"] = why
		return out

	var c := candidates(doc, face_ids)
	var cutter: int = c["cutter"]
	var targets: Array[int] = c["targets"]
	out["cutter"] = cutter
	out["targets"] = targets

	# Whole-document sweeps, hoisted ONCE outside every loop -- CLAUDE.md "whole-document sweeps get
	# a batched form".
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var cut := RegionBool.with_key(cutter_region(doc, cutter, cutting))
	var jobs: Array[Dictionary] = []
	for fid in targets:
		jobs.append({"fid": fid, "cutters": [cutter] as Array[int], "cuts": [cut] as Array[Dictionary]})
	_plan_exact(doc, jobs, cutting, min_area, MIN_HOLE_AREA, false, out)
	out["changed"] = not (out["faces"] as Array).is_empty()
	return out


## One target's classified regions -> a `faces[]` entry plus every roll-up counter -- the refit
## fallback of plain Subtract, for a result the exact rebuild could not describe.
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
# was visible is removed, nothing hidden is kept), the overdraw underneath it is not.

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
## target loses the area every SELECTED shape in front of it covers -- flush, see `_plan_exact`. The
## front-most shape is cut by nothing and so never enters `faces` at all -- the same "an untouched
## face is absent from the plan" no-op guard `plan` has. A shape with a Border or a Stroke cuts but is
## never trimmed (`kept_border`/`kept_stroke`): replacing it would drop the Border, or stroke the new
## seam -- either way the render would change.
static func plan_z(doc: AssetDocument, face_ids: Array[int], min_area: float) -> Dictionary:
	var out := _empty_plan(min_area)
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
	# Front-to-back, so "everything already seen" is exactly "everything in front of this face".
	var jobs: Array[Dictionary] = []
	var front_fids: Array[int] = []
	var front_cuts: Array[Dictionary] = []
	for i in range(ordered.size() - 1, -1, -1):
		var fid: int = ordered[i]
		if is_target.has(fid) and not front_cuts.is_empty():
			jobs.append({"fid": fid, "cutters": front_fids.duplicate(), "cuts": front_cuts.duplicate()})
		if _z_cutter(doc, fid, cutting):
			var region := cutter_region(doc, fid, cutting)
			if (region["outer"] as PackedVector2Array).size() >= 3:
				front_fids.append(fid)
				front_cuts.append(RegionBool.with_key(region))  # keyholed once, cut against every shape behind
	_plan_exact(doc, jobs, cutting, min_area, Z_MIN_HOLE_AREA, true, out)
	out["changed"] = not (out["faces"] as Array).is_empty()
	return out


## The one baked texel of `doc`, in cells -- its base bake's cell size (`sdf_bake_dims` of its export
## frame). A ring the stitch cannot rebuild that covers no more than one texel² is a speck and is
## dropped as invisible.
static func texel_for(doc: AssetDocument) -> float:
	var frame := ExportBounds.compute(doc)
	var dims := GamePreviewRenderer.sdf_bake_dims(frame.size.x, frame.size.y)
	var cell_size: float = dims["cell_size"]
	return cell_size


## The exact planner both modes share. Each job is {"fid": target, "cutters": Array[int] (the faces
## whose regions are in `cuts`), "cuts": Array[Dictionary] (RegionBool regions, keyed)}.
##
## Three passes. (1) Every face a result can run along -- each target and its cutting holes, each
## cutter and its cutting holes -- is sampled ONCE into a BoundaryStitch source. (2) Each target is cut
## by the UNSHRUNK cut regions whose bbox touches it (flush -- nothing of it is left under a cutter),
## and every result ring is traced onto the sources, which registers every junction. (3) Only once
## every ring is traced -- a junction any ring registers splits every side it lies on -- is each trace
## built into a subpath, and every surviving source face's split sides are listed in `splits`.
##
## A target whose result will not rebuild exactly (a ring following no source, or one that does not
## come back simple) is, in Z mode, left whole (`kept_complex`: Z never trades visible art for
## overdraw), and in plain mode falls back to the refit (`_finish_regions`, counted in `flattened`
## when a curve is lost there). A ring that will not rebuild but covers no more than one baked texel
## is dropped as a speck.
static func _plan_exact(doc: AssetDocument, jobs: Array[Dictionary], cutting: Dictionary,
		min_area: float, hole_floor: float, z: bool, out: Dictionary) -> void:
	if jobs.is_empty():
		return
	var st := BoundaryStitch.Stitcher.new(_sources_for(doc, jobs, cutting))
	# A speck is at most one baked texel -- and never more than SPECK_MAX_AREA cells²: on an unfitted
	# asset hundreds of cells wide a texel is several cells, and dropping that shows on the canvas.
	var texel := texel_for(doc)
	var drop := minf(texel * texel, SPECK_MAX_AREA)
	var traced: Array[Dictionary] = []
	for job in jobs:
		var fid: int = job["fid"]
		var own := _loop_sources(st, fid, cutting)
		var poly: PackedVector2Array = st.sources[int(own[0])]["samples"]
		var own_holes: Array[PackedVector2Array] = []
		for k in range(1, own.size()):
			own_holes.append(st.sources[int(own[k])]["samples"])
		var box := RegionBool.bbox(poly)
		var cuts: Array[Dictionary] = []
		var allowed: Dictionary[int, bool] = {}
		for s in own:
			allowed[s] = true
		var cutters: Array[int] = job["cutters"]
		var job_cuts: Array[Dictionary] = job["cuts"]
		for i in job_cuts.size():
			if not box.intersects(job_cuts[i]["box"] as Rect2, true):
				continue
			cuts.append(job_cuts[i])
			for s in _loop_sources(st, cutters[i], cutting):
				allowed[s] = true
		if cuts.is_empty():
			continue  # nothing it is cut by overlaps it: zero Clipper calls
		var before := RegionBool.make(poly, own_holes)
		var pieces := RegionBool.difference([before], cuts)
		if _same_area(pieces, RegionBool.net_area(before)):
			continue  # the bboxes overlapped but the geometry did not
		var rec := _trace_job(st, pieces, allowed, min_area, hole_floor, drop)
		if not bool(rec["ok"]) and pieces.size() > 1:
			# Two result regions can come back sharing an edge -- a keyhole bridge Clipper split the
			# region along instead of cancelling -- and that edge lies on no source. Merged, it is gone.
			pieces = RegionBool.union(pieces)
			rec = _trace_job(st, pieces, allowed, min_area, hole_floor, drop)
		rec["fid"] = fid
		rec["pieces"] = pieces
		var own_set: Dictionary = {}
		for s in own:
			own_set[s] = true
		rec["own"] = own_set
		traced.append(rec)
	for rec in traced:
		var fid: int = rec["fid"]
		var entry: Dictionary = {} if not bool(rec["ok"]) else _build_entry(st, rec, drop)
		if not entry.is_empty():
			_commit_stitched(out, fid, entry)
			continue
		if z:
			out["kept_complex"] = int(out["kept_complex"]) + 1
			continue
		_add_entry(out, fid, _regions_as_rings(rec["pieces"]), min_area,
			_has_curved_boundary(doc, doc.faces.get_face(fid)))
	out["splits"] = _splits(doc, st, out, cutting)


## Every face whose boundary a job's result can run along, sampled once: each target and each of its
## cutters, each with its own cutting holes.
static func _sources_for(doc: AssetDocument, jobs: Array[Dictionary], cutting: Dictionary) -> Array[Dictionary]:
	var seen: Dictionary[int, bool] = {}
	var order: Array[int] = []
	for job in jobs:
		var fids: Array[int] = [int(job["fid"])]
		fids.append_array(job["cutters"] as Array[int])
		for fid in fids:
			var family: Array[int] = [fid]
			for hid in (cutting.get(fid, []) as Array):
				family.append(int(hid))
			for f in family:
				if not seen.has(f):
					seen[f] = true
					order.append(f)
	var out: Array[Dictionary] = []
	for fid in order:
		var f := doc.faces.get_face(fid)
		if f != null and f.loop.size() >= 3:
			out.append(BoundaryStitch.source(doc, f.loop, fid))
	return out


## Source indices of face `fid` and its own cutting holes, the face itself first.
static func _loop_sources(st: BoundaryStitch.Stitcher, fid: int, cutting: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	var s := st.index_of(fid)
	if s != -1:
		out.append(s)
	for hid in (cutting.get(fid, []) as Array):
		var h := st.index_of(int(hid))
		if h != -1:
			out.append(h)
	return out


## One job's result regions traced onto the sources: {"ok": bool, "regions": [{"outer": trace,
## "outer_area": float, "holes": [trace], "hole_areas": [float]}], "discarded": int}. Thresholded on
## the flat NET area exactly like `_finish_regions` (the slider), with `hole_floor` as the degeneracy
## floor for holes.
static func _trace_job(st: BoundaryStitch.Stitcher, pieces: Array[Dictionary], allowed: Dictionary[int, bool],
		min_area: float, hole_floor: float, drop: float) -> Dictionary:
	var regions: Array[Dictionary] = []
	var discarded := 0
	for region in pieces:
		var outer: PackedVector2Array = region["outer"]
		var kept: Array[PackedVector2Array] = []
		var hole_area := 0.0
		for h: PackedVector2Array in (region["holes"] as Array):
			var ha := absf(TopologyOps.signed_area(h))
			if h.size() >= 3 and ha > hole_floor:
				kept.append(h)
				hole_area += ha
		var outer_area := absf(TopologyOps.signed_area(outer))
		if outer_area - hole_area < min_area:
			discarded += 1
			continue
		var otr := st.trace(outer, allowed)
		if otr.is_empty():
			if outer_area <= drop:
				discarded += 1
				continue
			return {"ok": false, "regions": regions, "discarded": discarded}
		var htrs: Array[Dictionary] = []
		var hareas := PackedFloat64Array()
		for h in kept:
			var htr := st.trace(h, allowed)
			if htr.is_empty():
				if absf(TopologyOps.signed_area(h)) <= drop:
					continue
				return {"ok": false, "regions": regions, "discarded": discarded}
			htrs.append(htr)
			hareas.append(absf(TopologyOps.signed_area(h)))
		regions.append({"outer": otr, "outer_area": outer_area, "holes": htrs, "hole_areas": hareas})
	return {"ok": true, "regions": regions, "discarded": discarded}


## One traced job built into a `faces[]` entry, or {} when a ring bigger than `drop` does not come
## back simple.
static func _build_entry(st: BoundaryStitch.Stitcher, rec: Dictionary, drop: float) -> Dictionary:
	var outers: Array[SvgSubpath] = []
	var outer_rings: Array[PackedVector2Array] = []
	var holes: Array = []
	var hole_rings: Array = []
	var discarded: int = rec["discarded"]
	var curved := false
	for reg: Dictionary in (rec["regions"] as Array[Dictionary]):
		var osp := _cw(st.build(reg["outer"], rec.get("own", {})))
		if osp == null:
			if float(reg["outer_area"]) <= drop:
				discarded += 1
				continue
			return {}
		var hsps: Array[SvgSubpath] = []
		var hrings: Array[PackedVector2Array] = []
		var htrs: Array[Dictionary] = reg["holes"]
		var hareas: PackedFloat64Array = reg["hole_areas"]
		for k in htrs.size():
			var hsp := _cw(st.build(htrs[k], rec.get("own", {})))
			if hsp == null:
				if hareas[k] <= drop:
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


## `sp` wound this repo's CW-positive way (`_normalize_ring`'s rule, outers and holes alike).
static func _cw(sp: SvgSubpath) -> SvgSubpath:
	if sp == null:
		return null
	if TopologyOps.signed_area(RingRefit.sample_ring(sp)) < 0.0:
		return sp.reversed()
	return sp


## Every surviving face's sides split at the junctions registered on them -- the faces that cut
## (and any shape kept whole) gain the vertices the trimmed shapes' seams end on. A face `apply`
## deletes (a replaced target, or one of its own cutting holes) is skipped, and so is one that must
## not gain vertices (`_splittable`).
static func _splits(doc: AssetDocument, st: BoundaryStitch.Stitcher, out: Dictionary,
		cutting: Dictionary) -> Array[Dictionary]:
	var doomed: Dictionary[int, bool] = {}
	for entry in (out["faces"] as Array):
		var fid: int = entry["fid"]
		doomed[fid] = true
		for hid in (cutting.get(fid, []) as Array):
			doomed[int(hid)] = true
	var borders := TopologyOps.borders_by_parent(doc)
	var splits: Array[Dictionary] = []
	for s in st.sources.size():
		var fid := int(st.sources[s]["fid"])
		if doomed.has(fid) or not _splittable(doc, fid, borders):
			continue
		var loop: PackedInt32Array = st.sources[s]["loop"]
		var n := loop.size()
		for side in st.split_sides(s):
			var sp := st.side_split(s, side)
			splits.append({"fid": fid, "va": int(loop[side]), "vb": int(loop[(side + 1) % n]),
				"points": sp["points"], "curves": sp["curves"]})
	return splits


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


## RegionBool regions as `_finish_regions`' {"outers", "holes"} input.
static func _regions_as_rings(pieces: Array[Dictionary]) -> Dictionary:
	var outers: Array[PackedVector2Array] = []
	var holes: Array = []
	for r in pieces:
		outers.append(r["outer"])
		var hs: Array[PackedVector2Array] = []
		for h: PackedVector2Array in (r["holes"] as Array):
			hs.append(h)
		holes.append(hs)
	return {"outers": outers, "holes": holes}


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


# --- the refit fallback (plain Subtract, when the exact rebuild cannot describe a result) ----------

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
## overshoot across the neighbouring rim, and the minted loop self-intersected. A tighter tolerance
## usually keeps the curve and clears the neck; when neither does, `RingRefit.untangle` straightens
## ONLY the segments taking part in a crossing; the flat ring -- simple by construction,
## `_normalize_simple` made sure -- is the last resort, counted in `flattened` like any other lost
## curve.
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
## {"ring": PackedVector2Array, "per_cell": float}. The 0.1 grid first, then 0.01 (LayerBorder's own
## resolution), then unsnapped, since Clipper's own output is simple. Snapping moves every point up to
## half a grid step, so a neck narrower than one step collapses into crossing or overlapping edges on
## the 0.1 grid. A ring too degenerate to survive the 0.1 snap at all (fewer than 3 points) is
## returned as-is -- that is a sliver `_finish_regions` drops, not one to rescue at a finer grid.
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


# --- apply -----------------------------------------------------------------------------------------

## Commits `p` (a plan from `plan`/`plan_z`, ideally re-derived by the caller immediately beforehand --
## see editor_shell._on_subtract_apply_requested, since a slider drag can beat the panel's debounce).
## Re-validates every face id and every split side before touching anything, so a stale plan is a
## clean no-op rather than a partial mutation (SvgWeld.apply's "reject the whole group rather than
## partially mutate" rule). Order: every surviving face's sides are split at the junctions FIRST (the
## same pieces the new faces are minted from, so both sides of each seam are one curve), then the
## replacements are minted, then the originals deleted LAST. Returns {"faces": Array[int] (new OUTER
## face ids, mint order), "holes": Array[int], "removed": Array[int] (deleted originals), "vanished":
## int, "split": int (junction vertices added to surviving faces)}.
static func apply(doc: AssetDocument, p: Dictionary) -> Dictionary:
	var empty := {"faces": [] as Array[int], "holes": [] as Array[int], "removed": [] as Array[int],
		"vanished": 0, "split": 0}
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
	var splits: Array = p.get("splits", [])
	for sp: Dictionary in splits:
		if doc.faces.get_face(int(sp["fid"])) == null \
				or doc.edges.find_between(int(sp["va"]), int(sp["vb"])) == -1:
			return empty

	var split := 0
	for sp: Dictionary in splits:
		split += TopologyOps.split_edge_exact(doc, int(sp["va"]), int(sp["vb"]), sp["points"],
			sp["curves"]).size()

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

	return {"faces": new_faces, "holes": new_holes, "removed": removed, "vanished": vanished,
		"split": split}


## Mints one fresh face from a mint-ready subpath -- fresh vertices (never a doomed original's id),
## one edge per side carrying its CUBIC handles, then the face itself. The hull_faces mint sequence
## with RingRefit.mint_loop standing in for its own vertex/edge loop, which is what puts the curve
## back.
static func _mint_face(doc: AssetDocument, sp: SvgSubpath, layer: int, fill: Color,
		straight_eps: float = RingRefit.STRAIGHT_EPS) -> int:
	var loop := RingRefit.mint_loop(doc, sp, layer, straight_eps)
	if loop.size() < 3:
		return -1
	return doc.faces.add(loop, layer, fill)
