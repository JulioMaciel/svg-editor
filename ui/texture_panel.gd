class_name TexturePanel
extends VBoxContainer
## Minimal texture-recipe picker: select a recipe to paint with (the shell writes its marker color
## into ToolContext.color, the same path PaintTool already uses for a flat color — see CLAUDE.md
## "Texturized colors"), plus a bare-bones "add a recipe" row so there's something paintable before
## the node-graph editor (a later phase) exists. A newly-added recipe's pattern graph is seeded by
## the shell, not here — this panel only collects name/marker-color/tiling and lists/deletes.

signal recipe_selected(id: int)
signal recipe_add_requested(name: String, marker_color: Color, tiling: float)
signal recipe_delete_requested(id: int)

var _list := VBoxContainer.new()
var _name_edit := LineEdit.new()
var _color_btn := ColorPickerButton.new()
var _tiling_spin := SpinBox.new()
var _active_id := -1


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Textures"))
	add_child(_list)

	var add_row := HBoxContainer.new()
	_name_edit.placeholder_text = "Name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_row.add_child(_name_edit)
	_color_btn.custom_minimum_size = Vector2(28, 0)
	_color_btn.color = Color.WHITE
	add_row.add_child(_color_btn)
	_tiling_spin.min_value = 1
	_tiling_spin.max_value = 512
	_tiling_spin.value = 32
	add_row.add_child(_tiling_spin)
	var add_btn := Button.new()
	add_btn.text = "+"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.pressed.connect(_on_add_pressed)
	add_row.add_child(add_btn)
	add_child(add_row)


## Rebuilds the recipe list from `library` (call after any add/remove/external change).
func refresh(library: TextureLibrary) -> void:
	for c in _list.get_children():
		c.queue_free()
	for r in library.recipes():
		var row := _Row.new(r)
		row.selected.connect(_on_row_selected)
		row.delete_pressed.connect(_on_row_delete)
		_list.add_child(row)
	_apply_active_highlight()


## Highlights `id` as the active paint-with recipe (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()


func _on_row_selected(id: int) -> void:
	recipe_selected.emit(id)


func _on_row_delete(id: int) -> void:
	recipe_delete_requested.emit(id)


func _on_add_pressed() -> void:
	var n := _name_edit.text.strip_edges()
	if n.is_empty():
		return
	recipe_add_requested.emit(n, _color_btn.color, float(_tiling_spin.value))
	_name_edit.text = ""


func _apply_active_highlight() -> void:
	for row in _list.get_children():
		var r: _Row = row
		r.modulate = ThemeProvider.COLOR_ACCENT if r.recipe_id == _active_id else Color.WHITE


## One recipe row: a marker-color swatch, its name, and a delete button. Owns its own click
## handling (rather than relying on container input bubbling) — mirrors LayersPanel._Row.
class _Row extends HBoxContainer:
	signal selected(id: int)
	signal delete_pressed(id: int)
	var recipe_id: int = -1

	func _init(r: TextureRecipe) -> void:
		recipe_id = r.id
		var swatch := ColorRect.new()
		swatch.color = r.marker_color
		swatch.custom_minimum_size = Vector2(16, 16)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(swatch)
		var label := Label.new()
		label.text = r.name
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
		var del := Button.new()
		del.text = "✕"
		del.focus_mode = Control.FOCUS_NONE
		del.pressed.connect(func() -> void: delete_pressed.emit(recipe_id))
		add_child(del)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			selected.emit(recipe_id)
