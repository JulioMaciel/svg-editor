extends "res://tests/framework/test_case.gd"
## GridFilter: scope snapshotting (stats), colour clustering (palette), range summary (ranges),
## the layer/role/paint/outline/side distinct-value summaries, and criteria matching (match_ids) --
## the pure logic behind the grid toolbar's Filter panel. Pure RefCounted + AssetDocument, no scene
## tree needed. See .claude/docs/FILTER.md.


func _doc() -> AssetDocument:
	return AssetDocument.new()


## An axis-aligned square face, 4 straight-loop vertices, CCW. Area == (b.x - a.x) * (b.y - a.y).
func _square_face(doc: AssetDocument, a: Vector2, b: Vector2, color: Color, layer: int = 0) -> int:
	var v1 := doc.vertices.add(a)
	var v2 := doc.vertices.add(Vector2(b.x, a.y))
	var v3 := doc.vertices.add(b)
	var v4 := doc.vertices.add(Vector2(a.x, b.y))
	return doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, color)


# --- stats() -----------------------------------------------------------------------------------

func test_stats_returns_one_row_per_face_with_area_and_vertex_count() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Vector2(0, 0), Vector2(4, 4), Color.RED)  # area 16
	var rows := GridFilter.stats(doc, PackedInt32Array([fid]))
	assert_eq(rows.size(), 1)
	var row: Dictionary = rows[0]
	assert_eq(int(row["id"]), fid)
	assert_eq(row["fill"], Color.RED)
	assert_true(is_equal_approx(float(row["area"]), 16.0))
	assert_eq(int(row["anchors"]), 4)
	assert_eq(int(row["role"]), GridFilter.Role.NORMAL)
	assert_eq(int(row["paint"]), GridFilter.Paint.FLAT)


func test_stats_row_carries_outline_presence_and_colour() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var unoutlined := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var rows := GridFilter.stats(doc, PackedInt32Array([fid, unoutlined]))
	for row in rows:
		if int(row["id"]) == fid:
			assert_true(bool(row["has_outline"]))
			assert_eq(row["outline"], Color.BLUE)
		else:
			assert_false(bool(row["has_outline"]))


func test_stats_with_empty_scope_covers_the_whole_document() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.BLUE)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	assert_eq(rows.size(), 2)


func test_stats_includes_hidden_faces() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.get_face(fid).hidden = true
	var rows := GridFilter.stats(doc, PackedInt32Array())
	assert_eq(rows.size(), 1)
	assert_true(bool(rows[0]["hidden"]))


func test_stats_area_accounts_for_a_bowed_edge() -> void:
	var doc := _doc()
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var v3 := doc.vertices.add(Vector2(4, 4))
	var v4 := doc.vertices.add(Vector2(0, 4))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), 0, Color.RED)  # straight area 16
	var eid := doc.edges.add(v1, v2, 0)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)  # bows the v1-v2 side away from the square, off the straight chord
	var rows := GridFilter.stats(doc, PackedInt32Array([fid]))
	# A bug that measured the straight vertex loop instead of sampling the curve would report
	# exactly 16.0 here -- the bow must move the reading off that.
	assert_false(is_equal_approx(float(rows[0]["area"]), 16.0))


func test_stats_never_mutates_the_doc() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var before := doc.to_json()
	GridFilter.stats(doc, PackedInt32Array())
	assert_eq(doc.to_json(), before)


func test_stats_skips_a_stale_id_from_a_deleted_face() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var rows := GridFilter.stats(doc, PackedInt32Array([fid, fid + 999]))
	assert_eq(rows.size(), 1)


# --- palette() -----------------------------------------------------------------------------------

func test_palette_clusters_within_tolerance_and_sorts_by_count_descending() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color(1.0, 0.0, 0.0))
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color(0.98, 0.0, 0.0))  # within tolerance of red
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color(0.0, 0.0, 1.0))
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var pal := GridFilter.palette(rows, 0.1)
	assert_eq(pal.size(), 2)
	assert_eq(int(pal[0]["count"]), 2)  # the red cluster, dominant, chips first
	assert_eq(int(pal[1]["count"]), 1)


## The OUTLINE COLOUR chip row's own call -- a keyed, gated palette, the same shape SvgFilter.palette
## already established. Unoutlined rows must not contribute a colour cluster at all.
func test_palette_gate_key_excludes_unoutlined_rows() -> void:
	var doc := _doc()
	var outlined := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.set_outline(outlined, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)  # unoutlined
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var pal := GridFilter.palette(rows, 0.1, "outline", "has_outline")
	assert_eq(pal.size(), 1)
	assert_eq(pal[0]["color"], Color.BLUE)
	assert_eq(int(pal[0]["count"]), 1)


# --- ranges() -----------------------------------------------------------------------------------

func test_ranges_spans_the_scopes_area_and_vertex_count() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)  # area 4
	_square_face(doc, Vector2(0, 0), Vector2(4, 4), Color.RED)  # area 16
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var rng := GridFilter.ranges(rows)
	assert_true(is_equal_approx(float(rng["area_min"]), 4.0))
	assert_true(is_equal_approx(float(rng["area_max"]), 16.0))
	assert_eq(int(rng["anchors_min"]), 4)
	assert_eq(int(rng["anchors_max"]), 4)


func test_ranges_on_an_empty_scope_is_zeroed() -> void:
	var rng := GridFilter.ranges([])
	assert_true(is_equal_approx(float(rng["area_min"]), 0.0))
	assert_true(is_equal_approx(float(rng["area_max"]), 0.0))


# --- layers_in() / roles_in() / paints_in() / sides_in() --------------------------------------

func test_layers_in_lists_each_distinct_layer_with_name_and_count() -> void:
	var doc := _doc()
	var l2 := doc.layers.add("Second")
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED, 0)
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED, 0)
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED, l2)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var layers := GridFilter.layers_in(rows)
	assert_eq(layers.size(), 2)
	assert_eq(int(layers[0]["id"]), 0)
	assert_eq(int(layers[0]["count"]), 2)
	assert_eq(String(layers[1]["name"]), "Second")
	assert_eq(int(layers[1]["count"]), 1)


func test_roles_in_separates_a_component_from_a_normal_face() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var master := _square_face(doc, Vector2(10, 0), Vector2(14, 4), Color.BLUE)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var roles := GridFilter.roles_in(rows)
	var seen: Dictionary[int, bool] = {}
	for entry in roles:
		seen[int(entry["role"])] = true
	assert_true(seen.has(GridFilter.Role.NORMAL))
	assert_true(seen.has(GridFilter.Role.INSTANCE))


func test_paints_in_separates_gradient_from_flat() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var gradient_fid := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.BLUE)
	doc.faces.get_face(gradient_fid).gradient = FaceGradient.new()
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var paints := GridFilter.paints_in(rows)
	assert_eq(paints.size(), 2)


func test_outlines_in_separates_outlined_from_unoutlined() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)  # unoutlined
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var outlines := GridFilter.outlines_in(rows)
	var seen: Dictionary[bool, bool] = {}
	for entry in outlines:
		seen[bool(entry["outlined"])] = true
	assert_true(seen.has(true))
	assert_true(seen.has(false))


func test_sides_in_returns_axis_prefixed_tokens() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.get_face(fid).side = "left"
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var sides := GridFilter.sides_in(rows)
	assert_eq(sides.size(), 1)
	assert_eq(String(sides[0]["token"]), "h:left")
	assert_eq(GridFilter.side_label("h:left"), "Left")


# --- match_ids() ---------------------------------------------------------------------------------

func test_an_empty_criteria_matches_every_row_in_scope() -> void:
	var doc := _doc()
	var a := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var b := _square_face(doc, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var matched := GridFilter.match_ids(rows, GridFilter.Criteria.new())
	assert_eq(matched.size(), 2)
	assert_true(matched.has(a))
	assert_true(matched.has(b))


func test_match_ids_ands_colour_and_area_clauses() -> void:
	var doc := _doc()
	var small_red := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)  # area 4
	var big_red := _square_face(doc, Vector2(0, 0), Vector2(4, 4), Color.RED)    # area 16
	_square_face(doc, Vector2(0, 0), Vector2(6, 6), Color.BLUE)                  # area 36, wrong colour
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	c.area_min = 10.0  # excludes small_red (area 4), keeps big_red (area 16)
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], big_red)
	assert_false(matched.has(small_red))


func test_invert_returns_the_complement_within_scope() -> void:
	var doc := _doc()
	var red_a := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var red_b := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var blue := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.BLUE)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	c.invert = true
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], blue)
	assert_false(matched.has(red_a))
	assert_false(matched.has(red_b))


func test_match_ids_filters_by_vertex_count() -> void:
	var doc := _doc()
	var quad := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)  # 4 vertices
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(2, 0))
	var v3 := doc.vertices.add(Vector2(1, 2))
	var tri := doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.RED)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.anchors_min = 4
	c.anchors_max = 4
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], quad)
	assert_false(matched.has(tri))


func test_match_ids_filters_by_layer() -> void:
	var doc := _doc()
	var l2 := doc.layers.add("Second")
	var a := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED, 0)
	var b := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED, l2)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.layers = [l2]
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], b)
	assert_false(matched.has(a))


func test_match_ids_filters_by_role() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var master := _square_face(doc, Vector2(10, 0), Vector2(14, 4), Color.BLUE)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.roles = [GridFilter.Role.INSTANCE]
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], master)


func test_match_ids_filters_by_paint() -> void:
	var doc := _doc()
	var flat := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var gradient_fid := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.BLUE)
	doc.faces.get_face(gradient_fid).gradient = FaceGradient.new()
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.paints = [GridFilter.Paint.GRADIENT]
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], gradient_fid)
	assert_false(matched.has(flat))


func test_match_ids_filters_by_outline_presence() -> void:
	var doc := _doc()
	var outlined := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.set_outline(outlined, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var unoutlined := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.outlined = [true]
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], outlined)
	assert_false(matched.has(unoutlined))


func test_match_ids_filters_by_outline_colour() -> void:
	var doc := _doc()
	var blue := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.set_outline(blue, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var green := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.set_outline(green, 1.0, Color.GREEN, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.outlines = [Color.BLUE]
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], blue)


## The `has_outline` gate inside the outline-colour clause -- an unoutlined face's own (default black)
## outline_color must never accidentally match a picked colour.
func test_outline_colour_never_matches_an_unoutlined_face() -> void:
	var doc := _doc()
	_square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)  # unoutlined; outline_color defaults to BLACK
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.outlines = [Color.BLACK]
	assert_true(GridFilter.match_ids(rows, c).is_empty())


func test_match_ids_filters_by_side_and_requires_the_axis_prefix() -> void:
	var doc := _doc()
	var left := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	doc.faces.get_face(left).side = "left"
	var plain := _square_face(doc, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var c := GridFilter.Criteria.new()
	c.sides = ["h:left"]
	var matched := GridFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], left)
	assert_false(matched.has(plain))
	# An unprefixed "left" must NOT match -- see GridFilter._sides_of's doc comment on why the
	# axis prefix is load-bearing, not decorative.
	var c2 := GridFilter.Criteria.new()
	c2.sides = ["left"]
	assert_true(GridFilter.match_ids(rows, c2).is_empty())


# --- Criteria.describe: the Filter's session-log text -------------------------------------------

func test_describe_is_any_with_no_constraint() -> void:
	assert_eq(GridFilter.Criteria.new().describe(), "any")


func test_describe_lists_only_the_set_constraints() -> void:
	var c := GridFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.1
	c.area_max = 10.0
	c.layers = [2, 3]
	c.roles = [GridFilter.Role.INSTANCE]
	c.invert = true
	assert_eq(c.describe(), "fill=#ff0000ff tol=0.1 area=..10 layers=L2..3 roles=INSTANCE invert")


func test_a_holed_faces_area_is_net_and_anchors_count_every_ring() -> void:
	var doc := AssetDocument.new()
	var d := preload("res://tests/framework/holes_fixture.gd").donut(doc, doc.layers.order()[0], Vector2i(0, 0), 10, 3)
	var row: Dictionary = GridFilter.stats(doc)[0]
	assert_eq(float(row["area"]), 100.0 - 16.0)
	assert_eq(int(row["anchors"]), 8)
	assert_eq(int(row["id"]), int(d["face"]))
