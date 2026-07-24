class_name LightsPanel
extends VBoxContainer
## Per-document directional lights dock: lists lights as custom-drawn rows (enabled toggle + glyph,
## active/hover highlight, double-click-to-rename, hover-only per-row delete) plus one full-width
## "+ Add Light" row beneath the list. Pure view — it emits intent signals and the shell mutates the
## document, then calls refresh().

signal add_requested
signal select_requested(id: int)
signal delete_requested(id: int)
signal rename_requested(id: int, new_name: String)
signal enabled_set(id: int, on: bool)
signal edit_requested(id: int, at: Vector2)

var _list := VBoxContainer.new()
var _active_id := -1


func _ready() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	scroll.add_child(_list)

	var add_btn := Button.new()
	add_btn.text = "+  Add Light"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	add_child(add_btn)


## Rebuilds the list from `doc`, highlighting `active_id`.
func refresh(doc: AssetDocument, active_id: int) -> void:
	_active_id = active_id
	for child in _list.get_children():
		child.queue_free()
	for light in doc.lights.list():
		_list.add_child(_make_row(light, light.id == active_id))


func _make_row(l: LightData, is_active: bool) -> _Row:
	var row := _Row.new()
	row.setup(l.id, l.name, l.enabled, is_active)
	row.selected.connect(func() -> void: select_requested.emit(l.id))
	row.toggled_enabled.connect(func(on: bool) -> void: enabled_set.emit(l.id, on))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(l.id, t))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(l.id))
	row.edit_requested.connect(func(screen_pos: Vector2) -> void: edit_requested.emit(l.id, screen_pos))
	return row


## One light row: enabled toggle + glyph, layered on the shared PanelRow idiom (hover/active
## painting, hover-only trash, double-click inline rename). Right-click opens the edit popup
## directly (no context menu) — lights have no z-order/duplicate/etc. actions layers do.
class _Row extends PanelRow:
	signal selected
	signal toggled_enabled(on: bool)
	signal edit_requested(screen_pos: Vector2)

	const ENABLED_X := 4.0
	const ENABLED_W := 18.0
	const KIND_X := 24.0
	const KIND_W := 18.0
	const NAME_X := 48.0

	var light_id := -1
	var _enabled_on := true


	func setup(id: int, l_name: String, enabled: bool, active: bool) -> void:
		light_id = id
		_name = l_name
		_enabled_on = enabled
		_is_active = active


	func _name_x() -> float:
		return NAME_X


	func _draw_content(mid_y: float) -> void:
		_draw_enabled(Vector2(ENABLED_X + ENABLED_W * 0.5, mid_y), 7.0)
		_draw_kind(Vector2(KIND_X + KIND_W * 0.5, mid_y), 6.0)


	func _draw_enabled(c: Vector2, r: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if _enabled_on else Color(t.r, t.g, t.b, 0.35)
		draw_arc(c, r, 0.0, TAU, 16, col, 1.4)
		if _enabled_on:
			draw_circle(c, r * 0.4, col)


	## A small ray-burst — echoes the on-canvas gizmo glyph (ToolButton.Glyph.LIGHT / CanvasView's
	## anchor dot) so the row reads as the same thing.
	func _draw_kind(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		for i in 8:
			var ang := float(i) * (PI / 4.0)
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(c + dir * (r * 0.55), c + dir * r, col, 1.2)
		draw_arc(c, r * 0.5, 0.0, TAU, 12, col, 1.2)


	func _enabled_rect() -> Rect2:
		return Rect2(ENABLED_X, 0.0, ENABLED_W, size.y)


	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			edit_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _enabled_rect().has_point(mb.position):
			_enabled_on = not _enabled_on
			toggled_enabled.emit(_enabled_on)
			queue_redraw()
			return true
		return false


	func _on_row_pressed() -> void:
		selected.emit()
