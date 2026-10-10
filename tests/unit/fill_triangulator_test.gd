extends "res://tests/framework/test_case.gd"
## FillTriangulator -- the one fill chain the canvas and Fit Canvas's ghost share. Covers the plain
## ring (direct and planarized), the all-holes union (touching/overlapping holes) and the SVG kind's
## last-resort carve.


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


# --- cut_regions ------------------------------------------------------------------

func test_cut_regions_unions_touching_holes_into_one() -> void:
	var cuts := FillTriangulator.cut_regions([_square(2, 2, 6, 6), _square(6, 2, 10, 6), _square(14, 2, 16, 4)])
	assert_size(cuts, 2)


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


# --- holed (a grid face with hole rings) ---------------------------------------------------------

func test_holed_fill_is_the_net_area_and_rings_skip_the_bridge() -> void:
	var res := FillTriangulator.holed(_square(0, 0, 10, 10), [_square(3, 3, 7, 7)] as Array[PackedVector2Array])
	assert_not_empty(res["idx"])
	assert_lt(absf(_area(res) - 84.0), 1e-3)
	assert_size(res["rings"], 2)


func test_holed_fill_is_winding_agnostic() -> void:
	var cw := _square(3, 3, 7, 7)
	cw.reverse()
	var res := FillTriangulator.holed(_square(0, 0, 10, 10), [cw] as Array[PackedVector2Array])
	assert_lt(absf(_area(res) - 84.0), 1e-3)


func test_holed_with_two_holes() -> void:
	var holes: Array[PackedVector2Array] = [_square(1, 1, 3, 3), _square(6, 6, 9, 9)]
	var res := FillTriangulator.holed(_square(0, 0, 10, 10), holes)
	assert_lt(absf(_area(res) - (100.0 - 4.0 - 9.0)), 1e-3)
	assert_size(res["rings"], 3)


func test_holed_without_holes_is_ring() -> void:
	var res := FillTriangulator.holed(_square(0, 0, 4, 4), [] as Array[PackedVector2Array])
	assert_empty(res["rings"])
	assert_lt(absf(_area(res) - 16.0), 1e-4)


## The failing hole of `test_carved_pieces_keeps_a_failing_holes_area_cut_out`: the bridge will not ear-clip,
## so `holed` carves -- and the carve keeps the hole cut out (never the planarize refill).
func test_holed_falls_to_the_carve_and_keeps_the_hole() -> void:
	var hole := PackedVector2Array([Vector2(10, 10), Vector2(30, 10), Vector2(30, 30), Vector2(20, 30),
		Vector2(20, 12), Vector2(24, 12), Vector2(24, 28), Vector2(10, 28)])
	var res := FillTriangulator.holed(_square(0, 0, 40, 40), [hole] as Array[PackedVector2Array])
	assert_not_empty(res["idx"])
	assert_lt(absf(_area(res) - (1600.0 - 380.0)), 1.0)
