class_name GridFilterPanel
extends PanelContainer
## Small floating overlay docked in the canvas's TOP-left corner, shown only while the grid
## toolbar's Filter button is pressed (editor_shell._on_grid_filter_toggled) -- narrows the face
## selection live by fill colour, area, vertex count, layer, role or side tag. See
## .claude/docs/FILTER.md.
##
## The grid twin of ui/svg_filter_panel.gd -- same pure-view split (holds a scope SNAPSHOT, `_rows`,
## an Array[Dictionary] from GridFilter.stats, and runs no filter itself; every control change emits
## `criteria_changed(GridFilter.Criteria)`, the shell runs GridFilter.match_ids and calls
## set_match_count() back with the result). Like SvgFilterPanel this has a STROKE section -- TWO of
## them, actually, since a face's clear button can only ever serve one selection group: STROKE
## (Stroked/Unstroked presence, the ROLE row's own template) and STROKE COLOUR (chips, the FILL
## section's own template). Four more axes have no SVG counterpart at all: LAYER, ROLE (Normal/
## Border/Instance), PAINT (Flat/Gradient/Textured) and SIDE (three short rows: Left/Center/
## Right, Top/Center/Bottom, Inner/Outer). Every one of the six self-hides when the scope offers no
## real choice on that axis (e.g. every face on one layer, or nothing in scope stroked), the same way
## SvgFilterPanel's own STROKE section already hides itself when the scope has no stroked node.
##
## Anchored top-LEFT, not bottom-left: the grid kind's bottom-left corner already hosts three
## tool-scoped overlays (DupScalePanel/CurveKindPanel/GradientSnapPanel), and this is a PERSISTENT
## overlay like the SVG Filter/Colors pair, not tool-scoped -- there is no free moment to share that
## corner with the trio, so it takes the otherwise-unused top-left one instead. See
## ThemeProvider.make_floating_panel_style's doc comment for the load-bearing sizing rules this
## reuses (stylebox's own get_minimum_size, never get_combined_minimum_size() on self; never
## set_anchors_and_offsets_preset).
##
## Layout: a fixed header (title + live match count + close) and footer (Isolate) sandwich a
## SCROLLING body. Body sections, top to bottom: scope line | Re-scope / Reset / Invert | Fill
## chips + colour tolerance | Layer toggles | Role toggles | Paint toggles | Side toggles (3 rows) |
## Area min/max | Anchors min/max | two one-click presets.
##
## Three layout rules are load-bearing (learned the hard way on SvgFilterPanel, ported here
## verbatim -- see that class's own doc comment for the full story):
##
##   * Colour chips (and every LAYER/ROLE/PAINT/SIDE toggle row) live in a GridContainer/HBoxContainer
##     with a FIXED size, never an HFlowContainer.
##   * The scrolling body's height is set explicitly (`_apply_body_height`), not inherited.
##   * A rebuild must `remove_child` BEFORE `queue_free` -- `queue_free` is deferred, so a stale
##     child otherwise lingers for the rest of the frame and the rebuilt row draws doubled.
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel/
## SvgFilterPanel: the shell wires this panel's setters into it while it's still part of a
## detached, not-yet-in-tree subtree during boot, where _ready() hasn't fired yet.

signal criteria_changed(c: GridFilter.Criteria)
signal rescope_requested
signal reset_requested
signal isolate_toggled(on: bool)
signal close_requested

const CONTENT_W := 248.0
const CHIP_SIZE := Vector2(20, 20)
const CHIP_COLUMNS := 10
## How tall the chip grid may grow before it scrolls, in rows.
const CHIP_ROWS_SHOWN := 3
const TOGGLE_COLUMNS := 2  ## LAYER's own grid -- text toggles need more width than a colour chip
const DEBOUNCE_SEC := 0.1
## Offsets the log-mapped area slider so area 0.0 still lands at a finite (very negative) log rather
## than -INF -- see _slider_to_area.
const AREA_EPS := 0.001
const AREA_STEPS := 1000.0
## Fallback body-height cap for a panel with no sized parent (unit tests).
const BODY_H_FALLBACK := 460.0
## Rough height of the fixed header + footer + separators, kept out of the body's own cap.
const CHROME_H := 96.0
## "Slivers" preset: everything at or under this fraction of the scope's largest area.
const SLIVER_FRACTION := 0.01
## "Complex" preset: shapes at or above this vertex count (clamped into the scope's own range).
const COMPLEX_ANCHORS := 32

var _vb := VBoxContainer.new()
var _body: ScrollContainer
var _body_vb := VBoxContainer.new()
var _match_label := Label.new()
var _invert_check := Button.new()
var _scope_label := Label.new()

var _fill_section := VBoxContainer.new()
var _fill_chip_row := GridContainer.new()
var _fill_clear_btn := Button.new()
var _tolerance_slider := HSlider.new()
var _tolerance_label := Label.new()

var _layer_section := VBoxContainer.new()
var _layer_toggle_row := GridContainer.new()
var _layer_clear_btn := Button.new()

var _role_section := VBoxContainer.new()
var _role_toggle_row := HBoxContainer.new()
var _role_clear_btn := Button.new()

var _paint_section := VBoxContainer.new()
var _paint_toggle_row := HBoxContainer.new()
var _paint_clear_btn := Button.new()

var _stroke_section := VBoxContainer.new()
var _stroke_toggle_row := HBoxContainer.new()
var _stroke_clear_btn := Button.new()

var _stroke_color_section := VBoxContainer.new()
var _stroke_chip_row := GridContainer.new()
var _stroke_color_clear_btn := Button.new()

var _side_section := VBoxContainer.new()
var _side_h_row := HBoxContainer.new()
var _side_v_row := HBoxContainer.new()
var _side_r_row := HBoxContainer.new()
var _side_clear_btn := Button.new()

var _area_label := Label.new()
var _area_min_slider := HSlider.new()
var _area_max_slider := HSlider.new()
var _area_min_value := Label.new()
var _area_max_value := Label.new()
var _anchors_label := Label.new()
var _anchors_min_slider := HSlider.new()
var _anchors_max_slider := HSlider.new()
var _anchors_min_value := Label.new()
var _anchors_max_value := Label.new()
var _empty_label := Label.new()
var _isolate_check := CheckButton.new()

var _rows: Array[Dictionary] = []
var _fill_palette: Array[Dictionary] = []
var _layer_entries: Array[Dictionary] = []
var _role_entries: Array[Dictionary] = []
var _paint_entries: Array[Dictionary] = []
var _stroke_entries: Array[Dictionary] = []
var _stroke_palette: Array[Dictionary] = []
var _side_entries: Array[Dictionary] = []
var _selected_fill: Dictionary[int, bool] = {}
var _selected_layer: Dictionary[int, bool] = {}
var _selected_role: Dictionary[int, bool] = {}
var _selected_paint: Dictionary[int, bool] = {}
var _selected_stroke: Dictionary[int, bool] = {}
var _selected_stroke_color: Dictionary[int, bool] = {}
var _selected_side: Dictionary[int, bool] = {}
## {"area_min","area_max","anchors_min","anchors_max"} for the current scope -- GridFilter.ranges'
## own return shape, cached so the log-mapped area sliders can convert without re-walking `_rows`.
var _ranges: Dictionary = {}
var _generation := 0
var _margin := 8.0


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb.add_theme_constant_override(&"separation", 4)
	add_child(_vb)

	_build_header()
	_vb.add_child(HSeparator.new())
	_build_body()
	_vb.add_child(HSeparator.new())
	_build_footer()


# --- Construction --------------------------------------------------------------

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
	_match_label.tooltip_text = "Matching shapes / shapes in scope"
	row.add_child(_match_label)
	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.flat = true
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.tooltip_text = "Close"
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(close_btn)
	_vb.add_child(row)


func _build_body() -> void:
	_body = ScrollContainer.new()
	_body.custom_minimum_size = Vector2(CONTENT_W, BODY_H_FALLBACK)
	_body.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_vb.add_theme_constant_override(&"separation", 8)
	_body_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_body_vb)

	_build_scope_rows()
	_build_fill_section()
	_build_layer_section()
	_build_role_section()
	_build_paint_section()
	_build_stroke_section()
	_build_stroke_color_section()
	_build_side_section()
	_build_geometry_section()
	_build_presets_row()
	_build_empty_label()

	_vb.add_child(_body)


func _build_scope_rows() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	row.add_child(_dim_label("Scope"))
	_scope_label.text = "all - 0"
	_scope_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	# Single line, ellipsized -- a wrapping scope line squeezes the action buttons below it into a
	# three-row mess on a big asset, the same fix SvgFilterPanel already needed.
	_scope_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_scope_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_scope_label)
	_body_vb.add_child(row)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 4)
	var rescope_btn := _small_button("Re-scope", "Narrow the scope to the current matches")
	rescope_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rescope_btn.pressed.connect(func() -> void: rescope_requested.emit())
	actions.add_child(rescope_btn)
	var reset_btn := _small_button("Reset", "Clear every criterion and restore the opening scope")
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(func() -> void: reset_requested.emit())
	actions.add_child(reset_btn)
	# A real labelled toggle, not a two-letter "Inv" checkbox: it inverts the whole result, which is
	# far too consequential to read as an abbreviation.
	_invert_check.text = "Invert"
	_invert_check.toggle_mode = true
	_invert_check.focus_mode = Control.FOCUS_NONE
	_invert_check.tooltip_text = "Select everything that does NOT match, within the current scope"
	_invert_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invert_check.add_theme_font_size_override(&"font_size", 11)
	_invert_check.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	_invert_check.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	_invert_check.toggled.connect(func(_on: bool) -> void: _emit_now())
	actions.add_child(_invert_check)
	_body_vb.add_child(actions)


func _build_fill_section() -> void:
	_fill_section.add_theme_constant_override(&"separation", 3)
	_fill_section.add_child(_section_header("FILL", _fill_clear_btn,
		"Clear the fill-colour filter", _on_clear_fill))
	_fill_section.add_child(_chip_scroll(_fill_chip_row))

	var tol_row := HBoxContainer.new()
	tol_row.add_theme_constant_override(&"separation", 6)
	tol_row.add_child(_dim_label("Tolerance"))
	_tolerance_slider.min_value = ColorMetric.MIN_TOLERANCE
	_tolerance_slider.max_value = ColorMetric.MAX_TOLERANCE
	_tolerance_slider.step = 0.005
	_tolerance_slider.value = ColorMetric.DEFAULT_TOLERANCE
	_tolerance_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tolerance_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tolerance_slider.tooltip_text = "How different two colours may be and still chip together"
	_tolerance_slider.value_changed.connect(_on_tolerance_changed)
	tol_row.add_child(_tolerance_slider)
	_tolerance_label.text = _percent(ColorMetric.DEFAULT_TOLERANCE)
	_tolerance_label.custom_minimum_size.x = 38.0
	_tolerance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tolerance_label.add_theme_font_size_override(&"font_size", 11)
	tol_row.add_child(_tolerance_label)
	_fill_section.add_child(tol_row)
	_body_vb.add_child(_fill_section)


func _build_layer_section() -> void:
	_layer_section.add_theme_constant_override(&"separation", 3)
	_layer_section.add_child(_section_header("LAYER", _layer_clear_btn,
		"Clear the layer filter", _on_clear_layer))
	_layer_toggle_row.columns = TOGGLE_COLUMNS
	_layer_toggle_row.add_theme_constant_override(&"h_separation", 4)
	_layer_toggle_row.add_theme_constant_override(&"v_separation", 4)
	_layer_section.add_child(_layer_toggle_row)
	_layer_section.visible = false  # only shown once the scope actually spans 2+ layers -- see set_scope
	_body_vb.add_child(_layer_section)


func _build_role_section() -> void:
	_role_section.add_theme_constant_override(&"separation", 3)
	_role_section.add_child(_section_header("ROLE", _role_clear_btn,
		"Clear the role filter", _on_clear_role))
	_role_toggle_row.add_theme_constant_override(&"separation", 4)
	_role_section.add_child(_role_toggle_row)
	_role_section.visible = false  # only shown once the scope actually spans 2+ roles -- see set_scope
	_body_vb.add_child(_role_section)


func _build_paint_section() -> void:
	_paint_section.add_theme_constant_override(&"separation", 3)
	_paint_section.add_child(_section_header("PAINT", _paint_clear_btn,
		"Clear the paint-kind filter", _on_clear_paint))
	_paint_toggle_row.add_theme_constant_override(&"separation", 4)
	_paint_section.add_child(_paint_toggle_row)
	_paint_section.visible = false  # only shown once the scope actually spans 2+ paint kinds -- see set_scope
	_body_vb.add_child(_paint_section)


func _build_stroke_section() -> void:
	_stroke_section.add_theme_constant_override(&"separation", 3)
	_stroke_section.add_child(_section_header("STROKE", _stroke_clear_btn,
		"Clear the stroke-presence filter", _on_clear_stroke))
	_stroke_toggle_row.add_theme_constant_override(&"separation", 4)
	_stroke_section.add_child(_stroke_toggle_row)
	_stroke_section.visible = false  # only shown once the scope actually spans both stroked and unstroked -- see set_scope
	_body_vb.add_child(_stroke_section)


func _build_stroke_color_section() -> void:
	_stroke_color_section.add_theme_constant_override(&"separation", 3)
	_stroke_color_section.add_child(_section_header("STROKE COLOUR", _stroke_color_clear_btn,
		"Clear the stroke-colour filter", _on_clear_stroke_color))
	_stroke_color_section.add_child(_chip_scroll(_stroke_chip_row))
	_stroke_color_section.visible = false  # only shown once the scope has at least one stroked face -- see set_scope
	_body_vb.add_child(_stroke_color_section)


func _build_side_section() -> void:
	_side_section.add_theme_constant_override(&"separation", 3)
	_side_section.add_child(_section_header("SIDE", _side_clear_btn,
		"Clear the side-tag filter", _on_clear_side))
	for row in [_side_h_row, _side_v_row, _side_r_row]:
		row.add_theme_constant_override(&"separation", 4)
		_side_section.add_child(row)
	_side_section.visible = false  # only shown once the scope has at least one tagged face -- see set_scope
	_body_vb.add_child(_side_section)


func _build_geometry_section() -> void:
	var area := VBoxContainer.new()
	area.add_theme_constant_override(&"separation", 3)
	area.add_child(_range_header("AREA", _area_label))
	area.add_child(_range_row("min", _area_min_slider, _area_min_value,
		0.0, AREA_STEPS, 1.0, 0.0, _on_area_min_changed))
	area.add_child(_range_row("max", _area_max_slider, _area_max_value,
		0.0, AREA_STEPS, 1.0, AREA_STEPS, _on_area_max_changed))
	_body_vb.add_child(area)

	var anchors := VBoxContainer.new()
	anchors.add_theme_constant_override(&"separation", 3)
	anchors.add_child(_range_header("ANCHORS", _anchors_label))
	anchors.add_child(_range_row("min", _anchors_min_slider, _anchors_min_value,
		0.0, 1.0, 1.0, 0.0, _on_anchors_min_changed))
	anchors.add_child(_range_row("max", _anchors_max_slider, _anchors_max_value,
		0.0, 1.0, 1.0, 1.0, _on_anchors_max_changed))
	_body_vb.add_child(anchors)


## Two one-click starting points for the job this panel actually gets opened for: finding
## sub-pixel debris and over-detailed shapes. Both just drive the sliders, so the UI keeps showing
## exactly what is being filtered rather than hiding it in a mode.
func _build_presets_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	row.add_child(_dim_label("Find"))
	var slivers := _small_button("Slivers",
		"Shapes at or under %d%% of the largest area in scope" % int(SLIVER_FRACTION * 100.0))
	slivers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slivers.pressed.connect(_on_preset_slivers)
	row.add_child(slivers)
	var complex := _small_button("Complex", "Shapes with %d+ vertices" % COMPLEX_ANCHORS)
	complex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	complex.pressed.connect(_on_preset_complex)
	row.add_child(complex)
	_body_vb.add_child(row)


func _build_empty_label() -> void:
	_empty_label.text = "Nothing in scope."
	_empty_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_empty_label.visible = false
	_body_vb.add_child(_empty_label)


func _build_footer() -> void:
	_isolate_check.text = "Isolate"
	_isolate_check.focus_mode = Control.FOCUS_NONE
	_isolate_check.tooltip_text = "Dim everything that doesn't match -- a view-only aid, never written to the document"
	_isolate_check.toggled.connect(func(on: bool) -> void: isolate_toggled.emit(on))
	_vb.add_child(_isolate_check)


# --- Small builders ------------------------------------------------------------

func _dim_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	l.add_theme_font_size_override(&"font_size", 11)
	return l


func _small_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.add_theme_font_size_override(&"font_size", 11)
	return b


## "FILL" plus a right-aligned clear button that only lights up while that section filters anything.
func _section_header(title: String, clear_btn: Button, tip: String, on_clear: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	row.add_child(_dim_label(title))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	clear_btn.text = "clear"
	clear_btn.flat = true
	clear_btn.disabled = true
	clear_btn.focus_mode = Control.FOCUS_NONE
	clear_btn.tooltip_text = tip
	clear_btn.add_theme_font_size_override(&"font_size", 10)
	clear_btn.pressed.connect(on_clear)
	row.add_child(clear_btn)
	return row


## A fixed-column chip grid inside a height-capped scroll. See the class doc for why this is a
## GridContainer and not an HFlowContainer.
func _chip_scroll(grid: GridContainer) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = float(CHIP_ROWS_SHOWN) * (CHIP_SIZE.y + 4.0)
	grid.columns = CHIP_COLUMNS
	grid.add_theme_constant_override(&"h_separation", 4)
	grid.add_theme_constant_override(&"v_separation", 4)
	scroll.add_child(grid)
	return scroll


## "AREA" plus the live span it currently covers, right-aligned.
func _range_header(title: String, value_label: Label) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	row.add_child(_dim_label(title))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	value_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	value_label.add_theme_font_size_override(&"font_size", 11)
	row.add_child(value_label)
	return row


## One labelled slider line: "min [====O----] 12.4". The first version stacked two bare sliders with
## no way to tell which end each one drove.
func _range_row(tag: String, slider: HSlider, value_label: Label, lo: float, hi: float,
		step: float, start: float, on_changed: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag_label := _dim_label(tag)
	tag_label.custom_minimum_size.x = 22.0
	row.add_child(tag_label)
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = start
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(on_changed)
	row.add_child(slider)
	value_label.add_theme_font_size_override(&"font_size", 11)
	value_label.custom_minimum_size.x = 48.0
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row


# --- Scope -----------------------------------------------------------------

## Hands the panel a fresh scope snapshot (GridFilter.stats' own row shape) and resets every control
## to "no constraint" -- called by the shell on open, and again after Re-scope/Reset. Emits nothing
## itself; the shell reads criteria() right after to compute the initial match count.
func set_scope(rows: Array[Dictionary], scope_label: String) -> void:
	_rows = rows
	_scope_label.text = "%s - %d" % [scope_label, rows.size()]
	_scope_label.tooltip_text = "%d shape%s in scope" % [rows.size(), "" if rows.size() == 1 else "s"]
	_ranges = GridFilter.ranges(rows)

	_tolerance_slider.set_value_no_signal(ColorMetric.DEFAULT_TOLERANCE)
	_tolerance_label.text = _percent(ColorMetric.DEFAULT_TOLERANCE)
	_rebuild_fill_chips()
	_rebuild_layer_toggles()
	_rebuild_role_toggles()
	_rebuild_paint_toggles()
	_rebuild_stroke_toggles()
	_rebuild_stroke_chips()
	_rebuild_side_toggles()

	_area_min_slider.set_value_no_signal(0.0)
	_area_max_slider.set_value_no_signal(AREA_STEPS)
	_update_area_labels()

	var anchors_min: float = float(_ranges.get("anchors_min", 0))
	var anchors_max: float = float(_ranges.get("anchors_max", 0))
	for s: HSlider in [_anchors_min_slider, _anchors_max_slider]:
		s.min_value = anchors_min
		s.max_value = maxf(anchors_max, anchors_min)
	_anchors_min_slider.set_value_no_signal(anchors_min)
	_anchors_max_slider.set_value_no_signal(anchors_max)
	_update_anchors_labels()

	_invert_check.set_pressed_no_signal(false)
	_empty_label.visible = rows.is_empty()
	anchor_top_left(_margin)  # rebuilds change the body's height -- see the class doc


## The live readout in the header. The matched half goes accent-coloured while a filter is actually
## narrowing something, so "is this doing anything?" is answerable at a glance.
func set_match_count(matched: int, total: int) -> void:
	_match_label.text = "%d / %d" % [matched, total]
	var narrowed := matched != total
	_match_label.add_theme_color_override(&"font_color",
		ThemeProvider.COLOR_ACCENT if narrowed else ThemeProvider.COLOR_TEXT)


# --- Fill chips ----------------------------------------------------------------

func _on_tolerance_changed(v: float) -> void:
	_tolerance_label.text = _percent(v)
	_rebuild_fill_chips()
	_rebuild_stroke_chips()
	anchor_top_left(_margin)
	_schedule_update()


func _rebuild_fill_chips() -> void:
	_selected_fill.clear()
	_fill_palette = GridFilter.palette(_rows, _tolerance_slider.value)
	_fill_clear_btn.disabled = true
	for child in _fill_chip_row.get_children():
		# remove_child BEFORE queue_free: queue_free is deferred, so a plain queue_free would leave
		# the old chips in the tree for the rest of the frame and the rebuilt grid would draw double.
		_fill_chip_row.remove_child(child)
		child.queue_free()
	for i in _fill_palette.size():
		_fill_chip_row.add_child(_make_chip(_fill_palette[i], i, _selected_fill, _fill_clear_btn))


## A round colour swatch toggle. Carries its own dark outline so a near-black fill still reads
## against the panel, and lights up in the app's selection orange when picked -- the same colour the
## canvas outlines a selected face in.
func _make_chip(entry: Dictionary, index: int, selected: Dictionary[int, bool],
		clear_btn: Button) -> Button:
	var c: Color = entry["color"]
	var count := int(entry["count"])
	var b := Button.new()
	b.custom_minimum_size = CHIP_SIZE
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "#%s\n%d shape%s" % [c.to_html(false), count, "" if count == 1 else "s"]
	var radius := int(CHIP_SIZE.x * 0.5)
	var style := StyleBoxFlat.new()
	style.bg_color = c
	style.set_corner_radius_all(radius)
	style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	style.set_border_width_all(1)
	var hover := style.duplicate() as StyleBoxFlat
	hover.border_color = ThemeProvider.COLOR_TEXT_BRIGHT
	hover.set_border_width_all(2)
	var active := style.duplicate() as StyleBoxFlat
	active.border_color = ThemeProvider.COLOR_SELECTED
	active.set_border_width_all(3)
	b.add_theme_stylebox_override(&"normal", style)
	b.add_theme_stylebox_override(&"hover", hover)
	b.add_theme_stylebox_override(&"pressed", active)
	b.add_theme_stylebox_override(&"hover_pressed", active)
	b.toggled.connect(func(on: bool) -> void:
		if on:
			selected[index] = true
		else:
			selected.erase(index)
		clear_btn.disabled = selected.is_empty()
		_emit_now())
	return b


func _on_clear_fill() -> void:
	_clear_toggle_group([_fill_chip_row] as Array[Container], _selected_fill, _fill_clear_btn)


# --- Layer / Role / Paint / Side toggles ---------------------------------------

## A rectangular text toggle -- the LAYER/ROLE/PAINT/SIDE counterpart of _make_chip's round colour
## swatch. `index` keys into whichever entries array the caller rebuilt from (GridFilter.layers_in/
## roles_in/paints_in/sides_in), NOT necessarily the button's position within its own container --
## SIDE splits one entries array across three rows, so its index must stay the entry's own.
func _make_text_toggle(text: String, tip: String, index: int, selected: Dictionary[int, bool],
		clear_btn: Button) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.add_theme_font_size_override(&"font_size", 11)
	b.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	b.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.toggled.connect(func(on: bool) -> void:
		if on:
			selected[index] = true
		else:
			selected.erase(index)
		clear_btn.disabled = selected.is_empty()
		_emit_now())
	return b


static func _count_tip(count: int) -> String:
	return "%d shape%s" % [count, "" if count == 1 else "s"]


func _rebuild_layer_toggles() -> void:
	_selected_layer.clear()
	_layer_entries = GridFilter.layers_in(_rows)
	_layer_clear_btn.disabled = true
	for child in _layer_toggle_row.get_children():
		_layer_toggle_row.remove_child(child)
		child.queue_free()
	for i in _layer_entries.size():
		var entry: Dictionary = _layer_entries[i]
		var btn := _make_text_toggle(String(entry["name"]), _count_tip(int(entry["count"])),
			i, _selected_layer, _layer_clear_btn)
		_layer_toggle_row.add_child(btn)
	# Only worth offering once the scope actually spans more than one layer -- one-layer scope has
	# nothing for this axis to narrow, the same self-hiding SvgFilterPanel's STROKE section does.
	_layer_section.visible = _layer_entries.size() > 1


func _on_clear_layer() -> void:
	_clear_toggle_group([_layer_toggle_row] as Array[Container], _selected_layer, _layer_clear_btn)


func _rebuild_role_toggles() -> void:
	_selected_role.clear()
	_role_entries = GridFilter.roles_in(_rows)
	_role_clear_btn.disabled = true
	for child in _role_toggle_row.get_children():
		_role_toggle_row.remove_child(child)
		child.queue_free()
	for i in _role_entries.size():
		var entry: Dictionary = _role_entries[i]
		var label := GridFilter.role_label(int(entry["role"]))
		var btn := _make_text_toggle(label, _count_tip(int(entry["count"])),
			i, _selected_role, _role_clear_btn)
		_role_toggle_row.add_child(btn)
	_role_section.visible = _role_entries.size() > 1


func _on_clear_role() -> void:
	_clear_toggle_group([_role_toggle_row] as Array[Container], _selected_role, _role_clear_btn)


func _rebuild_paint_toggles() -> void:
	_selected_paint.clear()
	_paint_entries = GridFilter.paints_in(_rows)
	_paint_clear_btn.disabled = true
	for child in _paint_toggle_row.get_children():
		_paint_toggle_row.remove_child(child)
		child.queue_free()
	for i in _paint_entries.size():
		var entry: Dictionary = _paint_entries[i]
		var label := GridFilter.paint_label(int(entry["paint"]))
		var btn := _make_text_toggle(label, _count_tip(int(entry["count"])),
			i, _selected_paint, _paint_clear_btn)
		_paint_toggle_row.add_child(btn)
	_paint_section.visible = _paint_entries.size() > 1


func _on_clear_paint() -> void:
	_clear_toggle_group([_paint_toggle_row] as Array[Container], _selected_paint, _paint_clear_btn)


func _rebuild_stroke_toggles() -> void:
	_selected_stroke.clear()
	_stroke_entries = GridFilter.strokes_in(_rows)
	_stroke_clear_btn.disabled = true
	for child in _stroke_toggle_row.get_children():
		_stroke_toggle_row.remove_child(child)
		child.queue_free()
	for i in _stroke_entries.size():
		var entry: Dictionary = _stroke_entries[i]
		var label := GridFilter.stroke_label(bool(entry["stroked"]))
		var btn := _make_text_toggle(label, _count_tip(int(entry["count"])),
			i, _selected_stroke, _stroke_clear_btn)
		_stroke_toggle_row.add_child(btn)
	_stroke_section.visible = _stroke_entries.size() > 1


func _on_clear_stroke() -> void:
	_clear_toggle_group([_stroke_toggle_row] as Array[Container], _selected_stroke, _stroke_clear_btn)


func _rebuild_stroke_chips() -> void:
	_selected_stroke_color.clear()
	_stroke_palette = GridFilter.palette(_rows, _tolerance_slider.value, "stroke", "has_stroke")
	_stroke_color_clear_btn.disabled = true
	for child in _stroke_chip_row.get_children():
		_stroke_chip_row.remove_child(child)
		child.queue_free()
	for i in _stroke_palette.size():
		_stroke_chip_row.add_child(_make_chip(_stroke_palette[i], i, _selected_stroke_color, _stroke_color_clear_btn))
	# Shown as soon as ONE face is stroked -- a single stroke colour is still worth chipping, the
	# same rule SvgFilterPanel's own STROKE chip section uses (unlike the presence row above, which
	# needs BOTH stroked and unstroked faces present to have anything to narrow).
	_stroke_color_section.visible = not _stroke_palette.is_empty()


func _on_clear_stroke_color() -> void:
	_clear_toggle_group([_stroke_chip_row] as Array[Container], _selected_stroke_color, _stroke_color_clear_btn)


## Splits GridFilter.sides_in's flat, axis-prefixed token list back into its own three rows
## (h:/v:/r: -- see GridFilter._sides_of's doc comment for why the prefix exists) and hides
## whichever row has nothing tagged in the current scope, independently of the other two.
func _rebuild_side_toggles() -> void:
	_selected_side.clear()
	_side_entries = GridFilter.sides_in(_rows)
	_side_clear_btn.disabled = true
	for row in [_side_h_row, _side_v_row, _side_r_row]:
		for child in row.get_children():
			row.remove_child(child)
			child.queue_free()
	var any_h := false
	var any_v := false
	var any_r := false
	for i in _side_entries.size():
		var entry: Dictionary = _side_entries[i]
		var token: String = entry["token"]
		var label := GridFilter.side_label(token)
		var btn := _make_text_toggle(label, _count_tip(int(entry["count"])),
			i, _selected_side, _side_clear_btn)
		if token.begins_with("h:"):
			_side_h_row.add_child(btn)
			any_h = true
		elif token.begins_with("v:"):
			_side_v_row.add_child(btn)
			any_v = true
		elif token.begins_with("r:"):
			_side_r_row.add_child(btn)
			any_r = true
	_side_h_row.visible = any_h
	_side_v_row.visible = any_v
	_side_r_row.visible = any_r
	_side_section.visible = any_h or any_v or any_r


func _on_clear_side() -> void:
	_clear_toggle_group([_side_h_row, _side_v_row, _side_r_row] as Array[Container], _selected_side, _side_clear_btn)


## Shared clear-button handler for every toggle group (FILL's round chips included) -- un-presses
## every live button across `containers` without re-emitting per click, then fires exactly once.
func _clear_toggle_group(containers: Array[Container], selected: Dictionary[int, bool], clear_btn: Button) -> void:
	if selected.is_empty():
		return
	selected.clear()
	for container in containers:
		for child in container.get_children():
			var b := child as Button
			if b != null:
				b.set_pressed_no_signal(false)
	clear_btn.disabled = true
	_emit_now()


# --- Geometry sliders --------------------------------------------------------

func _on_area_min_changed(v: float) -> void:
	if v > _area_max_slider.value:
		_area_max_slider.set_value_no_signal(v)
	_update_area_labels()
	_schedule_update()


func _on_area_max_changed(v: float) -> void:
	if v < _area_min_slider.value:
		_area_min_slider.set_value_no_signal(v)
	_update_area_labels()
	_schedule_update()


func _on_anchors_min_changed(v: float) -> void:
	if v > _anchors_max_slider.value:
		_anchors_max_slider.set_value_no_signal(v)
	_update_anchors_labels()
	_schedule_update()


func _on_anchors_max_changed(v: float) -> void:
	if v < _anchors_min_slider.value:
		_anchors_min_slider.set_value_no_signal(v)
	_update_anchors_labels()
	_schedule_update()


func _update_area_labels() -> void:
	var lo := _slider_to_area(_area_min_slider.value)
	var hi := _slider_to_area(_area_max_slider.value)
	_area_min_value.text = _format_area(lo)
	_area_max_value.text = _format_area(hi)
	_area_label.text = "%s - %s" % [_format_area(lo), _format_area(hi)]


func _update_anchors_labels() -> void:
	var lo := int(_anchors_min_slider.value)
	var hi := int(_anchors_max_slider.value)
	_anchors_min_value.text = str(lo)
	_anchors_max_value.text = str(hi)
	_anchors_label.text = "%d - %d" % [lo, hi]


static func _percent(v: float) -> String:
	return "%.1f%%" % (v * 100.0)


static func _format_area(a: float) -> String:
	if a >= 1000.0:
		return "%.1fk" % (a / 1000.0)
	if a >= 10.0:
		return "%.1f" % a
	return "%.2f" % a


## Maps a 0..AREA_STEPS slider position onto the scope's own [area_min, area_max] span, log-scaled so
## an asset with both slivers and huge backdrops keeps every size adjustable -- area spans orders
## of magnitude far more than vertex counts do. AREA_EPS keeps area 0.0 reachable at slider position 0
## instead of requiring -INF in log space.
func _slider_to_area(v: float) -> float:
	var lo: float = float(_ranges.get("area_min", 0.0))
	var hi: float = float(_ranges.get("area_max", 0.0))
	if hi <= lo:
		return lo
	var t := v / AREA_STEPS
	return exp(lerp(log(lo + AREA_EPS), log(hi + AREA_EPS), t)) - AREA_EPS


## _slider_to_area's inverse, so a preset can move the slider to a real area value and the panel
## keeps showing what it filtered rather than hiding it behind a mode.
func _area_to_slider(a: float) -> float:
	var lo: float = float(_ranges.get("area_min", 0.0))
	var hi: float = float(_ranges.get("area_max", 0.0))
	if hi <= lo:
		return 0.0
	var log_lo := log(lo + AREA_EPS)
	var log_hi := log(hi + AREA_EPS)
	var t := (log(maxf(a, 0.0) + AREA_EPS) - log_lo) / (log_hi - log_lo)
	return clampf(t, 0.0, 1.0) * AREA_STEPS


func _area_constrained() -> bool:
	return _area_min_slider.value > 0.0 or _area_max_slider.value < AREA_STEPS


func _anchors_constrained() -> bool:
	return _anchors_min_slider.value > _anchors_min_slider.min_value \
		or _anchors_max_slider.value < _anchors_max_slider.max_value


# --- Presets ------------------------------------------------------------------

func _on_preset_slivers() -> void:
	var hi: float = float(_ranges.get("area_max", 0.0))
	_area_min_slider.set_value_no_signal(0.0)
	_area_max_slider.set_value_no_signal(_area_to_slider(hi * SLIVER_FRACTION))
	_update_area_labels()
	_emit_now()


func _on_preset_complex() -> void:
	var want := clampf(float(COMPLEX_ANCHORS), _anchors_min_slider.min_value, _anchors_min_slider.max_value)
	_anchors_min_slider.set_value_no_signal(want)
	_anchors_max_slider.set_value_no_signal(_anchors_max_slider.max_value)
	_update_anchors_labels()
	_emit_now()


# --- Criteria / emission ------------------------------------------------------

## Reads the live controls into a fresh Criteria -- never held, always rebuilt so the shell's copy
## can never alias the panel's own widget state.
func criteria() -> GridFilter.Criteria:
	var c := GridFilter.Criteria.new()
	c.color_tolerance = _tolerance_slider.value
	for idx in _selected_fill.keys():
		var fill_entry: Dictionary = _fill_palette[idx]
		var fill_color: Color = fill_entry["color"]
		c.fills.append(fill_color)
	if _area_constrained():
		c.area_min = _slider_to_area(_area_min_slider.value)
		c.area_max = _slider_to_area(_area_max_slider.value)
	if _anchors_constrained():
		c.anchors_min = int(_anchors_min_slider.value)
		c.anchors_max = int(_anchors_max_slider.value)
	for idx in _selected_layer.keys():
		c.layers.append(int(_layer_entries[idx]["id"]))
	for idx in _selected_role.keys():
		c.roles.append(int(_role_entries[idx]["role"]))
	for idx in _selected_paint.keys():
		c.paints.append(int(_paint_entries[idx]["paint"]))
	for idx in _selected_stroke.keys():
		c.stroked.append(bool(_stroke_entries[idx]["stroked"]))
	for idx in _selected_stroke_color.keys():
		var stroke_entry: Dictionary = _stroke_palette[idx]
		c.strokes.append(stroke_entry["color"])
	for idx in _selected_side.keys():
		c.sides.append(String(_side_entries[idx]["token"]))
	c.invert = _invert_check.button_pressed
	return c


## Chips/toggles/presets fire immediately (no debounce -- a discrete click, not a drag). Bumping
## the generation also cancels any pending debounced slider emit, so a chip click right after a
## slider drag can't be overwritten by a stale one.
func _emit_now() -> void:
	_generation += 1
	criteria_changed.emit(criteria())


## Sliders debounce, generation-guarded: every change bumps `_generation` and arms one DEBOUNCE_SEC
## timer, and only the timer still matching the latest generation emits. With no SceneTree (a unit
## test) it emits synchronously. The reference copy of this idiom -- the other overlay panels' own
## `_schedule_update`s point here.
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

## The body gets its natural content height, capped to what the parent can actually show -- see the
## class doc. Without this the panel either collapses to header+footer (a vertically scrolling
## ScrollContainer has no minimum height of its own) or stretches over the whole canvas.
func _apply_body_height(margin: float) -> void:
	var natural := _body_vb.get_combined_minimum_size().y
	var cap := BODY_H_FALLBACK
	var host := get_parent() as Control
	if host != null and host.size.y > 0.0:
		cap = maxf(160.0, host.size.y - 2.0 * margin - CHROME_H)
	_body.custom_minimum_size = Vector2(CONTENT_W, minf(natural, cap))


## Anchors to the parent's TOP-left corner -- see the class doc for why top-left rather than the
## bottom-left corner every SvgFilterPanel-style panel otherwise shares. Sizing math copied from
## ThemeProvider.make_floating_panel_style (its doc comment records two real off-tree-timing bugs:
## size from `_vb`'s combined minimum size plus the "panel" stylebox's OWN get_minimum_size(), never
## get_combined_minimum_size() on self, and never set_anchors_and_offsets_preset), with
## SvgFilterPanel's _apply_body_height cap and host clamp layered on top since this panel also
## scrolls. Re-called at the end of every set_scope() and every tolerance-driven chip rebuild,
## since either changes the body's height.
func anchor_top_left(margin: float = 8.0) -> void:
	_margin = margin
	_apply_body_height(margin)
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var target_size := _vb.get_combined_minimum_size() + panel_margin
	var host := get_parent() as Control
	if host != null and host.size.y > 0.0:
		target_size.y = minf(target_size.y, host.size.y - 2.0 * margin)
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = margin
	offset_right = margin + target_size.x
	offset_top = margin
	offset_bottom = margin + target_size.y
