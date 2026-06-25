extends "res://tests/framework/temp_dir_test_case.gd"
## DocumentIO: .svgart save -> open round-trip preserves topology; missing file returns null.


func test_save_open_round_trip() -> void:
	var doc := AssetDocument.new()
	doc.name = "thing"
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(3, 0))
	var v3 := doc.vertices.add(Vector2i(3, 3))
	TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 2)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	var path := ROOT + "/thing.svgart"
	assert_eq(DocumentIO.save(doc, path), OK)
	assert_true(FileAccess.file_exists(path))
	var doc2 := DocumentIO.open(path)
	assert_not_null(doc2)
	assert_eq(doc2.name, "thing")
	assert_eq(doc2.vertices.size(), 3)
	assert_eq(doc2.edges.size(), 1)
	assert_eq(doc2.faces.size(), 1)


func test_open_missing_returns_null() -> void:
	assert_null(DocumentIO.open(ROOT + "/nope.svgart"))
