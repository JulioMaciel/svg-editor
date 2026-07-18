class_name ShaderTileGridView
extends HBoxContainer
## Authoring surface for one ShaderTileAsset (see `.claude/docs/SHADER_TILES.md`): a left-docked
## brush tool column (shape/size/rotation/color-or-recipe/zoom/resize) — visually mirroring
## ToolBar's column left of CanvasView in the Draw workspace — beside a paint area that shows the
## *actual shader-rendered* live preview (pushed in by ShaderTileWorkspace via `set_preview_texture`
## once ShaderTileBaker finishes an offscreen bake) with a thin grid-line overlay so cells stay
## clickable — never raw unrendered cell data, so what you paint always matches what the shader
## will draw. A plain tap on a cell selects/inspects it (loads its existing values into the
## toolbar, see `_on_cell_selected`) rather than painting — only a drag commits a new stroke — so an
## already-authored cell's size/rotation/shape/fill can actually be seen and tweaked, not just
## overwritten blind.
## Pure UI: owns no ShaderTileBaker/library/History itself, just the live `_asset.grid` object it
## mutates in place (mirrors TextureGraphEditor mutating the live TextureRecipe with no clone/Save
## step). Emits `about_to_change` synchronously right before each mutation (so a listener can
## snapshot the pre-edit grid for undo — mirrors `ToolContext.begin_change()`'s "push before
## mutating" contract, just without owning a History reference directly) followed by `changed`
## after, so the workspace can re-bake/refresh/autosave.

signal about_to_change(asset_id: int)
signal changed(asset_id: int)
signal cell_hovered(x: int, y: int)
signal hover_cleared
signal resize_requested(global_rect: Rect2)

const CELL_PX := 32
const SHAPE_BTN_SIZE := Vector2(28, 28)

const SHAPE_NAMES := {
	ShaderTileCell.Shape.NONE: "None",
	ShaderTileCell.Shape.SQUARE: "Square",
	ShaderTileCell.Shape.RECT: "Rect",
	ShaderTileCell.Shape.CIRCLE: "Circle",
}

var _asset: ShaderTileAsset
var _tool_column: PanelContainer
var _paint_area: _PaintArea
var _shape_group := ButtonGroup.new()
var _shape_buttons: Dictionary[int, Button] = {}
var _size_x_spin := SpinBox.new()
var _size_y_spin := SpinBox.new()
var _size_y_row: HBoxContainer
var _rotation_spin := SpinBox.new()
var _color_btn := ColorPickerButton.new()
var _recipe_option := OptionButton.new()
var _zoom_slider := HSlider.new()
var _resize_btn := Button.new()

var _brush_shape: int = ShaderTileCell.Shape.SQUARE
var _brush_color: Color = Color.WHITE
var _brush_recipe_id: int = -1


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 0)

	_tool_column = PanelContainer.new()
	_tool_column.custom_minimum_size = Vector2(140, 0)
	_tool_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	_tool_column.add_child(vb)

	vb.add_child(ThemeProvider.make_field_label("Shape"))
	var shape_row := HBoxContainer.new()
	shape_row.add_theme_constant_override(&"separation", 4)
	for shape_id in SHAPE_NAMES.keys():
		shape_row.add_child(_make_shape_button(shape_id))
	vb.add_child(shape_row)
	vb.add_child(HSeparator.new())

	_setup_unit_spin(_size_x_spin, 0.5)
	_add_field_row(vb, "Size X", _size_x_spin)

	_setup_unit_spin(_size_y_spin, 0.5)
	_size_y_row = _add_field_row(vb, "Size Y", _size_y_spin)

	_setup_unit_spin(_rotation_spin, 0.0)
	_add_field_row(vb, "Rotation", _rotation_spin)
	vb.add_child(HSeparator.new())

	_color_btn.color = _brush_color
	_color_btn.custom_minimum_size = Vector2(0, 24)
	_color_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_btn.color_changed.connect(func(c: Color) -> void: _brush_color = c)
	_add_field_row(vb, "Color", _color_btn)

	_recipe_option.add_item("Flat color", -1)
	_recipe_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipe_option.item_selected.connect(func(_i: int) -> void: _brush_recipe_id = _current_selected_recipe_id())
	_add_field_row(vb, "Fill", _recipe_option)
	vb.add_child(HSeparator.new())

	_zoom_slider.min_value = 0.25
	_zoom_slider.max_value = 4.0
	_zoom_slider.step = 0.25
	_zoom_slider.value = 1.0
	_zoom_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_zoom_slider.value_changed.connect(func(v: float) -> void: _paint_area.set_zoom(v))
	_add_field_row(vb, "Zoom", _zoom_slider)

	_resize_btn.text = "Resize Grid…"
	_resize_btn.focus_mode = Control.FOCUS_NONE
	_resize_btn.pressed.connect(func() -> void: resize_requested.emit(_resize_btn.get_global_rect()))
	vb.add_child(_resize_btn)

	_update_size_y_visibility()
	add_child(_tool_column)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_area = _PaintArea.new(CELL_PX)
	_paint_area.cell_painted.connect(_on_cell_clicked)
	_paint_area.cell_selected.connect(_on_cell_selected)
	_paint_area.cell_right_clicked.connect(_on_cell_right_clicked)
	_paint_area.cell_hovered.connect(func(x: int, y: int) -> void: cell_hovered.emit(x, y))
	_paint_area.hover_cleared.connect(func() -> void: hover_cleared.emit())
	scroll.add_child(_paint_area)
	add_child(scroll)


## A small toggle button in the Shape row: a plain Button + mouse-ignoring glyph overlay (mirrors
## ShapePickerPopup's icon-button pattern), accent-highlighted when pressed via the same
## ThemeProvider.make_tool_active_style() every other "active tool" affordance in the app uses.
func _make_shape_button(shape_id: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = SHAPE_BTN_SIZE
	b.toggle_mode = true
	b.button_group = _shape_group
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = SHAPE_NAMES[shape_id]
	b.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	b.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	b.button_pressed = shape_id == _brush_shape
	b.toggled.connect(func(on: bool) -> void:
		if on:
			_brush_shape = shape_id
			_update_size_y_visibility())
	var glyph := _ShapeGlyph.new()
	glyph.shape_id = shape_id
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(glyph)
	_shape_buttons[shape_id] = b
	return b


## One labeled row (field label + control), stacked in the tool column — same idiom ToolBar uses
## for its paint/gradient swatch rows. Returns the row so callers can toggle its visibility later
## (see Size Y / _update_size_y_visibility).
func _add_field_row(parent: VBoxContainer, label_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var lbl := ThemeProvider.make_field_label(label_text)
	lbl.custom_minimum_size = Vector2(52, 0)
	row.add_child(lbl)
	row.add_child(control)
	parent.add_child(row)
	return row


## Size Y only matters for RECT (SQUARE/CIRCLE are single-radius primitives by design — see
## ShaderTileSdf/ShaderTileCodegen) — hide the control rather than leave a slider that visibly does
## nothing for the other two shapes.
func _update_size_y_visibility() -> void:
	_size_y_row.visible = _brush_shape == ShaderTileCell.Shape.RECT


func _setup_unit_spin(spin: SpinBox, default: float) -> void:
	spin.min_value = 0.0
	spin.max_value = 1.0
	spin.step = 0.05
	spin.value = default
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## Loads `asset` for editing — the view mutates its grid live (see class doc). Preview stays blank
## until the workspace's first bake lands via `set_preview_texture`.
func load_asset(asset: ShaderTileAsset) -> void:
	_asset = asset
	_paint_area.set_dims(asset.grid.width, asset.grid.height)
	_paint_area.set_texture(null)


## Drops back to an empty state (no asset loaded) — used when the asset currently open here gets
## deleted out from under the view.
func clear() -> void:
	_asset = null
	_paint_area.set_dims(0, 0)
	_paint_area.set_texture(null)


## Repopulates the "Fill" dropdown from the game-wide TextureLibrary — call whenever a recipe is
## added/removed/renamed.
func set_texture_library(library: TextureLibrary) -> void:
	var prev := _brush_recipe_id
	_recipe_option.clear()
	_recipe_option.add_item("Flat color", -1)
	for r in library.recipes():
		_recipe_option.add_item(r.name, r.id)
	_select_recipe_in_dropdown(prev)
	_brush_recipe_id = _current_selected_recipe_id()


## Pushes a freshly baked preview texture in (ShaderTileWorkspace, once ShaderTileBaker finishes).
func set_preview_texture(t: Texture2D) -> void:
	_paint_area.set_texture(t)


func _on_cell_clicked(x: int, y: int) -> void:
	if _asset == null:
		return
	about_to_change.emit(_asset.id)
	var cell := ShaderTileCell.new(_brush_shape, _size_x_spin.value, _size_y_spin.value,
		_rotation_spin.value, _brush_color, _brush_recipe_id)
	_asset.grid.set_cell(x, y, cell)
	changed.emit(_asset.id)


## A plain tap (press+release, no drag) on a cell — loads its existing values into the toolbar
## instead of painting, so an already-authored cell's size/rotation/shape/color/fill can actually be
## seen and tweaked (a drag is what commits a new paint stroke, see _PaintArea). Never mutates the
## grid. ColorPickerButton.color= and OptionButton.select() don't emit their own change signals, so
## the brush's cached vars are set directly rather than relying on them to fire.
func _on_cell_selected(x: int, y: int) -> void:
	if _asset == null:
		return
	var c := _asset.grid.cell(x, y)
	_size_x_spin.value = c.size_x
	_size_y_spin.value = c.size_y
	_rotation_spin.value = c.rotation
	_color_btn.color = c.color
	_brush_color = c.color
	_shape_buttons[c.shape].button_pressed = true
	_select_recipe_in_dropdown(c.recipe_id)
	_brush_recipe_id = _current_selected_recipe_id()


## "Flat color" is always item index 0 (added first, both here and in set_texture_library) but
## Godot's OptionButton silently reinterprets an explicit item id of -1 as "auto-assign the next
## id," so it actually gets real id 0, not -1 — get_item_index(-1) can never find it (confirmed: it
## returns -1, "not found"). Real TextureLibrary recipe ids start at 1 (TextureLibrary._next_id),
## so they never collide with "Flat color"'s auto-assigned 0. These two helpers are the one place
## that translates between our own -1-means-flat domain sentinel (ShaderTileCell.recipe_id) and the
## dropdown's real (index-based, not id-based) selection — every other call site must go through
## them rather than trusting get_item_index/get_selected_id with a literal -1, which silently
## corrupts the brush's recipe id to 0 and got stamped onto painted cells with no matching recipe
## (magenta "unresolved" fallback in the shader).
func _select_recipe_in_dropdown(recipe_id: int) -> void:
	if recipe_id < 0:
		_recipe_option.select(0)
		return
	var idx := _recipe_option.get_item_index(recipe_id)
	_recipe_option.select(maxi(idx, 0))


func _current_selected_recipe_id() -> int:
	return -1 if _recipe_option.selected == 0 else _recipe_option.get_selected_id()


func _on_cell_right_clicked(x: int, y: int) -> void:
	if _asset == null:
		return
	about_to_change.emit(_asset.id)
	_asset.grid.set_cell(x, y, ShaderTileCell.new())  # NONE — quick erase without swapping the brush
	changed.emit(_asset.id)


## Draw-only outline of a ShaderTileCell.Shape, centered in its button — mirrors
## ShapePickerPopup._ShapeGlyph's convention (plain polyline/arc, ThemeProvider.COLOR_TEXT).
class _ShapeGlyph extends Control:
	var shape_id: int = ShaderTileCell.Shape.SQUARE

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.32
		match shape_id:
			ShaderTileCell.Shape.NONE:
				draw_line(c + Vector2(-r, -r), c + Vector2(r, r), ThemeProvider.COLOR_TEXT, 2.0)
				draw_line(c + Vector2(-r, r), c + Vector2(r, -r), ThemeProvider.COLOR_TEXT, 2.0)
			ShaderTileCell.Shape.SQUARE:
				draw_rect(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), ThemeProvider.COLOR_TEXT, false, 2.0)
			ShaderTileCell.Shape.RECT:
				draw_rect(Rect2(c - Vector2(r, r * 0.6), Vector2(r * 2.0, r * 1.2)), ThemeProvider.COLOR_TEXT, false, 2.0)
			ShaderTileCell.Shape.CIRCLE:
				draw_arc(c, r, 0.0, TAU, 24, ThemeProvider.COLOR_TEXT, 2.0)


## The clickable canvas: draws the live baked preview (or a themed placeholder before the first
## bake) plus a thin per-cell grid overlay in ThemeProvider's grid color, a hover highlight on the
## cell under the cursor (COLOR_VERTEX_HOVER — the app's dedicated hover hue, never the accent-blue
## selection color), and turns a tap into cell_selected or a drag into cell_painted (see
## _gui_input) — plus an optional display-only zoom (set_zoom) since it already lives in a
## ScrollContainer.
class _PaintArea extends Control:
	signal cell_painted(x: int, y: int)    # fires on drag — commits a paint stroke
	signal cell_selected(x: int, y: int)   # fires on a plain tap (press+release, no drag) — inspect only
	signal cell_right_clicked(x: int, y: int)
	signal cell_hovered(x: int, y: int)
	signal hover_cleared

	const _DRAG_PX := 4.0

	var _cell_px: int
	var _zoom := 1.0
	var _grid_w := 8
	var _grid_h := 8
	var _texture: Texture2D
	var _hover_x := -1
	var _hover_y := -1
	var _pressed := false
	var _dragging := false
	var _press_pos := Vector2.ZERO
	var _press_cell := Vector2i(-1, -1)
	var _last_painted_cell := Vector2i(-1, -1)

	func _init(cell_px: int) -> void:
		_cell_px = cell_px
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_exited.connect(_clear_hover)

	func _effective_cell_px() -> float:
		return _cell_px * _zoom

	func set_dims(w: int, h: int) -> void:
		_grid_w = w
		_grid_h = h
		var ecp := _effective_cell_px()
		custom_minimum_size = Vector2(w * ecp, h * ecp)
		queue_redraw()

	## Display-only scale factor — the paint area already lives in a ScrollContainer, so a bigger
	## grid just needs to stretch on screen, not pan. Not Settings-persisted (mirrors the
	## already-accepted "brush state not persisted" v1 deferral).
	func set_zoom(z: float) -> void:
		_zoom = z
		set_dims(_grid_w, _grid_h)

	func set_texture(t: Texture2D) -> void:
		_texture = t
		queue_redraw()

	func _cell_at(pos: Vector2) -> Vector2i:
		var ecp := _effective_cell_px()
		return Vector2i(clampi(int(pos.x / ecp), 0, _grid_w - 1), clampi(int(pos.y / ecp), 0, _grid_h - 1))

	func _draw() -> void:
		var ecp := _effective_cell_px()
		var full := Rect2(Vector2.ZERO, Vector2(_grid_w * ecp, _grid_h * ecp))
		if _texture != null:
			draw_texture_rect(_texture, full, false)
		else:
			draw_rect(full, ThemeProvider.COLOR_CANVAS_BG)
		for x in range(_grid_w + 1):
			draw_line(Vector2(x * ecp, 0.0), Vector2(x * ecp, full.size.y), ThemeProvider.COLOR_GRID)
		for y in range(_grid_h + 1):
			draw_line(Vector2(0.0, y * ecp), Vector2(full.size.x, y * ecp), ThemeProvider.COLOR_GRID)
		if _hover_x >= 0 and _hover_y >= 0:
			var cell_rect := Rect2(Vector2(_hover_x * ecp, _hover_y * ecp), Vector2(ecp, ecp))
			draw_rect(cell_rect, ThemeProvider.COLOR_VERTEX_HOVER, false, 2.0)

	## Tap (press+release, no drag) selects/inspects a cell; drag (press+move, or crossing into a
	## different cell) paints it — one emit per newly-entered cell, not once per motion event, so a
	## drag doesn't spam redundant undo snapshots for a cell it's already sitting in.
	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_pressed = true
					_dragging = false
					_press_pos = mb.position
					_press_cell = _cell_at(mb.position)
					_last_painted_cell = Vector2i(-1, -1)
				elif _pressed:
					if not _dragging:
						cell_selected.emit(_press_cell.x, _press_cell.y)
					_pressed = false
					_dragging = false
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				var c := _cell_at(mb.position)
				cell_right_clicked.emit(c.x, c.y)
				accept_event()
		elif event is InputEventMouseMotion and _grid_w > 0 and _grid_h > 0:
			var mm := event as InputEventMouseMotion
			var cur := _cell_at(mm.position)
			if cur.x != _hover_x or cur.y != _hover_y:
				_hover_x = cur.x
				_hover_y = cur.y
				queue_redraw()
				cell_hovered.emit(cur.x, cur.y)
			if _pressed:
				if not _dragging and (cur != _press_cell or mm.position.distance_to(_press_pos) >= _DRAG_PX):
					_dragging = true
				if _dragging and cur != _last_painted_cell:
					_last_painted_cell = cur
					cell_painted.emit(cur.x, cur.y)

	func _clear_hover() -> void:
		if _hover_x == -1 and _hover_y == -1:
			return
		_hover_x = -1
		_hover_y = -1
		queue_redraw()
		hover_cleared.emit()
