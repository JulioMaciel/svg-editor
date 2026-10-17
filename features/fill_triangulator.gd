class_name FillTriangulator
extends RefCounted
## A fill ring turned into a triangle list the canvas can submit
## (`canvas_item_add_triangle_array`), with every recovery for a ring that plain ear clipping will not
## take. Pure: point arrays in, `{"world", "idx"}` out, no document access, no UI.
##
## ONE implementation for everything that fills a grid face: the canvas (`CanvasView._face_points`
## and the SVG kind's own last-resort carve), Fit Canvas's whole-asset ghost and the Layers panel's
## thumbnails (both through `FlatArt`). The ghost used to carry its own shorter chain (direct, then planarize),
## so a face the canvas filled fine vanished from the preview -- maga5.5_grid's 77-hole black outline
## at ANY fit size, its rune plate, dress and collar at 32 cells (2026-09-24). Sharing the chain is
## what makes "the ghost shows what Apply will draw" hold by construction, the same discipline
## `FaceOutline.resolve` enforces between canvas and bake.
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


## A grid face's fill: `outer` with its hole rings `holes` (HOLES.md), keyholed by `SvgFlatten.bridged_polygon`
## and ear-clipped. A bridge ear clipping will not take falls to `carved_pieces` (Clipper cuts the holes
## out) -- NEVER to `planarized`, whose self-union collapses the zero-width channels and refills the holes.
## Returns `{"world", "idx", "rings"}` like `ring`: `rings` is the outer plus every hole, so an outline
## never traces the bridge slit; with no usable hole this IS `ring(outer)`. When nothing triangulates
## `idx` is empty (no fill, honest rings) rather than painting the holes in.
static func holed(outer: PackedVector2Array, holes: Array[PackedVector2Array]) -> Dictionary:
	var kept: Array[PackedVector2Array] = []
	for hole in holes:
		if hole.size() >= 3:
			kept.append(hole)
	if kept.is_empty() or outer.size() < 3:
		return ring(outer)
	var rings: Array[PackedVector2Array] = [outer]
	rings.append_array(kept)
	var bridged := SvgFlatten.bridged_polygon(outer, kept)
	var idx := Geometry2D.triangulate_polygon(bridged)
	if not idx.is_empty():
		return {"world": bridged, "idx": idx, "rings": rings}
	var out_world := PackedVector2Array()
	var out_idx := PackedInt32Array()
	for piece in carved_pieces(outer, kept):
		var piece_idx := Geometry2D.triangulate_polygon(piece)
		var offset := out_world.size()
		out_world.append_array(piece)
		for k in piece_idx:
			out_idx.append(k + offset)
	return {"world": out_world, "idx": out_idx, "rings": rings}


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


## Every hole ring as the cut regions it amounts to: each self-unioned (`SvgFlatten
## .planarize_regions`), grown by `HOLE_FUSE_EPS`, and ALL of them unioned together. `carved_pieces` is its one caller.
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
## `{"world", "idx", "rings"}` -- `planarized`'s body.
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


## `outer` with `holes` subtracted by Clipper rather than keyholed, each surviving region keyholed and
## kept only if it triangulates on its own -- the SVG kind's LAST-RESORT recovery
## (`CanvasPolyCache._build_svg_entry`). Deliberately behind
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


