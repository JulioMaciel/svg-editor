class_name ShaderTilePanel
extends VBoxContainer
## Docked list of authored Shader Tiles assets (see `.claude/docs/SHADER_TILES.md`) — mirrors
## TexturePanel's list-mode row shape (baked-thumbnail + name + hover edit/delete + inline rename),
## trimmed to a single list (no columns/grid-size display modes, unlike TexturePanel — one game-wide
## Shader Tile library is authored far less densely than a texture-recipe set). A row click loads that
## asset into the ShaderTileGridView for editing; "+ New Asset…" opens ShaderTileGridSizePopup
## (grid size + tiling) before creating it.

signal asset_selected(id: int)
signal asset_edit_requested(id: int)
signal asset_delete_requested(id: int)
signal asset_rename_requested(id: int, new_name: String)
signal new_asset_requested(global_rect: Rect2)

const THUMB := 64

## Set before adding to the tree: true when hosted inside a DockSection (Shader Tile view's right
## dock), which already provides the divider + "Shader Tiles" title this panel otherwise draws itself.
var embedded := false

var _list := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _active_id := -1
var _baker: ShaderTileBaker
var _library: ShaderTileLibrary
var _texture_library: TextureLibrary
var _rows_by_id: Dictionary[int, _Row] = {}


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not embedded:
		add_child(ThemeProvider.make_divider())
		add_child(ThemeProvider.make_header("Shader Tiles"))

	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	_scroll.add_child(_list)
	add_child(_scroll)

	var new_btn := Button.new()
	new_btn.text = "+ New Asset…"
	new_btn.focus_mode = Control.FOCUS_NONE
	new_btn.pressed.connect(func() -> void: new_asset_requested.emit(new_btn.get_global_rect()))
	add_child(new_btn)


func set_baker(baker: ShaderTileBaker) -> void:
	if _baker != null and _baker.baked.is_connected(_on_baked):
		_baker.baked.disconnect(_on_baked)
	_baker = baker
	if _baker != null:
		_baker.baked.connect(_on_baked)


## Rebuilds the asset list from `library` (call after any add/remove/external change). Needs a
## `TextureLibrary` too, purely to ask the baker for each row's live thumbnail (a cell may link a
## recipe).
func refresh(library: ShaderTileLibrary, texture_library: TextureLibrary) -> void:
	_library = library
	_texture_library = texture_library
	for c in _list.get_children():
		c.queue_free()
	_rows_by_id.clear()
	for a in library.assets():
		var row := _Row.new(a)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(_on_row_delete)
		row.name_committed.connect(_on_row_renamed)
		_list.add_child(row)
		_rows_by_id[a.id] = row
		if _baker != null:
			row.set_texture(_baker.get_texture(a, texture_library))
	_apply_active_highlight()


func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()


func _on_row_selected(id: int) -> void:
	asset_selected.emit(id)


func _on_row_edit(id: int) -> void:
	asset_edit_requested.emit(id)


func _on_row_delete(id: int) -> void:
	asset_delete_requested.emit(id)


func _on_row_renamed(id: int, new_name: String) -> void:
	asset_rename_requested.emit(id, new_name)


func _on_baked(id: int) -> void:
	if _baker == null or _library == null:
		return
	var row: _Row = _rows_by_id.get(id)
	if row == null:
		return
	var a := _library.get_asset(id)
	if a != null:
		row.set_texture(_baker.get_texture(a, _texture_library))


func _apply_active_highlight() -> void:
	for row: _Row in _rows_by_id.values():
		row.set_row_active(row.asset_id == _active_id)


## One asset row: a live-baked thumbnail (flat gray fallback until the first bake lands), name, and
## a hover-reveal edit/delete button pair (same idiom as TexturePanel's list-mode row). Double-click
## the name to rename inline.
class _Row extends HBoxContainer:
	signal selected(id: int)
	signal edit_pressed(id: int)
	signal delete_pressed(id: int)
	signal name_committed(id: int, new_name: String)
	var asset_id: int = -1
	var _thumb := TextureRect.new()
	var _label := Label.new()
	var _edit := LineEdit.new()
	var _edit_btn := Button.new()
	var _del_btn := Button.new()
	var _renaming := false
	var _rename_cancelled := false
	var _is_active := false
	var _hovered := false

	func _init(a: ShaderTileAsset) -> void:
		asset_id = a.id
		mouse_entered.connect(func() -> void: _hovered = true; _edit_btn.visible = true; _del_btn.visible = true; queue_redraw())
		mouse_exited.connect(func() -> void: _hovered = false; _edit_btn.visible = false; _del_btn.visible = false; queue_redraw())
		_thumb.custom_minimum_size = Vector2(THUMB, THUMB)
		_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_thumb.stretch_mode = TextureRect.STRETCH_SCALE
		_thumb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_thumb)
		_label.text = a.name
		_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_label)
		_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_edit.visible = false
		_edit.text_submitted.connect(_on_rename_submitted)
		_edit.focus_exited.connect(_on_rename_blur)
		_edit.gui_input.connect(_on_rename_input)
		add_child(_edit)
		_edit_btn.text = "✎"
		_edit_btn.focus_mode = Control.FOCUS_NONE
		_edit_btn.visible = false
		_edit_btn.pressed.connect(func() -> void: edit_pressed.emit(asset_id))
		add_child(_edit_btn)
		_del_btn.text = "✕"
		_del_btn.focus_mode = Control.FOCUS_NONE
		_del_btn.visible = false
		_del_btn.pressed.connect(func() -> void: delete_pressed.emit(asset_id))
		add_child(_del_btn)

	func set_texture(t: Texture2D) -> void:
		_thumb.texture = t

	func set_row_active(active: bool) -> void:
		_is_active = active
		queue_redraw()

	func _draw() -> void:
		ThemeProvider.draw_row_state_bg(self, Rect2(Vector2.ZERO, size), _is_active, _hovered)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.double_click:
					_begin_rename()
					return
				selected.emit(asset_id)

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
				name_committed.emit(asset_id, trimmed)
