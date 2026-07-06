extends "res://tests/framework/test_case.gd"
## DocumentCanvas: one topology's own JSON round-trip — the same shape AssetDocument itself used
## to serialize before it grew multiple canvases (AssetDocument.from_json's legacy branch parses a
## pre-FORMAT_VERSION-12 flat file through this exact same from_json).


func test_starts_with_one_layer() -> void:
	var c := DocumentCanvas.new()
	assert_eq(c.layers.count(), 1)


func test_json_round_trip() -> void:
	var c := DocumentCanvas.new(3, "north")
	c.canvas_cells = 16
	var v1 := c.vertices.add(Vector2i(0, 0))
	var v2 := c.vertices.add(Vector2i(2, 0))
	var v3 := c.vertices.add(Vector2i(2, 2))
	c.edges.add(v1, v2, 0, Color.RED, 1)
	c.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color(0.2, 0.4, 0.6, 1.0))
	var snap := c.to_json()
	var c2 := DocumentCanvas.new()
	c2.from_json(snap)
	assert_eq(c2.id, 3)
	assert_eq(c2.name, "north")
	assert_eq(c2.canvas_cells, 16)
	assert_eq(c2.vertices.size(), 3)
	assert_eq(c2.edges.size(), 1)
	assert_eq(c2.faces.size(), 1)


func test_reference_image_round_trips_through_json() -> void:
	var c := DocumentCanvas.new()
	var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.BLUE)
	c.reference.set_from_image(img, c.canvas_cells)
	var c2 := DocumentCanvas.new()
	c2.from_json(c.to_json())
	assert_false(c2.reference.is_empty())


func test_missing_preview_states_default_to_preview_defaults() -> void:
	var c := DocumentCanvas.new()
	var snap := c.to_json()
	snap.erase("preview_states")
	var c2 := DocumentCanvas.new()
	c2.from_json(snap)
	assert_eq(c2.preview_states, PreviewDefaults.states_for(c2.canvas_cells))


func test_missing_id_defaults_to_zero() -> void:
	var c := DocumentCanvas.new()
	var snap := c.to_json()
	snap.erase("id")
	var c2 := DocumentCanvas.new(9, "stale")
	c2.from_json(snap)
	assert_eq(c2.id, 0)


func test_v1_json_without_reference_key_loads_empty() -> void:
	var c := DocumentCanvas.new()
	var snap := c.to_json()
	snap.erase("reference")  # simulates a file saved before the reference feature existed
	var c2 := DocumentCanvas.new()
	c2.from_json(snap)
	assert_true(c2.reference.is_empty())


func test_missing_mirror_key_defaults_off() -> void:
	var c := DocumentCanvas.new()
	var snap := c.to_json()
	snap.erase("mirror_on")  # simulates a pre-mirror-persistence (v8) file
	var c2 := DocumentCanvas.new()
	c2.mirror_on = true  # prove from_json actually resets it, not just leaves the default
	c2.from_json(snap)
	assert_false(c2.mirror_on)


func test_v2_json_without_curve_data_loads_straight_edges() -> void:
	var c := DocumentCanvas.new()
	var v1 := c.vertices.add(Vector2i(0, 0))
	var v2 := c.vertices.add(Vector2i(2, 0))
	c.edges.add(v1, v2, 0, Color.RED, 1)
	var snap := c.to_json()
	snap.erase("curved_faces")  # simulates a v2 file saved before curves existed
	var c2 := DocumentCanvas.new()
	c2.from_json(snap)
	assert_false(c2.curved_faces)  # the historical pre-curve-era default, not today's Settings default
	var e := c2.edges.get_edge(c2.edges.ids()[0])
	assert_false(e.is_curved())


func test_legacy_single_preview_json_loads_into_one_state() -> void:
	var c := DocumentCanvas.new()
	var snap := c.to_json()
	snap.erase("preview_states")
	snap["preview_zoom"] = 4  # simulates a FORMAT_VERSION < 7 file (scalar zoom/rings, no array)
	snap["preview_rings"] = 1
	var c2 := DocumentCanvas.new()
	c2.from_json(snap)
	assert_eq(c2.preview_states, [{"zoom": 4, "rings": 1}])


func test_tags_round_trip_json() -> void:
	var c := DocumentCanvas.new()
	c.tags["facing"] = "north"
	c.tags["equip"] = "sword"
	var c2 := DocumentCanvas.new()
	c2.from_json(c.to_json())
	assert_eq(c2.tags["facing"], "north")
	assert_eq(c2.tags["equip"], "sword")


func test_missing_tags_key_defaults_empty() -> void:
	var c := DocumentCanvas.new()
	c.tags["facing"] = "north"
	var snap := c.to_json()
	snap.erase("tags")
	var c2 := DocumentCanvas.new()
	c2.tags["stale"] = "value"  # prove from_json actually resets it, not just leaves the default
	c2.from_json(snap)
	assert_empty(c2.tags)
