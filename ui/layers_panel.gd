class_name LayersPanel
extends VBoxContainer
## Named-layers dock: lists layers top-first as custom-drawn rows (eye + lock glyphs, active/hover
## highlight, double-click-to-rename, drag-to-reorder, hover-only per-row delete) plus a full-width
## "Add Layer" row beneath the list. Pure view — it emits intent signals and the shell mutates the
## document, then calls refresh().

signal add_requested
signal delete_requested(id: int)
signal select_requested(id: int)
signal visibility_set(id: int, visible: bool)
signal lock_set(id: int, locked: bool)
signal rename_requested(id: int, new_name: String)
signal reorder_requested(id: int, to_index: int)  # to_index is a LayerStore index (bottom-first)

var _list := VBoxContainer.new()
var _active_id := -1
var _ui_order: Array[int] = []  # top-first ids from the last refresh, cached for drop-index math


func _ready() -> void:
	add_child(ThemeProvider.make_header("Layers"))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	scroll.add_child(_list)

	var add_btn := Button.new()
	add_btn.text = "+  Add Layer"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	add_child(add_btn)


## Rebuilds the list from `doc`, highlighting `active_id`. Rows are top-first (top z at the top).
func refresh(doc: AssetDocument, active_id: int) -> void:
	_active_id = active_id
	for child in _list.get_children():
		child.queue_free()
	var order := doc.layers.order()
	order.reverse()  # show top layer first
	_ui_order = order
	for layer_id in order:
		var l := doc.layers.get_layer(layer_id)
		if l == null:
			continue
		_list.add_child(_make_row(layer_id, l, layer_id == active_id))


func _make_row(layer_id: int, l: LayerData, is_active: bool) -> _Row:
	var row := _Row.new()
	row.setup(layer_id, l.name, l.visible, l.locked, is_active)
	row.selected.connect(func() -> void: select_requested.emit(layer_id))
	row.toggled_visible.connect(func(on: bool) -> void: visibility_set.emit(layer_id, on))
	row.toggled_lock.connect(func(on: bool) -> void: lock_set.emit(layer_id, on))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(layer_id, t))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(layer_id))
	row.reorder_drop.connect(_on_row_drop)
	return row


## A row was dropped onto `target_id`: `dragged_id` moves to just before/after it in the top-first
## UI list. Converts that UI slot to a bottom-first LayerStore index (reversal of the display order).
func _on_row_drop(dragged_id: int, target_id: int, before: bool) -> void:
	var without := _ui_order.duplicate()
	without.erase(dragged_id)
	var target_idx := without.find(target_id)
	if target_idx == -1:
		return
	var insert_at := target_idx if before else target_idx + 1
	var store_index := _ui_order.size() - 1 - insert_at
	reorder_requested.emit(dragged_id, store_index)


## One layer row: draws its own eye/lock glyphs + name and handles click/double-click/drag — kept as
## an inner class so the whole row idiom (data + drawing + input) lives in one file, mirroring
## ToolButton's draw-only-glyph pattern.
class _Row extends Control:
	signal selected
	signal toggled_visible(on: bool)
	signal toggled_lock(on: bool)
	signal rename_committed(new_name: String)
	signal delete_pressed
	signal reorder_drop(dragged_id: int, target_id: int, before: bool)

	const ROW_H := 26.0
	const EYE_X := 4.0
	const EYE_W := 18.0
	const LOCK_X := 24.0
	const LOCK_W := 18.0
	const NAME_X := 48.0
	const TRASH_W := 20.0
	const TRASH_MARGIN := 4.0
	enum { DROP_NONE, DROP_BEFORE, DROP_AFTER }

	var layer_id := -1
	var _name := ""
	var _visible_on := true
	var _locked := false
	var _is_active := false
	var _hovered := false
	var _drag_marker := DROP_NONE
	var _renaming := false
	var _rename_cancelled := false
	var _edit: LineEdit


	func _init() -> void:
		custom_minimum_size = Vector2(0.0, ROW_H)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(_on_mouse_entered)
		mouse_exited.connect(_on_mouse_exited)


	func setup(id: int, l_name: String, vis: bool, locked: bool, active: bool) -> void:
		layer_id = id
		_name = l_name
		_visible_on = vis
		_locked = locked
		_is_active = active


	func _on_mouse_entered() -> void:
		_hovered = true
		queue_redraw()


	func _on_mouse_exited() -> void:
		_hovered = false
		_drag_marker = DROP_NONE
		queue_redraw()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and _drag_marker != DROP_NONE:
			_drag_marker = DROP_NONE
			queue_redraw()


	func _draw() -> void:
		if _is_active:
			var bg := ThemeProvider.COLOR_ACCENT
			draw_rect(Rect2(Vector2.ZERO, size), Color(bg.r, bg.g, bg.b, 0.16), true)
			draw_rect(Rect2(0.0, 0.0, 3.0, size.y), ThemeProvider.COLOR_ACCENT, true)
		elif _hovered:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.05), true)

		var mid_y := size.y * 0.5
		_draw_eye(Vector2(EYE_X + EYE_W * 0.5, mid_y), 7.0)
		_draw_lock(Vector2(LOCK_X + LOCK_W * 0.5, mid_y), 7.0)
		if _hovered:
			_draw_trash(Vector2(size.x - TRASH_MARGIN - TRASH_W * 0.5, mid_y), 7.0)

		if not _renaming:
			var col := ThemeProvider.COLOR_TEXT_BRIGHT if _is_active else ThemeProvider.COLOR_TEXT
			var font := get_theme_default_font()
			if font != null:
				draw_string(font, Vector2(NAME_X, mid_y + 5.0), _name,
					HORIZONTAL_ALIGNMENT_LEFT, size.x - NAME_X - TRASH_W - TRASH_MARGIN - 4.0, 13, col)

		if _drag_marker != DROP_NONE:
			var y := 0.0 if _drag_marker == DROP_BEFORE else size.y - 2.0
			draw_rect(Rect2(NAME_X - 4.0, y, size.x - NAME_X, 2.0), ThemeProvider.COLOR_ACCENT, true)


	func _draw_eye(c: Vector2, r: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if _visible_on else Color(t.r, t.g, t.b, 0.35)
		if _visible_on:
			var pts := PackedVector2Array()
			for i in 17:
				var ang := float(i) / 16.0 * TAU
				pts.append(c + Vector2(cos(ang) * r, sin(ang) * r * 0.55))
			draw_polyline(pts, col, 1.4)
			draw_circle(c, r * 0.32, col)
		else:
			draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 1.4)


	func _draw_lock(c: Vector2, r: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if _locked else Color(t.r, t.g, t.b, 0.35)
		var bw := r * 1.3
		var bh := r * 1.0
		var body := Rect2(c.x - bw * 0.5, c.y - bh * 0.1, bw, bh)
		draw_rect(body, col, false, 1.3)
		var sr := r * 0.6
		if _locked:
			draw_arc(Vector2(c.x, body.position.y), sr, PI, TAU, 12, col, 1.3)
		else:
			draw_arc(Vector2(c.x + sr * 0.45, body.position.y - sr * 0.3), sr, PI * 0.9, TAU * 0.8, 12, col, 1.3)


	func _draw_trash(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var bw := r * 1.1
		var bh := r * 1.1
		var body := Rect2(c.x - bw * 0.5, c.y - bh * 0.25, bw, bh)
		draw_rect(body, col, false, 1.2)
		draw_line(Vector2(body.position.x - 2.0, body.position.y), Vector2(body.position.x + bw + 2.0, body.position.y), col, 1.2)
		draw_line(Vector2(c.x - 2.0, body.position.y - 2.5), Vector2(c.x + 2.0, body.position.y - 2.5), col, 1.2)


	func _eye_rect() -> Rect2:
		return Rect2(EYE_X, 0.0, EYE_W, size.y)


	func _lock_rect() -> Rect2:
		return Rect2(LOCK_X, 0.0, LOCK_W, size.y)


	func _trash_rect() -> Rect2:
		return Rect2(size.x - TRASH_MARGIN - TRASH_W, 0.0, TRASH_W, size.y)


	## Grab-on-press, like the canvas tools: a press selects (and may become a drag); the eye/lock
	## hit-rects are checked first so toggling them doesn't also select/drag the row.
	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
				return
			if _eye_rect().has_point(mb.position):
				_visible_on = not _visible_on
				toggled_visible.emit(_visible_on)
				queue_redraw()
				accept_event()
				return
			if _lock_rect().has_point(mb.position):
				_locked = not _locked
				toggled_lock.emit(_locked)
				queue_redraw()
				accept_event()
				return
			if _trash_rect().has_point(mb.position):
				delete_pressed.emit()
				accept_event()
				return
			if mb.double_click:
				_begin_rename()
				accept_event()
				return
			selected.emit()
			accept_event()


	func _begin_rename() -> void:
		if _renaming:
			return
		_renaming = true
		_rename_cancelled = false
		if _edit == null:
			_edit = LineEdit.new()
			_edit.text_submitted.connect(_on_rename_submitted)
			_edit.focus_exited.connect(_on_rename_blur)
			_edit.gui_input.connect(_on_rename_input)
			add_child(_edit)
		_edit.position = Vector2(NAME_X - 4.0, 1.0)
		_edit.size = Vector2(size.x - NAME_X, size.y - 2.0)
		_edit.text = _name
		_edit.visible = true
		queue_redraw()
		_edit.grab_focus()
		_edit.select_all()


	func _on_rename_input(event: InputEvent) -> void:
		if event is InputEventKey:
			var k := event as InputEventKey
			if k.pressed and k.keycode == KEY_ESCAPE:
				_rename_cancelled = true
				_edit.release_focus()


	func _on_rename_submitted(t: String) -> void:
		_end_rename(t, false)


	func _on_rename_blur() -> void:
		_end_rename(_edit.text, _rename_cancelled)


	func _end_rename(t: String, cancelled: bool) -> void:
		if not _renaming:
			return
		_renaming = false
		_edit.visible = false
		if not cancelled:
			var trimmed := t.strip_edges()
			if not trimmed.is_empty():
				_name = trimmed
				rename_committed.emit(trimmed)
		queue_redraw()


	func _get_drag_data(at_position: Vector2) -> Variant:
		if at_position.x < NAME_X or _trash_rect().has_point(at_position):
			return null  # dragging from the eye/lock/trash glyphs shouldn't start a reorder
		var preview := Label.new()
		preview.text = _name
		preview.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
		set_drag_preview(preview)
		return {"layer_row_id": layer_id}


	func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
		if not (data is Dictionary) or not (data as Dictionary).has("layer_row_id"):
			return false
		if int((data as Dictionary)["layer_row_id"]) == layer_id:
			return false
		_drag_marker = DROP_BEFORE if at_position.y < size.y * 0.5 else DROP_AFTER
		queue_redraw()
		return true


	func _drop_data(at_position: Vector2, data: Variant) -> void:
		var before := at_position.y < size.y * 0.5
		_drag_marker = DROP_NONE
		queue_redraw()
		reorder_drop.emit(int((data as Dictionary)["layer_row_id"]), layer_id, before)
