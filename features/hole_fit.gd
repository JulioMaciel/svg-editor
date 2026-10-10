class_name HoleFit
extends RefCounted
## How a closed polygon sits against a REGION (RegionBool.make(outer, holes)): the one geometric question
## behind Make Hole on both asset kinds (FaceHoles, SvgHoles). Pure: points in, an enum out.
## .claude/docs/HOLES.md "Make / Release".

enum Fit {
	ENCLOSED,       ## wholly inside the region's SOLID part, clear of every ring -- can become one more hole
	TOUCHES,        ## inside the solid part but running along a ring (a hole there would be degenerate)
	OVERLAPS_HOLE,  ## inside the outer ring, but partly over one of its holes
	IN_HOLE,        ## inside the outer ring, wholly over holes -- the shape beneath shows nothing here
	OUTSIDE,        ## reaches past the outer ring (or has no area)
}

## Cells^2. Areas at or below this count as nothing -- Clipper's own noise on 0.1-grid input is far smaller.
const AREA_EPS := 1e-4
## Cells. A polygon grown by this still inside the region is clear of every ring (ENCLOSED, not TOUCHES).
const RIM_EPS := 1e-3


static func classify(inner: PackedVector2Array, region: Dictionary) -> int:
	if inner.size() < 3:
		return Fit.OUTSIDE
	var sub := RegionBool.make(RegionBool.positive(inner))
	var inner_area := RegionBool.net_area(sub)
	if inner_area <= AREA_EPS:
		return Fit.OUTSIDE
	var outside_region := _area(RegionBool.difference([sub], [region]))
	if outside_region <= AREA_EPS:
		var grown: Array[Dictionary] = []
		for piece in RegionBool.offset_polygon(RegionBool.positive(inner), RIM_EPS, Geometry2D.JOIN_MITER):
			if piece.size() >= 3:
				grown.append(RegionBool.make(piece))
		if _area(RegionBool.difference(grown, [region])) <= AREA_EPS:
			return Fit.ENCLOSED
		return Fit.TOUCHES
	var outside_outer := _area(RegionBool.difference([sub], [RegionBool.make(region["outer"])]))
	var in_solid := inner_area - outside_region
	if outside_outer > AREA_EPS:
		return Fit.OUTSIDE
	return Fit.IN_HOLE if in_solid <= AREA_EPS else Fit.OVERLAPS_HOLE


## Cells^2 where `a` and `b` (plain polygons) overlap.
static func overlap_area(a: PackedVector2Array, b: PackedVector2Array) -> float:
	if a.size() < 3 or b.size() < 3:
		return 0.0
	var ra := RegionBool.make(RegionBool.positive(a))
	var rb := RegionBool.make(RegionBool.positive(b))
	return RegionBool.net_area(ra) - _area(RegionBool.difference([ra], [rb]))


## Cells^2 of the plain polygon `inner` that lies OUTSIDE the plain polygon `outer` (0 = wholly inside).
static func outside_area(inner: PackedVector2Array, outer: PackedVector2Array) -> float:
	if inner.size() < 3:
		return 0.0
	return absf(TopologyOps.signed_area(inner)) - overlap_area(inner, outer)


## True when `holes` still describe a region of `outer`: every hole lies inside it and no two holes overlap.
## The one rule Simplify (per ring), Grow and Mirror re-check after they rewrite rings.
static func rings_fit(outer: PackedVector2Array, holes: Array[PackedVector2Array]) -> bool:
	var boxes: Array[Rect2] = []
	for h in holes:
		boxes.append(RegionBool.bbox(h))
	for i in holes.size():
		if outside_area(holes[i], outer) > AREA_EPS:
			return false
		for j in range(i):
			if boxes[i].intersects(boxes[j]) and overlap_area(holes[i], holes[j]) > AREA_EPS:
				return false
	return true


static func _area(regions: Array[Dictionary]) -> float:
	var total := 0.0
	for r in regions:
		total += RegionBool.net_area(r)
	return total
