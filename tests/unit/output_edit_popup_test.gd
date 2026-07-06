extends "res://tests/framework/node_test_case.gd"
## OutputEditPopup: edit() seeds the name field + one row per Layer; Esc cancels; Save commits the
## (possibly edited) name/layers. (Actual popup rendering/input routing is exercised by running the
## EXE, same note as color_edit_popup_test.gd.)


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


func _canvases() -> Array[DocumentCanvas]:
	return [DocumentCanvas.new(0, "base"), DocumentCanvas.new(1, "sword")]


func test_edit_seeds_one_row_per_layer() -> void:
	var p := OutputEditPopup.new()
	_mount(p)
	var o := ExportOutput.new()
	o.output_name = "combo"
	var l1 := ExportOutput.Layer.new()
	l1.canvas_id = 0
	var l2 := ExportOutput.Layer.new()
	l2.canvas_id = 1
	l2.transform = CanvasTransform.Kind.FLIP_H
	o.layers = [l1, l2]
	p.edit(o, _canvases())
	assert_eq(p._name.text, "combo")
	assert_eq(p._row_data.size(), 2)
	assert_eq(int(p._row_data[1]["transform"]), CanvasTransform.Kind.FLIP_H)


func test_esc_cancels_without_committing() -> void:
	var p := OutputEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.committed.connect(func(_n: String, _l: Array[ExportOutput.Layer]) -> void: committed[0] = true)
	p.cancelled.connect(func() -> void: cancelled[0] = true)
	var o := ExportOutput.new()
	o.output_name = "combo"
	var l1 := ExportOutput.Layer.new()
	l1.canvas_id = 0
	o.layers = [l1]
	p.edit(o, _canvases())
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(cancelled[0])
	assert_false(committed[0])


func test_save_commits_current_name_and_layers() -> void:
	var p := OutputEditPopup.new()
	_mount(p)
	# Boxed in single-element Arrays: GDScript lambdas capture outer locals by value, so plain
	# reassignment inside the closure wouldn't propagate back out — mutating a captured Array's
	# contents does (same pattern color_edit_popup_test.gd uses for its `committed`/`cancelled` flags).
	var got_name := [""]
	var got_layers: Array = [[]]
	p.committed.connect(func(n: String, l: Array[ExportOutput.Layer]) -> void:
		got_name[0] = n
		got_layers[0] = l)
	var o := ExportOutput.new()
	o.output_name = "combo"
	var l1 := ExportOutput.Layer.new()
	l1.canvas_id = 0
	o.layers = [l1]
	p.edit(o, _canvases())
	p._name.text = "combo_renamed"
	p._on_save()
	assert_eq(got_name[0], "combo_renamed")
	assert_eq(got_layers[0].size(), 1)
	assert_eq(got_layers[0][0].canvas_id, 0)
