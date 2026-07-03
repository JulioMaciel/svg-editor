class_name TileGridScalePopup
extends PopupPanel
## Small horizontal panel listing TileGrid.SCALES, opened by right-clicking the Tile Grid toolbar
## button. Picking one emits scale_chosen and closes; clicking outside just closes (no signal).
## Pattern follows ShapePickerPopup (fixed option list built once in _ready, single-click
## interaction, no live preview).

signal scale_chosen(cells: int)

const BTN_SIZE := Vector2(48, 40)
const MARGIN := 8.0

var _hb := HBoxContainer.new()


func _ready() -> void:
	wrap_controls = false
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.position = Vector2(MARGIN, MARGIN)
	add_child(_hb)
	for s in TileGrid.SCALES:
		_hb.add_child(_make_button(s))


## Opens to the right of `anchor_global_rect` (the Tile Grid button's global rect), clamped on-screen.
func open_near(anchor_global_rect: Rect2) -> void:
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
		scale_chosen.emit(cells)
		hide())
	return b
