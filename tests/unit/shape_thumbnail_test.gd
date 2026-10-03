extends "res://tests/framework/test_case.gd"
## ShapeThumbnail: one shape unit's art + bbox for the Layers panel grid view, and its signature-keyed
## cache (rebuild only when the unit's own geometry, paint or paint order changed; trusted passes skip
## the fingerprint).


func _rect(doc: AssetDocument, x0: float, y0: float, x1: float, y1: float) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _stroke(doc: AssetDocument, fid: int) -> void:
	doc.faces.set_stroke(fid, 0.5, Color.BLACK, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)


## A 10x10 square as two stroked halves of one compound.
func _split_square() -> Dictionary:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 5, 10)
	var b := _rect(doc, 5, 0, 10, 10)
	doc.faces.get_face(b).part_of = a
	_stroke(doc, a)
	_stroke(doc, b)
	return {"doc": doc, "a": a, "b": b}


func _bands(art: FlatArt) -> int:
	var n := 0
	for c in art.colors:
		if c == Color.BLACK:
			n += 1
	return n


func test_a_square_builds_art_and_its_bbox() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 2, 2, 6, 4)
	var thumb := ShapeThumbnail.build(doc, [fid])
	assert_false((thumb["art"] as FlatArt).is_empty())
	assert_eq(thumb["bbox"], Rect2(2, 2, 4, 2))


func test_a_compound_draws_every_part_with_one_shared_band() -> void:
	var s := _split_square()
	var thumb := ShapeThumbnail.build(s["doc"], [s["a"], s["b"]])
	var art: FlatArt = thumb["art"]
	assert_eq(_bands(art), 1)
	assert_eq(art.rings.size(), 3)  # two fills + one band


## A thumbnail shows the shape as it looks VISIBLE: a hidden compound keeps its one shared band
## (CompoundStroke.plan would leave hidden members out and stroke the cut line).
func test_a_hidden_compound_still_shares_one_band() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	doc.faces.set_hidden(s["a"], true)
	doc.faces.set_hidden(s["b"], true)
	assert_eq(_bands(ShapeThumbnail.build(doc, [s["a"], s["b"]])["art"]), 1)


## A 10x10 square and its Border (1 cell outward, painted right behind it): {"doc", "fid", "border"}.
func _bordered_square() -> Dictionary:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 10, 10)
	return {"doc": doc, "fid": fid, "border": TopologyOps.add_border(doc, fid)}


func _bounds_of(ring: PackedVector2Array) -> Rect2:
	var r := Rect2(ring[0], Vector2.ZERO)
	for p in ring:
		r = r.expand(p)
	return r


## A shape's Border is a member of its unit: it paints FIRST (behind the shape) and the bbox covers its rim.
func test_a_unit_with_its_border_paints_it_behind_and_covers_its_rim() -> void:
	var s := _bordered_square()
	var doc: AssetDocument = s["doc"]
	var members: Array[int] = [s["fid"], s["border"]]
	var thumb := ShapeThumbnail.build(doc, ShapeThumbnail.paint_order(doc, members, {}))
	var bbox: Rect2 = thumb["bbox"]
	assert_lt(absf(bbox.position.x + 1.0) + absf(bbox.position.y + 1.0), 0.01)
	assert_lt(absf(bbox.size.x - 12.0) + absf(bbox.size.y - 12.0), 0.01)
	var art: FlatArt = thumb["art"]
	assert_eq(art.rings.size(), 2)  # the Border's fill, then the shape's
	assert_gt(_bounds_of(art.rings[0]).size.x, _bounds_of(art.rings[1]).size.x)  # the bigger one went first


## The Border is its own ordinary face: it never fuses into its shape's compound stroke, even when its
## stroke is identical -- the compound's shared band stays one band and the Border keeps its own.
func test_a_border_never_joins_its_shapes_compound_stroke() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	var border := TopologyOps.add_border(doc, s["a"])
	_stroke(doc, border)  # the very stroke the compound has
	var members: Array[int] = [s["a"], s["b"], border]
	var art: FlatArt = ShapeThumbnail.build(doc, ShapeThumbnail.paint_order(doc, members, {}))["art"]
	assert_eq(_bands(art), 2)  # the compound's one shared band + the Border's own


## The Border is part of the unit's fingerprint: recolouring it is a different picture.
func test_signature_follows_the_border() -> void:
	var s := _bordered_square()
	var doc: AssetDocument = s["doc"]
	var members: Array[int] = [s["fid"], s["border"]]
	var ordered := ShapeThumbnail.paint_order(doc, members, {})
	var sig := ShapeThumbnail.signature(doc, ordered)
	assert_ne(ShapeThumbnail.signature(doc, [s["fid"]] as Array[int]), sig)
	doc.faces.set_fill(s["border"], Color.BLACK)
	assert_ne(ShapeThumbnail.signature(doc, ordered), sig)


## A shape that gains a Border is a new member list: the cache rebuilds it, and the picture grows.
func test_cache_rebuilds_a_unit_that_gains_a_border() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 10, 10)
	var cache := ShapeThumbnail.Cache.new()
	cache.begin_pass(true)
	var bare := cache.fetch(doc, fid, [fid] as Array[int], {})
	var members: Array[int] = [fid, TopologyOps.add_border(doc, fid)]
	cache.begin_pass(false)  # even a trusted pass re-checks a changed member list
	assert_false(bool(cache.lookup(doc, fid, members, {})["fresh"]))
	var grown := cache.fetch(doc, fid, members, {})
	assert_eq(cache.builds, 2)
	assert_gt((grown["bbox"] as Rect2).size.x, (bare["bbox"] as Rect2).size.x)


## Members come back in their layer's paint order, whatever order the unit lists them in.
func test_paint_order_follows_the_layer_and_memoizes_it() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 5, 10)
	var b := _rect(doc, 5, 0, 10, 10)
	var ranks: Dictionary = {}
	assert_eq(ShapeThumbnail.paint_order(doc, [b, a], ranks), [a, b])
	assert_eq(ranks.size(), 1)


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
	_stroke(doc, fid)
	var stroked := ShapeThumbnail.signature(doc, [fid])
	assert_ne(stroked, repainted)
	doc.curved_faces = not doc.curved_faces
	assert_ne(ShapeThumbnail.signature(doc, [fid]), stroked)


## A name or visibility change is not art -- the signature ignores it.
func test_signature_ignores_name_and_hidden() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var sig := ShapeThumbnail.signature(doc, [fid])
	doc.faces.get_face(fid).name = "Head"
	doc.faces.set_hidden(fid, true)
	assert_eq(ShapeThumbnail.signature(doc, [fid]), sig)


## Paint order is part of the key: the same members restacked are a different picture.
func test_signature_follows_paint_order() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	assert_ne(ShapeThumbnail.signature(doc, [s["a"], s["b"]]), ShapeThumbnail.signature(doc, [s["b"], s["a"]]))


func test_cache_reuses_an_unchanged_unit_and_rebuilds_a_changed_one() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var cache := ShapeThumbnail.Cache.new()
	cache.begin_pass(true)
	var first := cache.fetch(doc, fid, [fid], {})
	assert_eq(cache.builds, 1)
	cache.begin_pass(true)
	assert_true(is_same(cache.fetch(doc, fid, [fid], {}), first))
	assert_eq(cache.builds, 1)
	doc.faces.set_fill(fid, Color.GREEN)
	cache.begin_pass(true)
	cache.fetch(doc, fid, [fid], {})
	assert_eq(cache.builds, 2)


## Restacking a compound's parts rebuilds its thumbnail.
func test_cache_rebuilds_when_parts_are_restacked() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	var members: Array[int] = [s["a"], s["b"]]
	var cache := ShapeThumbnail.Cache.new()
	cache.begin_pass(true)
	cache.fetch(doc, s["a"], members, {})
	doc.faces.send_to_back(s["b"])
	cache.begin_pass(true)
	cache.fetch(doc, s["a"], members, {})
	assert_eq(cache.builds, 2)


## A trusted pass (a panel-local rebuild) skips the fingerprint of anything validated since the last
## validating pass; a validating pass fingerprints again.
func test_a_trusted_pass_skips_the_fingerprint() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var cache := ShapeThumbnail.Cache.new()
	cache.begin_pass(true)
	cache.fetch(doc, fid, [fid], {})
	assert_eq(cache.fingerprints, 1)
	cache.begin_pass(false)
	cache.fetch(doc, fid, [fid], {})
	assert_eq(cache.fingerprints, 1)
	cache.begin_pass(true)
	cache.fetch(doc, fid, [fid], {})
	assert_eq(cache.fingerprints, 2)


## Even a trusted pass re-checks a unit whose member list changed.
func test_a_trusted_pass_still_rechecks_changed_members() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	var cache := ShapeThumbnail.Cache.new()
	cache.begin_pass(true)
	cache.fetch(doc, s["a"], [s["a"]], {})
	cache.begin_pass(false)
	cache.fetch(doc, s["a"], [s["a"], s["b"]], {})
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


func test_prune_drops_entries_of_deleted_faces_and_clear_drops_all() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 4, 4)
	var b := _rect(doc, 10, 0, 14, 4)
	var cache := ShapeThumbnail.Cache.new()
	cache.fetch(doc, a, [a], {})
	cache.fetch(doc, b, [b], {})
	doc.faces.remove(b)
	cache.prune(doc)
	assert_eq(cache.size(), 1)
	cache.clear()
	assert_eq(cache.size(), 0)


## lookup never builds: a stale entry hands back its old art (to keep drawing) and says so.
func test_lookup_hands_back_stale_art_without_building() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var cache := ShapeThumbnail.Cache.new()
	assert_false(bool(cache.lookup(doc, fid, [fid], {})["fresh"]))
	assert_true((cache.lookup(doc, fid, [fid], {})["thumb"] as Dictionary).is_empty())
	var first := cache.build(doc, fid, [fid], {})
	doc.faces.set_fill(fid, Color.GREEN)
	cache.begin_pass(true)
	var hit := cache.lookup(doc, fid, [fid], {})
	assert_false(bool(hit["fresh"]))
	assert_true(is_same(hit["thumb"], first))
	assert_eq(cache.builds, 1)


## A thumbnail carries its coverage: dark art has a low mean luminance (it gets the light well).
func test_a_thumbnail_carries_its_coverage() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	doc.faces.set_fill(fid, Color.BLACK)
	var thumb := ShapeThumbnail.build(doc, [fid])
	assert_lt(float(thumb["lum"]), 0.01)
	assert_lt(absf(float(thumb["area"]) - 16.0), 1e-3)


func _line(doc: AssetDocument) -> int:
	var layer: int = doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(6, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	return lid


## Lines have their own table (their own id space), keyed by the open-path fingerprint + stroke.
func test_line_thumbnails_are_cached_and_rebuilt_on_change() -> void:
	var doc := AssetDocument.new()
	var lid := _line(doc)
	var cache := ShapeThumbnail.Cache.new()
	var thumb := cache.build_line(doc, lid)
	assert_false((thumb["art"] as FlatArt).is_empty())
	cache.begin_pass(true)
	assert_true(bool(cache.lookup_line(doc, lid)["fresh"]))
	doc.lines.set_stroke(lid, 2.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	cache.begin_pass(true)
	assert_false(bool(cache.lookup_line(doc, lid)["fresh"]))
	assert_true(is_same(cache.cached_line(lid), thumb))
