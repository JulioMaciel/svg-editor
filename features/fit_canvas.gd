class_name FitCanvas
extends RefCounted
## Fit Canvas -- rescales a WHOLE grid asset onto a smaller power-of-two cell frame and adapts its
## geometry to the new size: the vertices whose detail would fall below what the target frame can
## show are dropped first (ShapeSimplify), then everything is scaled onto the frame. Pure static
## logic, no UI, no history; `plan()` drives both the live canvas ghost and `apply()`, the same
## discipline ShapeSubtract/ShapeSimplify use so a preview and its commit can never disagree.
## See .claude/docs/FIT_CANVAS.md (the successor of SCALE.md's wheel-driven Scale).
##
## WHY THE FRAME IS THE UNIT. The atlas bake is `bake_longest = clamp(longest_cells * 8, 1, 256)`
## (GamePreviewRenderer.sdf_bake_dims), so an asset's longest side in cells decides its texture size
## AND how many texels each cell gets: past 32 cells the texture is capped at 256 and density falls
## off (64 cells = 4 texels/cell); at or below 32 it is a constant 8 and the texture itself shrinks.
## An oversized asset therefore pays for detail the bake cannot reconstruct -- fitting it down loses
## no baked resolution at all, it only sheds vertices that were spending themselves below a texel.
##
## PLAN ON A CLONE. `plan()` never touches `doc`: it restores a snapshot into a scratch
## AssetDocument (the same JSON round trip one undo push already costs), runs the whole pipeline on
## that, and measures the result -- so the frame, the vertex counts and the ghost are MEASURED, never
## predicted (ExportBounds rounds outward and adds slack + stroke reach, which no formula on the
## unscaled art can foresee). `apply()` then restores that very snapshot into the live document, which
## is why preview == commit holds trivially and Apply costs no second reducer run. This is not the
## document-clone RENDERING CLAUDE.md rejects for Subtract: the canvas still only ever receives flat
## rings (CanvasView.set_asset_ghost).
##
## PIPELINE (each step on the clone):
##   1. strip Layer Borders (generated shapes whose 0.01-cell rings cannot survive the 0.1 snap);
##   2. ShapeSimplify at a tolerance derived from the TARGET frame's texel size (`tolerance_for`);
##   3. scale (TopologyOps.scale_whole_document) by the factor the frame search settles on -- never
##      refused for a 0.1-grid weld: detail smaller than the grid is dropped, not a reason to refuse;
##   4. optionally round to whole cells, giving back any face that stops drawing;
##   5. resync Borders/Instances (what ToolContext.end_change would), repair on the 0.1 grid what the
##      snap broke (SnapRepair -- a sliver about to collapse, a boundary that now crosses itself),
##      merge the corners the scale stacked on one point, audit which shapes collapsed or lost detail,
##      rebuild Layer Borders, measure.

## Smallest frame the ladder offers, in cells.
const MIN_TARGET_CELLS := 8
## Whole-document Simplify budget, in loop vertices. `ShapeSimplify.plan_tol` here runs COLD (no
## `Cache` -- a one-shot whole-document plan gets no benefit from one), so it pays CurveReduce's full
## build cost every call (tools/bench_simplify.gd); a converted SVG runs to ~15k vertices, seconds per
## plan. Past this the fit still scales, it just does not reduce, and the panel says so.
const MAX_TOTAL_ANCHORS := 3000
## Max drift, in TARGET-frame bake texels, at Detail 1% and 100% (log-mapped). 0% is "off".
const MIN_TEXELS := 0.25
const MAX_TEXELS := 6.0
const DEFAULT_STRENGTH := 30.0
## Frame-search evaluations, each a snapshot restore + scale + bounds measure.
const SEARCH_EVALS := 8
## Passes of the whole-cell snap's give-back loop (each only ever returns MORE vertices).
const SNAP_PASSES := 4
## Attempts to land the frame inside the target once rebuilt Layer Borders are counted.
const LAND_ATTEMPTS := 3



## One plan run's shared state, so the helpers below take a job instead of ten parameters.
class _Job extends RefCounted:
	var clone: AssetDocument
	## The post-strip, post-simplify state every evaluation restarts from (reference image removed).
	var base: Dictionary = {}
	var ref_rect := Rect2()
	var pivot := Vector2.ZERO
	var target := 0
	var whole_cells := false
	## Layer id -> whether its Layer Border shape was hidden, for the layers stripped in step 1.
	var border_hidden: Dictionary = {}
	## Faces that drew (direct ear clipping) in `base`, so the result can be audited against them.
	var drew: Dictionary[int, bool] = {}
	## Each drawing face's sampled fill area in `base`, cells^2 -- the collapse rescue's size gate.
	var base_area: Dictionary[int, float] = {}
	## Every vertex the snap repair may move, at its `base` position (see `_movable_positions`).
	var base_pos: Dictionary[int, Vector2] = {}
	## One baked texel of the TARGET frame, in cells^2: a collapsing shape at least this big is worth
	## keeping on the 0.1 grid rather than dropping.
	var min_rescue_area := 0.0
	var snapped := 0
	var snap_reverted := 0
	var borders_rebuilt := 0
	var borders_lost := 0
	## Corner pairs merged / shapes dropped / shapes left distorted by the scale, see `commit`.
	var merged := 0
	var collapsed := 0
	var degraded := 0
	## Shapes the snap repair kept from collapsing / brought back from self-crossing, see `commit`.
	var rescued := 0
	var repaired := 0

	## Restores `base` and scales it by `factor` -- steps 3-5 minus the (expensive) border rebuild and
	## the cleanup. Never refuses: a 0.1-grid weld is not a reason to refuse a fit (see FIT_CANVAS.md
	## "Sub-grid detail is dropped, not refused"), the result is audited afterwards instead.
	func realize(factor: float) -> void:
		clone.restore(base)
		clone.reference.rect = ref_rect
		TopologyOps.scale_whole_document(clone, factor, pivot, false)
		if clone.tile_period > 0:
			clone.tile_period = target  # exact: the factor was target / tile_period
		if whole_cells:
			var s := FitCanvas._snap_whole_cells(clone)
			snapped = int(s["snapped"])
			snap_reverted = int(s["reverted"])
		FitCanvas._resync(clone)

	## The measured longest side of `realize(factor)`'s frame.
	func measure(factor: float) -> int:
		realize(factor)
		return FitCanvas._longest(ExportBounds.compute(clone).size)

	## The real thing: a realize, the snap repair and stacked-corner cleanup, an audit against `drew`,
	## and the Layer Border rebuild. Returns the measured longest side. The rebuild is by far the
	## costliest step (a Clipper union per layer -- ~0.5s each on a big one), so it is skipped when the
	## art alone already overshoots the target: the caller is about to shave the factor and call again.
	##
	## The repair (SnapRepair) runs twice around the merge. First on shapes the snap would COLLAPSE
	## below 3 corners -- only when their exact size is at least one target texel, so a real sliver
	## survives on the 0.1 grid while a sub-texel speck is still dropped rather than inflated. Then,
	## after the merge has cleaned up stacked corners of shapes that keep 3+, on every shape of that
	## same size that still does not draw (a self-crossing the snap introduced).
	func commit(factor: float) -> int:
		realize(factor)
		var exact := exact_positions(factor)
		rescued = SnapRepair.repair(clone,
			FitCanvas._collapsing(clone, drew, base_area, factor * factor, min_rescue_area), exact, drew)
		merged = FitCanvas._merge_stacked_corners(clone)
		repaired = SnapRepair.repair(clone,
			FitCanvas._not_drawing(clone, drew, base_area, factor * factor, min_rescue_area), exact, drew)
		if rescued + repaired > 0:
			FitCanvas._resync(clone)  # a nudged parent re-derives its Border / instances
		collapsed = 0
		degraded = 0
		for fid in drew:
			var f := clone.faces.get_face(fid)
			if f == null:
				collapsed += 1
			elif not FitCanvas._face_draws(clone, f):
				degraded += 1
		borders_rebuilt = 0
		borders_lost = 0
		var art := FitCanvas._longest(ExportBounds.compute(clone).size)
		if art > target or border_hidden.is_empty():
			return art
		for lid in border_hidden:
			var p := LayerBorder.plan(clone, int(lid))
			if not String(p["refusal"]).is_empty() or LayerBorder.apply(clone, int(lid), p) == -1:
				borders_lost += 1
				continue
			borders_rebuilt += 1
			if bool(border_hidden[lid]):
				for fid in LayerBorder.border_faces(clone, int(lid)):
					clone.faces.set_hidden(fid, true)
		return FitCanvas._longest(ExportBounds.compute(clone).size)

	## Every movable vertex's exact (unrounded) position at `factor` -- what `scale_target` computes
	## before it snaps to the 0.1 grid, about the same pivot.
	func exact_positions(factor: float) -> Dictionary[int, Vector2]:
		var out: Dictionary[int, Vector2] = {}
		for vid in base_pos:
			out[vid] = pivot + (base_pos[vid] - pivot) * factor
		return out


## The ghost's geometry, built once per plan: flat rings (triangulated HERE, once, so the canvas
## never re-runs ear clipping per redraw -- CLAUDE.md "Face polygons are tessellated ... once").
## A `rings` entry may be several pieces concatenated (indices offset per piece) -- the ghost only
## ever fills, never traces an outline.
class _Ghost extends RefCounted:
	var rings: Array[PackedVector2Array] = []
	var colors := PackedColorArray()
	var indices: Array[PackedInt32Array] = []

	## A face fill, its cutting holes cut out, through the canvas's OWN fill chain
	## (FillTriangulator.with_holes -- CanvasView._face_points / _draw_bridged_face_fill), so the
	## preview fills exactly what Apply will draw. A shorter chain here used to drop maga5.5_grid's
	## 77-hole outline from every fit preview while the canvas filled it fine (2026-09-24).
	func push_fill(outer: PackedVector2Array, holes: Array[PackedVector2Array], color: Color) -> void:
		if outer.size() < 3 or color.a <= 0.0:
			return
		var filled := FillTriangulator.with_holes(outer, holes)
		var idx: PackedInt32Array = filled["idx"]
		if not idx.is_empty():
			_add(filled["world"], color, idx)

	## A stroke band, already bridged -- CanvasView._build_stroke_entry's own recipe (direct, then
	## each planarized piece).
	func push(ring: PackedVector2Array, color: Color) -> void:
		if ring.size() < 3 or color.a <= 0.0:
			return
		var idx := Geometry2D.triangulate_polygon(ring)
		if not idx.is_empty():
			_add(ring, color, idx)
			return
		# Self-crossing at sample resolution -- the recovery CanvasView._face_points makes.
		for piece in SvgFlatten.planarize(ring):
			var pidx := Geometry2D.triangulate_polygon(piece)
			if not pidx.is_empty():
				_add(piece, color, pidx)

	func _add(ring: PackedVector2Array, color: Color, idx: PackedInt32Array) -> void:
		rings.append(ring)
		colors.append(color)
		indices.append(idx)


# ---------------------------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------------------------

## The longest side of the asset's export frame, in cells (0 for a non-grid document).
static func current_longest(doc: AssetDocument) -> int:
	if doc == null or doc.is_svg():
		return 0
	return _longest(ExportBounds.compute(doc).size)


## Every power of two the asset can be fitted down to: from MIN_TARGET_CELLS up to, but excluding,
## its current longest side. ASCENDING (smallest first), which is the slider's own order. Empty means
## there is nothing to offer, and the toolbar button greys out.
static func ladder(doc: AssetDocument) -> PackedInt32Array:
	var out := PackedInt32Array()
	var longest := current_longest(doc)
	var p := MIN_TARGET_CELLS
	while p < longest:
		out.append(p)
		p *= 2
	return out


## The smallest power-of-two square the asset already fits in ("fits 64x64") -- context for the
## panel, and what the ladder steps down FROM.
static func fitting_frame(doc: AssetDocument) -> int:
	var longest := maxi(current_longest(doc), 1)
	var p := 1
	while p < longest:
		p *= 2
	return p


## Detail (0..100) -> max drift in the document's CURRENT cells. The slider means something
## checkable: it picks a number of baked texels of the FINISHED sprite that may be lost. The target
## frame's `sdf_bake_dims(...).cell_size` is target-cells per texel, and dividing by the nominal
## scale factor turns that back into the units CurveReduce measures in. 0% is off (returns 0.0);
## 1%..100% are log-mapped over MIN_TEXELS..MAX_TEXELS.
static func tolerance_for(target_cells: int, current_cells: int, strength: float) -> float:
	if strength <= 0.0:
		return 0.0
	var dims := GamePreviewRenderer.sdf_bake_dims(target_cells, target_cells)
	var cell_size: float = dims["cell_size"]
	var t := clampf(strength, 0.0, 100.0) / 100.0
	var texels := exp(lerpf(log(MIN_TEXELS), log(MAX_TEXELS), t))
	var factor := float(target_cells) / float(maxi(current_cells, 1))
	return texels * cell_size / factor


## "" when `target_cells` is a legal fit for `doc`, else a short reason the PANEL shows verbatim.
## THE shared predicate -- `plan` calls it and the toolbar's enablement is `ladder(doc)` non-empty --
## and a reason STRING rather than a bool, ShapeSimplify.refusal's own deviation from
## split_candidate_face.
static func refusal(doc: AssetDocument, target_cells: int) -> String:
	if doc == null or doc.is_svg():
		return "Fit Canvas needs a grid asset"
	if doc.vertices.size() < 2:
		return "Nothing to fit -- the asset has no geometry"
	if target_cells < MIN_TARGET_CELLS:
		return "Smallest target is %d cells" % MIN_TARGET_CELLS
	var longest := current_longest(doc)
	if target_cells >= longest:
		return "Target must be smaller than the current %d cells" % longest
	return ""


# ---------------------------------------------------------------------------------------------
# Plan
# ---------------------------------------------------------------------------------------------

## PURE -- never mutates `doc`, pushes no history. Drives the live ghost AND Apply.
##
## Returns a Dictionary with these keys:
##   refusal (String), target (int), strength (float), whole_cells (bool), changed (bool),
##   factor (float), frame (Rect2i -- the result's measured export frame),
##   before_frame / after_frame (Vector2i, cells), before_bake / after_bake (Vector2i, texels),
##   before_texels / after_texels (float, baked texels per cell),
##   before_vertices / after_vertices (int), dropped (int, vertices Simplify removed),
##   shapes_simplified, curved, borders_frozen, simplify_refused, skipped_large (int),
##   budget_exceeded (bool), snapped, snap_reverted, borders_rebuilt, borders_lost (int),
##   merged (corner pairs the scale stacked on one point, then merged), collapsed (shapes that fell
##   below 3 distinct corners and were dropped), degraded (shapes still present but no longer
##   triangulating directly), rescued / repaired (shapes the snap repair kept from collapsing /
##   untangled, see _Job.commit),
##   rings (Array[PackedVector2Array]), colors (PackedColorArray), indices (Array[PackedInt32Array]),
##   result (Dictionary, the finished document snapshot that apply restores),
##   reference_rect (Rect2), stamp (int, fingerprint of doc that apply re-checks).
static func plan(doc: AssetDocument, target_cells: int, strength: float, whole_cells: bool) -> Dictionary:
	var out := _blank(target_cells, strength, whole_cells)
	var why := refusal(doc, target_cells)
	if not why.is_empty():
		out["refusal"] = why
		return out

	var before := ExportBounds.compute(doc)
	var current := _longest(before.size)
	out["before_frame"] = before.size
	out["before_bake"] = _bake_px(before.size)
	out["before_texels"] = _texels_per_cell(before.size)
	out["before_vertices"] = doc.vertices.size()
	out["stamp"] = _stamp(doc)

	var job := _Job.new()
	job.target = target_cells
	job.whole_cells = whole_cells
	job.ref_rect = doc.reference.rect
	job.clone = AssetDocument.new()
	var snap := doc.snapshot()
	snap["reference"] = {}  # the clone never needs the image, and restoring it would decode the PNG
	job.clone.restore(snap)

	job.border_hidden = _strip_layer_borders(job.clone)
	_simplify(job.clone, target_cells, current, strength, out)
	job.base = job.clone.snapshot()
	job.drew = _drawing_faces(job.clone)
	job.base_area = _fill_areas(job.clone, job.drew)
	job.base_pos = _movable_positions(job.clone)
	var cells_per_texel: float = GamePreviewRenderer.sdf_bake_dims(target_cells, target_cells)["cell_size"]
	job.min_rescue_area = cells_per_texel * cells_per_texel
	job.pivot = Vector2.ZERO if job.clone.tile_period > 0 else _vertex_center(job.clone)

	var factor := 1.0
	if job.clone.tile_period > 0:
		factor = float(target_cells) / float(job.clone.tile_period)
	else:
		var now := _longest(ExportBounds.compute(job.clone).size)
		if now > target_cells:
			factor = _solve_factor(job, now)

	var landed := false
	for _attempt in LAND_ATTEMPTS:
		var m := job.commit(factor)
		if m <= target_cells:
			landed = true
			break
		# The rebuilt Layer Borders pushed the frame past the target: shave by the overshoot.
		factor *= (float(target_cells) - 0.5) / float(m)
	if not landed:
		out["refusal"] = "Could not land inside %d cells -- try the next size up" % target_cells
		return out

	var frame := ExportBounds.compute(job.clone)
	out["factor"] = factor
	out["frame"] = frame
	out["after_frame"] = frame.size
	out["after_bake"] = _bake_px(frame.size)
	out["after_texels"] = _texels_per_cell(frame.size)
	out["after_vertices"] = job.clone.vertices.size()
	out["snapped"] = job.snapped
	out["snap_reverted"] = job.snap_reverted
	out["borders_rebuilt"] = job.borders_rebuilt
	out["borders_lost"] = job.borders_lost
	out["merged"] = job.merged
	out["collapsed"] = job.collapsed
	out["degraded"] = job.degraded
	out["rescued"] = job.rescued
	out["repaired"] = job.repaired
	out["changed"] = factor < 0.9999 or int(out["dropped"]) > 0
	out["result"] = job.clone.snapshot()
	out["reference_rect"] = job.clone.reference.rect
	var ghost := _build_ghost(job.clone)
	out["rings"] = ghost.rings
	out["colors"] = ghost.colors
	out["indices"] = ghost.indices
	return out


## Commits `p` onto `doc` by restoring the snapshot `plan` already produced -- the preview IS the
## result. Rejects (returns applied = false) a refused/no-op plan, and a STALE one: the plan's stamp
## fingerprints the document it was built against, so a plan that outlived an edit is refused whole
## rather than silently overwriting it (ShapeSimplify.apply's source_size rule, one level up).
## The reference image never rides in the snapshot, so the live one is put back with its scaled rect.
## One caller, inside a single begin_change/end_change pair -- exactly one undo step.
static func apply(doc: AssetDocument, p: Dictionary) -> Dictionary:
	var refused := {"applied": false}
	if not String(p.get("refusal", "")).is_empty() or not bool(p.get("changed", false)):
		return refused
	if int(p.get("stamp", 0)) != _stamp(doc):
		return refused
	var result: Dictionary = p.get("result", {})
	if result.is_empty():
		return refused
	var reference := doc.reference
	var name_before := doc.name
	doc.restore(result)
	doc.name = name_before
	doc.reference = reference
	if reference.rect.size.x > 0.0 and reference.rect.size.y > 0.0:
		reference.rect = p["reference_rect"]
	return {"applied": true, "frame": p["frame"]}


static func _blank(target_cells: int, strength: float, whole_cells: bool) -> Dictionary:
	var out := {}
	out["refusal"] = ""
	out["target"] = target_cells
	out["strength"] = strength
	out["whole_cells"] = whole_cells
	out["changed"] = false
	out["factor"] = 1.0
	out["frame"] = Rect2i()
	out["before_frame"] = Vector2i.ZERO
	out["after_frame"] = Vector2i.ZERO
	out["before_bake"] = Vector2i.ZERO
	out["after_bake"] = Vector2i.ZERO
	out["before_texels"] = 0.0
	out["after_texels"] = 0.0
	out["before_vertices"] = 0
	out["after_vertices"] = 0
	out["dropped"] = 0
	out["shapes_simplified"] = 0
	out["curved"] = 0
	out["budget_exceeded"] = false
	out["borders_frozen"] = 0
	out["simplify_refused"] = 0
	out["skipped_large"] = 0
	out["snapped"] = 0
	out["snap_reverted"] = 0
	out["borders_rebuilt"] = 0
	out["borders_lost"] = 0
	out["merged"] = 0
	out["collapsed"] = 0
	out["degraded"] = 0
	out["rescued"] = 0
	out["repaired"] = 0
	out["rings"] = [] as Array[PackedVector2Array]
	out["colors"] = PackedColorArray()
	out["indices"] = [] as Array[PackedInt32Array]
	out["result"] = {}
	out["reference_rect"] = Rect2()
	out["stamp"] = 0
	return out


# ---------------------------------------------------------------------------------------------
# Pipeline steps
# ---------------------------------------------------------------------------------------------

## Deletes every Layer Border shape from `doc` and returns a Dictionary of layer id -> whether that
## border was hidden. A Layer Border is generated once at 0.01-cell precision
## (LayerBorder.SNAP_PER_CELL) -- a rim 1/16 cell thick -- so it cannot survive the 0.1 snap a scale
## applies (its two rings would land on the same point and refuse every fit), and Simplify would eat
## a band that thin. It is rebuilt from the layer's recipe after the scale instead (_Job.commit),
## which is exactly what its own "Update Border" does.
static func _strip_layer_borders(doc: AssetDocument) -> Dictionary:
	var stripped: Dictionary = {}
	for lid in doc.layers.order():
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if f == null or not f.layer_border:
				continue
			stripped[lid] = bool(stripped.get(lid, false)) or f.hidden
			TopologyOps.delete_shape(doc, fid)
	return stripped


## Step 2: Simplify over every eligible face of `clone`, at the target frame's own texel scale.
## Counters land on `out`. Skipped (with budget_exceeded) past MAX_TOTAL_ANCHORS, and when Detail is
## off.
static func _simplify(clone: AssetDocument, target_cells: int, current: int, strength: float,
		out: Dictionary) -> void:
	if strength <= 0.0:
		return
	var ids := _simplifiable_ids(clone)
	var total := ShapeSimplify.eligible_anchor_total(clone, ids)
	if total <= 0:
		return
	if total > MAX_TOTAL_ANCHORS:
		out["budget_exceeded"] = true
		return
	var sp := ShapeSimplify.plan_tol(clone, ids, tolerance_for(target_cells, current, strength),
		-1.0, null, false)  # the fit draws its OWN whole-asset ghost, never this one
	out["borders_frozen"] = int(sp["borders_frozen"])
	out["simplify_refused"] = int(sp["refused"]) + int(sp["blocked"])
	out["skipped_large"] = int(sp["skipped_large"])
	if not bool(sp["changed"]):
		return
	out["shapes_simplified"] = int(sp["shapes"])
	out["dropped"] = int(sp["before"]) - int(sp["after"])
	out["curved"] = int(sp["curved"])
	ShapeSimplify.apply(clone, sp)


## The largest factor whose realized frame still fits job.target, found by evaluating the REAL
## pipeline (ExportBounds rounds outward and adds slack + stroke reach, which do not scale with the
## art). `now` is the frame's longest side at factor 1. Seeded from a constant-slack model, then
## bracketed and bisected: M(f) is a monotone integer step function, so the search stops once the
## bracket spans under a cell.
static func _solve_factor(job: _Job, now: int) -> float:
	var lo := 0.0  # the largest factor known to fit (0 = none yet)
	var hi := 1.0  # the smallest factor known NOT to fit
	# A layer with a Layer Border is rebuilt AFTER the search, and its rim can tip the frame one cell
	# past a target the art alone just met -- costing a second (expensive) rebuild. One cell of
	# headroom makes that rare; it is only reserved when there is a border to rebuild.
	var goal := job.target - (0 if job.border_hidden.is_empty() else 1)
	var f := clampf((float(goal) - 3.0) / maxf(float(now) - 3.0, 1.0), 0.02, 0.98)
	for _i in SEARCH_EVALS:
		var m := job.measure(f)
		if m <= goal:
			lo = maxf(lo, f)
		else:
			hi = minf(hi, f)
		if lo > 0.0 and (hi - lo) * float(now) < 0.75:
			break
		if lo <= 0.0:
			# Nothing fits yet: shrink by the observed overshoot (slack kept constant).
			f = minf(f * (float(goal) - 3.0) / maxf(float(m) - 3.0, 1.0), hi * 0.98)
		else:
			f = 0.5 * (lo + hi)
	if lo <= 0.0:
		return maxf(hi * 0.5, 0.01)
	return lo


## Step 4. Rounds every vertex to a whole cell, then gives the ORIGINAL position back to every vertex
## of any face that drew before and no longer does (collapsed, coincident corners, self-crossing) --
## judged by the renderer's own criterion, RingRefit.is_simple_ring (ear clipping). Vertices are
## shared between welded faces, so per-vertex backtracking has no local answer: a failing face gives
## back its whole loop, then everything is re-validated, SNAP_PASSES times at most (each pass can only
## return more). Returns a Dictionary: snapped (vertices left on the integer grid) and reverted
## (faces given back).
static func _snap_whole_cells(doc: AssetDocument) -> Dictionary:
	var drew: Dictionary[int, bool] = {}
	for fid in doc.faces.ids():
		if _face_draws(doc, doc.faces.get_face(fid)):
			drew[fid] = true
	var was: Dictionary[int, Vector2] = {}
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		var q := p.round()
		if q != p:
			was[vid] = p
			doc.vertices.set_pos(vid, q)
	var reverted := 0
	for _pass in SNAP_PASSES:
		var gave_back := false
		for fid in drew:
			var f := doc.faces.get_face(fid)
			if _face_draws(doc, f):
				continue
			var touched := false
			for v in f.loop:
				var vid := int(v)
				if was.has(vid):
					doc.vertices.set_pos(vid, was[vid])
					was.erase(vid)
					touched = true
			if touched:
				reverted += 1
				gave_back = true
		if not gave_back:
			break
	return {"snapped": was.size(), "reverted": reverted}


## True when `f` still fills: a real loop, no two consecutive corners on the same point, and a
## sampled boundary the renderer's ear clipping accepts -- SnapRepair.draws, the one definition the
## repair and this audit share.
static func _face_draws(doc: AssetDocument, f: FaceData) -> bool:
	return SnapRepair.draws(doc, f)


## Sampled fill area (cells^2) of every face in `faces`.
static func _fill_areas(doc: AssetDocument, faces: Dictionary[int, bool]) -> Dictionary[int, float]:
	var out: Dictionary[int, float] = {}
	for fid in faces:
		out[fid] = absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))))
	return out


## Position of every vertex the snap repair may move: all of them except a vertex of DERIVED geometry,
## which the next resync would overwrite anyway -- a per-shape Border, a Shape Component instance, and
## anything inside a Component instance tree. A Component MASTER is movable, unlike for
## `_merge_stacked_corners`/Simplify: those DELETE vertices an instance map addresses by id, a move
## keeps every id, and the resync right after carries the fix into each instance (a translated or
## flipped copy of a ring that draws, draws). Pinning masters left maga_cc's eyebrows self-crossing in
## both the master and its instance (2026-09-24).
static func _movable_positions(doc: AssetDocument) -> Dictionary[int, Vector2]:
	var pinned: Dictionary[int, bool] = {}
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.border_of != -1 or f.instance_of != -1 or f.layer_border or _in_instance_layer(doc, f.layer):
			for v in f.loop:
				pinned[int(v)] = true
	for line_id in doc.lines.ids():
		var l := doc.lines.get_line(line_id)
		if _in_instance_layer(doc, l.layer):
			for v in l.chain:
				pinned[int(v)] = true
	var out: Dictionary[int, Vector2] = {}
	for vid in doc.vertices.ids():
		if not pinned.has(vid):
			out[vid] = doc.vertices.get_pos(vid)
	return out


## Faces of `drew` the snap left with fewer than 3 distinct corners -- about to collapse -- whose exact
## scaled area (`base_area` times `area_scale`, the factor squared) is at least `min_area`.
static func _collapsing(doc: AssetDocument, drew: Dictionary[int, bool], base_area: Dictionary[int, float],
		area_scale: float, min_area: float) -> Array[int]:
	var out: Array[int] = []
	for fid in drew:
		var f := doc.faces.get_face(fid)
		if f == null or float(base_area.get(fid, 0.0)) * area_scale < min_area:
			continue
		var corners: Dictionary[Vector2, bool] = {}
		for v in f.loop:
			corners[doc.vertices.get_pos(int(v))] = true
		if corners.size() < 3:
			out.append(fid)
	return out


## Faces of `drew` that are still present and no longer draw, at least `min_area` big at the new size
## (the `_collapsing` gate: a sub-texel speck is not worth the repair's search -- nobody sees it cross,
## and the bake fills a self-crossing ring regardless).
static func _not_drawing(doc: AssetDocument, drew: Dictionary[int, bool], base_area: Dictionary[int, float],
		area_scale: float, min_area: float) -> Array[int]:
	var out: Array[int] = []
	for fid in drew:
		var f := doc.faces.get_face(fid)
		if f != null and float(base_area.get(fid, 0.0)) * area_scale >= min_area and not _face_draws(doc, f):
			out.append(fid)
	return out


## Faces that fill by DIRECT ear clipping -- what `commit` audits the scale's result against. A
## per-shape Border is left out: it is re-derived from its parent (a naive miter offset, `_inset_loop`),
## so it can self-cross at a sharp concave corner for a reason of its own, and nothing may move it.
static func _drawing_faces(doc: AssetDocument) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.border_of == -1 and _face_draws(doc, f):
			out[fid] = true
	return out


## True when `layer_id` (or its parent) belongs to a Component tree, master or instance. Their
## vertices are addressed by id from `instance_vertex_map`, so deleting or merging one would leave an
## instance resolving a vertex that is gone; ShapeSimplify's own `_is_target` guards the SHAPE-level
## component flags only.
static func _in_component_layer(doc: AssetDocument, layer_id: int) -> bool:
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return false
	if l.component_master or l.instance_root != -1:
		return true
	var parent := doc.layers.get_layer(l.parent_id) if l.parent_id != -1 else null
	return parent != null and (parent.component_master or parent.instance_root != -1)


## True when `layer_id` belongs to a Component INSTANCE tree (every layer of one carries
## `instance_root`), whose geometry is re-derived from the master on every resync.
static func _in_instance_layer(doc: AssetDocument, layer_id: int) -> bool:
	var l := doc.layers.get_layer(layer_id)
	return l != null and l.instance_root != -1


## Every face Simplify may touch in a fit: all of them except those inside a Component tree.
static func _simplifiable_ids(doc: AssetDocument) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.ids():
		if not _in_component_layer(doc, doc.faces.get_face(fid).layer):
			out.append(fid)
	return out


## Merges every pair of CONSECUTIVE loop corners the scale left on one point (sub-grid detail: two
## vertices closer than the 0.1 snap, or coincident to float noise). Deliberately conservative -- both
## corners must belong to this one face alone and carry nothing but its own two sides (the pinning
## rules ShapeSimplify uses), the face must be an ordinary shape (not a Border, Component master or
## instance, nor in a Component tree), so the merge can never weld two shapes together or desync a
## derived one. A face that drops below 3 distinct corners is removed by TopologyOps.merge_vertices
## itself, which the caller counts as collapsed. Returns how many merges ran.
static func _merge_stacked_corners(doc: AssetDocument) -> int:
	var merged := 0
	for fid in doc.faces.ids():
		var guard := 0
		while guard < 64:
			guard += 1
			var f := doc.faces.get_face(fid)
			if f == null or f.loop.size() < 3:
				break
			if f.border_of != -1 or f.instance_of != -1 or f.component_master \
					or _in_component_layer(doc, f.layer):
				break
			var pair := _stacked_pair(doc, f, fid)
			if pair.is_empty():
				break
			TopologyOps.merge_vertices(doc, pair)
			merged += 1
	return merged


## The first two consecutive corners of `f` sitting on one position that this face alone owns, or [].
static func _stacked_pair(doc: AssetDocument, f: FaceData, fid: int) -> Array[int]:
	var n := f.loop.size()
	for i in n:
		var a := int(f.loop[i])
		var b := int(f.loop[(i + 1) % n])
		if a == b or doc.vertices.get_pos(a) != doc.vertices.get_pos(b):
			continue
		if _owned_by_face_alone(doc, a, fid) and _owned_by_face_alone(doc, b, fid):
			return [a, b] as Array[int]
	return [] as Array[int]


static func _owned_by_face_alone(doc: AssetDocument, vid: int, fid: int) -> bool:
	var owners := doc.faces.using_vertex(vid)
	return owners.size() == 1 and owners[0] == fid and doc.lines.using_vertex(vid).is_empty() \
		and doc.edges.using_vertex(vid).size() <= 2 and not doc.vertices.has_color(vid)


## The derived geometry ToolContext.end_change re-derives after any edit, in ITS order -- Shape
## Instances, then Borders, then Layer-level Instances -- so the clone is the true post-commit state
## and the ghost shows a Border/Instance as it will actually land, not as a raw scale left it.
static func _resync(doc: AssetDocument) -> void:
	ShapeComponentOps.resync_shape_instances(doc)
	TopologyOps.resync_borders(doc)
	ComponentOps.resync_instances(doc)


# ---------------------------------------------------------------------------------------------
# Measurement helpers
# ---------------------------------------------------------------------------------------------

static func _longest(size: Vector2i) -> int:
	return maxi(size.x, size.y)


## bbox centre of every vertex -- the pivot TopologyOps.scale_whole_document would default to,
## computed here so the reference rect and every evaluation share ONE pivot.
static func _vertex_center(doc: AssetDocument) -> Vector2:
	var ids := doc.vertices.ids()
	if ids.is_empty():
		return Vector2.ZERO
	var lo := doc.vertices.get_pos(ids[0])
	var hi := lo
	for vid in ids:
		var p := doc.vertices.get_pos(vid)
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return (lo + hi) * 0.5


## The baked SDF/colour control texture's size in texels for a `size`-cell frame.
static func _bake_px(size: Vector2i) -> Vector2i:
	var dims := GamePreviewRenderer.sdf_bake_dims(size.x, size.y)
	return Vector2i(int(dims["bake_w"]), int(dims["bake_h"]))


## Baked texels per grid cell for a `size`-cell frame (the reciprocal of the bake's cell_size).
static func _texels_per_cell(size: Vector2i) -> float:
	var dims := GamePreviewRenderer.sdf_bake_dims(size.x, size.y)
	var cell_size: float = dims["cell_size"]
	return 1.0 / maxf(cell_size, 0.0001)


## A cheap fingerprint of everything a plan reads geometrically. Not a hash of the whole document --
## just enough that an edit between plan and apply (which the shell never allows, but the pure API
## must not assume) is caught rather than overwritten.
static func _stamp(doc: AssetDocument) -> int:
	var verts := PackedFloat32Array()
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		verts.append(float(vid))
		verts.append(p.x)
		verts.append(p.y)
	var edges := PackedFloat32Array()
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		edges.append_array(PackedFloat32Array([float(e.a), float(e.b), float(e.curve),
			e.cp1.x, e.cp1.y, e.cp2.x, e.cp2.y]))
	var faces := PackedInt32Array()
	for fid in doc.faces.ids():
		faces.append(fid)
		faces.append(doc.faces.get_face(fid).loop.size())
	return hash([hash(verts), hash(edges), hash(faces), doc.lines.count(), doc.tile_period,
		doc.px_per_cell])


# ---------------------------------------------------------------------------------------------
# Ghost
# ---------------------------------------------------------------------------------------------

## The finished asset as flat rings in TRUE paint order (layers bottom to top; within a layer each
## face's fill then its stroke band, then the layer's Lines above its faces) -- the order CanvasView
## and StrokeBoundarySampler agree on. A cutting Hole paints nothing itself: it is keyholed out of its
## parent's fill (SvgFlatten.bridged_polygon, the canvas's own draw-only technique). A gradient fill is
## approximated by its mid-stop colour and a pattern by its flat base colour -- the ghost is a size
## preview, not a renderer.
static func _build_ghost(doc: AssetDocument) -> _Ghost:
	var g := _Ghost.new()
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	for lid in doc.layers.order():
		if not doc.layers.is_visible(lid):
			continue
		var opacity := doc.layers.get_opacity(lid)
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden or f.loop.size() < 3:
				continue
			var ring := FaceBoundarySampler.face_polygon(doc, f)
			if not _is_cutting(f, fid, cutting):
				var holes: Array[PackedVector2Array] = []
				for hid in (cutting.get(fid, []) as Array):
					var hf := doc.faces.get_face(int(hid))
					if hf != null and not hf.hidden and hf.loop.size() >= 3:
						holes.append(FaceBoundarySampler.face_polygon(doc, hf))
				g.push_fill(ring, holes, _faded(_fill_color(f), opacity))
			if f.has_stroke():
				_push_bands(g, FaceStroke.resolve(ring, f.stroke_width, f.stroke_align, f.stroke_join),
					_faded(f.stroke_color, opacity))
		for line_id in doc.lines.ids_in_layer(lid):
			var l := doc.lines.get_line(line_id)
			if l == null or l.hidden or not l.has_stroke():
				continue
			var pts := FaceBoundarySampler.line_polyline(doc, l)
			_push_bands(g, FaceStroke.resolve_open(pts, l.stroke_width, l.stroke_join, l.stroke_cap),
				_faded(l.stroke_color, opacity))
	return g


static func _is_cutting(f: FaceData, fid: int, cutting: Dictionary) -> bool:
	return f.hole_of != -1 and (cutting.get(f.hole_of, []) as Array).has(fid)


static func _fill_color(f: FaceData) -> Color:
	if f.gradient != null and f.gradient.stops.size() > 0:
		return f.gradient.to_gradient().sample(0.5)
	return f.fill


static func _faded(c: Color, opacity: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * opacity)


## One ring per stroke band, each bridged against the holes of ITS own band -- FaceStroke.resolve's
## index-parallel outers/holes contract.
static func _push_bands(g: _Ghost, band: Dictionary, color: Color) -> void:
	var outers: Array[PackedVector2Array] = band["outers"]
	var holes: Array = band["holes"]
	for i in outers.size():
		var inner: Array = holes[i] if i < holes.size() else []
		g.push(SvgFlatten.bridged_polygon(outers[i], inner), color)
