class_name RecycleBinPopup
extends PopupPanel
## The Recycle Bin (see .claude/docs/RECYCLE_BIN.md), opened beside the Assets panel's footer button:
## every deleted asset, most recently deleted first, with when it was deleted. Hovering a row shows
## the asset in RecycleBinPreview; a row's hover-only restore arrow puts it back in one click, and its
## trash purges it for good with PanelRow's two-click confirm. Pure view -- it reads the bin (for the
## rows and the preview's document) and emits intent signals; the shell mutates the store and calls
## set_entries() again. Clicking outside closes it.

signal restore_requested(id: int)
signal purge_requested(id: int)

const LIST_W := 300.0
const LIST_MAX_H := 360.0
const MARGIN := 8.0
const GAP := 8.0

var _vb := VBoxContainer.new()
var _title := Label.new()
var _empty := Label.new()
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _preview := RecycleBinPreview.new()
var _bin: RecycleBin


func _ready() -> void:
	wrap_controls = false
	_vb.position = Vector2(MARGIN, MARGIN)
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)

	_title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_vb.add_child(_title)

	var body := HBoxContainer.new()
	body.add_theme_constant_override(&"separation", int(GAP))
	_vb.add_child(body)

	var column := VBoxContainer.new()
	body.add_child(column)
	_empty.text = "Recycle bin is empty"
	_empty.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
	_empty.custom_minimum_size = Vector2(LIST_W, 0.0)
	column.add_child(_empty)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	_scroll.add_child(_list)

	body.add_child(_preview)
	popup_hide.connect(_preview.clear)


## Rebuilds the rows from `bin` (and drops cached previews of entries that left it). Safe while open
## -- a restore/purge click calls back into this from the row's own input.
func set_entries(bin: RecycleBin) -> void:
	_bin = bin
	for child in _list.get_children():
		child.queue_free()  # never remove_child: the clicked row is still finishing its _gui_input
	var recent := bin.list_recent()
	var now := TimeFormat.now_unix()
	var bias := TimeFormat.local_bias_min()
	for e: Dictionary in recent:
		_list.add_child(_make_row(e, now, bias))
	_title.text = "Recycle Bin (%d)" % recent.size()
	_empty.visible = recent.is_empty()
	_scroll.visible = not recent.is_empty()
	_scroll.custom_minimum_size = Vector2(LIST_W,
		clampf(recent.size() * (PanelRow.ROW_H + 1.0), float(RecycleBinPreview.SIDE), LIST_MAX_H))
	_preview.prune(bin.ids())
	if visible:
		size = _want_size()


## Opens to the right of `anchor_global_rect` (the Recycle Bin button's), clamped on-screen. Call
## set_entries first.
func open_near(anchor_global_rect: Rect2) -> void:
	var want := _want_size()
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(int(anchor_global_rect.size.x) + 8, 0)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y - want.y + int(anchor_global_rect.size.y), 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))


## The live (not yet freed) rows, top to bottom.
func rows() -> Array[Control]:
	var out: Array[Control] = []
	for child in _list.get_children():
		if not child.is_queued_for_deletion():
			out.append(child as Control)
	return out


func preview() -> RecycleBinPreview:
	return _preview


func _want_size() -> Vector2i:
	return Vector2i(_vb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))


func _make_row(e: Dictionary, now: int, bias: int) -> _BinRow:
	var id := int(e["id"])
	var at := int(e["deleted_at"])
	var row := _BinRow.new()
	row.setup(id, String(e["key"]), TimeFormat.stamp(at, now, bias), TimeFormat.full(at, bias))
	row.restore_pressed.connect(func() -> void: restore_requested.emit(id))
	row.delete_pressed.connect(func() -> void: purge_requested.emit(id))
	row.hovered.connect(_on_row_hovered.bind(id))
	return row


func _on_row_hovered(id: int) -> void:
	if _bin != null and _bin.has(id):
		var doc: Dictionary = _bin.entry(id)["doc"]
		_preview.show_entry(id, doc)


## One deleted asset: its full key, when it was deleted, and on hover a restore arrow left of
## PanelRow's (two-click) trash.
class _BinRow extends PanelRow:
	signal restore_pressed
	signal hovered

	const TIME_W := 96.0
	const RESTORE_W := 20.0
	const TIME_FONT_SIZE := 11

	var _id := -1
	var _when := ""
	var _tip := ""  # full key + full local deletion time


	func setup(id: int, key: String, when: String, when_full: String) -> void:
		_id = id
		_name = key
		_when = when
		_tip = "%s\ndeleted %s" % [key, when_full]


	func entry_id() -> int:
		return _id


	func restore_rect() -> Rect2:
		return Rect2(size.x - TRASH_MARGIN - TRASH_W - RESTORE_W, 0.0, RESTORE_W, size.y)


	func _name_x() -> float:
		return 8.0


	func _rename_enabled() -> bool:
		return false


	## A purge is final, so it takes PanelRow's two clicks.
	func _trash_needs_confirm() -> bool:
		return true


	func _right_reserved_w() -> float:
		return RESTORE_W + TIME_W


	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_LEFT and restore_rect().has_point(mb.position):
			restore_pressed.emit()
			return true
		return false


	func _on_mouse_entered() -> void:
		super()
		hovered.emit()


	func _draw_content(mid_y: float) -> void:
		tooltip_text = _tip
		var font := get_theme_default_font()
		if font != null:
			draw_string(font, Vector2(restore_rect().position.x - TIME_W, mid_y + 4.0), _when,
				HORIZONTAL_ALIGNMENT_RIGHT, TIME_W - 4.0, TIME_FONT_SIZE, ThemeProvider.COLOR_KEYCAP_TEXT)
		if _hovered:
			_draw_restore(restore_rect().get_center(), 5.0, ThemeProvider.COLOR_ACCENT)


	## A counter-clockwise arrow: an open arc with its head at the left end, pointing down.
	func _draw_restore(c: Vector2, r: float, col: Color) -> void:
		draw_arc(c, r, PI, PI * 2.5, 16, col, 1.3)
		var tip := c + Vector2(-r, 3.0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-3.0, -4.0), tip + Vector2(3.0, -4.0)]), col)
