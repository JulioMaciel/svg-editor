class_name TexturePanel
extends VBoxContainer
## Minimal recipe list, reused in two places (see CLAUDE.md "Texturized colors"): the Draw
## workspace's dock, where a row click paints with it (the shell writes its marker color into
## ToolContext.color, the same path PaintTool already uses for a flat color), and the Textures
## workspace's dock, where a row click or its ✎ loads the recipe into the embedded
## TextureGraphEditor. ✕ deletes it; "New texture…" creates a blank draft and loads it for editing
## in both places. Name/marker-color/tiling fields live in the graph editor, not here.

signal recipe_selected(id: int)
signal recipe_edit_requested(id: int)
signal recipe_delete_requested(id: int)
signal new_texture_requested

var _list := VBoxContainer.new()
var _active_id := -1


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Textures"))
	add_child(_list)

	var new_btn := Button.new()
	new_btn.text = "New texture…"
	new_btn.focus_mode = Control.FOCUS_NONE
	new_btn.pressed.connect(func() -> void: new_texture_requested.emit())
	add_child(new_btn)


## Rebuilds the recipe list from `library` (call after any add/remove/external change).
func refresh(library: TextureLibrary) -> void:
	for c in _list.get_children():
		c.queue_free()
	for r in library.recipes():
		var row := _Row.new(r)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(_on_row_delete)
		_list.add_child(row)
	_apply_active_highlight()


## Highlights `id` as the active paint-with recipe (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()


func _on_row_selected(id: int) -> void:
	recipe_selected.emit(id)


func _on_row_edit(id: int) -> void:
	recipe_edit_requested.emit(id)


func _on_row_delete(id: int) -> void:
	recipe_delete_requested.emit(id)


func _apply_active_highlight() -> void:
	for row in _list.get_children():
		var r: _Row = row
		r.modulate = ThemeProvider.COLOR_ACCENT if r.recipe_id == _active_id else Color.WHITE


## One recipe row: a marker-color swatch, its name, an edit button, and a delete button. Owns its
## own click handling (rather than relying on container input bubbling) — mirrors LayersPanel._Row.
class _Row extends HBoxContainer:
	signal selected(id: int)
	signal edit_pressed(id: int)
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
		var edit_btn := Button.new()
		edit_btn.text = "✎"
		edit_btn.focus_mode = Control.FOCUS_NONE
		edit_btn.pressed.connect(func() -> void: edit_pressed.emit(recipe_id))
		add_child(edit_btn)
		var del := Button.new()
		del.text = "✕"
		del.focus_mode = Control.FOCUS_NONE
		del.pressed.connect(func() -> void: delete_pressed.emit(recipe_id))
		add_child(del)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			selected.emit(recipe_id)
