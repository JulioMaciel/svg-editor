class_name ModeBar
extends PanelContainer
## Flat strip docked on top of the canvas: the seven edit-mode buttons (Vertex / Edge / Face / Shape /
## Curve / Layer / Outline) that used to head the docked ToolBar column, then floated over the canvas. It sits in
## the canvas column above the canvas host (ShellLayout.build_draw_view), so it covers no art and needs
## no anchoring. Grid-kind only -- the SVG kind has no modes (see ToolBar's own short SVG column), so the
## shell hides it there. Outline (key 0, user request 2026-10-07) is a SELECT-ONLY mode whose page is the Outline dock page --
## .claude/docs/OUTLINE.md.
##
## Joins the shared exclusive-tool ButtonGroup handed to _init (ToolBar.button_group(), the same
## resource PaintPanel already joins), so the whole app still has exactly one active tool with no
## cross-panel bookkeeping. Emits action_selected(btn) with a ToolBar.Btn value, wired to the shell's
## ShellToolRouter.on_toolbar. Built in _init() rather than _ready() for the same off-tree-timing reason as
## the other panels built in _init() (e.g. ViewOptionsPanel).

signal action_selected(btn: int)

const BTN_WIDTH := 72.0
# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	ToolBar.Btn.VERTEX: ShortcutActions.MODE_VERTEX,
	ToolBar.Btn.EDGE: ShortcutActions.MODE_EDGE,
	ToolBar.Btn.FACE: ShortcutActions.MODE_FACE,
	ToolBar.Btn.SHAPE: ShortcutActions.MODE_SHAPE,
	ToolBar.Btn.CURVE: ShortcutActions.MODE_CURVE,
	ToolBar.Btn.LAYER: ShortcutActions.MODE_LAYER,
	ToolBar.Btn.OUTLINE: ShortcutActions.MODE_OUTLINE,
}

var _buttons: Dictionary[int, ToolButton] = {}
var _hb: HBoxContainer


func _init(group: ButtonGroup = null) -> void:
	_hb = HBoxContainer.new()
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER  # the tiles sit centred in the strip
	add_child(_hb)
	var shared := group if group != null else ButtonGroup.new()
	shared.allow_unpress = true
	var curve_tip := "Curve\nCycle kind: %s\nRight-click: straighten an edge, or drop an extra handle" % RichTooltip.key("Shift+0")
	_add(shared, ToolBar.Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", "1", "Vertex\nRight-click a point: dissolve it")
	_add(shared, ToolBar.Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", "2", "Edge\nRight-click an edge: insert a vertex there")
	_add(shared, ToolBar.Btn.FACE, ToolButton.Glyph.FACE, "Face", "3", "Face\nRight-click: arrange menu (order, move to layer)")
	_add(shared, ToolBar.Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", "4", "Shape\nRight-click: arrange menu (order, move to layer)")
	_add(shared, ToolBar.Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", "5", curve_tip)
	_add(shared, ToolBar.Btn.LAYER, ToolButton.Glyph.LAYER, "Layer", "6", "Layer\nRight-click: the layer menu")
	_add(shared, ToolBar.Btn.OUTLINE, ToolButton.Glyph.OUTLINE, "Outline", "0", RichTooltip.title("Outline")
		+ "\nSelect shapes (or, on the page's Layer switch, layers) to set and edit their outline -- nothing moves in this mode"
		+ "\nMiddle-click: the shape's layer; again, its parent layer"
		+ "\nShape: a live band along a shape's own boundary, width in pixels\nLayer: the layer's generated outline, or the selection as one silhouette")


## Lights `btn` without re-emitting (keyboard / auto-switch after Add). A Btn that isn't one of the seven
## modes is ignored -- ToolBar.set_active handles the rest, and the shared group unpresses this bar's
## own button whenever another tool's button takes over.
func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		_buttons[btn].set_keys(shortcuts.display_strings(BTN_ACTION[btn]))


## Test seam: the ToolButton for one of the six modes.
func button_for(btn: int) -> ToolButton:
	return _buttons[btn]


## Test seam: the row the tiles live in (centred in the strip).
func button_row() -> HBoxContainer:
	return _hb


func _add(group: ButtonGroup, btn: int, glyph: int, label: String, key: String, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = group
	b.setup(glyph, label, PackedStringArray([key]), tip)
	b.custom_minimum_size.x = BTN_WIDTH
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	_hb.add_child(b)
	_buttons[btn] = b
