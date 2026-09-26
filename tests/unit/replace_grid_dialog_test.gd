extends "res://tests/framework/node_test_case.gd"
## ReplaceGridDialog: only the explicit Replace button confirms; Cancel, Esc and a click outside all
## leave the grid copy alone.


func _dialog() -> ReplaceGridDialog:
	var d := ReplaceGridDialog.new()
	_mount(d)
	return d


func test_replace_emits_both_keys() -> void:
	var d := _dialog()
	var got: Array = []
	d.replace_confirmed.connect(func(svg_key: String, grid_key: String) -> void: got.append([svg_key, grid_key]))
	d.open("art/face", "art/face_grid")
	d._on_replace_pressed()
	assert_eq(got, [["art/face", "art/face_grid"]])


func test_cancel_and_dismissal_emit_nothing() -> void:
	var d := _dialog()
	var got: Array = []
	d.replace_confirmed.connect(func(svg_key: String, grid_key: String) -> void: got.append(svg_key))
	d.open("face", "face_grid")
	d._on_cancel_pressed()
	d.open("face", "face_grid")
	d.hide()  # a click outside
	assert_empty(got)


func test_the_message_warns_the_edits_are_lost() -> void:
	var text := ReplaceGridDialog.message("art/face", "art/face_grid")
	assert_true(text.contains("face_grid"))
	assert_true(text.contains("cannot be undone"))
