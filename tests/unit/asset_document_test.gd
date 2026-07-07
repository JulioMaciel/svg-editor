extends "res://tests/framework/test_case.gd"
## AssetDocument: starts with a layer, JSON round-trip, snapshot/restore (undo path), and the
## multi-canvas/output model (add/remove/rename canvas, forwarding to the active canvas, the one
## "canvases" key migration branch). Sub-canvas-shape fallback tolerance (legacy missing
## mirror_on/reference/curved_faces/preview_states keys) now lives in document_canvas_test.gd,
## since that logic is DocumentCanvas.from_json's, not AssetDocument's own — AssetDocument's
## from_json only has the one "canvases" key present/absent branch.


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


func test_format_version_is_16() -> void:
	assert_eq(AssetDocument.FORMAT_VERSION, 16)


func test_new_document_has_one_canvas_active_zero() -> void:
	var doc := AssetDocument.new()
	assert_eq(doc.canvases.size(), 1)
	assert_eq(doc.active_canvas_id, 0)


func test_editing_forwards_to_active_canvas_store() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(1, 1))
	assert_eq(doc.get_canvas(doc.active_canvas_id).vertices.size(), 1)


func test_switching_active_canvas_changes_forwarded_store() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(1, 1))  # one vertex on canvas 0
	var c2 := doc.add_canvas("north")
	doc.active_canvas_id = c2.id
	assert_eq(doc.vertices.size(), 0)  # a fresh canvas starts empty
	doc.vertices.add(Vector2i(2, 2))
	assert_eq(doc.vertices.size(), 1)
	assert_eq(doc.get_canvas(0).vertices.size(), 1)  # canvas 0's own vertex untouched


func test_add_canvas_seeds_size_from_active_canvas_not_settings() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 64
	doc.px_per_cell = 4
	doc.curved_faces = true
	var c2 := doc.add_canvas()
	assert_eq(c2.canvas_cells, 64)
	assert_eq(c2.px_per_cell, 4)
	assert_true(c2.curved_faces)


func test_remove_canvas_refuses_to_remove_last() -> void:
	var doc := AssetDocument.new()
	var only_id := doc.canvases[0].id
	doc.remove_canvas(only_id)
	assert_eq(doc.canvases.size(), 1)


func test_remove_active_canvas_reassigns_active_id() -> void:
	var doc := AssetDocument.new()
	var first_id := doc.active_canvas_id
	var c2 := doc.add_canvas()
	doc.active_canvas_id = c2.id
	doc.remove_canvas(c2.id)
	assert_eq(doc.canvases.size(), 1)
	assert_eq(doc.active_canvas_id, first_id)


func test_rename_canvas() -> void:
	var doc := AssetDocument.new()
	var id := doc.canvases[0].id
	doc.rename_canvas(id, "east")
	assert_eq(doc.get_canvas(id).name, "east")


func test_canvases_round_trip_json() -> void:
	var doc := AssetDocument.new()
	doc.add_canvas("north")
	var snap := doc.to_json()
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.canvases.size(), 2)
	assert_eq(doc2.get_canvas(1).name, "north")


## A pre-FORMAT_VERSION-12 file's top-level dict was flat — exactly DocumentCanvas's own shape
## plus "name"/"version" at the same level (no "canvases" wrapper). Build that shape directly
## rather than erasing keys from AssetDocument.to_json()'s (now-nested) output.
func test_pre_multicanvas_json_loads_as_one_canvas() -> void:
	var legacy_canvas := DocumentCanvas.new()
	legacy_canvas.vertices.add(Vector2i(0, 0))
	var snap := legacy_canvas.to_json()
	snap.erase("id")
	snap["version"] = 11
	snap["name"] = "legacy_chair"
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.name, "legacy_chair")
	assert_eq(doc2.canvases.size(), 1)
	assert_eq(doc2.vertices.size(), 1)
	assert_eq(doc2.active_canvas_id, doc2.canvases[0].id)
	assert_eq(doc2.palette.colors.size(), 0)  # pre-v13 files never had a palette either


## A v12/v13 file's now-dropped "outputs"/"next_output_id" keys are silently ignored, not migrated
## — the Output/Transform layer they described is gone; canvas name is the export identity now.
func test_v13_outputs_key_is_silently_ignored() -> void:
	var doc := AssetDocument.new()
	var snap := doc.to_json()
	snap["outputs"] = [{"id": 1, "output_name": "chair_north", "canvas_id": 0, "transform": 0}]
	snap["next_output_id"] = 2
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)  # must not crash despite the unread legacy keys
	assert_eq(doc2.canvases.size(), 1)


func test_mirror_flag_round_trips_json() -> void:
	var doc := AssetDocument.new()
	doc.mirror_on = true
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_true(doc2.mirror_on)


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


func test_preview_states_round_trip_per_document() -> void:
	var doc := AssetDocument.new()
	doc.preview_states = [{"zoom": 3, "rings": 2}, {"zoom": 8, "rings": 0}]
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_eq(doc2.preview_states, [{"zoom": 3, "rings": 2}, {"zoom": 8, "rings": 0}])


## The one genuinely new behavior a per-entity palette needs: editing a color re-resolves every
## face linked to it across EVERY canvas, not just the active one.
func test_set_palette_color_resolves_linked_faces_across_multiple_canvases() -> void:
	var doc := AssetDocument.new()
	var wood := doc.palette.add_color("wood", Color.RED)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var f1 := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	doc.faces.link_palette_color(f1, wood.id, Color.RED)

	var second := doc.add_canvas("east")
	doc.active_canvas_id = second.id
	var w1 := doc.vertices.add(Vector2i(0, 0))
	var w2 := doc.vertices.add(Vector2i(2, 0))
	var w3 := doc.vertices.add(Vector2i(2, 2))
	var f2 := doc.faces.add(PackedInt32Array([w1, w2, w3]), doc.layers.order()[0], Color.RED)
	doc.faces.link_palette_color(f2, wood.id, Color.RED)
	doc.active_canvas_id = 0

	doc.set_palette_color(wood.id, Color.GREEN)
	assert_eq(doc.palette.get_color(wood.id).color, Color.GREEN)
	assert_eq(doc.get_canvas(0).faces.get_face(f1).fill, Color.GREEN)
	assert_eq(doc.get_canvas(second.id).faces.get_face(f2).fill, Color.GREEN)


func test_set_palette_color_does_not_touch_unlinked_faces() -> void:
	var doc := AssetDocument.new()
	var wood := doc.palette.add_color("wood", Color.RED)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.BLUE)
	doc.set_palette_color(wood.id, Color.GREEN)
	assert_eq(doc.faces.get_face(f).fill, Color.BLUE)


func test_remove_palette_color_unlinks_faces_instead_of_deleting_them() -> void:
	var doc := AssetDocument.new()
	var wood := doc.palette.add_color("wood", Color.RED)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	doc.faces.link_palette_color(f, wood.id, Color.RED)
	doc.remove_palette_color(wood.id)
	assert_null(doc.palette.get_color(wood.id))
	assert_not_null(doc.faces.get_face(f))
	assert_eq(doc.faces.get_face(f).palette_color_id, -1)
	assert_eq(doc.faces.get_face(f).fill, Color.RED)  # last resolved color kept


func test_palette_round_trips_json() -> void:
	var doc := AssetDocument.new()
	doc.palette.add_color("wood", Color(0.4, 0.2, 0.1, 1.0))
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_eq(doc2.palette.colors.size(), 1)
	assert_eq(doc2.palette.colors[0].name, "wood")


func test_strip_tag_key_removes_across_every_canvas() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].tags["facing"] = "north"
	var second := doc.add_canvas("east")
	second.tags["facing"] = "east"
	second.tags["equip"] = "sword"
	doc.strip_tag_key("facing")
	assert_empty(doc.canvases[0].tags)
	assert_false(second.tags.has("facing"))
	assert_eq(second.tags["equip"], "sword")


func test_strip_tag_value_only_removes_matching_value() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].tags["facing"] = "north"
	var second := doc.add_canvas("east")
	second.tags["facing"] = "east"
	doc.strip_tag_value("facing", "north")
	assert_false(doc.canvases[0].tags.has("facing"))
	assert_eq(second.tags["facing"], "east")  # a different value for the same key is untouched


func test_rename_tag_key_migrates_across_every_canvas() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].tags["facing"] = "north"
	var second := doc.add_canvas("east")
	second.tags["facing"] = "east"
	doc.rename_tag_key("facing", "direction")
	assert_false(doc.canvases[0].tags.has("facing"))
	assert_eq(doc.canvases[0].tags["direction"], "north")
	assert_eq(second.tags["direction"], "east")


func test_tags_round_trip_through_document_json() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].tags["facing"] = "north"
	var second := doc.add_canvas("east")
	second.tags["facing"] = "east"
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_eq(doc2.get_canvas(0).tags["facing"], "north")
	assert_eq(doc2.get_canvas(second.id).tags["facing"], "east")


func test_file_level_tags_round_trip_through_json() -> void:
	var doc := AssetDocument.new()
	doc.tags["category"] = "creature"
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_eq(doc2.tags["category"], "creature")


func test_missing_top_level_tags_key_defaults_empty() -> void:
	var doc := AssetDocument.new()
	doc.tags["category"] = "creature"
	var snap := doc.to_json()
	snap.erase("tags")
	var doc2 := AssetDocument.new()
	doc2.tags["stale"] = "value"  # prove from_json actually resets it, not just leaves the default
	doc2.from_json(snap)
	assert_empty(doc2.tags)


func test_strip_tag_key_also_removes_file_level_tag() -> void:
	var doc := AssetDocument.new()
	doc.tags["facing"] = "north"
	doc.canvases[0].tags["facing"] = "east"
	doc.strip_tag_key("facing")
	assert_false(doc.tags.has("facing"))
	assert_false(doc.canvases[0].tags.has("facing"))


func test_strip_tag_value_only_strips_file_level_tag_on_matching_value() -> void:
	var doc := AssetDocument.new()
	doc.tags["facing"] = "north"
	doc.strip_tag_value("facing", "south")
	assert_eq(doc.tags["facing"], "north")  # different value untouched
	doc.strip_tag_value("facing", "north")
	assert_false(doc.tags.has("facing"))


func test_rename_tag_key_also_migrates_file_level_tag() -> void:
	var doc := AssetDocument.new()
	doc.tags["facing"] = "north"
	doc.rename_tag_key("facing", "direction")
	assert_false(doc.tags.has("facing"))
	assert_eq(doc.tags["direction"], "north")


func test_rename_tag_value_migrates_matching_canvases_and_file_level_tag() -> void:
	var doc := AssetDocument.new()
	doc.tags["facing"] = "north"
	doc.canvases[0].tags["facing"] = "north"
	var second := doc.add_canvas("east")
	second.tags["facing"] = "east"  # different value — must be left untouched
	doc.rename_tag_value("facing", "north", "up")
	assert_eq(doc.tags["facing"], "up")
	assert_eq(doc.canvases[0].tags["facing"], "up")
	assert_eq(second.tags["facing"], "east")


