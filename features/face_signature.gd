class_name FaceSignature
extends RefCounted
## Exact (not hashed -- no collision risk) fingerprint of a path's GEOMETRY as the canvas samples it:
## its point positions and, while `curved` (AssetDocument.curved_faces), which edge spans each segment
## with that edge's curve kind and blended control offsets. A face is a CLOSED path (its loop wraps
## around), a Line an OPEN one (no segment after its last point). The ONE definition every geometry
## cache keys on -- the canvas's per-face tessellation (`CanvasPolyCache.face_signature`) and per-Line band
## (`_line_signature`), each prefixing its quantized zoom, and the Layers grid's thumbnails
## (`ShapeThumbnail`), which append paint -- so a new input to path sampling is added here once and no
## cache can go stale alone.
##
## Written into a caller-presized array at a write head, never `append`ed: the canvas runs this for
## EVERY face on EVERY redraw, and a growing PackedFloat32Array reallocates as it goes.


## Worst-case slots `write_path` fills for `n` points: 2 per point + 6 per curved segment.
static func path_slots(n: int) -> int:
	return n * 8


## `path_slots` for face `f`: its outer loop, then per hole ring one size marker and the ring's own path.
static func slots(f: FaceData) -> int:
	var n := path_slots(f.loop.size())
	for ring in f.holes:
		n += 1 + path_slots(ring.size())
	return n


## Writes the fingerprint of the path through `ids` into `sig` from index `w` (the caller reserved
## `path_slots(ids.size())` from there) and returns the new write head -- a straight segment, or one
## with no edge, fills fewer slots than the reservation, so the caller trims to the returned head.
static func write_path(doc: AssetDocument, ids: PackedInt32Array, closed: bool, curved: bool, sig: PackedFloat32Array, w: int) -> int:
	var n := ids.size()
	var verts := doc.vertices
	var edges := doc.edges
	for i in n:
		var va := int(ids[i])
		var pa := verts.get_pos(va)
		sig[w] = pa.x
		sig[w + 1] = pa.y
		w += 2
		if not curved or (not closed and i == n - 1):
			continue  # an open path has no segment after its last point
		var eid := edges.find_between(va, int(ids[(i + 1) % n]))
		sig[w] = float(eid)
		w += 1
		if eid == -1:
			continue
		var e := edges.get_edge(eid)
		# Inlined `effective_cp1()`/`effective_cp2()`: the overwhelmingly common case is an edge with no
		# multi-handle "force" extras, where both are just cp1/cp2 verbatim -- worth skipping two static
		# calls per segment per frame for.
		var c1 := e.cp1 if e.extra_cp1.is_empty() else e.effective_cp1()
		var c2 := e.cp2 if e.extra_cp2.is_empty() else e.effective_cp2()
		sig[w] = float(e.curve)
		sig[w + 1] = c1.x
		sig[w + 2] = c1.y
		sig[w + 3] = c2.x
		sig[w + 4] = c2.y
		w += 5
	return w


## Face `f`'s fingerprint -- its loop as a closed path, then each hole ring behind a size marker (so a
## point moving between rings can never read as the same fingerprint). A hole-free face writes no marker.
static func write(doc: AssetDocument, f: FaceData, curved: bool, sig: PackedFloat32Array, w: int) -> int:
	w = write_path(doc, f.loop, true, curved, sig, w)
	for ring in f.holes:
		sig[w] = float(ring.size())
		w = write_path(doc, ring, true, curved, sig, w + 1)
	return w


## Line `l`'s fingerprint -- its chain as an open path.
static func write_line(doc: AssetDocument, l: LineData, curved: bool, sig: PackedFloat32Array, w: int) -> int:
	return write_path(doc, l.chain, false, curved, sig, w)
