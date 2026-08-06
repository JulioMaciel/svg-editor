class_name TexturePanel
extends VBoxContainer
## Minimal recipe list, reused in two places (see CLAUDE.md "Texturized colors"): the Draw
## workspace's own Textures dock, where a row click paints with it (the shell writes its marker
## color into ToolContext.color, the same path PaintTool already uses for a flat color), and the
## Textures workspace's dock, where a row click or its ✎ loads the recipe into the embedded
## TextureGraphEditor. ✕ deletes it; "New texture…" creates a blank draft and loads it for editing
## in both places. Name/marker-color/tiling fields live in the graph editor, not here. Each row
## shows the recipe's actual baked pattern (via TextureBaker, set_baker) rather than a flat color.
##
## Display settings (header dropdowns) are two independent knobs — Columns (1 = a label+✎/✕ list,
## 2+ = a thumbnail-only GridContainer) and Size (thumbnail px, see Size below) — rather than a
## fixed set of named modes, so e.g. 4 columns at a large thumb size is just as reachable as 2
## columns at a small one. Grid layout (columns > 1) has no inline name/✎/✕ (name on hover tooltip
## instead), reached via right-click PopupMenu (Edit/Delete) instead, same idiom as PreviewPanel's
## right-click settings menu. The shell seeds both via set_display_settings() (no signal) and
## persists display_settings_changed to shared Settings keys so both TexturePanel instances (Draw
## dock + Textures dock) stay in sync.

signal recipe_selected(id: int)
signal recipe_edit_requested(id: int)
signal recipe_delete_requested(id: int)
signal recipe_rename_requested(id: int, new_name: String)
signal new_texture_requested
signal display_settings_changed(columns: int, size: int)

enum Size { SMALL, MEDIUM, LARGE, XLARGE }

const THUMB := 64  # TiledPreviewRect's own fallback default, kept independent of Size's LARGE entry below

const COLUMN_OPTIONS: Array[int] = [1, 2, 3, 4, 5, 6]
const SIZE_OPTIONS: Array[int] = [Size.SMALL, Size.MEDIUM, Size.LARGE, Size.XLARGE]
const SIZE_PX: Dictionary[int, int] = {
	Size.SMALL: 32,
	Size.MEDIUM: 48,
	Size.LARGE: 64,
	Size.XLARGE: 96,
}
const SIZE_LABELS: Dictionary[int, String] = {
	Size.SMALL: "Small",
	Size.MEDIUM: "Medium",
	Size.LARGE: "Large",
	Size.XLARGE: "XLarge",
}

## Set before adding to the tree: true when hosted inside a DockSection (Draw view's right dock),
## which already provides the divider + "Textures" title this panel otherwise draws itself.
var embedded := false

var _list := VBoxContainer.new()
var _grid := GridContainer.new()
var _scroll := ScrollContainer.new()
var _active_id := -1
var _baker: TextureBaker
var _library: TextureLibrary
var _rows_by_id: Dictionary[int, _Row] = {}
var _columns := 1
var _size := Size.LARGE
var _columns_option := OptionButton.new()
var _size_option := OptionButton.new()


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not embedded:
		add_child(ThemeProvider.make_divider())

	var header := HBoxContainer.new()
	if embedded:
		# A DockSection already provides the divider + "Textures" title — keep only the
		# display-mode dropdowns, pushed right.
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(spacer)
	else:
		var title := ThemeProvider.make_header("Textures")
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(title)

	for c in COLUMN_OPTIONS:
		_columns_option.add_item(str(c), c)
	_columns_option.tooltip_text = "Columns (1 = list)"
	_columns_option.select(_columns_option.get_item_index(_columns))
	_columns_option.item_selected.connect(_on_columns_selected)
	header.add_child(ThemeProvider.make_field_label("Cols"))
	header.add_child(_columns_option)

	for s in SIZE_OPTIONS:
		_size_option.add_item(SIZE_LABELS[s], s)
	_size_option.tooltip_text = "Thumbnail size"
	_size_option.select(_size_option.get_item_index(_size))
	_size_option.item_selected.connect(_on_size_selected)
	header.add_child(ThemeProvider.make_field_label("Size"))
	header.add_child(_size_option)
	add_child(header)

	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Vertical-only scrolling so the rows' true natural width (longest name) propagates up through
	# the ScrollContainer instead of being absorbed by horizontal-scroll auto-sizing — without this
	# the whole dock collapses to a sliver and every name gets clipped.
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("v_separation", 1)
	_grid.add_theme_constant_override("h_separation", 1)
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
	_rebuild()


## Seeds columns/size (see Size) without emitting display_settings_changed — the shell calls this
## to seed/sync both docks from the persisted Settings values or from a sibling panel's change.
func set_display_settings(columns: int, size: int) -> void:
	_set_settings(columns, size)


## Highlights `id` as the active paint-with recipe (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()


func _on_columns_selected(index: int) -> void:
	_set_settings(_columns_option.get_item_id(index), _size)
	display_settings_changed.emit(_columns, _size)


func _on_size_selected(index: int) -> void:
	_set_settings(_columns, _size_option.get_item_id(index))
	display_settings_changed.emit(_columns, _size)


func _set_settings(columns: int, size: int) -> void:
	_columns = columns
	_size = size
	_columns_option.select(_columns_option.get_item_index(_columns))
	_size_option.select(_size_option.get_item_index(_size))
	_apply_container_for_settings()
	_rebuild()


func _apply_container_for_settings() -> void:
	var target: Control = _grid if _columns > 1 else _list
	if _columns > 1:
		_grid.columns = _columns
	if target.get_parent() != _scroll:
		for c in _scroll.get_children():
			_scroll.remove_child(c)
		_scroll.add_child(target)


func _rebuild() -> void:
	# Clear both containers, not just the active one — a settings change leaves the previous
	# container's rows stale otherwise (they'd reappear/double up on switching back).
	for c in _list.get_children():
		c.queue_free()
	for c in _grid.get_children():
		c.queue_free()
	_rows_by_id.clear()
	if _library == null:
		return
	var container: Control = _grid if _columns > 1 else _list
	var show_label := _columns <= 1
	var thumb_size: int = SIZE_PX[_size]
	for r in _library.recipes():
		var row := _Row.new(r, thumb_size, show_label)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(_on_row_delete)
		row.name_committed.connect(_on_row_renamed)
		container.add_child(row)
		_rows_by_id[r.id] = row
		if _baker != null:
			row.set_texture(_baker.get_texture(r))
	_apply_active_highlight()


func _on_row_selected(id: int) -> void:
	recipe_selected.emit(id)


func _on_row_edit(id: int) -> void:
	recipe_edit_requested.emit(id)


func _on_row_delete(id: int) -> void:
	recipe_delete_requested.emit(id)


func _on_row_renamed(id: int, new_name: String) -> void:
	recipe_rename_requested.emit(id, new_name)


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
	for row: _Row in _rows_by_id.values():
		row.set_row_active(row.recipe_id == _active_id)


## One recipe row: a baked-pattern thumbnail (TiledPreviewRect — falls back to a flat marker-color
## fill until the first bake lands), and — unless `show_label` is false (Grid modes) — its name and
## a hover-reveal edit/delete button pair (matching Layers/Files/Outline' hover-trash idiom — F10;
## always-visible until this pass). Grid-mode rows hide all three (tooltip_text shows the name on
## hover instead) and rely on a right-click PopupMenu (Edit/Delete), mirroring PreviewPanel's
## right-click settings menu, so the same actions stay reachable in every mode. Owns its own click
## handling (rather than relying on container input bubbling) — mirrors LayersPanel._Row.
## Double-clicking the name (Rows/Compact only) swaps it for a LineEdit (same inline-rename idiom
## as LayersPanel._Row); Grid mode reaches rename via the right-click Edit action instead.
class _Row extends HBoxContainer:
	signal selected(id: int)
	signal edit_pressed(id: int)
	signal delete_pressed(id: int)
	signal name_committed(id: int, new_name: String)
	const MENU_EDIT := 0
	const MENU_DELETE := 1
	var recipe_id: int = -1
	var _thumb: TiledPreviewRect
	var _label := Label.new()
	var _edit := LineEdit.new()
	var _edit_btn := Button.new()
	var _del_btn := Button.new()
	var _menu := PopupMenu.new()
	var _show_label := true
	var _renaming := false
	var _rename_cancelled := false
	var _is_active := false
	var _hovered := false

	func _init(r: TextureRecipe, thumb_size: int = THUMB, show_label: bool = true) -> void:
		recipe_id = r.id
		_show_label = show_label
		if show_label:
			# Hover feedback only in list mode (rows) — grid-mode tiles keep the plain
			# modulate-tint-on-active look, a reasonable icon-grid convention. Edit/delete buttons
			# are hover-reveal here too (F10), matching Layers/Files/Outline instead of always-on.
			mouse_entered.connect(func() -> void: _hovered = true; _edit_btn.visible = true; _del_btn.visible = true; queue_redraw())
			mouse_exited.connect(func() -> void: _hovered = false; _edit_btn.visible = false; _del_btn.visible = false; queue_redraw())
		_thumb = TiledPreviewRect.new(thumb_size)
		_thumb.fallback = r.marker_color
		add_child(_thumb)
		_label.text = r.name
		_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.visible = show_label
		add_child(_label)
		_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_edit.visible = false
		_edit.text_changed.connect(TextFilters.dash_to_underscore.bind(_edit))
		_edit.text_submitted.connect(_on_rename_submitted)
		_edit.focus_exited.connect(_on_rename_blur)
		_edit.gui_input.connect(_on_rename_input)
		add_child(_edit)
		_edit_btn.text = "✎"
		_edit_btn.focus_mode = Control.FOCUS_NONE
		_edit_btn.visible = false  # hover-reveal in list mode, never shown in grid mode
		_edit_btn.pressed.connect(func() -> void: edit_pressed.emit(recipe_id))
		add_child(_edit_btn)
		_del_btn.text = "✕"
		_del_btn.focus_mode = Control.FOCUS_NONE
		_del_btn.visible = false  # hover-reveal in list mode, never shown in grid mode
		_del_btn.pressed.connect(func() -> void: delete_pressed.emit(recipe_id))
		add_child(_del_btn)
		if not show_label:
			tooltip_text = r.name
		_menu.add_item("Edit", MENU_EDIT)
		_menu.add_item("Delete", MENU_DELETE)
		_menu.id_pressed.connect(_on_menu_id_pressed)
		add_child(_menu)

	func set_texture(t: Texture2D) -> void:
		_thumb.set_texture(t)

	## List mode: accent wash + left stripe (matches PanelRow/OutlinePanel). Grid mode: unchanged
	## full-tile `modulate` tint — its tiles have no room for a background wash to read against.
	func set_row_active(active: bool) -> void:
		if _show_label:
			_is_active = active
			queue_redraw()
		else:
			modulate = ThemeProvider.COLOR_ACCENT if active else Color.WHITE

	func _draw() -> void:
		if _show_label:
			ThemeProvider.draw_row_state_bg(self, Rect2(Vector2.ZERO, size), _is_active, _hovered)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.double_click and _show_label:
					_begin_rename()
					return
				selected.emit(recipe_id)
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_menu.position = Vector2i(get_global_mouse_position())
				_menu.popup()
				accept_event()

	func _on_menu_id_pressed(id: int) -> void:
		if id == MENU_EDIT:
			edit_pressed.emit(recipe_id)
		else:
			delete_pressed.emit(recipe_id)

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
		_label.visible = _show_label
		if not cancelled:
			var trimmed := t.strip_edges()
			if not trimmed.is_empty() and trimmed != _label.text:
				_label.text = trimmed
				name_committed.emit(recipe_id, trimmed)
