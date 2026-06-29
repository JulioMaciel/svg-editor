class_name BordersPanel
extends VBoxContainer
## Named border-style list (see CLAUDE.md "Border styles" / mirrors ui/texture_panel.gd). A row
## click sets the active style — used for new shapes (AddShapeTool) and "apply to selection" — its
## ✎ opens the style editor (ColorEditPopup.edit_border), its ✕ deletes it. "New style…" creates a
## blank draft and loads it for editing. Each row shows a small line preview at the style's actual
## color/width rather than a flat swatch.

signal style_selected(id: int)
signal style_edit_requested(id: int)
signal style_delete_requested(id: int)
signal new_style_requested

var _list := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _active_id := -1
var _rows_by_id: Dictionary[int, _Row] = {}


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Borders"))
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	add_child(_scroll)

	var new_btn := Button.new()
	new_btn.text = "New style…"
	new_btn.focus_mode = Control.FOCUS_NONE
	new_btn.pressed.connect(func() -> void: new_style_requested.emit())
	add_child(new_btn)


## Rebuilds the style list from `library` (call after any add/remove/edit).
func refresh(library: BorderStyleLibrary) -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows_by_id.clear()
	for s in library.styles():
		var row := _Row.new(s)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(_on_row_delete)
		_list.add_child(row)
		_rows_by_id[s.id] = row
	_apply_active_highlight()


## Highlights `id` as the active style (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()


func _on_row_selected(id: int) -> void:
	style_selected.emit(id)


func _on_row_edit(id: int) -> void:
	style_edit_requested.emit(id)


func _on_row_delete(id: int) -> void:
	style_delete_requested.emit(id)


func _apply_active_highlight() -> void:
	for row in _list.get_children():
		var r: _Row = row
		r.modulate = ThemeProvider.COLOR_ACCENT if r.style_id == _active_id else Color.WHITE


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
class _Row extends HBoxContainer:
	signal selected(id: int)
	signal edit_pressed(id: int)
	signal delete_pressed(id: int)
	var style_id: int = -1
	var _preview := _Preview.new()

	func _init(s: BorderStyle) -> void:
		style_id = s.id
		_preview.color = s.color
		_preview.width = s.width
		_preview.roughness = s.roughness
		_preview.bowing = s.bowing
		_preview.sketch_passes = s.sketch_passes
		_preview.seed_id = s.id
		add_child(_preview)
		var label := Label.new()
		label.text = s.name
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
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

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			selected.emit(style_id)
