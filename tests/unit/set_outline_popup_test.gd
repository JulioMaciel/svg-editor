extends "res://tests/framework/node_test_case.gd"
## SetOutlinePopup: open() builds one row per library style; clicking a row emits style_chosen(id)
## and hides the popup; an empty library builds zero rows without crashing.


func _click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	return mb


func test_open_builds_one_row_per_style() -> void:
	var popup := SetOutlinePopup.new()
	_mount(popup)
	var lib := OutlineStyleLibrary.new()
	lib.add("Fence", Color.BLACK, 0.2)
	lib.add("Wall", Color.RED, 0.4)
	popup.open(lib, Vector2(50, 50))
	assert_eq(popup._list.get_child_count(), 2)


func test_open_with_empty_library_builds_zero_rows() -> void:
	var popup := SetOutlinePopup.new()
	_mount(popup)
	var lib := OutlineStyleLibrary.new()
	popup.open(lib, Vector2(50, 50))
	assert_eq(popup._list.get_child_count(), 0)


func test_row_click_emits_style_chosen_and_hides() -> void:
	var popup := SetOutlinePopup.new()
	_mount(popup)
	var lib := OutlineStyleLibrary.new()
	var id := lib.add("Fence", Color.BLACK, 0.2)
	popup.open(lib, Vector2(50, 50))
	var got: Array = []
	popup.style_chosen.connect(func(sid: int) -> void: got.append(sid))
	var row: OutlinePanel._Row = popup._list.get_child(0)
	row.size = Vector2(200.0, OutlinePanel._Row.STYLE_ROW_H)
	row._gui_input(_click(Vector2(50, 8)))
	assert_eq(got, [id])
	assert_false(popup.visible)


func test_reopen_rebuilds_rows_from_current_library() -> void:
	var popup := SetOutlinePopup.new()
	_mount(popup)
	var lib := OutlineStyleLibrary.new()
	lib.add("Fence", Color.BLACK, 0.2)
	popup.open(lib, Vector2(50, 50))
	assert_eq(popup._list.get_child_count(), 1)
	lib.add("Wall", Color.RED, 0.4)
	popup.open(lib, Vector2(50, 50))
	# the second open()'s own queue_free() of the stale first-open row is deferred -- awaiting AFTER
	# this call (not between the two opens) is what actually lets it finish before we count.
	await _await_frames(1)
	assert_eq(popup._list.get_child_count(), 2)
