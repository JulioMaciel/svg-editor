extends "res://tests/framework/test_case.gd"
## CrackSeal: bridging the thin V's of a Layer Outline's rim. See .claude/docs/LAYER_OUTLINES.md "Crack seal".

const MOUTH := 0.5
const DEPTH := 0.05


## A 4x4 square (wound signed_area > 0) with a V cut into its top edge: `opening` wide at the rim, `apex_y` deep.
func _notched(opening: float, apex_y: float = 3.4) -> PackedVector2Array:
	var h := opening * 0.5
	return PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(2.0 + h, 4), Vector2(2.0, apex_y),
		Vector2(2.0 - h, 4), Vector2(0, 4)])


func _area(ring: PackedVector2Array) -> float:
	return absf(TopologyOps.signed_area(ring))


func test_a_v_crack_is_bridged_across_its_opening() -> void:
	var ring := _notched(0.3)
	assert_gt(TopologyOps.signed_area(ring), 0.0)
	var res := CrackSeal.seal_counted(ring, MOUTH, DEPTH)
	var sealed: PackedVector2Array = res["ring"]
	assert_eq(res["bridges"], 1)
	assert_eq(sealed.size(), 6)  # the apex is gone
	assert_lt(absf(_area(sealed) - 16.0), 1e-6)  # the full square
	assert_false(Geometry2D.is_point_in_polygon(Vector2(2.0, 3.7), ring))
	assert_true(Geometry2D.is_point_in_polygon(Vector2(2.0, 3.7), sealed))
	assert_gt(TopologyOps.signed_area(sealed), 0.0)  # the winding is kept


func test_a_crack_wider_than_the_mouth_is_left_alone() -> void:
	var ring := _notched(0.6)
	assert_eq(CrackSeal.seal(ring, MOUTH, DEPTH), ring)


func test_a_ring_with_nothing_to_seal_comes_back_unchanged() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4), Vector2(0, 2)])
	assert_eq(CrackSeal.seal(square, MOUTH, DEPTH), square)


func test_a_shallow_dip_is_not_flattened() -> void:
	# 0.05 deep, but the sharpest corner turns 6 degrees: neither the depth nor the sharpness of a crack.
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(3, 4), Vector2(2.5, 3.97),
		Vector2(2, 3.95), Vector2(1.5, 3.97), Vector2(1, 4), Vector2(0, 4)])
	assert_eq(CrackSeal.seal(ring, 3.0, 0.1), ring)
	assert_eq(CrackSeal.seal(ring, 3.0, 0.01), ring)  # deep enough now, still not sharp


func test_a_smooth_notch_bottom_is_kept_but_a_sharp_one_is_not() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(3, 4)])
	for k in range(1, 12):  # a half circle of radius 1 dipping into the top edge, 15 degrees a step
		var a := PI * float(k) / 12.0
		pts.append(Vector2(2.0 + cos(a), 4.0 - sin(a)))
	pts.append_array(PackedVector2Array([Vector2(1, 4), Vector2(0, 4)]))
	assert_eq(CrackSeal.seal(pts, 2.5, DEPTH), pts)  # the sharpness gate keeps it
	assert_ne(CrackSeal.seal(pts, 2.5, DEPTH, 0.0), pts)  # without the gate it would be chorded across


func test_cracks_close_one_after_another() -> void:
	# A double crease: two V's side by side, each narrower than the mouth.
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(6, 0), Vector2(6, 4), Vector2(4.15, 4), Vector2(4.0, 3.4),
		Vector2(3.85, 4), Vector2(2.15, 4), Vector2(2.0, 3.4), Vector2(1.85, 4), Vector2(0, 4)])
	var res := CrackSeal.seal_counted(ring, MOUTH, DEPTH)
	assert_eq(res["bridges"], 2)
	var sealed: PackedVector2Array = res["ring"]
	assert_lt(absf(_area(sealed) - 24.0), 1e-6)


func test_seal_region_seals_the_outer_ring_and_keeps_the_holes() -> void:
	var hole := RegionBool.positive(PackedVector2Array([Vector2(1, 1), Vector2(1.5, 1), Vector2(1.5, 1.5), Vector2(1, 1.5)]))
	hole.reverse()
	var r := RegionBool.make(_notched(0.3), [hole] as Array[PackedVector2Array])
	var res := CrackSeal.seal_region(r, MOUTH, DEPTH)
	assert_eq(res["bridges"], 1)
	var sealed: Dictionary = res["region"]
	var holes: Array = sealed["holes"]
	assert_eq(holes.size(), 1)
	assert_eq(holes[0], hole)


func test_seal_region_with_nothing_to_seal_returns_the_region_itself() -> void:
	var r := RegionBool.make(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]))
	var res := CrackSeal.seal_region(r, MOUTH, DEPTH)
	assert_eq(res["bridges"], 0)
	assert_true(is_same(res["region"], r))


func test_a_spike_of_a_hole_is_sealed_from_the_holes_side() -> void:
	# A crack that reaches a hole is a thin spike of the hole: the hole loses it.
	var hole := RegionBool.positive(PackedVector2Array([Vector2(3, 3), Vector2(7, 3), Vector2(7, 7), Vector2(5.1, 7),
		Vector2(5.0, 8.5), Vector2(4.9, 7), Vector2(3, 7)]))
	hole.reverse()
	var outer := RegionBool.positive(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]))
	var res := CrackSeal.seal_region(RegionBool.make(outer, [hole] as Array[PackedVector2Array]), MOUTH, DEPTH)
	assert_eq(res["bridges"], 1)
	var sealed: Dictionary = res["region"]
	var holes: Array = sealed["holes"]
	var h: PackedVector2Array = holes[0]
	assert_lt(absf(_area(h) - 16.0), 1e-6)
	assert_lt(TopologyOps.signed_area(h), 0.0)  # still wound as a hole


func test_densify_gives_a_v_between_long_straight_sides_a_chord() -> void:
	# The sides run 5 cells with no vertex between the apex and their far ends (2 wide): only inserted points can bridge.
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(8, 0), Vector2(8, 6), Vector2(5, 6), Vector2(4, 1),
		Vector2(3, 6), Vector2(0, 6)])
	var r := RegionBool.make(ring)
	assert_eq(CrackSeal.seal_region(r, MOUTH, DEPTH)["bridges"], 0)
	assert_eq(CrackSeal.seal_region(r, MOUTH, DEPTH, 0.25)["bridges"], 1)
