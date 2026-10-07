class_name OutlinePanel
extends VBoxContainer
## The Outline section at the bottom of the Paint column, right after Vertex Color (see
## .claude/docs/STROKES.md), shown while the toolbar's Outline toggle is pressed. Stroke: a face's / Line's
## painted band, with Add / Remove Outline. Its own `visible` is the open/closed state; the first child is a separator, so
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
## Add Outline stamps the sticky width / colour / align / join onto every eligible selected face that has no
## stroke yet; Remove Outline clears it (the Layers menu's Add / Remove Outline act on whole shapes).
##
## Built entirely in _init() (no .tscn) -- the shell seeds this panel while it's still part of a
## detached, not-yet-in-tree subtree during boot, same reasoning as CurveKindPanel/ViewOptionsPanel.

signal width_previewed(w: float)      ## live drag/typing, in grid CELLS (the spin shows px) -- no undo step, see StrokeEditSession.preview_width
signal width_committed(w: float)      ## release / Enter / focus-out, in grid cells -- one undo step
signal align_picked(align: int)       ## FaceData.StrokeAlign -- applies + becomes the sticky default
signal join_picked(join: int)         ## FaceData.StrokeJoin -- applies + becomes the sticky default
signal cap_picked(cap: int)           ## LineData.LineCap -- applies + becomes the sticky default
signal color_swatch_pressed(at: Vector2)  ## shell opens its own ColorEditPopup near `at`
signal add_requested                  ## "Add Outline" -- stamps the sticky outline onto every selected face that has none
signal remove_requested
signal expand_requested               ## "Expand to Shapes" -- the selected Outside outlines become solid shapes behind their parents
signal scope_picked(scope: int)       ## the user flipped the Shape | Layer switch (`Scope`); the shell answers with `set_scope`
signal layer_apply_requested          ## Layer scope: "Add Border" / "Update Border" for the active layer
signal layer_settings_requested       ## Layer scope: "Settings..." -- the shell opens the Layer Border page of the bottom dock
signal layer_remove_requested         ## Layer scope: "Remove Border"
signal wrap_picked(wrap: int)         ## Layer scope: the Wrap switch (`Wrap`) -- the whole layer, or the selection as one silhouette
signal close_requested

## What the section edits: a SHAPE's own live outline (a face stroke), or -- on the LAYER scope -- the active layer's
## generated Layer Border. The shell picks the scope (from the Edit mode, or the user's flip).
enum Scope { SHAPE, LAYER }

## What the Layer scope wraps: the active layer's whole family (the Layer Border), or the current selection as ONE
## silhouette (`OutlineSilhouette`, a one-shot outline that is not remembered on any layer).
enum Wrap { LAYER, SELECTION }

const MAX_WIDTH_CELLS := 64.0  ## the width spin's cap, in grid cells whatever the asset's px_per_cell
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
var _title := Label.new()
var _scope: int = Scope.SHAPE
var _scope_buttons: Dictionary[int, Button] = {}
## The Shape scope's rows (everything the section had before the scope switch) and the Layer scope's.
var _shape_block := VBoxContainer.new()
var _layer_block := VBoxContainer.new()
var _wrap: int = Wrap.LAYER
var _wrap_buttons: Dictionary[int, Button] = {}
var _layer_name := Label.new()
var _layer_tag := Label.new()
var _layer_apply_btn: Button
var _layer_settings_btn: Button
var _layer_remove_btn: Button
var _layer_hint := Label.new()
var _close_btn: Button


func _init() -> void:
	add_theme_constant_override(&"separation", 6)
	add_child(HSeparator.new())
	_build_header()
	_shape_block.add_theme_constant_override(&"separation", 6)
	add_child(_shape_block)
	_build_stroke_label()
	_build_width_row()
	_build_align_row()
	_build_join_row()
	_build_cap_row()
	_build_color_row()
	_build_remove_row()
	_build_layer_block()
	set_scope(Scope.SHAPE)


func _build_header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_title.text = "Outline"
	_title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_title.add_theme_font_size_override(&"font_size", 19)
	row.add_child(_title)
	var group := ButtonGroup.new()
	for entry: Array in [[Scope.SHAPE, "Shape", "The outline of each selected shape (a live stroke)"],
			[Scope.LAYER, "Layer", "The active layer's generated Layer Border"]]:
		var b := Button.new()
		b.text = entry[1]
		b.tooltip_text = entry[2]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		var scope: int = entry[0]
		b.pressed.connect(func() -> void: scope_picked.emit(scope))
		_scope_buttons[scope] = b
		row.add_child(b)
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
	_shape_block.add_child(_make_sub_label("Stroke"))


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
	_shape_block.add_child(row)


func _build_align_row() -> void:
	_align_group.allow_unpress = true  # a mixed selection leaves every button up -- CurveKindPanel's own mechanism
	var row := _make_row()
	for align in _ALIGN_ORDER:
		var b := _make_radio_button(_align_group, _ALIGN_ICON[align],
			RichTooltip.title(_align_name(align)) + "\n" + _ALIGN_TIP[align])
		b.pressed.connect(func() -> void: align_picked.emit(align))
		_align_buttons[align] = b
		row.add_child(b)
	_shape_block.add_child(row)


func _build_join_row() -> void:
	_join_group.allow_unpress = true
	var row := _make_row()
	for join in _JOIN_ORDER:
		var b := _make_radio_button(_join_group, _JOIN_ICON[join],
			RichTooltip.title(_join_name(join)) + "\n" + _JOIN_TIP[join])
		b.pressed.connect(func() -> void: join_picked.emit(join))
		_join_buttons[join] = b
		row.add_child(b)
	_shape_block.add_child(row)


func _build_cap_row() -> void:
	_cap_group.allow_unpress = true
	var row := _make_row()
	for cap in _CAP_ORDER:
		var b := _make_radio_button(_cap_group, _CAP_ICON[cap],
			RichTooltip.title(_cap_name(cap)) + "\n" + _CAP_TIP[cap])
		b.pressed.connect(func() -> void: cap_picked.emit(cap))
		_cap_buttons[cap] = b
		row.add_child(b)
	_shape_block.add_child(row)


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
	_shape_block.add_child(row)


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
	_shape_block.add_child(row)
	_expand_btn = Button.new()
	_expand_btn.text = "Expand to Shapes"
	_expand_btn.tooltip_text = "Turns each selected Outside outline into an ordinary shape behind its parent"
	_expand_btn.focus_mode = Control.FOCUS_NONE
	_expand_btn.disabled = true  # shell enables it while an expandable outline is selected
	_expand_btn.clip_text = true
	_expand_btn.pressed.connect(func() -> void: expand_requested.emit())
	_shape_block.add_child(_expand_btn)


func _build_layer_block() -> void:
	_layer_block.add_theme_constant_override(&"separation", 6)
	var target := _make_row()
	_layer_name.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_layer_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layer_name.clip_text = true
	_layer_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	target.add_child(_layer_name)
	_layer_tag.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_layer_tag.modulate.a = 0.7
	target.add_child(_layer_tag)
	_layer_block.add_child(target)
	var wrap_row := _make_row()
	var wrap_label := Label.new()
	wrap_label.text = "Wrap"
	wrap_label.custom_minimum_size.x = 48.0
	wrap_row.add_child(wrap_label)
	var wrap_group := ButtonGroup.new()
	for entry: Array in [[Wrap.LAYER, "Layer", "The layer's whole art: the Layer Border, regenerated from its recipe"],
			[Wrap.SELECTION, "Selection", "The selected shapes as ONE silhouette, minted once behind them as ordinary shapes"]]:
		var b := Button.new()
		b.text = entry[1]
		b.tooltip_text = entry[2]
		b.toggle_mode = true
		b.button_group = wrap_group
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		var wrap: int = entry[0]
		b.pressed.connect(func() -> void: wrap_picked.emit(wrap))
		_wrap_buttons[wrap] = b
		wrap_row.add_child(b)
	_layer_block.add_child(wrap_row)
	set_wrap(Wrap.LAYER)
	var actions := _make_row()
	_layer_apply_btn = Button.new()
	_layer_apply_btn.text = "Add Border"
	_layer_apply_btn.focus_mode = Control.FOCUS_NONE
	_layer_apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layer_apply_btn.clip_text = true
	_layer_apply_btn.pressed.connect(func() -> void: layer_apply_requested.emit())
	actions.add_child(_layer_apply_btn)
	_layer_settings_btn = Button.new()
	_layer_settings_btn.text = "Settings…"
	_layer_settings_btn.tooltip_text = "Opens the Layer Border settings: rings, gaps, merge, smoothness, sources, exclusions"
	_layer_settings_btn.focus_mode = Control.FOCUS_NONE
	_layer_settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layer_settings_btn.clip_text = true
	_layer_settings_btn.pressed.connect(func() -> void: layer_settings_requested.emit())
	actions.add_child(_layer_settings_btn)
	_layer_block.add_child(actions)
	_layer_remove_btn = Button.new()
	_layer_remove_btn.text = "Remove Border"
	_layer_remove_btn.focus_mode = Control.FOCUS_NONE
	_layer_remove_btn.clip_text = true
	_layer_remove_btn.visible = false
	_layer_remove_btn.pressed.connect(func() -> void: layer_remove_requested.emit())
	_layer_block.add_child(_layer_remove_btn)
	_layer_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_layer_hint.custom_minimum_size.x = 1.0  # wraps to the column instead of widening it
	_layer_hint.modulate.a = 0.85
	_layer_block.add_child(_layer_hint)
	add_child(_layer_block)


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


## Shows the Shape or the Layer block and lights its switch button, without emitting `scope_picked`.
func set_scope(scope: int) -> void:
	_scope = scope
	_shape_block.visible = scope == Scope.SHAPE
	_layer_block.visible = scope == Scope.LAYER
	for s in _scope_buttons:
		(_scope_buttons[s] as Button).set_pressed_no_signal(s == scope)


func scope() -> int:
	return _scope


## The Layer block's target line: `name` ("Layer 'robe'") and a dim tag beside it (the recipe in words, "5 px", or "").
func set_layer_target(name: String, tag: String) -> void:
	_layer_name.text = name
	_layer_name.tooltip_text = name
	_layer_tag.text = tag


## The Layer block's main button: its label ("Add Border" / "Update Border"), tooltip and enabled flag.
func set_layer_apply(text: String, tip: String, enabled: bool) -> void:
	_layer_apply_btn.text = text
	_layer_apply_btn.tooltip_text = tip
	_layer_apply_btn.disabled = not enabled


## Lights the Wrap switch's `wrap` without emitting `wrap_picked`.
func set_wrap(wrap: int) -> void:
	_wrap = wrap
	for w in _wrap_buttons:
		(_wrap_buttons[w] as Button).set_pressed_no_signal(w == wrap)


func wrap() -> int:
	return _wrap


## The Selection button names how many shapes are selected ("Selection (3)") and is off with none.
func set_wrap_selection(count: int) -> void:
	var b: Button = _wrap_buttons[Wrap.SELECTION]
	b.text = "Selection (%d)" % count if count > 0 else "Selection"
	b.disabled = count <= 0


func set_layer_settings_enabled(on: bool, tip: String = "") -> void:
	_layer_settings_btn.disabled = not on
	if not tip.is_empty():
		_layer_settings_btn.tooltip_text = tip


## "Remove Border" is offered only while the layer has a border.
func set_layer_remove_visible(on: bool) -> void:
	_layer_remove_btn.visible = on


## The Layer block's line of words: what the border wraps, or why there is nothing to wrap (`warn` = a refusal).
func set_layer_hint(text: String, warn: bool = false) -> void:
	_layer_hint.text = text
	_layer_hint.visible = not text.is_empty()
	_layer_hint.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING if warn else ThemeProvider.COLOR_TEXT)


## Enables Expand to Shapes and sets its tooltip -- the reason it is off when it is (`OutlineExpand.refusal`), the
## plain description when it is on.
func set_expand_state(on: bool, tip: String) -> void:
	_expand_btn.disabled = not on
	_expand_btn.tooltip_text = tip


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
	return _scope_buttons.get(scope, null)


func wrap_button(wrap: int) -> Button:
	return _wrap_buttons.get(wrap, null)


func layer_apply_button() -> Button:
	return _layer_apply_btn


func layer_settings_button() -> Button:
	return _layer_settings_btn


func layer_remove_button() -> Button:
	return _layer_remove_btn


func layer_target_text() -> String:
	return _layer_name.text


func layer_tag_text() -> String:
	return _layer_tag.text


func layer_hint_text() -> String:
	return _layer_hint.text


func title_label() -> Label:
	return _title


func close_button() -> Button:
	return _close_btn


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
