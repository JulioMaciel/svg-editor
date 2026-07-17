class_name ShaderTileGridView
extends VBoxContainer
## Authoring surface for one ShaderTileAsset (see CLAUDE.md "Shader Tiles" plan): a brush row (shape/
## size/rotation/color-or-recipe) over a paint area that shows the *actual shader-rendered* live
## preview (pushed in by ShaderTileWorkspace via `set_preview_texture` once ShaderTileBaker finishes an
## offscreen bake) with a thin grid-line overlay so cells stay clickable — never raw unrendered cell
## data, so what you paint always matches what the shader will draw. Pure UI: owns no
## ShaderTileBaker/library/History itself, just the live `_asset.grid` object it mutates in place
## (mirrors TextureGraphEditor mutating the live TextureRecipe with no clone/Save step). Emits
## `about_to_change` synchronously right before each mutation (so a listener can snapshot the
## pre-edit grid for undo — mirrors `ToolContext.begin_change()`'s "push before mutating" contract,
## just without owning a History reference directly) followed by `changed` after, so the workspace
## can re-bake/refresh/autosave.

signal about_to_change(asset_id: int)
signal changed(asset_id: int)

const CELL_PX := 32

var _asset: ShaderTileAsset
var _paint_area: _PaintArea
var _shape_option := OptionButton.new()
var _size_x_spin := SpinBox.new()
var _size_y_spin := SpinBox.new()
var _rotation_spin := SpinBox.new()
var _color_btn := ColorPickerButton.new()
var _recipe_option := OptionButton.new()

var _brush_shape: int = ShaderTileCell.Shape.SQUARE
var _brush_color: Color = Color.WHITE
var _brush_recipe_id: int = -1


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var brush_row := HBoxContainer.new()
	brush_row.add_theme_constant_override("separation", 6)

	for s in [["None", ShaderTileCell.Shape.NONE], ["Square", ShaderTileCell.Shape.SQUARE],
			["Rect", ShaderTileCell.Shape.RECT], ["Circle", ShaderTileCell.Shape.CIRCLE]]:
		_shape_option.add_item(s[0], s[1])
	_shape_option.select(_shape_option.get_item_index(_brush_shape))
	_shape_option.item_selected.connect(func(_i: int) -> void: _brush_shape = _shape_option.get_selected_id())
	brush_row.add_child(ThemeProvider.make_field_label("Shape"))
	brush_row.add_child(_shape_option)

	_setup_unit_spin(_size_x_spin, 0.5)
	brush_row.add_child(ThemeProvider.make_field_label("Size X"))
	brush_row.add_child(_size_x_spin)

	_setup_unit_spin(_size_y_spin, 0.5)
	brush_row.add_child(ThemeProvider.make_field_label("Size Y"))
	brush_row.add_child(_size_y_spin)

	_setup_unit_spin(_rotation_spin, 0.0)
	brush_row.add_child(ThemeProvider.make_field_label("Rotation"))
	brush_row.add_child(_rotation_spin)

	_color_btn.color = _brush_color
	_color_btn.custom_minimum_size = Vector2(32, 0)
	_color_btn.color_changed.connect(func(c: Color) -> void: _brush_color = c)
	brush_row.add_child(ThemeProvider.make_field_label("Color"))
	brush_row.add_child(_color_btn)

	_recipe_option.add_item("Flat color", -1)
	_recipe_option.item_selected.connect(func(_i: int) -> void: _brush_recipe_id = _recipe_option.get_selected_id())
	brush_row.add_child(ThemeProvider.make_field_label("Fill"))
	brush_row.add_child(_recipe_option)

	add_child(brush_row)
	add_child(ThemeProvider.make_divider())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_area = _PaintArea.new(CELL_PX)
	_paint_area.cell_clicked.connect(_on_cell_clicked)
	_paint_area.cell_right_clicked.connect(_on_cell_right_clicked)
	scroll.add_child(_paint_area)
	add_child(scroll)


func _setup_unit_spin(spin: SpinBox, default: float) -> void:
	spin.min_value = 0.0
	spin.max_value = 1.0
	spin.step = 0.05
	spin.value = default
	spin.custom_minimum_size = Vector2(64, 0)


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
	var idx := _recipe_option.get_item_index(prev)
	_recipe_option.select(maxi(idx, 0))
	_brush_recipe_id = _recipe_option.get_selected_id()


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


func _on_cell_right_clicked(x: int, y: int) -> void:
	if _asset == null:
		return
	about_to_change.emit(_asset.id)
	_asset.grid.set_cell(x, y, ShaderTileCell.new())  # NONE — quick erase without swapping the brush
	changed.emit(_asset.id)


## The clickable canvas: draws the live baked preview (or a flat placeholder before the first bake)
## plus a thin per-cell grid overlay, and turns a click into a (cell_x, cell_y) signal.
class _PaintArea extends Control:
	signal cell_clicked(x: int, y: int)
	signal cell_right_clicked(x: int, y: int)
	var _cell_px: int
	var _grid_w := 8
	var _grid_h := 8
	var _texture: Texture2D

	func _init(cell_px: int) -> void:
		_cell_px = cell_px
		mouse_filter = Control.MOUSE_FILTER_STOP

	func set_dims(w: int, h: int) -> void:
		_grid_w = w
		_grid_h = h
		custom_minimum_size = Vector2(w * _cell_px, h * _cell_px)
		queue_redraw()

	func set_texture(t: Texture2D) -> void:
		_texture = t
		queue_redraw()

	func _draw() -> void:
		var full := Rect2(Vector2.ZERO, Vector2(_grid_w * _cell_px, _grid_h * _cell_px))
		if _texture != null:
			draw_texture_rect(_texture, full, false)
		else:
			draw_rect(full, Color(0.15, 0.15, 0.15, 1.0))
		var grid_col := Color(1.0, 1.0, 1.0, 0.08)
		for x in range(_grid_w + 1):
			draw_line(Vector2(x * _cell_px, 0.0), Vector2(x * _cell_px, full.size.y), grid_col)
		for y in range(_grid_h + 1):
			draw_line(Vector2(0.0, y * _cell_px), Vector2(full.size.x, y * _cell_px), grid_col)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			var mb := event as InputEventMouseButton
			var x := clampi(int(mb.position.x / _cell_px), 0, _grid_w - 1)
			var y := clampi(int(mb.position.y / _cell_px), 0, _grid_h - 1)
			if mb.button_index == MOUSE_BUTTON_LEFT:
				cell_clicked.emit(x, y)
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				cell_right_clicked.emit(x, y)
				accept_event()
