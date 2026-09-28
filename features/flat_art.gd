class_name FlatArt
extends RefCounted
## Grid art as flat, pre-triangulated coloured rings in paint order -- the cheap stand-in for a real
## render wherever a SHAPE is what matters and not its exact pixels: Fit Canvas's whole-asset ghost
## (`FitCanvas._build_ghost`) and the Layers panel's grid-view thumbnails (`ShapeThumbnail`). Pure:
## document in, `rings`/`colors`/`indices` out, no UI.
##
## A face goes through the canvas's OWN fill chain (`FillTriangulator.ring`) and its stroke through
## `FaceStroke.resolve`/`resolve_many` grouped by `CompoundStroke.plan`, so what this shows is what the
## canvas draws. A shorter fill chain here once dropped maga5.5_grid's 77-hole outline from every fit
## preview while the canvas filled it fine (2026-09-24). A gradient fill is approximated by its
## mid-stop colour and a pattern by its flat base colour -- a preview, not a renderer.
##
## Triangulated HERE, once, so a consumer never re-runs ear clipping per redraw (CLAUDE.md "Face
## polygons are tessellated ... once"). A `rings` entry may be several pieces concatenated (indices
## offset per piece) -- this art is only ever filled, never traced as an outline.

var rings: Array[PackedVector2Array] = []
var colors := PackedColorArray()
var indices: Array[PackedInt32Array] = []


## Face `fid`'s fill, then its stroke band -- its own, or (as the anchor of a `CompoundStroke` group)
## the group's one shared band. `stroke_plan` is `CompoundStroke.plan(doc)`; a group member that is not
## the anchor draws no band of its own. Skips a degenerate face; `hidden` is the caller's call (the
## ghost skips it, a thumbnail still shows it, dimmed).
func push_face(doc: AssetDocument, fid: int, opacity: float, stroke_plan: Dictionary) -> void:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return
	var ring := FaceBoundarySampler.face_polygon(doc, f)
	push_fill(ring, faded(fill_color(f), opacity))
	if not f.has_stroke():
		return
	var anchor_of: Dictionary = stroke_plan["anchor_of"]
	var members: Dictionary = stroke_plan["members"]
	var anchor: int = anchor_of.get(fid, -1)
	if anchor == -1:
		push_bands(FaceStroke.resolve(ring, f.stroke_width, f.stroke_align, f.stroke_join),
			faded(f.stroke_color, opacity))
	elif anchor == fid:
		var group: Array[PackedVector2Array] = []
		for gid in (members[fid] as Array):
			group.append(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(int(gid))))
		push_bands(FaceStroke.resolve_many(group, f.stroke_width, f.stroke_align, f.stroke_join),
			faded(f.stroke_color, opacity))


## Line `line_id`'s stroke band (a Line has no fill). Skips a strokeless Line; `hidden` is the
## caller's call, as for `push_face`.
func push_line(doc: AssetDocument, line_id: int, opacity: float) -> void:
	var l := doc.lines.get_line(line_id)
	if l == null or not l.has_stroke():
		return
	var pts := FaceBoundarySampler.line_polyline(doc, l)
	push_bands(FaceStroke.resolve_open(pts, l.stroke_width, l.stroke_join, l.stroke_cap),
		faded(l.stroke_color, opacity))


## A face fill through the canvas's own fill chain (`FillTriangulator.ring`).
func push_fill(outer: PackedVector2Array, color: Color) -> void:
	if outer.size() < 3 or color.a <= 0.0:
		return
	var filled := FillTriangulator.ring(outer)
	var idx: PackedInt32Array = filled["idx"]
	if not idx.is_empty():
		_add(filled["world"], color, idx)


## A stroke band, already bridged -- CanvasView._build_stroke_entry's own recipe (direct, then each
## planarized piece).
func push(ring: PackedVector2Array, color: Color) -> void:
	if ring.size() < 3 or color.a <= 0.0:
		return
	var idx := Geometry2D.triangulate_polygon(ring)
	if not idx.is_empty():
		_add(ring, color, idx)
		return
	# Self-crossing at sample resolution -- the recovery CanvasView._face_points makes.
	for piece in SvgFlatten.planarize(ring):
		var pidx := Geometry2D.triangulate_polygon(piece)
		if not pidx.is_empty():
			_add(piece, color, pidx)


## One ring per stroke band, each bridged against the holes of ITS own band -- FaceStroke.resolve's
## index-parallel outers/holes contract.
func push_bands(band: Dictionary, color: Color) -> void:
	var outers: Array[PackedVector2Array] = band["outers"]
	var holes: Array = band["holes"]
	for i in outers.size():
		var inner: Array = holes[i] if i < holes.size() else []
		push(SvgFlatten.bridged_polygon(outers[i], inner), color)


func is_empty() -> bool:
	return rings.is_empty()


## Bounding box of every ring (world / grid-cell space) -- zero-size when empty.
func bounds() -> Rect2:
	var have := false
	var lo := Vector2.ZERO
	var hi := Vector2.ZERO
	for ring in rings:
		for p in ring:
			if not have:
				lo = p
				hi = p
				have = true
			else:
				lo = lo.min(p)
				hi = hi.max(p)
	return Rect2(lo, hi - lo)


static func fill_color(f: FaceData) -> Color:
	if f.gradient != null and f.gradient.stops.size() > 0:
		return f.gradient.to_gradient().sample(0.5)
	return f.fill


static func faded(c: Color, opacity: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * opacity)


func _add(ring: PackedVector2Array, color: Color, idx: PackedInt32Array) -> void:
	rings.append(ring)
	colors.append(color)
	indices.append(idx)
