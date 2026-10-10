class_name ShapeSimplify
extends RefCounted
## Simplify Shapes -- reduces a selected grid face's vertex count while keeping its form, letting
## curved edges carry the detail the deleted vertices used to carry. Pure static logic, no UI, no
## history; `plan()` drives both the live canvas ghost and `apply()`, the same discipline
## ShapeSubtract uses so a preview and its commit can never describe different geometry.
## See .claude/docs/SIMPLIFY.md.
##
## THE DEFINING CHOICE: this rewrites each face's loop IN PLACE. It does not mint a replacement the
## way hull_faces/ShapeSubtract.apply do, because CurveReduce keeps every surviving anchor's
## position byte-exact -- so a survivor maps straight back to the vertex id it came from, unmoved.
## That preserves for free everything a mint-and-delete has to hand-donate or drop: the face id,
## `name`, side tags, `use_parent_name`, z-slot, layer, fill/gradient/outline/pattern/`tint_target`,
## `part_of` links, and the live canvas selection. It also means NO vertex ever moves, so
## snap_decimal's 0.1 grid is not involved at all.
##
## The reducer is `features/curve_reduce.gd` (`CurveReduce`) -- see that file for WHY it replaced
## the old greedy reducer (kinks, rounded corners, index-order placement) and for the two-phase
## build()/at() split a `Cache` here rides on.
##
## Deliberately NOT built on BezierFit (which RingRefit wraps): its all-corner fast path returns a
## hand-authored polygon byte-identical, and `_effective_tolerance` caps the caller's tolerance at
## 10% of the bbox diagonal -- between them, the two traps make "simplify this polygon harder" a
## no-op. CurveReduce has neither.
##
## A HOLED face (`FaceData.holes`, HOLES.md) simplifies PER RING: every ring of `FaceData.rings()` with 4+ vertices
## is reduced on its own (a plan entry per ring, `"slot"` = its position, 0 the outer) and written back with
## `FaceStore.set_ring`, so a hole keeps its vertex ids too. The rings of one face must still describe a region
## afterwards -- every hole inside the outer, none over another -- so a combination that fails
## (`_keep_rings_valid`) drops entries until it holds.

## Max-drift tolerance in grid CELLS at strength 0% and 100%, for a document at
## REF_PX_PER_CELL. Log-mapped between, since the useful span is two orders of magnitude (MIN is well
## under a texel at any sane px_per_cell; MAX visibly restyles a shape).
const MIN_TOL := 0.01
const MAX_TOL := 2.0
## The px_per_cell MIN_TOL/MAX_TOL are stated at (SettingsKeys.DEFAULT_PX_PER_CELL). A document at any
## other density scales them by REF / px_per_cell, so a strength means the same drift in EXPORT
## PIXELS on every asset -- see `tolerance_for`.
const REF_PX_PER_CELL := 16.0
const DEFAULT_STRENGTH := 30.0
## Tolerance fallbacks tried, in order, when the reduced loop comes back self-crossing. Each rung is
## a cheap `CurveReduce.at()` REPLAY of an already-built Sequence rather than a fresh reducer run, but
## `RingRefit.is_simple_ring`'s own ear-clipping check is NOT cheap and runs once per rung attempted
## -- kept at the old system's 3-rung granularity (not the finer ladder an earlier draft of this
## feature shipped with) because a whole-selection plan over hundreds of self-crossing-prone faces
## multiplies whichever rung count is here, and a 7-rung ladder measured seconds slower per debounced
## tick on a large real asset than this was worth (2026-09-22, see the same regression note on
## DEBOUNCE_SEC below).
const RETRY_FRACTIONS: Array[float] = [1.0, 0.5, 0.25]
## A loop bigger than this is skipped with a warning rather than reduced -- only a guard against one
## pathological face (~18 s cold at this size). The cost is LINEAR in anchors (~0.9 ms each cold,
## 1k..16k measured with tools/bench_simplify.gd, 2026-09-26), so one big face costs what the same
## anchors split over many faces do, and LIVE_PREVIEW_ANCHOR_BUDGET below is the real guard on a
## selection. It was 2000, which left a dense traced path unsimplifiable once SvgToGrid stopped
## reducing on its own (.claude/docs/SVG_ASSETS.md "The pipeline").
const MAX_ANCHORS := 20000
## Above this many total anchors across a selection, `editor_shell` skips the LIVE preview (no
## `plan()` call, no ghost) while the panel is open, and runs `plan()`/`apply()` only when the user
## actually presses Apply -- a deliberate one-time wait, not a live-dragging freeze.
## `ShapeSimplify.eligible_anchor_total` is the cheap check this budget is compared against.
## Measured on maga5_grid (298 faces / 3.3k anchors, the real asset this was tuned on, 2026-09-22):
## ~1.4s for the FIRST tick (every face's cold `CurveReduce.build()`), ~0.3s per warm tick after.
## That scales roughly linearly, so this budget keeps a first tick under ~3.5s. An earlier value of
## 1500 was set while `_build_ghost` still bridged + ear-clipped a whole holed parent every tick (4 of
## a 4.8s plan) -- once that was fixed it only blocked the preview the user was asking for.
const LIVE_PREVIEW_ANCHOR_BUDGET := 8000


## Memoizes CurveReduce.build() per face across debounced slider ticks, so only the FIRST tick after
## a geometry change pays the full reducer cost -- every tick after that is `CurveReduce.at()`'s O(k)
## replay. Owned by the caller (editor_shell keeps one per Simplify-panel session, discarded on
## close); `plan()`/`plan_tol()` work identically without one, just cold every call (FitCanvas's own
## whole-document plans use a single `plan_tol` call each, so a cache would buy them nothing).
class Cache extends RefCounted:
	var _entries: Dictionary = {}  # Vector2i (fid, ring slot) -> {"sig": String, "seq": CurveReduce.Sequence}

	## Builds fresh only when ring `key` (`Vector2i(fid, slot)`)'s geometry/pins/forbidden set actually changed since the last
	## call, or the memoized Sequence was built to a smaller `cap` than this call needs; otherwise
	## returns it untouched. `cap` is the loosest tolerance the caller may ever replay at (the
	## document's own 100% strength, which depends on its px_per_cell), so one build covers the slider.
	func get_or_build(key: Vector2i, sp: SvgSubpath, pinned: Dictionary,
			forbidden: Dictionary, cap: float) -> CurveReduce.Sequence:
		var sig := _signature(sp, pinned, forbidden)
		var hit: Dictionary = _entries.get(key, {})
		if String(hit.get("sig", "")) == sig and (hit["seq"] as CurveReduce.Sequence).cap >= cap:
			return hit["seq"]
		var seq := CurveReduce.build(sp, pinned, forbidden, cap)
		_entries[key] = {"sig": sig, "seq": seq}
		return seq

	static func _signature(sp: SvgSubpath, pinned: Dictionary, forbidden: Dictionary) -> String:
		var parts := PackedStringArray()
		for i in sp.anchors.size():
			var a: Vector2 = sp.anchors[i]
			var ih: Vector2 = sp.in_handles[i]
			var oh: Vector2 = sp.out_handles[i]
			parts.append("%.5f,%.5f,%.5f,%.5f,%.5f,%.5f" % [a.x, a.y, ih.x, ih.y, oh.x, oh.y])
		var pk := pinned.keys()
		pk.sort()
		parts.append("p:" + ",".join(pk.map(func(x): return str(x))))
		var fk: Array = forbidden.keys()
		fk.sort_custom(func(a, b): return a.x < b.x or (a.x == b.x and a.y < b.y))
		parts.append("f:" + ",".join(fk.map(func(v): return str(v))))
		return "|".join(parts)


## Strength (0..100, what the panel's slider shows) -> max-drift tolerance in grid cells, for a
## document at `px_per_cell`. ShapeSubtractPanel._slider_to_area's log map, living here rather than in
## the panel so `plan()` and the readout can never disagree about what a strength means.
##
## Scaled by REF_PX_PER_CELL / px_per_cell, i.e. the tolerance is really a drift in EXPORT PIXELS
## (0.16px .. 32px). That is the invariant `SvgToGrid`/`TopologyOps.scale_grid_up` already rely on --
## coordinates ×N with px_per_cell ÷N draws and bakes the same art -- so simplifying a ×16 converted
## asset now does exactly what simplifying its unscaled original would. In plain cells it did not:
## maga5_grid (1 px/cell) got 1/16 of the intended effect, 60% dropping ~10% of its vertices
## (2026-09-23). A document at the default 16 px/cell is unchanged.
static func tolerance_for(strength: float, px_per_cell: float = REF_PX_PER_CELL) -> float:
	var t := clampf(strength, 0.0, 100.0) / 100.0
	return exp(lerp(log(MIN_TOL), log(MAX_TOL), t)) * (REF_PX_PER_CELL / maxf(px_per_cell, 1.0))


## The curve-sampling density (SvgSubpath.sample's `unit`) for a planned ring -- what the simple-ring
## check ear-clips and the ghost draws. RingRefit.SAMPLE_UNIT at REF_PX_PER_CELL, scaled by the same
## px_per_cell ratio `tolerance_for` uses, so a ×16 converted asset is sampled like its unscaled
## original. Sampling it at the plain per-CELL unit gave maga5_grid (1 px/cell) ~106k ring points per
## tick: ear clipping them was two thirds of every warm preview tick, and the canvas re-projected
## them all on every redraw while the ghost was up (2026-09-23).
static func sample_unit_for(px_per_cell: float) -> float:
	return RingRefit.SAMPLE_UNIT * maxf(px_per_cell, 1.0) / REF_PX_PER_CELL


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


## Total ring length (outer and holes) across the faces of `face_ids` that could be simplified -- the cost driver of a
## COLD plan, so a caller planning over a WHOLE document can decline before paying for it.
## `eligible_count`'s sibling, and as cheap: no geometry work.
static func eligible_anchor_total(doc: AssetDocument, face_ids: Array[int]) -> int:
	if doc == null or doc.is_svg():
		return 0
	var n := 0
	for fid in face_ids:
		if _is_target(doc, fid):
			for ring: PackedInt32Array in doc.faces.get_face(fid).rings():
				n += ring.size()
	return n


## Eligible to be simplified. LOOSER than ShapeSubtract._is_target/hull_candidate_faces, because
## nothing is minted and nothing is deleted: a compound `part_of` part is an ordinary
## face with its own loop, and Shape mode selects it alongside its primary, so it is fair
## game. Refused: a Shape Component master or instance (an instance's geometry is rewritten from its
## master every tick), a locked layer, and a face whose every ring has nothing to spare (a triangle is
## already minimal). A holed face is a target through its rings (`_plan_face`).
static func _is_target(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.component_master or f.instance_of != -1:
		return false
	var reducible := false
	for ring: PackedInt32Array in f.rings():
		if ring.size() >= 4:
			reducible = true
			break
	if not reducible:
		return false
	if doc.layers.is_locked(f.layer):
		return false
	return true


## "" when the selection is runnable, else a short human-readable reason the PANEL shows verbatim.
## THE shared predicate -- `plan` calls it and `apply` re-checks it. A reason STRING rather than a
## bool, ShapeSubtract.refusal's own deviation from split_candidate_face: a greyed-out button cannot
## say that every pick happens to be a Component.
static func refusal(doc: AssetDocument, face_ids: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "Simplify needs a grid asset"
	if face_ids.is_empty():
		return "Select 1+ shapes to simplify"
	if eligible_count(doc, face_ids) < 1:
		return "Nothing to simplify -- the picks are locked, Components, or already minimal"
	return ""


## PURE -- never mutates `doc`, pushes no history. Drives the live ghost AND Apply. Pass `cache`
## across repeated calls against the same selection (a slider drag) to make every tick after the
## first a cheap `CurveReduce.at()` replay instead of a fresh reduction.
##
## Returns {"refusal": String, "strength": float, "tolerance": float, "changed": bool,
## "faces": Array[Dictionary] (one per reduced ring), "shapes": int (faces touched), "before": int, "after": int, "curved": int,
## "straight": int, "corners": int, "pinned": int, "refused": int, "blocked": int,
## "skipped_large": int,
## "rings": Array[PackedVector2Array], "colors": PackedColorArray, "hidden": PackedInt32Array,
## "ring_fids": PackedInt32Array, "indices": Array[PackedInt32Array],
## "outlines": Array[PackedVector2Array], "dots_smooth": PackedVector2Array,
## "dots_corner": PackedVector2Array}.
## Each faces[i] is ONE RING's reduction {"fid": int, "slot": int (0 = the outer loop, k = hole k - 1),
## "keep": PackedInt32Array (source ring indices, ascending),
## "source_size": int (the ring length the plan was built against, re-checked by apply),
## "in_handles": PackedVector2Array, "out_handles": PackedVector2Array (both parallel to "keep"),
## "corners": PackedInt32Array (positions within "keep" that are corner survivors),
## "ring": PackedVector2Array (the sampled result, what the ghost draws), "sp": SvgSubpath}.
##
## A ring that does not actually shrink NEVER enters "faces" -- that alone is the no-op guard,
## ShapeSubtract's own rule, and it is what keeps an already-minimal shape from being pointlessly
## rewritten (which would strip its edges' names for nothing).
##
## `with_ghost` false skips building the ghost arrays (they stay empty) -- for a caller that only
## commits (Apply, FitCanvas), which never draws them.
static func plan(doc: AssetDocument, face_ids: Array[int], strength: float,
		cache: Cache = null, with_ghost: bool = true) -> Dictionary:
	var ppc := REF_PX_PER_CELL if doc == null else float(doc.px_per_cell)
	return plan_tol(doc, face_ids, tolerance_for(strength, ppc), strength, cache, with_ghost)


## `plan` at an ABSOLUTE max-drift `tol` in grid cells instead of a 0-100 strength -- for a caller
## whose tolerance comes from somewhere the strength map cannot express (FitCanvas derives it from
## the target frame's texel size, and needs up to several cells where MAX_TOL stops at 2). Same
## dictionary as `plan`; "strength" is `strength` as passed (-1 when the caller has none).
static func plan_tol(doc: AssetDocument, face_ids: Array[int], tol: float,
		strength: float = -1.0, cache: Cache = null, with_ghost: bool = true) -> Dictionary:
	var out := {
		"refusal": "", "strength": strength, "tolerance": tol, "changed": false,
		"faces": [] as Array[Dictionary], "shapes": 0, "before": 0, "after": 0,
		"curved": 0, "straight": 0, "corners": 0, "pinned": 0, "refused": 0, "blocked": 0,
		"skipped_large": 0,
		"rings": [] as Array[PackedVector2Array], "colors": PackedColorArray(),
		"hidden": PackedInt32Array(), "ring_fids": PackedInt32Array(),
		"indices": [] as Array[PackedInt32Array], "outlines": [] as Array[PackedVector2Array],
		"dots_smooth": PackedVector2Array(), "dots_corner": PackedVector2Array(),
	}
	out["refusal"] = refusal(doc, face_ids)
	if not String(out["refusal"]).is_empty():
		return out

	# The loosest tolerance this document's slider can reach -- a cached build covers it once and every
	# strength replays it. Never below `tol` itself (FitCanvas passes tolerances past 100%).
	var cache_cap := maxf(tolerance_for(100.0, float(doc.px_per_cell)), tol)
	# Vertex-index pairs an ACCEPTED face has already reserved as a brand-new side. `apply` commits
	# face by face, so a pair claimed here does not exist yet when a later face is planned and
	# find_between cannot see it -- folded into the NEXT face's own `forbidden` set so the reducer
	# simply never removes the anchor that would collide with it, rather than the whole face being
	# rejected wholesale after the fact.
	var claimed: Dictionary = {}  # Vector2i (vertex id pair) -> true
	# One census per visibility class (`seam_positions`): a face is held only by faces drawn like it.
	var seams: Dictionary[bool, Dictionary] = {
		true: seam_positions(doc, true), false: seam_positions(doc, false)}
	var by_fid: Dictionary[int, Array] = {}  # fid -> its ring entries (outer first)
	for fid in face_ids:
		if not _is_target(doc, fid) or by_fid.has(fid):
			continue
		var f := doc.faces.get_face(fid)
		var entries := _plan_face(doc, f, fid, tol, out, claimed, cache, cache_cap,
			seams[TopologyOps.face_visible(doc, fid)])
		if entries.is_empty():
			continue
		by_fid[fid] = entries
		out["shapes"] = int(out["shapes"]) + 1
		for entry in entries:
			(out["faces"] as Array[Dictionary]).append(entry)
			out["before"] = int(out["before"]) + int(entry["source_size"])
			out["after"] = int(out["after"]) + (entry["keep"] as PackedInt32Array).size()
			out["corners"] = int(out["corners"]) + (entry["corners"] as PackedInt32Array).size()

	out["changed"] = not (out["faces"] as Array[Dictionary]).is_empty()
	if bool(out["changed"]) and with_ghost:
		_build_ghost(doc, by_fid, out)
	return out


## One face's reductions: an entry per ring that shrinks and can be made simple (outer first), [] when none does.
## The counters on `out` and the sibling `claimed` pairs advance only for the rings that SURVIVE
## `_keep_rings_valid` (`_commit_entry`).
static func _plan_face(doc: AssetDocument, f: FaceData, fid: int, tol: float,
		out: Dictionary, claimed: Dictionary, cache: Cache, cache_cap: float, seams: Dictionary) -> Array[Dictionary]:
	var rings: Array[PackedInt32Array] = f.rings()
	var found: Array[Dictionary] = []
	for slot in rings.size():
		var ring := rings[slot]
		if ring.size() < 4:
			continue
		if ring.size() > MAX_ANCHORS:
			out["skipped_large"] = int(out["skipped_large"]) + 1
			continue
		var entry := _plan_ring(doc, fid, slot, ring, tol, out, claimed, cache, cache_cap, seams)
		if not entry.is_empty():
			found.append(entry)
	if found.is_empty():
		return found
	if rings.size() > 1:
		found = _keep_rings_valid(doc, rings, found, out)
	for entry in found:
		_commit_entry(entry, rings[int(entry["slot"])], out, claimed)
	return found


## What an ACCEPTED ring entry adds to the plan's counters, and the new sides it reserves for the faces planned after it.
static func _commit_entry(entry: Dictionary, ring: PackedInt32Array, out: Dictionary, claimed: Dictionary) -> void:
	_claim_new_sides(ring, entry["keep"], claimed)
	out["pinned"] = int(out["pinned"]) + int(entry["pins"])
	if bool(entry["blocked"]):
		out["blocked"] = int(out["blocked"]) + 1
	_count_sides(entry["sp"], entry, out)


## The rings of a HOLED face after `found` replaced some of them must still describe a region: every hole inside
## the outer, no two holes over each other (a hole near the rim, or two near each other, can cross once each moves
## up to the tolerance). Tries every planned ring, then the outer's alone, then the holes' alone, and keeps the
## first combination that holds -- none is the face as it was, valid by construction. Each dropped ring counts as
## refused.
static func _keep_rings_valid(doc: AssetDocument, rings: Array[PackedInt32Array], found: Array[Dictionary],
		out: Dictionary) -> Array[Dictionary]:
	var sample_unit := sample_unit_for(float(doc.px_per_cell))
	var outer_only: Array[Dictionary] = []
	var holes_only: Array[Dictionary] = []
	for entry in found:
		if int(entry["slot"]) == 0:
			outer_only.append(entry)
		else:
			holes_only.append(entry)
	var options: Array[Array] = [found]
	if not outer_only.is_empty() and not holes_only.is_empty():
		options.append(outer_only)
		options.append(holes_only)
	for option: Array in options:
		if _rings_hold(doc, rings, option, sample_unit):
			out["refused"] = int(out["refused"]) + found.size() - option.size()
			var kept: Array[Dictionary] = []
			kept.assign(option)
			return kept
	out["refused"] = int(out["refused"]) + found.size()
	return [] as Array[Dictionary]


## True when the face's rings, with `entries`' reduced rings swapped in, keep every hole inside the outer and apart.
## Only a hole whose own ring (or the outer) changed is tested -- an untouched pair was valid already.
static func _rings_hold(doc: AssetDocument, rings: Array[PackedInt32Array], entries: Array,
		sample_unit: float) -> bool:
	var sampled: Array[PackedVector2Array] = []
	var changed: Array[bool] = []
	sampled.resize(rings.size())
	changed.resize(rings.size())
	changed.fill(false)
	for entry: Dictionary in entries:
		var slot := int(entry["slot"])
		sampled[slot] = entry["ring"]
		changed[slot] = true
	for slot in rings.size():
		if not changed[slot]:
			sampled[slot] = ring_subpath(doc, rings[slot]).sample(sample_unit)
	var boxes: Array[Rect2] = []
	for ring in sampled:
		boxes.append(RegionBool.bbox(ring))
	for i in range(1, rings.size()):
		if changed[0] or changed[i]:
			var outside := absf(TopologyOps.signed_area(sampled[i])) - HoleFit.overlap_area(sampled[i], sampled[0])
			if outside > HoleFit.AREA_EPS:
				return false
		for j in range(1, i):
			if not (changed[i] or changed[j]) or not boxes[i].intersects(boxes[j]):
				continue
			if HoleFit.overlap_area(sampled[i], sampled[j]) > HoleFit.AREA_EPS:
				return false
	return true


## One ring's reduction, or {} when it does not shrink / cannot be made simple. `refused` on `out` advances in
## place; the other counters wait for `_commit_entry`.
##
## `forbidden` (anchor-INDEX pairs, CurveReduce.pair_key's currency) is built from every foreign edge
## already touching this loop's own vertices ONLY -- deliberately NOT folding `claimed` in here too,
## even though `claimed` is the same currency and reads just as naturally into `forbidden`. `claimed`
## changes on every `plan()` call that accepts a DIFFERENT set of faces (which strength alone decides,
## since a looser/tighter tolerance changes who gets accepted and in what order), and `forbidden` is
## exactly what `Cache` keys its memoized `CurveReduce.Sequence` on -- folding `claimed` in made the
## cache signature change on every single strength tick, so a converted-SVG asset with heavy vertex
## sharing (maga5_grid's own coincident/welded topology) rebuilt its ENTIRE selection from scratch on
## every debounced tick: a real regression measured at 1.3s -> 1.6s -> 2.5s per tick and climbing,
## freezing the editor for the length of a slider drag (2026-09-22, reported as "Apply hangs the
## app"). The STATIC foreign-edge set is safe to cache (it only changes when `doc.edges`/`f.loop`
## actually change, which the signature already tracks via `sp`); `claimed` is checked separately,
## AFTER replay, by `_hijacks_claimed` below -- reusing the RETRY_FRACTIONS ladder's existing cheap
## `at()`-replay backoff for the rare case a sibling face in the SAME plan call already reserved the
## exact pair this one's own reduction would also produce.
static func _plan_ring(doc: AssetDocument, fid: int, slot: int, ring: PackedInt32Array, tol: float,
		out: Dictionary, claimed: Dictionary, cache: Cache, cache_cap: float, seams: Dictionary) -> Dictionary:
	var sp := ring_subpath(doc, ring)
	if sp == null:
		return {}
	var pinned := _pinned_indices(doc, ring, fid, seams)
	var n := ring.size()
	var forbidden: Dictionary = _foreign_edge_pairs(doc, ring)
	var sample_unit := sample_unit_for(float(doc.px_per_cell))
	var seq: CurveReduce.Sequence = cache.get_or_build(Vector2i(fid, slot), sp, pinned, forbidden, cache_cap) \
		if cache != null else CurveReduce.build(sp, pinned, forbidden, tol)
	var cap: float = seq.cap
	var rejected := false  # a real reduction existed, but its loop self-crossed or hit a fresh claim
	for frac in RETRY_FRACTIONS:
		var t := minf(tol * frac, cap)
		var res := CurveReduce.at(seq, t)
		# RETRY_FRACTIONS only ever TIGHTENS `level`'s monotone prefix, so a tolerance that removed
		# nothing guarantees every later one removes nothing either. Stopping here is not a refusal --
		# the shape simply has no slack at this strength -- and counting it as one made the panel warn
		# "would self-cross" about, for instance, a plain square.
		if not bool(res["changed"]):
			break
		var keep: PackedInt32Array = res["keep"]
		if keep.size() >= n or keep.size() < 3:
			continue
		if _hijacks_claimed(ring, keep, claimed):
			rejected = true
			continue
		var reduced := _subpath_of(sp, res)
		var sampled := reduced.sample(sample_unit)
		# The hard invariant: a self-crossing loop is rejected by the canvas's own ear clipping, so
		# the face would silently lose its fill while its outline kept drawing. This IS
		# RingRefit.is_simple_ring's own test (ear clipping, never a separate geometric check that
		# could disagree with it), inlined only so the triangle list it computes anyway is KEPT for
		# the ghost instead of paying a second ear clip for the same ring in `_build_ghost`.
		# See CLAUDE.md "Face polygons are tessellated and triangulated once".
		var tri := Geometry2D.triangulate_polygon(sampled) if sampled.size() >= 3 else PackedInt32Array()
		if tri.is_empty():
			rejected = true
			continue
		return {
			"fid": fid, "slot": slot, "keep": keep, "source_size": n,
			"in_handles": res["in_handles"], "out_handles": res["out_handles"],
			"corners": res["corners"], "ring": sampled, "indices": tri, "sp": sp,
			"pins": pinned.size(), "blocked": not forbidden.is_empty(),
		}
	if rejected:
		out["refused"] = int(out["refused"]) + 1
	return {}


## True when collapsing to `keep` would make two survivors adjacent that a SIBLING face already
## claimed this same `plan()` call (see `claimed` in `plan`) -- the one collision the cached, STATIC
## `forbidden` set above cannot see, since it depends on what else this specific plan call accepted.
## `apply` commits face by face, so a pair claimed here does not exist yet as a real edge when this
## face is planned, and `find_between` would return -1 for it; without this check both faces would
## mint their own coincident edge on the same vertex pair and one would silently draw the other's bow
## (the ambiguity `CurveMatch` exists to reconcile, `CURVES.md`) -- rare (two welded neighbours both
## needing to remove their own last buffer vertex in the SAME plan), but still checked.
static func _hijacks_claimed(ring: PackedInt32Array, keep: PackedInt32Array, claimed: Dictionary) -> bool:
	if claimed.is_empty():
		return false
	var n := ring.size()
	var m := keep.size()
	for i in m:
		var a := int(keep[i])
		var b := int(keep[(i + 1) % m])
		if (a + 1) % n == b:
			continue  # an existing side of this very face, not a newly created one
		if claimed.has(CurveReduce.pair_key(int(ring[a]), int(ring[b]))):
			return true
	return false


## Anchor-INDEX pairs (this loop's own 0..n-1 numbering) that already have a REAL edge directly
## between them, from some OTHER face sharing one of this loop's vertices -- the "welded neighbour's
## own side" a reduction must never hijack (see CurveReduce's class doc). An adjacent pair (already
## this face's own side) is excluded -- that is not foreign, it is the side the reducer is allowed to
## bow freely.
static func _foreign_edge_pairs(doc: AssetDocument, ring: PackedInt32Array) -> Dictionary:
	var n := ring.size()
	var pos_of: Dictionary = {}  # vertex id -> ring index
	for i in n:
		pos_of[int(ring[i])] = i
	var out: Dictionary = {}  # Vector2i -> true
	for a in n:
		var va := int(ring[a])
		for eid in doc.edges.using_vertex(va):
			var e := doc.edges.get_edge(eid)
			if e == null:
				continue
			var other := e.b if e.a == va else e.a
			if not pos_of.has(other):
				continue
			var b: int = pos_of[other]
			if b == a or (a + 1) % n == b or (b + 1) % n == a:
				continue
			out[CurveReduce.pair_key(a, b)] = true
	return out


## Records every brand-new side this accepted face will mint, so a later face in the same plan
## folds it into its own `forbidden` set. See `claimed` in `plan`.
static func _claim_new_sides(ring: PackedInt32Array, keep: PackedInt32Array, claimed: Dictionary) -> void:
	var n := ring.size()
	var m := keep.size()
	for i in m:
		var a := int(keep[i])
		var b := int(keep[(i + 1) % m])
		if (a + 1) % n == b:
			continue
		claimed[CurveReduce.pair_key(int(ring[a]), int(ring[b]))] = true


## Every position used by the rings (outer and holes) of two or more DIFFERENT faces drawn alike -- the vertices of a flush
## seam between faces that share positions but not vertex ids (`_pinned_indices` pins them). A shared
## vertex id counts too, harmlessly: `_pinned_indices` pins it anyway. One pass over every loop.
##
## `drawn` true counts only faces something draws and bakes (`TopologyOps.face_visible`: not hidden, layer
## shown); false only the rest. A seam pin guards a crack in the DRAWN art, and a face nothing draws can
## neither open one nor show one -- counting it left a shape traced exactly over a hidden outline compound
## pinned at every vertex, so Simplify did nothing to it at any strength (maga5.5 f377, 2026-10-01). The
## classes are never mixed: hidden faces still pin EACH OTHER, so a compound hidden today shows no crack
## once it is shown again.
static func seam_positions(doc: AssetDocument, drawn: bool) -> Dictionary[Vector2, bool]:
	var first_face: Dictionary[Vector2, int] = {}
	var seams: Dictionary[Vector2, bool] = {}
	for fid in doc.faces.ids():
		if TopologyOps.face_visible(doc, fid) != drawn:
			continue
		for ring: PackedInt32Array in doc.faces.get_face(fid).rings():
			for vid in ring:
				var p := doc.vertices.get_pos(int(vid))
				var owner: int = first_face.get(p, -1)
				if owner == -1:
					first_face[p] = fid
				elif owner != fid:
					seams[p] = true
	return seams


## Ring indices whose vertex must survive whatever the tolerance says. This is also what makes
## deletion safe in `apply`: a droppable vertex is, by construction, used by exactly this face and
## exactly its own two incident edges, so it can be removed with no orphan check anywhere.
static func _pinned_indices(doc: AssetDocument, ring: PackedInt32Array, fid: int, seams: Dictionary = {}) -> Dictionary:
	var pinned: Dictionary = {}  # int -> true
	for i in ring.size():
		var vid := int(ring[i])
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
		# Sits EXACTLY on another face's vertex -- a flush seam between faces that share positions but
		# not ids (a compound's pieces along their cut lines, a Subtract seam, a Split's halves).
		# Dropping it on one side only opens a sliver gap along the seam. `seams` is this face's own
		# visibility class's census (`seam_positions`): a hidden face never pins a drawn one.
		if seams.has(doc.vertices.get_pos(vid)):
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
static func face_subpath(doc: AssetDocument, f: FaceData, slot: int = 0) -> SvgSubpath:
	var rings: Array[PackedInt32Array] = f.rings()
	return null if slot < 0 or slot >= rings.size() else ring_subpath(doc, rings[slot])


## `face_subpath` of one ring of vertex ids (the outer loop or a hole).
static func ring_subpath(doc: AssetDocument, ring: PackedInt32Array) -> SvgSubpath:
	var n := ring.size()
	if n < 3:
		return null
	var pos := PackedVector2Array()
	for vid in ring:
		pos.append(doc.vertices.get_pos(int(vid)))
	var outs := PackedVector2Array()
	var ins := PackedVector2Array()
	outs.resize(n)
	ins.resize(n)
	for i in n:
		var j := (i + 1) % n
		var c := side_controls(doc, int(ring[i]), int(ring[j]), pos[i], pos[j])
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


## Fills `out`'s ghost arrays: one filled mesh per planned shape that can stand in for its real face on its own
## (a plain face with the triangle list `_plan_ring` already computed for it; a HOLED one keyholed through
## `FillTriangulator.holed` over its reduced-or-original rings), its fill colour, the face ids the canvas must
## hard-SKIP while the ghost stands in for them, the thin outline of EVERY ring of every planned face, and every
## survivor's world position split into smooth/corner dot arrays.
static func _build_ghost(doc: AssetDocument, by_fid: Dictionary[int, Array], out: Dictionary) -> void:
	var rings: Array[PackedVector2Array] = []
	var colors := PackedColorArray()
	var hidden := PackedInt32Array()
	var ring_fids := PackedInt32Array()
	var indices: Array[PackedInt32Array] = []
	var outlines: Array[PackedVector2Array] = []
	var sample_unit := sample_unit_for(float(doc.px_per_cell))
	for key in by_fid.keys():
		var fid := int(key)
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		var entries: Array = by_fid[key]
		var drawn := _ghost_rings(doc, f, entries, sample_unit)
		outlines.append_array(drawn)
		if f.holes.is_empty():
			var entry: Dictionary = entries[0]
			rings.append(entry["ring"])
			indices.append(entry.get("indices", PackedInt32Array()))
		else:
			var holes: Array[PackedVector2Array] = []
			for k in range(1, drawn.size()):
				holes.append(drawn[k])
			var filled := FillTriangulator.holed(drawn[0], holes)
			rings.append(filled["world"])
			indices.append(filled["idx"])
		ring_fids.append(fid)
		colors.append(f.fill)
		hidden.append(fid)
	var dots_smooth := PackedVector2Array()
	var dots_corner := PackedVector2Array()
	for key in by_fid.keys():
		for entry: Dictionary in by_fid[key]:
			var sp: SvgSubpath = entry.get("sp")
			if sp == null:
				continue
			var keep: PackedInt32Array = entry["keep"]
			var corners: PackedInt32Array = entry.get("corners", PackedInt32Array())
			var corner_pos: Dictionary = {}  # position-within-keep -> true
			for c in corners:
				corner_pos[int(c)] = true
			for pos in keep.size():
				var p := sp.anchors[int(keep[pos])]
				if corner_pos.has(pos):
					dots_corner.append(p)
				else:
					dots_smooth.append(p)
	out["rings"] = rings
	out["colors"] = colors
	out["hidden"] = hidden
	out["ring_fids"] = ring_fids
	out["indices"] = indices
	out["outlines"] = outlines
	out["dots_smooth"] = dots_smooth
	out["dots_corner"] = dots_corner


## Every ring of `f` as the ghost draws it, outer first: the plan's reduced ring where `entries` has one, else
## the face's own, sampled the same way.
static func _ghost_rings(doc: AssetDocument, f: FaceData, entries: Array, sample_unit: float) -> Array[PackedVector2Array]:
	var by_slot: Dictionary[int, PackedVector2Array] = {}
	for entry: Dictionary in entries:
		by_slot[int(entry["slot"])] = entry["ring"]
	var out: Array[PackedVector2Array] = []
	var rings: Array[PackedInt32Array] = f.rings()
	for slot in rings.size():
		if by_slot.has(slot):
			out.append(by_slot[slot])
		else:
			var sp := ring_subpath(doc, rings[slot])
			out.append(PackedVector2Array() if sp == null else sp.sample(sample_unit))
	return out


## Commits `p` onto `doc`. One caller, inside a single begin_change/end_change pair, so the whole
## batch is exactly one undo step however many faces it touched.
##
## All-or-nothing: every fid is re-validated BEFORE anything is mutated, and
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
		if f == null:
			return empty
		var rings: Array[PackedInt32Array] = f.rings()
		var slot := int(entry["slot"])
		if slot >= rings.size() or rings[slot].size() != int(entry["source_size"]):
			return empty

	var touched: Array[int] = []
	var dropped := 0
	for entry in entries:
		dropped += _apply_ring(doc, entry)
		var fid := int(entry["fid"])
		if not touched.has(fid):
			touched.append(fid)
	return {"faces": touched, "dropped": dropped}


## Rewrites ONE ring of a face (the outer loop or a hole) in place. Returns how many vertices it removed.
static func _apply_ring(doc: AssetDocument, entry: Dictionary) -> int:
	var fid := int(entry["fid"])
	var f := doc.faces.get_face(fid)
	var slot := int(entry["slot"])
	var old_loop := f.rings()[slot]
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
	doc.faces.set_ring(fid, slot, new_loop)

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
