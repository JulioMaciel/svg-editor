class_name PaintPanel
extends PanelContainer
## The "Paint" column — every painting-related control grouped into one always-visible dock column
## (inserted right after the canvas, before Layers), replacing the old scattered arrangement (Paint/
## Gradient/Pattern buttons in ToolBar, a floating ColorBar, a floating GradientPanel). Built
## entirely in _init() (no .tscn, no _ready()) — editor_shell wires this panel's slots/button-group
## together synchronously during boot, before the tree is attached, same reasoning as ColorBar/
## GradientPanel/ViewOptionsPanel (see CLAUDE.md's _ready()-timing gotcha).
##
## This panel does NOT own ColorBar/GradientPanel internals — editor_shell still constructs those
## exactly as before and simply parents them into the slots exposed here (color_slot()/
## gradient_slot()), so their existing public APIs and every _on_gradient_panel_* handler in
## editor_shell stay untouched. What this panel DOES own: the Gradient/Pattern/Paint tool buttons
## (relocated from ToolBar, reusing ToolBar.Btn's own enum values so editor_shell's existing
## _on_toolbar dispatch needs no changes) and the new "Paint Selection" toggle (NOT part of the
## shared exclusive-tool ButtonGroup -- it's an independent live-sync state, not a mutually-exclusive
## tool; see editor_shell's Paint Selection arm/disarm state machine).
##
## Layout, top to bottom: color slot (ColorBar) | separator | Gradient/Pattern buttons | gradient
## slot (GradientPanel, contextually visible) | expand-fill spacer | separator | Paint Selection
## toggle | Paint button.

signal action_selected(btn: int)  ## Gradient/Pattern/Paint clicked -- same shape as ToolBar.action_selected, reuses ToolBar.Btn values
signal paint_selection_toggled(on: bool)  ## the Paint Selection toggle was clicked by hand (middle-click arms it silently instead, see set_paint_selection_armed)

# Which ShortcutActions id drives each button's keycaps (mirrors ToolBar.BTN_ACTION's shape).
const BTN_ACTION := {
	ToolBar.Btn.GRADIENT: ShortcutActions.TOOL_GRADIENT,
	ToolBar.Btn.PATTERN: ShortcutActions.TOOL_PATTERN,
	ToolBar.Btn.PAINT: ShortcutActions.TOOL_PAINT,
}

var _buttons: Dictionary[int, Button] = {}
var _paint_selection_btn: ToolButton
var _color_slot := VBoxContainer.new()
var _gradient_slot := VBoxContainer.new()


func _init() -> void:
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	_color_slot.add_theme_constant_override(&"separation", 6)
	vb.add_child(_color_slot)

	vb.add_child(HSeparator.new())

	_add(vb, ToolBar.Btn.GRADIENT, ToolButton.Glyph.GRADIENT, "Gradient", PackedStringArray(["Ctrl+G"]),
		"Gradient (Ctrl+G) · click a shape to paint/edit its gradient · drag the axis handles on-canvas, edit stops below")
	_add(vb, ToolBar.Btn.PATTERN, ToolButton.Glyph.PATTERN, "Texture", PackedStringArray(["P"]),
		"Hand-painted texture (P) · pick a recipe in the Textures dock, then click a face to paint it tinted with the current color")

	_gradient_slot.add_theme_constant_override(&"separation", 8)
	vb.add_child(_gradient_slot)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)

	vb.add_child(HSeparator.new())

	var paint_sel := ToolButton.new()
	paint_sel.setup(ToolButton.Glyph.PAINT_SELECTION, "Paint Selection", PackedStringArray(),
		"Paint Selection · while ON, every color change above live-recolors all currently selected faces (fill) and edges (stroke) · middle-click a face arms this automatically and seeds the color from it")
	paint_sel.toggled.connect(func(on: bool) -> void: paint_selection_toggled.emit(on))
	vb.add_child(paint_sel)
	_paint_selection_btn = paint_sel

	_add(vb, ToolBar.Btn.PAINT, ToolButton.Glyph.PAINT, "Paint", PackedStringArray(["G", "GG"]),
		"Paint (G) · double-tap for Gradient (GG) · cursor shows when a click would repaint the hovered target · click to paint it with the current color")


## Joins this panel's Gradient/Pattern/Paint buttons to `group` (ToolBar's own _group, via
## ToolBar.button_group()) so the whole app keeps exactly one active tool at a time. The Paint
## Selection toggle is deliberately never added to this group.
func set_button_group(group: ButtonGroup) -> void:
	for btn in _buttons:
		(_buttons[btn] as Button).button_group = group


## Where editor_shell parents the ColorBar instance.
func color_slot() -> VBoxContainer:
	return _color_slot


## Where editor_shell parents the GradientPanel instance.
func gradient_slot() -> VBoxContainer:
	return _gradient_slot


## Presses this panel's button for `btn`, if it owns one -- no-ops otherwise (ToolBar.set_active
## mirrors this the other way around; editor_shell calls both unconditionally, see _refresh_tool_ui).
func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


## Silently resyncs the Paint Selection button's pressed state (e.g. after the middle-click eyedrop
## path arms it) without re-emitting paint_selection_toggled -- same idiom as
## ToolBar.set_decimal_grid_state.
func set_paint_selection_armed(on: bool) -> void:
	if _paint_selection_btn != null:
		_paint_selection_btn.set_pressed_state(on)


## Repaint this panel's buttons' shortcut keycaps from the live bindings (after a rebind) -- mirrors
## ToolBar.refresh_keycaps, scoped to just the 3 buttons this panel owns.
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		if _buttons.has(btn):
			(_buttons[btn] as ToolButton).set_keys(shortcuts.display_strings(BTN_ACTION[btn]))


func _add(vb: Node, btn: int, glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	var b := ToolButton.new()
	b.setup(glyph, label, keys, tip)
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	vb.add_child(b)
	_buttons[btn] = b
