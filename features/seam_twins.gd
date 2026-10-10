class_name SeamTwins
extends RefCounted
## The other copy of a vertex on a compound shape's cut line. The pieces of a split region
## (.claude/docs/COMPOUND_SHAPES.md "Holes become pieces") meet by POSITION, each with its own vertices
## and edges, so a gesture that moves one piece's cut vertex without its twin opens a crack the bake
## cannot seam (`PolygonSdf.seam_masks` needs an exactly shared segment). Simplify pins these positions
## and Fit's SnapRepair moves them together; EditTool's vertex/edge drag, its Vertex-mode
## insert-on-edge and the shell's nudge go through `of` / `edge_twin`. Pure: no UI, no history.
##
## Only a compound's own pieces are twins: two separate shapes that merely meet by position (a Split's
## halves, a flush Subtract neighbour) stay independent -- dragging one half's corner must never drag
## the other's (see CLAUDE.md "Split cuts one shape into two").


## Every vertex NOT in `vids` sitting exactly where one of `vids` sits, on a face of the same compound
## shape (a primary plus its `part_of` parts) as a face using that vertex. Empty when no vertex of
## `vids` belongs to a compound.
static func of(doc: AssetDocument, vids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	var wanted: Dictionary[int, bool] = {}
	var roots_of: Dictionary[int, Array] = {}  # vertex -> the compound primaries of the faces using it
	for v in vids:
		wanted[v] = true
	for v in vids:
		for fid in doc.faces.using_vertex(v):
			var f := doc.faces.get_face(fid)
			var root := f.part_of if f.part_of != -1 else fid
			if not roots_of.has(v):
				roots_of[v] = []
			if not (roots_of[v] as Array).has(root):
				(roots_of[v] as Array).append(root)
	if roots_of.is_empty():
		return out
	var parts := TopologyOps.parts_by_primary(doc)
	var by_root: Dictionary[int, Dictionary] = {}  # primary -> {position: [vertex ids]}
	var seen: Dictionary[int, bool] = {}
	for v in roots_of:
		var here := doc.vertices.get_pos(v)
		for root: int in roots_of[v]:
			if not parts.has(root):
				continue  # a lone face is no compound
			if not by_root.has(root):
				by_root[root] = _positions(doc, root, parts[root])
			for w: int in (by_root[root].get(here, []) as Array):
				if not wanted.has(w) and not seen.has(w):
					seen[w] = true
					out.append(w)
	return out


## The edge on another piece of `eid`'s compound shape running between the same two positions -- its
## twin across a cut line -- or -1.
static func edge_twin(doc: AssetDocument, eid: int) -> int:
	var e := doc.edges.get_edge(eid)
	if e == null:
		return -1
	var at_b := of(doc, [e.b] as Array[int])
	if at_b.is_empty():
		return -1
	for x in of(doc, [e.a] as Array[int]):
		for y in at_b:
			var t := doc.edges.find_between(x, y)
			if t != -1 and t != eid:
				return t
	return -1


## True when the side `a0 -> a1` and the side `b0 -> b1` (its reverse, by position) are one curve: each
## side's two absolute cubic controls agree with the other's, swapped, within `BoundaryStitch.MATCH_EPS`.
## A straight side has its endpoints as controls, so two straight twins agree too. Shared by
## `CompoundMerge` (a seam it may merge away) and `ShapeGrow` (a seam it grows across).
static func same_curve_reversed(doc: AssetDocument, a0: int, a1: int, b0: int, b1: int) -> bool:
	var ca := ShapeSimplify.side_controls(doc, a0, a1, doc.vertices.get_pos(a0), doc.vertices.get_pos(a1))
	var cb := ShapeSimplify.side_controls(doc, b0, b1, doc.vertices.get_pos(b0), doc.vertices.get_pos(b1))
	var eps := BoundaryStitch.MATCH_EPS
	return ca[0].distance_to(cb[1]) <= eps and ca[1].distance_to(cb[0]) <= eps


## Position -> every loop vertex at it, over the compound `root` + `members`.
static func _positions(doc: AssetDocument, root: int, members: Array) -> Dictionary:
	var by_pos: Dictionary = {}
	var fids: Array[int] = [root]
	for m in members:
		fids.append(int(m))
	for fid in fids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		for ring in f.rings():
			for w in ring:
				var p := doc.vertices.get_pos(int(w))
				if not by_pos.has(p):
					by_pos[p] = []
				if not (by_pos[p] as Array).has(int(w)):
					(by_pos[p] as Array).append(int(w))
	return by_pos
