class_name ShapeOutlinePanel
extends ContextPage
## The Shape face of the Outline page of the bottom ContextDock (.claude/docs/OUTLINE.md): a face's / Line's live outline
## (a painted band along its own boundary -- the "outline" of .claude/docs/SHAPE_OUTLINES.md), with Add / Remove Outline and
## Expand to Shapes. The Layer face is `LayerOutlinePanel`; both carry the same title and Shape | Layer switch
## (`OutlineScopeSwitch`), and the shell shows one of them. Its own `visible` is the open/closed state, which the dock
## follows. It is a page like the others: opening Filter / Subtract / Simplify / Fit / Grow closes it and vice versa.
##
## One click on Width/Align/Join/Color does two things at once (see
## editor_shell._on_outline_align_picked and friends): it applies to every eligible face in the
## current Face/Shape-mode selection, AND it becomes the sticky default (ctx.outline_default_*) a
## fresh outline starts as. With nothing selected the panel is purely that default-picker -- the
## same "one click, two jobs" idiom CurveKindPanel already established for curve kind.
##
## Align/Join/Cap are icon-only radio rows (ButtonGroup.allow_unpress = true, CurveKindPanel's own
## mechanism) so a mixed selection can honestly show "no single answer" with every button up.
## Width/Color show the first selected face's own value (RecolorSession.seed_color's precedent --
## this codebase has no separate "mixed" indicator for those, so neither does this panel).
##
## The CAP row is the Line half of this panel (.claude/docs/LINES.md): a Line's outline has no
## alignment (an open path has no interior, so it's always CENTER) but DOES have caps, which a
## face's closed outline never needs. The shell disables the whole ALIGN row while the current
## targets are lines and the whole CAP row while they're faces -- a mixed face+line selection
## disables both, still applying width/colour/join to everything (see set_align_enabled/
## set_cap_enabled). Width/Color/Join stay shared, since both kinds use them identically.
##
## Add Outline stamps the sticky width / colour / align / join onto every eligible selected face that has no
## outline yet; Remove Outline clears it (the Layers menu's Add / Remove Outline act on whole shapes). The readout says
## what the selection is and why Expand to Shapes is off when it is.
##
## Fixed height like every page, and the SAME height as the Layer face (TALL_BODY_H): flipping scope -- or the Edit
## mode, which flips it -- never resizes the canvas.
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it's still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as CurveKindPanel/ViewOptionsPanel.

signal width_previewed(w: float)      ## live drag/typing, in grid CELLS (the spin shows px) -- no undo step, see OutlineEditSession.preview_width
signal width_committed(w: float)      ## release / Enter / focus-out, in grid cells -- one undo step
signal align_picked(align: int)       ## FaceData.OutlineAlign -- applies + becomes the sticky default
signal join_picked(join: int)         ## FaceData.OutlineJoin -- applies + becomes the sticky default
signal cap_picked(cap: int)           ## LineData.LineCap -- applies + becomes the sticky default
signal color_swatch_pressed(at: Vector2)  ## shell opens its own ColorEditPopup near `at`
signal add_requested                  ## "Add Outline" -- stamps the sticky outline onto every selected face that has none
signal remove_requested
signal expand_requested               ## "Expand to Shapes" -- the selected Outside outlines become solid shapes behind their parents
signal scope_picked(scope: int)       ## the user flipped the Shape | Layer switch (`OutlineScopeSwitch.Scope`); the shell shows the other face

const MAX_WIDTH_CELLS := 64.0  ## the width spin's cap, in grid cells whatever the asset's px_per_cell
const READOUT_W_NARROW := 160.0
const _BTN_H := 26.0
const _ALIGN_ORDER: Array[int] = [FaceData.OutlineAlign.INSIDE, FaceData.OutlineAlign.CENTER, FaceData.OutlineAlign.OUTSIDE]
const _JOIN_ORDER: Array[int] = [FaceData.OutlineJoin.MITER, FaceData.OutlineJoin.ROUND, FaceData.OutlineJoin.BEVEL]
const _CAP_ORDER: Array[int] = [LineData.LineCap.BUTT, LineData.LineCap.ROUND, LineData.LineCap.SQUARE]
const _ALIGN_ICON := {
	FaceData.OutlineAlign.INSIDE: _Icon.Kind.ALIGN_INSIDE,
	FaceData.OutlineAlign.CENTER: _Icon.Kind.ALIGN_CENTER,
	FaceData.OutlineAlign.OUTSIDE: _Icon.Kind.ALIGN_OUTSIDE,
}
const _JOIN_ICON := {
	FaceData.OutlineJoin.MITER: _Icon.Kind.JOIN_MITER,
	FaceData.OutlineJoin.ROUND: _Icon.Kind.JOIN_ROUND,
	FaceData.OutlineJoin.BEVEL: _Icon.Kind.JOIN_BEVEL,
}
const _CAP_ICON := {
	LineData.LineCap.BUTT: _Icon.Kind.CAP_BUTT,
	LineData.LineCap.ROUND: _Icon.Kind.CAP_ROUND,
	LineData.LineCap.SQUARE: _Icon.Kind.CAP_SQUARE,
}
const _ALIGN_TIP := {
	FaceData.OutlineAlign.INSIDE: "Inside -- the band stays within the shape's own boundary",
	FaceData.OutlineAlign.CENTER: "Center -- the band straddles the boundary, half in, half out",
	FaceData.OutlineAlign.OUTSIDE: "Outside -- the band grows out past the boundary",
}
const _JOIN_TIP := {
	FaceData.OutlineJoin.MITER: "Miter -- sharp corners",
	FaceData.OutlineJoin.ROUND: "Round -- rounded corners",
	FaceData.OutlineJoin.BEVEL: "Bevel -- corners cut flat",
}
const _CAP_TIP := {
	LineData.LineCap.BUTT: "Butt -- ends exactly at the endpoint",
	LineData.LineCap.ROUND: "Round -- a half-disc past the endpoint",
	LineData.LineCap.SQUARE: "Square -- a half-width square past the endpoint",
}

var _width_spin := SpinBox.new()  ## shows export PIXELS; a face's width is stored in cells (see set_px_per_cell)
var _px_per_cell: float = 1.0
var _align_group := ButtonGroup.new()
var _join_group := ButtonGroup.new()
var _cap_group := ButtonGroup.new()
var _align_buttons: Dictionary[int, Button] = {}
var _join_buttons: Dictionary[int, Button] = {}
var _cap_buttons: Dictionary[int, Button] = {}
var _swatch := Button.new()
var _add_btn: Button
var _remove_btn: Button
var _expand_btn: Button
var _switch: OutlineScopeSwitch
var _report: Label
var _editable := true  ## false: the selection carries no outline yet -- every parameter field reads (greyed), none edits
var _align_ok := true  ## the current targets can take an alignment (none are Lines)
var _cap_ok := true  ## ... a cap (none are faces)


func _init() -> void:
	super()
	set_title("Outline")
	set_body_height(TALL_BODY_H)
	set_readout_width(READOUT_W_NARROW)
	_switch = OutlineScopeSwitch.new(OutlineScopeSwitch.Scope.SHAPE)
	_switch.scope_picked.connect(func(scope: int) -> void: scope_picked.emit(scope))
	add_title_control(_switch)
	add_section("", _build_look_column(), 190.0)
	add_section("Align", _build_align_row(), 112.0)
	add_section("Join", _build_join_row(), 112.0)
	add_section("Cap (Lines)", _build_cap_row(), 112.0)
	_report = _readout_label()
	_build_actions()


# --- Building --------------------------------------------------------------------------------------

## Width (px) over the colour swatch -- the two sticky "look" controls.
func _build_look_column() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 6)
	col.add_child(_build_width_row())
	col.add_child(_build_color_row())
	return col


func _build_width_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var label := Label.new()
	label.text = "Width"
	label.custom_minimum_size.x = 48.0
	row.add_child(label)
	_width_spin.min_value = 0.0
	_width_spin.max_value = MAX_WIDTH_CELLS * _px_per_cell
	_width_spin.step = 0.01  # fine enough that seeding a stored width never snaps it
	_width_spin.custom_arrow_step = 0.25
	_width_spin.suffix = " px"
	_width_spin.value = 1.0
	_width_spin.custom_minimum_size = Vector2(72.0, 0.0)
	_width_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_width_spin.tooltip_text = "Outline width, in export pixels"
	_width_spin.value_changed.connect(func(v: float) -> void: width_previewed.emit(v / _px_per_cell))
	# SpinBox has no dedicated "drag ended"/"commit" signal (unlike ColorPicker's debounce or
	# ReferencePanel's own drag_started/drag_ended pair) -- a button release, Enter, or clicking
	# away are the three ways a spinbox edit actually finishes, so all three commit.
	_width_spin.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
			width_committed.emit(width()))
	var line_edit := _width_spin.get_line_edit()
	line_edit.text_submitted.connect(func(_t: String) -> void: width_committed.emit(width()))
	line_edit.focus_exited.connect(func() -> void: width_committed.emit(width()))
	row.add_child(_width_spin)
	return row


func _build_align_row() -> HBoxContainer:
	_align_group.allow_unpress = true  # a mixed selection leaves every button up -- CurveKindPanel's own mechanism
	var row := _make_row()
	for align in _ALIGN_ORDER:
		var b := _make_radio_button(_align_group, _ALIGN_ICON[align],
			RichTooltip.title(_align_name(align)) + "\n" + _ALIGN_TIP[align])
		b.pressed.connect(func() -> void: align_picked.emit(align))
		_align_buttons[align] = b
		row.add_child(b)
	return row


func _build_join_row() -> HBoxContainer:
	_join_group.allow_unpress = true
	var row := _make_row()
	for join in _JOIN_ORDER:
		var b := _make_radio_button(_join_group, _JOIN_ICON[join],
			RichTooltip.title(_join_name(join)) + "\n" + _JOIN_TIP[join])
		b.pressed.connect(func() -> void: join_picked.emit(join))
		_join_buttons[join] = b
		row.add_child(b)
	return row


func _build_cap_row() -> HBoxContainer:
	_cap_group.allow_unpress = true
	var row := _make_row()
	for cap in _CAP_ORDER:
		var b := _make_radio_button(_cap_group, _CAP_ICON[cap],
			RichTooltip.title(_cap_name(cap)) + "\n" + _CAP_TIP[cap])
		b.pressed.connect(func() -> void: cap_picked.emit(cap))
		_cap_buttons[cap] = b
		row.add_child(b)
	return row


func _build_color_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	var label := Label.new()
	label.text = "Color"
	label.custom_minimum_size.x = 48.0
	row.add_child(label)
	_swatch.custom_minimum_size = Vector2(0.0, 22.0)
	_swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_swatch.focus_mode = Control.FOCUS_NONE
	_swatch.tooltip_text = "Outline color"
	_apply_swatch_color(Color.BLACK)
	_swatch.pressed.connect(func() -> void: color_swatch_pressed.emit(_swatch.get_global_rect().position))
	row.add_child(_swatch)
	return row


## Expand (top), Remove, then Add at the bottom -- the primary hugs the bottom-right like every page's main button.
func _build_actions() -> void:
	_expand_btn = _small_button("Expand to Shapes", "Turns each selected Outside outline into an ordinary shape behind its parent")
	_expand_btn.disabled = true  # shell enables it while an expandable outline is selected
	_expand_btn.clip_text = true
	_expand_btn.pressed.connect(func() -> void: expand_requested.emit())
	_add_action(_expand_btn)
	_remove_btn = _small_button("Remove Outline", "Takes the outline off each selected shape")
	_remove_btn.disabled = true  # shell enables it once something in the selection has an outline
	_remove_btn.clip_text = true
	_remove_btn.pressed.connect(func() -> void: remove_requested.emit())
	_add_action(_remove_btn)
	_add_btn = _small_button("Add Outline", "Gives each selected shape an outline in the width, alignment, join and colour set here")
	_add_btn.disabled = true  # shell enables it while some selected face has no outline yet
	_add_btn.clip_text = true
	_add_btn.pressed.connect(func() -> void: add_requested.emit())
	_add_action(_add_btn)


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
		FaceData.OutlineAlign.INSIDE: return "Inside"
		FaceData.OutlineAlign.OUTSIDE: return "Outside"
		_: return "Center"


static func _join_name(join: int) -> String:
	match join:
		FaceData.OutlineJoin.ROUND: return "Round"
		FaceData.OutlineJoin.BEVEL: return "Bevel"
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

## Seeds the width spinbox from a width in grid CELLS (shown as px) without emitting
## width_previewed/width_committed.
func set_width(cells: float) -> void:
	_width_spin.set_value_no_signal(cells * _px_per_cell)


## The width in grid cells (what width_previewed/width_committed emit).
func width() -> float:
	return _width_spin.value / _px_per_cell


## Tells the panel how many export pixels one grid cell is for the open document: the spin shows pixels, so it
## rescales (keeping the same width in cells) and its range follows -- 64 cells is the cap whatever the asset. No
## signal is emitted.
func set_px_per_cell(ppc: float) -> void:
	var cells := width()
	_px_per_cell = maxf(ppc, 0.001)
	_width_spin.max_value = MAX_WIDTH_CELLS * _px_per_cell
	set_width(cells)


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
	_align_ok = on
	_apply_enabled()


## Greys out the whole CAP row -- disabled while the current targets are faces (a closed outline
## never has caps). Enabled/disabled independently of ALIGN.
func set_cap_enabled(on: bool) -> void:
	_cap_ok = on
	_apply_enabled()


## The parameter fields (width, colour, align, join, cap) edit only while the selection has an outline to edit (Outline mode,
## user request 2026-10-07): with none -- nothing selected, or shapes without an outline -- they are read-only, showing the
## sticky look a fresh outline would start as. Add Outline is the one way to start an outline.
func set_editable(on: bool) -> void:
	_editable = on
	_apply_enabled()


func is_editable() -> bool:
	return _editable


func _apply_enabled() -> void:
	_width_spin.editable = _editable
	_swatch.disabled = not _editable
	for j in _join_buttons:
		(_join_buttons[j] as Button).disabled = not _editable
		(_join_buttons[j].get_child(0) as Control).queue_redraw()
	for a in _align_buttons:
		(_align_buttons[a] as Button).disabled = not (_editable and _align_ok)
		(_align_buttons[a].get_child(0) as Control).queue_redraw()
	for c in _cap_buttons:
		(_cap_buttons[c] as Button).disabled = not (_editable and _cap_ok)
		(_cap_buttons[c].get_child(0) as Control).queue_redraw()


func set_color(c: Color) -> void:
	_apply_swatch_color(c)


## Greys out Remove Outline -- shell calls this on every selection/model change, enabled only while
## at least one face in the current selection has an outline.
func set_remove_enabled(on: bool) -> void:
	_remove_btn.disabled = not on


## Greys out Add Outline -- enabled only while at least one eligible selected face has no outline yet.
func set_add_enabled(on: bool) -> void:
	_add_btn.disabled = not on


## Enables Expand to Shapes and sets its tooltip -- the reason it is off when it is (`OutlineExpand.refusal`), the
## plain description when it is on.
func set_expand_state(on: bool, tip: String) -> void:
	_expand_btn.disabled = not on
	_expand_btn.tooltip_text = tip


## The readout: what the selection is, and (in warning colour) why Expand to Shapes is off. Empty clears it.
func set_report(text: String, warn: bool = false) -> void:
	_report.text = text
	_report.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING if warn else ThemeProvider.COLOR_TEXT)
	_report.visible = not text.is_empty()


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


func expand_button() -> Button:
	return _expand_btn


func scope_button(scope: int) -> Button:
	return _switch.scope_button(scope)


func scope_switch() -> OutlineScopeSwitch:
	return _switch


func report_text() -> String:
	return _report.text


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
