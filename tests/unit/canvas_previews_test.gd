extends "res://tests/framework/test_case.gd"
## CanvasPreviews: the tool-preview ghost state and its `changed` signal.

var _emits := 0


func _count() -> void:
	_emits += 1


func _fresh() -> CanvasPreviews:
	_emits = 0
	var p := CanvasPreviews.new()
	p.changed.connect(_count)
	return p


func test_set_insert_emits_once_for_the_same_point() -> void:
	var p := _fresh()
	p.set_insert(Vector2(2.0, 3.0))
	p.set_insert(Vector2(2.0, 3.0))
	assert_true(p.has_insert())
	assert_eq(_emits, 1)
	p.set_insert(Vector2(2.5, 3.0))
	assert_eq(_emits, 2)


func test_clear_is_silent_when_nothing_is_shown() -> void:
	var p := _fresh()
	p.clear_shape()
	p.clear_fill()
	p.clear_insert()
	p.clear_line()
	p.clear_crop()
	p.clear_dup_scale()
	assert_eq(_emits, 0)


func test_shape_preview_set_and_clear() -> void:
	var p := _fresh()
	var corners: Array[Vector2i] = [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 2)]
	p.set_shape(corners)
	p.set_shape(corners)
	assert_true(p.has_shape())
	assert_eq(_emits, 1)
	p.clear_shape()
	assert_false(p.has_shape())
	assert_true(p.shape_corners.is_empty())
	assert_eq(_emits, 2)


func test_dup_scale_and_line_always_emit() -> void:
	var p := _fresh()
	var faces: Array[PackedVector2Array] = []
	var edges: Array[PackedVector2Array] = []
	p.set_dup_scale(faces, edges, ScaleOps.ScaleMode.INSET)
	p.set_dup_scale(faces, edges, ScaleOps.ScaleMode.INSET)
	p.set_line(PackedVector2Array([Vector2.ZERO, Vector2.ONE]), 2.0, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	assert_true(p.has_dup_scale())
	assert_true(p.has_line())
	assert_eq(p.dup_mode, ScaleOps.ScaleMode.INSET)
	assert_eq(_emits, 3)


func test_crop_preview_round_trip() -> void:
	var p := _fresh()
	p.set_crop(Rect2(1.0, 1.0, 4.0, 4.0))
	assert_true(p.has_crop())
	assert_eq(p.crop_rect, Rect2(1.0, 1.0, 4.0, 4.0))
	p.clear_crop()
	assert_false(p.has_crop())
