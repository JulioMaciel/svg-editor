class_name PaintPanel
extends PanelContainer
## The "Paint" column — every tint-painting control grouped into one always-visible dock column
## (inserted right after the canvas, before Layers). Built entirely in _init() (no .tscn, no
## _ready()) — editor_shell wires this panel's slots together synchronously during boot, before the
## tree is attached, same reasoning as ColorBar/GradientPanel/ViewOptionsPanel (see CLAUDE.md's
## _ready()-timing gotcha).
##
## This panel does NOT own ColorBar/GradientPanel internals — editor_shell still constructs those
## exactly as before and simply parents them into the slots exposed here (color_slot()/
## gradient_slot()), so their existing public APIs and every _on_gradient_panel_* handler in
## editor_shell stay untouched.
##
## 2026-08-18 redesign: texture stopped being a third alternative living in this column's own
## accordion — it's an independent overlay now, painted OVER by whichever tint is applied here (see
## CLAUDE.md "Hand-painted texture fill"). Its own trigger + recipe list moved to the top of the
## Textures column (ui/texture_apply_bar.gd). With Texture gone, there's nothing left to accordion
## between Flat (no content of its own — recoloring is just "drag the picker above, then click
## this") and Gradient (the only section with real content) — so Flat is now one plain button and
## Gradient is the column's one permanently-expanded section, growing to fill the rest of the
## column's height so its own "Paint as Gradient" button lands pinned at the very bottom.
##
## Both buttons show a "(N)" suffix once more than one face is selected (set_selection_count) —
## mirrors TextureApplyBar's own "Paint as Texture" button, same rule.

signal action_selected(btn: int)  ## "Paint as Flat"/"Paint as Gradient" was clicked -- same shape as ToolBar.action_selected, reuses ToolBar.Btn values

var _color_slot := VBoxContainer.new()
var _gradient_slot := VBoxContainer.new()
var _flat_btn := Button.new()
var _gradient_btn := Button.new()


func _init() -> void:
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	_color_slot.add_theme_constant_override(&"separation", 6)
	vb.add_child(_color_slot)

	vb.add_child(HSeparator.new())

	_flat_btn.text = "Paint as Flat"
	_flat_btn.disabled = true  # shell enables once something's selected -- see set_selection_count
	_flat_btn.pressed.connect(func() -> void: action_selected.emit(ToolBar.Btn.PAINT))
	vb.add_child(_flat_btn)

	vb.add_child(HSeparator.new())

	# Gradient section -- a plain, permanently-expanded VBoxContainer (not a collapsible DockSection,
	# nothing to peek/hide anymore) that grows to consume all leftover column height, so its own
	# trailing "Paint as Gradient" button always lands pinned at the column's bottom edge regardless
	# of how tall the stop editor above it happens to be.
	var grad_section := VBoxContainer.new()
	grad_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grad_section.add_theme_constant_override(&"separation", 6)
	vb.add_child(grad_section)

	var grad_label := Label.new()
	grad_label.text = "Gradient"
	grad_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	grad_label.add_theme_font_size_override(&"font_size", 19)
	grad_section.add_child(grad_label)

	_gradient_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gradient_slot.add_theme_constant_override(&"separation", 8)
	grad_section.add_child(_gradient_slot)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grad_section.add_child(spacer)

	_gradient_btn.text = "Paint as Gradient"
	_gradient_btn.disabled = true
	_gradient_btn.pressed.connect(func() -> void: action_selected.emit(ToolBar.Btn.GRADIENT))
	grad_section.add_child(_gradient_btn)


## Where editor_shell parents the ColorBar instance.
func color_slot() -> VBoxContainer:
	return _color_slot


## Where editor_shell parents the GradientPanel instance -- always visible now (see this file's own
## header comment), no expand/collapse to control anymore.
func gradient_slot() -> VBoxContainer:
	return _gradient_slot


## Updates both buttons' enabled state (disabled with nothing selected) and label (appends "(N)"
## once more than one face is selected) — called from editor_shell on every selection change.
func set_selection_count(n: int) -> void:
	_flat_btn.disabled = n == 0
	_gradient_btn.disabled = n == 0
	_flat_btn.text = "Paint as Flat" if n <= 1 else "Paint as Flat (%d)" % n
	_gradient_btn.text = "Paint as Gradient" if n <= 1 else "Paint as Gradient (%d)" % n


## Repaint this panel's buttons' shortcut tooltips from the live bindings (after a rebind).
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	_flat_btn.tooltip_text = "Set to Flat (%s) -- sets the current selection's fill to the current color" % ", ".join(shortcuts.display_strings(ShortcutActions.TOOL_PAINT))
	_gradient_btn.tooltip_text = "Set to Gradient (%s) -- converts the current selection to a gradient, fit to each shape's own bounds" % ", ".join(shortcuts.display_strings(ShortcutActions.TOOL_GRADIENT))
