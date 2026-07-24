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
	TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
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


func test_format_version_is_25() -> void:
	assert_eq(AssetDocument.FORMAT_VERSION, 25)


func test_starts_with_no_lights() -> void:
	var doc := AssetDocument.new()
	assert_true(doc.lights.is_empty())


func test_lights_round_trip_through_json() -> void:
	var doc := AssetDocument.new()
	var lid := doc.lights.add(LightData.Kind.POINT, "Torch")
	doc.lights.get_light(lid).target_layer = doc.layers.order()[0]
	var doc2 := AssetDocument.new()
	doc2.from_json(doc.to_json())
	assert_eq(doc2.lights.count(), 1)
	assert_eq(doc2.lights.get_light(doc2.lights.order()[0]).name, "Torch")


func test_lights_default_empty_on_legacy_json() -> void:
	var doc := AssetDocument.new()
	var d := doc.to_json()
	d.erase("lights")
	var loaded := AssetDocument.new()
	loaded.from_json(d)
	assert_true(loaded.lights.is_empty())


func test_lights_survive_snapshot_restore() -> void:
	var doc := AssetDocument.new()
	var snap := doc.snapshot()
	doc.lights.add(LightData.Kind.SUN)
	assert_eq(doc.lights.count(), 1)
	doc.restore(snap)
	assert_true(doc.lights.is_empty())


func test_vertex_elevated_defaults_false_and_round_trips_json() -> void:
	var doc := AssetDocument.new()
	assert_false(doc.vertex_elevated)
	doc.vertex_elevated = true
	var loaded := AssetDocument.new()
	loaded.from_json(doc.to_json())
	assert_true(loaded.vertex_elevated)


func test_vertex_elevated_defaults_false_on_legacy_json() -> void:
	var doc := AssetDocument.new()
	var d := doc.to_json()
	d.erase("vertex_elevated")
	var loaded := AssetDocument.new()
	loaded.from_json(d)
	assert_false(loaded.vertex_elevated)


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


func test_to_json_omits_mirror_region() -> void:
	# Mirror mode's region is transient session state (ToolContext.mirror_region) now, never part
	# of the persisted document -- see CLAUDE.md "Mirror mode".
	var doc := AssetDocument.new()
	assert_false(doc.to_json().has("mirror_region"))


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
