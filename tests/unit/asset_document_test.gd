extends "res://tests/framework/test_case.gd"
## AssetDocument: starts with a layer, JSON round-trip, and snapshot/restore (undo path).


func test_starts_with_one_layer() -> void:
	var doc := AssetDocument.new()
	assert_eq(doc.layers.count(), 1)


func test_json_round_trip() -> void:
	var doc := AssetDocument.new()
	doc.name = "creature_human"
	doc.canvas_cells = 16
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color(0.2, 0.4, 0.6, 1.0))
	var snap := doc.to_json()
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.name, "creature_human")
	assert_eq(doc2.canvas_cells, 16)
	assert_eq(doc2.vertices.size(), 3)
	assert_eq(doc2.edges.size(), 1)
	assert_eq(doc2.faces.size(), 1)


func test_snapshot_restore() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(1, 1))
	var snap := doc.snapshot()
	doc.vertices.add(Vector2i(2, 2))
	assert_eq(doc.vertices.size(), 2)
	doc.restore(snap)
	assert_eq(doc.vertices.size(), 1)


func test_reference_image_round_trips_through_json() -> void:
	var doc := AssetDocument.new()
	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.BLUE)
	doc.reference.set_from_image(img, doc.canvas_cells)
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_false(doc2.reference.is_empty())
	assert_eq(doc2.reference.rect, doc.reference.rect)


func test_v1_json_without_reference_key_loads_empty() -> void:
	var doc := AssetDocument.new()
	var snap := doc.to_json()
	snap.erase("reference")  # simulates a file saved before the reference feature existed
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_true(doc2.reference.is_empty())


func test_format_version_is_11() -> void:
	assert_eq(AssetDocument.FORMAT_VERSION, 11)


func test_mirror_flag_round_trips_json() -> void:
	var doc := AssetDocument.new()
	doc.mirror_on = true
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_true(doc2.mirror_on)


func test_missing_mirror_key_defaults_off() -> void:
	var doc := AssetDocument.new()
	var snap := doc.to_json()
	snap.erase("mirror_on")  # simulates a pre-mirror-persistence (v8) file
	var doc2 := AssetDocument.new()
	doc2.mirror_on = true  # prove from_json actually resets it, not just leaves the default
	doc2.from_json(snap)
	assert_false(doc2.mirror_on)


func test_v7_json_without_gradient_keys_loads_null_gradients() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.RED)
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())  # v8 output has no gradient keys anyway (all faces flat)
	var fid := doc2.faces.ids()[0]
	assert_null(doc2.faces.get_face(fid).gradient)


func test_gradient_face_survives_snapshot_restore() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.WHITE)
	doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	var snap := doc.snapshot()
	doc.faces.clear_gradient(fid)
	assert_false(doc.faces.has_gradient(fid))
	doc.restore(snap)
	assert_true(doc.faces.has_gradient(fid))


func test_v2_json_without_curve_data_loads_straight_edges_and_flat_faces() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	var snap := doc.to_json()
	snap.erase("curved_faces")  # simulates a v2 file saved before curves existed
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_false(doc2.curved_faces)
	var e := doc2.edges.get_edge(doc2.edges.ids()[0])
	assert_false(e.is_curved())


func test_preview_states_round_trip_per_document() -> void:
	var doc := AssetDocument.new()
	doc.preview_states = [{"zoom": 3, "rings": 2}, {"zoom": 8, "rings": 0}]
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_eq(doc2.preview_states, [{"zoom": 3, "rings": 2}, {"zoom": 8, "rings": 0}])


func test_pre_preview_json_defaults_to_default_preview_states() -> void:
	var doc := AssetDocument.new()
	var snap := doc.to_json()
	snap.erase("preview_states")  # simulates a file saved before any preview state existed
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.preview_states, PreviewDefaults.states_for(doc2.canvas_cells))


func test_legacy_single_preview_json_loads_into_one_state() -> void:
	var doc := AssetDocument.new()
	var snap := doc.to_json()
	snap.erase("preview_states")
	snap["preview_zoom"] = 4  # simulates a FORMAT_VERSION < 7 file (scalar zoom/rings, no array)
	snap["preview_rings"] = 1
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.preview_states, [{"zoom": 4, "rings": 1}])
