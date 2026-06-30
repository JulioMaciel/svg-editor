class_name BordersPanel
extends VBoxContainer
## Named border-style list (see CLAUDE.md "Border styles" / mirrors ui/texture_panel.gd). A row
## click sets the active style — used for new shapes (AddShapeTool) and "apply to selection" — its
## ✎ opens the style editor (ColorEditPopup.edit_border), its ✕ deletes it. "New style…" creates a
## blank draft and loads it for editing. Each row shows a small line preview at the style's actual
## color/width rather than a flat swatch.
##
## Collapsible like an accordion section, starting collapsed: only the header is visible until
## clicked, so it doesn't compete with LayersPanel for vertical space in the docked column. Expanded,
## the list isn't wrapped in a ScrollContainer — it sizes to its full content height (no scrollbar).

signal style_selected(id: int)
signal style_edit_requested(id: int)
signal style_delete_requested(id: int)
signal style_rename_requested(id: int, new_name: String)
signal new_style_requested

var _list := VBoxContainer.new()
var _header_btn := Button.new()
var _new_btn := Button.new()
var _active_id := -1
var _collapsed := true
var _rows_by_id: Dictionary[int, _Row] = {}


func _ready() -> void:
	add_child(ThemeProvider.make_divider())

	_header_btn.flat = true
	_header_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header_btn.focus_mode = Control.FOCUS_NONE
	_header_btn.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_header_btn.add_theme_font_size_override("font_size", 15)
	_header_btn.pressed.connect(func() -> void: _set_collapsed(not _collapsed))
	add_child(_header_btn)

	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_list)

	_new_btn.text = "New style…"
	_new_btn.focus_mode = Control.FOCUS_NONE
	_new_btn.pressed.connect(func() -> void: new_style_requested.emit())
	add_child(_new_btn)

	_set_collapsed(true)


## Rebuilds the style list from `library` (call after any add/remove/edit).
func refresh(library: BorderStyleLibrary) -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows_by_id.clear()
	var none_row := _NoneRow.new()
	none_row.selected.connect(_on_row_selected)
	_list.add_child(none_row)
	for s in library.styles():
		var row := _Row.new(s)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(_on_row_delete)
		row.name_committed.connect(_on_row_renamed)
		_list.add_child(row)
		_rows_by_id[s.id] = row
	_apply_active_highlight()
	_update_header_text()


## Highlights `id` as the active style (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()
	_update_header_text()


func _set_collapsed(collapsed: bool) -> void:
	_collapsed = collapsed
	_list.visible = not collapsed
	_new_btn.visible = not collapsed
	_update_header_text()


func _update_header_text() -> void:
	var arrow := "▸" if _collapsed else "▾"
	var active_name := "None"
	if _active_id != -1:
		var row: _Row = _rows_by_id.get(_active_id)
		if row != null:
			active_name = row.style_name()
	_header_btn.text = "%s Borders — %s" % [arrow, active_name]


func _on_row_selected(id: int) -> void:
	style_selected.emit(id)


func _on_row_edit(id: int) -> void:
	style_edit_requested.emit(id)


func _on_row_delete(id: int) -> void:
	style_delete_requested.emit(id)


func _on_row_renamed(id: int, new_name: String) -> void:
	style_rename_requested.emit(id, new_name)


func _apply_active_highlight() -> void:
	for child in _list.get_children():
		var sid := int(child.get("style_id"))
		child.modulate = ThemeProvider.COLOR_ACCENT if sid == _active_id else Color.WHITE


## Permanent first row representing "no border" (style id -1). No edit/delete buttons.
class _NoneRow extends HBoxContainer:
	signal selected(id: int)
	var style_id: int = -1

	func _init() -> void:
		var prev := _Preview.new()
		prev.color = Color(1.0, 1.0, 1.0, 0.15)
		prev.width = 1
		add_child(prev)
		var lbl := Label.new()
		lbl.text = "None"
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(lbl)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not event.double_click:
				selected.emit(-1)


## A small horizontal line drawn at the style's own color/width, so the row preview matches what
## painting with it will actually look like on canvas.
class _Preview extends Control:
	var color := Color.WHITE
	var width := 2
	var roughness := 0.0
	var bowing := 0.0
	var sketch_passes := 1
	var seed_id := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(48, 24)

	func _draw() -> void:
		var y := size.y * 0.5
		if roughness <= 0.0 and bowing <= 0.0:
			draw_line(Vector2(4, y), Vector2(size.x - 4, y), color, float(width))
			return
		var base := PackedVector2Array([Vector2(4, y), Vector2(size.x - 4, y)])
		for pts in SketchStroke.passes(base, roughness, bowing, sketch_passes, seed_id):
			draw_polyline(pts, color, float(width))


## One style row: a line preview, its name, an edit button, and a delete button. Owns its own click
## handling (rather than relying on container input bubbling) — mirrors TexturePanel._Row.
## Double-clicking the name swaps it for a LineEdit (same inline-rename idiom as LayersPanel._Row).
class _Row extends HBoxContainer:
	signal selected(id: int)
	signal edit_pressed(id: int)
	signal delete_pressed(id: int)
	signal name_committed(id: int, new_name: String)
	var style_id: int = -1
	var _preview := _Preview.new()
	var _label := Label.new()
	var _edit := LineEdit.new()
	var _renaming := false
	var _rename_cancelled := false

	func _init(s: BorderStyle) -> void:
		style_id = s.id
		_preview.color = s.color
		_preview.width = s.width
		_preview.roughness = s.roughness
		_preview.bowing = s.bowing
		_preview.sketch_passes = s.sketch_passes
		_preview.seed_id = s.id
		add_child(_preview)
		_label.text = s.name
		_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_label)
		_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_edit.visible = false
		_edit.text_submitted.connect(_on_rename_submitted)
		_edit.focus_exited.connect(_on_rename_blur)
		_edit.gui_input.connect(_on_rename_input)
		add_child(_edit)
		var edit_btn := Button.new()
		edit_btn.text = "✎"
		edit_btn.focus_mode = Control.FOCUS_NONE
		edit_btn.pressed.connect(func() -> void: edit_pressed.emit(style_id))
		add_child(edit_btn)
		var del := Button.new()
		del.text = "✕"
		del.focus_mode = Control.FOCUS_NONE
		del.pressed.connect(func() -> void: delete_pressed.emit(style_id))
		add_child(del)

	func style_name() -> String:
		return _label.text

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if event.double_click:
				_begin_rename()
				return
			selected.emit(style_id)

	func _begin_rename() -> void:
		if _renaming:
			return
		_renaming = true
		_rename_cancelled = false
		_edit.text = _label.text
		_label.visible = false
		_edit.visible = true
		_edit.grab_focus()
		_edit.select_all()

	func _on_rename_input(event: InputEvent) -> void:
		if event is InputEventKey:
			var k := event as InputEventKey
			if k.pressed and k.keycode == KEY_ESCAPE:
				_rename_cancelled = true
				_edit.release_focus()

	func _on_rename_submitted(t: String) -> void:
		_end_rename(t, false)

	func _on_rename_blur() -> void:
		_end_rename(_edit.text, _rename_cancelled)

	func _end_rename(t: String, cancelled: bool) -> void:
		if not _renaming:
			return
		_renaming = false
		_edit.visible = false
		_label.visible = true
		if not cancelled:
			var trimmed := t.strip_edges()
			if not trimmed.is_empty() and trimmed != _label.text:
				_label.text = trimmed
				name_committed.emit(style_id, trimmed)
