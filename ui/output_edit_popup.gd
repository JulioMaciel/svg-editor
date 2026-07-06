class_name OutputEditPopup
extends PopupPanel
## Small form editing one ExportOutput's name and ordered (canvas, transform) layer stack — Direct
## (1 layer, no transform), Transformed (1 layer, a CanvasTransform.Kind), or Composite (2+ layers,
## bottom -> top) are all just this one shape, see ExportOutput. Explicit Save/Cancel (not
## click-outside-commits like ColorEditPopup) since this edits several structural fields at once,
## not one live-previewed value; Esc also cancels.

signal committed(output_name: String, layers: Array[ExportOutput.Layer])
signal cancelled

const _TRANSFORM_LABELS: Array[String] = ["None", "Rotate 90°", "Rotate 180°", "Rotate 270°", "Flip H", "Flip V"]

var _name := LineEdit.new()
var _rows_box := VBoxContainer.new()
var _canvases: Array[DocumentCanvas] = []
var _row_data: Array[Dictionary] = []  # [{canvas_id:int, transform:int}], bottom -> top


func _ready() -> void:
	wrap_controls = false
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(360, 0)
	_name.placeholder_text = "Output name"
	box.add_child(_name)
	box.add_child(_rows_box)
	var add_row_btn := Button.new()
	add_row_btn.text = "+  Add Layer"
	add_row_btn.focus_mode = Control.FOCUS_NONE
	add_row_btn.pressed.connect(_on_add_row)
	box.add_child(add_row_btn)
	var footer := HBoxContainer.new()
	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.pressed.connect(_on_save)
	footer.add_child(save_btn)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.pressed.connect(_on_cancel)
	footer.add_child(cancel_btn)
	box.add_child(footer)
	add_child(box)
	window_input.connect(_on_window_input)


## Opens the editor seeded with `output`'s current name/layers, offering `canvases_in` as the
## canvas picker's choices, anchored at `at` (sentinel default centers, matching ColorEditPopup).
func edit(output: ExportOutput, canvases_in: Array[DocumentCanvas], at: Vector2 = Vector2(-1, -1)) -> void:
	_canvases = canvases_in
	_name.text = output.output_name
	_row_data.clear()
	for l in output.layers:
		_row_data.append({"canvas_id": l.canvas_id, "transform": l.transform})
	if _row_data.is_empty() and not _canvases.is_empty():
		_row_data.append({"canvas_id": _canvases[0].id, "transform": CanvasTransform.Kind.NONE})
	_rebuild_rows()
	_popup_sized(at)


func _rebuild_rows() -> void:
	for child in _rows_box.get_children():
		child.queue_free()
	for i in _row_data.size():
		_rows_box.add_child(_make_row(i))


func _make_row(idx: int) -> Control:
	var row := HBoxContainer.new()

	var canvas_opt := OptionButton.new()
	canvas_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in _canvases:
		canvas_opt.add_item(c.name if not c.name.is_empty() else "Canvas %d" % (c.id + 1), c.id)
	var sel_idx := 0
	for i in _canvases.size():
		if _canvases[i].id == int(_row_data[idx]["canvas_id"]):
			sel_idx = i
			break
	if not _canvases.is_empty():
		canvas_opt.select(sel_idx)
	canvas_opt.item_selected.connect(func(i: int) -> void: _row_data[idx]["canvas_id"] = canvas_opt.get_item_id(i))
	row.add_child(canvas_opt)

	var transform_opt := OptionButton.new()
	for i in _TRANSFORM_LABELS.size():
		transform_opt.add_item(_TRANSFORM_LABELS[i], i)
	transform_opt.select(int(_row_data[idx]["transform"]))
	transform_opt.item_selected.connect(func(i: int) -> void: _row_data[idx]["transform"] = i)
	row.add_child(transform_opt)

	var remove_btn := Button.new()
	remove_btn.text = "✕"
	remove_btn.focus_mode = Control.FOCUS_NONE
	remove_btn.disabled = _row_data.size() <= 1
	remove_btn.pressed.connect(func() -> void:
		if _row_data.size() > 1:
			_row_data.remove_at(idx)
			_rebuild_rows())
	row.add_child(remove_btn)
	return row


func _on_add_row() -> void:
	if _canvases.is_empty():
		return
	_row_data.append({"canvas_id": _canvases[0].id, "transform": CanvasTransform.Kind.NONE})
	_rebuild_rows()


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(400, 360)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		_on_cancel()


func _on_save() -> void:
	var layers: Array[ExportOutput.Layer] = []
	for rd: Dictionary in _row_data:
		var l := ExportOutput.Layer.new()
		l.canvas_id = int(rd["canvas_id"])
		l.transform = int(rd["transform"])
		layers.append(l)
	hide()
	committed.emit(_name.text.strip_edges(), layers)


func _on_cancel() -> void:
	hide()
	cancelled.emit()
