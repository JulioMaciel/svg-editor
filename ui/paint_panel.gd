class_name PaintPanel
extends PanelContainer
## The "Paint" column — every painting-related control grouped into one always-visible dock column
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
## Flat/Gradient/Texture are MOMENTARY "Set to X" actions now, not click-to-paint tool buttons —
## clicking one applies that paint kind to editor_shell's current selection (see PaintApply) and
## expands the matching accordion section below; they're deliberately NOT part of any ButtonGroup
## (there's no "currently active" one of these three to reflect anymore).
##
## Below the buttons, Flat/Gradient/Texture each get their own DockSection, coordinated into a
## 3-way accordion (only one open at a time — see _on_section_toggled/_enforce_single_open) that
## auto-expands to match whatever's selected on canvas (editor_shell._sync_paint_target_from_selection
## calls expand_section()). Opening a section by hand never itself switches tools or repaints
## anything — only a selection change or a "Set to X" click does that (see section_changed).
##
## Layout, top to bottom: color slot (ColorBar) | separator | Flat/Gradient/Texture buttons |
## separator | Flat section (hint) | Gradient section (GradientPanel, via gradient_slot()) | Texture
## section (linked-recipe readout + hint) | expand-fill spacer.

signal action_selected(btn: int)  ## Flat/Gradient/Texture clicked -- same shape as ToolBar.action_selected, reuses ToolBar.Btn values
signal section_changed(kind: int)  ## the open accordion section changed (header click OR expand_section()) -- FaceData.PaintKind value

# Which ShortcutActions id drives each button's keycaps (mirrors ToolBar.BTN_ACTION's shape).
const BTN_ACTION := {
	ToolBar.Btn.GRADIENT: ShortcutActions.TOOL_GRADIENT,
	ToolBar.Btn.PATTERN: ShortcutActions.TOOL_PATTERN,
	ToolBar.Btn.PAINT: ShortcutActions.TOOL_PAINT,
}

var _buttons: Dictionary[int, Button] = {}
var _color_slot := VBoxContainer.new()
var _gradient_slot := VBoxContainer.new()
var _sections: Dictionary[int, DockSection] = {}
var _texture_target_label: Label


func _init() -> void:
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	_color_slot.add_theme_constant_override(&"separation", 6)
	vb.add_child(_color_slot)

	vb.add_child(HSeparator.new())

	_add(vb, ToolBar.Btn.PAINT, ToolButton.Glyph.PAINT, "Flat", PackedStringArray(["G", "GG"]),
		"Set to Flat (G) · double-tap for Gradient (GG) · sets the current selection's fill/stroke to the current color")
	_add(vb, ToolBar.Btn.GRADIENT, ToolButton.Glyph.GRADIENT, "Gradient", PackedStringArray(["Ctrl+G"]),
		"Set to Gradient (Ctrl+G) · converts the current selection to a gradient, fit to each shape's own bounds · edit stops below, drag the axis handles on-canvas")
	_add(vb, ToolBar.Btn.PATTERN, ToolButton.Glyph.PATTERN, "Texture", PackedStringArray(["Alt+G"]),
		"Set to Texture (Alt+G) · pick a recipe in the Textures dock, then click this to link the current selection to it, tinted by the current color")

	vb.add_child(HSeparator.new())

	var flat_content := VBoxContainer.new()
	var flat_hint := Label.new()
	flat_hint.text = "Drag the color picker above to live-recolor the current selection's fill and stroke."
	flat_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	flat_content.add_child(flat_hint)
	_add_section(vb, FaceData.PaintKind.FLAT, "Flat", flat_content, true, "paint_flat")

	_gradient_slot.add_theme_constant_override(&"separation", 8)
	_add_section(vb, FaceData.PaintKind.GRADIENT, "Gradient", _gradient_slot, false, "paint_gradient")

	var texture_content := VBoxContainer.new()
	var texture_hint := Label.new()
	texture_hint.text = "Pick a recipe in the Textures dock, then click Texture above to link it to the current selection."
	texture_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	texture_content.add_child(texture_hint)
	_texture_target_label = Label.new()
	_texture_target_label.visible = false
	_texture_target_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	texture_content.add_child(_texture_target_label)
	_add_section(vb, FaceData.PaintKind.PATTERN, "Texture", texture_content, false, "paint_texture")

	_enforce_single_open()

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)


## Where editor_shell parents the ColorBar instance.
func color_slot() -> VBoxContainer:
	return _color_slot


## Where editor_shell parents the GradientPanel instance -- now the Gradient DockSection's own
## content, so the section's own expand/collapse controls the panel's visibility (editor_shell no
## longer needs to .show()/.hide() it directly).
func gradient_slot() -> VBoxContainer:
	return _gradient_slot


## Expands the accordion section for `kind` (a FaceData.PaintKind value), collapsing the other two
## via _on_section_toggled. Called by editor_shell on selection change (auto-sync) and after a "Set
## to X" click.
func expand_section(kind: int) -> void:
	if _sections.has(kind):
		(_sections[kind] as DockSection).set_expanded(true)


## Sets the Texture section's linked-recipe read-out. Pass "" to hide it (nothing single selected,
## or the face has no recipe linked).
func set_texture_target_label(text: String) -> void:
	if _texture_target_label == null:
		return
	_texture_target_label.text = text
	_texture_target_label.visible = not text.is_empty()


## Repaint this panel's buttons' shortcut keycaps from the live bindings (after a rebind) -- mirrors
## ToolBar.refresh_keycaps, scoped to just the 3 buttons this panel owns.
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		if _buttons.has(btn):
			(_buttons[btn] as ToolButton).set_keys(shortcuts.display_strings(BTN_ACTION[btn]))


func _add(vb: Node, btn: int, glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	var b := ToolButton.new()
	b.setup(glyph, label, keys, tip)
	b.toggle_mode = false  # momentary "Set to X" action -- no persistent pressed/active state to reflect
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	vb.add_child(b)
	_buttons[btn] = b


func _add_section(vb: Node, kind: int, title: String, content: Control, default_expanded: bool, settings_slug: String) -> void:
	var section := DockSection.new(title, content, default_expanded, false, settings_slug)
	_sections[kind] = section
	section.toggled.connect(_on_section_toggled.bind(kind))
	vb.add_child(section)


## Exactly one section is ever open. Expanding one collapses the other two (their own toggled(false)
## is a no-op here, we only react to `expanded == true`) and announces the new open kind.
func _on_section_toggled(expanded: bool, kind: int) -> void:
	if not expanded:
		return
	for other in _sections:
		if other != kind:
			(_sections[other] as DockSection).set_expanded(false)
	section_changed.emit(kind)


## Each DockSection restores ITS OWN persisted expanded state independently at construction time
## (before any of this panel's own toggled listeners are wired up to enforce exclusivity) -- a stale
## config from before this accordion existed could leave more than one expanded. One pass after all
## 3 are built: keep the first (Flat > Gradient > Texture priority) that's already expanded, collapse
## the rest; if none were, default to Flat.
func _enforce_single_open() -> void:
	var order: Array[int] = [FaceData.PaintKind.FLAT, FaceData.PaintKind.GRADIENT, FaceData.PaintKind.PATTERN]
	var opened := false
	for kind in order:
		var sec: DockSection = _sections[kind]
		if opened:
			sec.set_expanded(false)
		elif sec.is_expanded():
			opened = true
	if not opened:
		(_sections[FaceData.PaintKind.FLAT] as DockSection).set_expanded(true)
