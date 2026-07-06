class_name OutputsPanel
extends VBoxContainer
## Outputs dock: lists a document's ExportOutput export targets (Direct/Transformed/Composite —
## see ExportOutput) as rows on the shared PanelRow idiom. A row click opens the full editor
## (OutputEditPopup) for that output's canvas/transform stack; double-click renames just the
## output name; hover-trash deletes. Footer holds "+ Add Output" and "Export All" (writes every
## configured Output's .svg in one action). Pure view — emits intent signals, the shell mutates
## the document, then calls refresh().

signal add_requested
signal delete_requested(id: int)
signal rename_requested(id: int, new_name: String)
signal edit_requested(id: int)
signal export_all_requested

var _list := VBoxContainer.new()


func _ready() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	scroll.add_child(_list)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 2)
	var add_btn := Button.new()
	add_btn.text = "+  Add Output"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	footer.add_child(add_btn)
	var export_btn := Button.new()
	export_btn.text = "Export All"
	export_btn.focus_mode = Control.FOCUS_NONE
	export_btn.pressed.connect(func() -> void: export_all_requested.emit())
	footer.add_child(export_btn)
	add_child(footer)


## Rebuilds the list from `doc`.
func refresh(doc: AssetDocument) -> void:
	for child in _list.get_children():
		child.queue_free()
	for o in doc.outputs:
		_list.add_child(_make_row(o))


func _make_row(o: ExportOutput) -> _Row:
	var row := _Row.new()
	row.setup(o.id, o.output_name if not o.output_name.is_empty() else "Output %d" % (o.id + 1))
	row.pressed.connect(func() -> void: edit_requested.emit(o.id))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(o.id, t))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(o.id))
	return row


## One output row: name-only on top of the shared PanelRow idiom (hover/active painting, hover-only
## trash, double-click inline rename). A plain click opens the full layer-stack editor.
class _Row extends PanelRow:
	signal pressed

	var output_id := -1


	func setup(id: int, output_name: String) -> void:
		output_id = id
		_name = output_name


	func _on_row_pressed() -> void:
		pressed.emit()
