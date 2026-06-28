class_name TexturePanel
extends VBoxContainer
## Minimal recipe list, reused in two places (see CLAUDE.md "Texturized colors"): the Draw
## workspace's own Textures dock, where a row click paints with it (the shell writes its marker
## color into ToolContext.color, the same path PaintTool already uses for a flat color), and the
## Textures workspace's dock, where a row click or its ✎ loads the recipe into the embedded
## TextureGraphEditor. ✕ deletes it; "New texture…" creates a blank draft and loads it for editing
## in both places. Name/marker-color/tiling fields live in the graph editor, not here. Each row
## shows the recipe's actual baked pattern (via TextureBaker, set_baker) rather than a flat color.

signal recipe_selected(id: int)
signal recipe_edit_requested(id: int)
signal recipe_delete_requested(id: int)
signal new_texture_requested

const THUMB := 64

var _list := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _active_id := -1
var _baker: TextureBaker
var _library: TextureLibrary
var _rows_by_id: Dictionary[int, _Row] = {}


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Textures"))
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	add_child(_scroll)

	var new_btn := Button.new()
	new_btn.text = "New texture…"
	new_btn.focus_mode = Control.FOCUS_NONE
	new_btn.pressed.connect(func() -> void: new_texture_requested.emit())
	add_child(new_btn)


## Wires the (shared) baker so rows can show real baked thumbnails — connect before the first
## refresh() so it can kick off bakes immediately instead of waiting a frame.
func set_baker(baker: TextureBaker) -> void:
	if _baker != null and _baker.baked.is_connected(_on_baked):
		_baker.baked.disconnect(_on_baked)
	_baker = baker
	if _baker != null:
		_baker.baked.connect(_on_baked)


## Rebuilds the recipe list from `library` (call after any add/remove/external change).
func refresh(library: TextureLibrary) -> void:
	_library = library
	for c in _list.get_children():
		c.queue_free()
	_rows_by_id.clear()
	for r in library.recipes():
		var row := _Row.new(r)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(_on_row_delete)
		_list.add_child(row)
		_rows_by_id[r.id] = row
		if _baker != null:
			row.set_texture(_baker.get_texture(r))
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


## A background bake landed — push the freshly baked tile into the matching row, if still listed.
func _on_baked(id: int) -> void:
	if _baker == null or _library == null:
		return
	var row: _Row = _rows_by_id.get(id)
	if row == null:
		return
	var r := _library.get_recipe(id)
	if r != null:
		row.set_texture(_baker.get_texture(r))


func _apply_active_highlight() -> void:
	for row in _list.get_children():
		var r: _Row = row
		r.modulate = ThemeProvider.COLOR_ACCENT if r.recipe_id == _active_id else Color.WHITE


## A swatch showing a recipe's baked pattern tiled 2×2 (so the seamless repeat reads clearly at
## thumbnail size) — falls back to a flat marker-color fill until the first bake lands.
class _Thumb extends Control:
	var texture: Texture2D
	var fallback := Color.BLACK

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(THUMB, THUMB)

	func set_texture(t: Texture2D) -> void:
		texture = t
		queue_redraw()

	func _draw() -> void:
		if texture == null:
			draw_rect(Rect2(Vector2.ZERO, size), fallback)
			return
		var half := size / 2.0
		for j in 2:
			for i in 2:
				draw_texture_rect(texture, Rect2(Vector2(i, j) * half, half), false)


## One recipe row: a baked-pattern thumbnail, its name, an edit button, and a delete button. Owns
## its own click handling (rather than relying on container input bubbling) — mirrors LayersPanel._Row.
class _Row extends HBoxContainer:
	signal selected(id: int)
	signal edit_pressed(id: int)
	signal delete_pressed(id: int)
	var recipe_id: int = -1
	var _thumb := _Thumb.new()

	func _init(r: TextureRecipe) -> void:
		recipe_id = r.id
		_thumb.fallback = r.marker_color
		add_child(_thumb)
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

	func set_texture(t: Texture2D) -> void:
		_thumb.set_texture(t)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			selected.emit(recipe_id)
