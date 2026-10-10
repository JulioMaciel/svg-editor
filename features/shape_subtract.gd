class_name ShapeSubtract
extends RefCounted
## Boolean-subtracts the picked CUTTER shape's area from every selected shape -- see
## .claude/docs/SUBTRACT.md. `plan()` is pure (mutates nothing, pushes no history) and drives BOTH
## the live canvas preview and `apply()`, so what the preview shows and what Apply commits can never
## drift apart -- the same single-implementation guarantee FaceOutline.resolve gives canvas-vs-bake,
## applied here to a preview-vs-commit pair.
##
## Scope is the raw FACE selection, not a pair of layers: the cutter is the shape the user PICKED on the
## canvas (TARGET_PICK.md; until 2026-10-03 it was whichever selected face was front-most in paint order),
## the targets are the selected shapes. Cutting whole layers forced the user to build a throwaway layer just
## to hold one cutter. Picking a cutter that is not in front is allowed, and then the op is no longer
## render-invariant: the cutter shows through the hole it makes.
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
## id, the rule hull_faces/split_face all share); the source donates
## fill/gradient(cloned)/outline/pattern/tint_target/hidden/layer/z-slot but NOT name/side
## tags/use_parent_name (the parent-name-pattern collision, see CLAUDE.md), and is deleted via
## TopologyOps.delete_shape LAST.
##
## Holes are rings (.claude/docs/HOLES.md): a result region with a hole -- a cutter fully enclosed in a
## target -- is ONE face whose hole rings are `FaceData.holes`. Every ring of every source face (a holed
## target's own holes, a holed cutter's) is a BoundaryStitch source of its own and each result ring, outer or
## hole, is traced onto them, so a hole a cutter cuts is the cutter's own curve, rebuilt exactly. (Until
## 2026-10-10 the grid had no holes and such a region was split along straight cut lines into the pieces of
## a `part_of` compound -- `RegionBool.split_holes`, `ExactSplit`: deleted.)
##
## A compound (.claude/docs/COMPOUND_SHAPES.md) takes part as ONE shape: as the cutter, EVERY outline of
## it cuts, selected or not (`candidates`' `cutters`); as a target, each outline is cut on its own
## and every resulting piece joins that compound, which `TopologyOps.delete_parts` keeps standing
## when its primary is replaced. A shape is one connected piece, so a compound the cut leaves in
## islands is then split into one shape per island (`TopologyOps.split_disconnected_compound`), and
## two pieces whose union the cut left hole-free are merged back into one (`CompoundMerge`).

## The slider's span, cells^2 -- GridFilter._face_area's own units. Absolute floor on a result
## region's NET area (its outer minus its holes). MAX_AREA reaches into
## the hundreds because a
## foreground-perforated backdrop (fringe/tassels over a solid arch, a real Subtract Z case,
## 2026-09-19) legitimately fragments into many disconnected leftover slivers -- correct geometry,
## not a bug, but exactly what a user wants this floor to sweep away; the panel's own slider is
## log-mapped over [MIN_AREA, MAX_AREA] (`ShapeSubtractPanel._slider_to_area`) since a fixed linear
## step could not reach both a 0.5-cell sliver and a 500-cell one at once.
const MIN_AREA := 0.001
const MAX_AREA := 1000.0
const DEFAULT_AREA := 0.1
## Hard degeneracy floor for a result HOLE ring, NOT the user slider -- one at most this big is filled
## in rather than kept as a ring.
const MIN_HOLE_AREA := 0.01
## Consecutive-duplicate strip tolerance after snap_decimal -- half a decimal cell, so two corners
## that snapped onto the same 0.1 point collapse and nothing real does. RingRefit.drop_near_duplicates'
## own idiom at a grid-appropriate tolerance. (The refit fallback only.)
const DEDUPE_EPS := 0.05
## Net-area equality tolerance for the no-op guard, cells^2 -- RegionBool.AREA_EPS' own scale.
const AREA_EPS := 1e-6
## `_normalize_simple`'s finer fallback grid, steps per cell -- LayerOutline's own 0.01 resolution.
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
## Z's hole floor: a hole in a Z result is a front shape the trimmed one encloses, so only a
## degenerate ring is filled in rather than kept.
const Z_MIN_HOLE_AREA := 1e-4
## The largest ring (cells²) an unrebuildable result may drop as a speck -- see `_plan_exact`.
const SPECK_MAX_AREA := 0.01
## `apply`'s straightness tolerance for a stitched (exact) entry: only a side whose handles are
## genuinely zero -- an original straight side, a straight piece of one -- is stored STRAIGHT.
const EXACT_STRAIGHT_EPS := 1e-9


## Splits the raw FACE selection around the picked CUTTER: {"cutter": int (-1 when none), "cutters":
## Array[int], "targets": Array[int] (paint order)}.
##
## The cutter is the shape the user picked on the canvas (TARGET_PICK.md), not whichever selected face is
## front-most: it need not be selected, and it need not be in front -- a cutter behind a target punches a
## hole in it, which is the point of picking one. Any face may cut -- an Instance included, since the
## cutter is read-only and so can never desync. The cutter is a SHAPE: EVERY outline of its compound cuts
## (`cutters`, picked outline first, then front-most first), selected or not, and none of them is ever a
## target. The targets are every OTHER selected face passing `_is_target` -- a compound member included, one
## outline at a time (`apply` keeps its compound together) -- in true paint order: layer by layer
## (`doc.layers.order()`), then within a layer by z-slot (`doc.faces.ids_in_layer`), which is
## FaceBoundarySampler._visible_faces'/CanvasView's own draw iteration rather than `FaceStore.ids()`
## (insertion order, which ignores both layer order and `place_behind`).
static func candidates(doc: AssetDocument, cutter: int, face_ids: Array[int]) -> Dictionary:
	var out := {"cutter": -1, "cutters": [] as Array[int], "targets": [] as Array[int]}
	if doc == null or doc.is_svg():
		return out
	var cf := doc.faces.get_face(cutter)
	if cf == null or cf.loop.size() < 3:
		return out
	var of_cutter: Dictionary[int, bool] = {}
	for fid in TopologyOps.compound_faces(doc, cutter):
		of_cutter[fid] = true
	var picked: Dictionary[int, bool] = {}
	for fid in face_ids:
		picked[fid] = true
	var back_to_front: Array[int] = []  # the cutting outlines
	var targets: Array[int] = []
	for lid in doc.layers.order():  # bottom layer first
		for fid in doc.faces.ids_in_layer(lid):  # back to front within the layer
			if of_cutter.has(fid):
				if doc.faces.get_face(fid).loop.size() >= 3:
					back_to_front.append(fid)
			elif picked.has(fid) and _is_target(doc, fid):
				targets.append(fid)
	var cutters: Array[int] = [cutter]
	for i in range(back_to_front.size() - 1, -1, -1):
		if back_to_front[i] != cutter:
			cutters.append(back_to_front[i])
	out["cutter"] = cutter
	out["cutters"] = cutters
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


## Eligible as something to CUT: a real loop, not a Shape Component
## master/instance nor inside a Component layer tree, not on a locked layer. hull_candidate_faces'
## refusal set plus the lock and tree checks, for the same reason: each is either derived/seeded from
## another face or addressed by id from somewhere else, so replacing it directly would desync it.
static func _is_target(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return false
	if f.component_master or f.instance_of != -1:
		return false
	if doc.layers.is_locked(f.layer):
		return false
	if ComponentOps.in_component_tree(doc, f.layer):
		return false
	return true


## True when `fid` survives Apply and may still gain junction vertices on its own sides
## (`TopologyOps.split_edge_exact`) -- what `_is_target` protects. A refused face still cuts; its seams then match only to curve-sampling precision.
static func _splittable(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return false
	if f.component_master or f.instance_of != -1:
		return false
	if doc.layers.is_locked(f.layer) or ComponentOps.in_component_tree(doc, f.layer):
		return false
	return true


## The two refusals that are only a missing step (the panel shows them dim, not red): no cutter picked yet,
## and no shape selected to cut.
const GUIDE_PICK := "Pick the shape that cuts"
const GUIDE_SELECT := "Select the shapes to cut"


## "" when the selection is runnable around `cutter`, else a short human-readable reason the PANEL shows
## verbatim. THE shared predicate -- `plan` calls it, the panel displays it, `apply` re-checks it.
## Deliberately a reason STRING rather than a bool (the deliberate deviation from split_candidate_face/
## hull_candidate_faces, both of which only gate a button): a greyed-out button cannot say that the
## shapes picked happen to sit on locked layers. The order: not a grid asset, no cutter, a degenerate
## cutter, no shape selected to cut (`GUIDE_SELECT`), nothing left that can be cut.
static func refusal(doc: AssetDocument, cutter: int, face_ids: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "Subtract needs a grid asset"
	var cf := doc.faces.get_face(cutter)
	if cf == null:
		return GUIDE_PICK
	if cutter_polygon(doc, cutter).size() < 3:
		return "The cutter has nothing to cut with"
	var members := TopologyOps.compound_faces(doc, cutter)
	var selected := 0
	for fid in face_ids:
		if doc.faces.has(fid) and not members.has(fid):
			selected += 1
	if selected == 0:
		return GUIDE_SELECT
	if (candidates(doc, cutter, face_ids)["targets"] as Array[int]).is_empty():
		return "Nothing left to cut -- the other shapes are locked or can't be replaced"
	return ""


## The cutter's area, world (grid-cell) space, sampled through FaceBoundarySampler.face_polygon so a
## bowed cutter cuts its true bulge.
static func cutter_polygon(doc: AssetDocument, cutter_fid: int) -> PackedVector2Array:
	var f := doc.faces.get_face(cutter_fid)
	if f == null or f.loop.size() < 3:
		return PackedVector2Array()
	return FaceBoundarySampler.face_polygon(doc, f)


static func _empty_plan(min_area: float) -> Dictionary:
	return {
		"refusal": "", "guide": false, "cutter": -1, "cutters": [] as Array[int], "targets": [] as Array[int],
		"min_area": min_area, "faces": [] as Array[Dictionary], "changed": false,
		"flattened": 0, "refit": 0, "outers": 0, "holes": 0, "discarded": 0, "vanished": 0,
		"exact": 0, "kept_outline": 0, "kept_complex": 0,
		"splits": [] as Array[Dictionary],
	}


## PURE -- never mutates `doc`, pushes no history. Drives the live preview AND Apply.
##
## Returns {"refusal": String, "guide": bool (the refusal is only a missing step), "cutter": int,
## "cutters": Array[int] (every outline that cut), "targets": Array[int], "min_area": float,
## "faces": Array[Dictionary], "changed": bool, "flattened": int, "refit": int, "outers": int,
## "holes": int, "discarded": int, "vanished": int, "exact": int, "splits": Array[Dictionary], ...}.
## Each faces[i] is {"fid": int, "outers": Array[SvgSubpath], "outer_rings":
## Array[PackedVector2Array], "holes": Array[Array] (per outer, its hole SvgSubpaths), "hole_rings":
## Array[Array] (per outer, its holes' sampled rings), "curved": bool, "vanished": bool,
## "exact": bool} -- subpaths CW-normalized and thresholded, every ring sampled FROM its own subpath
## so the preview and the commit cannot describe different geometry. Each outer is a shape of its own
## (an island the cut leaves is its own shape), its hole rings minted on the same face; `holes` counts
## every hole ring. "cut_runs"
## (Array[PackedVector2Array], open polylines) are the entry's NEW edges only -- the sides a cutter
## donated (`_cut_runs`; empty on a refit entry), what Subtract Z's preview outlines. Each
## splits[i] is {"fid", "va", "vb", "points", "curves"} -- a surviving face's side split at the new
## junctions (see `apply`).
##
## A face the cutter does not touch NEVER enters "faces" -- that alone is the no-op guard, and it is
## what keeps a curved target face the cutter misses from being pointlessly re-minted.
static func plan(doc: AssetDocument, cutter: int, face_ids: Array[int], min_area: float) -> Dictionary:
	var out := _empty_plan(min_area)
	var why := refusal(doc, cutter, face_ids)
	if not why.is_empty():
		out["refusal"] = why
		out["guide"] = why == GUIDE_PICK or why == GUIDE_SELECT
		return out

	var c := candidates(doc, cutter, face_ids)
	var targets: Array[int] = c["targets"]
	out["cutter"] = int(c["cutter"])
	out["targets"] = targets

	# Every outline of the cutting shape, keyholed once and cut against every target.
	var cut_fids: Array[int] = []
	var cuts: Array[Dictionary] = []
	for cf: int in (c["cutters"] as Array[int]):
		var region := cutter_region(doc, cf)
		if (region["outer"] as PackedVector2Array).size() >= 3:
			cut_fids.append(cf)
			cuts.append(RegionBool.with_key(region))
	out["cutters"] = cut_fids
	var jobs: Array[Dictionary] = []
	for fid in targets:
		jobs.append({"fid": fid, "cutters": cut_fids, "cuts": cuts})
	_plan_exact(doc, jobs, min_area, MIN_HOLE_AREA, false, out)
	out["changed"] = not (out["faces"] as Array).is_empty()
	return out


## One target's classified regions -> a `faces[]` entry plus every roll-up counter -- the refit
## fallback of plain Subtract, for a result the exact rebuild could not describe.
static func _add_entry(out: Dictionary, fid: int, regions: Array[Dictionary], min_area: float,
		curved: bool) -> void:
	var entry := _finish_regions(regions, min_area, curved, out)
	entry["fid"] = fid
	entry["curved"] = curved
	_count_entry(out, entry)
	(out["faces"] as Array).append(entry)


## An entry's roll-up counters (`vanished`, `outers`, `holes`), shared by the exact and refit paths.
static func _count_entry(out: Dictionary, entry: Dictionary) -> void:
	entry["vanished"] = (entry["outers"] as Array).is_empty()
	if bool(entry["vanished"]):
		out["vanished"] = int(out["vanished"]) + 1
	out["outers"] = int(out["outers"]) + (entry["outers"] as Array).size()
	for hs: Array in (entry["holes"] as Array):
		out["holes"] = int(out["holes"]) + hs.size()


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
## the whole point of the op is that the rendering does not change. So: actually drawn
## (`TopologyOps.face_visible`, the shared predicate), on a fully-opaque layer (`get_opacity`,
## CanvasView's own read -- see `_draw_faces_and_edges`), and opaquely painted. A gradient answers
## from its stops, since it overrides `fill` entirely. Unlike the one-cutter `plan`, a see-through
## shape is skipped rather than cutting: trimming what shows through it would visibly change the art.
static func _z_cutter(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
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


## One cutter as a RegionBool region -- its outer ring and every hole ring: a holed cutter hides, and so
## cuts, nothing through its hole.
static func cutter_region(doc: AssetDocument, fid: int) -> Dictionary:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return RegionBool.make(PackedVector2Array())
	return RegionBool.make(FaceBoundarySampler.face_polygon(doc, f), FaceBoundarySampler.hole_polygons(doc, f))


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
	for fid in ordered:
		if _z_cutter(doc, fid):
			return ""
	return "Nothing can cut -- the shapes in front are hidden or see-through"


## PURE, and returns the SAME dictionary shape `plan` does (with `cutter` left at -1, since there is
## no single one), so the canvas ghost, the panel report and `apply` all work on it unchanged.
##
## Walks the selection back to front, accumulating the opaque cutter regions seen so far: each
## target loses the area every SELECTED shape in front of it covers -- flush, see `_plan_exact`. The
## front-most shape is cut by nothing and so never enters `faces` at all -- the same "an untouched
## face is absent from the plan" no-op guard `plan` has. A shape with an Outline cuts but is
## never trimmed (`kept_outline`): replacing it would outline the new seam, and the render would change.
static func plan_z(doc: AssetDocument, face_ids: Array[int], min_area: float) -> Dictionary:
	var out := _empty_plan(min_area)
	var why := refusal_z(doc, face_ids)
	if not why.is_empty():
		out["refusal"] = why
		return out

	var c := candidates_z(doc, face_ids)
	var ordered: Array[int] = c["ordered"]
	# Whole-document sweep, hoisted ONCE outside every loop -- CLAUDE.md "whole-document sweeps get a
	# batched form".
	var targets: Array[int] = []
	var is_target: Dictionary[int, bool] = {}
	for fid in (c["targets"] as Array[int]):
		# An Outline would outline the new cut edge too, and the render would change, which Z promises it will
		# not: such a shape cuts, but is never trimmed.
		if doc.faces.get_face(fid).has_outline():
			out["kept_outline"] = int(out["kept_outline"]) + 1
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
		if _z_cutter(doc, fid):
			var region := cutter_region(doc, fid)
			if (region["outer"] as PackedVector2Array).size() >= 3:
				front_fids.append(fid)
				front_cuts.append(RegionBool.with_key(region))  # keyholed once, cut against every shape behind
	_plan_exact(doc, jobs, min_area, Z_MIN_HOLE_AREA, true, out)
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
## Three passes. (1) Every face a result can run along -- each target and each cutter, every ring of
## it -- is sampled ONCE into a BoundaryStitch source. (2) Each target (outer + holes, one region) is cut
## by the UNSHRUNK cut regions whose bbox touches it (flush -- nothing of it is left under a cutter), a
## hole ring at or under `hole_floor` is filled in (`_kept_regions`), and every result ring -- outer or
## hole -- is traced onto the sources, which registers every junction. (3) Only once every ring is traced
## -- a junction any ring registers splits every side it lies on -- is each trace built into a subpath,
## and every surviving source face's split sides are listed in `splits`.
##
## A target whose result will not rebuild exactly (a ring following no source, or one that does not
## come back simple) is, in Z mode, left whole (`kept_complex`: Z never trades visible art for
## overdraw), and in plain mode falls back to the refit (`_finish_regions`, counted in `flattened`
## when a curve is lost there). A ring that will not rebuild but covers no more than one baked texel
## is dropped as a speck.
static func _plan_exact(doc: AssetDocument, jobs: Array[Dictionary], min_area: float,
		hole_floor: float, z: bool, out: Dictionary) -> void:
	if jobs.is_empty():
		return
	var st := BoundaryStitch.Stitcher.new(_sources_for(doc, jobs))
	_add_seam_twins(doc, st)
	# A speck is at most one baked texel -- and never more than SPECK_MAX_AREA cells²: on an unfitted
	# asset hundreds of cells wide a texel is several cells, and dropping that shows on the canvas.
	var texel := texel_for(doc)
	var drop := minf(texel * texel, SPECK_MAX_AREA)
	var traced: Array[Dictionary] = []
	for job in jobs:
		var fid: int = job["fid"]
		var own_ids := st.sources_of(fid)
		if own_ids.is_empty():
			continue
		var own: Dictionary[int, bool] = {}
		var allowed: Dictionary[int, bool] = {}
		for o in own_ids:
			own[o] = true
			allowed[o] = true
		var before := _source_region(st, own_ids)
		var box := RegionBool.bbox(before["outer"])
		var cuts: Array[Dictionary] = []
		var cutters: Array[int] = job["cutters"]
		var job_cuts: Array[Dictionary] = job["cuts"]
		for i in job_cuts.size():
			if not box.intersects(job_cuts[i]["box"] as Rect2, true):
				continue
			cuts.append(job_cuts[i])
			for c in st.sources_of(cutters[i]):
				allowed[c] = true
		if cuts.is_empty():
			continue  # nothing it is cut by overlaps it: zero Clipper calls
		var pieces := RegionBool.difference([before], cuts)
		if _same_area(pieces, RegionBool.net_area(before)):
			continue  # the bboxes overlapped but the geometry did not
		var regions := _kept_regions(pieces, hole_floor)
		var rec := _trace_job(st, regions, allowed, min_area, drop)
		if not bool(rec["ok"]) and pieces.size() > 1:
			# Two result regions can come back sharing an edge -- a keyhole bridge Clipper split the
			# region along instead of cancelling -- and that edge lies on no source. Merged, it is gone.
			pieces = RegionBool.union(pieces)
			regions = _kept_regions(pieces, hole_floor)
			rec = _trace_job(st, regions, allowed, min_area, drop)
		rec["fid"] = fid
		rec["regions_flat"] = regions
		rec["own"] = own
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
		_add_entry(out, fid, rec["regions_flat"], min_area,
			_has_curved_boundary(doc, doc.faces.get_face(fid)))
	out["splits"] = _splits(doc, st, out)


## Every face whose boundary a job's result can run along, sampled once: each target and each of its
## cutters, one source per ring (`BoundaryStitch.face_sources`).
static func _sources_for(doc: AssetDocument, jobs: Array[Dictionary]) -> Array[Dictionary]:
	var seen: Dictionary[int, bool] = {}
	var order: Array[int] = []
	for job in jobs:
		var fids: Array[int] = [int(job["fid"])]
		fids.append_array(job["cutters"] as Array[int])
		for fid in fids:
			if not seen.has(fid):
				seen[fid] = true
				order.append(fid)
	var out: Array[Dictionary] = []
	for fid in order:
		var f := doc.faces.get_face(fid)
		if f != null and f.loop.size() >= 3:
			out.append_array(BoundaryStitch.face_sources(doc, f, fid))
	return out


## Every face outside `st` with a side on the same two positions as a source's side -- the other half
## of a seam (a compound's sibling, a Split's twin) -- added as PASSIVE sources (every ring of it): never
## allowed in a trace, but the Stitcher registers every junction on a twin side too (`Stitcher._register`),
## so `_splits` cuts it at the same points and the seam stays one exactly shared set of curves. Left out,
## a junction split only one side of the seam and the bake cracked there (2026-09-25).
static func _add_seam_twins(doc: AssetDocument, st: BoundaryStitch.Stitcher) -> void:
	var want: Dictionary[Vector4i, bool] = {}
	for src in st.sources:
		var anchors: PackedVector2Array = src["anchors"]
		for i in anchors.size():
			want[BoundaryStitch.ends_key(anchors[i], anchors[(i + 1) % anchors.size()])] = true
	for fid in doc.faces.ids():
		if not st.sources_of(fid).is_empty():
			continue
		var f := doc.faces.get_face(fid)
		if f.loop.size() >= 3 and _has_side_in(doc, f, want):
			for src in BoundaryStitch.face_sources(doc, f, fid):
				st.add(src)


## True when some side of some ring of `f` lies on a pair of positions in `want` (`BoundaryStitch.ends_key`).
static func _has_side_in(doc: AssetDocument, f: FaceData, want: Dictionary[Vector4i, bool]) -> bool:
	for ring: PackedInt32Array in f.rings():
		var n := ring.size()
		for i in n:
			var pa := doc.vertices.get_pos(int(ring[i]))
			var pb := doc.vertices.get_pos(int(ring[(i + 1) % n]))
			if want.has(BoundaryStitch.ends_key(pa, pb)):
				return true
	return false


## The region the sources `ids` (a face's outer ring's first, then its holes') sample.
static func _source_region(st: BoundaryStitch.Stitcher, ids: PackedInt32Array) -> Dictionary:
	var holes: Array[PackedVector2Array] = []
	for k in range(1, ids.size()):
		holes.append(st.sources[ids[k]]["samples"])
	return RegionBool.make(st.sources[ids[0]]["samples"], holes)


## `pieces` (RegionBool regions) with every hole ring at or under `hole_floor` filled in -- the others
## stay rings of their region.
static func _kept_regions(pieces: Array[Dictionary], hole_floor: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for piece in pieces:
		var holes: Array[PackedVector2Array] = []
		for h: PackedVector2Array in (piece["holes"] as Array):
			if h.size() >= 3 and absf(TopologyOps.signed_area(h)) > hole_floor:
				holes.append(h)
		out.append(RegionBool.make(piece["outer"], holes))
	return out


## One job's regions traced onto the sources: {"ok": bool, "regions": [{"outer": trace, "outer_area":
## float, "holes": Array[Dictionary] (one trace per hole), "hole_areas": PackedFloat64Array}],
## "discarded": int}. Thresholded on the region's flat NET area exactly like `_finish_regions` (the
## slider); a hole that will not trace and is no bigger than a speck is filled in.
static func _trace_job(st: BoundaryStitch.Stitcher, regions_in: Array[Dictionary], allowed: Dictionary[int, bool],
		min_area: float, drop: float) -> Dictionary:
	var regions: Array[Dictionary] = []
	var discarded := 0
	for region in regions_in:
		var outer: PackedVector2Array = region["outer"]
		var outer_area := absf(TopologyOps.signed_area(outer))
		if RegionBool.net_area(region) < min_area:
			discarded += 1
			continue
		var otr := st.untangle(st.trace(outer, allowed))
		if otr.is_empty():
			if outer_area <= drop:
				discarded += 1
				continue
			return {"ok": false, "regions": regions, "discarded": discarded}
		var holes: Array[Dictionary] = []
		var hole_areas := PackedFloat64Array()
		for h: PackedVector2Array in (region["holes"] as Array):
			var area := absf(TopologyOps.signed_area(h))
			var htr := st.untangle(st.trace(h, allowed))
			if htr.is_empty():
				if area <= drop:
					continue
				return {"ok": false, "regions": regions, "discarded": discarded}
			holes.append(htr)
			hole_areas.append(area)
		regions.append({"outer": otr, "outer_area": outer_area, "holes": holes, "hole_areas": hole_areas})
	return {"ok": true, "regions": regions, "discarded": discarded}


## One traced job built into a `faces[]` entry, or {} when a ring bigger than `drop` does not come
## back simple.
static func _build_entry(st: BoundaryStitch.Stitcher, rec: Dictionary, drop: float) -> Dictionary:
	var outers: Array[SvgSubpath] = []
	var outer_rings: Array[PackedVector2Array] = []
	var holes: Array[Array] = []
	var hole_rings: Array[Array] = []
	var cut_runs: Array[PackedVector2Array] = []
	var discarded: int = rec["discarded"]
	var curved := false
	var own: Dictionary = rec.get("own", {})
	for reg: Dictionary in (rec["regions"] as Array[Dictionary]):
		var built := st.build_tagged(reg["outer"], own)
		var osp := _cw(built["sp"] as SvgSubpath)
		if osp == null:
			if float(reg["outer_area"]) <= drop:
				discarded += 1
				continue
			return {}
		var runs := _cut_runs(st, built["sp"], built["src"], own)
		var hole_sps: Array[SvgSubpath] = []
		var rings: Array[PackedVector2Array] = []
		var traces: Array = reg["holes"]
		var areas: PackedFloat64Array = reg["hole_areas"]
		for k in traces.size():
			var hb := st.build_tagged(traces[k], own)
			var hsp := _cw(hb["sp"] as SvgSubpath)
			if hsp == null:
				if areas[k] <= drop:
					continue
				return {}
			hole_sps.append(hsp)
			rings.append(RingRefit.sample_ring(hsp))
			runs.append_array(_cut_runs(st, hb["sp"], hb["src"], own))
			curved = curved or RingRefit.is_curved(hsp)
		outers.append(osp)
		outer_rings.append(RingRefit.sample_ring(osp))
		holes.append(hole_sps)
		hole_rings.append(rings)
		cut_runs.append_array(runs)
		curved = curved or RingRefit.is_curved(osp)
	return {"outers": outers, "outer_rings": outer_rings, "holes": holes, "hole_rings": hole_rings,
		"discarded": discarded, "curved": curved, "cut_runs": cut_runs}


## The sides of a rebuilt ring that a CUTTER donated -- the edges the trim creates -- as sampled
## polylines, consecutive cut sides joined into one run (a ring cut all the way round comes back as
## one closed run, its first point repeated). Not a cut: a side along the target's own boundary
## (`own`, every ring of it), or a cutter piece that IS one of the target's own pieces -- a seam it already shared with a sibling
## or an earlier flush cut, which the trace may follow on either side (`_own_piece`). Sampled exactly
## as `RingRefit.sample_ring` samples `outer_rings`, so a run lies on its ring. Subtract Z's preview
## traces these alone (.claude/docs/SUBTRACT.md "Preview").
static func _cut_runs(st: BoundaryStitch.Stitcher, sp: SvgSubpath, src: PackedInt32Array,
		own: Dictionary) -> Array[PackedVector2Array]:
	var own_pieces: Dictionary[Vector4i, Array] = {}
	for s: int in own:
		for c in st.pieces(s):
			var k := BoundaryStitch.ends_key(c[0], c[3])
			if not own_pieces.has(k):
				own_pieces[k] = []
			own_pieces[k].append(c)
	var n := sp.anchors.size()
	var curves: Array[PackedVector2Array] = []
	var cut := PackedByteArray()
	var start := -1
	for i in n:
		var j := (i + 1) % n
		var c := PackedVector2Array([sp.anchors[i], sp.anchors[i] + sp.out_handles[i],
			sp.anchors[j] + sp.in_handles[j], sp.anchors[j]])
		curves.append(c)
		var s := int(src[i]) if i < src.size() else -1
		var is_cut := s >= 0 and not own.has(s) and not _own_piece(own_pieces, c)
		cut.append(1 if is_cut else 0)
		if not is_cut:
			start = i
	var runs: Array[PackedVector2Array] = []
	if start == -1:  # every side a cut: one closed run
		var ring := RingRefit.sample_ring(sp)
		ring.append(ring[0])
		runs.append(ring)
		return runs
	var run := PackedVector2Array()
	for step in range(1, n + 1):
		var i := (start + step) % n
		if cut[i] == 0:
			if run.size() >= 2:
				runs.append(run)
			run = PackedVector2Array()
			continue
		var c := curves[i]
		if run.is_empty():
			run.append(c[0])
		if c[1] == c[0] and c[2] == c[3]:
			run.append(c[3])
			continue
		var seg := Bezier.flatten_cubic(c[0], c[1], c[2], c[3], RingRefit.SAMPLE_UNIT)
		for k in range(1, seg.size()):
			run.append(seg[k])
	return runs  # the walk ends on `start`, a kept side, which flushed the last run


## True when cubic `c` ([p0, c0, c1, p1]) is one of the target's own pieces, walked either way --
## `BoundaryStitch.Stitcher._twin_rel`'s own test. Ends alone would not do: a bite in and out of one
## side leaves the cutter's piece and the removed piece of that side on the same two junctions.
static func _own_piece(own_pieces: Dictionary[Vector4i, Array], c: PackedVector2Array) -> bool:
	var e := BoundaryStitch.MATCH_EPS
	for o: PackedVector2Array in (own_pieces.get(BoundaryStitch.ends_key(c[0], c[3]), []) as Array):
		if c[0].distance_to(o[0]) <= e and c[1].distance_to(o[1]) <= e and c[2].distance_to(o[2]) <= e \
				and c[3].distance_to(o[3]) <= e:
			return true
		if c[0].distance_to(o[3]) <= e and c[1].distance_to(o[2]) <= e and c[2].distance_to(o[1]) <= e \
				and c[3].distance_to(o[0]) <= e:
			return true
	return false


## `sp` wound this repo's CW-positive way (`_normalize_ring`'s rule).
static func _cw(sp: SvgSubpath) -> SvgSubpath:
	if sp == null:
		return null
	if TopologyOps.signed_area(RingRefit.sample_ring(sp)) < 0.0:
		return sp.reversed()
	return sp


## Every surviving face's sides split at the junctions registered on them -- the faces that cut
## (and any shape kept whole) gain the vertices the trimmed shapes' seams end on. A face `apply`
## deletes (a replaced target) is skipped, and so is one that must not gain vertices (`_splittable`).
static func _splits(doc: AssetDocument, st: BoundaryStitch.Stitcher, out: Dictionary) -> Array[Dictionary]:
	var doomed: Dictionary[int, bool] = {}
	for entry in (out["faces"] as Array):
		doomed[int(entry["fid"])] = true
	var splits: Array[Dictionary] = []
	for s in st.sources.size():
		var fid := int(st.sources[s]["fid"])
		if doomed.has(fid) or not _splittable(doc, fid):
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
	out["discarded"] = int(out["discarded"]) + int(entry["discarded"])
	_count_entry(out, entry)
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
	for ring: PackedInt32Array in f.rings():
		var n := ring.size()
		for i in n:
			var va := int(ring[i])
			var vb := int(ring[(i + 1) % n])
			var eid := doc.edges.find_between(va, vb)
			if eid == -1:
				continue
			var e := doc.edges.get_edge(eid)
			if e != null and e.is_curved():
				return true
	return false


# --- the refit fallback (plain Subtract, when the exact rebuild cannot describe a result) ----------

## Normalizes winding (CW-positive, like every stored grid loop), snaps to the decimal grid, dedupes,
## drops anything under threshold, and THEN refits what survives back to curves.
##
## Order matters and is the one thing not to shuffle: normalize -> threshold -> refit. Snapping can
## shrink a ring below the floor, so thresholding pre-snap would mint a shape whose real area is
## under the user's limit; and thresholding on the FLAT ring keeps the slider's meaning independent
## of whether a fit happened to succeed, with RingRefit's own area-drift gate bounding how far the
## fit can move it afterwards.
##
## `regions` are RegionBool regions (`_kept_regions`). Returns {"outers": Array[SvgSubpath], "outer_rings":
## Array[PackedVector2Array], "holes": Array[Array] (per outer, its hole SvgSubpaths), "hole_rings":
## Array[Array]} (index-parallel) and an empty "cut_runs"; `plan_out`'s discarded/refit/flattened
## counters are updated in place. A region is thresholded on its net area (outer minus holes).
static func _finish_regions(regions: Array[Dictionary], min_area: float, curved_in: bool,
		plan_out: Dictionary) -> Dictionary:
	var outers: Array[SvgSubpath] = []
	var outer_rings: Array[PackedVector2Array] = []
	var holes: Array[Array] = []
	var hole_rings: Array[Array] = []
	var any_curve := false
	for region in regions:
		var outer_norm := _normalize_simple(region["outer"])
		var outer: PackedVector2Array = outer_norm["ring"]
		if outer.size() < 3:
			continue
		var kept: Array[Dictionary] = []
		var net := absf(TopologyOps.signed_area(outer))
		for h: PackedVector2Array in (region["holes"] as Array):
			var hole_norm := _normalize_simple(h)
			if (hole_norm["ring"] as PackedVector2Array).size() >= 3:
				kept.append(hole_norm)
				net -= absf(TopologyOps.signed_area(hole_norm["ring"]))
		if net < min_area:
			plan_out["discarded"] = int(plan_out["discarded"]) + 1
			continue
		var outer_path := _refit(outer, float(outer_norm["per_cell"]))
		var hole_sps: Array[SvgSubpath] = []
		var rings: Array[PackedVector2Array] = []
		for hole_norm in kept:
			var hole_path := _refit(hole_norm["ring"], float(hole_norm["per_cell"]))
			hole_sps.append(hole_path)
			rings.append(RingRefit.sample_ring(hole_path))
			any_curve = any_curve or RingRefit.is_curved(hole_path)
		outers.append(outer_path)
		outer_rings.append(RingRefit.sample_ring(outer_path))
		holes.append(hole_sps)
		hole_rings.append(rings)
		if RingRefit.is_curved(outer_path):
			any_curve = true
	if not outers.is_empty():
		if any_curve:
			plan_out["refit"] = int(plan_out["refit"]) + 1
		elif curved_in:
			# The face WAS bowed and came back straight -- the fit was refused or drifted, which is
			# the only remaining way a curve is lost. The panel warns about exactly this count.
			plan_out["flattened"] = int(plan_out["flattened"]) + 1
	# A refit ring follows no source, so no side of it is known to be a cut: no `cut_runs`.
	return {"outers": outers, "outer_rings": outer_rings, "holes": holes, "hole_rings": hole_rings,
		"cut_runs": [] as Array[PackedVector2Array]}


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
## {"ring": PackedVector2Array, "per_cell": float}. The 0.1 grid first, then 0.01 (LayerOutline's own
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
## see SubtractController.apply, since a slider drag can beat the panel's debounce).
## Re-validates every face id and every split side before touching anything, so a stale plan is a
## clean no-op rather than a partial mutation. Order: every surviving face's sides are split at the junctions FIRST (the
## same pieces the new faces are minted from, so both sides of each seam are one curve), then the
## replacements are minted (a holed region is ONE face, its hole rings minted after its outer; every
## piece of a compound MEMBER joins that member's own compound), then the originals deleted LAST, per outline
## (`TopologyOps.delete_parts` -- a doomed primary hands its compound to the largest survivor).
## Last, every compound the cut touched is split into islands and its now-needless seams merged away
## (`CompoundMerge.merge`). Returns {"faces": Array[int] (every new face id still standing, mint
## order), "removed": Array[int] (deleted originals), "vanished": int, "split": int (junction vertices
## added to surviving faces), "merged": int (pieces merged into a neighbour)}.
static func apply(doc: AssetDocument, p: Dictionary) -> Dictionary:
	var empty := {"faces": [] as Array[int], "removed": [] as Array[int],
		"vanished": 0, "split": 0}
	if not String(p.get("refusal", "")).is_empty():
		return empty
	var entries: Array = p.get("faces", [])
	if entries.is_empty():
		return empty

	# Reject the whole plan rather than partially mutate.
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
	var removed: Array[int] = []
	var vanished := 0
	# Read ONCE, before anything is minted -- CLAUDE.md "whole-document sweeps get a batched form".
	var parts := TopologyOps.parts_by_primary(doc)

	for entry in entries:
		var fid: int = entry["fid"]
		var f := doc.faces.get_face(fid)
		# A compound member's pieces all join ITS compound, so the shape stays one row; a plain target's
		# islands are each a shape of their own. A doomed primary hands the compound on in `delete_parts` below.
		var member_of: int = f.part_of if f.part_of != -1 else (fid if parts.has(fid) else -1)
		var layer := f.layer
		var fill := f.fill
		var gradient: FaceGradient = f.gradient
		var pattern_recipe := f.pattern_recipe
		var tint_target := f.tint_target
		var layer_outline_excluded := f.layer_outline_excluded
		var hidden := f.hidden
		var outline_width := f.outline_width
		var outline_color := f.outline_color
		var outline_align := f.outline_align
		var outline_join := f.outline_join

		var outers: Array[SvgSubpath] = entry["outers"]
		var holes_of: Array = entry.get("holes", [])
		var eps := EXACT_STRAIGHT_EPS if bool(entry.get("exact", false)) else RingRefit.STRAIGHT_EPS
		for i in outers.size():
			var nfid := _mint_face(doc, outers[i], layer, fill, eps)
			if nfid == -1:
				continue
			if i < holes_of.size():
				_mint_holes(doc, nfid, holes_of[i], layer, eps)
			if gradient != null:
				doc.faces.set_gradient(nfid, gradient.clone())
			if outline_width > 0.0:
				doc.faces.set_outline(nfid, outline_width, outline_color, outline_align, outline_join)
			var nf := doc.faces.get_face(nfid)
			nf.pattern_recipe = pattern_recipe
			nf.tint_target = tint_target
			nf.layer_outline_excluded = layer_outline_excluded
			nf.hidden = hidden
			doc.faces.place_behind(nfid, fid)
			new_faces.append(nfid)
			if member_of != -1:
				nf.part_of = member_of

		if outers.is_empty():
			vanished += 1
		removed.append(fid)

	# Every compound this cut touched -- its members, gathered BEFORE the originals go, since a deleted
	# primary hands its compound on and a vanished member can leave the rest in islands.
	var watch: Array[int] = new_faces.duplicate()
	for fid in removed:
		watch.append_array(TopologyOps.compound_faces(doc, fid))

	# Delete every original LAST -- its unshared boundary edges ride along, and nothing
	# above ever reads a half-deleted face. Per outline: a compound member takes only itself.
	TopologyOps.delete_parts(doc, removed)

	# A shape is one connected piece: a cut that leaves a compound in islands makes each island its own
	# shape (.claude/docs/COMPOUND_SHAPES.md "What it is").
	var roots: Dictionary[int, bool] = {}
	for fid in watch:
		if doc.faces.has(fid):
			roots[TopologyOps.compound_primary(doc, fid)] = true
	var primaries: Array[int] = []
	for root in roots:
		if doc.faces.has(root):
			primaries.append_array(TopologyOps.split_disconnected_compound(doc, root))

	# Each outline was cut, split and re-merged on its own, so a seam between two pieces the cut left
	# hole-free together survives with nothing to protect -- merged away here (CompoundMerge).
	var fresh: Dictionary[int, bool] = {}
	for fid in new_faces:
		fresh[fid] = true
	var merged: Dictionary[int, bool] = {}
	for pid in primaries:
		for fid in CompoundMerge.merge(doc, pid, fresh):
			merged[fid] = true
	var faces: Array[int] = []
	for fid in new_faces:
		if not merged.has(fid):
			faces.append(fid)

	return {"faces": faces, "removed": removed, "vanished": vanished,
		"split": split, "merged": merged.size()}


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


## Mints each of `holes` (subpaths, mint-ready) as a ring of face `nfid` -- fresh vertices and edges like the
## outer's -- then attaches them with `FaceStore.set_holes`.
static func _mint_holes(doc: AssetDocument, nfid: int, holes: Array, layer: int, straight_eps: float) -> void:
	var rings: Array[PackedInt32Array] = []
	for sp: SvgSubpath in holes:
		var ring := RingRefit.mint_loop(doc, sp, layer, straight_eps)
		if ring.size() >= 3:
			rings.append(ring)
	if not rings.is_empty():
		doc.faces.set_holes(nfid, rings)
