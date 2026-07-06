class_name CanvasesPanel
extends VBoxContainer
## Canvases dock: lists a document's DocumentCanvas "parts"/variants (e.g. a creature's facings, a
## furniture orientation, an equip part) as custom-drawn rows on the shared PanelRow idiom (hover/
## active painting, hover-only trash, double-click inline rename) plus a full-width "Add Canvas"
## row beneath the list. Pure view — it emits intent signals and the shell mutates the document,
## then calls refresh(). Modeled directly on LayersPanel/FileSystemPanel's row-list shape.

signal add_requested
signal delete_requested(id: int)
signal select_requested(id: int)
signal rename_requested(id: int, new_name: String)

var _list := VBoxContainer.new()
var _active_id := -1


func _ready() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	scroll.add_child(_list)

	var add_btn := Button.new()
	add_btn.text = "+  Add Canvas"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	add_child(add_btn)


## Rebuilds the list from `doc`, highlighting `active_id`.
func refresh(doc: AssetDocument, active_id: int) -> void:
	_active_id = active_id
	for child in _list.get_children():
		child.queue_free()
	for c in doc.canvases:
		_list.add_child(_make_row(c))


func _make_row(c: DocumentCanvas) -> _Row:
	var row := _Row.new()
	row.setup(c.id, c.name if not c.name.is_empty() else "Canvas %d" % (c.id + 1), c.id == _active_id)
	row.pressed.connect(func() -> void: select_requested.emit(c.id))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(c.id, t))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(c.id))
	return row


## One canvas row: a simple frame glyph + name on top of the shared PanelRow idiom.
class _Row extends PanelRow:
	signal pressed

	var canvas_id := -1


	func setup(id: int, canvas_name: String, active: bool) -> void:
		canvas_id = id
		_name = canvas_name
		_is_active = active


	func _draw_content(mid_y: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var r := 6.0
		draw_rect(Rect2(8.0 - r * 0.9, mid_y - r * 0.7, r * 1.8, r * 1.4), col, false, 1.2)


	func _on_row_pressed() -> void:
		pressed.emit()
