extends "res://tests/framework/test_case.gd"
## ShapeBridge: two shapes join into one across the gap between their picked corners, exactly and in
## place -- see .claude/docs/TOPOLOGY_OPS.md "Bridge".


## A closed shape through `pts` on `layer`; `curves[i]` (optional) is `[cp1, cp2]` for a CUBIC side
## `pts[i] -> pts[i + 1]`, or null for a straight one. Returns `[face id, vertex ids...]`.
func _poly(doc: AssetDocument, layer: int, pts: Array, curves: Array = []) -> Array[int]:
	var ids := PackedInt32Array()
	for p: Vector2 in pts:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		var eid := doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
		if i < curves.size() and curves[i] != null:
			var e := doc.edges.get_edge(eid)
			e.curve = EdgeData.CurveKind.CUBIC
			e.cp1 = curves[i][0]
			e.cp2 = curves[i][1]
	var out: Array[int] = [doc.faces.add(ids, layer, Color.BROWN)]
	for v in ids:
		out.append(v)
	return out


func _positions(doc: AssetDocument, fid: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in doc.faces.get_face(fid).loop:
		out.append(doc.vertices.get_pos(v))
	return out


## `run` appears in `loop` as consecutive entries, cyclically.
func _has_run(loop: PackedInt32Array, run: Array[int]) -> bool:
	var n := loop.size()
	var start := loop.find(run[0])
	if start == -1:
		return false
	for k in run.size():
		if loop[(start + k) % n] != run[k]:
			return false
	return true


func _area(doc: AssetDocument, fid: int) -> float:
	return absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))))


## Two 4x4 squares 2 cells apart, each picked at its two corners facing the other.
func test_two_squares_join_across_the_gap() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
	doc.faces.get_face(a[0]).name = "Body"
	var p := ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], a[0])
	assert_eq(p["refusal"], "")
	assert_eq(ShapeBridge.apply(doc, p), a[0])
	assert_eq(doc.faces.ids(), [a[0]] as Array[int], "the backmost keeps its id, the other is absorbed")
	assert_eq(doc.faces.get_face(a[0]).name, "Body")
	assert_eq(_positions(doc, a[0]), [Vector2(4, 4), Vector2(0, 4), Vector2(0, 0), Vector2(4, 0),
		Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)] as Array[Vector2])
	assert_eq(doc.edges.find_between(a[2], a[3]), -1, "the facing sides are gone")
	assert_eq(doc.edges.find_between(b[1], b[4]), -1)
	var bridge := doc.edges.find_between(a[2], b[1])
	assert_ne(bridge, -1)
	assert_false(doc.edges.get_edge(bridge).is_curved(), "a bridge is straight")
	assert_ne(doc.edges.find_between(b[4], a[3]), -1)
	assert_eq(doc.edges.size(), 8)
	assert_eq(doc.vertices.size(), 8, "no vertex minted, none lost")
	assert_true(absf(_area(doc, a[0]) - 40.0) < 1e-4, "16 + 16 + the 2x4 gap")
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## The PICKED shape keeps -- the backmost or the front one -- and the other is absorbed with its slot.
func test_the_picked_shape_keeps_its_slot() -> void:
	for keep_the_front: bool in [false, true]:
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
		var mid := _poly(doc, layer, [Vector2(20, 0), Vector2(21, 0), Vector2(21, 1)])
		var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
		doc.faces.bring_to_front(a[0])  # paint order is now mid, b, a: b is the backmost bridged shape
		var keeper: int = a[0] if keep_the_front else b[0]
		var p := ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], keeper)
		assert_eq(p["refusal"], "")
		assert_eq(p["keep"], keeper)
		assert_false(p["provisional"])
		assert_eq(ShapeBridge.apply(doc, p), keeper)
		assert_eq(doc.faces.ids_in_layer(layer), [mid[0], keeper] as Array[int], "front keeps: %s" % keep_the_front)


## Corners that aren't neighbours: the arc between them facing the gap goes, with its inner vertex.
func test_non_adjacent_corners_drop_the_arc_facing_the_gap() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(5, 2), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(7, 0), Vector2(10, 0), Vector2(10, 4), Vector2(7, 4)])
	var p := ShapeBridge.plan(doc, [a[2], a[4], b[1], b[4]], a[0])
	assert_eq(p["refusal"], "")
	ShapeBridge.apply(doc, p)
	assert_eq(_positions(doc, a[0]), [Vector2(4, 4), Vector2(0, 4), Vector2(0, 0), Vector2(4, 0),
		Vector2(7, 0), Vector2(10, 0), Vector2(10, 4), Vector2(7, 4)] as Array[Vector2])
	assert_false(doc.vertices.has(a[3]), "the tip facing the gap is gone")
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_opposite_windings_splice() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 0), Vector2(6, 4), Vector2(10, 4), Vector2(10, 0)])
	var p := ShapeBridge.plan(doc, [a[2], a[3], b[1], b[2]], a[0])
	assert_eq(p["refusal"], "")
	ShapeBridge.apply(doc, p)
	assert_eq(doc.faces.size(), 1)
	assert_true(absf(_area(doc, a[0]) - 40.0) < 1e-4)
	assert_true(RingRefit.is_simple_ring(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(a[0]))))


func test_kept_curves_keep_their_handles() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var bow := [Vector2(1, -1), Vector2(-1, -1)]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)], [bow])
	ShapeBridge.apply(doc, ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], a[0]))
	var e := doc.edges.get_edge(doc.edges.find_between(b[1], b[2]))
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(e.cp1, Vector2(1, -1))
	assert_eq(e.cp2, Vector2(-1, -1))


func test_absorbed_sides_move_to_the_keepers_layer() -> void:
	var doc := AssetDocument.new()
	var la := doc.layers.order()[0]
	var lb := doc.layers.add("Top")
	var a := _poly(doc, la, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, lb, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
	ShapeBridge.apply(doc, ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], a[0]))
	for eid in doc.edges.ids():
		assert_eq(doc.edges.get_edge(eid).layer, la)


## untitled_svg_grid's f366 (banner body, curved concave top) and f194 (small triangle beside its
## top-right corner), as stored. Hull flattened the whole top; Bridge fills only the wedge.
func test_banner_and_triangle_fill_only_the_wedge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var body := _poly(doc, layer, [
		Vector2(12.46544, 73.40402), Vector2(14.08743, 73.76316), Vector2(14.1, 73.9), Vector2(13.7, 76.6),
		Vector2(13.7, 77.0), Vector2(14.8, 74.2), Vector2(14.96076, 73.92325), Vector2(30.0, 74.4),
		Vector2(31.9, 74.2), Vector2(34.1, 73.8), Vector2(35.75104, 73.53724), Vector2(39.3, 76.0),
		Vector2(40.3, 79.6), Vector2(38.8, 80.8), Vector2(22.6, 84.2), Vector2(10.9, 81.5),
		Vector2(8.3, 79.7), Vector2(9.5, 75.1), Vector2(10.22942, 73.15270), Vector2(10.8, 73.5),
		Vector2(11.6, 74.5), Vector2(11.9, 74.2)], [
		[Vector2(0.5228, 0.12991), Vector2(-0.55933, -0.10955)],
		[Vector2(0.03117, 0.03336), Vector2(0.0265, -0.06435)],
		[Vector2(-0.06875, 0.16875), Vector2(0.00625, -0.6125)],
		[Vector2(-0.06875, 0.35), Vector2(-0.0375, 0.0875)],
		[Vector2(0.075, -0.225), Vector2(-0.075, 0.2375)],
		[Vector2(0.04743, -0.11856), Vector2(-0.04791, 0.04682)],
		[Vector2(4.61044, 0.78899), Vector2(-4.55587, 0.62847)],
		[Vector2(0.61724, -0.08514), Vector2(-0.61863, 0.04731)],
		[Vector2(0.75178, -0.05749), Vector2(-0.73278, 0.13521)],
		[Vector2(0.54763, -0.10104), Vector2(-0.54549, 0.13638)],
		null,
		null,
		[Vector2(0.0, 0.16608), Vector2(0.83545, -0.51682)],
		[Vector2(-4.72684, 2.9526), Vector2(5.48107, 0.23372)],
		[Vector2(-4.81875, -0.2375), Vector2(3.03125, 1.575)],
		[Vector2(-0.93105, -0.53884), Vector2(0.88063, 0.5871)],
		[Vector2(0.38495, -1.53981), Vector2(-0.51006, 1.50792)],
		[Vector2(0.25474, -0.74225), Vector2(-0.186, 0.43811)],
		[Vector2(0.05521, -0.04978), Vector2(-0.40264, -0.32005)],
		[Vector2(0.65, 0.49375), Vector2(-0.0625, -0.39375)],
		[Vector2(0.04375, 0.45625), Vector2(-0.2375, 0.74376)],
		[Vector2(0.26222, -0.64362), Vector2(-0.22853, 0.03152)]])
	var tri := _poly(doc, layer, [Vector2(39.1, 75.5), Vector2(38.2, 72.9), Vector2(37.2, 73.2)], [
		[Vector2(0.025, -0.14375), Vector2(0.0875, 0.10625)],
		[Vector2(-0.01852, -0.0204), Vector2(0.23557, -0.16822)]])
	var top_curve := doc.edges.find_between(body[7], body[8])  # the big sag of the concave top
	var before_area := _area(doc, body[0]) + _area(doc, tri[0])
	var p := ShapeBridge.plan(doc, [body[11], body[12], tri[3], tri[1]], body[0])
	assert_eq(p["refusal"], "")
	assert_eq(ShapeBridge.apply(doc, p), body[0])
	var loop := doc.faces.get_face(body[0]).loop
	assert_true(_has_run(loop, [body[11], tri[3], tri[2], tri[1], body[12]] as Array[int]),
		"body corner -> triangle's curved top -> body corner")
	assert_eq(loop.size(), 25)
	assert_eq(doc.edges.find_between(body[7], body[8]), top_curve, "the concave top is untouched")
	assert_eq(doc.edges.get_edge(top_curve).cp1, Vector2(4.61044, 0.78899))
	var gap := _area(doc, body[0]) - before_area
	assert_gt(gap, 0.5)
	assert_lt(gap, 3.0, "only the wedge is filled, not the whole top")
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_refuses_anything_but_two_corners_on_each_of_two_shapes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
	var before := doc.to_json()
	for raw: Array in [[a[2], a[3], b[1]], [a[1], a[2], a[3], a[4]], [a[2], a[3], a[4], b[1]],
			[a[1], a[2], a[3], b[1], b[4]]]:
		var vids: Array[int] = []
		vids.assign(raw)
		var p := ShapeBridge.plan(doc, vids, -1)
		assert_ne(p["refusal"], "", str(vids))
		assert_eq(ShapeBridge.apply(doc, p), -1)
	assert_eq(doc.to_json(), before)


func test_refuses_overlapping_shapes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(3, 0), Vector2(7, 0), Vector2(7, 4), Vector2(3, 4)])
	assert_contains(ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], a[0])["refusal"], "overlap")


## Corners on the far side of one shape: every bridge would have to cross it.
func test_refuses_corners_whose_bridges_cross_a_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 1), Vector2(10, 1), Vector2(10, 3), Vector2(6, 3)])
	var before := doc.to_json()
	assert_ne(ShapeBridge.plan(doc, [a[1], a[4], b[1], b[4]], a[0])["refusal"], "")
	assert_eq(doc.to_json(), before)


func test_refuses_components_and_compounds() -> void:
	for flavour: String in ["master", "instance", "part", "locked"]:
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
		var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
		var c := _poly(doc, layer, [Vector2(20, 0), Vector2(21, 0), Vector2(21, 1)])
		var fa := doc.faces.get_face(a[0])
		match flavour:

			"master": fa.component_master = true
			"instance": fa.instance_of = c[0]
			"part": fa.part_of = c[0]
			"locked": doc.layers.set_locked(layer, true)
		assert_ne(ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], a[0])["refusal"], "", flavour)


func test_refuses_a_facing_vertex_shared_with_a_third_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(5, 2), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(7, 0), Vector2(10, 0), Vector2(10, 4), Vector2(7, 4)])
	var tip := a[3]
	var x := doc.vertices.add(Vector2(6, 2))
	var y := doc.vertices.add(Vector2(5, 3))
	TopologyOps.connect_vertices(doc, tip, x, layer)
	TopologyOps.connect_vertices(doc, x, y, layer)
	TopologyOps.connect_vertices(doc, y, tip, layer)
	doc.faces.add(PackedInt32Array([tip, x, y]), layer, Color.RED)
	assert_contains(ShapeBridge.plan(doc, [a[2], a[4], b[1], b[4]], a[0])["refusal"], "shared")


## The cheap structural half -- what the toolbar gates on, run on every selection change.
func test_pair_is_the_cheap_structural_half() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
	var ok := ShapeBridge.pair(doc, [a[2], a[3], b[1], b[4]])
	assert_eq(ok["refusal"], "")
	var shapes: Array[int] = ok["pair"]
	shapes.sort()
	assert_eq(shapes, [a[0], b[0]] as Array[int])
	assert_eq((ok["picks"] as Dictionary).size(), 2)
	assert_ne(ShapeBridge.pair(doc, [a[2], a[3], b[1]])["refusal"], "", "3 corners")
	assert_ne(ShapeBridge.pair(doc, [a[1], a[2], a[3], a[4]])["refusal"], "", "one shape's 4 corners")
	assert_ne(ShapeBridge.pair(doc, [a[2], a[3], a[4], b[1]])["refusal"], "", "3 + 1")
	assert_eq(ShapeBridge.pair(null, [] as Array[int])["refusal"], "grid assets only")
	# Structure only: overlapping shapes still pair, and `plan` is the one that refuses them.
	var c := _poly(doc, layer, [Vector2(3, 0), Vector2(7, 0), Vector2(7, 4), Vector2(3, 4)])
	assert_eq(ShapeBridge.pair(doc, [a[2], a[3], c[1], c[4]])["refusal"], "")


## No target yet: the planner answers against the backmost shape, flagged provisional, so the panel can
## show a real refusal at once -- and apply never runs on it.
func test_no_target_plans_provisionally_and_apply_refuses() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
	var before := doc.to_json()
	var p := ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], -1)
	assert_eq(p["refusal"], "")
	assert_true(p["provisional"])
	assert_eq(p["keep"], a[0], "provisionally the backmost")
	assert_eq(ShapeBridge.apply(doc, p), -1)
	assert_eq(doc.to_json(), before)


func test_the_target_must_be_one_of_the_two_shapes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
	var c := _poly(doc, layer, [Vector2(20, 0), Vector2(21, 0), Vector2(21, 1)])
	var p := ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], c[0])
	assert_contains(p["refusal"], "not one of the two shapes")
	assert_eq(ShapeBridge.apply(doc, p), -1)


## The geometry never depends on who keeps: both choices agree on legality and on the gap, and only the
## surviving id differs.
func test_either_shape_can_keep_and_the_gap_is_the_same() -> void:
	var made: Array[Dictionary] = []
	for keep_a: bool in [true, false]:
		var doc := AssetDocument.new()
		var layer := doc.layers.order()[0]
		var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
		var b := _poly(doc, layer, [Vector2(6, 0), Vector2(10, 0), Vector2(10, 4), Vector2(6, 4)])
		var keeper: int = a[0] if keep_a else b[0]
		var p := ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], keeper)
		assert_eq(p["refusal"], "")
		assert_eq(ShapeBridge.apply(doc, p), keeper)
		assert_eq(doc.faces.ids(), [keeper] as Array[int])
		assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))
		made.append({"area": _area(doc, keeper), "gap": p["gap_area"], "edges": doc.edges.size()})
	assert_true(absf(float(made[0]["area"]) - float(made[1]["area"])) < 1e-4)
	assert_true(absf(float(made[0]["gap"]) - float(made[1]["gap"])) < 1e-4)
	assert_eq(made[0]["edges"], made[1]["edges"])


func test_refusals_do_not_depend_on_who_keeps() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _poly(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var b := _poly(doc, layer, [Vector2(3, 0), Vector2(7, 0), Vector2(7, 4), Vector2(3, 4)])
	for keep: int in [a[0], b[0], -1]:
		assert_contains(ShapeBridge.plan(doc, [a[2], a[3], b[1], b[4]], keep)["refusal"], "overlap", str(keep))
	var c := _poly(doc, layer, [Vector2(20, 1), Vector2(24, 1), Vector2(24, 3), Vector2(20, 3)])
	for keep: int in [a[0], c[0], -1]:
		assert_ne(ShapeBridge.plan(doc, [a[1], a[4], c[1], c[4]], keep)["refusal"], "", str(keep))


# --- a holed shape (HOLES.md): the rings ride along, nothing is minted for them -------------------------

const Fx := preload("res://tests/framework/holes_fixture.gd")


## A 10x10 donut (hole inset 3) and a 4x4 square 2 cells to its right, joined at the facing corners.
func _donut_and_square(doc: AssetDocument, layer: int) -> Dictionary:
	var d := Fx.donut(doc, layer, Vector2i(0, 0), 10, 3)
	var sq := _poly(doc, layer, [Vector2(12, 3), Vector2(16, 3), Vector2(16, 7), Vector2(12, 7)])
	var outer: PackedInt32Array = d["outer"]  # (0,0) (10,0) (10,10) (0,10)
	return {"donut": d, "sq": sq, "verts": [outer[1], outer[2], sq[1], sq[4]] as Array[int]}


func test_a_holed_shape_bridges_to_a_plain_one_and_keeps_its_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var s := _donut_and_square(doc, layer)
	var d: Dictionary = s["donut"]
	var fid := int(d["face"])
	var hole: PackedInt32Array = d["hole"]
	var p := ShapeBridge.plan(doc, s["verts"], fid)
	assert_eq(p["refusal"], "")
	assert_eq(ShapeBridge.apply(doc, p), fid)
	var f := doc.faces.get_face(fid)
	assert_eq(f.holes.size(), 1)
	assert_eq(f.holes[0], hole, "the hole's own vertex ids, no copy")
	assert_eq(doc.faces.ids(), [fid] as Array[int])
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_the_holed_shape_may_be_the_one_absorbed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var s := _donut_and_square(doc, layer)
	var d: Dictionary = s["donut"]
	var sq: Array[int] = s["sq"]
	var p := ShapeBridge.plan(doc, s["verts"], sq[0])
	assert_eq(p["refusal"], "")
	assert_eq(ShapeBridge.apply(doc, p), sq[0])
	var f := doc.faces.get_face(sq[0])
	assert_eq(f.holes.size(), 1)
	assert_eq(f.holes[0], d["hole"])
	assert_false(doc.faces.has(int(d["face"])))
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_two_holed_shapes_join_with_both_holes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := Fx.donut(doc, layer, Vector2i(0, 0), 10, 3)
	var b := Fx.donut(doc, layer, Vector2i(12, 0), 10, 3)
	var ao: PackedInt32Array = a["outer"]
	var bo: PackedInt32Array = b["outer"]
	var p := ShapeBridge.plan(doc, [ao[1], ao[2], bo[0], bo[3]] as Array[int], int(a["face"]))
	assert_eq(p["refusal"], "")
	ShapeBridge.apply(doc, p)
	var f := doc.faces.get_face(int(a["face"]))
	assert_eq(f.holes.size(), 2)
	assert_true(f.holes.has(a["hole"]) and f.holes.has(b["hole"]))
	assert_eq(f.rings().size(), 3)


func test_the_absorbed_holes_edges_move_to_the_keepers_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var a := Fx.donut(doc, layer, Vector2i(0, 0), 10, 3)
	var b := Fx.donut(doc, other, Vector2i(12, 0), 10, 3)
	var ao: PackedInt32Array = a["outer"]
	var bo: PackedInt32Array = b["outer"]
	var p := ShapeBridge.plan(doc, [ao[1], ao[2], bo[0], bo[3]] as Array[int], int(a["face"]))
	ShapeBridge.apply(doc, p)
	var hole: PackedInt32Array = b["hole"]
	for i in hole.size():
		var eid := doc.edges.find_between(hole[i], hole[(i + 1) % hole.size()])
		assert_eq(doc.edges.get_edge(eid).layer, layer)


func test_a_corner_on_a_hole_ring_is_not_a_bridge_corner() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var s := _donut_and_square(doc, layer)
	var d: Dictionary = s["donut"]
	var hole: PackedInt32Array = d["hole"]
	var sq: Array[int] = s["sq"]
	var p := ShapeBridge.plan(doc, [hole[1], hole[2], sq[1], sq[4]] as Array[int], int(d["face"]))
	assert_ne(p["refusal"], "")
