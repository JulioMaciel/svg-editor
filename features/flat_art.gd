class_name FlatArt
extends RefCounted
## Grid art as flat, pre-triangulated coloured rings in paint order -- the cheap stand-in for a real
## render wherever a SHAPE is what matters and not its exact pixels: Fit Canvas's whole-asset ghost
## (`FitCanvas._build_ghost`) and the Layers panel's grid-view thumbnails (`ShapeThumbnail`). Pure:
## document in, `rings`/`colors`/`indices` out, no UI.
##
## A face's boundary is the one the canvas draws (`face_ring`: curve-sampled only while
## `doc.curved_faces` is on), filled through the canvas's OWN fill chain (`FillTriangulator.holed`, holes
## included) and outlined through `FaceOutline.resolve_regions` grouped by `CompoundOutline.plan`, so what
## this shows is what the canvas draws. A shorter fill chain here once dropped maga5.5_grid's 77-hole
## outline from every fit preview while the canvas filled it fine (2026-09-24). A gradient fill is
## approximated by its mid-stop colour and a pattern by its flat base colour -- a preview, not a
## renderer.
##
## Triangulated HERE, once, so a consumer never re-runs ear clipping per redraw (CLAUDE.md "Face
## polygons are tessellated ... once"). A `rings` entry may be several pieces concatenated (indices
## offset per piece) -- this art is only ever filled, never traced as an outline.

var rings: Array[PackedVector2Array] = []
var colors := PackedColorArray()
var indices: Array[PackedInt32Array] = []


## Face `fid`'s fill, then its outline band -- its own, or (as the anchor of a `CompoundOutline` group)
## the group's one shared band. `outline_plan` is `CompoundOutline.plan(doc)`; a group member that is not
## the anchor draws no band of its own. Skips a degenerate face; `hidden` is the caller's call (the
## ghost skips it, a thumbnail still shows it, dimmed).
func push_face(doc: AssetDocument, fid: int, opacity: float, outline_plan: Dictionary) -> void:
	var f := doc.faces.get_face(fid)
	if f == null or f.loop.size() < 3:
		return
	var ring := face_ring(doc, f)
	var holes := face_holes(doc, f)
	push_fill(ring, faded(fill_color(f), opacity), holes)
	if not f.has_outline():
		return
	var anchor_of: Dictionary = outline_plan["anchor_of"]
	var members: Dictionary = outline_plan["members"]
	var anchor: int = anchor_of.get(fid, -1)
	if anchor == -1:
		push_bands(FaceOutline.resolve_regions([RegionBool.make(ring, holes)], f.outline_width, f.outline_align,
			f.outline_join), faded(f.outline_color, opacity))
	elif anchor == fid:
		var group: Array[Dictionary] = []
		for gid: int in (members[fid] as Array):
			var gf := doc.faces.get_face(gid)
			group.append(RegionBool.make(face_ring(doc, gf), face_holes(doc, gf)))
		push_bands(FaceOutline.resolve_regions(group, f.outline_width, f.outline_align, f.outline_join),
			faded(f.outline_color, opacity))


## Line `line_id`'s outline band (a Line has no fill). Skips an unoutlined Line; `hidden` is the
## caller's call, as for `push_face`.
func push_line(doc: AssetDocument, line_id: int, opacity: float) -> void:
	var l := doc.lines.get_line(line_id)
	if l == null or not l.has_outline():
		return
	var pts := line_points(doc, l)
	push_bands(FaceOutline.resolve_open(pts, l.outline_width, l.outline_join, l.outline_cap),
		faded(l.outline_color, opacity))


## A face fill through the canvas's own fill chain (`FillTriangulator.holed`; no holes = `.ring`).
func push_fill(outer: PackedVector2Array, color: Color, holes: Array[PackedVector2Array] = []) -> void:
	if outer.size() < 3 or color.a <= 0.0:
		return
	var filled := FillTriangulator.holed(outer, holes)
	var idx: PackedInt32Array = filled["idx"]
	if not idx.is_empty():
		_add(filled["world"], color, idx)


## An outline band, already bridged -- CanvasPolyCache._build_outline_entry's own recipe (direct, then each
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


## One ring per outline band, each bridged against the holes of ITS own band -- FaceOutline.resolve's
## index-parallel outers/holes contract.
func push_bands(band: Dictionary, color: Color) -> void:
	var outers: Array[PackedVector2Array] = band["outers"]
	var holes: Array = band["holes"]
	for i in outers.size():
		var inner: Array = holes[i] if i < holes.size() else []
		push(SvgFlatten.bridged_polygon(outers[i], inner), color)


func is_empty() -> bool:
	return rings.is_empty()


## `{"lum", "area"}`: the art's mean luminance, weighted by each triangle's area times its colour's
## alpha, and that total weight (cells²) -- what the Layers panel picks a contrasting well from, and
## combines across a layer's units. Overlaps count twice; a thumbnail heuristic, not a coverage map.
## Empty art is `{"lum": 1.0, "area": 0.0}`.
func coverage() -> Dictionary:
	var total := 0.0
	var acc := 0.0
	for i in rings.size():
		var world := rings[i]
		var idx := indices[i]
		var c := colors[i]
		var area := 0.0
		for k in range(0, idx.size() - 2, 3):
			area += absf((world[idx[k + 1]] - world[idx[k]]).cross(world[idx[k + 2]] - world[idx[k]])) * 0.5
		var weight := area * c.a
		total += weight
		acc += weight * c.get_luminance()
	return {"lum": acc / total if total > 0.0 else 1.0, "area": total}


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


## `f`'s boundary as the canvas draws it (`CanvasPolyCache.face_world_points`): curve-sampled while
## `doc.curved_faces` is on, its straight loop corners otherwise.
static func face_ring(doc: AssetDocument, f: FaceData) -> PackedVector2Array:
	if doc.curved_faces:
		return FaceBoundarySampler.face_polygon(doc, f)
	var pts := PackedVector2Array()
	for vid: int in f.loop:
		pts.append(doc.vertices.get_pos(vid))
	return pts


## `f`'s hole rings as the canvas draws them -- `face_ring`'s twin for every hole (empty for a hole-free face).
static func face_holes(doc: AssetDocument, f: FaceData) -> Array[PackedVector2Array]:
	if not f.has_holes():
		return [] as Array[PackedVector2Array]
	if doc.curved_faces:
		return FaceBoundarySampler.hole_polygons(doc, f)
	var out: Array[PackedVector2Array] = []
	for hole in f.holes:
		var pts := PackedVector2Array()
		for vid: int in hole:
			pts.append(doc.vertices.get_pos(vid))
		out.append(pts)
	return out


## `face_ring`'s open-chain twin for a Line (`CanvasPolyCache.line_world_points`).
static func line_points(doc: AssetDocument, l: LineData) -> PackedVector2Array:
	if doc.curved_faces:
		return FaceBoundarySampler.line_polyline(doc, l)
	var pts := PackedVector2Array()
	for vid: int in l.chain:
		pts.append(doc.vertices.get_pos(vid))
	return pts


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


## Every visible face and Line of `doc`, layer by layer in paint order -- the whole-asset stand-in (Fit Canvas's
## ghost, Trace Image's preview). A compound's pieces sharing one outline get ONE band (`CompoundOutline`), the canvas's
## and the bake's own grouping.
static func from_doc(doc: AssetDocument) -> FlatArt:
	var g := FlatArt.new()
	var outline_plan := CompoundOutline.plan(doc)
	for lid in doc.layers.order():
		if not doc.layers.is_visible(lid):
			continue
		var opacity := doc.layers.get_opacity(lid)
		for fid in doc.faces.ids_in_layer(lid):
			var f := doc.faces.get_face(fid)
			if f != null and not f.hidden:
				g.push_face(doc, fid, opacity, outline_plan)
		for line_id in doc.lines.ids_in_layer(lid):
			var l := doc.lines.get_line(line_id)
			if l != null and not l.hidden:
				g.push_line(doc, line_id, opacity)
	return g
