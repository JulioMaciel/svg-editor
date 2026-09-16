class_name LayerSubtract
extends RefCounted
## Boolean-subtracts one layer's whole area from another layer's faces -- see
## .claude/docs/LAYER_SUBTRACT.md. `plan()` is pure (mutates nothing, pushes no history) and drives
## BOTH the live canvas preview and `apply()`, so what the preview shows and what Apply commits can
## never drift apart -- the same single-implementation guarantee FaceStroke.resolve gives
## canvas-vs-bake, applied here to a preview-vs-commit pair. The split itself is SvgMerge.plan +
## SvgWeld.apply ported to the grid model.
##
## The cutter layer is never touched -- only the target's faces are replaced. Every result region is
## a brand-new face with FRESHLY MINTED vertices (never a doomed original's id, the rule
## hull_faces/split_face/add_border/add_hole all share); the source donates fill/gradient(cloned)/
## stroke/pattern/tint_target/hidden/layer/z-slot but NOT name/side tags/use_parent_name (the
## parent-name-pattern collision, see CLAUDE.md), and is deleted via TopologyOps.delete_shape LAST so
## its own Border and Holes ride along.
##
## A cutter fully enclosed in a target face becomes a real Hole (`hole_of`, transparent fill so
## TopologyOps.cutting_holes_by_parent counts it) -- reusing HOLES.md's machinery rather than
## inventing an even-odd face. A target's own EXISTING cutting holes are folded into the cut set so a
## donut stays a donut; a recolored (non-cutting) hole is left alone.

## The slider's span, cells^2 -- GridFilter._face_area's own units. Absolute floor on a region's NET
## area (its own area minus its own holes' area); hole rings are exempt (dropping a small hole would
## ADD fill, the opposite of "ignore this region").
const MIN_AREA := 0.1
const MAX_AREA := 1.0
const AREA_STEP := 0.1
const DEFAULT_AREA := 0.1
## Hard degeneracy floor for a HOLE ring, NOT the user slider -- a sub-hundredth-cell hole is a
## snap_decimal artifact, not authored intent.
const MIN_HOLE_AREA := 0.01
## Consecutive-duplicate strip tolerance after snap_decimal -- half a decimal cell, so two corners
## that snapped onto the same 0.1 point collapse and nothing real does. SvgWeld._drop_near_duplicates'
## own idiom at a grid-appropriate tolerance.
const DEDUPE_EPS := 0.05


## "" when the pair is runnable, else a short human-readable reason the PANEL shows verbatim. THE
## shared predicate -- `plan` calls it, the panel displays it, `apply` re-checks it. Deliberately a
## reason STRING rather than a bool: a two-picker op has to explain WHICH pick is wrong, which a
## greyed-out button cannot (the deliberate deviation from split_candidate_face/hull_candidate_faces,
## both of which gate a selection-driven button instead).
static func refusal(doc: AssetDocument, cutter_layer: int, target_layer: int) -> String:
	if doc == null or doc.is_svg():
		return "Subtract needs a grid asset"
	var cutter := doc.layers.get_layer(cutter_layer)
	var target := doc.layers.get_layer(target_layer)
	if cutter == null or target == null:
		return "Pick two layers"
	if cutter_layer == target_layer:
		return "Pick two different layers"
	if cutter.parent_id == target_layer or target.parent_id == cutter_layer:
		return "A layer can't cut its own group"
	if doc.layers.is_locked(target_layer):
		return "Target layer is locked"
	if target_faces(doc, target_layer).is_empty():
		return "Target layer has no shapes that can be cut"
	if cutter_polygons(doc, cutter_layer).is_empty():
		return "Cutter layer has nothing to cut with"
	return ""


## The eligible target face ids, paint order, folding `target_layer`'s own direct sub-layers.
## Refuses a Border (`border_of != -1`), a Hole (`hole_of != -1` -- handled as its parent's own cut
## instead, see `plan`), a Shape Component master/instance -- `hull_candidate_faces`'s exact refusal
## set (features/topology_ops.gd:2596), for the same reason: each is either derived/seeded from
## another face or rewritten every tick, so replacing it directly would immediately desync.
static func target_faces(doc: AssetDocument, target_layer: int) -> Array[int]:
	var out: Array[int] = []
	for fid in TopologyOps.layer_faces(doc, target_layer):
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 3:
			continue
		if f.border_of != -1 or f.hole_of != -1 or f.component_master or f.instance_of != -1:
			continue
		out.append(fid)
	return out


## Every cutter ring, world (grid-cell) space, sampled through FaceBoundarySampler.face_polygon so a
## bowed cutter cuts its true bulge. Folds sub-layers; includes Borders/Holes/Instances (the cutter
## is read-only, so nothing here can desync) but skips a `hidden` face and a cutting Hole's own
## polygon (a hole is a void -- it must not cut).
static func cutter_polygons(doc: AssetDocument, cutter_layer: int) -> Array[PackedVector2Array]:
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var out: Array[PackedVector2Array] = []
	for fid in TopologyOps.layer_faces(doc, cutter_layer):
		var f := doc.faces.get_face(fid)
		if f == null or f.hidden or f.loop.size() < 3:
			continue
		if _is_cutting_hole(doc, fid, cutting):
			continue
		out.append(FaceBoundarySampler.face_polygon(doc, f))
	return out


static func _is_cutting_hole(doc: AssetDocument, fid: int, cutting: Dictionary) -> bool:
	var f := doc.faces.get_face(fid)
	if f == null or f.hole_of == -1:
		return false
	var siblings: Array = cutting.get(f.hole_of, [])
	return siblings.has(fid)


## PURE -- never mutates `doc`, pushes no history. Drives the live preview AND Apply.
##
## Returns {"refusal": String, "cutter_layer": int, "target_layer": int, "min_area": float,
## "faces": Array[Dictionary], "changed": bool, "flattened": int, "outers": int, "holes": int,
## "discarded": int, "vanished": int}. Each faces[i] is {"fid": int,
## "outers": Array[PackedVector2Array], "holes": Array, "curved": bool, "vanished": bool} -- rings
## already CW-normalized, snap_decimal'd and thresholded.
##
## A face the cutter does not touch NEVER enters "faces" -- that alone is the no-op guard, and it is
## what keeps a curved target face the cutter misses from being pointlessly flattened or stripped of
## its Border.
static func plan(doc: AssetDocument, cutter_layer: int, target_layer: int, min_area: float) -> Dictionary:
	var out := {
		"refusal": "", "cutter_layer": cutter_layer, "target_layer": target_layer,
		"min_area": min_area, "faces": [] as Array[Dictionary], "changed": false,
		"flattened": 0, "outers": 0, "holes": 0, "discarded": 0, "vanished": 0,
	}
	var why := refusal(doc, cutter_layer, target_layer)
	if not why.is_empty():
		out["refusal"] = why
		return out

	# Whole-document sweep, hoisted ONCE outside every loop -- CLAUDE.md "whole-document sweeps get
	# a batched form".
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var cuts := cutter_polygons(doc, cutter_layer)
	var cut_bboxes: Array[Rect2] = []
	for c in cuts:
		cut_bboxes.append(_bbox(c))

	for fid in target_faces(doc, target_layer):
		var f := doc.faces.get_face(fid)
		var poly := FaceBoundarySampler.face_polygon(doc, f)
		var poly_bbox := _bbox(poly)
		var curved := _has_curved_boundary(doc, f)

		var cut: Array[PackedVector2Array] = []
		for i in cuts.size():
			if poly_bbox.intersects(cut_bboxes[i]):
				cut.append(cuts[i])
		# Fold this face's own EXISTING cutting holes into the cut set -- a donut stays a donut: the
		# old hole face dies with the target in delete_shape, and its ring comes back out of the
		# difference to be re-minted fresh below.
		for hid in (cutting.get(fid, []) as Array):
			var hf := doc.faces.get_face(int(hid))
			if hf != null:
				cut.append(FaceBoundarySampler.face_polygon(doc, hf))

		if cut.is_empty():
			continue  # bbox-rejected against every cutter piece: zero Clipper calls

		var pieces := FaceStroke.difference([poly], cut)
		if pieces.size() == 1 and pieces[0] == poly:
			continue  # cutter bbox overlapped but its geometry didn't

		var cls := _classify(pieces)
		var entry := _finish_regions(cls, min_area, out)
		entry["fid"] = fid
		entry["curved"] = curved
		entry["vanished"] = (entry["outers"] as Array).is_empty()
		if curved and not (entry["outers"] as Array).is_empty():
			out["flattened"] = int(out["flattened"]) + 1
		if bool(entry["vanished"]):
			out["vanished"] = int(out["vanished"]) + 1
		out["outers"] = int(out["outers"]) + (entry["outers"] as Array).size()
		for h in (entry["holes"] as Array):
			out["holes"] = int(out["holes"]) + (h as Array).size()
		(out["faces"] as Array).append(entry)

	out["changed"] = not (out["faces"] as Array).is_empty()
	return out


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
## layer_subtract_test.gd::test_enclosed_cutter_becomes_a_hole.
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
## CW-positive like every other grid face), snaps to the decimal grid, dedupes, and drops anything
## under threshold. Returns {"outers": Array[PackedVector2Array], "holes": Array} where holes[i] is
## the (already-filtered) Array of hole rings for outers[i] -- some outers may be dropped entirely
## if their net area falls under `min_area`, and `plan_out`'s discarded counter is updated in place.
static func _finish_regions(cls: Dictionary, min_area: float, plan_out: Dictionary) -> Dictionary:
	var raw_outers: Array[PackedVector2Array] = cls["outers"]
	var raw_holes: Array = cls["holes"]
	var outers: Array[PackedVector2Array] = []
	var holes: Array = []
	for i in raw_outers.size():
		var outer := _normalize_ring(raw_outers[i], DEDUPE_EPS)
		if outer.size() < 3:
			continue
		var region_holes: Array[PackedVector2Array] = []
		var hole_area := 0.0
		for raw_hole in (raw_holes[i] as Array):
			var hole := _normalize_ring(raw_hole, DEDUPE_EPS)
			if hole.size() < 3:
				continue
			var ha := absf(TopologyOps.signed_area(hole))
			if ha <= MIN_HOLE_AREA:
				continue
			region_holes.append(hole)
			hole_area += ha
		var net_area := absf(TopologyOps.signed_area(outer)) - hole_area
		if net_area < min_area:
			plan_out["discarded"] = int(plan_out["discarded"]) + 1
			continue
		outers.append(outer)
		holes.append(region_holes)
	return {"outers": outers, "holes": holes}


## snap_decimal every point, then drop consecutive (and wrap-around) near-duplicates at `eps` --
## SvgWeld._drop_near_duplicates' shape at a grid-appropriate tolerance -- then normalize winding to
## this repo's CW-positive convention (TopologyOps.signed_area > 0).
static func _normalize_ring(ring: PackedVector2Array, eps: float) -> PackedVector2Array:
	var snapped := PackedVector2Array()
	for p in ring:
		snapped.append(TopologyOps.snap_decimal(p))
	var deduped := PackedVector2Array()
	for p in snapped:
		if deduped.is_empty() or deduped[deduped.size() - 1].distance_to(p) > eps:
			deduped.append(p)
	if deduped.size() > 1 and deduped[0].distance_to(deduped[deduped.size() - 1]) <= eps:
		deduped.resize(deduped.size() - 1)
	if deduped.size() < 3:
		return deduped
	if absf(TopologyOps.signed_area(deduped)) <= 0.0:
		return PackedVector2Array()
	if TopologyOps.signed_area(deduped) < 0.0:
		deduped.reverse()
	return deduped


## Commits `p` (a plan from `plan`, ideally re-derived by the caller immediately beforehand -- see
## editor_shell._on_layer_subtract_apply_requested, since a slider drag can beat the panel's
## debounce). Re-validates every face id before minting anything, so a stale plan is a clean no-op
## rather than a partial mutation (SvgWeld.apply's "reject the whole group rather than partially
## mutate" rule). Returns {"faces": Array[int] (new OUTER face ids, mint order), "holes": Array[int],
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

		var outers: Array[PackedVector2Array] = entry["outers"]
		var holes: Array = entry["holes"]
		for i in outers.size():
			var nfid := _mint_face(doc, outers[i], layer, fill)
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
			for hole_ring in (holes[i] as Array):
				var hid := _mint_face(doc, hole_ring, layer, Color(fill.r, fill.g, fill.b, 0.0))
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


## Mints one fresh face from a flat ring -- fresh vertices (never a doomed original's id), one edge
## per side, then the face itself. The `hull_faces` mint sequence (features/topology_ops.gd:2682),
## minus the curve-copy step: a boolean result is already flat, with nothing to copy a bow from.
static func _mint_face(doc: AssetDocument, ring: PackedVector2Array, layer: int, fill: Color) -> int:
	var verts := PackedInt32Array()
	for p in ring:
		verts.append(doc.vertices.add(p))
	var n := verts.size()
	for i in n:
		doc.edges.add(int(verts[i]), int(verts[(i + 1) % n]), layer)
	return doc.faces.add(verts, layer, fill)
