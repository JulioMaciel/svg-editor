class_name PalettePanel
extends VBoxContainer
## An entity's own named-color list (see documents/palette.gd). A row click sets the active color —
## used for new flat face paints and "apply to selection" — clicking the swatch itself opens
## ColorEditPopup for its RGBA; double-click (anywhere off the swatch) renames inline via the
## shared PanelRow idiom, unlike BordersPanel's popup-editor override, since a palette entry only
## has name+color, no width/dash/cap/join to justify a whole form. "+ Add Color" footer creates a
## fresh entry. Plain content Control, no header/collapse of its own — wrapped in a DockSection
## like every sibling panel.

signal color_selected(id: int)
signal swatch_edit_requested(id: int, at: Vector2)
signal rename_requested(id: int, new_name: String)
signal delete_requested(id: int)
signal add_requested

var _list := VBoxContainer.new()
var _active_id := -1


func _ready() -> void:
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	add_child(_list)

	var add_btn := Button.new()
	add_btn.text = "+  Add Color"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	add_child(add_btn)


## Rebuilds the list from `palette`, highlighting `active_id`.
func refresh(palette: Palette, active_id: int) -> void:
	_active_id = active_id
	for c in _list.get_children():
		c.queue_free()
	for e in palette.colors:
		_list.add_child(_make_row(e))


## Highlights `id` as the active color (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	for child in _list.get_children():
		child.set_row_active(int(child.get("color_id")) == _active_id)


func _make_row(e: Palette.ColorEntry) -> _Row:
	var row := _Row.new(e)
	row.selected.connect(func() -> void: color_selected.emit(e.id))
	row.swatch_pressed.connect(func(at: Vector2) -> void: swatch_edit_requested.emit(e.id, at))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(e.id, t))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(e.id))
	row.set_row_active(e.id == _active_id)
	return row


## One color row: a click-to-edit swatch + name on the shared PanelRow idiom (hover/active
## painting, hover-only trash, inline rename).
class _Row extends PanelRow:
	signal selected
	signal swatch_pressed(at: Vector2)

	const SWATCH_X := 8.0
	const SWATCH_R := 7.0
	const NAME_X := 28.0

	var color_id := -1
	var _swatch_color := Color.WHITE


	func _init(e: Palette.ColorEntry) -> void:
		super()
		color_id = e.id
		_name = e.name
		_swatch_color = e.color


	func _name_x() -> float:
		return NAME_X


	func set_row_active(active: bool) -> void:
		_is_active = active
		queue_redraw()


	func _draw_content(_mid_y: float) -> void:
		var c := Vector2(SWATCH_X + SWATCH_R, size.y * 0.5)
		draw_circle(c, SWATCH_R, _swatch_color)
		draw_arc(c, SWATCH_R, 0.0, TAU, 16, Color(0.0, 0.0, 0.0, 0.55), 1.2)


	func _swatch_rect() -> Rect2:
		return Rect2(SWATCH_X, 0.0, SWATCH_R * 2.0, size.y)


	## The swatch hit-rect gets first shot so clicking it always opens the color popup — including
	## a double-click there, which would otherwise trigger PanelRow's inline rename.
	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _swatch_rect().has_point(mb.position):
			swatch_pressed.emit(get_screen_position() + mb.position)
			return true
		return false


	func _on_row_pressed() -> void:
		selected.emit()
