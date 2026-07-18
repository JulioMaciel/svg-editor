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
## rather than being swallowed). Each of the three header labels (Resolution/Zoom/Tiling) also
## scroll-wheel-cycles its own value in place, clamped at the option list's ends. The ✕ button
## (hidden when this is the only row — see set_closable) asks the owning PreviewDock to remove
## this row.

signal view_changed(zoom: int, rings: int, render_scale: int)
signal close_requested

const ZOOM_OPTIONS: Array[int] = [1, 2, 4, 8, 16]
const RING_OPTIONS: Array[int] = [0, 1, 2, 3, 4]
const RESOLUTION_OPTIONS: Array[int] = [1, 2, 4, 8]

var _res_label := Label.new()
var _zoom_label := Label.new()
var _tiles_label := Label.new()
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
	_res_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_zoom_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_tiles_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_res_label.gui_input.connect(_on_res_label_input)
	_zoom_label.gui_input.connect(_on_zoom_label_input)
	_tiles_label.gui_input.connect(_on_tiles_label_input)
	header.add_child(_res_label)
	header.add_child(_sep_label())
	header.add_child(_zoom_label)
	header.add_child(_sep_label())
	header.add_child(_tiles_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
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


func _sep_label() -> Label:
	var l := Label.new()
	l.text = " · "
	return l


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


## Steps `current` to its neighbor in `options` (clamped at either end) — the shared cycling rule
## behind scroll-wheel on each header label.
func _stepped_option(options: Array[int], current: int, delta: int) -> int:
	var idx := options.find(current)
	idx = clampi(idx + delta, 0, options.size() - 1)
	return options[idx]


func _wheel_delta(mb: InputEventMouseButton) -> int:
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		return 1
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		return -1
	return 0


func _on_res_label_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var delta := _wheel_delta(event as InputEventMouseButton)
		if delta != 0:
			_on_resolution_id_pressed(_stepped_option(RESOLUTION_OPTIONS, _render_scale, delta))
			accept_event()


func _on_zoom_label_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var delta := _wheel_delta(event as InputEventMouseButton)
		if delta != 0:
			_on_zoom_id_pressed(_stepped_option(ZOOM_OPTIONS, _zoom, delta))
			accept_event()


func _on_tiles_label_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var delta := _wheel_delta(event as InputEventMouseButton)
		if delta != 0:
			_on_rings_id_pressed(_stepped_option(RING_OPTIONS, _rings, delta))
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
## `sdf_tex`/`color_tex` (both null unless the Crisp toggle is on) are reconstructed into a crisp
## edge live, at whatever zoom this row is actually drawn at — see _TiledPreview._update_material.
func set_texture(tex: ImageTexture, frame_px: int, sdf_tex: ImageTexture = null, color_tex: ImageTexture = null) -> void:
	_frame_px = frame_px
	_tiled.set_texture(tex, frame_px, sdf_tex, color_tex)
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


## Nearest-neighbor sampling (crisp pixels) instead of the default linear (smooth) — PreviewDock's
## header checkbox drives this across every row.
func set_nearest_filter(on: bool) -> void:
	_tiled.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if on else CanvasItem.TEXTURE_FILTER_LINEAR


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
		_res_label.text = ""
		_zoom_label.text = ""
		_tiles_label.text = ""
		return
	var n := 2 * _rings + 1
	_res_label.text = "%d × %d px" % [_frame_px, _frame_px]
	_zoom_label.text = "%d× zoom" % _zoom
	_tiles_label.text = "%d×%d tiles" % [n, n]


## Draws `_tex` tiled (2*rings+1)² times at `zoom`× the native frame size. When `_sdf_tex` is set
## (Crisp toggle on), draws through a live SDF-reconstruction shader instead of `_tex`'s own
## (possibly blurry) alpha — deliberately done HERE, at actual draw time, not baked ahead of time by
## GamePreviewRenderer: the shader's fwidth-based antialiasing needs the real on-screen derivative at
## whatever zoom this row is currently showing, which only exists at this draw call (see
## GamePreviewRenderer's own class doc for why a pre-baked version doesn't work).
class _TiledPreview extends Control:
	## `color_tex` is a SEPARATE hard-nearest-neighbor "whose fill color wins here" texture
	## (PolygonSdf.bake_color), not the original raster — sampling color from a LINEAR- or even
	## NEAREST-filtered read of the raster right at the edge picks up near-black from adjacent
	## transparent texels (they're usually stored as (0,0,0,0)), producing a dark fringe even though
	## the alpha itself is correctly smooth. `color_tex` never blends toward that — see DEVLOG
	## 2026-07-17 (10).
	##
	## Alpha is `face_coverage` alone now — NOT `max(face_coverage, raw.a)` against the original
	## raster's own alpha. That max() was meant as a stroke/open-line fallback but backfired: thorvg's
	## own antialiasing band is much WIDER (in screen pixels, once zoomed) than the SDF's ~1-pixel
	## one, so wherever the old wide band extended past the new tight one, `max()` let the old
	## blurry/jagged pixels show through outside the clean new edge — see DEVLOG 2026-07-17 (11).
	## Consequence: strokes/open lines (not modeled by the face-only SDF — v1 scope, see TODO.md)
	## are simply invisible under Crisp for now, rather than falling back to their old look; that's
	## an accepted, documented gap, not a silent bug.
	const _SDF_SHADER_SRC := """
shader_type canvas_item;

uniform sampler2D sdf_tex : filter_linear;
uniform sampler2D color_tex : filter_nearest;
uniform float spread_cells;

void fragment() {
	vec4 fill = texture(color_tex, UV);
	float enc = texture(sdf_tex, UV).r;
	float d = (enc - 0.5) * 2.0 * spread_cells;
	// fwidth(d) alone is the widest antialiasing band that avoids aliasing; narrowing it (< 1.0)
	// trades a little of that safety margin for a visibly sharper edge — same 2 texture fetches
	// either way, zero runtime cost either way, purely a tuning constant. 0.25 is close to the
	// floor: thin enough to read as crisp, but still a true sub-pixel gradient rather than a hard
	// step (a literal 0 would reintroduce true aliasing/shimmer on a live, moving/zooming game
	// view — acceptable for this static preview, not worth it for the shipped shader). Never a
	// hard cutoff regardless — that already failed once (broken-jaggy look, see DEVLOG
	// 2026-07-17 (11)); this stays a gradient, just a much snugger one.
	float aa = max(fwidth(d) * 0.25, 0.0001);
	float face_coverage = 1.0 - smoothstep(-aa, aa, d);
	COLOR = vec4(fill.rgb, face_coverage);
}
"""

	var _tex: ImageTexture
	var _sdf_tex: ImageTexture
	var _color_tex: ImageTexture
	var _frame_px := 0
	var _zoom := 1
	var _rings := 0
	var _sdf_mat: ShaderMaterial

	func set_texture(tex: ImageTexture, frame_px: int, sdf_tex: ImageTexture = null, color_tex: ImageTexture = null) -> void:
		_tex = tex
		_frame_px = frame_px
		_sdf_tex = sdf_tex
		_color_tex = color_tex
		_update_material()
		_resize()
		queue_redraw()

	func _update_material() -> void:
		if _sdf_tex == null:
			material = null
			return
		if _sdf_mat == null:
			var shader := Shader.new()
			shader.code = _SDF_SHADER_SRC
			_sdf_mat = ShaderMaterial.new()
			_sdf_mat.shader = shader
		_sdf_mat.set_shader_parameter("sdf_tex", _sdf_tex)
		_sdf_mat.set_shader_parameter("color_tex", _color_tex)
		_sdf_mat.set_shader_parameter("spread_cells", GamePreviewRenderer.SDF_SPREAD_CELLS)
		material = _sdf_mat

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
