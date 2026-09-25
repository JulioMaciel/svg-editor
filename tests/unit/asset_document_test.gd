extends "res://tests/framework/test_case.gd"
## AssetDocument: starts with a layer, JSON round-trip, snapshot/restore (undo path), and loading
## legacy file shapes — pre-FORMAT_VERSION-12 flat files, and FORMAT_VERSION 12-16 multi-canvas
## files from the since-removed "Variants" feature (only canvas 0 is kept; extra canvases and any
## tags/palette keys are silently dropped).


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


func test_format_version_is_55() -> void:
	assert_eq(AssetDocument.FORMAT_VERSION, 55)


func test_render_category_fields_round_trip_through_json() -> void:
	var doc := AssetDocument.new()
	doc.render_category = "creature"
	doc.creature_facing = "n"
	var loaded := AssetDocument.new()
	loaded.from_json(doc.to_json())
	assert_eq(loaded.render_category, "creature")
	assert_eq(loaded.creature_facing, "n")


func test_render_category_fields_default_to_uncategorized_on_old_file() -> void:
	var doc := AssetDocument.new()
	doc.from_json({"name": "legacy"})  # pre-44 file has none of these keys
	assert_eq(doc.render_category, "")
	assert_eq(doc.creature_facing, "")


func test_color_variant_count_round_trips_through_json() -> void:
	var doc := AssetDocument.new()
	doc.color_variant_count = 4
	var loaded := AssetDocument.new()
	loaded.from_json(doc.to_json())
	assert_eq(loaded.color_variant_count, 4)


func test_color_variant_count_defaults_to_zero_on_old_file() -> void:
	var doc := AssetDocument.new()
	doc.from_json({"name": "legacy"})  # pre-46 file has no color_variant_count key
	assert_eq(doc.color_variant_count, 0)


func test_terrain_family_round_trips_through_json() -> void:
	var doc := AssetDocument.new()
	doc.render_category = "terrain"
	doc.tile_period = 16
	doc.terrain_family = "grass"
	var loaded := AssetDocument.new()
	loaded.from_json(doc.to_json())
	assert_eq(loaded.terrain_family, "grass")
	assert_eq(loaded.tile_period, 16)


func test_terrain_family_defaults_to_empty_on_old_file() -> void:
	var doc := AssetDocument.new()
	doc.from_json({"name": "legacy"})  # pre-51 file has no terrain_family key
	assert_eq(doc.terrain_family, "")


## A pre-45 file's now-dead "creature_family" key is simply never read again.
func test_legacy_creature_family_key_is_ignored() -> void:
	var doc := AssetDocument.new()
	doc.from_json({"name": "wolf_n", "render_category": "creature", "creature_family": "wolf", "creature_facing": "n"})
	assert_eq(doc.render_category, "creature")
	assert_eq(doc.creature_facing, "n")


## Groups (GroupData/GroupStore/group_id) were retired in favor of sub-layers (see CLAUDE.md
## "Groups are sub-layers") -- a legacy file's "groups" block + each member's "group_id" must
## migrate into a real sub-layer, not silently drop the data (this project's own library.svgartdb
## has real Group data that would otherwise be ungrouped on next load).
func test_legacy_groups_block_migrates_to_a_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	var v4 := doc.vertices.add(Vector2i(10, 10))
	var v5 := doc.vertices.add(Vector2i(12, 10))
	var eid := doc.edges.add(v4, v5, layer)
	var d := doc.to_json()
	d["groups"] = {"next_id": 1, "items": {"0": {"id": 0, "name": "eye L", "layer_id": layer, "locked": true}}}
	var fid_key := str(fid)
	(d["faces"]["items"][fid_key] as Dictionary)["group_id"] = 0
	var eid_key := str(eid)
	(d["edges"]["items"][eid_key] as Dictionary)["group_id"] = 0
	var loaded := AssetDocument.new()
	loaded.from_json(d)
	var new_face := loaded.faces.get_face(fid)
	var new_edge := loaded.edges.get_edge(eid)
	assert_true(loaded.layers.is_sub_layer(new_face.layer))
	assert_eq(new_face.layer, new_edge.layer)
	var sub_id := new_face.layer
	assert_eq(loaded.layers.get_layer(sub_id).name, "eye L")
	assert_eq(loaded.layers.get_layer(sub_id).parent_id, layer)
	assert_true(loaded.layers.is_locked(sub_id))


## Regression: a legacy FACE member's own boundary edges were never stamped with "group_id" (only
## the face's own id was ever the membership marker, per the removed GroupData's own doc comment) --
## migration must still move them onto the new sub-layer alongside the face, or its stroke/curve
## edges get orphaned on the ORIGINAL layer (showing up there as bogus standalone "Line N" rows) and
## deleting one of those silently breaks the migrated shape's outline, since it's the same edge
## entity either way. Real bug found in this project's own library.svgartdb (human_s/"eye L").
func test_legacy_groups_migration_moves_the_face_members_own_boundary_edges_too() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_size(boundary, 4)
	# a second member is required to satisfy the pre-migration >=2-member Group invariant the
	# legacy data always carried, though migration itself has no such check
	var other_fid := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 4, layer, Color.BLUE)
	var d := doc.to_json()
	d["groups"] = {"next_id": 1, "items": {"0": {"id": 0, "name": "eye L", "layer_id": layer, "locked": false}}}
	(d["faces"]["items"][str(fid)] as Dictionary)["group_id"] = 0
	(d["faces"]["items"][str(other_fid)] as Dictionary)["group_id"] = 0
	var loaded := AssetDocument.new()
	loaded.from_json(d)
	var sub_id := loaded.faces.get_face(fid).layer
	assert_true(loaded.layers.is_sub_layer(sub_id))
	for eid in boundary:
		assert_eq(loaded.edges.get_edge(eid).layer, sub_id)
	# the original layer must have no shapes left at all -- both faces AND their boundary edges
	# moved to the sub-layer, so nothing stray (e.g. an orphaned boundary-edge-only row) remains
	var stray := TopologyOps.layer_shapes(loaded, layer)
	assert_empty(stray)


## The Lighting feature was fully removed (see DEVLOG) — an old file's "lights" key (if present)
## must be silently ignored, not cause a load error.
func test_legacy_lights_key_is_ignored() -> void:
	var doc := AssetDocument.new()
	var d := doc.to_json()
	d["lights"] = {"next_id": 3, "order": [{"id": 0, "name": "Old Light"}]}
	var loaded := AssetDocument.new()
	loaded.from_json(d)  # must not error
	assert_eq(loaded.layers.count(), 1)  # rest of the document still loaded normally


func test_legacy_vertex_elevated_key_is_ignored() -> void:
	var doc := AssetDocument.new()
	var d := doc.to_json()
	d["vertex_elevated"] = true
	var loaded := AssetDocument.new()
	loaded.from_json(d)  # must not error -- the key is simply never read
	assert_eq(loaded.layers.count(), 1)


func test_new_document_defaults_to_freeform() -> void:
	var doc := AssetDocument.new()
	assert_eq(doc.tile_period, 0)
	assert_true(doc.is_freeform())


## A legacy flat file (no "tile_period" key, only the old "canvas_cells") is deliberately NOT
## migrated — it reopens freeform. A real tile asset needs its period re-declared once via
## SettingsDialog rather than every old file (most of which were never actually tile assets)
## silently staying bounded forever.
func test_legacy_canvas_cells_key_is_ignored_defaults_freeform() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))
	var snap := doc.to_json()
	snap.erase("tile_period")
	snap["canvas_cells"] = 24
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.tile_period, 0)
	assert_true(doc2.is_freeform())


func test_to_json_emits_tile_period_not_canvas_cells() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 40
	var snap := doc.to_json()
	assert_eq(snap["tile_period"], 40)
	assert_false(snap.has("canvas_cells"))


## A pre-FORMAT_VERSION-12 file's top-level dict was flat — no "canvases" wrapper at all.
func test_pre_multicanvas_json_loads_directly() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))
	var snap := doc.to_json()  # AssetDocument.to_json() is already flat (no "canvases" wrapper)
	snap["version"] = 11
	snap["name"] = "legacy_chair"
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.name, "legacy_chair")
	assert_eq(doc2.vertices.size(), 1)


## A FORMAT_VERSION 12-16 file (the since-removed multi-canvas "Variants" feature) nests its real
## shape one level under "canvases" — only canvas 0 is kept, extra canvases are dropped, and
## "tags"/"palette" keys (top-level or per-canvas) are ignored.
func test_multicanvas_json_flattens_to_first_canvas_only() -> void:
	var snap := {
		"version": 16,
		"name": "rock",
		"tags": {"category": "prop"},
		"palette": {"colors": [{"id": 0, "name": "wood", "color": "ff0000ff"}]},
		"active_canvas_id": 0,
		"next_canvas_id": 2,
		"canvases": [
			{"id": 0, "name": "small", "canvas_cells": 16, "tags": {}, "vertices": {"next_id": 2, "items": {"0": [1, 1]}}},
			{"id": 1, "name": "large", "canvas_cells": 16, "vertices": {"next_id": 2, "items": {"0": [2, 2]}}},
		],
	}
	var doc := AssetDocument.new()
	doc.from_json(snap)
	assert_eq(doc.name, "rock")
	assert_eq(doc.tile_period, 0)  # legacy canvas_cells is never migrated — reopens freeform
	assert_eq(doc.vertices.size(), 1)  # canvas 0's own vertex only — canvas 1 dropped


## A v12/v13 file's now-dropped "outputs"/"next_output_id" keys are silently ignored, not migrated
## — the Output/Transform layer they described is gone; canvas name was the export identity, and
## multi-canvas itself is gone now too.
func test_v13_outputs_key_is_silently_ignored() -> void:
	var doc := AssetDocument.new()
	var snap := doc.to_json()
	snap["outputs"] = [{"id": 1, "output_name": "chair_north", "canvas_id": 0, "transform": 0}]
	snap["next_output_id"] = 2
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)  # must not crash despite the unread legacy keys
	assert_eq(doc2.vertices.size(), 0)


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


## --- Asset kind (FORMAT_VERSION 52) -----------------------------------------------------------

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


func test_old_file_with_no_kind_key_reads_back_as_grid() -> void:
	var doc := AssetDocument.new()
	doc.from_json({"name": "legacy", "vertices": {}, "edges": {}, "faces": {}, "layers": {}})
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
	doc.lines.set_stroke(lid, 2.0, Color.RED, FaceData.StrokeJoin.ROUND, LineData.LineCap.ROUND)
	var snap := doc.to_json()
	assert_true(snap.has("lines"))
	var doc2 := AssetDocument.new()
	doc2.from_json(snap)
	assert_eq(doc2.lines.count(), 1)
	var l := doc2.lines.get_line(lid)
	assert_eq(l.chain, PackedInt32Array([v1, v2]))
	assert_eq(l.stroke_width, 2.0)
	assert_eq(l.stroke_color, Color.RED)
