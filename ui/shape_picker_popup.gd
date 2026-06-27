class_name ShapePickerPopup
extends PopupPanel
## Small horizontal panel of ShapeTypes options, opened by right-clicking the Add toolbar button.
## Picking one emits `shape_chosen` and closes; clicking outside just closes (no signal). Pattern
## follows ColorEditPopup (PopupPanel, wrap_controls off) but with no live-preview/commit state —
## a single click is the whole interaction.

signal shape_chosen(t: int)

const BTN_SIZE := Vector2(40, 40)
const MARGIN := 8.0

var _hb := HBoxContainer.new()


func _ready() -> void:
	wrap_controls = false
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.position = Vector2(MARGIN, MARGIN)
	add_child(_hb)
	for t in ShapeTypes.ORDER:
		_hb.add_child(_make_button(t))


## Opens to the right of `anchor_global_rect` (the Add button's global rect), clamped on-screen.
func open_near(anchor_global_rect: Rect2) -> void:
	var want := Vector2i(_hb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(int(anchor_global_rect.size.x) + 8, 0)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))


func _make_button(t: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = BTN_SIZE
	b.tooltip_text = ShapeTypes.label(t)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		shape_chosen.emit(t)
		hide())
	var glyph := _ShapeGlyph.new()
	glyph.shape_type = t
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(glyph)
	return b


## Draw-only outline of a ShapeTypes polygon, centered in the button.
class _ShapeGlyph extends Control:
	var shape_type: int = ShapeTypes.Type.SQUARE

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.32
		var pts := PackedVector2Array()
		for u in ShapeTypes.unit_corners(shape_type):
			pts.append(c + u * r)
		pts.append(pts[0])
		draw_polyline(pts, ThemeProvider.COLOR_TEXT, 2.0)
