class_name PreviewPanel
extends VBoxContainer
## Live "as-in-game" preview dock: shows whatever GamePreviewRenderer last rendered, at an
## adjustable zoom and tiled in an N-ring grid so edge-seamlessness is inspectable. Pure view (no
## Settings/document access) — the shell seeds zoom/rings via set_view() and supplies a fresh
## texture via set_texture() on every render.

signal view_changed(zoom: int, rings: int)

const ZOOM_OPTIONS: Array[int] = [1, 2, 4, 8, 16]
const RING_OPTIONS: Array[int] = [0, 1, 2, 3, 4]
const CAP_PX := 256  ## scroll viewport hugs the tiled image up to this size, then scrolls instead of growing the dock

var _size_label := Label.new()
var _tiled := _TiledPreview.new()
var _scroll := ScrollContainer.new()
var _zoom := 1
var _rings := 0
var _zoom_buttons: Dictionary[int, Button] = {}
var _ring_buttons: Dictionary[int, Button] = {}
var _frame_px := 0


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Preview"))

	add_child(_size_label)

	var zoom_group := ButtonGroup.new()
	add_child(_build_option_row("Zoom", ZOOM_OPTIONS, zoom_group, _zoom_buttons,
		func(v: int) -> String: return "%d×" % v, _on_zoom_pressed))

	var ring_group := ButtonGroup.new()
	add_child(_build_option_row("Tiling", RING_OPTIONS, ring_group, _ring_buttons,
		func(v: int) -> String: var n := 2 * v + 1; return "%d×%d" % [n, n], _on_rings_pressed))

	_scroll.add_child(_tiled)
	add_child(_scroll)

	set_view(1, 0)


func _build_option_row(label_text: String, options: Array[int], group: ButtonGroup,
		buttons_out: Dictionary[int, Button], fmt: Callable, on_press: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	var lbl := Label.new()
	lbl.text = label_text
	row.add_child(lbl)
	row.add_child(VSeparator.new())
	var active := ThemeProvider.make_tool_active_style()
	for v in options:
		var b := Button.new()
		b.text = fmt.call(v)
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override(&"pressed", active)
		b.add_theme_stylebox_override(&"hover_pressed", active)
		b.pressed.connect(on_press.bind(v))
		buttons_out[v] = b
		row.add_child(b)
	return row


func _on_zoom_pressed(v: int) -> void:
	_zoom = v
	_tiled.set_view(_zoom, _rings)
	_update_label()
	view_changed.emit(_zoom, _rings)


func _on_rings_pressed(v: int) -> void:
	_rings = v
	_tiled.set_view(_zoom, _rings)
	_update_label()
	view_changed.emit(_zoom, _rings)


## Assigns the latest game-faithful render at its native frame size (px) and repaints the grid.
func set_texture(tex: ImageTexture, frame_px: int) -> void:
	_frame_px = frame_px
	_tiled.set_texture(tex, frame_px)
	_update_label()


## Seeds zoom/rings without emitting view_changed (shell calls this from Settings at boot).
func set_view(zoom: int, rings: int) -> void:
	_zoom = zoom
	_rings = rings
	_highlight(_zoom_buttons, zoom)
	_highlight(_ring_buttons, rings)
	_tiled.set_view(zoom, rings)
	_update_label()


func _highlight(buttons: Dictionary[int, Button], value: int) -> void:
	for v: int in buttons:
		buttons[v].set_pressed_no_signal(v == value)


func _update_label() -> void:
	_update_scroll_size()
	if _frame_px <= 0:
		_size_label.text = ""
		return
	var n := 2 * _rings + 1
	_size_label.text = "%d × %d px · %d× · %d×%d tiles" % [_frame_px, _frame_px, _zoom, n, n]


## Hugs the dock's scroll area to the tiled image's actual size (so the panel auto-fits a small
## preview instead of reserving dead space), capping at CAP_PX so a huge zoom/tiling combo scrolls
## instead of blowing the dock wide.
func _update_scroll_size() -> void:
	var side := _tiled.custom_minimum_size
	_scroll.custom_minimum_size = Vector2(minf(side.x, CAP_PX), minf(side.y, CAP_PX))


## Draws `_tex` tiled (2*rings+1)² times at `zoom`× the native frame size.
class _TiledPreview extends Control:
	var _tex: ImageTexture
	var _frame_px := 0
	var _zoom := 1
	var _rings := 0

	func _init() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func set_texture(tex: ImageTexture, frame_px: int) -> void:
		_tex = tex
		_frame_px = frame_px
		_resize()
		queue_redraw()

	func set_view(zoom: int, rings: int) -> void:
		_zoom = zoom
		_rings = rings
		_resize()
		queue_redraw()

	func _resize() -> void:
		var n := 2 * _rings + 1
		var side := float(_frame_px * _zoom * n)
		custom_minimum_size = Vector2(side, side)

	func _draw() -> void:
		if _tex == null or _frame_px <= 0:
			return
		var cell := float(_frame_px * _zoom)
		var n := 2 * _rings + 1
		for cy in n:
			for cx in n:
				var pos := Vector2(cx, cy) * cell
				draw_texture_rect(_tex, Rect2(pos, Vector2(cell, cell)), false)
