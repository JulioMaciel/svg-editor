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
	TopologyOps.connect_vertices(doc, v1, v2, 0)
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


func test_the_recycle_bin_round_trips_with_the_store() -> void:
	var store := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "chair"
	doc.vertices.add(Vector2i(2, 2))
	store.serialize("props/chair", doc)
	var id: int = (store.trash("props/chair", 1234)["binned"] as Array[int])[0]

	var path := ROOT + "/library.svgartdb"
	assert_eq(AssetStoreIO.save(store, path), OK)
	var loaded := AssetStoreIO.open(path)
	assert_eq(loaded.size(), 0)
	assert_eq(loaded.bin.size(), 1)
	assert_eq(loaded.bin.entry(id)["key"], "props/chair")
	assert_eq(loaded.bin.entry(id)["deleted_at"], 1234)
	assert_eq(loaded.restore(id), "props/chair")
	assert_eq(loaded.materialize("props/chair").vertices.size(), 1)


## A store written before the bin existed has no "recycle_bin" section: that is an empty bin.
func test_a_file_without_a_recycle_bin_section_opens_with_an_empty_bin() -> void:
	var path := ROOT + "/old.svgartdb"
	_write(path, JSON.stringify({"format_version": 1, "assets": {"a": {}}}))
	var loaded := AssetStoreIO.open(path)
	assert_eq(loaded.size(), 1)
	assert_eq(loaded.bin.size(), 0)
