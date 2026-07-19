extends "res://tests/framework/temp_dir_test_case.gd"
## AssetStoreIO: save -> open round-trip preserves every asset; missing file loads as an empty
## store (valid first-run state); a genuinely corrupt file returns null.


func test_save_open_round_trip() -> void:
	var store := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "thing"
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(3, 0))
	var v3 := doc.vertices.add(Vector2i(3, 3))
	TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 2)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	store.serialize("thing", doc)
	store.serialize("props/chair", AssetDocument.new())

	var path := ROOT + "/library.svgartdb"
	assert_eq(AssetStoreIO.save(store, path), OK)
	assert_true(FileAccess.file_exists(path))

	var loaded := AssetStoreIO.open(path)
	assert_not_null(loaded)
	assert_eq(loaded.size(), 2)
	var thing := loaded.materialize("thing")
	assert_eq(thing.name, "thing")
	assert_eq(thing.vertices.size(), 3)
	assert_eq(thing.edges.size(), 1)
	assert_eq(thing.faces.size(), 1)
	assert_true(loaded.has("props/chair"))


func test_open_missing_file_returns_empty_store() -> void:
	var loaded := AssetStoreIO.open(ROOT + "/nope.svgartdb")
	assert_not_null(loaded)
	assert_eq(loaded.size(), 0)


func test_open_corrupt_file_returns_null() -> void:
	var path := ROOT + "/corrupt.svgartdb"
	_write(path, "not valid json {{{")
	assert_null(AssetStoreIO.open(path))
