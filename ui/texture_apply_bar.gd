class_name TextureApplyBar
extends PanelContainer
## Sits at the top of the Textures column, above the recipe list — the "Paint as Texture" trigger
## (2026-08-18, moved out of the Paint column's old Texture accordion section entirely, see
## CLAUDE.md "Hand-painted texture fill"). Texture is a fully independent overlay now: clicking a
## recipe row below arms it (ctx.pattern_recipe, see main/texture_workspace.gd's _on_recipe_selected),
## and this button links the armed recipe to the current selection's faces (PaintApply.apply_texture)
## without touching their flat/gradient tint — whichever tint is already there paints OVER the linked
## texture. Built entirely in _init() (no .tscn), same reasoning as ColorBar/PaintPanel.

signal apply_pressed

var _apply_btn := Button.new()
var _armed_label := Label.new()  ## "Using: <recipe>" -- which recipe apply_pressed will link
var _linked_label := Label.new()  ## "Linked: <recipe>" / "No texture linked" -- the current selection's own state


func _init() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 4)
	add_child(vb)

	_apply_btn.text = "Paint as Texture"
	_apply_btn.disabled = true  # shell enables once something's selected -- see set_selection_count
	_apply_btn.pressed.connect(func() -> void: apply_pressed.emit())
	vb.add_child(_apply_btn)

	_armed_label.text = "No texture selected"
	_armed_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_armed_label.add_theme_font_size_override(&"font_size", 12)
	vb.add_child(_armed_label)

	_linked_label.text = ""
	_linked_label.visible = false
	_linked_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_linked_label.add_theme_font_size_override(&"font_size", 12)
	vb.add_child(_linked_label)

	vb.add_child(HSeparator.new())


## Updates the button's enabled state and label from how many faces are currently selected -- same
## "(N)" rule as PaintPanel's Flat/Gradient buttons.
func set_selection_count(n: int) -> void:
	_apply_btn.disabled = n == 0
	_apply_btn.text = "Paint as Texture" if n <= 1 else "Paint as Texture (%d)" % n


## Which recipe the button will link on click -- "" means none armed yet (clicking a row in the
## list below arms one).
func set_armed_recipe_label(name: String) -> void:
	_armed_label.text = "Using: %s" % name if not name.is_empty() else "No texture selected"


## The current single-face selection's own linked-recipe read-out. Pass "" to hide it (nothing
## single-selected).
func set_linked_label(text: String) -> void:
	_linked_label.text = text
	_linked_label.visible = not text.is_empty()


## Repaint this button's shortcut tooltip from the live bindings (after a rebind).
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	_apply_btn.tooltip_text = "Set to Texture (%s) -- links the armed recipe to the current selection, tinted by its own flat/gradient paint" % ", ".join(shortcuts.display_strings(ShortcutActions.TOOL_PATTERN))
