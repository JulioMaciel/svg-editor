class_name ExactSplit
extends RefCounted
## A region with holes cut into hole-free pieces whose seams match EXACTLY -- the grid model has no
## holes (.claude/docs/COMPOUND_SHAPES.md "Holes become pieces"), and pieces that only APPROXIMATELY
## share their cut lines overlap on one side and open a hairline gap on the other.
##
## `RegionBool.split_holes` finds the cuts on sampled rings; every piece is then REBUILT from the
## source curves with BoundaryStitch, the exact-rebuild machinery ShapeSubtract already uses: the
## piece's rim is exact sub-curves of the outer / hole rings, split at the true crossing with the cut
## line, and each cut line is a straight source of its own (`cut_source`), so the two pieces either
## side of it trace onto ONE side and get identical junction points. Refitting each piece on its own
## (the first version, 2026-09-25) bulged every piece across its cuts differently: 6.7 cells² of
## sibling overlap on maga5's 155-piece outline, ~10% of a small shape's area.
##
## Pure: rings/sources in, SvgSubpaths out. Callers mint them (SvgToGrid via `_emit_loop`, LayerBorder
## and LegacyHolePort via `RingRefit.mint_loop`) and keep their old refit as the fallback for an empty
## result.

## Cells². A piece this small that will not rebuild is dropped as a sliver instead of failing the
## whole split.
const DROP_AREA := 1e-4


## `outer` minus `holes` (closed SvgSubpaths, one space) as exact hole-free pieces, largest first.
## Empty when some piece bigger than DROP_AREA will not rebuild exactly -- the caller falls back.
static func split(outer: SvgSubpath, holes: Array[SvgSubpath]) -> Array[SvgSubpath]:
	var sources: Array[Dictionary] = [BoundaryStitch.subpath_source(outer)]
	var hole_rings: Array[PackedVector2Array] = []
	for h in holes:
		var src := BoundaryStitch.subpath_source(h)
		sources.append(src)
		hole_rings.append(src["samples"])
	var region := RegionBool.make(sources[0]["samples"], hole_rings)
	return split_regions(sources, [region] as Array[Dictionary])


## `regions` (RegionBool regions whose every ring runs along `sources` -- a face's
## `BoundaryStitch.source`, or a `subpath_source`) split into hole-free pieces rebuilt exactly from
## those sources, largest first, each wound this repo's CW-positive way. Empty when any piece bigger
## than DROP_AREA will not rebuild.
static func split_regions(sources: Array[Dictionary], regions: Array[Dictionary]) -> Array[SvgSubpath]:
	var st := BoundaryStitch.Stitcher.new(sources)
	var allowed: Dictionary[int, bool] = {}
	var own: Dictionary = {}
	for s in st.sources.size():
		allowed[s] = true
		own[s] = true
	var rings: Array[PackedVector2Array] = []
	for region in regions:
		var cut := RegionBool.split_holes(region)
		var box := RegionBool.bbox(region["outer"]).grow(1.0)
		for x: float in (cut["cuts"] as PackedFloat64Array):
			allowed[st.add(cut_source(x, box))] = true
		rings.append_array(cut["pieces"] as Array[PackedVector2Array])
	# Every ring is traced BEFORE any is built: a junction one ring registers splits every side it lies
	# on, so its neighbour across the cut must see it too.
	var traces: Array[Dictionary] = []
	var areas := PackedFloat64Array()
	for ring in rings:
		var area := absf(TopologyOps.signed_area(ring))
		var tr := st.trace(ring, allowed)
		if tr.is_empty():
			if area <= DROP_AREA:
				continue
			return [] as Array[SvgSubpath]
		traces.append(tr)
		areas.append(area)
	var built: Array[Dictionary] = []
	for i in traces.size():
		var sp := st.build(traces[i], own)
		if sp == null:
			if areas[i] <= DROP_AREA:
				continue
			return [] as Array[SvgSubpath]
		if TopologyOps.signed_area(RingRefit.sample_ring(sp)) < 0.0:
			sp = sp.reversed()
		built.append({"sp": sp, "area": areas[i]})
	built.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["area"]) > float(b["area"]))
	var out: Array[SvgSubpath] = []
	for b in built:
		out.append(b["sp"])
	return out


## The straight source a `split_holes` cut at `x` traces onto: a rectangle whose LEFT side is the cut
## line, spanning past `box` (the region being cut) so no other side of it comes near the region.
static func cut_source(x: float, box: Rect2) -> Dictionary:
	return BoundaryStitch.straight_source(PackedVector2Array([
		Vector2(x, box.position.y), Vector2(box.end.x + 1.0, box.position.y),
		Vector2(box.end.x + 1.0, box.end.y), Vector2(x, box.end.y)]))
