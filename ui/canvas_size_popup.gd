class_name CanvasSizePopup
extends PopupPanel
## Small horizontal panel listing the canvas sizes selectable from the current one (adjacent
## CanvasResize.SIZES entries only), opened by clicking the toolbar's Size button. Picking one
## emits `size_chosen` and closes; clicking outside just closes (no signal). Pattern follows
## ShapePickerPopup (PopupPanel, wrap_controls off, single-click interaction, no live preview).

signal size_chosen(cells: int)

const BTN_SIZE := Vector2(48, 40)
const MARGIN := 8.0

var _hb := HBoxContainer.new()


func _ready() -> void:
	wrap_controls = false
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.position = Vector2(MARGIN, MARGIN)
	add_child(_hb)


## Opens below `anchor_global_rect` (the Size button's global rect), clamped on-screen, listing
## `options` (e.g. CanvasResize.neighbors(doc.canvas_cells)).
func open_near(anchor_global_rect: Rect2, options: Array[int]) -> void:
	for c in _hb.get_children():
		c.queue_free()
	for n in options:
		_hb.add_child(_make_button(n))
	var want := Vector2i(_hb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(int(anchor_global_rect.size.x) + 8, 0)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))


func _make_button(cells: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = BTN_SIZE
	b.text = str(cells)
	b.tooltip_text = "%dx%d" % [cells, cells]
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		size_chosen.emit(cells)
		hide())
	return b
