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
## picked. Resolution/Zoom/Tiling are no longer inline button rows — right-clicking anywhere on the
## row opens a PopupMenu with one radio-checkable submenu per setting (the preview tile itself is a
## mouse_filter = IGNORE draw-only overlay so the right-click reaches this row's own gui_input
## rather than being swallowed). The ✕ button (hidden when this is the only row — see set_closable)
## asks the owning PreviewDock to remove this row.

signal view_changed(zoom: int, rings: int, render_scale: int)
signal close_requested

const ZOOM_OPTIONS: Array[int] = [1, 2, 4, 8, 16]
const RING_OPTIONS: Array[int] = [0, 1, 2, 3, 4]
const RESOLUTION_OPTIONS: Array[int] = [1, 2, 4, 8]

var _size_label := Label.new()
var _close_btn := Button.new()
var _tiled := _TiledPreview.new()
var _menu := PopupMenu.new()
var _resolution_menu := PopupMenu.new()
var _zoom_menu := PopupMenu.new()
var _tiling_menu := PopupMenu.new()
var _zoom := 1
var _rings := 0
var _render_scale := 1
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

	_tiled.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tiled)

	_build_submenu(_resolution_menu, RESOLUTION_OPTIONS, func(v: int) -> String: return "%d×" % v)
	_build_submenu(_zoom_menu, ZOOM_OPTIONS, func(v: int) -> String: return "%d×" % v)
	_build_submenu(_tiling_menu, RING_OPTIONS, func(v: int) -> String: var n := 2 * v + 1; return "%d×%d" % [n, n])
	_resolution_menu.id_pressed.connect(_on_resolution_id_pressed)
	_zoom_menu.id_pressed.connect(_on_zoom_id_pressed)
	_tiling_menu.id_pressed.connect(_on_rings_id_pressed)

	_menu.add_submenu_node_item("Resolution", _resolution_menu)
	_menu.add_submenu_node_item("Zoom", _zoom_menu)
	_menu.add_submenu_node_item("Tiling", _tiling_menu)
	add_child(_menu)

	gui_input.connect(_on_gui_input)

	set_view(1, 0, 1)


## Item id == the setting's actual value (1, 2, 4, ...) since every option list is unique ints —
## skips a separate id-to-value lookup table.
func _build_submenu(menu: PopupMenu, options: Array[int], fmt: Callable) -> void:
	for v in options:
		menu.add_radio_check_item(fmt.call(v), v)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_menu.position = Vector2i(get_global_mouse_position())
			_menu.popup()
			accept_event()


func _on_zoom_id_pressed(id: int) -> void:
	_zoom = id
	_tiled.set_view(_zoom, _rings)
	_update_label()
	_update_checks()
	view_changed.emit(_zoom, _rings, _render_scale)


func _on_rings_id_pressed(id: int) -> void:
	_rings = id
	_tiled.set_view(_zoom, _rings)
	_update_label()
	_update_checks()
	view_changed.emit(_zoom, _rings, _render_scale)


func _on_resolution_id_pressed(id: int) -> void:
	_render_scale = id
	_update_checks()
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
	_update_checks()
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


func _update_checks() -> void:
	_check_menu(_zoom_menu, _zoom)
	_check_menu(_tiling_menu, _rings)
	_check_menu(_resolution_menu, _render_scale)


func _check_menu(menu: PopupMenu, value: int) -> void:
	for i in menu.item_count:
		menu.set_item_checked(i, menu.get_item_id(i) == value)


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
