class_name SvgFilterPanel
extends ContextPage
## Operation page shown only while the SVG toolbar's Filter button is pressed
## (editor_shell._on_svg_filter_toggled), in the bottom ContextDock -- narrows the SVG
## selection live by fill/stroke colour, area or anchor count. See .claude/docs/SVG_ASSETS.md
## "Filter".
##
## A PURE VIEW, same split GridFilterPanel/SvgColorsPanel use: it holds a scope SNAPSHOT
## (`_rows`, an Array[Dictionary] from SvgFilter.stats -- plain data, not the live tree) and runs no
## filter itself. Every control change emits `criteria_changed(SvgFilter.Criteria)`; the shell runs
## `SvgFilter.match_ids` and calls `set_match_count()` back with the result. `set_scope()` is the
## shell's own seam for handing this panel a fresh snapshot (on open, and after Re-scope/Reset).
##
## Layout: the facets are columns of the page's Controls zone, left to right -- FILL (chips + colour
## tolerance) | STROKE chips (only when the scope has a stroked node: the column hides itself) | AREA,
## ANCHORS and the two one-click presets. The live match count is the title bar's badge, the scope line
## its context, and Re-scope / Reset / Invert / Isolate are the Actions column.
##
## Two layout rules from this panel's history still hold:
##
##   * **Chips live in a GridContainer, never an HFlowContainer.** A ScrollContainer sizes its child
##     to the child's own MINIMUM width along the axis it does not scroll, and an HFlowContainer's
##     minimum width is a single chip -- so it wrapped to one chip per row AND reported a minimum
##     height tall enough to stretch the whole panel. A GridContainer's fixed `columns` makes both
##     dimensions deterministic.
##   * A rebuild must `remove_child` BEFORE `queue_free` (deferred), or a stale child lingers and
##     the rebuilt row draws doubled.
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel/
## GradientSnapPanel: the shell wires this panel's setters into it while it's still part of a
## detached, not-yet-in-tree subtree during boot, where _ready() hasn't fired yet.

signal criteria_changed(c: SvgFilter.Criteria)
signal rescope_requested
signal reset_requested
signal isolate_toggled(on: bool)

const CHIP_SIZE := Vector2(20, 20)
const CHIP_COLUMNS := 10
## How tall the chip grid may grow before it scrolls, in rows.
const CHIP_ROWS_SHOWN := 3
const DEBOUNCE_SEC := 0.1
## Offsets the log-mapped area slider so area 0.0 still lands at a finite (very negative) log rather
## than -INF -- see _slider_to_area.
const AREA_EPS := 0.001
const AREA_STEPS := 1000.0
## "Slivers" preset: everything at or under this fraction of the scope's largest area.
const SLIVER_FRACTION := 0.01
## "Complex" preset: paths at or above this anchor count (clamped into the scope's own range).
const COMPLEX_ANCHORS := 32

var _match_label: Label  ## the title bar's badge ("7 / 24")
var _invert_check := Button.new()
var _fill_section := VBoxContainer.new()
var _fill_chip_row := GridContainer.new()
var _fill_clear_btn := Button.new()
var _tolerance_slider := HSlider.new()
var _tolerance_label := Label.new()
var _stroke_section := VBoxContainer.new()
var _stroke_chip_row := GridContainer.new()
var _stroke_clear_btn := Button.new()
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
var _stroke_palette: Array[Dictionary] = []
var _selected_fill: Dictionary[int, bool] = {}
var _selected_stroke: Dictionary[int, bool] = {}
## {"area_min","area_max","anchors_min","anchors_max"} for the current scope -- SvgFilter.ranges'
## own return shape, cached so the log-mapped area sliders can convert without re-walking `_rows`.
var _ranges: Dictionary = {}
var _generation := 0


func _init() -> void:
	super()
	set_title("Filter")
	set_body_height(TALL_BODY_H)
	_match_label = badge_label()
	_match_label.tooltip_text = "Matching shapes / shapes in scope"
	set_badge("0 / 0")
	set_context("all - 0")
	_build_fill_section()
	_build_stroke_section()
	add_group([_fill_section], 250.0)
	add_group([_stroke_section], 250.0)
	_build_geometry_column()
	_build_empty_label()
	_build_actions()


# --- Construction --------------------------------------------------------------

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


func _build_stroke_section() -> void:
	_stroke_section.add_theme_constant_override(&"separation", 3)
	_stroke_section.add_child(_section_header("STROKE", _stroke_clear_btn,
		"Clear the stroke-colour filter", _on_clear_stroke))
	_stroke_section.add_child(_chip_scroll(_stroke_chip_row))
	_stroke_section.visible = false  # only shown once the scope actually has a stroked node -- see set_scope


## AREA and ANCHORS (each a min and a max slider) and the two one-click starting points.
func _build_geometry_column() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 4)
	var area := VBoxContainer.new()
	area.add_theme_constant_override(&"separation", 3)
	area.add_child(_range_header("AREA", _area_label))
	area.add_child(_range_row("min", _area_min_slider, _area_min_value,
		0.0, AREA_STEPS, 1.0, 0.0, _on_area_min_changed, 22.0, 100.0))
	area.add_child(_range_row("max", _area_max_slider, _area_max_value,
		0.0, AREA_STEPS, 1.0, AREA_STEPS, _on_area_max_changed, 22.0, 100.0))
	col.add_child(area)

	var anchors := VBoxContainer.new()
	anchors.add_theme_constant_override(&"separation", 3)
	anchors.add_child(_range_header("ANCHORS", _anchors_label))
	anchors.add_child(_range_row("min", _anchors_min_slider, _anchors_min_value,
		0.0, 1.0, 1.0, 0.0, _on_anchors_min_changed, 22.0, 100.0))
	anchors.add_child(_range_row("max", _anchors_max_slider, _anchors_max_value,
		0.0, 1.0, 1.0, 1.0, _on_anchors_max_changed, 22.0, 100.0))
	col.add_child(anchors)
	col.add_child(_build_presets_row())
	add_section("", col, 240.0, false)


## Two one-click starting points for the job this panel actually gets opened for: finding the
## sub-pixel debris and the over-detailed paths a Figma export leaves behind. Both just drive the
## sliders, so the UI keeps showing exactly what is being filtered rather than hiding it in a mode.
func _build_presets_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	row.add_child(_dim_label("Find"))
	var slivers := _small_button("Slivers",
		"Shapes at or under %d%% of the largest area in scope" % int(SLIVER_FRACTION * 100.0))
	slivers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slivers.pressed.connect(_on_preset_slivers)
	row.add_child(slivers)
	var complex := _small_button("Complex", "Paths with %d+ anchors" % COMPLEX_ANCHORS)
	complex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	complex.pressed.connect(_on_preset_complex)
	row.add_child(complex)
	return row


func _build_empty_label() -> void:
	_empty_label.text = "Nothing in scope."
	_empty_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_empty_label.visible = false
	add_section("", _empty_label, 0.0, false)


## Re-scope / Reset / Invert / Isolate down the Actions column (Isolate last, at the bottom).
func _build_actions() -> void:
	var rescope_btn := _small_button("Re-scope", "Narrow the scope to the current matches")
	rescope_btn.pressed.connect(func() -> void: rescope_requested.emit())
	_add_action(rescope_btn)
	var reset_btn := _small_button("Reset", "Clear every criterion and restore the opening scope")
	reset_btn.pressed.connect(func() -> void: reset_requested.emit())
	_add_action(reset_btn)
	# A real labelled toggle, not a two-letter "Inv" checkbox: it inverts the whole result, which is
	# far too consequential to read as an abbreviation.
	_invert_check.text = "Invert"
	_invert_check.toggle_mode = true
	_invert_check.focus_mode = Control.FOCUS_NONE
	_invert_check.tooltip_text = "Select everything that does NOT match, within the current scope"
	_invert_check.add_theme_font_size_override(&"font_size", 11)
	_invert_check.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	_invert_check.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	_invert_check.toggled.connect(func(_on: bool) -> void: _emit_now())
	_add_action(_invert_check)
	_isolate_check.text = "Isolate"
	_isolate_check.focus_mode = Control.FOCUS_NONE
	_isolate_check.tooltip_text = "Dim everything that doesn't match -- a view-only aid, never written to the document"
	_isolate_check.toggled.connect(func(on: bool) -> void: isolate_toggled.emit(on))
	_add_action(_isolate_check)


# --- Small builders ------------------------------------------------------------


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


# --- Scope -----------------------------------------------------------------

## Hands the panel a fresh scope snapshot (SvgFilter.stats' own row shape) and resets every control
## to "no constraint" -- called by the shell on open, and again after Re-scope/Reset. Emits nothing
## itself; the shell reads criteria() right after to compute the initial match count.
func set_scope(rows: Array[Dictionary], scope_label: String) -> void:
	_rows = rows
	set_context("%s - %d" % [scope_label, rows.size()])
	_ranges = SvgFilter.ranges(rows)

	_tolerance_slider.set_value_no_signal(ColorMetric.DEFAULT_TOLERANCE)
	_tolerance_label.text = _percent(ColorMetric.DEFAULT_TOLERANCE)
	_rebuild_fill_chips()
	_rebuild_stroke_chips()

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


## The live readout in the header. The matched half goes accent-coloured while a filter is actually
## narrowing something, so "is this doing anything?" is answerable at a glance.
func set_match_count(matched: int, total: int) -> void:
	var narrowed := matched != total
	set_badge("%d / %d" % [matched, total], narrowed)


# --- Fill / Stroke chips ----------------------------------------------------

func _on_tolerance_changed(v: float) -> void:
	_tolerance_label.text = _percent(v)
	_rebuild_fill_chips()
	_rebuild_stroke_chips()
	_schedule_update()


func _rebuild_fill_chips() -> void:
	_selected_fill.clear()
	_fill_palette = SvgFilter.palette(_rows, "fill", _tolerance_slider.value)
	_fill_clear_btn.disabled = true
	_rebuild_chips(_fill_chip_row, _fill_palette, _selected_fill, _fill_clear_btn)


func _rebuild_stroke_chips() -> void:
	_selected_stroke.clear()
	_stroke_palette = SvgFilter.palette(_rows, "stroke", _tolerance_slider.value)
	_stroke_section.visible = not _stroke_palette.is_empty()
	_stroke_clear_btn.disabled = true
	_rebuild_chips(_stroke_chip_row, _stroke_palette, _selected_stroke, _stroke_clear_btn)


func _rebuild_chips(grid: GridContainer, palette: Array[Dictionary],
		selected: Dictionary[int, bool], clear_btn: Button) -> void:
	for child in grid.get_children():
		# remove_child BEFORE queue_free: queue_free is deferred, so a plain queue_free would leave
		# the old chips in the tree for the rest of the frame and the rebuilt grid would draw double.
		grid.remove_child(child)
		child.queue_free()
	for i in palette.size():
		grid.add_child(_make_chip(palette[i], i, selected, clear_btn))


## A round colour swatch toggle. Carries its own dark outline so a near-black fill still reads
## against the panel, and lights up in the app's selection orange when picked -- the same colour the
## canvas outlines a selected node in.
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
	_clear_chips(_fill_chip_row, _selected_fill, _fill_clear_btn)


func _on_clear_stroke() -> void:
	_clear_chips(_stroke_chip_row, _selected_stroke, _stroke_clear_btn)


func _clear_chips(grid: GridContainer, selected: Dictionary[int, bool], clear_btn: Button) -> void:
	if selected.is_empty():
		return
	selected.clear()
	for child in grid.get_children():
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
## a document with both slivers and huge backdrops keeps every size adjustable -- area spans orders
## of magnitude far more than anchor counts do. AREA_EPS keeps area 0.0 reachable at slider position 0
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


## Chips/toggles/presets fire immediately (no debounce -- a discrete click, not a drag). Bumping
## the generation also cancels any pending debounced slider emit, so a chip click right after a
## slider drag can't be overwritten by a stale scheduled one.
func _emit_now() -> void:
	_generation += 1
	criteria_changed.emit(criteria())


## Sliders debounce -- GridFilterPanel._schedule_update's identical generation-guarded idiom.
func _schedule_update() -> void:
	_generation += 1
	var gen := _generation
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		criteria_changed.emit(criteria())  # no live SceneTree (e.g. a unit test) -- fire synchronously
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			criteria_changed.emit(criteria()))

