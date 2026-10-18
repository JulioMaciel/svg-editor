class_name OutlineTargets
extends RefCounted
## Which shapes / Lines an Outline action applies to, and the "does any / what do all of them share" queries behind the
## Outline page (align, join, cap): the shared legality predicates for toolbar enablement and the op. Pure statics
## over a document. .claude/docs/SHAPE_OUTLINES.md

## The subset of `face_ids` (order preserved) eligible for a real painted Outline -- see
## .claude/docs/SHAPE_OUTLINES.md. Each id must exist and have a real loop (>= 3 vertices). Unlike
## `HullOps.hull_candidate_faces` this does NOT refuse a Shape Component MASTER (its outline
## propagates to instances, which is the point). A Shape Component INSTANCE is refused: its whole
## paint is rewritten from its master on every `end_change()`
## (`ShapeComponentOps._sync_instance`), so an outline set directly on it would be silently undone on
## the next tick -- the same reasoning the Layers panel withholds Add/Remove Outline on an instance
## entirely rather than letting a click get reverted a tick later. A face on a Component INSTANCE
## LAYER (`ComponentOps.is_instance`) is refused for the same reason: `ComponentOps` mirrors the
## master layer's outline onto it every tick. Shared by the toolbar's enablement refresh and the
## shell's apply handler, so the button can never be enabled on a set the op then refuses.
static func outline_candidate_faces(doc: AssetDocument, face_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 3:
			continue
		if f.instance_of != -1 or ComponentOps.is_instance(doc, f.layer):
			continue
		out.append(fid)
	return out


## The shapes of `seed_ids` "Add Outline" applies to: an outline-less shape whose every member (a compound's
## primary plus its parts) may carry an outline (`outline_candidate_faces`) and that is not a generated Layer
## Outline shape (regenerated wholesale, an outline on it would just be wiped by the next Update). ONE
## predicate for the Layers menu and the Outline page.
static func outline_add_targets(doc: AssetDocument, seed_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for seed_id in seed_ids:
		if outline_members(doc, seed_id).is_empty():
			continue
		if not _shape_has_outline(doc, seed_id):
			out.append(seed_id)
	return out


## The shapes of `seed_ids` "Remove Outline" applies to: at least one member of the shape carries an outline.
static func outline_remove_targets(doc: AssetDocument, seed_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for seed_id in seed_ids:
		if _shape_has_outline(doc, seed_id):
			out.append(seed_id)
	return out


## Every face of the shape `seed_id` that may carry an outline -- its compound members through
## `outline_candidate_faces` -- or empty for a shape that cannot take one (missing, a Layer Outline shape, a
## Shape Component instance, an instance layer).
static func outline_members(doc: AssetDocument, seed_id: int) -> Array[int]:
	var seed_face := doc.faces.get_face(seed_id)
	if seed_face == null or seed_face.layer_outline:
		return [] as Array[int]
	var members: Array[int] = []
	members.assign(TopologyQueries.shape_component(doc, seed_id)["faces"])
	return outline_candidate_faces(doc, members)


static func _shape_has_outline(doc: AssetDocument, seed_id: int) -> bool:
	for fid in outline_members(doc, seed_id):
		if doc.faces.get_face(fid).has_outline():
			return true
	return false


## Whether any face in `face_ids` currently has an outline (width > 0, opaque colour) -- the Outline
## panel's Remove Outline button uses this as both its enablement and its read-only pre-check.
static func any_face_has_outline(doc: AssetDocument, face_ids: Array[int]) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.has_outline():
			return true
	return false


## Whether any existing face in `face_ids` has no outline -- the Outline page's Add Outline button
## uses this as both its enablement and its read-only pre-check.
static func any_face_without_outline(doc: AssetDocument, face_ids: Array[int]) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and not f.has_outline():
			return true
	return false


## Whether any OUTLINED face in `face_ids` has an outline ALIGN other than `align` -- the read-only
## pre-check ShapeOutlinePanel's align row runs before begin_change(), same idiom any_edge_of_other_kind
## uses for curve kind, so re-clicking the align a selection already shares pushes no undo step. A
## face with no outline has no alignment to change (its first band takes the sticky default, see
## OutlineEditSession), so it never counts.
static func any_face_of_other_outline_align(doc: AssetDocument, face_ids: Array[int], align: int) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.outline_width > 0.0 and f.outline_align != align:
			return true
	return false


static func any_face_of_other_outline_join(doc: AssetDocument, face_ids: Array[int], join: int) -> bool:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.outline_join != join:
			return true
	return false


## The FaceData.OutlineAlign every face in `face_ids` shares, or -1 when the set is empty or mixes
## alignments -- same "nothing definite to show" contract common_curve_kind established, so a
## radio-style UI can un-press every option rather than lie about a mixed selection. A face with no
## outline has no alignment of its own: its first band is born with `unoutlined_align` (the sticky
## default, see OutlineEditSession), so that is what it reads as.
static func common_outline_align(doc: AssetDocument, face_ids: Array[int], unoutlined_align: int) -> int:
	var align := -1
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		var own := f.outline_align if f.outline_width > 0.0 else unoutlined_align
		if align == -1:
			align = own
		elif align != own:
			return -1
	return align


static func common_outline_join(doc: AssetDocument, face_ids: Array[int]) -> int:
	var join := -1
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		if join == -1:
			join = f.outline_join
		elif join != f.outline_join:
			return -1
	return join


## `outline_candidate_faces`' Line twin (.claude/docs/LINES.md) -- every selected line id that still
## exists is a valid Outline-panel target (no Component-instance concept for a Line in
## v1 to disqualify one), but kept as a real filter, not a passthrough, so a future disqualifying
## case slots in without widening the panel's own contract.
static func outline_candidate_lines(doc: AssetDocument, line_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for lid in line_ids:
		if doc.lines.get_line(lid) != null:
			out.append(lid)
	return out


static func any_line_of_other_outline_join(doc: AssetDocument, line_ids: Array[int], join: int) -> bool:
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l != null and l.outline_join != join:
			return true
	return false


static func any_line_of_other_outline_cap(doc: AssetDocument, line_ids: Array[int], cap: int) -> bool:
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l != null and l.outline_cap != cap:
			return true
	return false


static func common_line_outline_join(doc: AssetDocument, line_ids: Array[int]) -> int:
	var join := -1
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l == null:
			continue
		if join == -1:
			join = l.outline_join
		elif join != l.outline_join:
			return -1
	return join


static func common_line_outline_cap(doc: AssetDocument, line_ids: Array[int]) -> int:
	var cap := -1
	for lid in line_ids:
		var l := doc.lines.get_line(lid)
		if l == null:
			continue
		if cap == -1:
			cap = l.outline_cap
		elif cap != l.outline_cap:
			return -1
	return cap
