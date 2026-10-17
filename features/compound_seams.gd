class_name CompoundSeams
extends RefCounted
## The cut lines a compound shape's pieces share (.claude/docs/COMPOUND_SHAPES.md): the straight sides two
## faces of ONE compound run in opposite directions over the same two positions. They trace no outline of the
## shape, so the canvas's hover / selection / wireframe outlines leave them out. Pure statics over a document.

## The edges of the straight sides two faces of ONE compound shape share, among `fids` -- the cut
## lines a holed region was split along (.claude/docs/COMPOUND_SHAPES.md), which trace no outline of
## the shape, so a hover or selection outline leaves them out. A side counts when another face of the
## same compound in `fids` runs the same two positions the other way (pieces meet by POSITION, each
## with its own vertices and edge). Only pieces that are both in `fids` count -- a lone selected piece
## still outlines its own cut sides. Empty, after one pass over `fids`, when none is a compound part.
static func edges(doc: AssetDocument, fids: Array[int]) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	var by_face := sides(doc, fids)
	for fid in by_face:
		for eid in by_face[fid]:
			out[eid] = true
	return out


## `edges` per face: face id -> the edges of its seam sides, in loop order (only faces
## that have one). Positions are matched first and an edge resolved only for a side with a twin, so a
## whole converted silhouette -- thousands of sides, the wireframe's case (`CanvasView._wire_seam_sides`) -- costs
## little more than reading its vertex positions once.
static func sides(doc: AssetDocument, fids: Array[int]) -> Dictionary[int, PackedInt32Array]:
	var out: Dictionary[int, PackedInt32Array] = {}
	var roots: Dictionary[int, bool] = {}
	for fid in fids:
		var f := doc.faces.get_face(fid)
		if f != null and f.part_of != -1:
			roots[f.part_of] = true
	if roots.is_empty():
		return out
	# Compound primary -> {Vector4(from, to): Vector2i(face, side index)}.
	var by_root: Dictionary[int, Dictionary] = {}
	var members: Array[int] = []
	var positions: Array[PackedVector2Array] = []  # parallel to `members`, read once
	for fid in fids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		var root := f.part_of if f.part_of != -1 else fid
		if not roots.has(root):
			continue
		if not by_root.has(root):
			by_root[root] = {}
		var sides: Dictionary = by_root[root]
		var n := f.loop.size()
		var pos := PackedVector2Array()
		pos.resize(n)
		for i in n:
			pos[i] = doc.vertices.get_pos(int(f.loop[i]))
		for i in n:
			var pa := pos[i]
			var pb := pos[(i + 1) % n]
			sides[Vector4(pa.x, pa.y, pb.x, pb.y)] = Vector2i(fid, i)
		members.append(fid)
		positions.append(pos)
	for m in members.size():
		var fid := members[m]
		var f := doc.faces.get_face(fid)
		var sides: Dictionary = by_root[f.part_of if f.part_of != -1 else fid]
		var pos := positions[m]
		var n := pos.size()
		var found := PackedInt32Array()
		for i in n:
			var pa := pos[i]
			var pb := pos[(i + 1) % n]
			var twin: Vector2i = sides.get(Vector4(pb.x, pb.y, pa.x, pa.y), Vector2i(-1, -1))
			if twin.x == -1 or twin.x == fid:
				continue
			var eid := straight_side_edge(doc, f.loop, i)
			var tf := doc.faces.get_face(twin.x)
			if eid != -1 and straight_side_edge(doc, tf.loop, twin.y) != -1:
				found.append(eid)
		if not found.is_empty():
			out[fid] = found
	return out


## The edge of side `i` of `loop` when it is STRAIGHT, else -1 (a seam is a straight cut line).
static func straight_side_edge(doc: AssetDocument, loop: PackedInt32Array, i: int) -> int:
	var eid := doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % loop.size()]))
	if eid == -1 or doc.edges.get_edge(eid).is_curved():
		return -1
	return eid
