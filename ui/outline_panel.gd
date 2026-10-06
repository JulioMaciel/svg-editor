class_name OutlinePanel
extends VBoxContainer
## The Outline section at the bottom of the Paint column, right after Vertex Color (see
## .claude/docs/STROKES.md and BORDER_SHAPES.md), shown while the toolbar's Outline toggle is pressed.
## Two blocks: Stroke (a face's / Line's painted band) and Border (a shape's live-linked outward-
## offset face). Its own `visible` is the open/closed state; the first child is a separator, so
## hiding the panel hides that too. editor_shell parents it into PaintPanel.outline_slot().
##
## One click on Width/Align/Join/Color does two things at once (see
## editor_shell._on_stroke_align_picked and friends): it applies to every eligible face in the
## current Face/Shape-mode selection, AND it becomes the sticky default (ctx.stroke_default_*) a
## fresh Stroke starts as. With nothing selected the panel is purely that default-picker -- the
## same "one click, two jobs" idiom CurveKindPanel already established for curve kind.
##
## Align/Join/Cap are icon-only radio rows (ButtonGroup.allow_unpress = true, CurveKindPanel's own
## mechanism) so a mixed selection can honestly show "no single answer" with every button up.
## Width/Color show the first selected face's own value (RecolorSession.seed_color's precedent --
## this codebase has no separate "mixed" indicator for those, so neither does this panel).
##
## The CAP row is the Line half of this panel (.claude/docs/LINES.md): a Line's stroke has no
## alignment (an open path has no interior, so it's always CENTER) but DOES have caps, which a
## face's closed stroke never needs. The shell disables the whole ALIGN row while the current
## targets are lines and the whole CAP row while they're faces -- a mixed face+line selection
## disables both, still applying width/colour/join to everything (see set_align_enabled/
## set_cap_enabled). Width/Color/Join stay shared, since both kinds use them identically.
##
## The BORDER block acts on the selected SHAPES (editor_shell derives them with
## TopologyOps.border_shape_seeds): four buttons, each enabled by the shell from the shared
## TopologyOps.border_*_targets predicates (set_border_state), so a button is never live on a set the
## action would refuse. The Hide button reads "Show Border" once every hideable Border is hidden.
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it's still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as CurveKindPanel/ViewOptionsPanel.

signal width_previewed(w: float)      ## live drag/typing -- no undo step, see StrokeEditSession.preview_width
signal width_committed(w: float)      ## release / Enter / focus-out -- one undo step
signal align_picked(align: int)       ## FaceData.StrokeAlign -- applies + becomes the sticky default
signal join_picked(join: int)         ## FaceData.StrokeJoin -- applies + becomes the sticky default
signal cap_picked(cap: int)           ## LineData.LineCap -- applies + becomes the sticky default
signal color_swatch_pressed(at: Vector2)  ## shell opens its own ColorEditPopup near `at`
signal add_requested                  ## "Add Outline" -- stamps the sticky outline onto every selected face that has none
signal remove_requested
signal border_add_requested
signal border_remove_requested
signal border_reset_requested
signal border_hidden_requested(hide: bool)  ## true = Hide Border, false = Show Border
signal close_requested

const _BTN_H := 26.0
const _ALIGN_ORDER: Array[int] = [FaceData.StrokeAlign.INSIDE, FaceData.StrokeAlign.CENTER, FaceData.StrokeAlign.OUTSIDE]
const _JOIN_ORDER: Array[int] = [FaceData.StrokeJoin.MITER, FaceData.StrokeJoin.ROUND, FaceData.StrokeJoin.BEVEL]
const _CAP_ORDER: Array[int] = [LineData.LineCap.BUTT, LineData.LineCap.ROUND, LineData.LineCap.SQUARE]
const _ALIGN_ICON := {
	FaceData.StrokeAlign.INSIDE: _Icon.Kind.ALIGN_INSIDE,
	FaceData.StrokeAlign.CENTER: _Icon.Kind.ALIGN_CENTER,
	FaceData.StrokeAlign.OUTSIDE: _Icon.Kind.ALIGN_OUTSIDE,
}
const _JOIN_ICON := {
	FaceData.StrokeJoin.MITER: _Icon.Kind.JOIN_MITER,
	FaceData.StrokeJoin.ROUND: _Icon.Kind.JOIN_ROUND,
	FaceData.StrokeJoin.BEVEL: _Icon.Kind.JOIN_BEVEL,
}
const _CAP_ICON := {
	LineData.LineCap.BUTT: _Icon.Kind.CAP_BUTT,
	LineData.LineCap.ROUND: _Icon.Kind.CAP_ROUND,
	LineData.LineCap.SQUARE: _Icon.Kind.CAP_SQUARE,
}
const _ALIGN_TIP := {
	FaceData.StrokeAlign.INSIDE: "Inside -- the band stays within the shape's own boundary",
	FaceData.StrokeAlign.CENTER: "Center -- the band straddles the boundary, half in, half out",
	FaceData.StrokeAlign.OUTSIDE: "Outside -- the band grows out past the boundary",
}
const _JOIN_TIP := {
	FaceData.StrokeJoin.MITER: "Miter -- sharp corners",
	FaceData.StrokeJoin.ROUND: "Round -- rounded corners",
	FaceData.StrokeJoin.BEVEL: "Bevel -- corners cut flat",
}
const _CAP_TIP := {
	LineData.LineCap.BUTT: "Butt -- ends exactly at the endpoint",
	LineData.LineCap.ROUND: "Round -- a half-disc past the endpoint",
	LineData.LineCap.SQUARE: "Square -- a half-width square past the endpoint",
}

var _width_spin := SpinBox.new()
var _align_group := ButtonGroup.new()
var _join_group := ButtonGroup.new()
var _cap_group := ButtonGroup.new()
var _align_buttons: Dictionary[int, Button] = {}
var _join_buttons: Dictionary[int, Button] = {}
var _cap_buttons: Dictionary[int, Button] = {}
var _swatch := Button.new()
var _add_btn: Button
var _remove_btn: Button
var _close_btn: Button
var _border_add_btn := Button.new()
var _border_remove_btn := Button.new()
var _border_reset_btn := Button.new()
var _border_hide_btn := Button.new()
var _border_hide_is_show := false  ## the Hide button currently reads (and emits) "Show Border"


func _init() -> void:
	add_theme_constant_override(&"separation", 6)
	add_child(HSeparator.new())
	_build_header()
	_build_stroke_label()
	_build_width_row()
	_build_align_row()
	_build_join_row()
	_build_cap_row()
	_build_color_row()
	_build_remove_row()
	_build_border_block()


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var title := Label.new()
	title.text = "Outline"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	title.add_theme_font_size_override(&"font_size", 19)
	row.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_close_btn = Button.new()
	_close_btn.text = "X"
	_close_btn.flat = true
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.tooltip_text = "Close"
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(_close_btn)
	add_child(row)


func _build_stroke_label() -> void:
	add_child(_make_sub_label("Stroke"))


func _make_sub_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	return label


func _build_width_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var label := Label.new()
	label.text = "Width"
	label.custom_minimum_size.x = 48.0
	row.add_child(label)
	_width_spin.min_value = 0.0
	_width_spin.max_value = 64.0
	_width_spin.step = 0.1
	_width_spin.value = 1.0
	_width_spin.custom_minimum_size = Vector2(72.0, 0.0)
	_width_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_width_spin.tooltip_text = "Stroke width, in grid cells"
	_width_spin.value_changed.connect(func(v: float) -> void: width_previewed.emit(v))
	# SpinBox has no dedicated "drag ended"/"commit" signal (unlike ColorPicker's debounce or
	# ReferencePanel's own drag_started/drag_ended pair) -- a button release, Enter, or clicking
	# away are the three ways a spinbox edit actually finishes, so all three commit.
	_width_spin.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
			width_committed.emit(_width_spin.value))
	var line_edit := _width_spin.get_line_edit()
	line_edit.text_submitted.connect(func(_t: String) -> void: width_committed.emit(_width_spin.value))
	line_edit.focus_exited.connect(func() -> void: width_committed.emit(_width_spin.value))
	row.add_child(_width_spin)
	add_child(row)


func _build_align_row() -> void:
	_align_group.allow_unpress = true  # a mixed selection leaves every button up -- CurveKindPanel's own mechanism
	var row := _make_row()
	for align in _ALIGN_ORDER:
		var b := _make_radio_button(_align_group, _ALIGN_ICON[align],
			RichTooltip.title(_align_name(align)) + "\n" + _ALIGN_TIP[align])
		b.pressed.connect(func() -> void: align_picked.emit(align))
		_align_buttons[align] = b
		row.add_child(b)
	add_child(row)


func _build_join_row() -> void:
	_join_group.allow_unpress = true
	var row := _make_row()
	for join in _JOIN_ORDER:
		var b := _make_radio_button(_join_group, _JOIN_ICON[join],
			RichTooltip.title(_join_name(join)) + "\n" + _JOIN_TIP[join])
		b.pressed.connect(func() -> void: join_picked.emit(join))
		_join_buttons[join] = b
		row.add_child(b)
	add_child(row)


func _build_cap_row() -> void:
	_cap_group.allow_unpress = true
	var row := _make_row()
	for cap in _CAP_ORDER:
		var b := _make_radio_button(_cap_group, _CAP_ICON[cap],
			RichTooltip.title(_cap_name(cap)) + "\n" + _CAP_TIP[cap])
		b.pressed.connect(func() -> void: cap_picked.emit(cap))
		_cap_buttons[cap] = b
		row.add_child(b)
	add_child(row)


func _build_color_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var label := Label.new()
	label.text = "Color"
	label.custom_minimum_size.x = 48.0
	row.add_child(label)
	_swatch.custom_minimum_size = Vector2(0.0, 22.0)
	_swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_swatch.focus_mode = Control.FOCUS_NONE
	_swatch.tooltip_text = "Stroke color"
	_apply_swatch_color(Color.BLACK)
	_swatch.pressed.connect(func() -> void: color_swatch_pressed.emit(_swatch.get_global_rect().position))
	row.add_child(_swatch)
	add_child(row)


func _build_remove_row() -> void:
	var row := _make_row()
	_add_btn = Button.new()
	_add_btn.text = "Add Outline"
	_add_btn.tooltip_text = "Gives each selected shape an outline in the width, alignment, join and colour set above"
	_add_btn.focus_mode = Control.FOCUS_NONE
	_add_btn.disabled = true  # shell enables it while some selected face has no stroke yet
	_add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_btn.clip_text = true
	_add_btn.pressed.connect(func() -> void: add_requested.emit())
	row.add_child(_add_btn)
	_remove_btn = Button.new()
	_remove_btn.text = "Remove Outline"
	_remove_btn.focus_mode = Control.FOCUS_NONE
	_remove_btn.disabled = true  # shell enables it once something in the selection has a stroke
	_remove_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_remove_btn.clip_text = true
	_remove_btn.pressed.connect(func() -> void: remove_requested.emit())
	row.add_child(_remove_btn)
	add_child(row)


func _build_border_block() -> void:
	add_child(HSeparator.new())
	add_child(_make_sub_label("Border"))
	_setup_border_button(_border_add_btn, "Add Border",
		"Adds a live-linked Border, one cell outward, painted behind each selected shape that has none")
	_border_add_btn.pressed.connect(func() -> void: border_add_requested.emit())
	_setup_border_button(_border_remove_btn, "Remove Border", "Deletes the Border of each selected shape")
	_border_remove_btn.pressed.connect(func() -> void: border_remove_requested.emit())
	_setup_border_button(_border_reset_btn, "Reset Shape",
		"Drops every hand edit on the selected shapes' Borders, back to the pure one-cell offset")
	_border_reset_btn.pressed.connect(func() -> void: border_reset_requested.emit())
	_setup_border_button(_border_hide_btn, "Hide Border", "Hides (or shows) just the Border of each selected shape")
	_border_hide_btn.pressed.connect(func() -> void: border_hidden_requested.emit(not _border_hide_is_show))
	var top := _make_row()
	top.add_child(_border_add_btn)
	top.add_child(_border_remove_btn)
	add_child(top)
	var bottom := _make_row()
	bottom.add_child(_border_reset_btn)
	bottom.add_child(_border_hide_btn)
	add_child(bottom)


func _setup_border_button(b: Button, text: String, tip: String) -> void:
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = true  # shell enables each from the shared TopologyOps.border_*_targets predicates
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true


func _make_row() -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 4)
	return hb


func _make_radio_button(group: ButtonGroup, icon_kind: int, tip: String) -> Button:
	var b := RichTooltipButton.new()
	b.text = ""
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.toggle_mode = true
	b.button_group = group
	b.custom_minimum_size = Vector2(0.0, _BTN_H)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	b.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	var icon := _Icon.new()
	icon.kind = icon_kind
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(icon)
	b.toggled.connect(func(_on: bool) -> void: icon.queue_redraw())
	return b


static func _align_name(align: int) -> String:
	match align:
		FaceData.StrokeAlign.INSIDE: return "Inside"
		FaceData.StrokeAlign.OUTSIDE: return "Outside"
		_: return "Center"


static func _join_name(join: int) -> String:
	match join:
		FaceData.StrokeJoin.ROUND: return "Round"
		FaceData.StrokeJoin.BEVEL: return "Bevel"
		_: return "Miter"


static func _cap_name(cap: int) -> String:
	match cap:
		LineData.LineCap.ROUND: return "Round"
		LineData.LineCap.SQUARE: return "Square"
		_: return "Butt"


func _apply_swatch_color(c: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = c
	style.corner_radius_top_left = 3
	style.corner_radius_top_right = 3
	style.corner_radius_bottom_left = 3
	style.corner_radius_bottom_right = 3
	_swatch.add_theme_stylebox_override(&"normal", style)
	_swatch.add_theme_stylebox_override(&"hover", style)
	_swatch.add_theme_stylebox_override(&"pressed", style)


# --- Seeding (no signal emitted) ---------------------------------------------------------------

## Seeds the width spinbox without emitting width_previewed/width_committed.
func set_width(w: float) -> void:
	_width_spin.set_block_signals(true)
	_width_spin.value = w
	_width_spin.set_block_signals(false)


func width() -> float:
	return _width_spin.value


## Seeds which align button reads as active without emitting align_picked. -1 (or any value with
## no matching button) leaves every button up -- the honest reading of a mixed selection.
func set_align(align: int) -> void:
	for a in _align_buttons:
		(_align_buttons[a] as Button).set_pressed_no_signal(a == align)
		(_align_buttons[a].get_child(0) as Control).queue_redraw()


## The pressed align, or -1 when none is (mixed selection).
func align() -> int:
	for a in _align_buttons:
		if (_align_buttons[a] as Button).button_pressed:
			return a
	return -1


func set_join(join: int) -> void:
	for j in _join_buttons:
		(_join_buttons[j] as Button).set_pressed_no_signal(j == join)
		(_join_buttons[j].get_child(0) as Control).queue_redraw()


func join() -> int:
	for j in _join_buttons:
		if (_join_buttons[j] as Button).button_pressed:
			return j
	return -1


func set_cap(cap: int) -> void:
	for c in _cap_buttons:
		(_cap_buttons[c] as Button).set_pressed_no_signal(c == cap)
		(_cap_buttons[c].get_child(0) as Control).queue_redraw()


func cap() -> int:
	for c in _cap_buttons:
		if (_cap_buttons[c] as Button).button_pressed:
			return c
	return -1


## Greys out the whole ALIGN row -- disabled while the current targets are lines (an open path has
## no alignment concept, see this file's own class doc). Enabled/disabled independently of CAP.
func set_align_enabled(on: bool) -> void:
	for a in _align_buttons:
		(_align_buttons[a] as Button).disabled = not on
		(_align_buttons[a].get_child(0) as Control).queue_redraw()


## Greys out the whole CAP row -- disabled while the current targets are faces (a closed stroke
## never has caps). Enabled/disabled independently of ALIGN.
func set_cap_enabled(on: bool) -> void:
	for c in _cap_buttons:
		(_cap_buttons[c] as Button).disabled = not on
		(_cap_buttons[c].get_child(0) as Control).queue_redraw()


func set_color(c: Color) -> void:
	_apply_swatch_color(c)


## Greys out Remove Outline -- shell calls this on every selection/model change, enabled only while
## at least one face in the current selection has a stroke.
func set_remove_enabled(on: bool) -> void:
	_remove_btn.disabled = not on


## Greys out Add Outline -- enabled only while at least one eligible selected face has no stroke yet.
func set_add_enabled(on: bool) -> void:
	_add_btn.disabled = not on


## Pushes the four Border buttons' enabled state (each from its own TopologyOps.border_*_targets
## predicate -- non-empty = enabled) and the Hide button's label: "Show Border" once every hideable
## Border is already hidden, so the click means (and emits) the opposite.
func set_border_state(can_add: bool, can_remove: bool, can_reset: bool, can_hide: bool, hide_is_show: bool) -> void:
	_border_add_btn.disabled = not can_add
	_border_remove_btn.disabled = not can_remove
	_border_reset_btn.disabled = not can_reset
	_border_hide_btn.disabled = not can_hide
	_border_hide_is_show = hide_is_show
	_border_hide_btn.text = "Show Border" if hide_is_show else "Hide Border"


# --- Test seams ----------------------------------------------------------------------------------

func width_spinbox() -> SpinBox:
	return _width_spin


func align_button(align: int) -> Button:
	return _align_buttons.get(align, null)


func join_button(join: int) -> Button:
	return _join_buttons.get(join, null)


func cap_button(cap: int) -> Button:
	return _cap_buttons.get(cap, null)


func swatch_button() -> Button:
	return _swatch


func add_button() -> Button:
	return _add_btn


func remove_button() -> Button:
	return _remove_btn


func close_button() -> Button:
	return _close_btn


func border_add_button() -> Button:
	return _border_add_btn


func border_remove_button() -> Button:
	return _border_remove_btn


func border_reset_button() -> Button:
	return _border_reset_btn


func border_hide_button() -> Button:
	return _border_hide_btn


## Draw-only child of each align/join radio button: paints the option's icon, tinted by its
## parent's pressed/disabled state -- same inner-class idiom as CurveKindPanel's own `_Icon`.
class _Icon extends Control:
	## CAP_* appended at the end, never inserted -- the ToolButton.Glyph rule applied to this
	## panel's own icon enum too (an inserted value would silently relabel every icon after it).
	enum Kind { ALIGN_INSIDE, ALIGN_CENTER, ALIGN_OUTSIDE, JOIN_MITER, JOIN_ROUND, JOIN_BEVEL, CAP_BUTT, CAP_ROUND, CAP_SQUARE }

	var kind: int = Kind.ALIGN_CENTER

	func _draw() -> void:
		var parent := get_parent() as Button
		var col := ThemeProvider.COLOR_TEXT
		if parent != null:
			if parent.disabled:
				col = Color(col, col.a * 0.4)
			elif parent.button_pressed:
				col = ThemeProvider.COLOR_TEXT_BRIGHT
		var c := size * 0.5
		match kind:
			Kind.ALIGN_INSIDE, Kind.ALIGN_CENTER, Kind.ALIGN_OUTSIDE:
				_draw_align(c, col)
			Kind.JOIN_MITER, Kind.JOIN_ROUND, Kind.JOIN_BEVEL:
				_draw_join(c, col)
			Kind.CAP_BUTT, Kind.CAP_ROUND, Kind.CAP_SQUARE:
				_draw_cap(c, col)

	## A square (the shape's own boundary, dim) with a thick band drawn at the alignment's own
	## position relative to that edge -- reads directly as "where the paint sits".
	func _draw_align(c: Vector2, col: Color) -> void:
		var half := 7.0
		var rect := Rect2(c - Vector2(half, half), Vector2(half * 2.0, half * 2.0))
		draw_rect(rect, Color(col, col.a * 0.4), false, 1.0)
		var band_w := 4.0
		var inset := 0.0
		match kind:
			Kind.ALIGN_INSIDE:
				inset = band_w * 0.5
			Kind.ALIGN_OUTSIDE:
				inset = -band_w * 0.5
			_:
				inset = 0.0
		var band := Rect2(rect.position + Vector2(inset, inset), rect.size - Vector2(inset, inset) * 2.0)
		draw_rect(band, col, false, band_w)

	## One corner of a square drawn with the join's own treatment -- sharp / rounded / cut.
	func _draw_join(c: Vector2, col: Color) -> void:
		var a := c + Vector2(-8.0, 6.0)
		var corner := c + Vector2(-8.0, -6.0)
		var b := c + Vector2(6.0, -6.0)
		match kind:
			Kind.JOIN_MITER:
				draw_polyline(PackedVector2Array([a, corner, b]), col, 2.0)
			Kind.JOIN_ROUND:
				var pts := PackedVector2Array([a])
				var n := 8
				var r := 5.0
				var center := corner + Vector2(r, r)
				for i in n + 1:
					var t := float(i) / float(n)
					var ang := PI + t * (PI * 0.5)
					pts.append(center + Vector2(cos(ang), sin(ang)) * r)
				pts.append(b)
				draw_polyline(pts, col, 2.0)
			Kind.JOIN_BEVEL:
				var cut := 4.0
				draw_polyline(PackedVector2Array([a, corner + Vector2(0.0, cut), corner + Vector2(cut, 0.0), b]), col, 2.0)

	## A short thick band (the line itself) ending at its own right edge with the cap's own
	## treatment -- flat / a half-disc / a half-width square past the endpoint -- reading directly
	## as "how far past the point does the line actually end".
	func _draw_cap(c: Vector2, col: Color) -> void:
		var half_w := 5.0
		var left := c.x - 9.0
		var right := c.x + 5.0
		var rect := Rect2(Vector2(left, c.y - half_w), Vector2(right - left, half_w * 2.0))
		draw_rect(rect, col, true)
		match kind:
			Kind.CAP_ROUND:
				draw_circle(Vector2(right, c.y), half_w, col)
			Kind.CAP_SQUARE:
				draw_rect(Rect2(Vector2(right, c.y - half_w), Vector2(half_w, half_w * 2.0)), col, true)
			_:  # BUTT -- nothing past the rect's own flat edge
				pass
