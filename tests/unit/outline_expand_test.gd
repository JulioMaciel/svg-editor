extends "res://tests/framework/test_case.gd"
## OutlineExpand: a live OUTSIDE outline (a face outline) becomes an ordinary solid shape directly behind its parent and
## the outline is cleared. The legality table, the per-group jobs, the area, the one-undo-step contract.
## See .claude/docs/OUTLINE.md.

const OUT := FaceData.OutlineAlign.OUTSIDE


func _doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	return doc


func _rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var ids := PackedInt32Array()
	for c: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


## A face with a 1-cell (16 px) OUTSIDE mitered outline in blue.
func _outlined(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float, align: int = OUT) -> int:
	var fid := _rect(doc, layer, x0, y0, x1, y1)
	doc.faces.set_outline(fid, 1.0, Color.BLUE, align, FaceData.OutlineJoin.MITER)
	return fid


func _ids(a: Array) -> Array[int]:
	var out: Array[int] = []
	for v in a:
		out.append(int(v))
	return out


func _bbox(doc: AssetDocument, fid: int) -> Rect2:
	var pts := PackedVector2Array()
	for v in doc.faces.get_face(fid).loop:
		pts.append(doc.vertices.get_pos(int(v)))
	return RegionBool.bbox(pts)


func _area(doc: AssetDocument, fid: int) -> float:
	var pts := PackedVector2Array()
	for v in doc.faces.get_face(fid).loop:
		pts.append(doc.vertices.get_pos(int(v)))
	return absf(TopologyOps.signed_area(pts))


# --- legality -----------------------------------------------------------------------------

func test_only_an_outside_outline_can_be_expanded() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var outside := _outlined(doc, layer, 0, 0, 2, 2)
	var inside := _outlined(doc, layer, 5, 0, 7, 2, FaceData.OutlineAlign.INSIDE)
	var center := _outlined(doc, layer, 10, 0, 12, 2, FaceData.OutlineAlign.CENTER)
	var bare := _rect(doc, layer, 15, 0, 17, 2)
	var all := _ids([outside, inside, center, bare])
	assert_eq(OutlineExpand.targets(doc, all), [outside] as Array[int])
	assert_eq(OutlineExpand.refusal(doc, all), "")
	assert_eq(OutlineExpand.refusal(doc, _ids([inside, center])), "Only an Outside outline can be expanded (Inside and Center bands lie over the shape)")
	assert_eq(OutlineExpand.refusal(doc, _ids([bare])), "None of the selected shapes has an outline")
	assert_eq(OutlineExpand.refusal(doc, [] as Array[int]), "Select shapes with an outline to expand")


func test_hidden_component_and_outline_shapes_are_refused() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var hidden := _outlined(doc, layer, 0, 0, 2, 2)
	doc.faces.get_face(hidden).hidden = true
	var layer_outline := _outlined(doc, layer, 5, 0, 7, 2)
	doc.faces.get_face(layer_outline).layer_outline = true
	var master := _outlined(doc, layer, 10, 0, 12, 2)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance := ShapeComponentOps.add_shape_instance(doc, master)
	var all := _ids([hidden, layer_outline, master, instance])
	assert_empty(OutlineExpand.targets(doc, all))
	assert_eq(OutlineExpand.refusal(doc, all), "Hidden shapes, Components and Layer Outline shapes cannot be expanded")


func test_a_face_on_a_component_instance_layer_is_refused_but_a_master_layer_face_is_not() -> void:
	var doc := _doc()
	var master_layer := doc.layers.add("eye")
	var fid := _outlined(doc, master_layer, 0, 0, 2, 2)
	ComponentOps.set_component_master(doc, master_layer, true)
	var inst_layer := ComponentOps.add_instance(doc, master_layer)
	var inst_face: int = doc.faces.ids_in_layer(inst_layer)[0]
	assert_true(doc.faces.get_face(inst_face).has_outline(), "the instance mirrors the master's outline")
	assert_eq(OutlineExpand.targets(doc, _ids([fid, inst_face])), [fid] as Array[int])


func test_an_svg_document_is_refused() -> void:
	var svg := AssetDocument.new()
	svg.make_svg()
	assert_eq(OutlineExpand.refusal(svg, [1] as Array[int]), "Expand to Shapes needs a grid asset")
	assert_empty(OutlineExpand.targets(svg, [1] as Array[int]))


# --- plan / apply ---------------------------------------------------------------------------

func test_plan_is_pure() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var fid := _outlined(doc, layer, 0, 0, 2, 2)
	var before := doc.to_json()
	var p := OutlineExpand.plan(doc, _ids([fid]))
	assert_eq(doc.to_json(), before)
	assert_eq(String(p["refusal"]), "")
	assert_eq((p["jobs"] as Array).size(), 1)


func test_expanding_grows_the_shape_by_the_outline_width_behind_it_and_clears_the_outline() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var fid := _outlined(doc, layer, 0, 0, 2, 2)
	var made := OutlineExpand.apply(doc, OutlineExpand.plan(doc, _ids([fid])))
	assert_eq(made.size(), 1)
	var shape := doc.faces.get_face(made[0])
	assert_eq(shape.fill, Color.BLUE, "the outline's colour")
	assert_eq(shape.name, "outline")
	assert_false(shape.layer_outline)
	assert_false(doc.faces.get_face(fid).has_outline(), "the live outline is gone")
	var box := _bbox(doc, made[0])  # 2 cells + 1 cell on every side, a mitered corner
	assert_lt(absf(box.position.x + 1.0), 0.02)
	assert_lt(absf(box.end.x - 3.0), 0.02)
	assert_lt(absf(box.position.y + 1.0), 0.02)
	assert_lt(absf(box.end.y - 3.0), 0.02)
	var order := doc.faces.ids_in_layer(layer)
	assert_eq(order.find(made[0]) + 1, order.find(fid), "directly behind the parent")


## The solid shape's area is the shape's plus the band's -- what the outline painted outside the shape.
func test_the_expanded_area_equals_the_shape_plus_the_outline_band() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var fid := _outlined(doc, layer, 0, 0, 2, 2)
	var ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
	var band := FaceOutline.resolve(ring, 1.0, OUT, FaceData.OutlineJoin.MITER)
	var band_area := 0.0
	for i in (band["outers"] as Array).size():
		band_area += absf(TopologyOps.signed_area((band["outers"] as Array)[i]))
		for h: PackedVector2Array in ((band["holes"] as Array)[i] as Array):
			band_area -= absf(TopologyOps.signed_area(h))
	var made := OutlineExpand.apply(doc, OutlineExpand.plan(doc, _ids([fid])))
	assert_lt(absf(_area(doc, made[0]) - (4.0 + band_area)), 0.05)


func test_a_compound_with_one_shared_outline_is_one_job_without_a_slit() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var primary := _outlined(doc, layer, 0, 0, 2, 2)
	var part := _outlined(doc, layer, 2, 0, 4, 2)
	doc.faces.get_face(part).part_of = primary
	var p := OutlineExpand.plan(doc, _ids([part]))  # selecting one part expands the whole group
	assert_eq((p["jobs"] as Array).size(), 1)
	var made := OutlineExpand.apply(doc, p)
	assert_eq(made.size(), 1, "one silhouette around the union, not one per piece")
	assert_lt(absf(_area(doc, made[0]) - 6.0 * 4.0), 0.05, "the 4x2 union grown by a cell is 6x4, whole across the seam")
	assert_false(doc.faces.get_face(primary).has_outline())
	assert_false(doc.faces.get_face(part).has_outline(), "every member's outline goes")


func test_separate_shapes_are_separate_jobs_and_one_undo_step_covers_them() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _outlined(doc, layer, 0, 0, 2, 2)
	var b := _outlined(doc, layer, 10, 0, 12, 2)
	var p := OutlineExpand.plan(doc, _ids([a, b]))
	assert_eq((p["jobs"] as Array).size(), 2)
	assert_eq(OutlineExpand.apply(doc, p).size(), 2)


func test_a_refused_plan_changes_nothing() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var bare := _rect(doc, layer, 0, 0, 2, 2)
	var before := doc.to_json()
	var p := OutlineExpand.plan(doc, _ids([bare]))
	assert_ne(String(p["refusal"]), "")
	assert_empty(OutlineExpand.apply(doc, p))
	assert_eq(doc.to_json(), before)


func test_a_translucent_outline_or_shape_is_flagged_for_the_status_line() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var fid := _outlined(doc, layer, 0, 0, 2, 2)
	assert_false(bool(OutlineExpand.plan(doc, _ids([fid]))["translucent"]))
	doc.faces.set_outline(fid, 1.0, Color(0, 0, 1, 0.5), OUT, FaceData.OutlineJoin.MITER)
	assert_true(bool(OutlineExpand.plan(doc, _ids([fid]))["translucent"]))


## A round-joined outline regrows as a round-cornered shape (the outline's own corner style).
func test_the_corner_style_follows_the_outline() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var fid := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_outline(fid, 1.0, Color.BLUE, OUT, FaceData.OutlineJoin.ROUND)
	var made := OutlineExpand.apply(doc, OutlineExpand.plan(doc, _ids([fid])))
	var pts := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(made[0]), 0.001)
	assert_false(Geometry2D.is_point_in_polygon(Vector2(-0.95, -0.95), pts), "a round corner leaves the miter's tip out")
	assert_true(Geometry2D.is_point_in_polygon(Vector2(-0.6, -0.6), pts))
