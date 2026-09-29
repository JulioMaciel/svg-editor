class_name LayersViewBar
extends VBoxContainer
## The Layers panel's top bar, two rows.
##   1. View: List / Grid, and -- in Grid -- Relative (a layer's tiles share one scale), the tile Size
##      slider and Cols (Auto, 1..8): the two sizing modes of `TileFlow` (Size only matters on Auto; a
##      fixed column count sizes tiles from the width, so the slider greys out).
##   2. Filter by name (both views) and Expand all / Collapse all.
## Owns its view Settings keys, DockSection's idiom: the control that changes a UI preference persists
## it. `changed` fires live (a slider drag, a Ctrl+wheel step reflow the tiles every tick); Settings are
## written and the `[layers] view=` line logged only when a change COMMITS (a toggle, a column pick, the
## slider's release, the end of a Ctrl+wheel burst) -- every Settings write is a disk save. The filter
## is app-only and never persisted. Built in `_init()`, like ViewOptionsPanel. See
## .claude/docs/LAYERS_PANEL.md "Grid view".

signal changed
## The filter text changed (debounced, FILTER_DEBOUNCE_SEC after the last keystroke).
signal filter_changed(text: String)
## Expand all (`open` true) / Collapse all.
signal expand_all_requested(open: bool)

enum Mode { LIST, GRID }

const SIZE_MIN := 24
const SIZE_MAX := 160
const SIZE_STEP := 4
const MAX_COLUMNS := 8
const BTN_SIZE := Vector2(24, 24)
const FILTER_DEBOUNCE_SEC := 0.12
const STEP_COMMIT_SEC := 0.4  # a Ctrl+wheel burst commits once, this long after its last notch

var _mode := Mode.LIST
var _tile_size := SettingsKeys.DEFAULT_LAYERS_TILE_SIZE
var _columns := SettingsKeys.DEFAULT_LAYERS_TILE_COLUMNS
var _relative := false
var _view_row := HBoxContainer.new()
var _list_btn: Button
var _grid_btn: Button
var _rel_btn: Button
var _slider := HSlider.new()
var _cols := OptionButton.new()
var _dragging := false
var _filter := LineEdit.new()
var _filter_timer := Timer.new()
var _step_timer := Timer.new()


func _init() -> void:
	add_theme_constant_override(&"separation", 2)
	_mode = Mode.GRID if Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_VIEW_MODE, SettingsKeys.DEFAULT_LAYERS_VIEW_MODE) == Mode.GRID else Mode.LIST
	_tile_size = clampi(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_SIZE, SettingsKeys.DEFAULT_LAYERS_TILE_SIZE), SIZE_MIN, SIZE_MAX)
	_columns = clampi(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_COLUMNS, SettingsKeys.DEFAULT_LAYERS_TILE_COLUMNS), 0, MAX_COLUMNS)
	_relative = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_TILE_RELATIVE, false)

	_view_row.add_theme_constant_override(&"separation", 4)
	add_child(_view_row)
	var group := ButtonGroup.new()
	_list_btn = _make_mode_button(Mode.LIST, "List view -- one named row per shape", group)
	_grid_btn = _make_mode_button(Mode.GRID, "Grid view -- one thumbnail per shape, each fitted to the same square", group)
	_view_row.add_child(_list_btn)
	_view_row.add_child(_grid_btn)
	_rel_btn = _make_glyph_button(_Glyph.RELATIVE, "Relative scale -- a layer's tiles share one scale (its largest shape fills its tile), so sizes compare")
	_rel_btn.button_pressed = _relative
	_rel_btn.toggled.connect(_on_relative_toggled)
	_view_row.add_child(_rel_btn)

	_slider.min_value = SIZE_MIN
	_slider.max_value = SIZE_MAX
	_slider.step = SIZE_STEP
	_slider.value = _tile_size
	_slider.custom_minimum_size = Vector2(48.0, 0.0)
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.focus_mode = Control.FOCUS_NONE
	# No wheel: each notch would be a commit (three disk saves), and the wheel over the bar should
	# scroll the dock, not resize its tiles. A drag, a click on the track or Ctrl+wheel over the tiles.
	_slider.scrollable = false
	_slider.value_changed.connect(_on_size_changed)
	_slider.drag_started.connect(func() -> void: _dragging = true)
	_slider.drag_ended.connect(func(_value_changed: bool) -> void:
		_dragging = false
		_commit())
	_view_row.add_child(_slider)

	_cols.add_item("Auto", 0)
	for c in range(1, MAX_COLUMNS + 1):
		_cols.add_item(str(c), c)
	_cols.select(_cols.get_item_index(_columns))
	_cols.focus_mode = Control.FOCUS_NONE
	_cols.tooltip_text = "Tiles per row -- Auto fits as many Size-wide tiles as the column allows"
	_cols.item_selected.connect(_on_columns_selected)
	_view_row.add_child(_cols)

	var find_row := HBoxContainer.new()
	find_row.add_theme_constant_override(&"separation", 4)
	add_child(find_row)
	_filter.placeholder_text = "Filter by name"
	_filter.clear_button_enabled = true
	_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter.text_changed.connect(func(_t: String) -> void: _filter_timer.start(FILTER_DEBOUNCE_SEC))
	_filter.text_submitted.connect(func(_t: String) -> void: _emit_filter())
	find_row.add_child(_filter)
	var expand := _make_glyph_button(_Glyph.EXPAND, "Expand all layers")
	expand.toggle_mode = false
	expand.pressed.connect(func() -> void: expand_all_requested.emit(true))
	find_row.add_child(expand)
	var collapse := _make_glyph_button(_Glyph.COLLAPSE, "Collapse all layers")
	collapse.toggle_mode = false
	collapse.pressed.connect(func() -> void: expand_all_requested.emit(false))
	find_row.add_child(collapse)

	_filter_timer.one_shot = true
	_filter_timer.timeout.connect(_emit_filter)
	add_child(_filter_timer)
	_step_timer.one_shot = true
	_step_timer.timeout.connect(_commit)
	add_child(_step_timer)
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


## The current filter, as typed (the panel lower-cases and trims it).
func filter_text() -> String:
	return _filter.text


## Programmatic twin of a click on the List / Grid toggle (tests, and any caller that switches view).
func set_mode(m: int) -> void:
	_on_mode_pressed(m)


## Programmatic twin of picking `columns` (0 = Auto) in the Cols dropdown.
func set_columns(columns: int) -> void:
	var idx := _cols.get_item_index(clampi(columns, 0, MAX_COLUMNS))
	_cols.select(idx)
	_on_columns_selected(idx)


## Programmatic twin of a click on the Relative toggle.
func set_relative(on: bool) -> void:
	_rel_btn.button_pressed = on  # fires toggled -> _on_relative_toggled when it changes


## Programmatic twin of typing `text` into the filter -- emits at once, no debounce.
func set_filter(text: String) -> void:
	_filter.text = text
	_emit_filter()


## One Ctrl+wheel notch over the tiles: bigger (`delta` > 0) or smaller tiles -- Size on Auto, one
## column fewer / more when Cols is fixed. Live `changed`; commits once the burst ends.
func step(delta: int) -> void:
	if _mode != Mode.GRID or delta == 0:
		return
	if _columns == 0:
		var s := clampi(_tile_size + delta * SIZE_STEP, SIZE_MIN, SIZE_MAX)
		if s == _tile_size:
			return
		_tile_size = s
		_slider.set_value_no_signal(s)
	else:
		var c := clampi(_columns - delta, 1, MAX_COLUMNS)
		if c == _columns:
			return
		_columns = c
		_cols.select(_cols.get_item_index(c))
	changed.emit()
	if _step_timer.is_inside_tree():
		_step_timer.start(STEP_COMMIT_SEC)
	else:
		_commit()


## Test seam: the Size slider, so tests can drive it like a drag.
func slider() -> HSlider:
	return _slider


## Test seam: whether a Ctrl+wheel burst is still waiting to commit.
func step_pending() -> bool:
	return _step_timer.is_inside_tree() and not _step_timer.is_stopped()


func _emit_filter() -> void:
	_filter_timer.stop()
	filter_changed.emit(_filter.text)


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
	_slider.visible = grid
	_cols.visible = grid
	_slider.editable = _columns == 0
	_slider.tooltip_text = "Tile size (px) -- or Ctrl+wheel over the tiles" if _columns == 0 else "Tile size follows the column width while Cols is fixed"
	_list_btn.set_pressed_no_signal(not grid)
	_grid_btn.set_pressed_no_signal(grid)
	_list_btn.queue_redraw()
	_grid_btn.queue_redraw()


func _commit() -> void:
	_step_timer.stop()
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


## A small toggle button drawing `glyph_kind` (a `_Glyph` kind) -- ViewOptionsPanel's idiom.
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


## Three stacked lines (List), a 2x2 block of squares (Grid), a big and a small square (Relative),
## a chevron pair opening / closing (Expand / Collapse all).
class _Glyph extends Control:
	enum { LIST, GRID, RELATIVE, EXPAND, COLLAPSE }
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
			EXPAND, COLLAPSE:
				var d := 1.0 if kind == EXPAND else -1.0  # chevrons point down (open) or up (closed)
				for oy: float in [-3.0, 2.0]:
					var y := c.y + oy
					draw_polyline(PackedVector2Array([Vector2(c.x - 4.0, y - 2.0 * d), Vector2(c.x, y + 2.0 * d),
						Vector2(c.x + 4.0, y - 2.0 * d)]), col, 1.4)
