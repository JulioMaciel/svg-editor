class_name OutlineExpand
extends RefCounted
## Expand to Shapes: turns a live OUTSIDE outline (a face's outline) into an ordinary solid shape -- the outline's
## width, colour and corner style grown around the shape, minted directly behind it (`OutlineSilhouette`), and the
## outline cleared. What the retired per-shape Outline was used for by hand (a rim you can then edit vertex by vertex),
## now one click away from a live outline. See .claude/docs/OUTLINE.md.
##
## OUTSIDE only: an Outside band IS the shape grown by the width minus the shape, so a solid grown shape behind the
## parent looks identical when both are opaque. An Inside or Center band lies over the shape itself and cannot be
## replaced by something behind it -- those are refused with the reason (a band-piece Expand is in TODO.md).
##
## A compound's members sharing one identical outline are ONE job (`CompoundOutline`'s grouping -- the band follows their
## union, so the silhouette does too); a Shape Component master is refused (its outline propagates to every instance,
## clearing it would strip them all), as are instances, hidden shapes and Layer Outline shapes. Pure `plan`, one-undo-step
## `apply`; the shell refuses BEFORE `begin_change()`.


## Whether `f` can be expanded: outlined OUTSIDE, a real loop, visible, an ordinary shape.
static func _legal(doc: AssetDocument, f: FaceData) -> bool:
	return f != null and f.has_outline() and f.outline_align == FaceData.OutlineAlign.OUTSIDE and f.loop.size() >= 3 \
		and not f.hidden and f.instance_of == -1 and not f.component_master \
		and not ComponentOps.is_instance(doc, f.layer) and not LayerOutline.is_outline_member(doc, f)


## The faces of `face_ids` that can be expanded, in the order given, no duplicates -- ONE predicate for the panel's
## button (`refusal`) and the op (`plan`).
static func targets(doc: AssetDocument, face_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	if doc == null or doc.is_svg():
		return out
	for fid in face_ids:
		if not out.has(fid) and _legal(doc, doc.faces.get_face(fid)):
			out.append(fid)
	return out


## "" when something of `face_ids` can be expanded, else why not -- worded for the disabled button's tooltip and the
## status line.
static func refusal(doc: AssetDocument, face_ids: Array[int]) -> String:
	if doc == null or doc.is_svg():
		return "Expand to Shapes needs a grid asset"
	if face_ids.is_empty():
		return "Select shapes with an outline to expand"
	var outlined := 0
	var outside := 0
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null or not f.has_outline():
			continue
		outlined += 1
		if f.outline_align == FaceData.OutlineAlign.OUTSIDE:
			outside += 1
	if outlined == 0:
		return "None of the selected shapes has an outline"
	if outside == 0:
		return "Only an Outside outline can be expanded (Inside and Center bands lie over the shape)"
	if targets(doc, face_ids).is_empty():
		return "Hidden shapes, Components and Layer Outline shapes cannot be expanded"
	return ""


## The recipe that regrows ONE outline exactly: a single ring of the outline's own width, colour and corner style, no gap
## filling beyond a Clipper sliver (`KEEP`: `RegionBool.grow`'s plain Minkowski semantics), nothing merged or dropped, and
## the art's own outlines and Lines NOT wrapped (the band would be grown twice).
static func recipe_for(doc: AssetDocument, f: FaceData) -> OutlineRecipe:
	var r := OutlineRecipe.new()
	r.rings[0].width_px = f.outline_width * float(maxi(doc.px_per_cell, 1))
	r.rings[0].color = f.outline_color
	r.join = f.outline_join
	r.gap_fill = OutlineRecipe.GapFill.KEEP
	r.include_outlines = false
	r.include_lines = false
	return r


## {"refusal": String ("" = something can be done), "jobs": Array[Dictionary] -- each {"faces": the outline group's
## members, "plan": the `OutlineSilhouette.plan`, "refusal": "" or why this one cannot be}, "skipped": Array[String]
## -- the reasons of the jobs that cannot, "translucent": whether any job's shape or outline is see-through}.
## Pure -- never mutates `doc`.
static func plan(doc: AssetDocument, face_ids: Array[int]) -> Dictionary:
	var out := {"refusal": "", "jobs": [] as Array[Dictionary], "skipped": [] as Array[String], "translucent": false}
	var why := refusal(doc, face_ids)
	if not why.is_empty():
		out["refusal"] = why
		return out
	var groups := CompoundOutline.plan(doc)
	var anchor_of: Dictionary = groups["anchor_of"]
	var members: Dictionary = groups["members"]
	var seen: Dictionary[int, bool] = {}
	var jobs: Array[Dictionary] = out["jobs"]
	var skipped: Array[String] = out["skipped"]
	for fid in targets(doc, face_ids):
		var key := int(anchor_of.get(fid, fid))
		if seen.has(key):
			continue
		seen[key] = true
		var group: Array[int] = []
		if anchor_of.has(fid):
			group.assign(members[key])
		else:
			group.append(fid)
		var f := doc.faces.get_face(fid)
		var p := OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, group), recipe_for(doc, f), false)
		var job_why := String(p["refusal"])
		jobs.append({"faces": group, "plan": p, "refusal": job_why})
		if not job_why.is_empty():
			skipped.append(job_why)
		if f.fill.a < 0.999 or f.outline_color.a < 0.999:
			out["translucent"] = true
	var runnable := false
	for job in jobs:
		runnable = runnable or String(job["refusal"]).is_empty()
	if not runnable:
		out["refusal"] = "; ".join(skipped) if not skipped.is_empty() else "Nothing to expand"
	return out


## Commits `p` (from `plan`, computed immediately beforehand): per runnable job the silhouette is minted behind the
## group's backmost member and every member's outline cleared. Returns the PRIMARY face id of every new shape (empty,
## nothing mutated, for a refused plan). The caller wraps it in ONE undo step and selects the result.
static func apply(doc: AssetDocument, p: Dictionary) -> Array[int]:
	var made: Array[int] = []
	if not String(p.get("refusal", "")).is_empty():
		return made
	for job: Dictionary in (p.get("jobs", []) as Array):
		if not String(job["refusal"]).is_empty():
			continue
		made.append_array(OutlineSilhouette.apply(doc, job["plan"]))
		for fid: int in job["faces"]:
			doc.faces.clear_outline(fid)
	return made
