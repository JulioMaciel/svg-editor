class_name LayersViewBar
extends HBoxContainer
## The Layers panel's view controls: a List / Grid toggle and -- in Grid -- the tile Size slider and a
## Cols picker (Auto, 1..8), the two sizing modes of `TileFlow` (Size only matters on Auto; a fixed
## column count sizes tiles from the width, so the slider greys out). Owns its three Settings keys,
## DockSection's idiom: the control that changes a UI preference persists it. `changed` fires live (a
## slider drag reflows the tiles every tick); Settings are written and the `[layers] view=` line
## logged only when a change COMMITS (a toggle, a column pick, the slider's release) -- every Settings
## write is a disk save. Built in `_init()`, like ViewOptionsPanel. See .claude/docs/LAYERS_PANEL.md
## "Grid view".

signal changed

enum Mode { LIST, GRID }

const SIZE_MIN := 24
const SIZE_MAX := 160
const SIZE_STEP := 4
const MAX_COLUMNS := 8
const BTN_SIZE := Vector2(24, 24)

var _mode := Mode.LIST
var _tile_size := SettingsKeys.DEFAULT_LAYERS_TILE_SIZE
var _columns := SettingsKeys.DEFAULT_LAYERS_TILE_COLUMNS
var _relative := false
var _list_btn: Button
var _grid_btn: Button
var _rel_btn: Button
var _size_label: Label
var _slider := HSlider.new()
var _cols_label: Label
var _cols := OptionButton.new()
var _dragging := false


func _init() -> void:
	add_theme_constant_override(&"separation", 4)
	_mode = Mode.GRID if Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_VIEW_MODE, SettingsKeys.DEFAULT_LAYERS_VIEW_MODE) == Mode.GRID else Mode.LIST
	_tile_size = clampi(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, SettingsKeys.DEFAULT_LAYERS_TILE_SIZE), SIZE_MIN, SIZE_MAX)
	_columns = clampi(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_COLUMNS, SettingsKeys.DEFAULT_LAYERS_TILE_COLUMNS), 0, MAX_COLUMNS)
	_relative = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_RELATIVE, false)

	var group := ButtonGroup.new()
	_list_btn = _make_mode_button(Mode.LIST, "List view -- one named row per shape", group)
	_grid_btn = _make_mode_button(Mode.GRID, "Grid view -- one thumbnail per shape, each fitted to the same square", group)
	add_child(_list_btn)
	add_child(_grid_btn)
	_rel_btn = _make_glyph_button(_Glyph.RELATIVE, "Relative scale -- a layer's tiles share one scale (its largest shape fills its tile), so sizes compare")
	_rel_btn.button_pressed = _relative
	_rel_btn.toggled.connect(_on_relative_toggled)
	add_child(_rel_btn)

	_size_label = ThemeProvider.make_field_label("Size")
	add_child(_size_label)
	_slider.min_value = SIZE_MIN
	_slider.max_value = SIZE_MAX
	_slider.step = SIZE_STEP
	_slider.value = _tile_size
	_slider.custom_minimum_size = Vector2(48.0, 0.0)
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.focus_mode = Control.FOCUS_NONE
	# No wheel: each notch would be a commit (three disk saves), and the wheel over the bar should
	# scroll the dock, not resize its tiles. A drag or a click on the track is the gesture.
	_slider.scrollable = false
	_slider.value_changed.connect(_on_size_changed)
	_slider.drag_started.connect(func() -> void: _dragging = true)
	_slider.drag_ended.connect(func(_value_changed: bool) -> void:
		_dragging = false
		_commit())
	add_child(_slider)

	_cols_label = ThemeProvider.make_field_label("Cols")
	add_child(_cols_label)
	_cols.add_item("Auto", 0)
	for c in range(1, MAX_COLUMNS + 1):
		_cols.add_item(str(c), c)
	_cols.select(_cols.get_item_index(_columns))
	_cols.focus_mode = Control.FOCUS_NONE
	_cols.tooltip_text = "Tiles per row -- Auto fits as many Size-wide tiles as the column allows"
	_cols.item_selected.connect(_on_columns_selected)
	add_child(_cols)
	_refresh_controls()


func is_grid() -> bool:
	return _mode == Mode.GRID


func tile_size() -> int:
	return _tile_size


func columns() -> int:
	return _columns


## Relative-scale mode: a layer's tiles share one scale instead of each fitting its own bbox.
func is_relative() -> bool:
	return _relative


## Programmatic twin of a click on the Relative toggle.
func set_relative(on: bool) -> void:
	_rel_btn.button_pressed = on  # fires toggled -> _on_relative_toggled when it changes


## Programmatic twin of a click on the List / Grid toggle (tests, and any caller that switches view).
func set_mode(m: int) -> void:
	_on_mode_pressed(m)


## Programmatic twin of picking `columns` (0 = Auto) in the Cols dropdown.
func set_columns(columns: int) -> void:
	var idx := _cols.get_item_index(clampi(columns, 0, MAX_COLUMNS))
	_cols.select(idx)
	_on_columns_selected(idx)


## Test seam: the Size slider, so tests can drive it like a drag.
func slider() -> HSlider:
	return _slider


func _on_mode_pressed(m: int) -> void:
	if m == _mode:
		_refresh_controls()
		return
	_mode = m
	_refresh_controls()
	changed.emit()
	_commit()


func _on_size_changed(v: float) -> void:
	_tile_size = int(v)
	changed.emit()
	if not _dragging:
		_commit()


func _on_columns_selected(index: int) -> void:
	_columns = _cols.get_item_id(index)
	_refresh_controls()
	changed.emit()
	_commit()


func _on_relative_toggled(on: bool) -> void:
	if on == _relative:
		return
	_relative = on
	changed.emit()
	_commit()


func _refresh_controls() -> void:
	var grid := _mode == Mode.GRID
	_rel_btn.visible = grid
	_size_label.visible = grid
	_slider.visible = grid
	_cols_label.visible = grid
	_cols.visible = grid
	_slider.editable = _columns == 0
	_slider.tooltip_text = "Tile size (px)" if _columns == 0 else "Tile size follows the column width while Cols is fixed"
	_list_btn.set_pressed_no_signal(not grid)
	_grid_btn.set_pressed_no_signal(grid)
	_list_btn.queue_redraw()
	_grid_btn.queue_redraw()


func _commit() -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_VIEW_MODE, _mode)
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, _tile_size)
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_COLUMNS, _columns)
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_RELATIVE, _relative)
	DebugLog.line("[layers] view=%s tile=%d cols=%s rel=%s" % ["grid" if _mode == Mode.GRID else "list", _tile_size,
		"auto" if _columns == 0 else str(_columns), "on" if _relative else "off"])


func _make_mode_button(m: int, tip: String, group: ButtonGroup) -> Button:
	var b := _make_glyph_button(_Glyph.LIST if m == Mode.LIST else _Glyph.GRID, tip)
	b.button_group = group
	b.pressed.connect(func() -> void: _on_mode_pressed(m))
	return b


## A small toggle button drawing `glyph` (a `_Glyph` kind) -- ViewOptionsPanel's idiom.
func _make_glyph_button(glyph_kind: int, tip: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = BTN_SIZE
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	b.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	var glyph := _Glyph.new()
	glyph.kind = glyph_kind
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(glyph)
	return b


## Three stacked lines (List), a 2x2 block of squares (Grid), a big and a small square (Relative).
class _Glyph extends Control:
	enum { LIST, GRID, RELATIVE }
	var kind := LIST

	func _draw() -> void:
		var col := ThemeProvider.COLOR_TEXT_BRIGHT
		var c := size * 0.5
		match kind:
			LIST:
				for dy: float in [-4.0, 0.0, 4.0]:
					draw_line(c + Vector2(-6.0, dy), c + Vector2(6.0, dy), col, 1.5)
			GRID:
				for ox: float in [-5.5, 0.5]:
					for oy: float in [-5.5, 0.5]:
						draw_rect(Rect2(c + Vector2(ox, oy), Vector2(5.0, 5.0)), col, true)
			RELATIVE:
				draw_rect(Rect2(c + Vector2(-7.0, -5.0), Vector2(9.0, 9.0)), col, false, 1.4)
				draw_rect(Rect2(c + Vector2(3.5, 0.0), Vector2(4.0, 4.0)), col, true)
