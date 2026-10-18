class_name CanvasPolyCache
extends RefCounted
## The canvas's per-id geometry caches, `id -> {sig, ...}`: face boundary polygons + their triangulations,
## outline bands, Line bands, the zoom-free bake polygons and the per-serial edge samples -- everything a
## redraw reuses instead of re-sampling and re-triangulating. `CanvasView` owns the draw calls and the
## art serial; this owns the entries, their signatures and their lifecycle. Cleared on every document switch
## (ids restart per AssetDocument) and pruned when an item is deleted. .claude/docs/CANVAS_PERFORMANCE.md

## Per-face boundary polygon cache, `face id -> {sig, world, idx, rings, serial}`. A redraw runs on
## every mouse-motion event of every drag (see CLAUDE.md "The per-frame draw path must stay
## linear"), and building a curve-sampled face polygon is expensive twice over: sampling every
## bowed side, and the CPU ear-clipping triangulation `draw_colored_polygon` does internally on
## EVERY call (quadratic in the point count). Neither depends on pan, and the sample count is
## quantized (`_quantized_unit`) so ordinary zoom notches don't change it either — and since the art
## is drawn in WORLD space (see `_art_layer`), a curve-handle drag only rebuilds the ONE face whose
## `face_signature` actually changed and nothing is ever re-projected. `serial` is the
## `_art_serial` the entry was last validated under (see `face_entry_trusted`). Cleared on every
## document switch (face ids restart per AssetDocument) and pruned when a face is deleted.
var faces: Dictionary[int, Dictionary] = {}
## A face's resolved outline band(s) (FaceOutline.resolve), `face id -> {sig, world, idx}` where
## world/idx are ARRAYS (one entry per band -- a pinched loop or an INSIDE
## outline on a thin shape can legitimately produce several). Deliberately a THIRD cache, not a slot
## in `faces`: that one's points are traced by hover/selection/boundary-edge drawing,
## which must keep tracing the face's own plain loop, and an outline entry has a different shape
## entirely (N bands vs one loop). Each
## `world[i]` is already bridged (SvgFlatten.bridged_polygon) so a band's own hole (an annulus,
## e.g. a CENTER outline) draws as a real cutout. See .claude/docs/SHAPE_OUTLINES.md and
## `outline_signature` for what is and is NOT in the cache key -- notably not outline_color, so a
## colour-only edit re-uses the geometry at zero cost. Same lifecycle as `faces`: cleared
## on document switch, pruned when a face is deleted.
var outlines: Dictionary[int, Dictionary] = {}
## A Line's resolved outline band(s) (FaceOutline.resolve_open), `line id -> {sig, world, idx}` --
## `outlines`'s shape verbatim, one band array per entry. Keyed by LINE
## id, a separate id space from face id, so this cannot share `outlines` (see
## .claude/docs/LINES.md). A Line has no separate "plain points" cache the way a face's fill does
## (`faces`): its hover/selection outline traces the CHAIN skeleton, computed fresh from
## `line_world_points` -- bounded to the currently hovered/selected lines only (not every visible
## line every frame, unlike a face's fill points, which every visible face needs regardless of
## selection state), so caching it would buy nothing. Same lifecycle as `outlines`: cleared
## on document switch, pruned when a line is deleted.
var lines: Dictionary[int, Dictionary] = {}
## The SVG twin of `faces`, keyed by SvgNode id instead of face id, with the identical
## geometry-signature invalidation. Separate rather than shared because node
## ids and face ids come from different stores and would collide. Same lifecycle: cleared on every
## document switch, pruned when a node is deleted.
var svgs: Dictionary[int, Dictionary] = {}
## Per-face bake polygon (see `bake_polygon`), `face id -> {sig, pts}`.
var bakes: Dictionary[int, Dictionary] = {}
const BAKE_SAMPLE_UNIT := 64.0
var edge_pts: Dictionary[int, PackedVector2Array] = {}
var _edge_pts_serial := -1

var _doc: AssetDocument
## `() -> float`: the canvas's sticky quantized sample unit (`CanvasView._quantized_unit`).
var _unit: Callable


func _init(unit_source: Callable) -> void:
	_unit = unit_source


## Points the caches at `doc` and drops every entry: ids restart from 1 in every AssetDocument, so a stale
## entry would draw the wrong shape. (The edge samples are keyed by the art serial and reset by it.)
func set_document(doc: AssetDocument) -> void:
	_doc = doc
	faces.clear()
	bakes.clear()
	outlines.clear()
	lines.clear()
	svgs.clear()


## World-space (grid cells) twin of `_face_points` — the form the cache stores, since it survives
## pan and (up to a `_quantized_unit` step) zoom untouched.
func face_world_points(f: FaceData, unit: float = -1.0) -> PackedVector2Array:
	return ViewCurveSampler.ring_points(_doc, f.loop, _sample_unit_for(unit))


## `face_world_points` for every hole ring of `f` (HOLES.md), in `f.holes` order -- empty for a hole-free face.
func hole_world_points(f: FaceData, unit: float = -1.0) -> Array[PackedVector2Array]:
	return ViewCurveSampler.hole_points(_doc, f, _sample_unit_for(unit))


## `face_world_points`'s open-chain twin, for a Line (.claude/docs/LINES.md).
func line_world_points(l: LineData) -> PackedVector2Array:
	return ViewCurveSampler.line_points(_doc, l, _sample_unit_for(-1.0))


## World/grid-cell-space points approximating edge `e`'s path — see `ViewCurveSampler.edge_points`.
func edge_world_points(e: EdgeData, unit: float = -1.0) -> PackedVector2Array:
	return ViewCurveSampler.edge_points(_doc, e, unit if unit > 0.0 else _unit.call())


## The unit a face / hole / Line ring is sampled at: `unit` when given, else the sticky quantized one -- only
## a curved-faces document samples at all, so a straight one never initialises the sticky unit from here.
func _sample_unit_for(unit: float) -> float:
	if unit > 0.0:
		return unit
	return _unit.call() if _doc.curved_faces else 0.0


## Exact (not hashed — no collision risk) fingerprint of everything `face_world_points` reads for
## `f`: the shared geometry fingerprint (`FaceSignature`, also the Layers grid thumbnails' key) plus
## the quantized zoom the sample counts come from. Cheap enough to recompute every frame for every
## face — one pass over the loop with no bezier evaluation and no per-point array building, which is
## exactly the work it lets us skip on a hit.
func face_signature(f: FaceData) -> PackedFloat32Array:
	var curved := _doc.curved_faces
	var sig := PackedFloat32Array()
	sig.resize(1 + FaceSignature.slots(f))
	sig[0] = _unit.call() if curved else 0.0
	sig.resize(FaceSignature.write(_doc, f, curved, sig, 1))
	return sig


## Face `f`'s cached boundary polygon, `{sig, world, idx, rings, serial}`, rebuilt only when its
## `face_signature` changed: WORLD-space points (its corners straight, or — when
## `_doc.curved_faces` is on — its boundary walked edge-by-edge so a curved side bulges the fill to
## match its outline), their triangulation, and the outline rings (see `entry_outline_rings`).
##
## A dense curve sample (thousands of points on a heavily-refit boundary, e.g. Subtract Z's chained-
## boolean output -- .claude/docs/SUBTRACT.md) can come back genuinely self-intersecting at sample
## resolution even though the authored curve isn't; `Geometry2D.triangulate_polygon` then returns
## EMPTY, and `CanvasDraw.indexed_polygon`'s `idx.is_empty()` guard makes that face's FILL silently
## invisible while its edges/outline (which never go through this triangulation) keep drawing fine
## -- a shape that looks like it "lost its color" while its boundary still traces correctly. Real
## bug, 2026-09-19, hit by Subtract Z on the hood layer of a real converted asset (one region alone
## ~60k cells², the main body). On a direct-triangulation failure `FillTriangulator.ring` returns the
## PLANARIZED boundary instead: `merge_polygons(ring, ring)` resolves the self-crossing under the same
## nonzero rule SVG fill already implies, deterministically, and each resulting piece is guaranteed
## simple so it triangulates on its own. Pieces are concatenated into one flat point array with each
## piece's own triangle indices offset to match, so the rest of the draw path never needs to know a
## fallback happened.
func face_entry(f: FaceData, fid: int, serial: int) -> Dictionary:
	var sig := face_signature(f)
	var entry: Dictionary = faces.get(fid, {})
	if entry.is_empty() or entry["sig"] != sig:
		# `rings` (outline rings) comes back empty when `world` itself is the one ring.
		var filled := FillTriangulator.holed(face_world_points(f), hole_world_points(f))
		entry = {"sig": sig, "world": filled["world"], "idx": filled["idx"], "rings": filled["rings"]}
		faces[fid] = entry
	entry["serial"] = serial
	return entry


## `face_entry`, minus the signature walk when the entry was already validated since the last full
## invalidation (`serial`) -- nothing that changes face geometry can happen without one, since
## every document mutation redraws the whole canvas. The art pass validates every face it draws, so
## an overlay redraw (hover, selection, a zoom notch) reads its outlines for free.
func face_entry_trusted(f: FaceData, fid: int, serial: int) -> Dictionary:
	var entry: Dictionary = faces.get(fid, {})
	if not entry.is_empty() and int(entry.get("serial", -1)) == serial:
		return entry
	return face_entry(f, fid, serial)


## The closed outlines to trace for a face entry (selection / hover): `[world]` -- one ring, the whole
## polygon -- for every face that triangulated directly, which is nearly all of them. A face that fell
## back to `FillTriangulator.planarized` has one ring per piece (plus one per hole) instead: its `world`
## is the pieces' points concatenated for the FILL's sake, so tracing it as one polyline draws a long
## straight line from each piece's last point to the next piece's first, and back to the very first
## one (real bug, 2026-09-20, `hair/path_007` of a converted asset -- a 2-crossing self-overlap; the
## stray lines also MOVED with zoom, since curve sample counts reshuffle which piece Clipper emits
## first).
static func entry_outline_rings(entry: Dictionary) -> Array:
	var rings: Array = entry["rings"]
	return [entry["world"]] if rings.is_empty() else rings


## The triangulation for the polygon `face_entry(f, fid)` last cached — see `CanvasDraw.face_polygon`
## for why this is cached rather than left to `draw_colored_polygon`. Falls back to triangulating
## `pts` outright for a face that never went through the cache.
func face_indices(fid: int, pts: PackedVector2Array) -> PackedInt32Array:
	var entry: Dictionary = faces.get(fid, {})
	if entry.is_empty():
		return Geometry2D.triangulate_polygon(pts) if pts.size() >= 3 else PackedInt32Array()
	return entry["idx"]


## `f`'s cached drawable outline band(s), rebuilt only when the geometry/width/align/join actually
## changed -- the same invalidation `face_entry`/`svg_entry` use, and for the same reason: dragging
## one face's width must not touch any other face's cache. A compound group's band lives in its
## ANCHOR's slot, keyed by every member's own signature.
func outline_entry(f: FaceData, fid: int, group: Array = []) -> Dictionary:
	var sig := outline_signature(f, group)
	var entry: Dictionary = outlines.get(fid, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = _build_outline_entry(f, group, sig)
		outlines[fid] = entry
	return entry


## Resolves `f`'s boundary ring -- or, for a compound group, every member's -- to real outline
## geometry (FaceOutline.resolve_regions) and bridges each band's own holes into one simple triangulatable
## polygon (SvgFlatten.bridged_polygon), the same keyhole technique `_build_svg_entry` already uses for
## drawing -- the bake subtracts a band's hole analytically instead (AtlasBoundarySampler._append_outline),
## so the bridge seam here is draw-only and never reaches the export. A band whose bridged polygon fails
## to triangulate (self-crossing) is split via SvgFlatten.planarize first, the same one-shot recovery
## `_build_svg_entry` falls back to, rather than silently drawing nothing for it.
func _build_outline_entry(f: FaceData, group: Array, sig: PackedFloat32Array) -> Dictionary:
	var regions: Array[Dictionary] = []
	if group.is_empty():
		regions.append(RegionBool.make(face_world_points(f), hole_world_points(f)))
	else:
		for gid in group:
			var gf := _doc.faces.get_face(int(gid))
			if gf != null:
				regions.append(RegionBool.make(face_world_points(gf), hole_world_points(gf)))
	var res := FaceOutline.resolve_regions(regions, f.outline_width, f.outline_align, f.outline_join)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var world: Array = []
	var idx: Array = []
	for i in outers.size():
		var bridged: PackedVector2Array = SvgFlatten.bridged_polygon(outers[i], hole_lists[i])
		var tri := Geometry2D.triangulate_polygon(bridged) if bridged.size() >= 3 else PackedInt32Array()
		if tri.is_empty() and bridged.size() >= 3:
			for piece in SvgFlatten.planarize(bridged):
				world.append(piece)
				idx.append(Geometry2D.triangulate_polygon(piece) if piece.size() >= 3 else PackedInt32Array())
		else:
			world.append(bridged)
			idx.append(tri)
	return {"sig": sig, "world": world, "idx": idx}


## Exact (not hashed) fingerprint of everything `_build_outline_entry` reads for `f`: `face_signature`
## (corner positions, per-side edge id, curve kind, blended control offsets, quantized zoom) plus
## the three outline fields that change the resolved BAND SHAPE -- and, for a compound group, every
## member's id and signature too (after a -1 marker no face signature can start with), so moving any
## piece rebuilds the group's band. `outline_color` is deliberately
## EXCLUDED -- it's applied at draw time in `_draw_face_outline`, not baked into the cached geometry,
## so a colour-only edit (e.g. a live colour-picker drag) re-uses the cached bands at zero Clipper/
## triangulation cost, the same split `CanvasFacePainter.fill` already makes between cached points and a
## per-call Color.
func outline_signature(f: FaceData, group: Array = []) -> PackedFloat32Array:
	var sig := face_signature(f)
	sig.append(f.outline_width)
	sig.append(float(f.outline_align))
	sig.append(float(f.outline_join))
	if not group.is_empty():
		sig.append(-1.0)
		for gid in group:
			var gf := _doc.faces.get_face(int(gid))
			sig.append(float(gid))
			if gf != null:
				sig.append_array(face_signature(gf))
	return sig


## Drops cache entries for faces the document no longer has -- the `outlines` twin of
## `prune_faces`, same cheap-skip-while-counts-agree contract.
func prune_outlines() -> void:
	if outlines.size() <= _doc.faces.size():
		return
	for fid: int in outlines.keys():
		if not _doc.faces.has(fid):
			outlines.erase(fid)


## `l`'s cached drawable outline band(s) -- `outline_entry`'s Line twin, the identical invalidation
## (rebuild only on a real geometry/width/join/cap change).
func line_entry(l: LineData, lid: int) -> Dictionary:
	var sig := _line_signature(l)
	var entry: Dictionary = lines.get(lid, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = _build_line_entry(l, sig)
		lines[lid] = entry
	return entry


## Resolves `l`'s chain to real outline geometry (FaceOutline.resolve_open) and bridges each band's
## own holes -- `_build_outline_entry`'s Line twin, the identical keyhole/planarize-fallback recipe.
func _build_line_entry(l: LineData, sig: PackedFloat32Array) -> Dictionary:
	var pts := line_world_points(l)
	var res := FaceOutline.resolve_open(pts, l.outline_width, l.outline_join, l.outline_cap)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var world: Array = []
	var idx: Array = []
	for i in outers.size():
		var bridged: PackedVector2Array = SvgFlatten.bridged_polygon(outers[i], hole_lists[i])
		var tri := Geometry2D.triangulate_polygon(bridged) if bridged.size() >= 3 else PackedInt32Array()
		if tri.is_empty() and bridged.size() >= 3:
			for piece in SvgFlatten.planarize(bridged):
				world.append(piece)
				idx.append(Geometry2D.triangulate_polygon(piece) if piece.size() >= 3 else PackedInt32Array())
		else:
			world.append(bridged)
			idx.append(tri)
	return {"sig": sig, "world": world, "idx": idx}


## Exact fingerprint of everything `_build_line_entry` reads for `l`: the quantized zoom, the shared
## open-path geometry fingerprint (`FaceSignature.write_line` -- the same fields `face_signature`
## gathers, walked without wraparound) plus the three fields that change the resolved BAND SHAPE.
## `outline_color` is deliberately excluded -- applied at draw time, same reasoning `outline_signature`
## documents.
func _line_signature(l: LineData) -> PackedFloat32Array:
	var curved := _doc.curved_faces
	var sig := PackedFloat32Array()
	sig.resize(1 + FaceSignature.path_slots(l.chain.size()))
	sig[0] = _unit.call() if curved else 0.0
	sig.resize(FaceSignature.write_line(_doc, l, curved, sig, 1))
	sig.append(l.outline_width)
	sig.append(float(l.outline_join))
	sig.append(float(l.outline_cap))
	return sig


## Drops cache entries for lines the document no longer has -- `prune_outlines`'s Line twin.
func prune_lines() -> void:
	if lines.size() <= _doc.lines.count():
		return
	for lid: int in lines.keys():
		if not _doc.lines.has(lid):
			lines.erase(lid)


## Drops cache entries for faces the document no longer has. Cheap to skip entirely while the
## counts still agree, which is every frame that isn't right after a delete/undo.
func prune_faces() -> void:
	if bakes.size() > _doc.faces.size():
		for fid: int in bakes.keys():
			if not _doc.faces.has(fid):
				bakes.erase(fid)
	if faces.size() <= _doc.faces.size():
		return
	for fid: int in faces.keys():
		if not _doc.faces.has(fid):
			faces.erase(fid)


## Face `f`'s boundary as the raster bakes see it (INNER_EDGE gradient, textured gradient): the
## curves sampled at a FIXED `BAKE_SAMPLE_UNIT` rather than the zoom-driven `_quantized_unit`. Both
## bakers key their cache on this polygon, so the drawn one -- re-sampled whenever zoom crosses a
## doubling -- re-baked every such face from scratch at each crossing (~80 ms on `human`). Cached per
## face like `face_entry`, on the zoom-free signature.
func bake_polygon(f: FaceData, fid: int) -> PackedVector2Array:
	var sig := face_signature(f)
	if _doc.curved_faces:
		sig[0] = BAKE_SAMPLE_UNIT
	var entry: Dictionary = bakes.get(fid, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = {"sig": sig, "pts": face_world_points(f, BAKE_SAMPLE_UNIT)}
		bakes[fid] = entry
	return entry["pts"]


## `edge_world_points(e)` for edge `eid`, sampled once per `serial` -- a selection change
## rebuilds the highlight paths, but the edges themselves have not moved, so the second shape added
## to a selection does not re-sample the first one's edges. Callers must not mutate the result.
func edge_points_cached(eid: int, e: EdgeData, serial: int) -> PackedVector2Array:
	if _edge_pts_serial != serial:
		edge_pts.clear()
		_edge_pts_serial = serial
	if not edge_pts.has(eid):
		edge_pts[eid] = edge_world_points(e)
	return edge_pts[eid]


## `node`'s cached drawable polygons (world space), rebuilt only when its own geometry/paint changed
## -- the same invalidation `CanvasPolyCache.face_entry` uses, and for the same reason: dragging one node must not
## re-tessellate the rest of the document.
func svg_entry(node: SvgNode, xf: Transform2D, id: int,
		clip: Array[PackedVector2Array], clipped: bool) -> Dictionary:
	var sig := _svg_signature(node, xf, clip, clipped)
	var entry: Dictionary = svgs.get(id, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = _build_svg_entry(node, xf, sig, clip, clipped)
		svgs[id] = entry
	return entry


func _build_svg_entry(node: SvgNode, xf: Transform2D, sig: PackedFloat32Array,
		clip: Array[PackedVector2Array], clipped: bool) -> Dictionary:
	# Clips are passed through so the preview cuts exactly where the bake does -- without them a
	# clipped node drew in full on canvas and baked cut, the one disagreement this draw path claims
	# cannot happen.
	var geo := SvgFlatten.node_geometry(node, xf, 1.0, Vector2.ZERO, _unit.call(), clip, clipped)
	var polys: Array[PackedVector2Array] = geo["polygons"]
	var holes: Array = geo["holes"]
	var world: Array = []
	var idx: Array = []
	var colors: Array[Color] = []
	var gradients: Array = []
	for i in polys.size():
		# Holes are bridged into one simple polygon HERE, for drawing only -- the bake subtracts
		# them analytically instead (see SvgFlatten.bridged_polygon).
		var poly := SvgFlatten.bridged_polygon(polys[i], holes[i])
		var tri := Geometry2D.triangulate_polygon(poly) if poly.size() >= 3 else PackedInt32Array()
		var color: Color = (geo["colors"] as Array[Color])[i]
		# Only a FILL carries the node's gradient; an outline is always one flat colour, matching what
		# SvgFlatten emits for the bake (`paint` is invalid for every outline entry).
		var grad: FaceGradient = node.gradient if node.gradient != null and (geo["paint"] as Array[Callable])[i].is_valid() else null
		if tri.is_empty() and poly.size() >= 3:
			# `poly` crosses itself (see SvgFlatten.planarize) -- split into simple pieces that DO
			# triangulate rather than silently drawing nothing for the whole ring. A VALID bridge
			# survives this exactly: its two channel edges run in opposite directions over identical
			# points, so they cancel under the nonzero rule Clipper applies and the holes come back
			# the same size (measured on `maga3_copy`'s 75-hole node: 1129.3 out of 1129.3 cells²).
			var pieces := SvgFlatten.planarize(poly)
			var tris := triangulate_each(pieces)
			if tris.is_empty():
				# Planarize resolved nothing that ear clipping will take (same node, at the two
				# denser sample counts) -- carve the holes out with Clipper instead of drawing the
				# fill as a hole in the art. Approximate, and only ever the last resort.
				pieces = FillTriangulator.carved_pieces(polys[i], holes[i])
				tris = triangulate_each(pieces)
			for p in pieces.size():
				world.append(pieces[p])
				idx.append(tris[p] if p < tris.size() else PackedInt32Array())
				colors.append(color)
				gradients.append(grad)
		else:
			world.append(poly)
			idx.append(tri)
			colors.append(color)
			gradients.append(grad)
	return {"sig": sig, "world": world, "idx": idx, "colors": colors, "gradients": gradients,}


## `pieces` triangulated one by one, index-parallel with them -- but EMPTY, rather than a list of
## empty entries, when not ONE of them takes: that is `_build_svg_entry`'s signal that the recovery it
## just ran resolved nothing and the next one is worth paying for.
static func triangulate_each(pieces: Array[PackedVector2Array]) -> Array[PackedInt32Array]:
	var out: Array[PackedInt32Array] = []
	var any := false
	for piece in pieces:
		var tri := Geometry2D.triangulate_polygon(piece) if piece.size() >= 3 else PackedInt32Array()
		any = any or not tri.is_empty()
		out.append(tri)
	if not any:
		out.clear()
	return out


## Exact (not hashed) fingerprint of everything `_build_svg_entry` reads for `node`: its composed
## transform, every anchor and handle of every subpath, the flags that change how those are turned
## into polygons, and the quantized zoom the curve sample counts come from. Same contract as
## `CanvasPolyCache.face_signature` -- cheap enough to recompute per node per frame, which is what makes a
## single-node edit rebuild exactly one entry.
func _svg_signature(node: SvgNode, xf: Transform2D, clip: Array[PackedVector2Array],
		clipped: bool) -> PackedFloat32Array:
	var sig := PackedFloat32Array()
	sig.append(_unit.call())
	# The accumulated clip is part of what the geometry is built from, so moving an ANCESTOR's clip
	# has to invalidate this node too.
	sig.append(1.0 if clipped else 0.0)
	for poly in clip:
		sig.append(float(poly.size()))
		for p in poly:
			sig.append(p.x)
			sig.append(p.y)
	sig.append(xf.x.x)
	sig.append(xf.x.y)
	sig.append(xf.y.x)
	sig.append(xf.y.y)
	sig.append(xf.origin.x)
	sig.append(xf.origin.y)
	sig.append(1.0 if node.fill_none else 0.0)
	sig.append(float(node.fill_rule))
	sig.append(float(node.paint_order))
	sig.append(0.0 if node.stroke_none else node.stroke_width)
	sig.append(float(node.stroke_linejoin))
	sig.append(float(node.stroke_linecap))
	# Paint is part of the signature too: the cache stores resolved colours, not just geometry.
	sig.append(node.fill.r)
	sig.append(node.fill.g)
	sig.append(node.fill.b)
	sig.append(node.fill.a)
	sig.append(node.stroke.r)
	sig.append(node.stroke.g)
	sig.append(node.stroke.b)
	sig.append(node.stroke.a)
	sig.append(1.0 if node.gradient != null else 0.0)
	for sp in node.subpaths:
		sig.append(1.0 if sp.closed else 0.0)
		sig.append(float(sp.size()))
		for i in sp.size():
			sig.append(sp.anchors[i].x)
			sig.append(sp.anchors[i].y)
			sig.append(sp.in_handles[i].x)
			sig.append(sp.in_handles[i].y)
			sig.append(sp.out_handles[i].x)
			sig.append(sp.out_handles[i].y)
	return sig


## Drops `svgs` entries for nodes `tree` no longer has -- the SVG twin of
## `CanvasPolyCache.prune_faces`, and skipped entirely while the counts still agree.
func prune_svgs(tree: SvgTree) -> void:
	if tree == null or svgs.size() <= tree.size():
		return
	for id: int in svgs.keys():
		if not tree.has(id):
			svgs.erase(id)
