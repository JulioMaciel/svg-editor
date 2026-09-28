extends "res://tests/framework/test_case.gd"
## ShapeThumbnail: one shape unit's art + bbox for the Layers panel grid view, and its signature-keyed
## cache (rebuild only when the unit's own geometry or paint changed).


func _rect(doc: AssetDocument, x0: float, y0: float, x1: float, y1: float) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return doc.faces.add(ids, layer, Color.RED)


func test_a_square_builds_art_and_its_bbox() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 2, 2, 6, 4)
	var thumb := ShapeThumbnail.build(doc, [fid], CompoundStroke.plan(doc))
	var art: FlatArt = thumb["art"]
	assert_false(art.is_empty())
	assert_eq(thumb["bbox"], Rect2(2, 2, 4, 2))


func test_a_compound_draws_every_part() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 5, 10)
	var b := _rect(doc, 5, 0, 10, 10)
	doc.faces.get_face(b).part_of = a
	var thumb := ShapeThumbnail.build(doc, [a, b], CompoundStroke.plan(doc))
	assert_size((thumb["art"] as FlatArt).rings, 2)
	assert_eq(thumb["bbox"], Rect2(0, 0, 10, 10))


## Members come back in their layer's paint order, whatever order the unit lists them in.
func test_paint_order_follows_the_layer() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 5, 10)
	var b := _rect(doc, 5, 0, 10, 10)
	assert_eq(ShapeThumbnail.paint_order(doc, [b, a]), [a, b])


## A hidden shape still has a thumbnail -- the tile dims it itself.
func test_a_hidden_shape_still_builds() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	doc.faces.set_hidden(fid, true)
	assert_false((ShapeThumbnail.build(doc, [fid], CompoundStroke.plan(doc))["art"] as FlatArt).is_empty())


func test_signature_is_stable_until_geometry_or_paint_changes() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var sig := ShapeThumbnail.signature(doc, [fid])
	assert_eq(ShapeThumbnail.signature(doc, [fid]), sig)
	var vid := int(doc.faces.get_face(fid).loop[0])
	doc.vertices.set_pos(vid, Vector2(-1, 0))
	var moved := ShapeThumbnail.signature(doc, [fid])
	assert_ne(moved, sig)
	doc.faces.set_fill(fid, Color.GREEN)
	var repainted := ShapeThumbnail.signature(doc, [fid])
	assert_ne(repainted, moved)
	doc.faces.set_stroke(fid, 0.5, Color.BLACK, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	assert_ne(ShapeThumbnail.signature(doc, [fid]), repainted)


## A name or visibility change is not art -- the signature ignores it.
func test_signature_ignores_name_and_hidden() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var sig := ShapeThumbnail.signature(doc, [fid])
	doc.faces.get_face(fid).name = "Head"
	doc.faces.set_hidden(fid, true)
	assert_eq(ShapeThumbnail.signature(doc, [fid]), sig)


func test_cache_reuses_an_unchanged_unit_and_rebuilds_a_changed_one() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var cache := ShapeThumbnail.Cache.new()
	var memo: Dictionary = {}
	var first := cache.fetch(doc, fid, [fid], memo)
	assert_eq(cache.builds, 1)
	assert_true(memo.has("plan"))
	var memo2: Dictionary = {}
	assert_true(is_same(cache.fetch(doc, fid, [fid], memo2), first))
	assert_eq(cache.builds, 1)
	assert_false(memo2.has("plan"))  # an all-hit pass never computes the stroke plan
	doc.faces.set_fill(fid, Color.GREEN)
	cache.fetch(doc, fid, [fid], {})
	assert_eq(cache.builds, 2)


## Face ids restart from 1 in every document: a different document must never read another's entry.
func test_cache_forgets_everything_on_a_different_document() -> void:
	var cache := ShapeThumbnail.Cache.new()
	var doc_a := AssetDocument.new()
	var fid_a := _rect(doc_a, 0, 0, 4, 4)
	cache.fetch(doc_a, fid_a, [fid_a], {})
	var doc_b := AssetDocument.new()
	var fid_b := _rect(doc_b, 0, 0, 4, 4)
	assert_eq(fid_a, fid_b)
	cache.fetch(doc_b, fid_b, [fid_b], {})
	assert_eq(cache.builds, 2)
	assert_eq(cache.size(), 1)


func test_prune_drops_entries_of_deleted_faces() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 4, 4)
	var b := _rect(doc, 10, 0, 14, 4)
	var cache := ShapeThumbnail.Cache.new()
	cache.fetch(doc, a, [a], {})
	cache.fetch(doc, b, [b], {})
	doc.faces.remove(b)
	cache.prune(doc)
	assert_eq(cache.size(), 1)
