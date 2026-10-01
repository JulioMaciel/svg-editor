extends "res://tests/framework/node_test_case.gd"
## ReplaceGridDialog: only the explicit Replace button confirms; Cancel, Esc and a click outside all
## leave the grid twin alone.


func _dialog() -> ReplaceGridDialog:
	var d := ReplaceGridDialog.new()
	_mount(d)
	return d


func test_replace_emits_both_keys() -> void:
	var d := _dialog()
	var got: Array = []
	d.replace_confirmed.connect(func(svg_key: String, grid_key: String) -> void: got.append([svg_key, grid_key]))
	d.open("art/face_svg", "art/face")
	d._on_replace_pressed()
	assert_eq(got, [["art/face_svg", "art/face"]])


func test_cancel_and_dismissal_emit_nothing() -> void:
	var d := _dialog()
	var got: Array = []
	d.replace_confirmed.connect(func(svg_key: String, grid_key: String) -> void: got.append(svg_key))
	d.open("face_svg", "face")
	d._on_cancel_pressed()
	d.open("face_svg", "face")
	d.hide()  # a click outside
	assert_empty(got)


func test_the_message_warns_the_edits_are_lost() -> void:
	var text := ReplaceGridDialog.message("art/face_svg", "art/face")
	assert_true(text.contains("cannot be undone"))


## The twin shares its source's name, so the text tells them apart by kind -- and never shows the
## hidden suffix or a "_grid" the twin no longer carries.
func test_the_message_names_the_svg_and_the_grid_asset_by_their_shown_name() -> void:
	var text := ReplaceGridDialog.message("art/face_svg", "art/face")
	assert_true(text.contains("the SVG asset \"face\""))
	assert_true(text.contains("the grid asset \"face\""))
	assert_false(text.contains("_svg"))
	assert_false(text.contains("_grid"))
