class_name ShapePickerPopup
extends PopupPanel
## Small floating panel listing the 5 non-default Add shapes (Triangle/Diamond/Hexagon/Octagon/
## Circle) as icon buttons -- opened by right-clicking the toolbar's Square Add button (ToolBar keeps
## Square as its one visible, dedicated Add button; every other shape now lives only in here). Same
## build/open_near idiom as DirectionPickerPopup/TileGridScalePopup. Picking a shape emits
## shape_chosen and closes; clicking outside just closes (no signal).

signal shape_chosen(shape_type: int)

const BTN_SIZE := Vector2(44, 44)
const MARGIN := 8.0
const SHAPES: Array[int] = [
	ShapeTypes.Type.TRIANGLE, ShapeTypes.Type.DIAMOND, ShapeTypes.Type.HEXAGON, ShapeTypes.Type.OCTAGON,
	ShapeTypes.Type.CIRCLE,
]
const TOOLTIPS: Dictionary[int, String] = {
	ShapeTypes.Type.TRIANGLE: "Add Triangle",
	ShapeTypes.Type.DIAMOND: "Add Diamond",
	ShapeTypes.Type.HEXAGON: "Add Hexagon",
	ShapeTypes.Type.OCTAGON: "Add Octagon",
	ShapeTypes.Type.CIRCLE: "Add Circle",
}

var _hb := HBoxContainer.new()
var _buttons: Dictionary[int, ToolButton] = {}


func _ready() -> void:
	wrap_controls = false
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.position = Vector2(MARGIN, MARGIN)
	add_child(_hb)
	for shape_type in SHAPES:
		var b := ToolButton.new()
		b.setup(ToolButton.Glyph.ADD, "", PackedStringArray(), TOOLTIPS.get(shape_type, ""))
		b.set_shape_glyph(shape_type)
		b.toggle_mode = false
		b.custom_minimum_size = BTN_SIZE
		b.pressed.connect(func() -> void:
			shape_chosen.emit(shape_type)
			hide())
		_hb.add_child(b)
		_buttons[shape_type] = b


## Opens just below `anchor_global_rect` (the Square button's global rect), clamped on-screen --
## same idiom as DirectionPickerPopup.open_near.
func open_near(anchor_global_rect: Rect2) -> void:
	var want := Vector2i(_hb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(0, int(anchor_global_rect.size.y) + 4)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))
