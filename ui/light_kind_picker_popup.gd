class_name LightKindPickerPopup
extends PopupPanel
## Small horizontal panel of Sun/Point options, opened by right-clicking the Light toolbar button —
## mirrors ShapePickerPopup exactly. Picking one emits `kind_chosen` and closes; clicking outside
## just closes (no signal). Glyphs reuse the same two icon shapes LightsPanel._Row._draw_kind draws
## (sun ray-burst / dot+halo) so the picker visually matches the Lights panel's own row glyphs.

signal kind_chosen(kind: int)

const BTN_SIZE := Vector2(40, 40)
const MARGIN := 8.0
const _KINDS: Array[int] = [LightData.Kind.SUN, LightData.Kind.POINT]
const _LABELS := {LightData.Kind.SUN: "Sun", LightData.Kind.POINT: "Point Light"}

var _hb := HBoxContainer.new()


func _ready() -> void:
	wrap_controls = false
	_hb.add_theme_constant_override(&"separation", 4)
	_hb.position = Vector2(MARGIN, MARGIN)
	add_child(_hb)
	for k in _KINDS:
		_hb.add_child(_make_button(k))


## Opens to the right of `anchor_global_rect` (the Light button's global rect), clamped on-screen.
func open_near(anchor_global_rect: Rect2) -> void:
	var want := Vector2i(_hb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(int(anchor_global_rect.size.x) + 8, 0)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))


func _make_button(kind: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = BTN_SIZE
	b.tooltip_text = _LABELS[kind]
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		kind_chosen.emit(kind)
		hide())
	var glyph := _KindGlyph.new()
	glyph.kind = kind
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(glyph)
	return b


## Draw-only icon, centered in the button — same two shapes LightsPanel._Row._draw_kind draws.
class _KindGlyph extends Control:
	var kind: int = LightData.Kind.POINT

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.32
		var col := ThemeProvider.COLOR_TEXT
		if kind == LightData.Kind.SUN:
			for i in 8:
				var ang := float(i) * (PI / 4.0)
				var dir := Vector2(cos(ang), sin(ang))
				draw_line(c + dir * (r * 0.55), c + dir * r, col, 1.5)
			draw_arc(c, r * 0.5, 0.0, TAU, 16, col, 1.5)
		else:
			draw_circle(c, r * 0.4, col)
			draw_arc(c, r * 0.85, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.5), 1.2)
