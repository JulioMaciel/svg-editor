class_name TraceWorkspace
extends Control
## Trace Image's workspace (.claude/docs/RASTER_TRACE.md): a pasted or opened raster is refined into a new grid asset on a
## surface that COVERS THE WHOLE CANVAS PANEL (mode bar, canvas, Context dock) until Accept or Cancel. Layout:
##
##   top bar     title, where the image came from, Paste / Open, the four view modes, zoom
##   sidebar     presets, the five knobs (each with a line saying what it does), the result and its palette
##   stage       `TraceView`: original and traced under one zoom / pan, or the empty state (paste / open / drop)
##   bottom bar  the key hints, Cancel, Accept
##
## Holds no image and no plan: the controller pushes the source, the art and the report in, and reads the knobs back.
## A plain Control root (minimum size 0, content clipped) so a wide bar can never push the window wider. Built entirely in
## `_init()` (no .tscn), like the panels it replaces.

signal params_changed
signal accept_requested
signal cancel_requested
signal paste_requested
signal open_requested

const SIDES: Array[int] = [256, 384, 512]
const SIDEBAR_W := 296.0
## {name, colours, smoothness px, speck size px}. "Balanced" is also what Reset returns to.
const PRESETS: Array[Dictionary] = [
	{"name": "Simple", "colors": 6, "smooth": 1.25, "min_area": 12},
	{"name": "Balanced", "colors": 12, "smooth": 0.75, "min_area": 6},
	{"name": "Detailed", "colors": 20, "smooth": 0.5, "min_area": 3},
]
const MODE_NAMES: Array[String] = ["Side by side", "Slider", "Original", "Traced"]
const MODE_TIPS: Array[String] = [
	"Original and traced next to each other (1)",
	"One picture with a draggable divider between original and traced (2)",
	"Only the original (3)",
	"Only the traced result (4)",
]

var view := TraceView.new()

var _colors_slider := HSlider.new()
var _colors_value := Label.new()
var _smooth_slider := HSlider.new()
var _smooth_value := Label.new()
var _speck_slider := HSlider.new()
var _speck_value := Label.new()
var _drop_bg := CheckBox.new()
var _side := OptionButton.new()
var _preset_buttons: Array[Button] = []
var _mode_buttons: Array[Button] = []
var _paste_btn: Button
var _open_btn: Button
var _source_info := Label.new()
var _zoom_label := Label.new()
var _summary := Label.new()
var _swatches := HFlowContainer.new()
var _warn := Label.new()
var _refusal := Label.new()
var _empty_box: VBoxContainer
var _accept_btn: Button
var _cancel_btn: Button
var _sidebar_scroll: ScrollContainer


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
	col.add_child(_build_top_bar())
	col.add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.add_theme_constant_override(&"separation", 0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	body.add_child(_build_sidebar())
	body.add_child(VSeparator.new())
	body.add_child(_build_stage())
	col.add_child(HSeparator.new())
	col.add_child(_build_bottom_bar())
	view.view_changed.connect(_refresh_zoom_label)
	set_has_image(false)
	_sync_presets()
	_refresh_values()
	_refresh_zoom_label()


# --- Building -------------------------------------------------------------------------------------------------

func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 8)
	var title := Label.new()
	title.text = "Trace Image"
	title.add_theme_font_size_override(&"font_size", 15)
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	bar.add_child(title)
	_source_info.add_theme_font_size_override(&"font_size", 11)
	_source_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_source_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_source_info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(_source_info)
	_paste_btn = _bar_button("Paste", "Replace the image with the one on the clipboard (Ctrl+V)")
	_paste_btn.pressed.connect(func() -> void: paste_requested.emit())
	bar.add_child(_paste_btn)
	_open_btn = _bar_button("Open...", "Pick an image file (PNG, JPG, WebP, BMP, TGA). You can also drop one here.")
	_open_btn.pressed.connect(func() -> void: open_requested.emit())
	bar.add_child(_open_btn)
	bar.add_child(VSeparator.new())
	var group := ButtonGroup.new()
	for i in MODE_NAMES.size():
		var b := _bar_button(MODE_NAMES[i], MODE_TIPS[i])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == TraceView.Mode.SIDE_BY_SIDE
		b.pressed.connect(set_view_mode.bind(i))
		_mode_buttons.append(b)
		bar.add_child(b)
	bar.add_child(VSeparator.new())
	var fit_btn := _bar_button("Fit", "Show the whole image (F, or double-click)")
	fit_btn.pressed.connect(fit_view)
	bar.add_child(fit_btn)
	var one_btn := _bar_button("1:1", "One image pixel per screen pixel")
	one_btn.pressed.connect(func() -> void: view.actual_size())
	bar.add_child(one_btn)
	_zoom_label.add_theme_font_size_override(&"font_size", 11)
	_zoom_label.custom_minimum_size.x = 44.0
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(_zoom_label)
	return _pad(bar, 8, 6)


func _build_sidebar() -> Control:
	_sidebar_scroll = ScrollContainer.new()
	_sidebar_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sidebar_scroll.custom_minimum_size.x = SIDEBAR_W
	_sidebar_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 10)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sidebar_scroll.add_child(_pad(col, 12, 10))

	col.add_child(_header("Preset"))
	var presets := HBoxContainer.new()
	presets.add_theme_constant_override(&"separation", 4)
	for i in PRESETS.size():
		var b := _bar_button(String(PRESETS[i]["name"]), "%d colours, smoothness %.2f, specks under %d px" % [
			int(PRESETS[i]["colors"]), float(PRESETS[i]["smooth"]), int(PRESETS[i]["min_area"])])
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(apply_preset.bind(i))
		_preset_buttons.append(b)
		presets.add_child(b)
	col.add_child(presets)

	col.add_child(_header("Refine"))
	col.add_child(_slider_row("Colours", "How many flat colours the picture is reduced to. Each becomes one stacked shape.",
		_colors_slider, _colors_value, 2.0, 24.0, 1.0, 12.0))
	col.add_child(_slider_row("Smoothness", "How far curves may drift from the pixel edge. Higher is rounder, lower is more faithful.",
		_smooth_slider, _smooth_value, 0.25, 2.0, 0.05, 0.75))
	col.add_child(_slider_row("Speck size", "Spots and slivers smaller than this many pixels merge into their neighbour.",
		_speck_slider, _speck_value, 1.0, 40.0, 1.0, 6.0))
	_drop_bg.text = "Remove background"
	_drop_bg.button_pressed = true
	_drop_bg.focus_mode = Control.FOCUS_NONE
	_drop_bg.tooltip_text = "Drop the colour that fills the image border. Pieces of it inside the art stay."
	_drop_bg.toggled.connect(func(_on: bool) -> void: _knob_changed())
	col.add_child(_drop_bg)
	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override(&"separation", 8)
	size_row.add_child(_dim("Working size"))
	for s in SIDES:
		_side.add_item("%d px" % s)
	_side.select(1)
	_side.focus_mode = Control.FOCUS_NONE
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side.tooltip_text = "The longest side the image is traced at. Bigger keeps finer detail but traces slower."
	_side.item_selected.connect(func(_i: int) -> void: _knob_changed())
	size_row.add_child(_side)
	col.add_child(size_row)
	var reset := _bar_button("Reset", "Back to the Balanced preset")
	reset.pressed.connect(reset_knobs)
	col.add_child(reset)

	col.add_child(HSeparator.new())
	col.add_child(_header("Result"))
	_summary.add_theme_font_size_override(&"font_size", 11)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_summary)
	_swatches.add_theme_constant_override(&"h_separation", 3)
	_swatches.add_theme_constant_override(&"v_separation", 3)
	col.add_child(_swatches)
	_warn.add_theme_font_size_override(&"font_size", 11)
	_warn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_SELECTED)
	_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_warn)
	_refusal.add_theme_font_size_override(&"font_size", 11)
	_refusal.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
	_refusal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_refusal)
	return _sidebar_scroll


func _build_stage() -> Control:
	var stage := Control.new()
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.clip_contents = true
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(view)
	_empty_box = VBoxContainer.new()
	_empty_box.add_theme_constant_override(&"separation", 8)
	_empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_empty_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var head := Label.new()
	head.text = "Turn a picture into a grid asset"
	head.add_theme_font_size_override(&"font_size", 18)
	head.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_box.add_child(head)
	var hint := Label.new()
	hint.text = "Copy an image and paste it here (Ctrl+V), drop an image file onto the window, or open one."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 320.0
	hint.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_empty_box.add_child(hint)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 8)
	var paste := _bar_button("Paste from clipboard", "Ctrl+V")
	paste.pressed.connect(func() -> void: paste_requested.emit())
	row.add_child(paste)
	var open := _bar_button("Open file...", "PNG, JPG, WebP, BMP, TGA")
	open.pressed.connect(func() -> void: open_requested.emit())
	row.add_child(open)
	_empty_box.add_child(row)
	stage.add_child(_empty_box)
	return stage


func _build_bottom_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 8)
	var hints := Label.new()
	hints.text = "Wheel zoom   Drag pan   Double-click fit   1-4 view   Ctrl+V new image   Enter accept   Esc cancel"
	hints.add_theme_font_size_override(&"font_size", 11)
	hints.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	hints.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hints.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hints.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(hints)
	_cancel_btn = _bar_button("Cancel", "Discard the trace and go back to the canvas (Esc)")
	_cancel_btn.custom_minimum_size.x = 84.0
	_cancel_btn.pressed.connect(func() -> void: cancel_requested.emit())
	bar.add_child(_cancel_btn)
	_accept_btn = _bar_button("Accept", "Create the grid asset from this trace and open it (Enter)")
	_accept_btn.custom_minimum_size = Vector2(110.0, 30.0)
	var style: StyleBoxFlat = ThemeProvider.make_tool_active_style()
	for state in [&"normal", &"hover", &"pressed", &"focus"]:
		_accept_btn.add_theme_stylebox_override(state, style)
	_accept_btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_accept_btn.disabled = true
	_accept_btn.pressed.connect(func() -> void: accept_requested.emit())
	bar.add_child(_accept_btn)
	return _pad(bar, 8, 6)


func _bar_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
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


func _header(text: String) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override(&"font_size", 10)
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	return l


func _dim(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", 12)
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	return l


## "Title ............ value", the slider under it, one dim line saying what it does.
func _slider_row(title: String, help: String, slider: HSlider, value_label: Label, lo: float, hi: float,
		step: float, start: float) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 1)
	var head := HBoxContainer.new()
	var t := _dim(title)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	value_label.add_theme_font_size_override(&"font_size", 12)
	value_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	head.add_child(value_label)
	box.add_child(head)
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = start
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.tooltip_text = help
	slider.value_changed.connect(func(_v: float) -> void: _knob_changed())
	box.add_child(slider)
	var note := Label.new()
	note.text = help
	note.add_theme_font_size_override(&"font_size", 10)
	note.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	return box


# --- Knobs ----------------------------------------------------------------------------------------------------

func colors() -> int:
	return roundi(_colors_slider.value)


func smooth() -> float:
	return _smooth_slider.value


func min_area() -> int:
	return roundi(_speck_slider.value)


func drop_background() -> bool:
	return _drop_bg.button_pressed


func working_side() -> int:
	return SIDES[clampi(_side.selected, 0, SIDES.size() - 1)]


## Seeds the knobs without emitting (the controller restores them from Settings on open).
func seed_knobs(colors_n: int, smooth_px: float, min_px: int, drop_bg: bool, side: int) -> void:
	_colors_slider.set_value_no_signal(clampf(colors_n, _colors_slider.min_value, _colors_slider.max_value))
	_smooth_slider.set_value_no_signal(clampf(smooth_px, _smooth_slider.min_value, _smooth_slider.max_value))
	_speck_slider.set_value_no_signal(clampf(min_px, _speck_slider.min_value, _speck_slider.max_value))
	_drop_bg.set_pressed_no_signal(drop_bg)
	_side.select(SIDES.find(side) if SIDES.has(side) else 1)
	_refresh_values()
	_sync_presets()


func apply_preset(index: int) -> void:
	var p: Dictionary = PRESETS[clampi(index, 0, PRESETS.size() - 1)]
	_colors_slider.set_value_no_signal(float(p["colors"]))
	_smooth_slider.set_value_no_signal(float(p["smooth"]))
	_speck_slider.set_value_no_signal(float(p["min_area"]))
	_knob_changed()


## The Balanced preset, background removal on, 384 px.
func reset_knobs() -> void:
	_drop_bg.set_pressed_no_signal(true)
	_side.select(SIDES.find(SettingsKeys.DEFAULT_TRACE_SIDE))
	apply_preset(1)


func _knob_changed() -> void:
	_refresh_values()
	_sync_presets()
	params_changed.emit()


func _refresh_values() -> void:
	_colors_value.text = "%d" % colors()
	_smooth_value.text = "%.2f" % smooth()
	_speck_value.text = "%d px" % min_area()


## A preset button reads as pressed only while the three sliders sit exactly on it.
func _sync_presets() -> void:
	for i in _preset_buttons.size():
		var p: Dictionary = PRESETS[i]
		_preset_buttons[i].set_pressed_no_signal(colors() == int(p["colors"]) \
			and is_equal_approx(smooth(), float(p["smooth"])) and min_area() == int(p["min_area"]))


# --- Content and readout --------------------------------------------------------------------------------------

## `origin` is where the image came from ("clipboard", a file name).
func set_source(img: Image, origin: String) -> void:
	view.set_source(img)
	set_has_image(img != null and not img.is_empty())
	_source_info.text = "" if img == null else "%s  -  %d x %d px" % [origin, img.get_width(), img.get_height()]
	set_report({})


## The traced art and the source-px rect it covers.
func set_art(art: FlatArt, content: Rect2 = Rect2()) -> void:
	view.set_art(art, content)


func set_busy(busy: bool) -> void:
	view.set_busy(busy)
	if busy:
		set_accept_enabled(false)


func set_has_image(has: bool) -> void:
	view.visible = has
	_empty_box.visible = not has
	for b in _mode_buttons:
		b.disabled = not has
	if not has:
		set_accept_enabled(false)


func set_accept_enabled(on: bool) -> void:
	_accept_btn.disabled = not on


func is_accept_enabled() -> bool:
	return not _accept_btn.disabled


## `plan` is a `RasterTrace.plan` result (or {} while nothing has finished): the figures and palette, or why it refused.
## `grid_warnings`: what the grid conversion dropped, as one line.
func set_report(plan: Dictionary, grid_warnings: String = "") -> void:
	var report: Dictionary = plan.get("report", {})
	var refusal: String = plan.get("refusal", "")
	var palette: PackedColorArray = plan.get("palette", PackedColorArray())
	for c in _swatches.get_children():
		c.queue_free()
		_swatches.remove_child(c)
	var ok: bool = refusal.is_empty() and not report.is_empty()
	if ok:
		_summary.text = "%d colours, %d shapes, %d rings\n%s anchors\nTraced at %d x %d in %d ms" % [
			int(report["colors"]), int(report["shapes"]), int(report["rings"]), _short(int(report["anchors"])),
			int(report["w"]), int(report["h"]), int(report["ms"])]
		for i in range(palette.size() - 1, -1, -1):  # top layer first: the colours the eye meets first
			_swatches.add_child(_swatch(palette[i]))
	else:
		_summary.text = "Nothing traced yet" if refusal.is_empty() else ""
	_refusal.text = ("Nothing to create: " + refusal) if not refusal.is_empty() else ""
	_refusal.visible = not refusal.is_empty()
	_warn.text = grid_warnings
	_warn.visible = not grid_warnings.is_empty()
	set_accept_enabled(ok)


func _swatch(c: Color) -> Control:
	var r := ColorRect.new()
	r.color = Color(c, 1.0)
	r.custom_minimum_size = Vector2(22.0, 22.0)
	r.tooltip_text = "#" + c.to_html(false)
	return r


static func _short(n: int) -> String:
	return "%.1fk" % (float(n) / 1000.0) if n >= 1000 else str(n)


# --- View -----------------------------------------------------------------------------------------------------

func set_view_mode(mode: int) -> void:
	view.set_mode(mode)
	for i in _mode_buttons.size():
		_mode_buttons[i].set_pressed_no_signal(i == view.mode())


func fit_view() -> void:
	view.fit()


func _refresh_zoom_label() -> void:
	_zoom_label.text = "%d%%" % roundi(view.view_scale() * 100.0) if view.has_source() else ""
	for i in _mode_buttons.size():
		_mode_buttons[i].set_pressed_no_signal(i == view.mode())


# --- Test seams -----------------------------------------------------------------------------------------------

func accept_button() -> Button:
	return _accept_btn


func cancel_button() -> Button:
	return _cancel_btn


func empty_state_visible() -> bool:
	return _empty_box.visible


func summary_text() -> String:
	return _summary.text


func refusal_text() -> String:
	return _refusal.text


func swatch_count() -> int:
	return _swatches.get_child_count()


func preset_pressed(index: int) -> bool:
	return _preset_buttons[index].button_pressed
