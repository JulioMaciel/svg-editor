class_name ModeBar
extends PanelContainer
## Small floating overlay docked in the canvas's top-center: the six edit-mode buttons (Vertex / Edge /
## Face / Shape / Curve / Layer) that used to head the docked ToolBar column. Grid-kind only -- the SVG
## kind has no modes (see ToolBar's own short SVG column), so the shell hides it there.
##
## Joins the shared exclusive-tool ButtonGroup handed to _init (ToolBar.button_group(), the same
## resource PaintPanel already joins), so the whole app still has exactly one active tool with no
## cross-panel bookkeeping. Emits action_selected(btn) with a ToolBar.Btn value, wired to the shell's
## _on_toolbar. Built in _init() rather than _ready() for the same off-tree-timing reason as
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
}

var _buttons: Dictionary[int, ToolButton] = {}
var _hb: HBoxContainer


func _init(group: ButtonGroup = null) -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_hb = HBoxContainer.new()
	_hb.add_theme_constant_override(&"separation", 4)
	add_child(_hb)
	var shared := group if group != null else ButtonGroup.new()
	shared.allow_unpress = true
	var curve_tip := "Curve %s\nCycle kind: %s" % [RichTooltip.key("(5)"), RichTooltip.key("0")]
	_add(shared, ToolBar.Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", "1", "Vertex " + RichTooltip.key("(1)"))
	_add(shared, ToolBar.Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", "2", "Edge " + RichTooltip.key("(2)"))
	_add(shared, ToolBar.Btn.FACE, ToolButton.Glyph.FACE, "Face", "3", "Face " + RichTooltip.key("(3)"))
	_add(shared, ToolBar.Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", "4", "Shape " + RichTooltip.key("(4)"))
	_add(shared, ToolBar.Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", "5", curve_tip)
	_add(shared, ToolBar.Btn.LAYER, ToolButton.Glyph.LAYER, "Layer", "6", "Layer " + RichTooltip.key("(6)"))


## Anchors to the parent's top-center, `margin` px down from the top edge. Computed by hand
## (anchor_left/right pinned, offsets derived purely from the wanted size) rather than via
## `set_anchors_and_offsets_preset(..., PRESET_MODE_KEEP_SIZE, ...)` — that helper reads
## `get_parent_area_size()` to bake its offsets, and editor_shell calls this while the panel can
## still have a bogus parent size, so it silently baked a fixed, wrong position that never
## self-corrects once actually parented (the offset is a fixed pixel delta, not re-derived later).
##
## The size is `_hb`'s minimum size plus the "panel" stylebox's own minimum size (its content
## margins), NOT `get_combined_minimum_size()` on self: that under-reports by exactly the stylebox's
## margins, because a PanelContainer's cached combined-minimum-size doesn't yet reflect the
## `add_theme_stylebox_override` call from _init() at this synchronous point (the cache only
## refreshes on a later notification) — the off-tree-timing family of bug. A StyleBox's own
## `get_minimum_size()` is a pure resource calculation, immune to that caching lag. Every floating
## panel's anchor_* follows these two rules; this is where they are recorded.
func anchor_top_center(margin: float = 8.0) -> void:
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var want := _hb.get_combined_minimum_size() + panel_margin
	# Read into locals first: `size` is derived from the offsets, so it changes under us as each one
	# below is assigned (a later `size.x` would no longer be this width).
	anchor_left = 0.5
	anchor_top = 0.0
	anchor_right = 0.5
	anchor_bottom = 0.0
	offset_left = -want.x * 0.5
	offset_right = want.x * 0.5
	offset_top = margin
	offset_bottom = margin + want.y


## Lights `btn` without re-emitting (keyboard / auto-switch after Add). A Btn that isn't one of the six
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


func _add(group: ButtonGroup, btn: int, glyph: int, label: String, key: String, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = group
	b.setup(glyph, label, PackedStringArray([key]), tip)
	b.custom_minimum_size.x = BTN_WIDTH
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	_hb.add_child(b)
	_buttons[btn] = b
