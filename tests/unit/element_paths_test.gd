extends "res://tests/framework/test_case.gd"
## ElementPaths: full-path display text (layer chain -> shape/Line name, side tags as `[top-left]`),
## and shape_display_name -- the one shape-row naming rule the Layers panel also uses. Backs the
## StatusBar "Log to Clipboard" report (.claude/docs/SESSION_LOG.md).


func _square(doc: AssetDocument, layer: int, center: Vector2i = Vector2i(4, 4)) -> int:
	return TopologyOps.add_default_shape(doc, center, 1, layer, Color.RED)


func test_layer_path_top_level_is_its_name() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	assert_eq(ElementPaths.layer_path(doc, body), "Body")


func test_layer_path_sub_layer_includes_its_parent() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var head := doc.layers.add_sub_layer(body, "Head")
	assert_eq(ElementPaths.layer_path(doc, head), "Body/Head")


func test_layer_path_carries_side_tags_vertical_first() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var eye := doc.layers.add_sub_layer(body, "eye")
	doc.layers.get_layer(eye).side = "left"
	doc.layers.get_layer(eye).side_v = "top"
	assert_eq(ElementPaths.layer_path(doc, eye), "Body/eye[top-left]")


func test_layer_path_of_unknown_id_is_empty() -> void:
	assert_eq(ElementPaths.layer_path(AssetDocument.new(), 99), "")


func test_side_suffix_empty_when_untagged() -> void:
	assert_eq(ElementPaths.side_suffix("", "", ""), "")
	assert_eq(ElementPaths.side_suffix("right", "", "inner"), "[right-inner]")


func test_unnamed_shape_is_numbered_by_its_position_in_its_layer() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var other := doc.layers.add("Other")
	_square(doc, other)  # another layer's shape never shifts Body's numbering
	_square(doc, body)
	var second := _square(doc, body, Vector2i(10, 4))
	assert_eq(ElementPaths.new(doc).shape_path(second), "Body/Shape 2")


func test_named_shape_uses_its_name_and_side_tags() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var fid := _square(doc, body)
	doc.faces.get_face(fid).name = "Arm"
	doc.faces.get_face(fid).side = "left"
	assert_eq(ElementPaths.new(doc).shape_path(fid), "Body/Arm[left]")


func test_compound_part_resolves_to_its_primary_and_takes_no_number() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var a := _square(doc, body)
	var part := _square(doc, body, Vector2i(6, 4))
	doc.faces.get_face(part).part_of = a
	var c := _square(doc, body, Vector2i(10, 4))
	var paths := ElementPaths.new(doc)
	assert_eq(paths.shape_path(part), "Body/Shape 1")
	assert_eq(paths.shape_path(a), "Body/Shape 1")
	assert_eq(paths.shape_path(c), "Body/Shape 2")


func test_border_nests_under_its_parent_shape() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var fid := _square(doc, body)
	doc.faces.get_face(fid).name = "Arm"
	var bid := TopologyOps.add_border(doc, fid)
	assert_ne(bid, -1)
	assert_eq(ElementPaths.new(doc).shape_path(bid), "Body/Arm/border")


func test_parent_name_pattern_shows_the_layer_name_plus_tag() -> void:
	var doc := AssetDocument.new()
	var eye := doc.layers.add("eye")
	var fid := _square(doc, eye)
	var f := doc.faces.get_face(fid)
	f.name = "ignored"
	f.side = "left"
	f.use_parent_name = true
	assert_eq(ElementPaths.new(doc).shape_path(fid), "eye/eye[left]")


func test_shape_display_name_rules() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var fid := _square(doc, body)
	var f := doc.faces.get_face(fid)
	assert_eq(ElementPaths.shape_display_name(doc, body, f, "Shape 1"), "Shape 1")
	f.name = "Arm"
	assert_eq(ElementPaths.shape_display_name(doc, body, f, "Shape 1"), "Arm")
	f.border_of = 5  # a Border always shows its fallback label, whatever it is named
	assert_eq(ElementPaths.shape_display_name(doc, body, f, "border"), "border")
	assert_eq(ElementPaths.shape_display_name(doc, body, null, "Shape 3"), "Shape 3")


func test_line_path_uses_name_else_line_n() -> void:
	var doc := AssetDocument.new()
	var body := doc.layers.add("Body")
	var pts: Array[Vector2] = [Vector2(0, 0), Vector2(3, 0)]
	var pts2: Array[Vector2] = [Vector2(0, 5), Vector2(3, 5)]
	TopologyOps.add_line(doc, pts, body, 1.0, Color.BLACK, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var second := TopologyOps.add_line(doc, pts2, body, 1.0, Color.BLACK, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var paths := ElementPaths.new(doc)
	assert_eq(paths.line_path(second), "Body/Line 2")
	doc.lines.get_line(second).name = "Whisker"
	assert_eq(ElementPaths.new(doc).line_path(second), "Body/Whisker")


func test_unknown_ids_give_empty_paths() -> void:
	var paths := ElementPaths.new(AssetDocument.new())
	assert_eq(paths.shape_path(42), "")
	assert_eq(paths.line_path(42), "")
