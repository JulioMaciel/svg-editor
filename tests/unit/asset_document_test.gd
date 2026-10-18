extends "res://tests/framework/test_case.gd"
## AssetDocument: starts with a layer, JSON round-trip, snapshot/restore (undo path), sparse-field
## defaults. No legacy file formats: every stored asset is kept current (2026-09-27).


func test_starts_with_one_layer() -> void:
	var doc := AssetDocument.new()
	assert_eq(doc.layers.count(), 1)


func test_json_round_trip() -> void:
	var doc := AssetDocument.new()
	doc.name = "creature_human"
	doc.tile_period = 16
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	TopologyOps.connect_vertices(doc, v1, v2, 0)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color(0.2, 0.4, 0.6, 1.0))
	var snap := doc.to_json()
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.name, "creature_human")
	assert_eq(doc2.tile_period, 16)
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
	doc.reference.set_from_image(img, 32)
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_false(doc2.reference.is_empty())
	assert_eq(doc2.reference.rect, doc.reference.rect)


func test_format_version_is_59() -> void:
	assert_eq(AssetDocument.FORMAT_VERSION, 59)


func test_render_category_fields_round_trip_through_json() -> void:
	var doc := AssetDocument.new()
	doc.render_category = "creature"
	doc.creature_facing = "n"
	var loaded := AssetDocument.new()
	loaded.from_json(doc.to_json())
	assert_eq(loaded.render_category, "creature")
	assert_eq(loaded.creature_facing, "n")


func test_color_variant_count_round_trips_through_json() -> void:
	var doc := AssetDocument.new()
	doc.color_variant_count = 4
	var loaded := AssetDocument.new()
	loaded.from_json(doc.to_json())
	assert_eq(loaded.color_variant_count, 4)


func test_terrain_family_round_trips_through_json() -> void:
	var doc := AssetDocument.new()
	doc.render_category = "terrain"
	doc.tile_period = 16
	doc.terrain_family = "grass"
	var loaded := AssetDocument.new()
	loaded.from_json(doc.to_json())
	assert_eq(loaded.terrain_family, "grass")
	assert_eq(loaded.tile_period, 16)


## A key no current field reads (a removed feature's, say) is simply ignored -- the document loads.
func test_an_unknown_key_is_ignored() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2(0, 0))
	var d := doc.to_json()
	d["lights"] = {"next_id": 3, "order": [{"id": 0, "name": "Old Light"}]}
	var loaded := AssetDocument.new()
	loaded.from_json(d)
	assert_eq(loaded.vertices.size(), 1)
	assert_eq(loaded.layers.count(), 1)


func test_new_document_defaults_to_freeform() -> void:
	var doc := AssetDocument.new()
	assert_eq(doc.tile_period, 0)
	assert_true(doc.is_freeform())


func test_to_json_emits_tile_period() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 40
	assert_eq(doc.to_json()["tile_period"], 40)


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
	doc.faces.get_face(fid).gradient = null
	assert_null(doc.faces.get_face(fid).gradient)
	doc.restore(snap)
	assert_not_null(doc.faces.get_face(fid).gradient)


## Component/Instance state (see .claude/docs/COMPONENTS.md) survives a full to_json/from_json
## round trip (and therefore undo/redo, which reuses the same path via snapshot/restore) with no
## extra plumbing -- LayerData's own to_json/from_json is the only choke point involved.
func test_component_and_instance_state_survives_snapshot_restore() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_unlocked(doc, inst, true)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	ComponentOps.record_overrides(doc, [inst_fid], Color.BLUE)
	var snap := doc.snapshot()

	var loaded := AssetDocument.new()
	loaded.restore(snap)
	assert_true(ComponentOps.is_component(loaded, master))
	assert_true(ComponentOps.is_instance(loaded, inst))
	var l := loaded.layers.get_layer(inst)
	assert_true(l.instance_unlocked)
	assert_eq(l.instance_color_overrides[fid], Color.BLUE)
	ComponentOps.resync_instances(loaded)
	assert_eq(loaded.faces.get_face(loaded.faces.ids_in_layer(inst)[0]).fill, Color.BLUE)


## --- Asset kind --------------------------------------------------------------------------------

func test_new_document_is_the_grid_kind() -> void:
	var doc := AssetDocument.new()
	assert_eq(doc.kind, AssetDocument.KIND_GRID)
	assert_false(doc.is_svg())
	assert_null(doc.svg)


func test_grid_document_json_carries_no_kind_or_svg_keys() -> void:
	# Keeps a grid asset's stored dict -- and so its AssetStore.content_hash and Atlas Export cache
	# entry -- byte-identical to before the bump.
	var d := AssetDocument.new().to_json()
	assert_false(d.has("kind"))
	assert_false(d.has("svg"))


func test_make_svg_flips_the_kind_and_creates_a_tree() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	assert_eq(doc.kind, AssetDocument.KIND_SVG)
	assert_true(doc.is_svg())
	assert_not_null(doc.svg)


func test_svg_document_round_trips_its_tree_through_json() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	var g := doc.svg.add(SvgNode.Kind.GROUP)
	doc.svg.get_node(g).name = "Imported"
	var p := doc.svg.add(SvgNode.Kind.PATH, g)
	doc.svg.get_node(p).fill = Color("ff8800")

	var back := AssetDocument.new()
	back.from_json(doc.to_json())
	assert_true(back.is_svg())
	assert_eq(back.svg.size(), 2)
	assert_eq(back.svg.get_node(g).name, "Imported")
	assert_eq(back.svg.get_node(p).fill, Color("ff8800"))


func test_a_dict_with_no_kind_key_reads_back_as_grid() -> void:
	var doc := AssetDocument.new()
	doc.from_json({"name": "grid", "vertices": {}, "edges": {}, "faces": {}, "layers": {}})
	assert_eq(doc.kind, AssetDocument.KIND_GRID)
	assert_false(doc.is_svg())


func test_reopening_a_grid_document_clears_a_stale_svg_tree() -> void:
	# _adopt_document reuses AssetDocument instances via from_json; an SVG tree left behind from a
	# previous load would make is_svg() disagree with the file that was just read.
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.svg.add()
	doc.from_json(AssetDocument.new().to_json())
	assert_false(doc.is_svg())
	assert_null(doc.svg)


func test_svg_kind_with_a_missing_tree_degrades_to_not_svg() -> void:
	var doc := AssetDocument.new()
	doc.kind = AssetDocument.KIND_SVG
	assert_false(doc.is_svg())


func test_svg_document_snapshot_restore_round_trips() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	var p := doc.svg.add()
	doc.svg.get_node(p).name = "Path 1"
	var snap := doc.snapshot()
	doc.svg.remove(p)
	assert_eq(doc.svg.size(), 0)
	doc.restore(snap)
	assert_true(doc.is_svg())
	assert_eq(doc.svg.get_node(p).name, "Path 1")


func test_a_line_less_document_writes_no_lines_key() -> void:
	# Sparse-write convention: a document with zero lines -- every asset predating this feature --
	# must stay byte-identical, or every AssetStore.content_hash / Atlas Export cache entry shifts.
	var doc := AssetDocument.new()
	assert_false(doc.to_json().has("lines"))


func test_a_document_with_one_line_round_trips_it() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, 0)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), 0)
	doc.lines.set_outline(lid, 2.0, Color.RED, FaceData.OutlineJoin.ROUND, LineData.LineCap.ROUND)
	var snap := doc.to_json()
	assert_true(snap.has("lines"))
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.lines.count(), 1)
	var l := doc2.lines.get_line(lid)
	assert_eq(l.chain, PackedInt32Array([v1, v2]))
	assert_eq(l.outline_width, 2.0)
	assert_eq(l.outline_color, Color.RED)


# --- is_blank: the one "empty asset" definition (a blank skips the Recycle Bin) ----------------

func test_a_new_grid_document_is_blank() -> void:
	assert_true(AssetDocument.new().is_blank())


func test_a_stray_vertex_is_drawn_work() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(3, 3))
	assert_false(doc.is_blank())


func test_metadata_and_a_reference_image_alone_are_blank() -> void:
	var doc := AssetDocument.new()
	doc.render_category = "prop"
	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	doc.reference.set_from_image(img, 32)
	doc.layers.add()
	assert_true(doc.is_blank())


func test_an_svg_document_is_blank_until_it_has_a_node() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	assert_true(doc.is_blank())
	doc.svg.add(SvgNode.Kind.PATH)
	assert_false(doc.is_blank())


func test_from_json_clamps_damaged_scalars() -> void:
	var doc := AssetDocument.new()
	doc.from_json({"tile_period": 99999999, "px_per_cell": 0, "color_variant_count": 5000})
	assert_eq(doc.tile_period, AssetDocument.MAX_TILE_PERIOD)
	assert_eq(doc.px_per_cell, 1)
	assert_eq(doc.color_variant_count, AssetDocument.MAX_COLOR_VARIANTS)
	doc.from_json({"tile_period": -5})
	assert_eq(doc.tile_period, 0)
