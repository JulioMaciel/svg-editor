class_name ShapeVisibility
extends RefCounted
## The three visibility predicates every pick, hover and box select shares (a face / edge / vertex is pickable only while
## its layer chain and shape are shown) and the Hide / Show Shape write behind them. Pure statics over a document.
## .claude/docs/CANVAS_PERFORMANCE.md

## The three "is this actually on screen" predicates every pick/selection path shares. Visibility is
## NOT the same question as lock, and these deliberately answer only the former -- Picker layers its
## own lock checks on top.
##
## `edge_visible` is the subtle one: an edge that bounds faces has no independent presence of its
## own (an edge draws no outline -- see AssetDocument's own note), so it is visible only while at
## least one face it bounds is. Without that, a shape whose face sits on a hidden layer while its
## boundary edges were left behind on a visible one (Face-mode "Move to Layer" used to move only the
## faces) stayed fully hoverable/clickable/box-selectable even though nothing of it was drawn --
## the real bug this predicate exists for. An edge bounding no face at all answers for itself.
static func face_visible(doc: AssetDocument, fid: int) -> bool:
	var f := doc.faces.get_face(fid)
	return f != null and not f.hidden and doc.layers.is_visible(f.layer)


static func edge_visible(doc: AssetDocument, eid: int) -> bool:
	var e := doc.edges.get_edge(eid)
	if e == null or e.hidden or not doc.layers.is_visible(e.layer):
		return false
	var owners := TopologyQueries.faces_along_edge(doc, eid)
	if owners.is_empty():
		# A Line's chain edges bound no face either (.claude/docs/LINES.md) -- if this edge belongs
		# to one, its visibility answers from the LINE's own hidden flag/layer, the same "an edge
		# with no face of its own has no presence of its own, so it defers to its actual owner"
		# reasoning this function already applies to a face-bounded edge below. Without this, a
		# hidden Line's chain edges would stay fully hoverable/clickable/box-selectable while
		# drawing nothing -- the exact 2026-09-13 bug this function's own standing decision records,
		# one store over. A genuinely ownerless/orphan edge (line_owning_edge == -1) still always
		# counts, unchanged.
		var lid := line_owning_edge(doc, eid)
		if lid != -1:
			var l := doc.lines.get_line(lid)
			return l != null and not l.hidden and doc.layers.is_visible(l.layer)
		return true
	for fid in owners:
		if face_visible(doc, fid):
			return true
	return false


## The Line whose chain contains edge `eid`, or -1 -- O(result) via LineStore.using_vertex (a chain
## vertex almost always belongs to exactly one line, so the inner scan is short), never a full-
## document scan. Used only by edge_visible's "no owning face" branch above.
static func line_owning_edge(doc: AssetDocument, eid: int) -> int:
	var e := doc.edges.get_edge(eid)
	if e == null:
		return -1
	for lid in doc.lines.using_vertex(e.a):
		var l := doc.lines.get_line(lid)
		if l == null:
			continue
		var chain := l.chain
		for i in chain.size() - 1:
			if (int(chain[i]) == e.a and int(chain[i + 1]) == e.b) or (int(chain[i]) == e.b and int(chain[i + 1]) == e.a):
				return lid
	return -1


## A vertex has no layer of its own: visible when any owning edge/face is, or when it has no owner
## at all (an orphan vertex is always shown). Owning FACES are checked first -- that's the cheap,
## usually-decisive half, and it keeps `edge_visible`'s own face lookup off the common path.
static func vertex_visible(doc: AssetDocument, vid: int) -> bool:
	var has_owner := false
	for fid in doc.faces.using_vertex(vid):
		has_owner = true
		if face_visible(doc, fid):
			return true
	for eid in doc.edges.using_vertex(vid):
		has_owner = true
		if edge_visible(doc, eid):
			return true
	return not has_owner


## Sets a Layers-panel shape row's hidden flag -- an editor-only draw/pick toggle (CanvasView +
## Picker skip a hidden face/edge; export/atlas bake are untouched, unlike hidden layers). Cascades
## to the face and its own boundary edges together (so a fill never goes invisible while its
## outline stays, or vice versa).
static func set_shape_hidden(doc: AssetDocument, seed_id: int, hidden: bool) -> void:
	doc.faces.set_hidden(seed_id, hidden)
	for eid in TopologyQueries.boundary_edge_ids(doc, seed_id):
		doc.edges.set_hidden(eid, hidden)
	# A compound primary's row hides the WHOLE shape -- each part, via the
	# same function (a part has part_of set, so this never recurses further).
	var f := doc.faces.get_face(seed_id)
	if f != null and f.part_of == -1:
		for pid in CompoundOps.find_parts(doc, seed_id):
			set_shape_hidden(doc, pid, hidden)
