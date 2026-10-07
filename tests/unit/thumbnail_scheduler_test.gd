extends "res://tests/framework/node_test_case.gd"
## ThumbnailScheduler: the Layers panel's progressive thumbnail builder -- budgeted per frame, on-screen
## items first, reads the document when it builds, drops units that are gone.


func _rect(doc: AssetDocument, x0: float, y0: float, x1: float, y1: float) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _scheduler(area: Rect2) -> ThumbnailScheduler:
	var cache := ShapeThumbnail.Cache.new()
	var sch := ThumbnailScheduler.new()
	sch.setup(cache, func() -> Rect2: return area)
	_mount(sch)
	return sch


func test_flush_builds_everything_queued_and_reports_each() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 4, 4)
	var b := _rect(doc, 10, 0, 14, 4)
	var sch := _scheduler(Rect2())
	var got: Array[int] = []
	sch.built.connect(func(kind: String, id: int, thumb: Dictionary) -> void:
		assert_eq(kind, "shape")
		assert_false((thumb["art"] as FlatArt).is_empty())
		got.append(id))
	sch.request_shape(doc, a, [a], null)
	sch.request_shape(doc, b, [b], null)
	assert_eq(sch.pending(), 2)
	sch.flush()
	assert_eq(sch.pending(), 0)
	assert_eq(got, [a, b])


## A zero budget still builds one unit per frame -- the one whose item is on screen first.
func test_on_screen_items_build_first() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 4, 4)
	var b := _rect(doc, 10, 0, 14, 4)
	var sch := _scheduler(Rect2(0, 0, 100, 100))
	var off := Control.new()
	var on := Control.new()
	_mount(off)
	_mount(on)
	off.position = Vector2(500, 500)
	off.size = Vector2(10, 10)
	on.position = Vector2(10, 10)
	on.size = Vector2(10, 10)
	var got: Array[int] = []
	sch.built.connect(func(_kind: String, id: int, _thumb: Dictionary) -> void: got.append(id))
	sch.request_shape(doc, a, [a], off)
	sch.request_shape(doc, b, [b], on)
	sch._run(0)
	assert_eq(got, [b])
	sch._run(0)
	assert_eq(got, [b, a])


## A unit is built as the document is WHEN it is built, and one that is gone by then is dropped.
func test_a_deleted_unit_is_dropped_and_a_line_builds() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 4, 4)
	var v1 := doc.vertices.add(Vector2(0, 8))
	var v2 := doc.vertices.add(Vector2(6, 8))
	doc.edges.add(v1, v2, doc.layers.order()[0])
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), doc.layers.order()[0])
	doc.lines.set_outline(lid, 1.0, Color.BLUE, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	var sch := _scheduler(Rect2())
	var got: Array[String] = []
	sch.built.connect(func(kind: String, id: int, _thumb: Dictionary) -> void: got.append("%s%d" % [kind, id]))
	sch.request_shape(doc, a, [a], null)
	sch.request_line(doc, lid, null)
	doc.faces.remove(a)
	sch.flush()
	assert_eq(got, ["line%d" % lid])


func test_cancel_all_forgets_the_queue_and_stops_processing() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 4, 4)
	var sch := _scheduler(Rect2())
	sch.request_shape(doc, a, [a], null)
	assert_true(sch.is_processing())
	sch.cancel_all()
	assert_eq(sch.pending(), 0)
	assert_false(sch.is_processing())


## A freed item is simply "not on screen" -- never dereferenced.
func test_a_freed_item_is_harmless() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 4, 4)
	var sch := _scheduler(Rect2(0, 0, 100, 100))
	var item := Control.new()
	sch.request_shape(doc, a, [a], item)
	item.free()
	sch.flush()
	assert_eq(sch.pending(), 0)
