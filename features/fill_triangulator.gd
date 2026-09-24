class_name FillTriangulator
extends RefCounted
## A fill ring (optionally with cutting holes) turned into a triangle list the canvas can submit
## (`canvas_item_add_triangle_array`), with every recovery for a ring that plain ear clipping will not
## take. Pure: point arrays in, `{"world", "idx"}` out, no document access, no UI.
##
## ONE implementation for everything that fills a grid face: the canvas (`CanvasView._face_points`,
## `_draw_bridged_face_fill`, and the SVG kind's own last-resort carve) and Fit Canvas's whole-asset
## ghost (`FitCanvas._Ghost`). The ghost used to carry its own shorter chain (direct, then planarize),
## so a face the canvas filled fine vanished from the preview -- maga5.5_grid's 77-hole black outline
## at ANY fit size, its rune plate, dress and collar at 32 cells (2026-09-24). Sharing the chain is
## what makes "the ghost shows what Apply will draw" hold by construction, the same discipline
## `FaceStroke.resolve` enforces between canvas and bake.
##
## `world` may hold several pieces' points CONCATENATED (indices offset per piece): right for a fill,
## wrong for anything that traces it as a polyline -- see `planarized`'s `rings` for that.

## Cells. Grows every planarized hole lobe so lobes (and separate holes) that only TOUCH overlap again
## and union into one cut region -- see `cut_regions`.
const HOLE_FUSE_EPS := 1e-4


## `ring` alone: direct ear clipping, else `planarized`. Returns `{"world", "idx", "rings"}` --
## `rings` empty when the direct triangulation took (then `world` IS the one outline ring).
static func ring(world: PackedVector2Array) -> Dictionary:
	var idx := Geometry2D.triangulate_polygon(world) if world.size() >= 3 else PackedInt32Array()
	if not idx.is_empty() or world.size() < 3:
		return {"world": world, "idx": idx, "rings": [] as Array[PackedVector2Array]}
	return planarized(world)


## `SvgFlatten.planarize_regions(world)`'s 1+ simple regions, each keyholed into ONE ring and
## triangulated on its own (a piece that still fails is dropped rather than aborting the whole face,
## so a partially-recoverable self-intersection still shows what it can), flattened into one point
## array with indices offset per piece. Returns `{"world", "idx", "rings"}`: `world`/`idx` for the
## FILL (empty if planarize itself resolves nothing -- no worse than the direct failure this is a
## fallback from), and `rings` -- every region's outer and each of its holes SEPARATELY, unbridged,
## for an OUTLINE (`CanvasView._face_outline_rings`). Rings are kept even for a piece whose fill was
## dropped: the boundary is still honest to trace.
static func planarized(world: PackedVector2Array) -> Dictionary:
	return regions(SvgFlatten.planarize_regions(world))


## `outer` with `holes` cut out: `{"world", "idx"}`, `idx` empty only when nothing recovers it.
## Direct first (`SvgFlatten.bridged_polygon` + ear clipping -- skipped when holes are already known to
## touch each other, see the body), then three recoveries, each run only once the one before it failed:
##  1. `bridge_planarized_rings` -- every ring self-unioned, all holes unioned TOGETHER, bridged again
##     directly. Cheap (native Clipper work) and exact.
##  2. the chained carve -- the unioned holes Clipper-subtracted from the outer one at a time
##     (`RegionBool.difference`). Real bug, 2026-09-20, `maga_cc/hood`'s Layer Border: holes refit
##     into cubics that loop at sub-0.1-cell features, so every bridge failed at the zooms whose curve
##     sampling exposed a loop and the border drew transparent. Seconds on a big outline.
##  3. the whole bridged ring planarized -- a self-crossing OUTER ring.
static func with_holes(outer: PackedVector2Array, holes: Array) -> Dictionary:
	var usable: Array[PackedVector2Array] = []
	for hole: PackedVector2Array in holes:
		if hole.size() >= 3:
			usable.append(hole)
	if usable.is_empty():
		var plain := ring(outer)
		return {"world": plain["world"], "idx": plain["idx"]}
	# Holes that touch or overlap each other merge in `cut_regions`, and a bridge through them fails
	# ear clipping however it is built -- so when that is already known, skip straight to recovery 1.
	# Ear clipping IS the cost on a big outline (a failed attempt was ~1.5s of a 4s rebuild of
	# maga5.5_grid's 77-hole face, zoomed in); the bbox pre-check keeps the common case free.
	var cuts: Array[Dictionary] = []
	var merged := false
	if _any_boxes_touch(usable):
		cuts = cut_regions(usable)
		merged = cuts.size() < usable.size()
	var bridged := PackedVector2Array()
	if not merged:
		bridged = SvgFlatten.bridged_polygon(outer, usable)
		var idx := Geometry2D.triangulate_polygon(bridged) if bridged.size() >= 3 else PackedInt32Array()
		if not idx.is_empty() or bridged.size() < 3:
			return {"world": bridged, "idx": idx}
		if cuts.is_empty():
			cuts = cut_regions(usable)
	var repaired := _bridge_planarized(outer, cuts)
	if not repaired.is_empty():
		return repaired
	var subjects: Array[Dictionary] = [RegionBool.make(outer)]
	var carved := regions(RegionBool.difference(subjects, cuts))
	if not (carved["idx"] as PackedInt32Array).is_empty():
		return {"world": carved["world"], "idx": carved["idx"]}
	if bridged.is_empty():
		bridged = SvgFlatten.bridged_polygon(outer, usable)
	var last := planarized(bridged)
	return {"world": last["world"], "idx": last["idx"]}


## `with_holes`' first recovery, on raw hole rings -- see `_bridge_planarized`. `{}` when it cannot
## resolve the input this way.
static func bridge_planarized_rings(outer: PackedVector2Array, holes: Array) -> Dictionary:
	return _bridge_planarized(outer, cut_regions(holes))


## Every hole ring as the cut regions it amounts to: each self-unioned (`SvgFlatten
## .planarize_regions`), grown by `HOLE_FUSE_EPS`, and ALL of them unioned together.
##
## Why together, not hole by hole: holes may overlap or touch each other, and a bridge cannot run
## between two holes that touch -- the keyholed ring then fails ear clipping however it is built. An
## imported line-art outline is exactly that: maga5.5_grid's 77 holes union into 72 regions, and
## hole-by-hole the recovery gave up on every redraw and fell through to the seconds-long carve
## (2.6-11s per rebuild on that face; ~0.3s this way, 2026-09-24). The grow is what makes merely
## touching rings -- a self-crossing hole's lobes, or two holes meeting at a point -- overlap, so
## `RegionBool.union` actually merges them. A region's own `holes` are ISLANDS: parent fill enclosed
## by overlapping holes but inside none of them, which stays filled (the bake subtracts each hole
## on its own, so it keeps them too).
static func cut_regions(holes: Array) -> Array[Dictionary]:
	var grown: Array[Dictionary] = []
	for hole: PackedVector2Array in holes:
		if hole.size() < 3:
			continue
		for region in SvgFlatten.planarize_regions(hole):
			for piece in Geometry2D.offset_polygon(region["outer"], HOLE_FUSE_EPS, Geometry2D.JOIN_MITER):
				if piece.size() >= 3:
					grown.append(RegionBool.make(piece))
	return RegionBool.union(grown)


## `regions` (each an outer ring plus its holes) keyholed, triangulated and flattened into one
## `{"world", "idx", "rings"}` -- `planarized`'s body, shared with `with_holes`' carve.
static func regions(list: Array[Dictionary]) -> Dictionary:
	var out_world := PackedVector2Array()
	var out_idx := PackedInt32Array()
	var rings: Array[PackedVector2Array] = []
	for region in list:
		var outer: PackedVector2Array = region["outer"]
		if outer.size() >= 3:
			rings.append(outer)
		for hole: PackedVector2Array in region["holes"]:
			if hole.size() >= 3:
				rings.append(hole)
		var piece := RegionBool.keyhole(region)
		if piece.size() < 3:
			continue
		var piece_idx := Geometry2D.triangulate_polygon(piece)
		if piece_idx.is_empty():
			continue
		var offset := out_world.size()
		out_world.append_array(piece)
		for k in piece_idx:
			out_idx.append(k + offset)
	return {"world": out_world, "idx": out_idx, "rings": rings}


## True when the bounding boxes of any two of `rings` touch -- the cheap necessary condition for two
## holes to merge in `cut_regions`.
static func _any_boxes_touch(rings: Array[PackedVector2Array]) -> bool:
	var boxes: Array[Rect2] = []
	for r in rings:
		var box := RegionBool.bbox(r).grow(HOLE_FUSE_EPS * 2.0)
		for other in boxes:
			if other.intersects(box, true):
				return true
		boxes.append(box)
	return false


## `outer` with `holes` subtracted by Clipper rather than keyholed, each surviving region keyholed and
## kept only if it triangulates on its own -- the SVG kind's LAST-RESORT recovery
## (`CanvasView._build_svg_entry`), the pieces twin of `with_holes`' carve. Deliberately behind
## `SvgFlatten.planarize`, which is exact on a valid bridge and far cheaper. Returns PIECES rather
## than one concatenated array, because an SVG entry's pieces are also what its hover/selection
## outline traces. Empty when there are no holes, or nothing survives.
static func carved_pieces(outer: PackedVector2Array, holes: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if outer.size() < 3 or holes.is_empty():
		return out
	var cuts := cut_regions(holes)
	if cuts.is_empty():
		return out
	var subjects: Array[Dictionary] = [RegionBool.make(outer)]
	for region in RegionBool.difference(subjects, cuts):
		var piece := RegionBool.keyhole(region)
		if piece.size() >= 3 and not Geometry2D.triangulate_polygon(piece).is_empty():
			out.append(piece)
	return out


## The outer self-unioned into its pieces (`SvgFlatten.planarize_regions`), every island of `cuts`
## added as a fill piece of its own, each cut region assigned to the SMALLEST fill piece holding it
## (an island sits inside an outer piece, and a cut inside an island belongs to the island), and every
## piece bridged and triangulated DIRECTLY again. `{}` when any step fails (a cut lying in no piece,
## a piece that still will not ear-clip) -- the caller then runs the chained carve.
##
## Ear clipping is not a simplicity test: it happily triangulates a slightly self-crossing ring on its
## own and chokes once that ring is bridged, which is why every ring is self-unioned unconditionally
## (on `maga5_grid` the offending holes all passed alone, and so did one parent that crossed itself
## at sample resolution).
static func _bridge_planarized(outer: PackedVector2Array, cuts: Array[Dictionary]) -> Dictionary:
	var pieces := SvgFlatten.planarize_regions(outer)
	if pieces.is_empty():
		return {}
	var fills: Array[PackedVector2Array] = []
	var buckets: Array[Array] = []
	for piece in pieces:
		fills.append(piece["outer"])
		buckets.append((piece["holes"] as Array).duplicate())
	for cut in cuts:
		for island: PackedVector2Array in (cut["holes"] as Array):
			if island.size() >= 3:
				fills.append(island)
				buckets.append([])
	var areas := PackedFloat64Array()
	for f in fills:
		areas.append(absf(TopologyOps.signed_area(f)))
	for cut in cuts:
		var ring_pts: PackedVector2Array = cut["outer"]
		if ring_pts.size() < 3:
			continue
		var owner := -1
		for i in fills.size():
			if (owner == -1 or areas[i] < areas[owner]) \
					and Geometry2D.is_point_in_polygon(ring_pts[0], fills[i]):
				owner = i
		if owner == -1:
			return {}
		buckets[owner].append(ring_pts)
	var world := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in fills.size():
		var bridged := SvgFlatten.bridged_polygon(fills[i], buckets[i])
		var piece_idx := Geometry2D.triangulate_polygon(bridged) if bridged.size() >= 3 else PackedInt32Array()
		if piece_idx.is_empty():
			return {}
		var offset := world.size()
		world.append_array(bridged)
		for k in piece_idx:
			idx.append(k + offset)
	return {"world": world, "idx": idx}

