class_name ShaderTileGridSizePopup
extends PopupPanel
## Size picker for a Shader Tiles asset's grid (see `.claude/docs/SHADER_TILES.md`) — structural
## twin of CanvasSizePopup (PopupPanel, wrap_controls off, clamped on-screen placement, a row of
## size buttons) with one addition: a "Tiling" checkbox, shown only in creation mode — tiling is a
## creation-time decision (whether cross-edge blending wraps), not changeable on resize. Two
## dedicated signals rather than one signal with a mode sentinel, matching this app's retired
## "shared-popup signal demuxing" precedent (see CLAUDE.md "Border styles").

signal created(width: int, height: int, tiling: bool)
signal resized(width: int, height: int)

const BTN_SIZE := Vector2(48, 40)
const MARGIN := 8.0
const DEFAULT_SIZE := 32  # a usable starting point for "draw a creature/object", not the smallest preset

enum _Mode { CREATE, RESIZE }

var _vb := VBoxContainer.new()
var _hb := HBoxContainer.new()
var _tiling_check := CheckBox.new()
var _mode: int = _Mode.CREATE


func _ready() -> void:
	wrap_controls = false
	_vb.add_theme_constant_override(&"separation", 6)
	_vb.position = Vector2(MARGIN, MARGIN)
	add_child(_vb)

	_hb.add_theme_constant_override(&"separation", 4)
	_vb.add_child(_hb)

	_tiling_check.text = "Tiling (repeating background chunk)"
	_tiling_check.focus_mode = Control.FOCUS_NONE
	_vb.add_child(_tiling_check)


## Opens listing every preset size (ShaderTileGridResize.SIZES) plus the tiling checkbox
## (default unchecked — a new asset is a standalone creature/object, not a background chunk).
func open_for_creation(anchor_global_rect: Rect2) -> void:
	_mode = _Mode.CREATE
	_tiling_check.visible = true
	_tiling_check.button_pressed = false
	var sizes: Array[int] = []
	for s in ShaderTileGridResize.SIZES:
		sizes.append(s)
	_populate(sizes, anchor_global_rect, DEFAULT_SIZE)


## Opens listing only the current size's adjacent presets (ShaderTileGridResize.neighbors), no
## tiling checkbox — resizing never changes an existing asset's tiling flag.
func open_for_resize(anchor_global_rect: Rect2, current: int) -> void:
	_mode = _Mode.RESIZE
	_tiling_check.visible = false
	_populate(ShaderTileGridResize.neighbors(current), anchor_global_rect, -1)


func _populate(options: Array[int], anchor_global_rect: Rect2, highlight: int) -> void:
	for c in _hb.get_children():
		c.queue_free()
	var highlight_btn: Button = null
	for n in options:
		var b := _make_button(n)
		_hb.add_child(b)
		if n == highlight:
			highlight_btn = b
	var want := Vector2i(_vb.get_combined_minimum_size() + Vector2(MARGIN * 2.0, MARGIN * 2.0))
	var room := get_tree().root.size
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(int(anchor_global_rect.size.x) + 8, 0)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - want.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - want.y))
	popup(Rect2i(pos, want))
	if highlight_btn != null:
		highlight_btn.grab_focus()


func _make_button(cells: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = BTN_SIZE
	b.text = str(cells)
	b.tooltip_text = "%dx%d" % [cells, cells]
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func() -> void:
		if _mode == _Mode.CREATE:
			created.emit(cells, cells, _tiling_check.button_pressed)
		else:
			resized.emit(cells, cells)
		hide())
	return b
