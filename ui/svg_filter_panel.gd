class_name SvgFilterPanel
extends PanelContainer
## Small floating overlay docked in the canvas's bottom-left corner, shown only while the SVG
## toolbar's Filter button is pressed (editor_shell._on_svg_filter_toggled) -- narrows the SVG
## selection live by fill/stroke colour, area or anchor count. See .claude/docs/SVG_ASSETS.md
## "Filter".
##
## A PURE VIEW, same split SvgMergeDialog/SvgSimplifyDialog use: it holds a scope SNAPSHOT
## (`_rows`, an Array[Dictionary] from SvgFilter.stats -- plain data, not the live tree) and runs no
## filter itself. Every control change emits `criteria_changed(SvgFilter.Criteria)`; the shell runs
## `SvgFilter.match_ids` and calls `set_match_count()` back with the result. `set_scope()` is the
## shell's own seam for handing this panel a fresh snapshot (on open, and after Re-scope/Reset).
##
## Layout, top to bottom: header (title, live match count, Invert, close) | scope row (label +
## Re-scope + Reset) | Fill colour chips + tolerance slider | Stroke colour chips (built only when
## the scope actually has any stroked node) | Area min/max + Anchor-count min/max range sliders |
## Isolate toggle. Chips are round Buttons styled the same way ColorBar's recent-colour swatches are
## (a StyleBoxFlat per state), just circular instead of square-cornered.
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel/
## GradientSnapPanel: the shell wires this panel's setters into it while it's still part of a
## detached, not-yet-in-tree subtree during boot, where _ready() hasn't fired yet.

signal criteria_changed(c: SvgFilter.Criteria)
signal rescope_requested
signal reset_requested
signal isolate_toggled(on: bool)
signal close_requested

const CHIP_SIZE := Vector2(20, 20)
const CHIP_ROW_MAX_H := 96.0
const DEBOUNCE_SEC := 0.1
## Offsets the log-mapped area slider so area 0.0 still lands at a finite (very negative) log rather
## than -INF -- see _slider_to_area.
const AREA_EPS := 0.001
const AREA_STEPS := 1000.0

var _vb := VBoxContainer.new()
var _match_label := Label.new()
var _invert_check := CheckButton.new()
var _scope_label := Label.new()
var _fill_section := VBoxContainer.new()
var _fill_chip_row := HFlowContainer.new()
var _tolerance_slider := HSlider.new()
var _tolerance_label := Label.new()
var _stroke_section := VBoxContainer.new()
var _stroke_chip_row := HFlowContainer.new()
var _area_label := Label.new()
var _area_min_slider := HSlider.new()
var _area_max_slider := HSlider.new()
var _anchors_label := Label.new()
var _anchors_min_slider := HSlider.new()
var _anchors_max_slider := HSlider.new()
var _isolate_check := CheckButton.new()

var _rows: Array[Dictionary] = []
var _fill_palette: Array[Dictionary] = []
var _stroke_palette: Array[Dictionary] = []
var _selected_fill: Dictionary[int, bool] = {}
var _selected_stroke: Dictionary[int, bool] = {}
## {"area_min","area_max","anchors_min","anchors_max"} for the current scope -- SvgFilter.ranges'
## own return shape, cached so the log-mapped area sliders can convert without re-walking `_rows`.
var _ranges: Dictionary = {}
var _generation := 0


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	custom_minimum_size.x = 240.0
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)

	_build_header()
	_build_scope_row()
	_build_fill_section()
	_build_stroke_section()
	_build_geometry_section()
	_build_footer()


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var title := Label.new()
	title.text = "Filter"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	row.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_match_label.text = "0 / 0"
	row.add_child(_match_label)
	_invert_check.text = "Inv"
	_invert_check.focus_mode = Control.FOCUS_NONE
	_invert_check.tooltip_text = "Invert -- select everything that does NOT match, within the current scope"
	_invert_check.toggled.connect(func(_on: bool) -> void: _emit_now())
	row.add_child(_invert_check)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.tooltip_text = "Close"
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(close_btn)
	_vb.add_child(row)


func _build_scope_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_scope_label.text = "Scope: all (0)"
	_scope_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_scope_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scope_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_scope_label)
	var rescope_btn := Button.new()
	rescope_btn.text = "Re-scope"
	rescope_btn.focus_mode = Control.FOCUS_NONE
	rescope_btn.tooltip_text = "Narrow the scope to the current matches"
	rescope_btn.pressed.connect(func() -> void: rescope_requested.emit())
	row.add_child(rescope_btn)
	var reset_btn := Button.new()
	reset_btn.text = "Reset"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.tooltip_text = "Clear every criterion and restore the opening scope"
	reset_btn.pressed.connect(func() -> void: reset_requested.emit())
	row.add_child(reset_btn)
	_vb.add_child(row)


func _build_fill_section() -> void:
	_fill_section.add_theme_constant_override(&"separation", 2)
	var label := Label.new()
	label.text = "Fill"
	label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_fill_section.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = CHIP_ROW_MAX_H
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_fill_chip_row.add_theme_constant_override(&"h_separation", 4)
	_fill_chip_row.add_theme_constant_override(&"v_separation", 4)
	scroll.add_child(_fill_chip_row)
	_fill_section.add_child(scroll)
	var tol_row := HBoxContainer.new()
	tol_row.add_theme_constant_override(&"separation", 8)
	_tolerance_slider.min_value = SvgMerge.MIN_COLOR_TOLERANCE
	_tolerance_slider.max_value = SvgMerge.MAX_COLOR_TOLERANCE
	_tolerance_slider.step = 0.005
	_tolerance_slider.value = SvgMerge.DEFAULT_COLOR_TOLERANCE
	_tolerance_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tolerance_slider.tooltip_text = "How different two colours may be and still chip together"
	_tolerance_slider.value_changed.connect(_on_tolerance_changed)
	tol_row.add_child(_tolerance_slider)
	_tolerance_label.text = "%.1f%%" % (SvgMerge.DEFAULT_COLOR_TOLERANCE * 100.0)
	tol_row.add_child(_tolerance_label)
	_fill_section.add_child(tol_row)
	_vb.add_child(_fill_section)


func _build_stroke_section() -> void:
	_stroke_section.add_theme_constant_override(&"separation", 2)
	var label := Label.new()
	label.text = "Stroke"
	label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_stroke_section.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = CHIP_ROW_MAX_H
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_stroke_chip_row.add_theme_constant_override(&"h_separation", 4)
	_stroke_chip_row.add_theme_constant_override(&"v_separation", 4)
	scroll.add_child(_stroke_chip_row)
	_stroke_section.add_child(scroll)
	_stroke_section.visible = false  # only shown once the scope actually has a stroked node -- see set_scope
	_vb.add_child(_stroke_section)


func _build_geometry_section() -> void:
	_area_label.text = "Area"
	_area_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_vb.add_child(_area_label)
	_area_min_slider.min_value = 0.0
	_area_min_slider.max_value = AREA_STEPS
	_area_min_slider.step = 1.0
	_area_min_slider.tooltip_text = "Minimum area"
	_area_min_slider.value_changed.connect(_on_area_min_changed)
	_vb.add_child(_area_min_slider)
	_area_max_slider.min_value = 0.0
	_area_max_slider.max_value = AREA_STEPS
	_area_max_slider.step = 1.0
	_area_max_slider.value = AREA_STEPS
	_area_max_slider.tooltip_text = "Maximum area"
	_area_max_slider.value_changed.connect(_on_area_max_changed)
	_vb.add_child(_area_max_slider)

	_anchors_label.text = "Anchors"
	_anchors_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_vb.add_child(_anchors_label)
	_anchors_min_slider.step = 1.0
	_anchors_min_slider.tooltip_text = "Minimum anchor count"
	_anchors_min_slider.value_changed.connect(_on_anchors_min_changed)
	_vb.add_child(_anchors_min_slider)
	_anchors_max_slider.step = 1.0
	_anchors_max_slider.tooltip_text = "Maximum anchor count"
	_anchors_max_slider.value_changed.connect(_on_anchors_max_changed)
	_vb.add_child(_anchors_max_slider)


func _build_footer() -> void:
	_isolate_check.text = "Isolate"
	_isolate_check.focus_mode = Control.FOCUS_NONE
	_isolate_check.tooltip_text = "Dim everything that doesn't match -- a view-only aid, never written to the document"
	_isolate_check.toggled.connect(func(on: bool) -> void: isolate_toggled.emit(on))
	_vb.add_child(_isolate_check)


# --- Scope -----------------------------------------------------------------

## Hands the panel a fresh scope snapshot (SvgFilter.stats' own row shape) and resets every control
## to "no constraint" -- called by the shell on open, and again after Re-scope/Reset. Emits nothing
## itself; the shell reads criteria() right after to compute the initial match count.
func set_scope(rows: Array[Dictionary], scope_label: String) -> void:
	_rows = rows
	_scope_label.text = "Scope: %s (%d)" % [scope_label, rows.size()]
	_ranges = SvgFilter.ranges(rows)

	_tolerance_slider.set_value_no_signal(SvgMerge.DEFAULT_COLOR_TOLERANCE)
	_tolerance_label.text = "%.1f%%" % (SvgMerge.DEFAULT_COLOR_TOLERANCE * 100.0)
	_rebuild_fill_chips()
	_rebuild_stroke_chips()

	_area_min_slider.set_value_no_signal(0.0)
	_area_max_slider.set_value_no_signal(AREA_STEPS)
	_update_area_label()

	var anchors_min: float = float(_ranges.get("anchors_min", 0))
	var anchors_max: float = float(_ranges.get("anchors_max", 0))
	_anchors_min_slider.min_value = anchors_min
	_anchors_min_slider.max_value = anchors_max
	_anchors_max_slider.min_value = anchors_min
	_anchors_max_slider.max_value = anchors_max
	_anchors_min_slider.set_value_no_signal(anchors_min)
	_anchors_max_slider.set_value_no_signal(anchors_max)
	_update_anchors_label()

	_invert_check.set_pressed_no_signal(false)
	anchor_bottom_left()  # chip rebuilds change the panel's minimum size -- see the doc comment above


func set_match_count(matched: int, total: int) -> void:
	_match_label.text = "%d / %d" % [matched, total]


# --- Fill / Stroke chips ----------------------------------------------------

func _on_tolerance_changed(v: float) -> void:
	_tolerance_label.text = "%.1f%%" % (v * 100.0)
	_rebuild_fill_chips()
	_rebuild_stroke_chips()
	anchor_bottom_left()
	_schedule_update()


func _rebuild_fill_chips() -> void:
	_selected_fill.clear()
	for child in _fill_chip_row.get_children():
		child.queue_free()
	_fill_palette = SvgFilter.palette(_rows, "fill", _tolerance_slider.value)
	for i in _fill_palette.size():
		_fill_chip_row.add_child(_make_chip(_fill_palette[i], i, _selected_fill))


func _rebuild_stroke_chips() -> void:
	_selected_stroke.clear()
	for child in _stroke_chip_row.get_children():
		child.queue_free()
	_stroke_palette = SvgFilter.palette(_rows, "stroke", _tolerance_slider.value)
	_stroke_section.visible = not _stroke_palette.is_empty()
	for i in _stroke_palette.size():
		_stroke_chip_row.add_child(_make_chip(_stroke_palette[i], i, _selected_stroke))


## A round colour swatch toggle button -- same StyleBoxFlat-per-state idiom as ColorBar's recent-
## colour history swatches, just circular (full corner radius) instead of lightly rounded.
func _make_chip(entry: Dictionary, index: int, selected: Dictionary[int, bool]) -> Button:
	var c: Color = entry["color"]
	var count := int(entry["count"])
	var b := Button.new()
	b.custom_minimum_size = CHIP_SIZE
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "#%s  (%d)" % [c.to_html(false), count]
	var style := StyleBoxFlat.new()
	style.bg_color = c
	style.set_corner_radius_all(int(CHIP_SIZE.x * 0.5))
	var active_style := style.duplicate() as StyleBoxFlat
	active_style.border_color = ThemeProvider.COLOR_TEXT_BRIGHT
	active_style.set_border_width_all(2)
	b.add_theme_stylebox_override(&"normal", style)
	b.add_theme_stylebox_override(&"hover", active_style)
	b.add_theme_stylebox_override(&"pressed", active_style)
	b.add_theme_stylebox_override(&"hover_pressed", active_style)
	b.toggled.connect(func(on: bool) -> void:
		if on:
			selected[index] = true
		else:
			selected.erase(index)
		_emit_now())
	return b


# --- Geometry sliders --------------------------------------------------------

func _on_area_min_changed(v: float) -> void:
	if v > _area_max_slider.value:
		_area_max_slider.set_value_no_signal(v)
	_update_area_label()
	_schedule_update()


func _on_area_max_changed(v: float) -> void:
	if v < _area_min_slider.value:
		_area_min_slider.set_value_no_signal(v)
	_update_area_label()
	_schedule_update()


func _on_anchors_min_changed(v: float) -> void:
	if v > _anchors_max_slider.value:
		_anchors_max_slider.set_value_no_signal(v)
	_update_anchors_label()
	_schedule_update()


func _on_anchors_max_changed(v: float) -> void:
	if v < _anchors_min_slider.value:
		_anchors_min_slider.set_value_no_signal(v)
	_update_anchors_label()
	_schedule_update()


func _update_area_label() -> void:
	var lo := _slider_to_area(_area_min_slider.value)
	var hi := _slider_to_area(_area_max_slider.value)
	_area_label.text = "Area  %s – %s" % [_format_area(lo), _format_area(hi)]


func _update_anchors_label() -> void:
	_anchors_label.text = "Anchors  %d – %d" % [int(_anchors_min_slider.value), int(_anchors_max_slider.value)]


static func _format_area(a: float) -> String:
	if a >= 1000.0:
		return "%.1fk" % (a / 1000.0)
	return "%.2f" % a


## Maps a 0..AREA_STEPS slider position onto the scope's own [area_min, area_max] span, log-scaled so
## a document with both slivers and huge backdrops keeps every size adjustable -- area spans orders
## of magnitude far more than anchor counts do. AREA_EPS keeps area 0.0 reachable at slider position 0
## instead of requiring -INF in log space.
func _slider_to_area(v: float) -> float:
	var lo: float = float(_ranges.get("area_min", 0.0))
	var hi: float = float(_ranges.get("area_max", 0.0))
	if hi <= lo:
		return lo
	var log_lo := log(lo + AREA_EPS)
	var log_hi := log(hi + AREA_EPS)
	var t := v / AREA_STEPS
	return exp(lerp(log_lo, log_hi, t)) - AREA_EPS


func _area_constrained() -> bool:
	return _area_min_slider.value > 0.0 or _area_max_slider.value < AREA_STEPS


func _anchors_constrained() -> bool:
	return _anchors_min_slider.value > _anchors_min_slider.min_value \
		or _anchors_max_slider.value < _anchors_max_slider.max_value


# --- Criteria / emission ------------------------------------------------------

## Reads the live controls into a fresh Criteria -- never held, always rebuilt so the shell's copy
## can never alias the panel's own widget state.
func criteria() -> SvgFilter.Criteria:
	var c := SvgFilter.Criteria.new()
	c.color_tolerance = _tolerance_slider.value
	for idx in _selected_fill.keys():
		var fill_entry: Dictionary = _fill_palette[idx]
		var fill_color: Color = fill_entry["color"]
		c.fills.append(fill_color)
	for idx in _selected_stroke.keys():
		var stroke_entry: Dictionary = _stroke_palette[idx]
		var stroke_color: Color = stroke_entry["color"]
		c.strokes.append(stroke_color)
	if _area_constrained():
		c.area_min = _slider_to_area(_area_min_slider.value)
		c.area_max = _slider_to_area(_area_max_slider.value)
	if _anchors_constrained():
		c.anchors_min = int(_anchors_min_slider.value)
		c.anchors_max = int(_anchors_max_slider.value)
	c.invert = _invert_check.button_pressed
	return c


## Chips/checkboxes/Invert fire immediately (no debounce -- a discrete click, not a drag). Bumping
## the generation also cancels any pending debounced slider emit, so a chip click right after a
## slider drag can't be overwritten by a stale scheduled one.
func _emit_now() -> void:
	_generation += 1
	criteria_changed.emit(criteria())


## Sliders debounce -- see SvgMergeDialog._schedule_preview, the identical generation-guarded idiom.
func _schedule_update() -> void:
	_generation += 1
	var gen := _generation
	var tree := get_tree()
	if tree == null:
		criteria_changed.emit(criteria())  # no live SceneTree (e.g. a unit test) -- fire synchronously
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			criteria_changed.emit(criteria()))


# --- Layout ------------------------------------------------------------------

## Anchors to the parent's bottom-left corner -- copied from GradientSnapPanel.anchor_bottom_left
## (all bottom-left panels share this corner; the SVG kind's own tool column never shows any of the
## grid kind's Curve/Dup Scale/Gradient panels, so there is no overlap to arbitrate). Re-called at
## the end of every set_scope() and every chip rebuild, since either can change the panel's own
## minimum size.
func anchor_bottom_left(margin: float = 8.0) -> void:
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var target_size := _vb.get_combined_minimum_size() + panel_margin
	anchor_left = 0.0
	anchor_top = 1.0
	anchor_right = 0.0
	anchor_bottom = 1.0
	offset_left = margin
	offset_right = margin + target_size.x
	offset_bottom = -margin
	offset_top = -margin - target_size.y
