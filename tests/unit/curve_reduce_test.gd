extends "res://tests/framework/test_case.gd"
## CurveReduce -- the priority-queue reducer behind the grid kind's Simplify (ShapeSimplify), which
## replaced AnchorReduce for that kind. Covers the result shape, the build()/at() prefix-replay
## contract, pinning, forbidden pairs, tolerance bounding, G1 continuity on smooth survivors, corner
## preservation, and even placement. See .claude/docs/SIMPLIFY.md.


# --- helpers -------------------------------------------------------------------

## A closed, all-straight regular polygon -- what every grid shape looks like to the reducer.
func _polygon(n: int, radius: float = 10.0) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		sp.add_anchor(Vector2(cos(a), sin(a)) * radius)
	return sp


func _square() -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]:
		sp.add_anchor(p)
	return sp


## A square with `per_side` extra collinear points along each edge -- exercises corner preservation
## against a run of removable straight-run vertices.
func _dense_square(per_side: int) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	var corners: Array[Vector2] = [Vector2(-10, -10), Vector2(10, -10), Vector2(10, 10), Vector2(-10, 10)]
	for c in 4:
		var a: Vector2 = corners[c]
		var b: Vector2 = corners[(c + 1) % 4]
		for k in per_side:
			sp.add_anchor(a.lerp(b, float(k) / float(per_side)))
	return sp


func _subpath_of(sp: SvgSubpath, res: Dictionary) -> SvgSubpath:
	var keep: PackedInt32Array = res["keep"]
	var ins: PackedVector2Array = res["in_handles"]
	var outs: PackedVector2Array = res["out_handles"]
	var o := SvgSubpath.new()
	o.closed = true
	for i in keep.size():
		o.add_anchor(sp.anchors[int(keep[i])], ins[i], outs[i])
	return o


func _adjacent_in_keep(keep: PackedInt32Array, a: int, b: int) -> bool:
	var m := keep.size()
	for i in m:
		var x := int(keep[i])
		var y := int(keep[(i + 1) % m])
		if (x == a and y == b) or (x == b and y == a):
			return true
	return false


# --- result shape ----------------------------------------------------------------

func test_keep_is_ascending_in_bounds_and_parallel_to_the_handles() -> void:
	var sp := _polygon(48)
	var res := CurveReduce.reduce(sp, 0.5)
	var keep: PackedInt32Array = res["keep"]
	assert_true(bool(res["changed"]))
	assert_size(res["in_handles"], keep.size())
	assert_size(res["out_handles"], keep.size())
	var prev := -1
	for i in keep:
		assert_gt(int(i), prev)
		assert_lt(int(i), sp.anchors.size())
		prev = int(i)


func test_the_source_subpath_is_never_mutated() -> void:
	var sp := _polygon(48)
	var before := sp.anchors.duplicate()
	CurveReduce.reduce(sp, 0.5)
	assert_eq(sp.anchors, before)


func test_a_tolerance_of_zero_removes_nothing() -> void:
	var sp := _polygon(48)
	var res := CurveReduce.reduce(sp, 0.0)
	assert_false(bool(res["changed"]))
	assert_size(res["keep"], 48)


func test_a_closed_subpath_never_drops_below_three_anchors() -> void:
	var sp := _polygon(24, 0.4)
	var res := CurveReduce.reduce(sp, 100.0)
	assert_gt((res["keep"] as PackedInt32Array).size(), 2)


# --- pinning -----------------------------------------------------------------------

func test_a_pinned_anchor_always_survives() -> void:
	var sp := _polygon(32)
	var pinned := {0: true, 7: true, 19: true}
	var res := CurveReduce.reduce(sp, 5.0, pinned)
	var keep: PackedInt32Array = res["keep"]
	for i in pinned.keys():
		assert_true(keep.has(int(i)))


func test_pinning_every_anchor_reduces_nothing() -> void:
	var sp := _polygon(12)
	var pinned := {}
	for i in 12:
		pinned[i] = true
	assert_false(bool(CurveReduce.reduce(sp, 5.0, pinned)["changed"]))


# --- forbidden pairs: a foreign edge is never hijacked ------------------------------

## Only anchors 3 and 4 are removable, between two PINNED endpoints 2 and 5 -- removing both would
## make 2 and 5 directly adjacent, which `forbidden` must prevent while still allowing ONE of them to
## go.
func test_forbidden_pair_keeps_a_buffer_vertex_between_two_pinned_anchors() -> void:
	var sp := _polygon(8, 10.0)
	var pinned := {0: true, 1: true, 2: true, 5: true, 6: true, 7: true}
	var forbidden := {CurveReduce.pair_key(2, 5): true}
	var res := CurveReduce.reduce(sp, 100.0, pinned, forbidden)
	var keep: PackedInt32Array = res["keep"]
	assert_false(_adjacent_in_keep(keep, 2, 5))


## The same shape WITHOUT the constraint collapses both 3 and 4, confirming the constraint above is
## actually doing something (not just an already-unreachable case).
func test_without_the_forbidden_pair_the_same_shape_does_collapse_fully() -> void:
	var sp := _polygon(8, 10.0)
	var pinned := {0: true, 1: true, 2: true, 5: true, 6: true, 7: true}
	var res := CurveReduce.reduce(sp, 100.0, pinned, {})
	var keep: PackedInt32Array = res["keep"]
	assert_true(_adjacent_in_keep(keep, 2, 5))


# --- build() / at(): the prefix-replay contract -------------------------------------

func test_at_replays_the_same_result_a_fresh_reduce_would_give() -> void:
	var sp := _polygon(48)
	var seq := CurveReduce.build(sp, {}, {}, 2.0)
	for tol in [0.05, 0.2, 0.5, 1.0]:
		var replayed := CurveReduce.at(seq, tol)
		var fresh := CurveReduce.reduce(sp, tol)
		assert_eq(replayed["keep"], fresh["keep"])


func test_a_looser_tolerance_never_keeps_more_anchors() -> void:
	var sp := _polygon(48)
	var seq := CurveReduce.build(sp, {}, {}, 2.0)
	var tight := CurveReduce.at(seq, 0.1)
	var loose := CurveReduce.at(seq, 1.5)
	assert_lt((loose["keep"] as PackedInt32Array).size(),
		(tight["keep"] as PackedInt32Array).size() + 1)


func test_at_zero_tolerance_reports_unchanged_with_original_handles() -> void:
	var sp := _polygon(48)
	var seq := CurveReduce.build(sp, {}, {}, 2.0)
	var res := CurveReduce.at(seq, 0.0)
	assert_false(bool(res["changed"]))
	assert_size(res["keep"], 48)
	assert_eq(res["out_handles"], sp.out_handles)


# --- tolerance bounding: the result stays within tol of the ORIGINAL shape ----------

func test_the_result_stays_within_tolerance_of_the_original() -> void:
	var tol := 0.25
	var sp := _polygon(64, 20.0)
	var res := CurveReduce.reduce(sp, tol)
	assert_true(bool(res["changed"]))
	var reduced := _subpath_of(sp, res)
	var dense := reduced.sample(64.0)
	for p in sp.anchors:
		var best := INF
		for j in range(dense.size() - 1):
			best = minf(best, p.distance_to(
				Geometry2D.get_closest_point_to_segment(p, dense[j], dense[j + 1])))
		assert_lt(best, tol * 2.0)


# --- G1 continuity: a smooth survivor's handles are anti-parallel ------------------

func test_a_smooth_survivors_handles_are_anti_parallel() -> void:
	var sp := _polygon(64, 20.0)
	var res := CurveReduce.reduce(sp, 0.3)
	assert_true(bool(res["changed"]))
	var corners: PackedInt32Array = res["corners"]
	var corner_set := {}
	for c in corners:
		corner_set[int(c)] = true
	var ins: PackedVector2Array = res["in_handles"]
	var outs: PackedVector2Array = res["out_handles"]
	var checked := 0
	for pos in ins.size():
		if corner_set.has(pos):
			continue
		var h_in: Vector2 = ins[pos]
		var h_out: Vector2 = outs[pos]
		if h_in.length_squared() < 1e-9 or h_out.length_squared() < 1e-9:
			continue
		var angle := rad_to_deg(h_in.normalized().angle_to(-h_out.normalized()))
		assert_lt(absf(angle), 1.0)
		checked += 1
	assert_gt(checked, 0)  # sanity: the fixture actually produced smooth survivors to check


# --- corners: a real corner is never rounded away ----------------------------------

func test_a_dense_square_keeps_exactly_its_four_corners() -> void:
	var sp := _dense_square(10)  # 40 anchors, 10 per side, all collinear within a side
	var res := CurveReduce.reduce(sp, 2.0)
	assert_true(bool(res["changed"]))
	assert_size(res["keep"], 4)
	assert_size(res["corners"], 4)


## A corner between two LONG legs must never be removed, however loose the tolerance -- only a
## sub-tolerance jaggy corner may smooth away.
func test_a_corner_between_long_legs_survives_even_loose_tolerance() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2(0, 0), Vector2(50, 0), Vector2(50, 50), Vector2(0, 50)]:
		sp.add_anchor(p)
	var res := CurveReduce.reduce(sp, 5.0)  # loose, but each leg is 50 long
	assert_size(res["keep"], 4)


# --- placement: survivors spread by curvature, not vertex index --------------------

func test_survivors_of_a_regular_polygon_are_evenly_spaced() -> void:
	var n := 48
	var sp := _polygon(n, 10.0)
	# Tight enough that the reducer keeps more than the bare 3-point minimum (a triangle already
	# approximates a 10-radius circle within about 0.06, see the class doc's own quality claim) --
	# loose enough to still remove most of the 48.
	var res := CurveReduce.reduce(sp, 0.02)
	var keep: PackedInt32Array = res["keep"]
	assert_gt(keep.size(), 3)
	var gaps: Array[int] = []
	for i in keep.size():
		var a := int(keep[i])
		var b := int(keep[(i + 1) % keep.size()])
		var gap := (b - a + n) % n
		if gap == 0:
			gap = n
		gaps.append(gap)
	var min_gap := gaps[0]
	var max_gap := gaps[0]
	for g in gaps:
		min_gap = mini(min_gap, g)
		max_gap = maxi(max_gap, g)
	assert_lt(max_gap, min_gap * 2 + 1)  # a symmetric shape should not leave a lopsided gap


# --- open subpaths: endpoints are always kept --------------------------------------

func test_an_open_subpaths_endpoints_are_never_removed() -> void:
	var sp := SvgSubpath.new()
	sp.closed = false
	for i in 20:
		sp.add_anchor(Vector2(float(i), 0.05 * sin(float(i))))
	var res := CurveReduce.reduce(sp, 1.0)
	var keep: PackedInt32Array = res["keep"]
	assert_eq(int(keep[0]), 0)
	assert_eq(int(keep[keep.size() - 1]), 19)
