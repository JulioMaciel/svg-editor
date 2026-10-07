class_name ContextPage
extends VBoxContainer
## One OPERATION page of the bottom ContextDock (.claude/docs/CONTEXT_DOCK.md): a user-held panel (Filter,
## Subtract, Simplify, Fit, Grow/Hull/Bridge, Layer Outline, SVG Filter/Colors) laid out for a wide, short
## space. The scaffold every one of them used to copy-paste lives here:
##
##   title bar   Title · scope line ........................... badge  [X]
##   body        Controls (section columns, scrolls)  |  Readout (wraps, scrolls)  |  Actions
##
## Apply/Cancel (or Isolate/Reset/...) sit in the Actions column and the readout in its own column, both with
## fixed widths, so they stay reachable when the Controls zone scrolls on a narrow canvas.
##
## **A page has a FIXED height** (title bar + `body_height`): overflow scrolls inside a zone instead of growing
## the page. Otherwise a wrapping report line would resize the canvas under the user's cursor mid-drag.
##
## A page holds no document and no session state (the shell owns those); the shell shows it by setting
## `visible`, which the dock follows. Built in `_init()` (never `_ready()`): the shell seeds pages while they
## are still a detached, not-yet-in-tree subtree during boot. Subclasses build their sections in their own
## `_init()` -- calling `super()` first, GDScript does not run a script base class's `_init()` for them -- and use
## the helpers below.

signal close_requested  ## the title bar's X
signal apply_requested
signal cancel_requested

const COMPACT_BODY_H := 104.0  ## one-or-two-row ops (Simplify, Subtract, Grow/Hull/Bridge, Fit)
const TALL_BODY_H := 200.0  ## the dense forms (Layer Outline, the filters)
const READOUT_W := 240.0
const READOUT_TEXT_W := 220.0  ## a wrapped label needs a width to wrap against
const READOUT_TEXT_MARGIN := READOUT_W - READOUT_TEXT_W  ## what the scroll's own chrome takes off a label's width
const ACTIONS_W := 104.0
const SECTION_GAP := 10

var _title := Label.new()
var _title_bar: HBoxContainer
var _context := Label.new()
var _badge := Label.new()
var _close_btn: Button
var _body: HBoxContainer
var _controls_scroll: ScrollContainer
var _controls: HBoxContainer
var _readout_rule: VSeparator
var _readout_scroll: ScrollContainer
var _readout: VBoxContainer
var _actions_rule: VSeparator
var _actions_scroll: ScrollContainer
var _actions: VBoxContainer
var _apply_btn: Button
var _cancel_btn: Button
var _sections := 0
var _readout_text_w := READOUT_TEXT_W


func _init() -> void:
	add_theme_constant_override(&"separation", 4)
	_build_title_bar()
	_build_body()
	set_body_height(COMPACT_BODY_H)


func _build_title_bar() -> void:
	var bar := HBoxContainer.new()
	_title_bar = bar
	bar.add_theme_constant_override(&"separation", 8)
	_title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	bar.add_child(_title)
	_context.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_context.add_theme_font_size_override(&"font_size", 11)
	_context.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_context.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS  # one line: a wrapping scope would grow the bar
	_context.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(_context)
	_badge.add_theme_font_size_override(&"font_size", 11)
	_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge.visible = false
	bar.add_child(_badge)
	_close_btn = Button.new()
	_close_btn.text = "X"
	_close_btn.flat = true
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.tooltip_text = "Close"
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	bar.add_child(_close_btn)
	add_child(bar)


func _build_body() -> void:
	_body = HBoxContainer.new()
	_body.add_theme_constant_override(&"separation", 8)
	add_child(_body)

	# Both axes scroll (auto), so the zone's own minimum is zero: the page never widens or lengthens the dock.
	_controls_scroll = ScrollContainer.new()
	_controls_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(_controls_scroll)
	_controls = HBoxContainer.new()
	_controls.add_theme_constant_override(&"separation", SECTION_GAP)
	_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls_scroll.add_child(_controls)

	_readout_rule = VSeparator.new()
	_body.add_child(_readout_rule)
	_readout_scroll = ScrollContainer.new()
	_readout_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_readout_scroll.custom_minimum_size.x = READOUT_W
	_readout_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(_readout_scroll)
	_readout = VBoxContainer.new()
	_readout.add_theme_constant_override(&"separation", 3)
	_readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_readout_scroll.add_child(_readout)

	_actions_rule = VSeparator.new()
	_body.add_child(_actions_rule)
	# In its own scroll like the other zones: a page never grows, however many actions a panel adds.
	_actions_scroll = ScrollContainer.new()
	_actions_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_actions_scroll.custom_minimum_size.x = ACTIONS_W
	_actions_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(_actions_scroll)
	_actions = VBoxContainer.new()
	_actions.add_theme_constant_override(&"separation", 4)
	_actions.alignment = BoxContainer.ALIGNMENT_END  # the primary button hugs the bottom-right corner
	_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_actions_scroll.add_child(_actions)
	_sync_zones()


# --- Building (for subclasses) ------------------------------------------------------------------

## The page's whole height is the title bar plus this. Pass TALL_BODY_H for a dense form.
func set_body_height(h: float) -> void:
	_body.custom_minimum_size.y = h


func body_height() -> float:
	return _body.custom_minimum_size.y


## A dense page trades readout width for Controls width (its report wraps in the narrower column). Resizes the
## labels already added too, so it may be called at any point of the build.
func set_readout_width(w: float) -> void:
	_readout_text_w = w - READOUT_TEXT_MARGIN
	_readout_scroll.custom_minimum_size.x = w
	for child in _readout.get_children():
		(child as Control).custom_minimum_size.x = _readout_text_w


func set_title(text: String) -> void:
	_title.text = text


## Puts `control` in the title bar right after the title (before the dim context line) -- the Outline's Shape | Layer
## switch, which both faces of that page carry.
func add_title_control(control: Control) -> void:
	_title_bar.add_child(control)
	_title_bar.move_child(control, _title.get_index() + 1)


## The dim one-line context after the title ("selection · 14 shapes", the layer's name, ...).
func set_context(text: String) -> void:
	_context.text = text
	_context.tooltip_text = text


## A short right-aligned figure in the title bar (the filters' "7 / 24"); empty hides it.
func set_badge(text: String, accent: bool = false) -> void:
	_badge.text = text
	_badge.visible = not text.is_empty()
	_badge.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT if accent else ThemeProvider.COLOR_TEXT)


## Adds one column to the Controls zone: an optional dim header over `content`, `min_width` wide at least.
## A rule separates it from the previous column unless `rule` is false (a page whose columns hide
## themselves, like the filters', lets the gap alone separate them -- a hidden column must not strand one).
## Returns the column, so a caller can hide a whole section.
func add_section(header: String, content: Control, min_width: float = 0.0, rule: bool = true) -> VBoxContainer:
	if _sections > 0 and rule:
		_controls.add_child(VSeparator.new())
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 3)
	col.custom_minimum_size.x = min_width
	if not header.is_empty():
		col.add_child(_dim_label(header))
	col.add_child(content)
	_controls.add_child(col)
	_sections += 1
	return col


## One column stacking several SELF-HIDING parts (a filter facet shows only when the scope offers a real
## choice on it); the column hides itself once every part has, so no gap is left behind. No rules between
## such columns (see `add_section`).
func add_group(parts: Array[Control], min_width: float = 0.0) -> VBoxContainer:
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override(&"separation", 8)
	for p in parts:
		inner.add_child(p)
	var column := add_section("", inner, min_width, false)
	var sync := func() -> void:
		var any := false
		for p in parts:
			if p.visible:
				any = true
		column.visible = any
	for p in parts:
		p.visibility_changed.connect(sync)
	sync.call()
	return column


## Adds a label to the Readout zone (it wraps at READOUT_TEXT_W). `warn` paints it as a warning.
func _readout_label(warn: bool = false) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override(&"font_size", 11)
	l.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING if warn else ThemeProvider.COLOR_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = _readout_text_w
	_readout.add_child(l)
	_sync_zones()
	return l


## Adds a button to the Actions column (top to bottom).
func _add_action(btn: Button) -> void:
	_actions.add_child(btn)
	_sync_zones()


## The Cancel (top) / primary (bottom) pair every Apply-style page ends with. The primary starts disabled:
## the shell enables it once the plan has something to apply.
func _add_apply_cancel(apply_text: String, apply_tip: String, cancel_tip: String) -> void:
	_cancel_btn = _small_button("Cancel", cancel_tip)
	_cancel_btn.pressed.connect(func() -> void: cancel_requested.emit())
	_add_action(_cancel_btn)
	_apply_btn = _small_button(apply_text, apply_tip)
	_apply_btn.disabled = true
	_apply_btn.pressed.connect(func() -> void: apply_requested.emit())
	_add_action(_apply_btn)


## Shows each zone only while it has something in it (a filter has no readout; a read-only page no actions).
func _sync_zones() -> void:
	if _readout == null or _actions == null:
		return
	var has_readout := _readout.get_child_count() > 0
	_readout_rule.visible = has_readout
	_readout_scroll.visible = has_readout
	var has_actions := _actions.get_child_count() > 0
	_actions_rule.visible = has_actions
	_actions_scroll.visible = has_actions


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


## One "tag  slider  value" row (the five ops that have a slider all shared this shape). `slider_min_w` gives
## the slider room in a column that would otherwise squeeze it to nothing.
func _range_row(tag: String, slider: HSlider, value_label: Label, lo: float, hi: float,
		step: float, start: float, on_changed: Callable, tag_w: float = 22.0,
		slider_min_w: float = 0.0, value_w: float = 48.0) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var tag_label := _dim_label(tag)
	tag_label.custom_minimum_size.x = tag_w
	row.add_child(tag_label)
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = start
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size.x = slider_min_w
	slider.value_changed.connect(on_changed)
	row.add_child(slider)
	value_label.add_theme_font_size_override(&"font_size", 11)
	value_label.custom_minimum_size.x = value_w
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row


# --- Test seams ---------------------------------------------------------------------------------

func title_label() -> Label:
	return _title


func context_label() -> Label:
	return _context


func badge_label() -> Label:
	return _badge


func close_button() -> Button:
	return _close_btn


func apply_button() -> Button:
	return _apply_btn


func cancel_button() -> Button:
	return _cancel_btn


func controls_scroll() -> ScrollContainer:
	return _controls_scroll


func readout_scroll() -> ScrollContainer:
	return _readout_scroll


func actions_box() -> VBoxContainer:
	return _actions


## The Actions zone as a whole (the scroll holding `actions_box`) -- what shows and hides with its content.
func actions_zone() -> ScrollContainer:
	return _actions_scroll
