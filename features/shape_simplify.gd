class_name ShapeSimplify
extends RefCounted
## Simplify Shapes -- reduces a selected grid face's vertex count while keeping its form, letting
## curved edges carry the detail the deleted vertices used to carry. Pure static logic, no UI, no
## history; `plan()` drives both the live canvas ghost and `apply()`, the same discipline
## ShapeSubtract uses so a preview and its commit can never describe different geometry.
## See .claude/docs/SIMPLIFY.md.
##
## THE DEFINING CHOICE: this rewrites each face's loop IN PLACE. It does not mint a replacement the
## way hull_faces/ShapeSubtract.apply do, because AnchorReduce keeps every surviving anchor's
## position byte-exact -- so a survivor maps straight back to the vertex id it came from, unmoved.
## That preserves for free everything a mint-and-delete has to hand-donate or drop: the face id,
## `name`, side tags, `use_parent_name`, z-slot, layer, fill/gradient/stroke/pattern/`tint_target`,
## `hole_of`/`part_of` links, and the live canvas selection. It also means NO vertex ever moves, so
## snap_decimal's 0.1 grid is not involved at all.
##
## Deliberately NOT built on BezierFit (which RingRefit wraps): its all-corner fast path returns a
## hand-authored polygon byte-identical, and `_effective_tolerance` caps the caller's tolerance at
## 10% of the bbox diagonal -- between them, the two traps make "simplify this polygon harder" a
## no-op. AnchorReduce has neither.

## Max-drift tolerance in grid CELLS at strength 0% and 100%. Log-mapped between, since the useful
## span is two orders of magnitude (MIN is well under a texel at any sane px_per_cell; MAX visibly
## restyles a shape).
const MIN_TOL := 0.01
const MAX_TOL := 2.0
const DEFAULT_STRENGTH := 30.0
## Tolerance fallbacks tried, in order, when the reduced loop comes back self-crossing.
const RETRY_FRACTIONS: Array[float] = [1.0, 0.5, 0.25]
## A loop bigger than this is skipped with a warning rather than reduced, because the plan re-runs
## on every debounced slider tick. AnchorReduce.MAX_EVIDENCE is what makes the cost LINEAR in the
## anchor count (~0.5ms per anchor, tools/bench_simplify.gd); before it existed this ceiling let a
## single face freeze the editor for 21 seconds per tick rather than the ~1s it now costs.
const MAX_ANCHORS := 2000


## Strength (0..100, what the panel's slider shows) -> max-drift tolerance in grid cells.
## ShapeSubtractPanel._slider_to_area's log map, living here rather than in the panel so `plan()`
## and the readout can never disagree about what a strength means.
static func tolerance_for(strength: float) -> float:
	var t := clampf(strength, 0.0, 100.0) / 100.0
	return exp(lerp(log(MIN_TOL), log(MAX_TOL), t))


## How many of `face_ids` could be simplified at all -- the CHEAP enablement gate, with no geometry
## work, because editor_shell calls it on every SelectionModel.changed emission and Shape-mode
## click-select emits once PER id. `plan()` is the precise form.
static func eligible_count(doc: AssetDocument, face_ids: Array[int]) -> int:
	if doc == null or doc.is_svg():
		return 0
	var n := 0
	for fid in face_ids:
		if _is_target(doc, fid):
			n += 1
	return n


## Total loop length across the faces of `face_ids` that could be simplified -- the cost driver of a
## plan (AnchorReduce runs ~0.5ms per anchor), so a caller planning over a WHOLE document can decline
## before paying for it. `eligible_count`'s sibling, and as cheap: no geometry work.
static func eligible_anchor_total(doc: AssetDocument, face_ids: Array[int]) -> int:
	if doc == null or doc.is_svg():
		return 0
	var n := 0
	for fid in face_ids:
		if _is_target(doc, fid):
			n += doc.faces.get_face(fid).loop.size()
	return n


## Eligible to be simplified. LOOSER than ShapeSubtract._is_target/hull_candidate_faces, because
## nothing is minted and nothing is deleted: a Hole face and a compound `part_of` part are ordinary
## faces with their own loops, and Shape mode selects them alongside their parent, so both are fair
## game. Refused: a Border (its loop is index-parallel to its parent's, so shortening it desyncs it
## forever), a Shape Component master or instance (an instance's geometry is rewritten from its
## master every tick), a locked layer, and a loop with nothing to spare (a triangle is already
## minimal).
static func _is_target(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 4:
		return false
	if f.border_of != -1 or f.component_master or f.instance_of != -1:
		return false
	if doc.layers.is_locked(f.layer):
		return false
	return true


## "" when the selection is runnable, else a short human-readable reason the PANEL shows verbatim.
## THE shared predicate -- `plan` calls it and `apply` re-checks it. A reason STRING rather than a
## bool, ShapeSubtract.refusal's own deviation from split_candidate_face: a greyed-out button cannot
## say that every pick happens to be a Border.
static func refusal(doc: AssetDocument, face_ids: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "Simplify needs a grid asset"
	if face_ids.is_empty():
		return "Select 1+ shapes to simplify"
	if eligible_count(doc, face_ids) < 1:
		return "Nothing to simplify -- the picks are locked, Borders, Components, or already minimal"
	return ""


## PURE -- never mutates `doc`, pushes no history. Drives the live ghost AND Apply.
##
## Returns {"refusal": String, "strength": float, "tolerance": float, "changed": bool,
## "faces": Array[Dictionary], "shapes": int, "before": int, "after": int, "curved": int,
## "straight": int, "pinned": int, "refused": int, "blocked": int, "skipped_large": int,
## "borders_frozen": int,
## "rings": Array[PackedVector2Array], "colors": PackedColorArray, "hidden": PackedInt32Array}.
## Each faces[i] is {"fid": int, "keep": PackedInt32Array (source loop indices, ascending),
## "source_size": int (the loop length the plan was built against, re-checked by apply),
## "in_handles": PackedVector2Array, "out_handles": PackedVector2Array (both parallel to "keep"),
## "ring": PackedVector2Array (the sampled result, what the ghost draws)}.
##
## A face whose loop does not actually shrink NEVER enters "faces" -- that alone is the no-op guard,
## ShapeSubtract's own rule, and it is what keeps an already-minimal shape from being pointlessly
## rewritten (which would strip its edges' names and force its Border to freeze for nothing).
static func plan(doc: AssetDocument, face_ids: Array[int], strength: float) -> Dictionary:
	return plan_tol(doc, face_ids, tolerance_for(strength), strength)


## `plan` at an ABSOLUTE max-drift `tol` in grid cells instead of a 0-100 strength -- for a caller
## whose tolerance comes from somewhere the strength map cannot express (FitCanvas derives it from
## the target frame's texel size, and needs up to several cells where MAX_TOL stops at 2). Same
## dictionary as `plan`; "strength" is `strength` as passed (-1 when the caller has none).
static func plan_tol(doc: AssetDocument, face_ids: Array[int], tol: float,
		strength: float = -1.0) -> Dictionary:
	var out := {
		"refusal": "", "strength": strength, "tolerance": tol, "changed": false,
		"faces": [] as Array[Dictionary], "shapes": 0, "before": 0, "after": 0,
		"curved": 0, "straight": 0, "pinned": 0, "refused": 0, "blocked": 0,
		"skipped_large": 0, "borders_frozen": 0,
		"rings": [] as Array[PackedVector2Array], "colors": PackedColorArray(),
		"hidden": PackedInt32Array(),
	}
	out["refusal"] = refusal(doc, face_ids)
	if not String(out["refusal"]).is_empty():
		return out

	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var borders := TopologyOps.borders_by_parent(doc)
	# Vertex pairs an ACCEPTED face has already reserved as a brand-new side. `apply` commits face by
	# face, so a pair claimed here does not exist yet when a later face is planned and find_between
	# cannot see it -- without this, two welded neighbours both collapsing onto the same new side
	# would each write their own bow onto one edge, and whichever applied last would win.
	var claimed: Dictionary[Vector2i, bool] = {}
	var by_fid: Dictionary[int, Dictionary] = {}
	for fid in face_ids:
		if not _is_target(doc, fid) or by_fid.has(fid):
			continue
		var f := doc.faces.get_face(fid)
		if f.loop.size() > MAX_ANCHORS:
			out["skipped_large"] = int(out["skipped_large"]) + 1
			continue
		var entry := _plan_face(doc, f, fid, tol, out, claimed)
		if entry.is_empty():
			continue
		by_fid[fid] = entry
		(out["faces"] as Array[Dictionary]).append(entry)
		out["shapes"] = int(out["shapes"]) + 1
		out["before"] = int(out["before"]) + f.loop.size()
		out["after"] = int(out["after"]) + (entry["keep"] as PackedInt32Array).size()
		if borders.has(fid):
			out["borders_frozen"] = int(out["borders_frozen"]) + 1

	out["changed"] = not (out["faces"] as Array[Dictionary]).is_empty()
	if bool(out["changed"]):
		_build_ghost(doc, by_fid, cutting, out)
	return out


## One face's reduction, or {} when it does not shrink / cannot be made simple. Counters on `out`
## are advanced in place.
static func _plan_face(doc: AssetDocument, f: FaceData, fid: int, tol: float,
		out: Dictionary, claimed: Dictionary[Vector2i, bool]) -> Dictionary:
	var sp := face_subpath(doc, f)
	if sp == null:
		return {}
	var pinned := _pinned_indices(doc, f, fid)
	var n := f.loop.size()
	var rejected := false  # a real reduction existed, but its loop self-crossed
	var blocked := false   # ... or it would have written over a neighbouring shape's own edge
	for frac in RETRY_FRACTIONS:
		# seed_tangents ON: every grid shape is authored out of STRAIGHT edges, which carry no
		# handle to widen -- without a seed the reducer could only ever collapse one into a coarser
		# polygon, never into the curves this feature exists to produce.
		var res := AnchorReduce.reduce(sp, tol * frac, pinned, true)
		# RETRY_FRACTIONS only ever TIGHTENS, so a tolerance that removed nothing guarantees every
		# later one removes nothing either. Stopping here is not a refusal -- the shape simply has
		# no slack at this strength -- and counting it as one made the panel warn "would self-cross"
		# about, for instance, a plain square.
		if not bool(res["changed"]):
			break
		var keep: PackedInt32Array = res["keep"]
		if keep.size() >= n or keep.size() < 3:
			continue
		var reduced := _subpath_of(sp, res)
		var ring := RingRefit.sample_ring(reduced)
		# The hard invariant: a self-crossing loop is rejected by the canvas's own ear clipping, so
		# the face would silently lose its fill while its outline kept drawing. RingRefit
		# .is_simple_ring IS that ear clipping, never a separate test that could disagree with it.
		# See CLAUDE.md "Face polygons are tessellated and triangulated once".
		if not RingRefit.is_simple_ring(ring):
			rejected = true
			continue
		if _hijacks_a_foreign_edge(doc, f, keep, claimed):
			blocked = true
			continue
		_claim_new_sides(f, keep, claimed)
		out["pinned"] = int(out["pinned"]) + pinned.size()
		_count_sides(sp, res, out)
		return {
			"fid": fid, "keep": keep, "source_size": n,
			"in_handles": res["in_handles"], "out_handles": res["out_handles"],
			"ring": ring,
		}
	if blocked:
		out["blocked"] = int(out["blocked"]) + 1
	elif rejected:
		out["refused"] = int(out["refused"]) + 1
	return {}


## True when collapsing to `keep` would make two survivors adjacent that are ALREADY joined by an
## edge this face does not own -- a welded neighbour's own side.
##
## `apply` resolves each new side through `find_between`, which would hand back that neighbour's
## edge and bow it, silently deforming a shape the user never selected (and which is not in the
## plan, so no ghost ever showed it). Minting a second, coincident edge instead is no better:
## `find_between` returns the FIRST id for a pair, so every reader would keep resolving the
## neighbour's straight one and THIS face would draw the wrong boundary. Both survivors are by
## definition kept, so no tearing-out can free the pair either -- the only safe answer is to refuse
## this candidate and let the caller retry at a tighter tolerance, which usually stops the run from
## collapsing that far in the first place.
static func _hijacks_a_foreign_edge(doc: AssetDocument, f: FaceData, keep: PackedInt32Array,
		claimed: Dictionary[Vector2i, bool]) -> bool:
	var n := f.loop.size()
	var m := keep.size()
	for i in m:
		var a := int(keep[i])
		var b := int(keep[(i + 1) % m])
		if (a + 1) % n == b:
			continue  # an existing side of this very face, not a newly created one
		var va := int(f.loop[a])
		var vb := int(f.loop[b])
		if doc.edges.find_between(va, vb) != -1 or claimed.has(_pair_key(va, vb)):
			return true
	return false


## Records every brand-new side this accepted face will mint, so a later face in the same plan
## cannot reserve the same pair. See `claimed` in `plan`.
static func _claim_new_sides(f: FaceData, keep: PackedInt32Array,
		claimed: Dictionary[Vector2i, bool]) -> void:
	var n := f.loop.size()
	var m := keep.size()
	for i in m:
		var a := int(keep[i])
		var b := int(keep[(i + 1) % m])
		if (a + 1) % n == b:
			continue
		claimed[_pair_key(int(f.loop[a]), int(f.loop[b]))] = true


## EdgeStore._pair_key's rule -- order-independent, so a side claimed one way round is still found
## when the other face walks it the other way.
static func _pair_key(va: int, vb: int) -> Vector2i:
	return Vector2i(mini(va, vb), maxi(va, vb))


## Loop indices whose vertex must survive whatever the tolerance says. This is also what makes
## deletion safe in `apply`: a droppable vertex is, by construction, used by exactly this face and
## exactly its own two incident edges, so it can be removed with no orphan check anywhere.
static func _pinned_indices(doc: AssetDocument, f: FaceData, fid: int) -> Dictionary[int, bool]:
	var pinned: Dictionary[int, bool] = {}
	for i in f.loop.size():
		var vid := int(f.loop[i])
		# Shared with another shape -- dropping it would tear a welded neighbour open.
		if doc.faces.using_vertex(vid).size() > 1:
			pinned[i] = true
			continue
		# A Line's own chain rides on the same vertex store (.claude/docs/LINES.md).
		if not doc.lines.using_vertex(vid).is_empty():
			pinned[i] = true
			continue
		# More than this loop's own two sides meet here.
		if doc.edges.using_vertex(vid).size() > 2:
			pinned[i] = true
			continue
		# An explicit per-vertex colour override (.claude/docs/VERTEX_COLORS.md) -- dropping the
		# vertex would silently lose paint the user placed by hand.
		if doc.vertices.has_color(vid):
			pinned[i] = true
	# A face whose every vertex is pinned is untouchable, which _plan_face detects as "no change".
	return pinned


## The face's boundary as a closed SvgSubpath in grid-cell space: anchors at the loop's own vertex
## positions, handles read off each side's edge. A QUAD side is degree-elevated to cubic inline
## (the same 2/3-of-the-way formula EdgeData.set_kind_converted uses) rather than by CALLING that
## function, which mutates the edge and clears its `extra_cp*` force handles. Controls come from
## `abs_controls`, so the extras ARE folded in and the reduction measures against the curve that is
## actually drawn. Public for the tests.
static func face_subpath(doc: AssetDocument, f: FaceData) -> SvgSubpath:
	var n := f.loop.size()
	if n < 3:
		return null
	var pos := PackedVector2Array()
	for vid in f.loop:
		pos.append(doc.vertices.get_pos(int(vid)))
	var outs := PackedVector2Array()
	var ins := PackedVector2Array()
	outs.resize(n)
	ins.resize(n)
	for i in n:
		var j := (i + 1) % n
		var c := side_controls(doc, int(f.loop[i]), int(f.loop[j]), pos[i], pos[j])
		outs[i] = c[0] - pos[i]
		ins[j] = c[1] - pos[j]
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		sp.add_anchor(pos[i], ins[i], outs[i])
	return sp


## The two ABSOLUTE cubic control points of the side running `va` -> `vb`, in that walk direction.
## A straight side (or a missing edge) returns the endpoints themselves, i.e. zero handles -- which
## is exactly what makes a collinear run collapse through the reducer's ordinary path with no
## special case.
static func side_controls(doc: AssetDocument, va: int, vb: int, pa: Vector2,
		pb: Vector2) -> PackedVector2Array:
	var eid := doc.edges.find_between(va, vb)
	if eid == -1:
		return PackedVector2Array([pa, pb])
	var e := doc.edges.get_edge(eid)
	if e == null or not e.is_curved():
		return PackedVector2Array([pa, pb])
	var e_pa := doc.vertices.get_pos(e.a)
	var e_pb := doc.vertices.get_pos(e.b)
	var ctrl := e.abs_controls(e_pa, e_pb)
	var c0 := e_pa
	var c1 := e_pb
	if ctrl.size() == 1:
		# QUAD -> CUBIC degree elevation: both cubic controls sit 2/3 of the way to the quadratic's
		# single control. Exact -- the drawn curve does not move.
		c0 = e_pa + (ctrl[0] - e_pa) * (2.0 / 3.0)
		c1 = e_pb + (ctrl[0] - e_pb) * (2.0 / 3.0)
	elif ctrl.size() >= 2:
		c0 = ctrl[0]
		c1 = ctrl[1]
	if va == e.a:
		return PackedVector2Array([c0, c1])
	return PackedVector2Array([c1, c0])  # the edge is stored backwards relative to this walk


## The reduced subpath, for sampling. Anchors are the survivors' ORIGINAL positions.
static func _subpath_of(sp: SvgSubpath, res: Dictionary) -> SvgSubpath:
	var keep: PackedInt32Array = res["keep"]
	var ins: PackedVector2Array = res["in_handles"]
	var outs: PackedVector2Array = res["out_handles"]
	var o := SvgSubpath.new()
	o.closed = true
	for i in keep.size():
		o.add_anchor(sp.anchors[int(keep[i])], ins[i], outs[i])
	return o


## Counts how many sides the result stores curved vs straight, for the panel readout.
static func _count_sides(sp: SvgSubpath, res: Dictionary, out: Dictionary) -> void:
	var keep: PackedInt32Array = res["keep"]
	var ins: PackedVector2Array = res["in_handles"]
	var outs: PackedVector2Array = res["out_handles"]
	var m := keep.size()
	for i in m:
		var j := (i + 1) % m
		var p0 := sp.anchors[int(keep[i])]
		var p1 := sp.anchors[int(keep[j])]
		if RingRefit.is_flat_segment(p0, p0 + outs[i], p1 + ins[j], p1):
			out["straight"] = int(out["straight"]) + 1
		else:
			out["curved"] = int(out["curved"]) + 1


## Fills `out`'s ghost arrays: one already-bridged ring per drawn shape, its fill colour, and the
## face ids the canvas must hard-SKIP while the ghost stands in for them.
##
## A planned face that is itself a cutting Hole gets NO ring of its own -- its PARENT is drawn
## instead, bridged against the hole's new ring, because a hole is transparent and a ghost of it
## would paint nothing while the parent kept showing its old cutout.
static func _build_ghost(doc: AssetDocument, by_fid: Dictionary[int, Dictionary],
		cutting: Dictionary, out: Dictionary) -> void:
	var draw_ids: Array[int] = []
	for key in by_fid.keys():
		var fid := int(key)
		var f := doc.faces.get_face(fid)
		var target: int = f.hole_of if (f.hole_of != -1 and _is_cutting(doc, fid, cutting)) else fid
		if not draw_ids.has(target):
			draw_ids.append(target)
	var rings: Array[PackedVector2Array] = []
	var colors := PackedColorArray()
	var hidden := PackedInt32Array()
	for fid in draw_ids:
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 3:
			continue
		var outer := _ring_for(doc, fid, f, by_fid)
		var holes: Array[PackedVector2Array] = []
		for hid in (cutting.get(fid, []) as Array):
			var hf := doc.faces.get_face(int(hid))
			if hf == null or hf.loop.size() < 3:
				continue
			holes.append(_ring_for(doc, int(hid), hf, by_fid))
			hidden.append(int(hid))
		rings.append(outer if holes.is_empty() else SvgFlatten.bridged_polygon(outer, holes))
		colors.append(f.fill)
		hidden.append(fid)
	out["rings"] = rings
	out["colors"] = colors
	out["hidden"] = hidden


## The planned ring when this face is part of the plan, else its current sampled boundary.
static func _ring_for(doc: AssetDocument, fid: int, f: FaceData,
		by_fid: Dictionary[int, Dictionary]) -> PackedVector2Array:
	if by_fid.has(fid):
		return by_fid[fid]["ring"]
	return FaceBoundarySampler.face_polygon(doc, f)


static func _is_cutting(doc: AssetDocument, fid: int, cutting: Dictionary) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.hole_of == -1:
		return false
	return (cutting.get(f.hole_of, []) as Array).has(fid)


## Commits `p` onto `doc`. One caller, inside a single begin_change/end_change pair, so the whole
## batch is exactly one undo step however many faces it touched.
##
## All-or-nothing, SvgWeld.apply's rule: every fid is re-validated BEFORE anything is mutated, and
## the whole plan is rejected rather than partially applied if one has gone away.
## Returns {"faces": Array[int] (touched), "dropped": int (vertices removed)}.
static func apply(doc: AssetDocument, p: Dictionary) -> Dictionary:
	var empty := {"faces": [] as Array[int], "dropped": 0}
	if not String(p.get("refusal", "")).is_empty():
		return empty
	var entries: Array = p.get("faces", [])
	if entries.is_empty():
		return empty
	for entry in entries:
		var f := doc.faces.get_face(int(entry["fid"]))
		if f == null or f.loop.size() != int(entry["source_size"]):
			return empty

	var touched: Array[int] = []
	var dropped := 0
	for entry in entries:
		dropped += _apply_face(doc, entry)
		touched.append(int(entry["fid"]))
	return {"faces": touched, "dropped": dropped}


## Rewrites ONE face's loop in place. Returns how many vertices it removed.
static func _apply_face(doc: AssetDocument, entry: Dictionary) -> int:
	var fid := int(entry["fid"])
	var f := doc.faces.get_face(fid)
	var old_loop := f.loop
	var n := old_loop.size()
	var keep: PackedInt32Array = entry["keep"]
	var ins: PackedVector2Array = entry["in_handles"]
	var outs: PackedVector2Array = entry["out_handles"]
	var m := keep.size()
	if m < 3 or m >= n:
		return 0
	for i in keep:
		if int(i) < 0 or int(i) >= n:
			return 0

	var alive: Dictionary[int, bool] = {}
	for i in keep:
		alive[int(i)] = true

	# 1. Tear out every side that spans a dropped vertex. Safe without an owner check: a dropped
	#    vertex is pinned out of the plan unless it belongs to this face alone and carries exactly
	#    its own two sides, so neither the vertex nor these edges are shared with anything.
	var doomed_edges: Array[int] = []
	for i in m:
		var a := int(keep[i])
		var b := int(keep[(i + 1) % m])
		if (a + 1) % n == b:
			continue  # adjacent survivors -- this side is untouched
		var t := a
		while t != b:
			var u := (t + 1) % n
			var eid := doc.edges.find_between(int(old_loop[t]), int(old_loop[u]))
			if eid != -1 and not doomed_edges.has(eid):
				doomed_edges.append(eid)
			t = u
	for eid in doomed_edges:
		doc.edges.remove(eid)

	# 2. The new loop, in the survivors' own vertex ids -- never FaceData.loop directly, or
	#    FaceStore's _by_vertex index is stranded (CLAUDE.md "using_vertex is O(result) in BOTH
	#    stores").
	var new_loop := PackedInt32Array()
	for i in keep:
		new_loop.append(int(old_loop[int(i)]))
	doc.faces.set_loop(fid, new_loop)

	# 3. One edge per new side, carrying the widened handles.
	for i in m:
		var a := int(keep[i])
		var b := int(keep[(i + 1) % m])
		var va := int(old_loop[a])
		var vb := int(old_loop[b])
		var pa := doc.vertices.get_pos(va)
		var pb := doc.vertices.get_pos(vb)
		var c0 := pa + outs[i]
		var c1 := pb + ins[(i + 1) % m]
		if (a + 1) % n == b and _unchanged_side(doc, va, vb, pa, pb, c0, c1):
			continue  # the original edge already draws this exact curve -- leave it alone, name,
			          # hidden flag, extra_cp* and all
		_write_side(doc, f.layer, va, vb, pa, pb, c0, c1)

	# 4. The dropped vertices, now referenced by nothing.
	var removed := 0
	for i in n:
		if alive.has(i):
			continue
		doc.vertices.remove(int(old_loop[i]))
		removed += 1
	return removed


## True when the live edge between `va` and `vb` already carries exactly these control points, so
## rewriting it would only discard its name/hidden flag/force handles for nothing.
static func _unchanged_side(doc: AssetDocument, va: int, vb: int, pa: Vector2, pb: Vector2,
		c0: Vector2, c1: Vector2) -> bool:
	var cur := side_controls(doc, va, vb, pa, pb)
	return cur[0].is_equal_approx(c0) and cur[1].is_equal_approx(c1)


## Stores one side. Reuses the edge `find_between` already returns for this pair when there is one
## -- that is the edge every reader (FaceBoundarySampler, CanvasView, the bake) will resolve for
## this side, so writing the curve anywhere else would draw the wrong bow. Otherwise mints a fresh
## one. Writes `curve`/`cp1`/`cp2` directly, RingRefit.mint_loop's route -- NOT set_kind_converted,
## which re-derives handles from a chord we already know exactly.
static func _write_side(doc: AssetDocument, layer: int, va: int, vb: int, pa: Vector2, pb: Vector2,
		c0: Vector2, c1: Vector2) -> void:
	var eid := doc.edges.find_between(va, vb)
	if eid == -1:
		eid = doc.edges.add(va, vb, layer)
	var e := doc.edges.get_edge(eid)
	if e == null:
		return
	e.extra_cp1 = []
	e.extra_cp2 = []
	if RingRefit.is_flat_segment(pa, c0, c1, pb):
		e.curve = EdgeData.CurveKind.STRAIGHT
		e.cp1 = Vector2.ZERO
		e.cp2 = Vector2.ZERO
		return
	e.curve = EdgeData.CurveKind.CUBIC
	if e.a == va:
		e.cp1 = c0 - pa
		e.cp2 = c1 - pb
	else:
		e.cp1 = c1 - pb  # the edge is stored backwards relative to this side's walk
		e.cp2 = c0 - pa
