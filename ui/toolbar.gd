class_name ToolBar
extends PanelContainer
## Docked left tool column (matches the right dock's flat panel look): Add / Line (create) | Vertex /
## Edge / Face / Shape / Curve (edit modes) | Paint (recolor) / Gradient (gradient fill) | Reference —
## one active at a time, as tall glyph+label toggle buttons. Keyboard shortcuts are an app action, not
## a tool, so it's tucked into one gear "More" menu at the foot of the column rather than sitting as
## another flat peer button. Emits action_selected(btn) on click; set_active(btn) reflects a change
## made elsewhere (keyboard / auto-switch after Add) without re-emitting. Tool order refined from
## polygon_2d_plus's left island.

signal action_selected(btn: int)
signal settings_requested
signal add_options_requested(global_rect: Rect2)  ## right-click on Add -> open the shape picker
signal center_view_pressed                        ## click on Center -> recenter camera on the artwork
signal color_changed(c: Color)                    ## swatch beside Paint edited
signal half_snap_toggled(on: bool)                ## Half-cell snap button toggled

enum Btn { ADD, VERTEX, EDGE, FACE, SHAPE, CURVE, PAINT, GRADIENT_LINEAR, GRADIENT_RADIAL, PATTERN, REFERENCE, LINE, MIRROR_REGION, DUP_SCALE, DUP_SCALE_FREE }

# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	Btn.ADD: ShortcutActions.TOOL_ADD,
	Btn.VERTEX: ShortcutActions.MODE_VERTEX,
	Btn.EDGE: ShortcutActions.MODE_EDGE,
	Btn.FACE: ShortcutActions.MODE_FACE,
	Btn.SHAPE: ShortcutActions.MODE_SHAPE,
	Btn.CURVE: ShortcutActions.MODE_CURVE,
	Btn.PAINT: ShortcutActions.TOOL_PAINT,
	Btn.GRADIENT_LINEAR: ShortcutActions.TOOL_GRADIENT_LINEAR,
	Btn.GRADIENT_RADIAL: ShortcutActions.TOOL_GRADIENT_RADIAL,
	Btn.PATTERN: ShortcutActions.TOOL_PATTERN,
	Btn.REFERENCE: ShortcutActions.TOOL_REFERENCE,
	Btn.LINE: ShortcutActions.TOOL_LINE,
	Btn.MIRROR_REGION: ShortcutActions.TOOL_MIRROR_REGION,
	Btn.DUP_SCALE: ShortcutActions.TOOL_DUP_SCALE,
	Btn.DUP_SCALE_FREE: ShortcutActions.TOOL_DUP_SCALE_FREE,
}

enum MoreMenu { SHORTCUTS }

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _center_view_btn: ToolButton
var _half_snap_btn: ToolButton
var _more_menu := PopupMenu.new()
var _more_anchor_rect := Rect2()
var _swatch := ColorPickerButton.new()
var _pattern_swatch := ColorPickerButton.new()  # mirrors _swatch — same ctx.color, edited from either
var _linear_preview := TextureRect.new()
var _radial_preview := TextureRect.new()


func _ready() -> void:
	_group.allow_unpress = true
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	_add(vb, Btn.ADD, ToolButton.Glyph.ADD, "Add", PackedStringArray(["A"]), "Add (A) · cycle shape (AA) · right-click for shape picker")
	(_buttons[Btn.ADD] as ToolButton).secondary_pressed.connect(func() -> void: add_options_requested.emit((_buttons[Btn.ADD] as ToolButton).get_global_rect()))
	_add(vb, Btn.LINE, ToolButton.Glyph.LINE, "Line", PackedStringArray(["L"]), "Line (L) · click to place points, click the last point/Enter to finish, right-click undoes a point, Esc cancels")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", PackedStringArray(["1"]), "Vertex (1)")
	_add(vb, Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", PackedStringArray(["2"]), "Edge (2)")
	_add(vb, Btn.FACE, ToolButton.Glyph.FACE, "Face", PackedStringArray(["3"]), "Face (3)")
	_add(vb, Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", PackedStringArray(["4"]), "Shape (4)")
	_add(vb, Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", PackedStringArray(["5"]), "Curve (5) · cycle kind (C)")
	var half_snap := ToolButton.new()
	half_snap.setup(ToolButton.Glyph.HALF_SNAP, "½ Snap", PackedStringArray(),
		"Half-cell vertex snap · Ctrl+Wheel Up to enable, Ctrl+Wheel Down to disable · lets a vertex drag land between grid lines")
	half_snap.toggled.connect(func(on: bool) -> void: half_snap_toggled.emit(on))
	vb.add_child(half_snap)
	_half_snap_btn = half_snap
	vb.add_child(HSeparator.new())
	var paint_row := HBoxContainer.new()
	paint_row.add_theme_constant_override(&"separation", 4)
	_add(paint_row, Btn.PAINT, ToolButton.Glyph.PAINT, "Paint", PackedStringArray(["G", "GG"]), "Paint (G) · double-tap for Gradient (GG) · middle-click to recolor")
	_swatch.custom_minimum_size = Vector2(18, ToolButton.BTN_SIZE.y)
	_swatch.color = SettingsKeys.DEFAULT_PAINT_COLOR
	_swatch.edit_alpha = true
	_swatch.color_changed.connect(_on_swatch_color)
	paint_row.add_child(_swatch)
	vb.add_child(paint_row)
	var linear_row := HBoxContainer.new()
	linear_row.add_theme_constant_override(&"separation", 4)
	_add(linear_row, Btn.GRADIENT_LINEAR, ToolButton.Glyph.GRADIENT_LINEAR, "Linear", PackedStringArray(["U"]), "Gradient Linear (U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")
	_linear_preview.custom_minimum_size = Vector2(18, ToolButton.BTN_SIZE.y)
	_linear_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_linear_preview.stretch_mode = TextureRect.STRETCH_SCALE
	linear_row.add_child(_linear_preview)
	vb.add_child(linear_row)
	var radial_row := HBoxContainer.new()
	radial_row.add_theme_constant_override(&"separation", 4)
	_add(radial_row, Btn.GRADIENT_RADIAL, ToolButton.Glyph.GRADIENT_RADIAL, "Radial", PackedStringArray(["Shift+U"]), "Gradient Radial (Shift+U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")
	_radial_preview.custom_minimum_size = Vector2(18, ToolButton.BTN_SIZE.y)
	_radial_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_radial_preview.stretch_mode = TextureRect.STRETCH_SCALE
	radial_row.add_child(_radial_preview)
	vb.add_child(radial_row)
	var pattern_row := HBoxContainer.new()
	pattern_row.add_theme_constant_override(&"separation", 4)
	_add(pattern_row, Btn.PATTERN, ToolButton.Glyph.PATTERN, "Texture", PackedStringArray(["P"]), "Hand-painted texture (P) · pick a recipe in the Textures dock, then click a face to paint it tinted with the current color")
	_pattern_swatch.custom_minimum_size = Vector2(18, ToolButton.BTN_SIZE.y)
	_pattern_swatch.color = _swatch.color
	_pattern_swatch.edit_alpha = true
	_pattern_swatch.color_changed.connect(_on_swatch_color)
	pattern_row.add_child(_pattern_swatch)
	vb.add_child(pattern_row)
	vb.add_child(HSeparator.new())
	_add(vb, Btn.REFERENCE, ToolButton.Glyph.REFERENCE, "Ref", PackedStringArray(["R"]), "Reference image (R) · Ctrl+V to paste")
	vb.add_child(HSeparator.new())
	var center_view := ToolButton.new()
	center_view.setup(ToolButton.Glyph.CENTER_VIEW, "Center", PackedStringArray(),
		"Center the view on the artwork (keeps current zoom)")
	center_view.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	center_view.pressed.connect(func() -> void: center_view_pressed.emit())
	vb.add_child(center_view)
	_center_view_btn = center_view

	_add(vb, Btn.MIRROR_REGION, ToolButton.Glyph.MIRROR, "Mirror", PackedStringArray(["M"]),
		"Mirror (M) · drag to draw a region, drag corner/edge handles to resize, drag the body to move · right-click or click this button again to clear (clearing turns mirroring off; Esc won't) · only geometry fully inside the region mirrors, left half authored, right half follows")
	var dup_scale_row := HBoxContainer.new()
	dup_scale_row.add_theme_constant_override(&"separation", 4)
	_add(dup_scale_row, Btn.DUP_SCALE, ToolButton.Glyph.DUP_SCALE, "Snap", PackedStringArray(["D"]),
		"Duplicate & Scale · Snap (D) · duplicates the selection's shape around its own center, rounding each new vertex independently to the grid · scroll to shrink, scroll back past 0 to grow bigger (Alt+scroll for decimal steps), right-click toggles Uniform/Inset scaling, Enter or click the grid to commit, Esc cancels")
	_add(dup_scale_row, Btn.DUP_SCALE_FREE, ToolButton.Glyph.DUP_SCALE_FREE, "Free", PackedStringArray(["Shift+D"]),
		"Duplicate & Scale · Free (Shift+D) · same gesture as Snap, but rounds the whole shape as one unit around its center instead of each vertex independently -- keeps proportions/symmetry closer to the exact scaled shape · scroll to shrink, scroll back past 0 to grow bigger (Alt+scroll for decimal steps), right-click toggles Uniform/Inset scaling, Enter or click the grid to commit, Esc cancels")
	# Half-width, expand-fill siblings so the pair splits one row instead of stacking -- setup()
	# otherwise gives every ToolButton a hard 96px-wide minimum.
	for b in [_buttons[Btn.DUP_SCALE], _buttons[Btn.DUP_SCALE_FREE]]:
		var tb := b as ToolButton
		tb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(dup_scale_row)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)

	vb.add_child(HSeparator.new())
	var gear := ToolButton.new()
	gear.setup(ToolButton.Glyph.SETTINGS, "More", PackedStringArray(), "Keyboard shortcuts")
	gear.toggle_mode = false  # momentary action, not a tool toggle (kept out of the ButtonGroup)
	gear.pressed.connect(func() -> void: _open_more_menu(gear))
	vb.add_child(gear)
	_more_menu.add_item("Keyboard shortcuts…", MoreMenu.SHORTCUTS)
	_more_menu.id_pressed.connect(_on_more_menu_id_pressed)
	add_child(_more_menu)
	# No button starts pressed -- editor_shell's own boot sequence (_setup_tools -> deactivate_all
	# -> _refresh_tool_ui) is the single source of truth for the toolbar's initial pressed state.


func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


func clear_active() -> void:
	var pressed := _group.get_pressed_button()
	if pressed != null:
		pressed.button_pressed = false


## Morphs the Add button's glyph to the shape (ShapeTypes.Type) that's about to be dropped.
func set_add_shape_glyph(shape_type: int) -> void:
	if _buttons.has(Btn.ADD):
		(_buttons[Btn.ADD] as ToolButton).set_shape_glyph(shape_type)


## Seeds the half-snap button's pressed state without emitting (shell calls this at startup, and
## after a Ctrl+Wheel toggle, so the button stays in sync without a signal-loop re-emit).
func set_half_snap_pressed(on: bool) -> void:
	if _half_snap_btn != null:
		_half_snap_btn.set_pressed_no_signal(on)


## Seeds both swatches (Paint row + Pattern row — same ctx.color) without emitting (shell calls
## this once at startup, from Settings, and after either swatch's own edit to keep them mirrored).
func set_paint_color(c: Color) -> void:
	_swatch.color_changed.disconnect(_on_swatch_color)
	_swatch.color = c
	_swatch.color_changed.connect(_on_swatch_color)
	_pattern_swatch.color_changed.disconnect(_on_swatch_color)
	_pattern_swatch.color = c
	_pattern_swatch.color_changed.connect(_on_swatch_color)


func get_paint_color() -> Color:
	return _swatch.color


## Pops the swatch's built-in color picker (used by the GG shortcut / empty-space middle-click).
func open_color_picker() -> void:
	var popup := _swatch.get_popup()
	if popup != null:
		popup.popup_centered()


## Shows/hides a warning outline + tooltip on the swatch (e.g. the current color collides with a
## registered texture marker, so painting with it would render textured instead of flat). Empty
## text clears the warning.
func set_color_warning(text: String) -> void:
	if text == "":
		_swatch.tooltip_text = ""
		_swatch.remove_theme_stylebox_override(&"normal")
		_pattern_swatch.tooltip_text = ""
		_pattern_swatch.remove_theme_stylebox_override(&"normal")
		return
	_swatch.tooltip_text = text
	_pattern_swatch.tooltip_text = text
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = ThemeProvider.COLOR_WARNING
	style.set_border_width_all(2)
	_swatch.add_theme_stylebox_override(&"normal", style)
	_pattern_swatch.add_theme_stylebox_override(&"normal", style)


func _on_swatch_color(c: Color) -> void:
	color_changed.emit(c)


## Pushes freshly-baked gradient preview textures onto the Linear/Radial swatches. Read-only --
## no click interaction, unlike the flat-color swatch (a gradient has multiple stops, so a single
## click-to-edit gesture doesn't fit the way it does for one color).
func set_gradient_preview(linear_tex: Texture2D, radial_tex: Texture2D) -> void:
	_linear_preview.texture = linear_tex
	_radial_preview.texture = radial_tex


## Repaint each tool button's shortcut keycaps from the live bindings (after a rebind).
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		if _buttons.has(btn):
			var tb := _buttons[btn] as ToolButton
			tb.set_keys(shortcuts.display_strings(BTN_ACTION[btn]))


## Keyboard shortcuts is an app action, not a tool — collapsed into one gear-triggered menu instead
## of sitting as another flat momentary button as a peer of the tool toggles above it.
func _open_more_menu(anchor: ToolButton) -> void:
	_more_anchor_rect = anchor.get_global_rect()
	var rect := _more_anchor_rect
	_more_menu.position = Vector2i(rect.position.x + rect.size.x, rect.position.y)
	_more_menu.popup()


func _on_more_menu_id_pressed(id: int) -> void:
	match id:
		MoreMenu.SHORTCUTS:
			settings_requested.emit()


func _add(vb: Node, btn: int, glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = _group
	b.setup(glyph, label, keys, tip)
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	vb.add_child(b)
	_buttons[btn] = b
