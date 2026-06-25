class_name LayersPanel
extends VBoxContainer
## Named-layers dock: lists layers top-first with a visibility toggle, active-layer selection, and
## add / delete / move-up / move-down buttons + an inline rename field. Pure view — it emits intent
## signals and the shell mutates the document, then calls refresh().

signal add_requested
signal delete_requested(id: int)
signal select_requested(id: int)
signal visibility_set(id: int, visible: bool)
signal move_requested(id: int, delta: int)   # delta +1 = up in z-order, -1 = down
signal rename_requested(id: int, new_name: String)

var _list := VBoxContainer.new()
var _name_edit := LineEdit.new()
var _active_id := -1


func _ready() -> void:
	var lbl := Label.new()
	lbl.text = "Layers"
	add_child(lbl)

	var bar := HBoxContainer.new()
	add_child(bar)
	bar.add_child(_make_button("+", func() -> void: add_requested.emit()))
	bar.add_child(_make_button("Del", func() -> void: delete_requested.emit(_active_id)))
	bar.add_child(_make_button("▲", func() -> void: move_requested.emit(_active_id, 1)))
	bar.add_child(_make_button("▼", func() -> void: move_requested.emit(_active_id, -1)))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)

	_name_edit.placeholder_text = "rename active layer…"
	_name_edit.text_submitted.connect(func(t: String) -> void: rename_requested.emit(_active_id, t))
	add_child(_name_edit)


## Rebuilds the list from `doc`, highlighting `active_id`. Rows are top-first (top z at the top).
func refresh(doc: AssetDocument, active_id: int) -> void:
	_active_id = active_id
	for child in _list.get_children():
		child.queue_free()
	var order := doc.layers.order()
	order.reverse()  # show top layer first
	for layer_id in order:
		var l := doc.layers.get_layer(layer_id)
		if l == null:
			continue
		_list.add_child(_make_row(layer_id, l, layer_id == active_id))
	var active := doc.layers.get_layer(active_id)
	_name_edit.text = active.name if active != null else ""


func _make_row(layer_id: int, l: LayerData, is_active: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	var vis := CheckButton.new()
	vis.button_pressed = l.visible
	vis.focus_mode = Control.FOCUS_NONE
	vis.toggled.connect(func(on: bool) -> void: visibility_set.emit(layer_id, on))
	row.add_child(vis)
	var name_btn := Button.new()
	name_btn.text = ("● " if is_active else "   ") + l.name
	name_btn.flat = true
	name_btn.focus_mode = Control.FOCUS_NONE
	name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_btn.pressed.connect(func() -> void: select_requested.emit(layer_id))
	row.add_child(name_btn)
	return row


func _make_button(label: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b
