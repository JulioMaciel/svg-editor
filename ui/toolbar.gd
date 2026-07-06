class_name ToolBar
extends PanelContainer
## Docked left tool column (matches the right dock's flat panel look), grouped into labeled clusters:
## Create (Add/Line) | Edit (Vertex/Edge/Face/Shape/Curve, nested in their own bordered box since
## they're modes of one tool, not peers) | Paint (Paint/Gradient) | Reference | Guides (Tile/Mirror)
## — one active tool button at a time, as tall glyph+label toggle buttons. Canvas size + keyboard
## shortcuts are app actions, not tools, so they're collapsed into one gear "More" menu at the foot
## of the column rather than sitting as two more flat peer buttons. Emits action_selected(btn) on
## click; set_active(btn) reflects a change made elsewhere (keyboard / auto-switch after Add) without
## re-emitting. Tool order refined from polygon_2d_plus's left island.

signal action_selected(btn: int)
signal settings_requested
signal add_options_requested(global_rect: Rect2)  ## right-click on Add -> open the shape picker
signal canvas_size_requested(global_rect: Rect2)  ## click on Canvas Size -> open the size picker
signal tile_grid_toggled(on: bool)                ## click on Tile Grid -> overlay on/off
signal tile_grid_scale_requested(global_rect: Rect2)  ## right-click on Tile Grid -> open the scale picker
signal mirror_toggled(on: bool)                   ## click on Mirror -> live symmetry mode on/off

enum Btn { ADD, VERTEX, EDGE, FACE, SHAPE, CURVE, PAINT, GRADIENT, REFERENCE, LINE }

# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	Btn.ADD: ShortcutActions.TOOL_ADD,
	Btn.VERTEX: ShortcutActions.MODE_VERTEX,
	Btn.EDGE: ShortcutActions.MODE_EDGE,
	Btn.FACE: ShortcutActions.MODE_FACE,
	Btn.SHAPE: ShortcutActions.MODE_SHAPE,
	Btn.CURVE: ShortcutActions.MODE_CURVE,
	Btn.PAINT: ShortcutActions.TOOL_PAINT,
	Btn.GRADIENT: ShortcutActions.TOOL_GRADIENT,
	Btn.REFERENCE: ShortcutActions.TOOL_REFERENCE,
	Btn.LINE: ShortcutActions.TOOL_LINE,
}

enum MoreMenu { CANVAS_SIZE, SHORTCUTS }

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _tile_grid_btn: ToolButton
var _mirror_btn: ToolButton
var _more_menu := PopupMenu.new()
var _more_anchor_rect := Rect2()


func _ready() -> void:
	_group.allow_unpress = true
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	_add_group_label(vb, "Create")
	_add(vb, Btn.ADD, ToolButton.Glyph.ADD, "Add", PackedStringArray(["A"]), "Add (A) · cycle shape (AA) · right-click for shape picker")
	(_buttons[Btn.ADD] as ToolButton).secondary_pressed.connect(func() -> void: add_options_requested.emit((_buttons[Btn.ADD] as ToolButton).get_global_rect()))
	_add(vb, Btn.LINE, ToolButton.Glyph.LINE, "Line", PackedStringArray(["L"]), "Line (L) · click to place points, click the last point/Enter to finish, right-click undoes a point, Esc cancels")
	vb.add_child(HSeparator.new())
	_add_group_label(vb, "Edit")
	var edit_cluster := PanelContainer.new()
	edit_cluster.add_theme_stylebox_override("panel", ThemeProvider.make_nested_group_style())
	var edit_vb := VBoxContainer.new()
	edit_vb.add_theme_constant_override(&"separation", 6)
	edit_cluster.add_child(edit_vb)
	vb.add_child(edit_cluster)
	_add(edit_vb, Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", PackedStringArray(["1"]), "Vertex (1)")
	_add(edit_vb, Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", PackedStringArray(["2"]), "Edge (2)")
	_add(edit_vb, Btn.FACE, ToolButton.Glyph.FACE, "Face", PackedStringArray(["3"]), "Face (3)")
	_add(edit_vb, Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", PackedStringArray(["4"]), "Shape (4)")
	_add(edit_vb, Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", PackedStringArray(["5"]), "Curve (5) · cycle kind (C)")
	vb.add_child(HSeparator.new())
	_add_group_label(vb, "Paint")
	_add(vb, Btn.PAINT, ToolButton.Glyph.PAINT, "Paint", PackedStringArray(["G", "GG"]), "Paint (G) · double-tap for Gradient (GG) · middle-click to recolor")
	_add(vb, Btn.GRADIENT, ToolButton.Glyph.GRADIENT, "Gradient", PackedStringArray(["U"]), "Gradient (U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.REFERENCE, ToolButton.Glyph.REFERENCE, "Ref", PackedStringArray(["R"]), "Reference image (R) · Ctrl+V to paste")
	vb.add_child(HSeparator.new())
	_add_group_label(vb, "Guides")
	var tile_grid := ToolButton.new()
	tile_grid.setup(ToolButton.Glyph.TILE_GRID, "Tile", PackedStringArray(),
		"Highlight game-tile boundaries on the grid (off by default) · right-click to pick tile size")
	tile_grid.toggle_mode = true  # persistent on/off overlay, unlike Size/Keys' momentary actions
	tile_grid.pressed.connect(func() -> void: tile_grid_toggled.emit(tile_grid.button_pressed))
	tile_grid.secondary_pressed.connect(func() -> void: tile_grid_scale_requested.emit(tile_grid.get_global_rect()))
	vb.add_child(tile_grid)
	_tile_grid_btn = tile_grid

	var mirror := ToolButton.new()
	mirror.setup(ToolButton.Glyph.MIRROR, "Mirror", PackedStringArray(),
		"Live Mirror mode (M) · edit the left half, the right follows; right half is read-only")
	mirror.toggle_mode = true  # persistent mode toggle, like Tile Grid -- not in the tool ButtonGroup
	mirror.pressed.connect(func() -> void: mirror_toggled.emit(mirror.button_pressed))
	vb.add_child(mirror)
	_mirror_btn = mirror

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)

	vb.add_child(HSeparator.new())
	var gear := ToolButton.new()
	gear.setup(ToolButton.Glyph.SETTINGS, "More", PackedStringArray(), "Canvas size · keyboard shortcuts")
	gear.toggle_mode = false  # momentary action, not a tool toggle (kept out of the ButtonGroup)
	gear.pressed.connect(func() -> void: _open_more_menu(gear))
	vb.add_child(gear)
	_more_menu.add_item("Change canvas size…", MoreMenu.CANVAS_SIZE)
	_more_menu.add_item("Keyboard shortcuts…", MoreMenu.SHORTCUTS)
	_more_menu.id_pressed.connect(_on_more_menu_id_pressed)
	add_child(_more_menu)

	set_active(Btn.VERTEX)


func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


func clear_active() -> void:
	var pressed := _group.get_pressed_button()
	if pressed != null:
		pressed.button_pressed = false


## Syncs the Tile Grid button's pressed look with state set elsewhere (e.g. loaded from Settings
## at boot, or after picking a scale from the popup).
func set_tile_grid_active(on: bool) -> void:
	if _tile_grid_btn != null:
		_tile_grid_btn.button_pressed = on


## Syncs the Mirror button's pressed look with state set elsewhere (M key, undo/redo, doc load).
func set_mirror_active(on: bool) -> void:
	if _mirror_btn != null:
		_mirror_btn.button_pressed = on


## Morphs the Add button's glyph to the shape (ShapeTypes.Type) that's about to be dropped.
func set_add_shape_glyph(shape_type: int) -> void:
	if _buttons.has(Btn.ADD):
		(_buttons[Btn.ADD] as ToolButton).set_shape_glyph(shape_type)


## Repaint each tool button's shortcut keycaps from the live bindings (after a rebind).
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		if _buttons.has(btn):
			var tb := _buttons[btn] as ToolButton
			tb.set_keys(shortcuts.display_strings(BTN_ACTION[btn]))
	if _mirror_btn != null:
		_mirror_btn.set_keys(shortcuts.display_strings(ShortcutActions.VIEW_MIRROR))


## Canvas size and keyboard shortcuts are app actions, not tools — collapsed into one gear-triggered
## menu (F5) instead of two flat momentary buttons sitting as peers of the tool toggles above them.
func _open_more_menu(anchor: ToolButton) -> void:
	_more_anchor_rect = anchor.get_global_rect()
	var rect := _more_anchor_rect
	_more_menu.position = Vector2i(rect.position.x + rect.size.x, rect.position.y)
	_more_menu.popup()


func _on_more_menu_id_pressed(id: int) -> void:
	match id:
		MoreMenu.CANVAS_SIZE:
			canvas_size_requested.emit(_more_anchor_rect)
		MoreMenu.SHORTCUTS:
			settings_requested.emit()


## A quiet uppercase group label above a cluster of buttons (Create/Edit/Paint/Guides) — the tool
## column used to separate these with a bare HSeparator only, so the grouping lived purely in the
## user's memory rather than the UI.
func _add_group_label(vb: VBoxContainer, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_constant_override("outline_size", 0)
	vb.add_child(lbl)


func _add(vb: VBoxContainer, btn: int, glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = _group
	b.setup(glyph, label, keys, tip)
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	vb.add_child(b)
	_buttons[btn] = b
