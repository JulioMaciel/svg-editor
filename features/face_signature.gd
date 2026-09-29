class_name FaceSignature
extends RefCounted
## Exact (not hashed -- no collision risk) fingerprint of a face's GEOMETRY as the canvas samples it:
## its corner positions and, while `curved` (AssetDocument.curved_faces), which edge spans each loop
## side with that edge's curve kind and blended control offsets. The ONE definition both geometry
## caches key on -- the canvas's per-face tessellation (`CanvasView._face_signature`, which prefixes
## its quantized zoom) and the Layers grid view's thumbnails (`ShapeThumbnail.signature`, which appends
## paint) -- so a new input to face sampling is added here once and neither cache can go stale alone.
##
## Written into a caller-presized array at a write head, never `append`ed: the canvas runs this for
## EVERY face on EVERY redraw, and a growing PackedFloat32Array reallocates as it goes.


## Worst-case slots `write` fills for `f`: 2 per corner + 6 per curved side.
static func slots(f: FaceData) -> int:
	return f.loop.size() * 8


## Writes `f`'s fingerprint into `sig` from index `w` (the caller reserved `slots(f)` from there) and
## returns the new write head -- a straight side, or a loop side with no edge, fills fewer slots than
## the reservation, so the caller trims to the returned head.
static func write(doc: AssetDocument, f: FaceData, curved: bool, sig: PackedFloat32Array, w: int) -> int:
	var loop := f.loop
	var n := loop.size()
	var verts := doc.vertices
	var edges := doc.edges
	for i in n:
		var va := int(loop[i])
		var pa := verts.get_pos(va)
		sig[w] = pa.x
		sig[w + 1] = pa.y
		w += 2
		if not curved:
			continue
		var eid := edges.find_between(va, int(loop[(i + 1) % n]))
		sig[w] = float(eid)
		w += 1
		if eid == -1:
			continue
		var e := edges.get_edge(eid)
		# Inlined `effective_cp1()`/`effective_cp2()`: the overwhelmingly common case is an edge with no
		# multi-handle "force" extras, where both are just cp1/cp2 verbatim -- worth skipping two static
		# calls per loop side per frame for.
		var c1 := e.cp1 if e.extra_cp1.is_empty() else e.effective_cp1()
		var c2 := e.cp2 if e.extra_cp2.is_empty() else e.effective_cp2()
		sig[w] = float(e.curve)
		sig[w + 1] = c1.x
		sig[w + 2] = c1.y
		sig[w + 3] = c2.x
		sig[w + 4] = c2.y
		w += 5
	return w
