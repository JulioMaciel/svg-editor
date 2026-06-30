class_name PreviewPanel
extends VBoxContainer
## Live "as-in-game" preview dock: shows whatever GamePreviewRenderer last rendered, at an
## adjustable zoom and tiled in an N-ring grid around a highlighted center copy so edge-
## seamlessness is inspectable. Pure view (no Settings/document access) — the shell seeds zoom/
## rings via set_view() and supplies a fresh texture via set_texture() on every render.

signal view_changed(zoom: int, rings: int)

const MIN_ZOOM := 1
const MAX_ZOOM := 16
const MIN_RINGS := 0
const MAX_RINGS := 4
const CAP_PX := 256  ## scroll viewport hugs the tiled image up to this size, then scrolls instead of growing the dock

var _size_label := Label.new()
var _zoom_spin := SpinBox.new()
var _rings_spin := SpinBox.new()
var _tiled := _TiledPreview.new()
var _scroll := ScrollContainer.new()
var _frame_px := 0


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Preview"))

	add_child(_size_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	row.add_child(_labeled_spin("Zoom", _zoom_spin, MIN_ZOOM, MAX_ZOOM))
	row.add_child(_labeled_spin("Tiling", _rings_spin, MIN_RINGS, MAX_RINGS))
	add_child(row)
	_zoom_spin.value_changed.connect(_on_spin_changed)
	_rings_spin.value_changed.connect(_on_spin_changed)

	_scroll.add_child(_tiled)
	add_child(_scroll)

	set_view(1, 1)


func _labeled_spin(label_text: String, spin: SpinBox, min_value: int, max_value: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	box.add_child(lbl)
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = 1
	box.add_child(spin)
	return box


## Assigns the latest game-faithful render at its native frame size (px) and repaints the grid.
func set_texture(tex: ImageTexture, frame_px: int) -> void:
	_frame_px = frame_px
	_tiled.set_texture(tex, frame_px)
	_update_label()


## Seeds zoom/rings without emitting view_changed (shell calls this from Settings at boot).
func set_view(zoom: int, rings: int) -> void:
	_zoom_spin.set_value_no_signal(zoom)
	_rings_spin.set_value_no_signal(rings)
	_tiled.set_view(zoom, rings)
	_update_label()


func _on_spin_changed(_v: float) -> void:
	var zoom := int(_zoom_spin.value)
	var rings := int(_rings_spin.value)
	_tiled.set_view(zoom, rings)
	_update_label()
	view_changed.emit(zoom, rings)


func _update_label() -> void:
	_update_scroll_size()
	if _frame_px <= 0:
		_size_label.text = ""
		return
	var n := 2 * int(_rings_spin.value) + 1
	_size_label.text = "%d × %d px · %d× · %d×%d tiles" % [_frame_px, _frame_px, int(_zoom_spin.value), n, n]


## Hugs the dock's scroll area to the tiled image's actual size (so the panel auto-fits a small
## preview instead of reserving dead space), capping at CAP_PX so a huge zoom/tiling combo scrolls
## instead of blowing the dock wide.
func _update_scroll_size() -> void:
	var side := _tiled.custom_minimum_size
	_scroll.custom_minimum_size = Vector2(minf(side.x, CAP_PX), minf(side.y, CAP_PX))


## Draws `_tex` tiled (2*rings+1)² times at `zoom`× the native frame size, with a thin outline
## marking the center cell so the "real" copy is identifiable amid its seamless-tiling neighbors.
class _TiledPreview extends Control:
	var _tex: ImageTexture
	var _frame_px := 0
	var _zoom := 1
	var _rings := 1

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
		var center := Vector2(_rings, _rings) * cell
		draw_rect(Rect2(center, Vector2(cell, cell)), ThemeProvider.COLOR_ACCENT, false, 2.0)
