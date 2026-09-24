extends "res://tests/framework/test_case.gd"
## FillTriangulator -- the one fill chain the canvas and Fit Canvas's ghost share. Covers the plain
## ring (direct and planarized), `with_holes`' recoveries, the all-holes union behind recovery 1
## (touching/overlapping holes, islands), and the SVG kind's last-resort carve.


func _square(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


func _area(res: Dictionary) -> float:
	var world: PackedVector2Array = res["world"]
	var idx: PackedInt32Array = res["idx"]
	var area := 0.0
	for i in range(0, idx.size(), 3):
		area += absf((world[idx[i + 1]] - world[idx[i]]).cross(world[idx[i + 2]] - world[idx[i]])) * 0.5
	return area


# --- ring ----------------------------------------------------------------------

func test_a_simple_ring_triangulates_directly_with_no_outline_rings() -> void:
	var res := FillTriangulator.ring(_square(0, 0, 4, 4))
	assert_not_empty(res["idx"])
	assert_empty(res["rings"])
	assert_lt(absf(_area(res) - 16.0), 1e-4)


## A bowtie will not ear-clip; it falls back to its planarized pieces, one outline ring per piece.
func test_a_self_crossing_ring_falls_back_to_its_planarized_pieces() -> void:
	var bowtie := PackedVector2Array([Vector2(0, 0), Vector2(4, 4), Vector2(4, 0), Vector2(0, 4)])
	var res := FillTriangulator.ring(bowtie)
	assert_not_empty(res["idx"])
	assert_size(res["rings"], 2)
	assert_lt(absf(_area(res) - 8.0), 1e-3)


# --- with_holes ------------------------------------------------------------------

func test_with_no_usable_hole_it_is_the_plain_ring() -> void:
	var res := FillTriangulator.with_holes(_square(0, 0, 4, 4), [PackedVector2Array([Vector2(1, 1)])])
	assert_lt(absf(_area(res) - 16.0), 1e-4)


func test_a_clean_hole_is_cut_out_directly() -> void:
	var res := FillTriangulator.with_holes(_square(0, 0, 10, 10), [_square(2, 2, 4, 4)])
	assert_lt(absf(_area(res) - 96.0), 1e-3)


## Real bug, 2026-09-24: maga5.5_grid's imported outline carries 77 holes, several of which overlap
## or touch one another. No bridge can run between touching holes, and the old hole-by-hole recovery
## gave up on them -- the canvas then fell through to a seconds-long carve, and Fit Canvas's ghost
## (which had no carve) drew the whole outline as nothing. Unioned together they bridge directly.
func test_overlapping_holes_are_cut_out_as_their_union() -> void:
	var outer := _square(0, 0, 20, 20)
	var holes: Array = [_square(2, 2, 8, 8), _square(6, 6, 12, 12)]  # overlap 2x2
	var res := FillTriangulator.with_holes(outer, holes)
	assert_not_empty(res["idx"])
	assert_lt(absf(_area(res) - (400.0 - 36.0 - 36.0 + 4.0)), 0.05)


func test_holes_touching_at_an_edge_are_cut_out() -> void:
	var outer := _square(0, 0, 20, 20)
	var res := FillTriangulator.with_holes(outer, [_square(2, 2, 6, 6), _square(6, 2, 10, 6)])
	assert_not_empty(res["idx"])
	assert_lt(absf(_area(res) - (400.0 - 32.0)), 0.05)


## Four holes framing a square leave the parent's fill enclosed in the middle, inside none of them:
## that island stays FILLED (the bake subtracts each hole on its own and keeps it too).
func test_an_island_enclosed_by_overlapping_holes_stays_filled() -> void:
	var outer := _square(0, 0, 30, 30)
	var holes: Array = [_square(5, 5, 25, 10), _square(5, 20, 25, 25), _square(5, 5, 10, 25),
		_square(20, 5, 25, 25)]
	var res := FillTriangulator.bridge_planarized_rings(outer, holes)
	assert_false(res.is_empty())
	# 900 minus the 20x20 frame (400) plus the 10x10 island (100).
	assert_lt(absf(_area(res) - (900.0 - 400.0 + 100.0)), 0.1)


func test_cut_regions_unions_touching_holes_into_one() -> void:
	var cuts := FillTriangulator.cut_regions([_square(2, 2, 6, 6), _square(6, 2, 10, 6), _square(14, 2, 16, 4)])
	assert_size(cuts, 2)


## Ear clipping is not a simplicity test: a hole with a small self-crossing loop can triangulate fine
## on its own and still break the bridged polygon. Recovery 1 self-unions every ring and bridges again
## directly -- the cheap recovery that replaced a ~2.8s chained Clipper carve on a real 78-hole outline
## (2026-09-23). The filled area is the outer minus the hole's union.
func test_bridge_planarized_rings_recovers_a_hole_with_a_small_self_crossing() -> void:
	var outer := _square(0, 0, 100, 100)
	# A 20x20 square hole whose top edge folds back over itself between x=45 and x=47.
	var hole: PackedVector2Array = [Vector2(40, 40), Vector2(40, 60), Vector2(45, 60), Vector2(47, 62),
		Vector2(47, 58), Vector2(49, 60), Vector2(60, 60), Vector2(60, 40)]
	var res := FillTriangulator.bridge_planarized_rings(outer, [hole])
	assert_false(res.is_empty())
	var area := _area(res)
	assert_lt(area, 10000.0 - 390.0)  # the hole really is cut out ...
	assert_gt(area, 10000.0 - 420.0)  # ... and only the hole


func test_bridge_planarized_rings_gives_up_on_a_hole_outside_every_piece() -> void:
	var outer := _square(0, 0, 10, 10)
	assert_true(FillTriangulator.bridge_planarized_rings(outer, [_square(20, 20, 25, 25)]).is_empty())


# --- carved_pieces (the SVG kind's last resort) -----------------------------------------------

## Real bug, 2026-09-22 (maga5's imported black outline, 78 holes): a hole-bearing SVG fill whose ear
## clipping fails must have its holes CUT OUT by Clipper, never recovered by planarizing the bridged
## ring -- a self-union collapses every zero-width keyhole channel and so refills the very holes the
## bridge encoded. A 20x20 square hole whose bottom side detours up through itself, its 4x16 middle
## strip winding twice, 380 cells² under nonzero. It defeats ear clipping however it is bridged.
func test_carved_pieces_keeps_a_failing_holes_area_cut_out() -> void:
	var outer := _square(0, 0, 40, 40)
	var hole := PackedVector2Array([Vector2(10, 10), Vector2(30, 10), Vector2(30, 30), Vector2(20, 30),
		Vector2(20, 12), Vector2(24, 12), Vector2(24, 28), Vector2(10, 28)])
	# Guards that this really is the failing shape the recovery exists for.
	assert_empty(Geometry2D.triangulate_polygon(SvgFlatten.bridged_polygon(outer, [hole])))
	var pieces := FillTriangulator.carved_pieces(outer, [hole])
	assert_not_empty(pieces)
	var area := 0.0
	for piece in pieces:
		assert_not_empty(Geometry2D.triangulate_polygon(piece))
		area += absf(SvgFlatten.signed_area(piece))
	assert_lt(absf(area - (1600.0 - 380.0)), 1.0)


func test_carved_pieces_is_empty_without_holes() -> void:
	assert_empty(FillTriangulator.carved_pieces(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)]), []))
