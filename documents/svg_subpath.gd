class_name SvgSubpath
extends RefCounted
## One contiguous run of an SvgNode's geometry: N anchors, each carrying an incoming and an outgoing
## bezier handle, plus a `closed` flag. Every SVG curve command reduces to this on import (Q/T are
## degree-elevated to cubic, A is split into <=90-degree cubic arcs), so an SVG asset only ever has
## ONE curve kind to drag -- unlike the grid model's EdgeData, which keeps QUAD and CUBIC distinct
## because a grid edge is shared between two faces and its handle count is user-facing.
##
## Handles are stored as offsets RELATIVE to their own anchor, the same convention EdgeData.cp1/cp2
## uses: a translate then costs nothing, and a straight segment serializes as the ABSENCE of the
## handle keys (see `to_json`), so a polygon-only path is as cheap on disk as a point list.
##
## Invariant: `anchors`, `in_handles` and `out_handles` always have the same length. Only
## `add_anchor`/`remove_anchor`/`from_json` resize them, and each keeps all three in step.

var closed: bool = false
var anchors := PackedVector2Array()
## Handle on the segment ARRIVING at anchors[i], as an offset from anchors[i].
var in_handles := PackedVector2Array()
## Handle on the segment LEAVING anchors[i], as an offset from anchors[i].
var out_handles := PackedVector2Array()


func size() -> int:
	return anchors.size()


## Appends an anchor with its two handle offsets, returning its index.
func add_anchor(p: Vector2, in_off: Vector2 = Vector2.ZERO, out_off: Vector2 = Vector2.ZERO) -> int:
	anchors.append(p)
	in_handles.append(in_off)
	out_handles.append(out_off)
	return anchors.size() - 1


func remove_anchor(i: int) -> void:
	if i < 0 or i >= anchors.size():
		return
	anchors.remove_at(i)
	in_handles.remove_at(i)
	out_handles.remove_at(i)


## How many bezier segments this subpath draws: one per anchor pair, plus the wrap-around segment
## when closed. Fewer than 2 anchors draws nothing.
func segment_count() -> int:
	var n := anchors.size()
	if n < 2:
		return 0
	return n if closed else n - 1


## True when this subpath has no bow anywhere -- every handle offset is zero, so it is a plain
## polygon/polyline and can skip bezier sampling entirely.
func is_straight() -> bool:
	for i in in_handles.size():
		if in_handles[i] != Vector2.ZERO or out_handles[i] != Vector2.ZERO:
			return false
	return true


## Flattened polyline in this subpath's own coordinate space. `unit` is units-per-cell (screen px
## while drawing, texels while baking) and drives the flatness rule -- see Bezier.cubic_steps. The
## closing point of a closed subpath is NOT repeated: every consumer here (Geometry2D, PolygonSdf,
## CanvasView._draw_face_polygon) treats a point list as implicitly closed, matching
## FaceBoundarySampler.face_polygon's own contract.
func sample(unit: float, flatness: float = Bezier.FLATNESS_PX) -> PackedVector2Array:
	var n := anchors.size()
	if n == 0:
		return PackedVector2Array()
	if n == 1:
		return PackedVector2Array([anchors[0]])
	var pts := PackedVector2Array()
	pts.append(anchors[0])
	for s in segment_count():
		var a := s
		var b := (s + 1) % n
		var p0 := anchors[a]
		var p1 := anchors[b]
		var c0 := p0 + out_handles[a]
		var c1 := p1 + in_handles[b]
		if c0 == p0 and c1 == p1:
			pts.append(p1)
			continue
		var seg := Bezier.flatten_cubic(p0, c0, c1, p1, unit, flatness)
		for i in range(1, seg.size()):
			pts.append(seg[i])
	# A closed subpath's last segment lands back on anchors[0] -- drop the duplicate.
	if closed and pts.size() > 1 and pts[pts.size() - 1] == pts[0]:
		pts.resize(pts.size() - 1)
	return pts


## This subpath through `xf`. Anchors take the full transform; handles are OFFSETS, so they take
## only the basis (no translation) -- the same reason EdgeData's relative control points survive a
## translate untouched.
func transformed(xf: Transform2D) -> SvgSubpath:
	var out := SvgSubpath.new()
	out.closed = closed
	var n := anchors.size()
	out.anchors.resize(n)
	out.in_handles.resize(n)
	out.out_handles.resize(n)
	for i in n:
		out.anchors[i] = xf * anchors[i]
		out.in_handles[i] = xf.basis_xform(in_handles[i])
		out.out_handles[i] = xf.basis_xform(out_handles[i])
	return out


func clone() -> SvgSubpath:
	var out := SvgSubpath.new()
	out.closed = closed
	out.anchors = anchors.duplicate()
	out.in_handles = in_handles.duplicate()
	out.out_handles = out_handles.duplicate()
	return out


## This subpath traversed backwards: anchors reversed, and each anchor's in/out handles swapped as
## they move -- the segment ARRIVING at an anchor becomes the one LEAVING it. The drawn curve is
## byte-identical; only the traversal direction (and therefore the winding sense) flips -- how
## ExactSplit, ShapeSubtract and SvgToGrid normalize winding without touching geometry. Rebuilds all
## three arrays together rather than three independent reverse() calls, since anchors[i]'s new
## handles come from a DIFFERENT old index (n-1-i) than a naive per-array reverse would align.
func reversed() -> SvgSubpath:
	var out := SvgSubpath.new()
	out.closed = closed
	var n := anchors.size()
	out.anchors.resize(n)
	out.in_handles.resize(n)
	out.out_handles.resize(n)
	for i in n:
		var src := n - 1 - i
		out.anchors[i] = anchors[src]
		out.in_handles[i] = out_handles[src]
		out.out_handles[i] = in_handles[src]
	return out


## Handle offsets are omitted entirely when every one of them is zero, so a straight polygon
## round-trips as just its anchor list -- the same "a straight edge serializes as the absence of the
## curve keys" rule EdgeData follows.
func to_json() -> Dictionary:
	var d := {"a": _pack(anchors)}
	if closed:
		d["closed"] = true
	if not is_straight():
		d["i"] = _pack(in_handles)
		d["o"] = _pack(out_handles)
	return d


static func from_json(d: Dictionary) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = bool(d.get("closed", false))
	sp.anchors = _unpack(d.get("a", []))
	var n := sp.anchors.size()
	sp.in_handles = _unpack(d.get("i", []))
	sp.out_handles = _unpack(d.get("o", []))
	# Defensive: keep the three-arrays-same-length invariant even for a hand-edited/truncated file.
	sp.in_handles.resize(n)
	sp.out_handles.resize(n)
	return sp


static func _pack(pts: PackedVector2Array) -> Array:
	var out: Array = []
	for p in pts:
		out.append(p.x)
		out.append(p.y)
	return out


static func _unpack(raw: Variant) -> PackedVector2Array:
	var arr: Array = raw if raw is Array else []
	var out := PackedVector2Array()
	var count := arr.size() / 2
	out.resize(count)
	for i in count:
		out[i] = Vector2(float(arr[i * 2]), float(arr[i * 2 + 1]))
	return out
