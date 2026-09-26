extends "res://tests/framework/test_case.gd"
## SnapRepair -- gives back, ON the 0.1 grid, the faces a 0.1 snap broke (FitCanvas's scale). Covers
## the candidate positions, the renderer's own "draws" test, a vertex move that lifts a corner off
## the side it was snapped onto, a stacked sliver kept alive, bow shrinking (and a full flatten stored
## STRAIGHT), and the two refusals: a vertex the caller left out of `exact`, and a move that would
## break a protected neighbour.


## A face on `doc`'s first layer through `pts`, one straight edge per side. Returns
## {"fid", "v": PackedInt32Array, "e": PackedInt32Array (side i = v[i] -> v[i+1])}.
func _face(doc: AssetDocument, pts: Array[Vector2]) -> Dictionary:
	var layer: int = doc.layers.order()[0]
	var v := PackedInt32Array()
	for p in pts:
		v.append(doc.vertices.add(p))
	var e := PackedInt32Array()
	for i in v.size():
		e.append(doc.edges.add(v[i], v[(i + 1) % v.size()], layer))
	return {"fid": doc.faces.add(v, layer, Color.RED), "v": v, "e": e}


## Every vertex of `v` at its own position -- all movable, all already exact.
func _exact(doc: AssetDocument, v: PackedInt32Array) -> Dictionary[int, Vector2]:
	var out: Dictionary[int, Vector2] = {}
	for vid in v:
		out[vid] = doc.vertices.get_pos(vid)
	return out


func _on_grid(p: Vector2) -> bool:
	return TopologyOps.snap_decimal(p) == p


# --- grid_options / draws --------------------------------------------------------

func test_grid_options_are_the_other_corners_of_the_cell_nearest_first() -> void:
	var opts := SnapRepair.grid_options(Vector2(0.04, 0.06), Vector2(0.0, 0.1))
	assert_size(opts, 3)
	assert_false(opts.has(Vector2(0.0, 0.1)))
	assert_eq(opts[2], Vector2(0.1, 0.0))  # the far corner last
	for p in opts:
		assert_true(_on_grid(p))


func test_an_exact_grid_position_has_no_options() -> void:
	assert_empty(SnapRepair.grid_options(Vector2(1.0, 2.0), Vector2(1.0, 2.0)))


func test_draws_rejects_stacked_corners_and_a_bowtie() -> void:
	var doc := AssetDocument.new()
	var ok := _face(doc, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)] as Array[Vector2])
	assert_true(SnapRepair.draws(doc, doc.faces.get_face(ok["fid"])))
	var stacked := _face(doc, [Vector2(5, 0), Vector2(6, 0), Vector2(6, 0), Vector2(5, 1)] as Array[Vector2])
	assert_false(SnapRepair.draws(doc, doc.faces.get_face(stacked["fid"])))
	var bowtie := _face(doc, [Vector2(10, 0), Vector2(11, 1), Vector2(11, 0), Vector2(10, 1)] as Array[Vector2])
	assert_false(SnapRepair.draws(doc, doc.faces.get_face(bowtie["fid"])))


# --- vertex moves ----------------------------------------------------------------

## A notch whose exact tip (0.46, 0.14) sat just above the slanted bottom side y = 0.3x, rounded to
## (0.5, 0.1) -- BELOW it, so the boundary crosses itself. (A tip rounded exactly onto a side is no
## failure at all: ear clipping accepts a touch.)
func _notch(doc: AssetDocument) -> Dictionary:
	return _face(doc, [Vector2(0, 0), Vector2(1, 0.3), Vector2(1, 1), Vector2(0.5, 0.1),
		Vector2(0, 1)] as Array[Vector2])


func test_a_corner_snapped_across_another_side_is_moved_back() -> void:
	var doc := AssetDocument.new()
	var n := _notch(doc)
	var v: PackedInt32Array = n["v"]
	var f := doc.faces.get_face(n["fid"])
	assert_false(SnapRepair.draws(doc, f))
	var exact := _exact(doc, v)
	exact[v[3]] = Vector2(0.46, 0.14)
	var protect: Dictionary[int, bool] = {n["fid"]: true}
	assert_eq(SnapRepair.repair(doc, [n["fid"]] as Array[int], exact, protect), 1)
	assert_true(SnapRepair.draws(doc, f))
	assert_eq(doc.vertices.get_pos(v[3]), Vector2(0.5, 0.2))  # the nearest corner that is inside


func test_a_vertex_left_out_of_exact_is_never_moved() -> void:
	var doc := AssetDocument.new()
	var n := _notch(doc)
	var v: PackedInt32Array = n["v"]
	var exact := _exact(doc, v)
	exact.erase(v[3])
	var protect: Dictionary[int, bool] = {n["fid"]: true}
	assert_eq(SnapRepair.repair(doc, [n["fid"]] as Array[int], exact, protect), 0)
	assert_eq(doc.vertices.get_pos(v[3]), Vector2(0.5, 0.1))


## Both moves that would fix the notch land its tip on one of a protected neighbour's other corners,
## stacking two of them -- so both are refused, and the notch is left exactly as it was.
func test_a_move_that_breaks_a_protected_neighbour_is_refused() -> void:
	var doc := AssetDocument.new()
	var n := _notch(doc)
	var v: PackedInt32Array = n["v"]
	var layer: int = doc.layers.order()[0]
	var q := doc.vertices.add(Vector2(0.5, 0.2))
	var r := doc.vertices.add(Vector2(0.4, 0.2))
	doc.edges.add(v[3], q, layer)
	doc.edges.add(q, r, layer)
	doc.edges.add(r, v[3], layer)
	var g := doc.faces.add(PackedInt32Array([v[3], q, r]), layer, Color.BLUE)
	assert_true(SnapRepair.draws(doc, doc.faces.get_face(g)))
	var exact := _exact(doc, v)
	exact[v[3]] = Vector2(0.46, 0.14)
	var protect: Dictionary[int, bool] = {n["fid"]: true, g: true}
	assert_eq(SnapRepair.repair(doc, [n["fid"]] as Array[int], exact, protect), 0)
	assert_eq(doc.vertices.get_pos(v[3]), Vector2(0.5, 0.1))
	assert_true(SnapRepair.draws(doc, doc.faces.get_face(g)))


## A sliver triangle whose two tip corners rounded onto one point is kept by moving one of them to
## the next 0.1 corner of its own cell.
func test_a_stacked_sliver_is_kept_alive_on_the_grid() -> void:
	var doc := AssetDocument.new()
	var t := _face(doc, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 0)] as Array[Vector2])
	var v: PackedInt32Array = t["v"]
	var exact := _exact(doc, v)
	exact[v[2]] = Vector2(1.0, 0.04)
	var protect: Dictionary[int, bool] = {t["fid"]: true}
	assert_eq(SnapRepair.repair(doc, [t["fid"]] as Array[int], exact, protect), 1)
	assert_eq(doc.vertices.get_pos(v[2]), Vector2(1.0, 0.1))


# --- bows ------------------------------------------------------------------------

## A 2x2 square whose top side bows down through its bottom side. No corner can move (all exact), so
## the bow is scaled toward straight, mildest step first: at 0.75 it clears.
func test_a_bow_crossing_another_side_is_shrunk_until_the_face_draws() -> void:
	var doc := AssetDocument.new()
	var s := _face(doc, [Vector2(0, 0), Vector2(2, 0), Vector2(2, 2), Vector2(0, 2)] as Array[Vector2])
	var top := doc.edges.get_edge((s["e"] as PackedInt32Array)[2])
	top.curve = EdgeData.CurveKind.QUAD
	top.cp1 = Vector2(0, -4.4)  # apex at y = 2 - 2.2 = -0.2
	var f := doc.faces.get_face(s["fid"])
	assert_false(SnapRepair.draws(doc, f))
	var protect: Dictionary[int, bool] = {s["fid"]: true}
	assert_eq(SnapRepair.repair(doc, [s["fid"]] as Array[int], _exact(doc, s["v"]), protect), 1)
	assert_true(SnapRepair.draws(doc, f))
	assert_eq(top.curve, EdgeData.CurveKind.QUAD)
	assert_true(top.cp1.is_equal_approx(Vector2(0, -3.3)))


func test_a_bow_flattened_all_the_way_is_stored_straight() -> void:
	var doc := AssetDocument.new()
	var s := _face(doc, [Vector2(0, 0), Vector2(2, 0), Vector2(2, 2), Vector2(0, 2)] as Array[Vector2])
	var top := doc.edges.get_edge((s["e"] as PackedInt32Array)[2])
	top.curve = EdgeData.CurveKind.QUAD
	top.cp1 = Vector2(0, -20)  # still crosses at a quarter of its bow
	var protect: Dictionary[int, bool] = {s["fid"]: true}
	assert_eq(SnapRepair.repair(doc, [s["fid"]] as Array[int], _exact(doc, s["v"]), protect), 1)
	assert_eq(top.curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(top.cp1, Vector2.ZERO)


func test_a_face_it_cannot_fix_is_left_exactly_as_it_was() -> void:
	var doc := AssetDocument.new()
	var b := _face(doc, [Vector2(10, 0), Vector2(11, 1), Vector2(11, 0), Vector2(10, 1)] as Array[Vector2])
	var v: PackedInt32Array = b["v"]
	var before: Array[Vector2] = []
	for vid in v:
		before.append(doc.vertices.get_pos(vid))
	var protect: Dictionary[int, bool] = {b["fid"]: true}
	assert_eq(SnapRepair.repair(doc, [b["fid"]] as Array[int], _exact(doc, v), protect), 0)
	for i in v.size():
		assert_eq(doc.vertices.get_pos(v[i]), before[i])


# --- flush seams: twins move together ------------------------------------------------

func test_twin_groups_pair_vertices_that_shared_an_exact_position() -> void:
	var exact: Dictionary[int, Vector2] = {1: Vector2(1, 0.04), 2: Vector2(1, 0.04), 3: Vector2(5, 5)}
	var twins := SnapRepair.twin_groups(exact)
	assert_eq(twins.size(), 1)
	assert_eq(twins[Vector2(1, 0.04)], [1, 2])


## The notch's tip is repaired -- and the vertex a neighbouring face shares that exact position with
## (a flush seam: same point, different vertex ids) moves WITH it, so the two faces still meet exactly.
func test_a_repair_moves_the_twin_on_the_other_side_of_a_seam() -> void:
	var doc := AssetDocument.new()
	var n := _notch(doc)
	var v: PackedInt32Array = n["v"]
	var b := _face(doc, [Vector2(0.5, 0.1), Vector2(0.7, -0.5), Vector2(0.3, -0.5)] as Array[Vector2])
	var twin: int = (b["v"] as PackedInt32Array)[0]
	var exact := _exact(doc, v)
	exact[v[3]] = Vector2(0.46, 0.14)
	exact[twin] = Vector2(0.46, 0.14)
	var protect: Dictionary[int, bool] = {int(n["fid"]): true, int(b["fid"]): true}
	assert_eq(SnapRepair.repair(doc, [int(n["fid"])] as Array[int], exact, protect), 1)
	assert_eq(doc.vertices.get_pos(v[3]), Vector2(0.5, 0.2))
	assert_eq(doc.vertices.get_pos(twin), Vector2(0.5, 0.2), "the seam's other side moved too")
	assert_true(SnapRepair.draws(doc, doc.faces.get_face(b["fid"])))


func test_a_twin_that_has_already_moved_away_is_left_alone() -> void:
	var doc := AssetDocument.new()
	var a := _face(doc, [Vector2(0, 0), Vector2(2, 0), Vector2(1, 0)] as Array[Vector2])
	var b := _face(doc, [Vector2(1, -0.5), Vector2(0, -1), Vector2(2, -1)] as Array[Vector2])
	var apex: int = (a["v"] as PackedInt32Array)[2]
	var other: int = (b["v"] as PackedInt32Array)[0]
	var exact: Dictionary[int, Vector2] = {apex: Vector2(1.0, 0.04), other: Vector2(1.0, 0.04)}
	var twins := SnapRepair.twin_groups(exact)
	assert_eq(SnapRepair.movers(doc, apex, exact, twins), [apex] as Array[int])  # no longer coincident
