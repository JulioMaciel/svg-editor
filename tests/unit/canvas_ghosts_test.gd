extends "res://tests/framework/test_case.gd"
## CanvasGhosts: the shape-replacement ghost channel's state and its two repaint signals.

var _art := 0
var _overlay := 0


func _art_changed() -> void:
	_art += 1


func _overlay_changed() -> void:
	_overlay += 1


func _fresh() -> CanvasGhosts:
	_art = 0
	_overlay = 0
	var g := CanvasGhosts.new()
	g.art_changed.connect(_art_changed)
	g.overlay_changed.connect(_overlay_changed)
	return g


func _ring() -> Array[PackedVector2Array]:
	var rings: Array[PackedVector2Array] = [PackedVector2Array([Vector2.ZERO, Vector2(1, 0), Vector2(1, 1)])]
	return rings


func test_set_shape_arms_hides_and_repaints_the_art() -> void:
	var g := _fresh()
	g.set_shape(_ring(), PackedColorArray([Color.RED]), PackedInt32Array([4, 5]))
	assert_true(g.is_armed())
	assert_true(g.hidden.has(4) and g.hidden.has(5))
	assert_false(g.in_place)
	assert_eq(_art, 1)


func test_clear_disarms_once() -> void:
	var g := _fresh()
	g.clear()
	assert_eq(_art, 0)  # nothing armed: silent
	g.set_shape(_ring(), PackedColorArray([Color.RED]), PackedInt32Array([4]))
	g.clear()
	assert_false(g.is_armed())
	assert_true(g.hidden.is_empty())
	assert_true(g.ring_pts.is_empty())
	assert_eq(_art, 2)


func test_axis_repaints_only_the_overlay() -> void:
	var g := _fresh()
	g.set_axis(Vector2(1, 2), Vector2(3, 4))
	assert_eq(g.axis(), PackedVector2Array([Vector2(1, 2), Vector2(3, 4)]))
	assert_eq(_overlay, 1)
	assert_eq(_art, 0)


func test_layer_outline_ghost_fills_layer_back_slot() -> void:
	var g := _fresh()
	var tris: Array[PackedInt32Array] = [PackedInt32Array([0, 1, 2])]
	g.set_layer_outline(3, _ring(), PackedColorArray([Color.RED]), tris, PackedInt32Array([7]))
	assert_true(g.in_place)
	assert_eq(g.layer_back.get(3), PackedInt32Array([0]))
	assert_true(g.hidden.has(7))


func test_outline_selection_ghost_anchors_behind_a_face() -> void:
	var g := _fresh()
	var tris: Array[PackedInt32Array] = [PackedInt32Array([0, 1, 2])]
	g.set_outline_selection(9, 2, _ring(), PackedColorArray([Color.RED]), tris)
	assert_eq(g.behind_fid, 9)
	assert_eq(g.behind_rings, PackedInt32Array([0]))
	assert_true(g.layer_back.is_empty())


func test_reset_is_silent_and_empties_everything() -> void:
	var g := _fresh()
	g.set_shape(_ring(), PackedColorArray([Color.RED]), PackedInt32Array([4]))
	var before := _art
	g.reset()
	assert_false(g.armed)
	assert_eq(_art, before)
