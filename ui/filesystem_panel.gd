class_name FileSystemPanel
extends VBoxContainer
## Projects-dir browser dock: lists .svgart files and subfolders as custom-drawn rows with
## expand/collapse, active-doc highlight, hover-trash delete, double-click inline rename, and a
## right-click context menu (Open / Rename / Delete). Pure view — emits intent signals; the shell
## mutates the filesystem and calls refresh().

signal open_requested(path: String)
signal new_requested
signal refresh_requested
signal rename_requested(path: String, new_name: String)
signal delete_requested(path: String)

var _list := VBoxContainer.new()
var _popup: PopupMenu
var _expanded: Dictionary = {}  # dir path -> true (expanded)
var _active_path := ""
var _root := ""
var _ctx_row: _Row
var _ctx_path := ""

enum _MenuId { OPEN = 0, RENAME = 1, DELETE = 2 }


func _ready() -> void:
	add_child(ThemeProvider.make_header("Files"))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	scroll.add_child(_list)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 2)
	add_child(footer)

	var new_btn := Button.new()
	new_btn.text = "+  New"
	new_btn.focus_mode = Control.FOCUS_NONE
	new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_btn.pressed.connect(func() -> void: new_requested.emit())
	footer.add_child(new_btn)

	var refresh_btn := Button.new()
	refresh_btn.text = "↺"
	refresh_btn.focus_mode = Control.FOCUS_NONE
	refresh_btn.tooltip_text = "Refresh"
	refresh_btn.pressed.connect(func() -> void: refresh_requested.emit())
	footer.add_child(refresh_btn)

	_popup = PopupMenu.new()
	_popup.id_pressed.connect(_on_popup_action)
	add_child(_popup)


## Rebuilds the row list. Call after any filesystem change or active-doc switch.
func refresh(root: String, active_path: String) -> void:
	_root = root
	_active_path = active_path
	for child in _list.get_children():
		child.queue_free()
	var entries := ProjectBrowser.list_tree(root, _expanded)
	for e: Dictionary in entries:
		_list.add_child(_make_row(e))


func _make_row(e: Dictionary) -> _Row:
	var row := _Row.new()
	var path: String = e["path"]
	var is_dir: bool = e["is_dir"]
	row.setup(
		path,
		e["name"] as String,
		is_dir,
		e["depth"] as int,
		e["has_children"] as bool,
		_expanded.get(path, false),
		path == _active_path,
	)
	row.pressed.connect(_on_row_pressed.bind(row))
	row.rename_committed.connect(func(new_name: String) -> void: rename_requested.emit(path, new_name))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(path))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_context(row, screen_pos))
	return row


func _on_row_pressed(row: _Row) -> void:
	if row._is_dir:
		var path := row._path
		if _expanded.get(path, false):
			_expanded.erase(path)
		else:
			_expanded[path] = true
		refresh(_root, _active_path)
	else:
		open_requested.emit(row._path)


func _on_context(row: _Row, screen_pos: Vector2) -> void:
	_ctx_row = row
	_ctx_path = row._path
	_popup.clear()
	if not row._is_dir:
		_popup.add_item("Open", _MenuId.OPEN)
	_popup.add_item("Rename", _MenuId.RENAME)
	_popup.add_item("Delete", _MenuId.DELETE)
	_popup.position = Vector2i(screen_pos)
	_popup.popup()


func _on_popup_action(id: int) -> void:
	match id:
		_MenuId.OPEN:
			open_requested.emit(_ctx_path)
		_MenuId.RENAME:
			if _ctx_row != null and is_instance_valid(_ctx_row):
				_ctx_row.begin_rename()
		_MenuId.DELETE:
			delete_requested.emit(_ctx_path)


## One file/folder row: custom-drawn glyph + name + hover trash, double-click inline rename,
## right-click context, expand/collapse for directories.
class _Row extends Control:
	signal pressed
	signal rename_committed(new_name: String)
	signal delete_pressed
	signal context_requested(screen_pos: Vector2)

	const ROW_H := 26.0
	const INDENT := 14.0
	const GLYPH_W := 16.0
	const GLYPH_PAD := 4.0
	const TRASH_W := 20.0
	const TRASH_MARGIN := 4.0

	var _path := ""
	var _name := ""
	var _is_dir := false
	var _depth := 0
	var _has_children := false
	var _expanded := false
	var _is_active := false
	var _hovered := false
	var _renaming := false
	var _rename_cancelled := false
	var _edit: LineEdit


	func _init() -> void:
		custom_minimum_size = Vector2(0.0, ROW_H)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(func() -> void: _hovered = true; queue_redraw())
		mouse_exited.connect(func() -> void: _hovered = false; queue_redraw())


	func setup(path: String, name: String, is_dir: bool, depth: int, has_children: bool, expanded: bool, active: bool) -> void:
		_path = path
		_name = name
		_is_dir = is_dir
		_depth = depth
		_has_children = has_children
		_expanded = expanded
		_is_active = active


	func _glyph_x() -> float:
		return _depth * INDENT + GLYPH_PAD


	func _name_x() -> float:
		return _glyph_x() + GLYPH_W + GLYPH_PAD


	func _trash_rect() -> Rect2:
		return Rect2(size.x - TRASH_MARGIN - TRASH_W, 0.0, TRASH_W, size.y)


	func _draw() -> void:
		if _is_active:
			var bg := ThemeProvider.COLOR_ACCENT
			draw_rect(Rect2(Vector2.ZERO, size), Color(bg.r, bg.g, bg.b, 0.16), true)
			draw_rect(Rect2(0.0, 0.0, 3.0, size.y), ThemeProvider.COLOR_ACCENT, true)
		elif _hovered:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.05), true)

		var mid_y := size.y * 0.5
		var gc := Vector2(_glyph_x() + GLYPH_W * 0.5, mid_y)

		if _is_dir:
			_draw_folder(gc, 6.0)
			if _has_children:
				_draw_chevron(Vector2(_glyph_x() + 1.0, mid_y), 3.0, _expanded)
		else:
			_draw_doc(gc, 6.0)

		if _hovered:
			_draw_trash(Vector2(size.x - TRASH_MARGIN - TRASH_W * 0.5, mid_y), 6.0)

		if not _renaming:
			var col := ThemeProvider.COLOR_TEXT_BRIGHT if _is_active else ThemeProvider.COLOR_TEXT
			var font := get_theme_default_font()
			if font != null:
				var avail := size.x - _name_x() - TRASH_W - TRASH_MARGIN - 4.0
				draw_string(font, Vector2(_name_x(), mid_y + 5.0), _name,
					HORIZONTAL_ALIGNMENT_LEFT, avail, 13, col)


	func _draw_folder(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var w := r * 1.6
		var h := r * 1.2
		# tab nub top-left
		draw_rect(Rect2(c.x - w * 0.5, c.y - h * 0.5 - 2.5, w * 0.45, 2.5), col, true)
		# body outline
		draw_rect(Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h), col, false, 1.3)


	func _draw_chevron(origin: Vector2, r: float, is_expanded: bool) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var pts := PackedVector2Array()
		if is_expanded:
			pts.append(origin + Vector2(0.0, r * 0.5))
			pts.append(origin + Vector2(r * 1.6, r * 0.5))
			pts.append(origin + Vector2(r * 0.8, r * 1.8))
		else:
			pts.append(origin + Vector2(r * 0.4, 0.0))
			pts.append(origin + Vector2(r * 0.4, r * 2.0))
			pts.append(origin + Vector2(r * 1.8, r * 1.0))
		draw_colored_polygon(pts, col)


	func _draw_doc(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var w := r * 1.1
		var h := r * 1.4
		var ear := r * 0.38
		var l := c.x - w * 0.5
		var t := c.y - h * 0.5
		var ri := l + w
		var bo := t + h
		# outline with dog-ear: close the shape by repeating first point
		var pts := PackedVector2Array([
			Vector2(l, t), Vector2(ri - ear, t), Vector2(ri, t + ear),
			Vector2(ri, bo), Vector2(l, bo), Vector2(l, t),
		])
		draw_polyline(pts, col, 1.2)
		draw_line(Vector2(ri - ear, t), Vector2(ri - ear, t + ear), col, 1.2)
		draw_line(Vector2(ri - ear, t + ear), Vector2(ri, t + ear), col, 1.2)


	func _draw_trash(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var bw := r * 1.1
		var bh := r * 1.1
		var body := Rect2(c.x - bw * 0.5, c.y - bh * 0.25, bw, bh)
		draw_rect(body, col, false, 1.2)
		draw_line(Vector2(body.position.x - 2.0, body.position.y),
			Vector2(body.position.x + bw + 2.0, body.position.y), col, 1.2)
		draw_line(Vector2(c.x - 2.0, body.position.y - 2.5),
			Vector2(c.x + 2.0, body.position.y - 2.5), col, 1.2)


	func _gui_input(event: InputEvent) -> void:
		if not (event is InputEventMouseButton):
			return
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(get_screen_position() + mb.position)
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _trash_rect().has_point(mb.position):
			delete_pressed.emit()
			accept_event()
			return
		if mb.double_click and not _is_dir:
			_begin_rename()
			accept_event()
			return
		pressed.emit()
		accept_event()


	func begin_rename() -> void:
		_begin_rename()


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
		var nx := _name_x() - 4.0
		_edit.position = Vector2(nx, 1.0)
		_edit.size = Vector2(size.x - nx - TRASH_W - TRASH_MARGIN, size.y - 2.0)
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
			if not trimmed.is_empty() and trimmed != _name:
				_name = trimmed
				rename_committed.emit(trimmed)
		queue_redraw()
