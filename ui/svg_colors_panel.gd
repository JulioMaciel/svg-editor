class_name SvgColorsPanel
extends ContextPage
## Operation page shown only while the SVG toolbar's Colors button is pressed
## (editor_shell._on_svg_colors_toggled), in the bottom ContextDock -- suggests groups of
## SVG shapes with near-identical FILL colours, lets the user pick one target colour per group (a
## member colour, weighted by its share of the group's area, or the area-weighted average), and
## repaints every checked group's members at once. See .claude/docs/SVG_ASSETS.md "Similar Colors".
## UI/UX modelled on SvgFilterPanel -- same page skeleton, own per-row content below.
##
## A PURE VIEW, same split SvgFilterPanel/GridFilterPanel use: it holds a scope SNAPSHOT (`_rows`, an
## Array[Dictionary] from SvgFilter.stats) and runs SvgColorSuggest.suggest() itself (plain
## Dictionary clustering, no tree access) whenever the scope or tolerance changes. `set_scope()` is
## the shell's seam for a fresh snapshot (full reset); `set_rows()` re-stats the SAME pinned scope
## after a model change while keeping the user's tolerance.
##
## Layout: the Tolerance slider is the first column of the Controls zone and the suggestion rows -- one
## line per group, in their own short vertical scroll -- the second; the group count is the title bar's
## badge, the scope line its context, and Isolate / Repaint are the Actions column. The same load-bearing
## rule as the filters applies: `remove_child` before `queue_free` on rebuild.
##
## Each row: a checkbox (default UNCHECKED -- an explicit opt-in per group), up to
## COLOR_CHIPS_SHOWN member-colour chips (largest share first, chip text is that colour's % of the
## group's area) plus an "Avg" chip for the area-weighted average, a target swatch mirroring
## whichever chip is currently picked (default: the dominant/first chip), and the group's shape
## count. Clicking any chip in a row selects it as that row's target AND checks the row -- picking a
## target is opting in. Hovering a row (or leaving it) drives `highlight_requested`, so the checked
## groups stay outlined via the union re-sent on every checkbox change, and a hovered row's own ids
## replace that union transiently while the pointer is over it.

signal repaint_requested(assignments: Array[SvgColorSuggest.Assignment])  ## checked rows only
signal isolate_toggled(on: bool)
## Rows/chips gathered while the pointer is over them (or, on exit, the union of every checked row) --
## the shell forwards this straight to CanvasView.set_svg_color_highlight.
signal highlight_requested(ids: PackedInt32Array)

const DEBOUNCE_SEC := 0.1
const COLOR_CHIPS_SHOWN := 3
const CHIP_H := 20.0
const SWATCH_SIZE := Vector2(16, 16)
## A suggestion row's own width (checkbox, three chips, overflow, Avg, arrow, swatch, count).
const ROWS_W := 340.0

var _group_count_label: Label  ## the title bar's badge ("3 groups")
var _tolerance_slider := HSlider.new()
var _tolerance_label := Label.new()
var _rows_box := VBoxContainer.new()
var _empty_label := Label.new()
var _isolate_check := CheckButton.new()
var _repaint_btn := Button.new()

var _rows: Array[Dictionary] = []
var _scope_name := "all"
var _groups: Array[Dictionary] = []
var _checked: Array[bool] = []
## Selected target index per group: -1 means the average chip, 0..N-1 an index into that group's
## own `colors` array. Defaults to 0 (the dominant/largest-share colour) for every fresh group.
var _selected: Array[int] = []
var _row_containers: Array[Control] = []
var _generation := 0


func _init() -> void:
	super()
	set_title("Similar Colors")
	set_body_height(TALL_BODY_H)
	_group_count_label = badge_label()
	_group_count_label.tooltip_text = "Suggested groups of near-identical fill colours"
	set_badge("0 groups")
	set_context("all - 0")
	_build_tolerance_column()
	_build_rows_column()
	_build_actions()


# --- Construction --------------------------------------------------------------

func _build_tolerance_column() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_tolerance_slider.min_value = SvgColorSuggest.MIN_TOLERANCE
	_tolerance_slider.max_value = SvgColorSuggest.MAX_TOLERANCE
	_tolerance_slider.step = 0.005
	_tolerance_slider.value = SvgColorSuggest.DEFAULT_TOLERANCE
	_tolerance_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tolerance_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tolerance_slider.custom_minimum_size.x = 120.0
	_tolerance_slider.tooltip_text = "How different two fill colours may be and still be suggested together"
	_tolerance_slider.value_changed.connect(_on_tolerance_changed)
	row.add_child(_tolerance_slider)
	_tolerance_label.text = _percent(SvgColorSuggest.DEFAULT_TOLERANCE)
	_tolerance_label.custom_minimum_size.x = 44.0
	_tolerance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tolerance_label.add_theme_font_size_override(&"font_size", 11)
	row.add_child(_tolerance_label)
	add_section("Tolerance", row, 190.0)


## The suggestion rows, in their own short vertical scroll so the tolerance stays put while a long list
## scrolls; "Nothing in scope." takes the list's place when there is no suggestion.
func _build_rows_column() -> void:
	var col := VBoxContainer.new()
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 90.0
	_rows_box.add_theme_constant_override(&"separation", 3)
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows_box)
	col.add_child(scroll)
	_empty_label.text = "Nothing in scope."
	_empty_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_empty_label.visible = false
	col.add_child(_empty_label)
	add_section("Groups", col, ROWS_W)


## Isolate, then Repaint at the bottom (the primary action).
func _build_actions() -> void:
	_isolate_check.text = "Isolate"
	_isolate_check.focus_mode = Control.FOCUS_NONE
	_isolate_check.tooltip_text = "Dim every shape not part of any suggestion -- a view-only aid, never written to the document"
	_isolate_check.toggled.connect(func(on: bool) -> void: isolate_toggled.emit(on))
	_add_action(_isolate_check)
	_repaint_btn.text = "Repaint"
	_repaint_btn.focus_mode = Control.FOCUS_NONE
	_repaint_btn.disabled = true
	_repaint_btn.pressed.connect(_on_repaint_pressed)
	_add_action(_repaint_btn)


# --- Small builders ------------------------------------------------------------

static func _percent(v: float) -> String:
	return "%.1f%%" % (v * 100.0)


## Perceptual-ish luminance so a chip's own % text reads against light AND dark swatch colours.
static func _contrast_color(c: Color) -> Color:
	var lum := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
	return Color.BLACK if lum > 0.5 else Color.WHITE


## A flat-coloured swatch Control, non-interactive -- shared visual for the target-preview swatch
## and (via _make_chip) the per-row colour/avg chips.
func _swatch_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(3)
	sb.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	sb.set_border_width_all(1)
	return sb


# --- Scope / suggestions ----------------------------------------------------

## Hands the panel a fresh scope snapshot (SvgFilter.stats' own row shape) and resets tolerance +
## every row's checked/selected state -- called by the shell on open. Emits nothing itself; the
## shell reads `checked_assignments()` right after if it needs the initial (empty) repaint set.
func set_scope(rows: Array[Dictionary], scope_label: String) -> void:
	_rows = rows
	_scope_name = scope_label
	set_context("%s - %d" % [scope_label, rows.size()])
	_tolerance_slider.set_value_no_signal(SvgColorSuggest.DEFAULT_TOLERANCE)
	_tolerance_label.text = _percent(SvgColorSuggest.DEFAULT_TOLERANCE)
	_rebuild()


## Re-stats the SAME pinned scope (a model change moved fill colours/areas under the panel) while
## KEEPING the current tolerance -- called by the shell after a real SVG model change while the
## panel is open (e.g. a repaint just emptied some groups, or a tool edit changed a fill).
func set_rows(rows: Array[Dictionary]) -> void:
	_rows = rows
	set_context("%s - %d" % [_scope_name, rows.size()])
	_rebuild()


func _on_tolerance_changed(v: float) -> void:
	_tolerance_label.text = _percent(v)
	_generation += 1
	var gen := _generation
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		_rebuild()  # no live SceneTree (e.g. a unit test) -- fire synchronously
		return
	tree.create_timer(DEBOUNCE_SEC).timeout.connect(func() -> void:
		if gen == _generation:
			_rebuild())


## Re-runs SvgColorSuggest.suggest() against `_rows` at the current tolerance and rebuilds every row
## widget from scratch. Checked/selected state is NOT preserved across a rebuild -- groups can
## reshuffle entirely (a repaint removes members, a tolerance change re-clusters everything), so
## starting every fresh group unchecked is simpler and safer than trying to carry state across a
## reshuffle that may not even have the same groups any more.
func _rebuild() -> void:
	_groups = SvgColorSuggest.suggest(_rows, _tolerance_slider.value)
	_checked = []
	_selected = []
	for g in _groups:
		_checked.append(false)
		_selected.append(0)  # dominant colour by default
	_rebuild_rows()
	set_badge("%d group%s" % [_groups.size(), "" if _groups.size() == 1 else "s"])
	_empty_label.visible = _groups.is_empty()
	_rows_box.visible = not _groups.is_empty()
	_update_repaint_button()
	_emit_highlight_for_checked()


func _rebuild_rows() -> void:
	for child in _row_containers:
		_rows_box.remove_child(child)  # remove BEFORE queue_free -- see class doc / SvgFilterPanel's own note
		child.queue_free()
	_row_containers.clear()
	for i in _groups.size():
		var row := _make_row(i, _groups[i])
		_rows_box.add_child(row)
		_row_containers.append(row)


## One suggestion line: [checkbox] [chip]... [+k] [Avg chip] -> [target swatch] [count].
func _make_row(index: int, group: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	row.mouse_entered.connect(func() -> void: highlight_requested.emit(group["ids"] as PackedInt32Array))
	row.mouse_exited.connect(_emit_highlight_for_checked)

	var cb := CheckBox.new()
	cb.button_pressed = _checked[index]
	cb.focus_mode = Control.FOCUS_NONE
	cb.tooltip_text = "Include this group in Repaint"
	cb.toggled.connect(func(on: bool) -> void: _on_row_checked(index, on))
	row.add_child(cb)

	var chip_group := ButtonGroup.new()
	var colors: Array = group["colors"]
	var shown := mini(colors.size(), COLOR_CHIPS_SHOWN)
	for c in shown:
		row.add_child(_make_chip(colors[c]["color"], colors[c]["count"], colors[c]["share"],
			c == _selected[index], chip_group, func() -> void: _on_target_picked(index, c)))
	if colors.size() > shown:
		var overflow := colors.size() - shown
		var lbl := Label.new()
		lbl.text = "+%d" % overflow
		lbl.add_theme_font_size_override(&"font_size", 11)
		lbl.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
		var tip := ""
		for c in range(shown, colors.size()):
			var entry: Dictionary = colors[c]
			var col: Color = entry["color"]
			tip += "#%s  %.1f%%\n" % [col.to_html(false), float(entry["share"]) * 100.0]
		lbl.tooltip_text = tip.strip_edges()
		row.add_child(lbl)

	var avg: Color = group["average"]
	var avg_chip := _make_chip(avg, -1, -1.0, _selected[index] == -1, chip_group,
		func() -> void: _on_target_picked(index, -1))
	avg_chip.text = "Avg"
	avg_chip.tooltip_text = "Area-weighted average of every colour in this group\n#%s" % avg.to_html(false)
	row.add_child(avg_chip)

	var arrow := Label.new()
	arrow.text = "->"
	arrow.add_theme_font_size_override(&"font_size", 11)
	arrow.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	row.add_child(arrow)

	# A bare Panel already draws its own "panel" stylebox as its whole background -- no custom
	# _draw() needed for a plain, non-interactive colour swatch.
	var swatch := Panel.new()
	swatch.custom_minimum_size = SWATCH_SIZE
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.add_theme_stylebox_override(&"panel", _swatch_style(_target_color(index)))
	row.add_child(swatch)
	row.set_meta(&"swatch", swatch)

	var count_label := Label.new()
	count_label.text = str(int(group["count"]))
	count_label.add_theme_font_size_override(&"font_size", 11)
	count_label.custom_minimum_size.x = 24.0
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(count_label)

	return row


## A round-ish colour chip toggle -- `share < 0.0` (the Avg chip) shows no percentage text, just its
## own label (set by the caller). Percentage text colour auto-contrasts against the swatch colour.
func _make_chip(color: Color, count: int, share: float, pressed: bool, group: ButtonGroup,
		on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0.0, CHIP_H)
	b.toggle_mode = true
	b.button_group = group
	b.button_pressed = pressed
	b.focus_mode = Control.FOCUS_NONE
	b.text = "%.0f%%" % (share * 100.0) if share >= 0.0 else ""
	b.add_theme_font_size_override(&"font_size", 10)
	b.add_theme_color_override(&"font_color", _contrast_color(color))
	b.add_theme_color_override(&"font_color_hover", _contrast_color(color))
	b.add_theme_color_override(&"font_color_pressed", _contrast_color(color))
	var style := _swatch_style(color)
	var active := style.duplicate() as StyleBoxFlat
	active.border_color = ThemeProvider.COLOR_SELECTED
	active.set_border_width_all(2)
	b.add_theme_stylebox_override(&"normal", style)
	b.add_theme_stylebox_override(&"hover", style)
	b.add_theme_stylebox_override(&"pressed", active)
	b.add_theme_stylebox_override(&"hover_pressed", active)
	if share >= 0.0:
		b.tooltip_text = "#%s\n%d shape%s\n%.1f%% of group area" % \
			[color.to_html(false), count, "" if count == 1 else "s", share * 100.0]
	b.toggled.connect(func(on: bool) -> void:
		if on:
			on_press.call())
	return b


func _target_color(index: int) -> Color:
	var group: Dictionary = _groups[index]
	var sel := _selected[index]
	if sel < 0:
		return group["average"]
	var colors: Array = group["colors"]
	return colors[sel]["color"]


func _on_target_picked(index: int, chip_index: int) -> void:
	_selected[index] = chip_index
	var row := _row_containers[index]
	var swatch: Panel = row.get_meta(&"swatch")
	swatch.add_theme_stylebox_override(&"panel", _swatch_style(_target_color(index)))
	# Picking a target is opting in -- ticks the row's own checkbox if it wasn't already.
	var cb := row.get_child(0) as CheckBox
	if cb != null and not cb.button_pressed:
		cb.button_pressed = true  # fires _on_row_checked via its own toggled signal


func _on_row_checked(index: int, on: bool) -> void:
	_checked[index] = on
	_update_repaint_button()
	_emit_highlight_for_checked()


## Union of every currently CHECKED group's ids -- re-sent whenever the checked set changes, and on
## leaving a hovered row (falls back to this instead of clearing the highlight outright, so checked
## groups stay visibly outlined between hovers).
func _emit_highlight_for_checked() -> void:
	var out := PackedInt32Array()
	for i in _groups.size():
		if _checked[i]:
			out.append_array(_groups[i]["ids"] as PackedInt32Array)
	highlight_requested.emit(out)


func _update_repaint_button() -> void:
	var n := 0
	for on in _checked:
		if on:
			n += 1
	_repaint_btn.disabled = n == 0
	_repaint_btn.text = "Repaint %d" % n if n > 0 else "Repaint"


func _on_repaint_pressed() -> void:
	repaint_requested.emit(checked_assignments())


## Every currently checked group as an SvgColorSuggest.Assignment -- public so the shell (or a test)
## can read exactly what a Repaint press would send without pressing the button.
func checked_assignments() -> Array[SvgColorSuggest.Assignment]:
	var out: Array[SvgColorSuggest.Assignment] = []
	for i in _groups.size():
		if not _checked[i]:
			continue
		var a := SvgColorSuggest.Assignment.new()
		a.ids = _groups[i]["ids"]
		a.color = _target_color(i)
		out.append(a)
	return out


## Every id belonging to ANY suggested group, checked or not -- what Isolate dims everything else
## against.
func all_suggested_ids() -> PackedInt32Array:
	var out := PackedInt32Array()
	for g in _groups:
		out.append_array(g["ids"] as PackedInt32Array)
	return out

