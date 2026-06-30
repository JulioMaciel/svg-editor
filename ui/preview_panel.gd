class_name PreviewPanel
extends VBoxContainer
## A single live "as-in-game" preview row: shows whatever GamePreviewRenderer last rendered, at an
## adjustable on-screen zoom, tiled in an N-ring grid so edge-seamlessness is inspectable, and
## rendered at a chosen export-resolution multiple of the native canvas_cells frame (Resolution —
## a *re-rasterization* of the SVG at that many times the pixel density, not a nearest-neighbor
## stretch of Zoom, so curve/antialiasing quality at higher export sizes is inspectable). Pure view
## (no Settings/document access) — PreviewDock seeds zoom/rings/scale via set_view() and supplies a
## fresh texture for the row's current scale via set_texture() on every render. Sizes to its content
## (no scroll/cap) so PreviewDock and the docked column auto-width to whatever zoom/tiling is
## picked. The ✕ button (hidden when this is the only row — see set_closable) asks the owning
## PreviewDock to remove this row.

signal view_changed(zoom: int, rings: int, render_scale: int)
signal close_requested

const ZOOM_OPTIONS: Array[int] = [1, 2, 4, 8, 16]
const RING_OPTIONS: Array[int] = [0, 1, 2, 3, 4]
const RESOLUTION_OPTIONS: Array[int] = [1, 2, 4, 8]

var _size_label := Label.new()
var _close_btn := Button.new()
var _tiled := _TiledPreview.new()
var _zoom := 1
var _rings := 0
var _render_scale := 1
var _zoom_buttons: Dictionary[int, Button] = {}
var _ring_buttons: Dictionary[int, Button] = {}
var _scale_buttons: Dictionary[int, Button] = {}
var _frame_px := 0


func _ready() -> void:
	var header := HBoxContainer.new()
	_size_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_size_label)
	_close_btn.text = "✕"
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.visible = false
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	header.add_child(_close_btn)
	add_child(header)

	var scale_group := ButtonGroup.new()
	add_child(_build_option_row("Resolution", RESOLUTION_OPTIONS, scale_group, _scale_buttons,
		func(v: int) -> String: return "%d×" % v, _on_scale_pressed))

	var zoom_group := ButtonGroup.new()
	add_child(_build_option_row("Zoom", ZOOM_OPTIONS, zoom_group, _zoom_buttons,
		func(v: int) -> String: return "%d×" % v, _on_zoom_pressed))

	var ring_group := ButtonGroup.new()
	add_child(_build_option_row("Tiling", RING_OPTIONS, ring_group, _ring_buttons,
		func(v: int) -> String: var n := 2 * v + 1; return "%d×%d" % [n, n], _on_rings_pressed))

	add_child(_tiled)

	set_view(1, 0, 1)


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
	view_changed.emit(_zoom, _rings, _render_scale)


func _on_rings_pressed(v: int) -> void:
	_rings = v
	_tiled.set_view(_zoom, _rings)
	_update_label()
	view_changed.emit(_zoom, _rings, _render_scale)


func _on_scale_pressed(v: int) -> void:
	_render_scale = v
	view_changed.emit(_zoom, _rings, _render_scale)


## Assigns the latest game-faithful render at its native frame size (px) and repaints the grid.
## PreviewDock only calls this when `frame_px`'s render was made at this row's current scale.
func set_texture(tex: ImageTexture, frame_px: int) -> void:
	_frame_px = frame_px
	_tiled.set_texture(tex, frame_px)
	_update_label()


## Seeds zoom/rings/scale without emitting view_changed (PreviewDock calls this from doc state at
## boot, or to restore a cached texture when the row's scale switches to an already-rendered one).
func set_view(zoom: int, rings: int, render_scale: int) -> void:
	_zoom = zoom
	_rings = rings
	_render_scale = render_scale
	_highlight(_zoom_buttons, zoom)
	_highlight(_ring_buttons, rings)
	_highlight(_scale_buttons, render_scale)
	_tiled.set_view(zoom, rings)
	_update_label()


## Shows/hides the ✕ remove button — PreviewDock hides it on the last remaining row.
func set_closable(closable: bool) -> void:
	_close_btn.visible = closable


func get_zoom() -> int:
	return _zoom


func get_rings() -> int:
	return _rings


func get_render_scale() -> int:
	return _render_scale


func _highlight(buttons: Dictionary[int, Button], value: int) -> void:
	for v: int in buttons:
		buttons[v].set_pressed_no_signal(v == value)


func _update_label() -> void:
	if _frame_px <= 0:
		_size_label.text = ""
		return
	var n := 2 * _rings + 1
	_size_label.text = "%d × %d px · %d× zoom · %d×%d tiles" % [_frame_px, _frame_px, _zoom, n, n]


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
