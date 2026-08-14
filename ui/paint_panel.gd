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
## Flat/Gradient/Texture are real toggle buttons now (2026-08-12, reversing the previous "momentary
## action, no ButtonGroup" cut) — one small "Set" button embedded in each accordion section's own
## header row (`DockSection.add_header_control`, sitting at the right edge since the header title
## button expand-fills the row), sharing one `ButtonGroup` so exactly one is ever pressed. Pressing
## one applies that paint kind to editor_shell's current selection (see PaintApply) — same
## `action_selected`/`ToolBar.Btn` dispatch as before, wired to the button's `pressed` signal (fires
## only on a real click/activation, never on a programmatic `.button_pressed =` assignment, so
## `expand_section`'s own sync below can silently light up a button without re-triggering an apply).
##
## Each accordion section's own expand/collapse is driven in lockstep with its button's pressed
## state — `expand_section(kind)` (called both by editor_shell's selection-driven sync and by the
## apply handlers after a click) expands that section AND presses its button, which (via the shared
## `ButtonGroup`) automatically un-presses + (via `_on_section_toggled`) collapses the other two.
## Manually clicking a header's ▾/▸ TITLE (not the Set button) still only peeks — it expands/collapses
## sections the same way but does not touch button state or apply anything, matching the "casually
## opening a section to look around never side-effects the canvas" rule from CLAUDE.md's Paint column
## standing decision.
##
## No inner descriptive text inside a section's content anymore (2026-08-12) — Flat has nothing to
## show (recoloring is just "drag the picker above"), Texture shows only the linked-recipe read-out
## (`set_texture_target_label`), Gradient's content IS `gradient_slot()` (`GradientPanel`, unchanged).

signal action_selected(btn: int)  ## a Set button was actually clicked -- same shape as ToolBar.action_selected, reuses ToolBar.Btn values
signal section_changed(kind: int)  ## the open accordion section changed (header click OR expand_section()) -- FaceData.PaintKind value

# Which ShortcutActions id drives each button's keycaps (mirrors ToolBar.BTN_ACTION's shape).
const BTN_ACTION := {
	ToolBar.Btn.GRADIENT: ShortcutActions.TOOL_GRADIENT,
	ToolBar.Btn.PATTERN: ShortcutActions.TOOL_PATTERN,
	ToolBar.Btn.PAINT: ShortcutActions.TOOL_PAINT,
}
# FaceData.PaintKind -> the ToolBar.Btn/_buttons key that applies it -- expand_section uses this to
# find which button to press.
const _KIND_TO_BTN: Dictionary[int, int] = {
	FaceData.PaintKind.FLAT: ToolBar.Btn.PAINT,
	FaceData.PaintKind.GRADIENT: ToolBar.Btn.GRADIENT,
	FaceData.PaintKind.PATTERN: ToolBar.Btn.PATTERN,
}
const _HEADER_BTN_SIZE := Vector2(72, 40)  ## compact -- these live inside a header row, not the old full-size button stack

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

	var group := ButtonGroup.new()
	group.allow_unpress = true  # needed so set_selection_active(false) can leave all 3 unpressed -- an ordinary toggle group always keeps exactly one pressed

	var flat_btn := _make_button(ToolBar.Btn.PAINT, ToolButton.Glyph.PAINT, PackedStringArray(["G", "GG"]),
		"Set to Flat (G) · double-tap for Gradient (GG) · sets the current selection's fill/stroke to the current color")
	flat_btn.button_group = group
	_add_section(vb, FaceData.PaintKind.FLAT, "Flat", Control.new(), true, "paint_flat", flat_btn)

	var gradient_btn := _make_button(ToolBar.Btn.GRADIENT, ToolButton.Glyph.GRADIENT, PackedStringArray(["Ctrl+G"]),
		"Set to Gradient (Ctrl+G) · converts the current selection to a gradient, fit to each shape's own bounds · edit stops below, drag the axis handles on-canvas")
	gradient_btn.button_group = group
	_gradient_slot.add_theme_constant_override(&"separation", 8)
	_add_section(vb, FaceData.PaintKind.GRADIENT, "Gradient", _gradient_slot, false, "paint_gradient", gradient_btn)

	var texture_btn := _make_button(ToolBar.Btn.PATTERN, ToolButton.Glyph.PATTERN, PackedStringArray(["Alt+G"]),
		"Set to Texture (Alt+G) · pick a recipe in the Textures dock, then click this to link the current selection to it, tinted by the current color")
	texture_btn.button_group = group
	_texture_target_label = Label.new()
	_texture_target_label.visible = false
	_texture_target_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_add_section(vb, FaceData.PaintKind.PATTERN, "Texture", _texture_target_label, false, "paint_texture", texture_btn)

	_enforce_single_open()
	for b: Button in _buttons.values():
		b.disabled = true  # shell enables once something's selected -- see set_selection_active

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)


## Where editor_shell parents the ColorBar instance.
func color_slot() -> VBoxContainer:
	return _color_slot


## Where editor_shell parents the GradientPanel instance -- the Gradient DockSection's own content,
## so the section's own expand/collapse controls the panel's visibility.
func gradient_slot() -> VBoxContainer:
	return _gradient_slot


## Expands the accordion section for `kind` (a FaceData.PaintKind value) and presses its Set button
## (silently -- a plain property assignment, not a click, so this never re-emits action_selected) --
## the shared ButtonGroup un-presses the other two, and `_on_section_toggled` collapses their
## sections to match. Called by editor_shell on selection change (auto-sync) and after a "Set to X"
## click.
func expand_section(kind: int) -> void:
	if _sections.has(kind):
		(_sections[kind] as DockSection).set_expanded(true)
	if _KIND_TO_BTN.has(kind) and _buttons.has(_KIND_TO_BTN[kind]):
		(_buttons[_KIND_TO_BTN[kind]] as Button).button_pressed = true


## Drives the whole column's responsiveness to whether there's a selection for the 3 "Set to X"
## buttons to actually act on (any selected face or edge -- see editor_shell
## ._sync_paint_target_from_selection). `active == false` (nothing selected) disables all 3 buttons
## and collapses the whole accordion (no section left open); `active == true` just re-enables them --
## re-expanding a section is expand_section's job, called separately once the caller knows which kind
## the (now non-empty) selection actually is.
func set_selection_active(active: bool) -> void:
	for b: Button in _buttons.values():
		b.disabled = not active
	if active:
		return
	for b: Button in _buttons.values():
		b.button_pressed = false  # plain assignment (like expand_section's) -- fires toggled so the glyph redraws, but not pressed/action_selected
	for section: DockSection in _sections.values():
		section.set_expanded(false)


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


## Builds one compact toggle button (glyph + keycap badge, no text label -- the section header's own
## title already says which kind this is) -- does not parent it anywhere; callers embed it into a
## section's header row via add_header_control.
func _make_button(btn: int, glyph: int, keys: PackedStringArray, tip: String) -> ToolButton:
	var b := ToolButton.new()
	b.setup(glyph, "", keys, tip)
	b.custom_minimum_size = _HEADER_BTN_SIZE
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	_buttons[btn] = b
	return b


func _add_section(vb: Node, kind: int, title: String, content: Control, default_expanded: bool, settings_slug: String, header_btn: Button) -> void:
	var section := DockSection.new(title, content, default_expanded, false, settings_slug)
	section.add_header_control(header_btn)
	_sections[kind] = section
	section.toggled.connect(_on_section_toggled.bind(kind))
	vb.add_child(section)


## Exactly one section is ever open. Expanding one collapses the other two (their own toggled(false)
## is a no-op here, we only react to `expanded == true`) and announces the new open kind. Deliberately
## does NOT touch button pressed state -- that's expand_section's job when the trigger is an actual
## paint-kind change; a header-title peek must not silently claim a button was pressed.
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
## the rest; if none were, default to Flat. Syncs the winning section's Set button pressed too, so the
## button/section pairing starts in sync -- a plain property assignment (see expand_section), not a
## click, so this never fires action_selected at construction time.
func _enforce_single_open() -> void:
	var order: Array[int] = [FaceData.PaintKind.FLAT, FaceData.PaintKind.GRADIENT, FaceData.PaintKind.PATTERN]
	var opened := -1
	for kind in order:
		var sec: DockSection = _sections[kind]
		if opened != -1:
			sec.set_expanded(false)
		elif sec.is_expanded():
			opened = kind
	if opened == -1:
		opened = FaceData.PaintKind.FLAT
		(_sections[opened] as DockSection).set_expanded(true)
	if _KIND_TO_BTN.has(opened) and _buttons.has(_KIND_TO_BTN[opened]):
		(_buttons[_KIND_TO_BTN[opened]] as Button).button_pressed = true
