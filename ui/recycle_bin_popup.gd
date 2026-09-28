class_name RecycleBinPopup
extends PopupPanel
## The Recycle Bin (see .claude/docs/RECYCLE_BIN.md), opened beside the Assets panel's footer button:
## every deleted asset, most recently deleted first, under day headers (Today / Yesterday / This week /
## Older). A folder delete is one expandable group row. Rows are two lines -- the name, then its
## folder and deletion time. Hovering a row shows the asset in RecycleBinPreview. A row's hover-only
## restore arrow (or a double-click) puts it back; its trash purges it for good with PanelRow's
## two-click confirm; right-click offers Restore / Restore and Open / Delete Forever. "Empty Bin" in the
## header purges everything, also on a second click. Pure view -- it reads the bin (for the rows and
## the preview's document) and emits intent signals; the shell mutates the store and calls
## set_entries() again. Clicking outside closes it.

signal restore_requested(ids: Array[int], open: bool)
signal purge_requested(ids: Array[int])
signal empty_requested

const LIST_W := 300.0
const LIST_MAX_H := 400.0
const MARGIN := 8.0
const GAP := 8.0
const EMPTY_BTN_W := 150.0
const HINT := "Restore: double-click or arrow  ·  Delete forever: trash, twice  ·  Right-click: more"

enum _MenuId { RESTORE = 0, RESTORE_OPEN = 1, DELETE_FOREVER = 2 }

var _vb := VBoxContainer.new()
var _title := Label.new()
var _empty_btn := Button.new()
var _empty_label := Label.new()
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _preview := RecycleBinPreview.new()
var _hint := Label.new()
var _menu := PopupMenu.new()
var _bin: RecycleBin
var _expanded: Dictionary[int, bool] = {}  # batch id -> its group row is expanded
var _menu_ids: Array[int] = []
var _empty_armed := false
var _empty_timer := Timer.new()


func _ready() -> void:
	wrap_controls = false
	_vb.position = Vector2(MARGIN, MARGIN)
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)

	var header := HBoxContainer.new()
	_vb.add_child(header)
	_title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_empty_btn.custom_minimum_size = Vector2(EMPTY_BTN_W, 0.0)
	_empty_btn.focus_mode = Control.FOCUS_NONE
	_empty_btn.pressed.connect(_on_empty_pressed)
	header.add_child(_empty_btn)
	_empty_timer.one_shot = true
	_empty_timer.timeout.connect(_disarm_empty)
	add_child(_empty_timer)
	_disarm_empty()

	var body := HBoxContainer.new()
	body.add_theme_constant_override(&"separation", int(GAP))
	_vb.add_child(body)
	var column := VBoxContainer.new()
	body.add_child(column)
	_empty_label.text = "Recycle bin is empty"
	_empty_label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	_empty_label.custom_minimum_size = Vector2(LIST_W, 0.0)
	column.add_child(_empty_label)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	_scroll.add_child(_list)
	body.add_child(_preview)

	_hint.text = HINT
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(LIST_W + GAP + RecycleBinPreview.SIDE, 0.0)
	_hint.add_theme_font_size_override(&"font_size", 11)
	_hint.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	_vb.add_child(_hint)

	_menu.id_pressed.connect(_on_menu_action)
	add_child(_menu)
	popup_hide.connect(_on_hide)


## Rebuilds the rows from `bin` (and drops cached previews of entries that left it). Safe while open
## -- a restore/purge click calls back into this from the row's own input -- and keeps the popup's
## bottom edge where it was, next to the button that opened it.
func set_entries(bin: RecycleBin) -> void:
	_bin = bin
	for child in _list.get_children():
		child.queue_free()  # never remove_child: the clicked row is still finishing its _gui_input
	var now := TimeFormat.now_unix()
	var bias := TimeFormat.local_bias_min()
	var last_bucket := -1
	var list_h := 0.0
	for unit: Dictionary in bin.list_grouped():
		var at := int(unit["deleted_at"])
		var b := TimeFormat.bucket(at, now, bias)
		if b != last_bucket:
			last_bucket = b
			_list.add_child(_DayHeader.new(TimeFormat.bucket_label(b)))
			list_h += _DayHeader.H + 1.0
		var entries: Array[Dictionary] = unit["entries"]
		var batch := int(unit["batch"])
		if batch > 0:
			_list.add_child(_make_group_row(unit, now, bias))
			list_h += _BinRow.H + 1.0
			if _expanded.get(batch, false):
				for e in entries:
					_list.add_child(_make_asset_row(e, now, bias, 1))
					list_h += _BinRow.H + 1.0
		else:
			_list.add_child(_make_asset_row(entries[0], now, bias, 0))
			list_h += _BinRow.H + 1.0
	var n := bin.size()
	var empty := n == 0
	_title.text = "Recycle Bin (%d)" % n
	_empty_label.visible = empty
	_scroll.visible = not empty
	_preview.visible = not empty
	_hint.visible = not empty
	_empty_btn.disabled = empty
	if empty:
		_disarm_empty()
	_scroll.custom_minimum_size = Vector2(LIST_W,
		clampf(list_h, _preview.custom_minimum_size.y, LIST_MAX_H))
	_preview.prune(bin.ids())
	if visible:
		var bottom := position.y + size.y
		size = _want_size()
		position.y = maxi(0, bottom - size.y)


## Opens to the right of `anchor_global_rect` (the Recycle Bin button's), bottom-aligned with it and
## clamped on-screen, scrolled to the newest entry. Call set_entries first.
func open_near(anchor_global_rect: Rect2) -> void:
	_scroll.scroll_vertical = 0
	_preview.clear()
	var want := _want_size()
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(int(anchor_global_rect.size.x) + 8, 0)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y - want.y + int(anchor_global_rect.size.y), 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))


## The live (not yet freed) list children, top to bottom: _DayHeader and _BinRow controls.
func rows() -> Array[Control]:
	var out: Array[Control] = []
	for child in _list.get_children():
		if not child.is_queued_for_deletion():
			out.append(child as Control)
	return out


## Just the entry/group rows of `rows()`.
func bin_rows() -> Array[_BinRow]:
	var out: Array[_BinRow] = []
	for c in rows():
		if c is _BinRow:
			out.append(c as _BinRow)
	return out


func preview() -> RecycleBinPreview:
	return _preview


func _want_size() -> Vector2i:
	return Vector2i(_vb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))


func _make_asset_row(e: Dictionary, now: int, bias: int, depth: int) -> _BinRow:
	var id := int(e["id"])
	var key := String(e["key"])
	var at := int(e["deleted_at"])
	var dir := key.get_base_dir()
	var when := TimeFormat.short(at, now, bias)
	var row := _BinRow.new()
	var ids: Array[int] = [id]
	row.setup(ids, key.get_file(), when if dir.is_empty() else "%s  ·  %s" % [dir, when],
		"%s\nDeleted %s" % [key, TimeFormat.full(at, bias)], false, false, depth)
	_wire(row)
	row.hovered.connect(_on_asset_hovered.bind(id, key))
	return row


func _make_group_row(unit: Dictionary, now: int, bias: int) -> _BinRow:
	var batch := int(unit["batch"])
	var folder := String(unit["folder"])
	var at := int(unit["deleted_at"])
	var entries: Array[Dictionary] = unit["entries"]
	var ids: Array[int] = []
	for e in entries:
		ids.append(int(e["id"]))
	var row := _BinRow.new()
	row.setup(ids, folder + "/", "%d assets  ·  %s" % [ids.size(), TimeFormat.short(at, now, bias)],
		"%s/ (%d assets)\nDeleted %s" % [folder, ids.size(), TimeFormat.full(at, bias)],
		true, _expanded.get(batch, false), 0)
	_wire(row)
	row.toggled.connect(_on_group_toggled.bind(batch))
	row.hovered.connect(func() -> void:
		_preview.show_note(folder + "/", "Folder  ·  %d assets" % ids.size(), "Expand to preview"))
	return row


func _wire(row: _BinRow) -> void:
	var ids := row.ids()
	row.restore_pressed.connect(func() -> void: restore_requested.emit(ids, false))
	row.delete_pressed.connect(func() -> void: purge_requested.emit(ids))
	row.context_requested.connect(_on_context.bind(row))


func _on_asset_hovered(id: int, key: String) -> void:
	if _bin != null and _bin.has(id):
		var doc: Dictionary = _bin.entry(id)["doc"]
		_preview.show_entry(id, doc, key)


func _on_group_toggled(batch: int) -> void:
	_expanded[batch] = not _expanded.get(batch, false)
	if _bin != null:
		set_entries(_bin)


func _on_context(screen_pos: Vector2, row: _BinRow) -> void:
	_menu_ids = row.ids()
	_menu.clear()
	var n := _menu_ids.size()
	if row.is_group():
		_menu.add_item("Restore All (%d)" % n, _MenuId.RESTORE)
		_menu.add_separator()
		_menu.add_item("Delete All Forever (%d)" % n, _MenuId.DELETE_FOREVER)
	else:
		_menu.add_item("Restore", _MenuId.RESTORE)
		_menu.add_item("Restore and Open", _MenuId.RESTORE_OPEN)
		_menu.add_separator()
		_menu.add_item("Delete Forever", _MenuId.DELETE_FOREVER)
	_menu.position = Vector2i(screen_pos)
	_menu.popup()


## Right-click + a menu item is two deliberate clicks, so "Delete Forever" needs no extra confirm.
func _on_menu_action(id: int) -> void:
	var ids := _menu_ids.duplicate()
	match id:
		_MenuId.RESTORE:
			restore_requested.emit(ids, false)
		_MenuId.RESTORE_OPEN:
			restore_requested.emit(ids, true)
		_MenuId.DELETE_FOREVER:
			purge_requested.emit(ids)


## Two clicks, like every permanent delete: the first arms the button (red) for
## PanelRow.TRASH_ARM_SEC, only a second click inside that window empties the bin.
func _on_empty_pressed() -> void:
	if _empty_armed:
		_disarm_empty()
		empty_requested.emit()
	else:
		_arm_empty()


func _arm_empty() -> void:
	_empty_armed = true
	_empty_btn.text = "Click again to empty"
	_empty_btn.tooltip_text = "Deletes all %d assets in the bin forever" % (_bin.size() if _bin != null else 0)
	var danger := StyleBoxFlat.new()
	danger.bg_color = ThemeProvider.COLOR_DANGER
	danger.set_corner_radius_all(3)
	for state: StringName in [&"normal", &"hover", &"pressed"]:
		_empty_btn.add_theme_stylebox_override(state, danger)
	if _empty_timer.is_inside_tree():
		_empty_timer.start(PanelRow.TRASH_ARM_SEC)


func _disarm_empty() -> void:
	_empty_armed = false
	_empty_btn.text = "Empty Bin"
	_empty_btn.tooltip_text = "Delete everything in the bin forever (two clicks)"
	for state: StringName in [&"normal", &"hover", &"pressed"]:
		_empty_btn.remove_theme_stylebox_override(state)
	_empty_timer.stop()


func _on_hide() -> void:
	_preview.clear()
	_disarm_empty()


## A day-group header ("Today", "Yesterday", "This week", "Older"): a dim label, not interactive.
class _DayHeader extends Control:
	const H := 20.0

	var text := ""


	func _init(label: String) -> void:
		text = label
		custom_minimum_size = Vector2(0.0, H)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE


	func _draw() -> void:
		var font := get_theme_default_font()
		if font != null:
			draw_string(font, Vector2(6.0, H - 5.0), text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				ThemeProvider.COLOR_KEYCAP_TEXT)


## One entry -- or one folder group (a folder delete's 2+ surviving entries) -- as a two-line row:
## the name, then its folder and deletion time (a group: its asset count). On hover: a restore arrow
## left of PanelRow's two-click trash, both acting on every id the row stands for. A group's plain
## click expands/collapses it; an entry's double-click restores it.
class _BinRow extends PanelRow:
	signal restore_pressed
	signal hovered
	signal toggled
	signal context_requested(screen_pos: Vector2)

	const H := 36.0
	const INDENT := 14.0
	const GROUP_GLYPH_W := 26.0
	const RESTORE_W := 20.0
	const SUB_FONT_SIZE := 11

	var _ids: Array[int] = []
	var _sub := ""
	var _tip := ""
	var _is_group := false
	var _expanded := false
	var _depth := 0


	func _init() -> void:
		custom_minimum_size = Vector2(0.0, H)


	func setup(ids: Array[int], name: String, sub: String, tip: String, is_group: bool, expanded: bool,
			depth: int) -> void:
		_ids = ids
		_name = name
		_sub = sub
		_tip = tip
		_is_group = is_group
		_expanded = expanded
		_depth = depth


	func ids() -> Array[int]:
		return _ids.duplicate()


	func is_group() -> bool:
		return _is_group


	func restore_rect() -> Rect2:
		return Rect2(size.x - TRASH_MARGIN - TRASH_W - RESTORE_W, 0.0, RESTORE_W, size.y)


	func _left_x() -> float:
		return 8.0 + _depth * INDENT


	func _name_x() -> float:
		return _left_x() + (GROUP_GLYPH_W if _is_group else 0.0)


	func _name_baseline(mid_y: float) -> float:
		return mid_y - 1.0


	func _rename_enabled() -> bool:
		return false


	## A purge is final, so it takes PanelRow's two clicks.
	func _trash_needs_confirm() -> bool:
		return true


	func _armed_tooltip() -> String:
		if _is_group:
			return "Click again to delete all %d assets forever" % _ids.size()
		return "Click again to delete %s forever" % _name


	func _right_reserved_w() -> float:
		return RESTORE_W


	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if restore_rect().has_point(mb.position):
			restore_pressed.emit()
			return true
		if mb.double_click and not _trash_rect().has_point(mb.position):
			if not _is_group:  # a group's double-click is its two toggles -- swallow the second
				restore_pressed.emit()
			return true
		return false


	func _on_row_pressed() -> void:
		if _is_group:
			toggled.emit()


	func _on_mouse_entered() -> void:
		super()
		hovered.emit()


	func _draw_content(mid_y: float) -> void:
		tooltip_text = _tip
		if _is_group:
			_draw_chevron(Vector2(_left_x(), mid_y - 5.0), 3.0)
			_draw_folder(Vector2(_left_x() + 16.0, mid_y - 5.0), 6.0)
		var font := get_theme_default_font()
		if font != null:
			var avail := size.x - _name_x() - TRASH_W - TRASH_MARGIN - RESTORE_W - 4.0
			draw_string(font, Vector2(_name_x(), mid_y + 13.0), PanelRow.ellipsized(font, _sub, avail, SUB_FONT_SIZE),
				HORIZONTAL_ALIGNMENT_LEFT, avail, SUB_FONT_SIZE, ThemeProvider.COLOR_KEYCAP_TEXT)
		if _hovered:
			_draw_restore(restore_rect().get_center(), 5.0, ThemeProvider.COLOR_ACCENT)


	## A counter-clockwise arrow: an open arc with its head at the left end, pointing down.
	func _draw_restore(c: Vector2, r: float, col: Color) -> void:
		draw_arc(c, r, PI, PI * 2.5, 16, col, 1.3)
		var tip := c + Vector2(-r, 3.0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-3.0, -4.0), tip + Vector2(3.0, -4.0)]), col)


	## Same chevron as the Assets panel's folder rows.
	func _draw_chevron(origin: Vector2, r: float) -> void:
		var pts := PackedVector2Array()
		if _expanded:
			pts.append(origin + Vector2(0.0, r * 0.5))
			pts.append(origin + Vector2(r * 1.6, r * 0.5))
			pts.append(origin + Vector2(r * 0.8, r * 1.8))
		else:
			pts.append(origin + Vector2(r * 0.4, 0.0))
			pts.append(origin + Vector2(r * 0.4, r * 2.0))
			pts.append(origin + Vector2(r * 1.8, r * 1.0))
		draw_colored_polygon(pts, ThemeProvider.COLOR_TEXT)


	## Same filled tan folder as the Assets panel's folder rows.
	func _draw_folder(c: Vector2, r: float) -> void:
		var col := ThemeProvider.COLOR_FOLDER
		var w := r * 1.7
		var h := r * 1.3
		var body := Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h)
		draw_rect(Rect2(body.position.x, body.position.y - 2.5, w * 0.45, 2.5), col, true)
		draw_rect(body, Color(col.r, col.g, col.b, 0.35), true)
		draw_rect(body, col, false, 1.3)
