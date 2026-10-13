class_name FocusBench
extends Control
## The Focus Bench workspace (.claude/docs/FOCUS_BENCH.md): COVERS THE CANVAS PANEL until Finish, like the Trace workspace.
##
##   header   title, the step ("Cluster 3 / 12 - 5 shapes"), Colour<->Area weight, Dim slider, Show all
##   body     Before | After: two CanvasViews with synced zoom / pan (a draggable divider between them)
##   tabs     Select | Simplify | Hull | Grow | Bridge | Subtract | Outline (each a fixed-height FocusTab)
##   footer   hints, Prev / Next / Finish -- the same on every tab
##
## Holds no document and no plan: the controller owns the live document, the scratch clone and the session, hands each canvas
## its document, and reads the knobs back. A plain Control root (minimum size 0, content clipped) so a wide bar can never push
## the window wider. Built entirely in `_init()` (no .tscn), like the panels it sits beside.

signal prev_requested
signal next_requested
signal finish_requested
signal weight_changed(weight: float)
signal dim_changed(alpha: float)
signal show_all_toggled(on: bool)
signal tab_selected(tab: int)

const FRAME_MARGIN_CELLS := 2.0

var before := CanvasView.new()
var after := CanvasView.new()
## Before's private selection: the shapes the active tab acts on are drawn as selected (orange); Bridge's corners too.
var selection := SelectionModel.new()
var tabs: Dictionary[int, FocusTab] = {}

var _tab_container := TabContainer.new()
var _step := Label.new()
var _status := Label.new()
var _weight := HSlider.new()
var _weight_value := Label.new()
var _dim := HSlider.new()
var _dim_value := Label.new()
var _show_all := CheckButton.new()
var _prev_btn: Button
var _next_btn: Button
var _finish_btn: Button
var _split := HSplitContainer.new()
var _syncing := false
var _center := Vector2.ZERO
var _zoom := 1.0


func _init() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP  # nothing under the workspace may receive a click
	var root := PanelContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 0)
	root.add_child(col)
	col.add_child(_build_header())
	col.add_child(HSeparator.new())
	col.add_child(_build_body())
	col.add_child(HSeparator.new())
	col.add_child(_build_tabs())
	col.add_child(HSeparator.new())
	col.add_child(_build_footer())
	before.set_selection(selection)
	for c: CanvasView in [before, after]:
		c.keep_view_on_resize = true
	before.view_changed.connect(_on_view_changed.bind(before))
	after.view_changed.connect(_on_view_changed.bind(after))
	before.resized.connect(_restore_view.bind(before))
	before.mouse_exited.connect(_on_before_exited)
	after.resized.connect(_restore_view.bind(after))
	_tab_container.tab_changed.connect(func(i: int) -> void: tab_selected.emit(FocusOps.TABS[i]))


# --- Building -------------------------------------------------------------------------------------------------

func _build_header() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 10)
	var title := Label.new()
	title.text = "Focus Bench"
	title.add_theme_font_size_override(&"font_size", 15)
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	bar.add_child(title)
	_step.add_theme_font_size_override(&"font_size", 12)
	_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_step.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_step.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(_step)
	bar.add_child(_slider_pair("Colour", "Area", _weight, _weight_value, 0.0, 1.0, 0.05,
		FocusOrder.DEFAULT_COLOR_WEIGHT, "How similar shapes are grouped: leftmost = by colour only, rightmost = by size only",
		func(v: float) -> void:
			_weight_value.text = "%d/%d" % [int(round(v * 100.0)), int(round((1.0 - v) * 100.0))]
			weight_changed.emit(v)))
	_weight_value.text = "70/30"
	bar.add_child(VSeparator.new())
	bar.add_child(_slider_pair("Dim", "", _dim, _dim_value, 0.0, 1.0, 0.05, 0.5,
		"How visible the shapes outside this step are (0 = hidden, 1 = fully visible)",
		func(v: float) -> void:
			_dim_value.text = "%d%%" % int(round(v * 100.0))
			dim_changed.emit(v)))
	_dim_value.text = "50%"
	_show_all.text = "Show all"
	_show_all.focus_mode = Control.FOCUS_NONE
	_show_all.tooltip_text = "Show every shape at full strength for a moment (hold the idea, not the setting)"
	_show_all.add_theme_font_size_override(&"font_size", 12)
	_show_all.toggled.connect(func(on: bool) -> void: show_all_toggled.emit(on))
	bar.add_child(_show_all)
	return _pad(bar, 8, 6)


func _slider_pair(left: String, right: String, slider: HSlider, value_label: Label, lo: float, hi: float, step: float,
		start: float, tip: String, on_changed: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	row.add_child(_dim_label(left))
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = start
	slider.custom_minimum_size.x = 110.0
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.tooltip_text = tip
	slider.value_changed.connect(on_changed)
	row.add_child(slider)
	if not right.is_empty():
		row.add_child(_dim_label(right))
	value_label.add_theme_font_size_override(&"font_size", 11)
	value_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	value_label.custom_minimum_size.x = 44.0
	row.add_child(value_label)
	return row


func _build_body() -> Control:
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.add_child(_pane("BEFORE", before))
	_split.add_child(_pane("AFTER", after))
	return _split


func _pane(caption: String, canvas: CanvasView) -> Control:
	var host := Control.new()
	host.clip_contents = true
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.custom_minimum_size = Vector2(120, 120)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(canvas)
	var tag := Label.new()
	tag.text = caption
	tag.position = Vector2(8, 4)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_font_size_override(&"font_size", 11)
	tag.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	host.add_child(tag)
	return host


func _build_tabs() -> Control:
	_tab_container.tab_alignment = TabBar.ALIGNMENT_LEFT
	_tab_container.add_theme_font_size_override(&"font_size", 12)
	for t in FocusOps.TABS:
		var tab: FocusTab
		match t:
			FocusOps.Tab.SELECT: tab = FocusSelectTab.new()
			FocusOps.Tab.SIMPLIFY: tab = FocusSimplifyTab.new()
			FocusOps.Tab.SUBTRACT: tab = FocusSubtractTab.new()
			FocusOps.Tab.OUTLINE: tab = FocusOutlineTab.new()
			_: tab = FocusTargetTab.new(t)
		tab.name = FocusOps.title(t)
		tabs[t] = tab
		_tab_container.add_child(tab)
	return _pad(_tab_container, 8, 2)


func _build_footer() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 8)
	_status.add_theme_font_size_override(&"font_size", 11)
	_status.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.text = "Click shapes on the left to take them in or out of the effect   Ctrl+click adds a shape to this step   PgUp / PgDn step   Esc finish"
	bar.add_child(_status)
	_prev_btn = _bar_button("Previous", "Go back one step (PageUp)")
	_prev_btn.pressed.connect(func() -> void: prev_requested.emit())
	bar.add_child(_prev_btn)
	_next_btn = _bar_button("Next", "Go to the next step (PageDown)")
	_next_btn.pressed.connect(func() -> void: next_requested.emit())
	bar.add_child(_next_btn)
	_finish_btn = _bar_button("Finish", "Leave the bench and bring back the canvas and toolbars (Esc)")
	_finish_btn.custom_minimum_size = Vector2(110.0, 30.0)
	var style: StyleBoxFlat = ThemeProvider.make_tool_active_style()
	for state in [&"normal", &"hover", &"pressed", &"focus"]:
		_finish_btn.add_theme_stylebox_override(state, style)
	_finish_btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_finish_btn.pressed.connect(func() -> void: finish_requested.emit())
	bar.add_child(_finish_btn)
	return _pad(bar, 8, 6)


func _bar_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.x = 84.0
	b.add_theme_font_size_override(&"font_size", 12)
	return b


func _pad(child: Control, h: int, v: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override(&"margin_left", h)
	m.add_theme_constant_override(&"margin_right", h)
	m.add_theme_constant_override(&"margin_top", v)
	m.add_theme_constant_override(&"margin_bottom", v)
	m.add_child(child)
	return m


func _dim_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", 11)
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	return l


# --- State the controller pushes in ---------------------------------------------------------------------------

func current_tab() -> int:
	return FocusOps.TABS[clampi(_tab_container.current_tab, 0, FocusOps.TABS.size() - 1)]


func current_tab_node() -> FocusTab:
	return tabs[current_tab()]


func select_tab(tab: int) -> void:
	_tab_container.current_tab = FocusOps.TABS.find(tab)


## "Cluster 3 / 12 - 5 shapes" and whether Previous / Next have anywhere to go.
func set_step(text: String, has_prev: bool, has_next: bool) -> void:
	_step.text = text
	_prev_btn.disabled = not has_prev
	_next_btn.disabled = not has_next


func set_status(text: String) -> void:
	_status.text = text


func weight() -> float:
	return _weight.value


func dim_alpha() -> float:
	return _dim.value


func show_all() -> bool:
	return _show_all.button_pressed


func set_show_all(on: bool) -> void:
	_show_all.set_pressed_no_signal(on)


## Frames both canvases on `world_rect` (grid cells).
func frame(world_rect: Rect2) -> void:
	if before.size.x <= 0.0 or before.size.y <= 0.0:
		return
	before.frame_rect(before.size, world_rect, FRAME_MARGIN_CELLS)


# --- Synced view ----------------------------------------------------------------------------------------------

func _on_view_changed(source: CanvasView) -> void:
	if _syncing:
		return
	_syncing = true
	_center = source.view_center_cell()
	_zoom = source.get_zoom()
	var other: CanvasView = after if source == before else before
	other.set_view_center(_center, _zoom)
	_syncing = false


## A pane that was resized (the divider moved, the window changed) keeps the shared world centre.
func _restore_view(canvas: CanvasView) -> void:
	if _syncing or canvas.size.x <= 0.0:
		return
	_syncing = true
	canvas.set_view_center(_center, _zoom)
	_syncing = false


## The cursor left Before: drop the hover highlight (and any Layers-panel style preview) so nothing lingers on the art.
func _on_before_exited() -> void:
	before.clear_hover()
	before.clear_hover_preview()


# --- Test seams -----------------------------------------------------------------------------------------------

func prev_button() -> Button:
	return _prev_btn


func next_button() -> Button:
	return _next_btn


func finish_button() -> Button:
	return _finish_btn


func step_label() -> Label:
	return _step


func weight_slider() -> HSlider:
	return _weight


func dim_slider() -> HSlider:
	return _dim


func show_all_button() -> CheckButton:
	return _show_all


func tab_container() -> TabContainer:
	return _tab_container
