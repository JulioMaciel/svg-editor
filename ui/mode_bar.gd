class_name ModeBar
extends PanelContainer
## Flat strip docked on top of the canvas: the six edit-mode buttons (Vertex / Edge / Face / Shape /
## Curve / Layer) that used to head the docked ToolBar column, then floated over the canvas, and the Layer
## Border toggle behind a rule (a persistent op-page opener, not a mode). It sits in
## the canvas column above the canvas host (editor_shell._build_draw_view), so it covers no art and needs
## no anchoring. Grid-kind only -- the SVG kind has no modes (see ToolBar's own short SVG column), so the
## shell hides it there.
##
## Joins the shared exclusive-tool ButtonGroup handed to _init (ToolBar.button_group(), the same
## resource PaintPanel already joins), so the whole app still has exactly one active tool with no
## cross-panel bookkeeping. Emits action_selected(btn) with a ToolBar.Btn value, wired to the shell's
## _on_toolbar. Built in _init() rather than _ready() for the same off-tree-timing reason as
## the other panels built in _init() (e.g. ViewOptionsPanel).

signal action_selected(btn: int)
signal layer_border_toggled(on: bool, global_rect: Rect2)  ## the Layer Border button -- the shell shows/hides LayerBorderPanel for the active layer (.claude/docs/LAYER_BORDERS.md)

const BTN_WIDTH := 72.0
# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	ToolBar.Btn.VERTEX: ShortcutActions.MODE_VERTEX,
	ToolBar.Btn.EDGE: ShortcutActions.MODE_EDGE,
	ToolBar.Btn.FACE: ShortcutActions.MODE_FACE,
	ToolBar.Btn.SHAPE: ShortcutActions.MODE_SHAPE,
	ToolBar.Btn.CURVE: ShortcutActions.MODE_CURVE,
	ToolBar.Btn.LAYER: ShortcutActions.MODE_LAYER,
}

var _buttons: Dictionary[int, ToolButton] = {}
var _hb: HBoxContainer
var _layer_border_btn: ToolButton


func _init(group: ButtonGroup = null) -> void:
	_hb = HBoxContainer.new()
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER  # the tiles sit centred in the strip
	add_child(_hb)
	var shared := group if group != null else ButtonGroup.new()
	shared.allow_unpress = true
	var curve_tip := "Curve %s\nCycle kind: %s" % [RichTooltip.key("(5)"), RichTooltip.key("Shift+0")]
	_add(shared, ToolBar.Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", "1", "Vertex " + RichTooltip.key("(1)"))
	_add(shared, ToolBar.Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", "2", "Edge " + RichTooltip.key("(2)"))
	_add(shared, ToolBar.Btn.FACE, ToolButton.Glyph.FACE, "Face", "3", "Face " + RichTooltip.key("(3)"))
	_add(shared, ToolBar.Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", "4", "Shape " + RichTooltip.key("(4)"))
	_add(shared, ToolBar.Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", "5", curve_tip)
	_add(shared, ToolBar.Btn.LAYER, ToolButton.Glyph.LAYER, "Layer", "6", "Layer " + RichTooltip.key("(6)"))
	_hb.add_child(VSeparator.new())
	_build_layer_border_button()


## Lights `btn` without re-emitting (keyboard / auto-switch after Add). A Btn that isn't one of the six
## modes is ignored -- ToolBar.set_active handles the rest, and the shared group unpresses this bar's
## own button whenever another tool's button takes over.
func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


## The coarse gate (a grid document and an active layer that can take a border at all): why a layer has
## nothing to wrap is the panel's to say, not a greyed button's.
func set_layer_border_enabled(enabled: bool) -> void:
	_layer_border_btn.disabled = not enabled


## Resyncs the Layer Border button's pressed state without emitting `layer_border_toggled` -- the shell calls
## this when it opens or closes the panel by any other route (row badge, menu, Esc, another op page, Apply).
func set_layer_border_pressed(on: bool) -> void:
	_layer_border_btn.set_pressed_state(on)


func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		_buttons[btn].set_keys(shortcuts.display_strings(BTN_ACTION[btn]))
	_layer_border_btn.set_keys(shortcuts.display_strings(ShortcutActions.LAYER_BORDER))


## Test seam: the ToolButton for one of the six modes.
func button_for(btn: int) -> ToolButton:
	return _buttons[btn]


## Test seam: the Layer Border toggle.
func layer_border_button() -> ToolButton:
	return _layer_border_btn


## Test seam: the row the tiles live in (centred in the strip).
func button_row() -> HBoxContainer:
	return _hb


## A PERSISTENT toggle, not a mode: built outside _add() so it never joins the exclusive tool group (pressing it
## must not unpress the active edit mode). It opens an operation page of the bottom ContextDock, so it sits at the
## strip's right end behind a rule, the full ToolButton width for its two-word label. Its key (rebindable,
## `ShortcutActions.LAYER_BORDER`) is the keycap badge `refresh_keycaps` fills, never hardcoded in the tooltip.
func _build_layer_border_button() -> void:
	var b := ToolButton.new()
	b.setup(ToolButton.Glyph.LAYER_BORDER, "Layer Border", PackedStringArray(),
		RichTooltip.req("Acts on the active layer (pick one in the Layers panel)") + "
Outlines the art of the layer and its sub-layers with a rim behind it, previewed live before Apply
Generated once, then ordinary shapes you can edit")
	b.custom_minimum_size.x = ToolButton.BTN_SIZE.x
	b.toggled.connect(func(on: bool) -> void: layer_border_toggled.emit(on, b.get_global_rect()))
	b.disabled = true  # the shell enables it once a layer that can take a border is active
	_hb.add_child(b)
	_layer_border_btn = b


func _add(group: ButtonGroup, btn: int, glyph: int, label: String, key: String, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = group
	b.setup(glyph, label, PackedStringArray([key]), tip)
	b.custom_minimum_size.x = BTN_WIDTH
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	_hb.add_child(b)
	_buttons[btn] = b
