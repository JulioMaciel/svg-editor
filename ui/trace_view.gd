class_name TraceView
extends Control
## The Trace workspace's stage (.claude/docs/RASTER_TRACE.md): the pasted raster and the traced result (`FlatArt` of the
## converted grid asset) under ONE shared zoom / pan, so the same spot of both is always on screen. Four modes:
##
##   SIDE_BY_SIDE  two panes, original left, traced right
##   SLIDER        one pane, original under traced, a draggable divider reveals one or the other
##   ORIGINAL / TRACED  one pane
##
## Mouse: wheel zooms about the cursor, a left / middle drag pans, a double click fits. Pure drawing + view maths: the
## workspace owns the buttons, the controller the image and the art. The traced art is placed by its CONTENT rect (the
## opaque extent in source px, `RasterTrace` report) so it lines up with the pixels it came from; the grid conversion
## rescales it, but a uniform scale + shift keeps the bounding boxes in correspondence. Built in `_init()`.

## Zoom, pan, mode or source changed (the workspace refreshes its zoom readout).
signal view_changed

enum Mode { SIDE_BY_SIDE, SLIDER, ORIGINAL, TRACED }

const FIT_MARGIN := 0.94
const MIN_ZOOM := 0.5
const MAX_ZOOM := 64.0
const ZOOM_STEP := 1.15
const GAP := 6.0
const GRAB := 9.0  ## px either side of the slider divider that grabs it
const CHECK := 14.0
const COLOR_CHECK_A := Color("24262b")
const COLOR_CHECK_B := Color("2d3036")
const NEAREST_ABOVE := 2.0  ## source texels get hard edges once one is drawn at least this many px wide

enum _Drag { NONE, PAN, DIVIDER }
enum _Kind { SOURCE, ART }


## A child that only forwards `_draw` to `painter(layer)`; `area` is the view rectangle in the layer's own coordinates
## (a SLIDER's traced pane starts at the divider but draws as if it were the full width).
class _Layer extends Control:
	var painter: Callable
	var area := Rect2()

	func _draw() -> void:
		if painter.is_valid():
			painter.call(self)


var _source: ImageTexture = null
var _src_size := Vector2.ZERO
var _art: FlatArt = null
var _art_bbox := Rect2()
var _content := Rect2()
var _mode: int = Mode.SIDE_BY_SIDE
var _zoom: float = 1.0
var _pan := Vector2.ZERO
var _split: float = 0.5
var _busy: bool = false
var _drag: int = _Drag.NONE
var _left: _Layer
var _right: _Layer
var _marks: _Layer


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(0.0, 0.0)
	_left = _make_layer(_Kind.SOURCE)
	_right = _make_layer(_Kind.ART)
	_marks = _Layer.new()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.painter = _draw_marks
	add_child(_marks)
	resized.connect(_layout)
	_layout()


func _make_layer(kind: int) -> _Layer:
	var l := _Layer.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_contents = true
	l.painter = _draw_pane.bind(kind)
	add_child(l)
	return l


# --- Content --------------------------------------------------------------------------------------------------

## The pasted raster (null clears it). A new image refits the view.
func set_source(img: Image) -> void:
	if img == null or img.is_empty():
		_source = null
		_src_size = Vector2.ZERO
	else:
		_source = ImageTexture.create_from_image(img)
		_src_size = Vector2(img.get_width(), img.get_height())
	_art = null
	_art_bbox = Rect2()
	_content = Rect2()
	fit()


## The traced art and the rect of source px it covers (`report["content"]`). Null / empty art clears the traced pane.
func set_art(art: FlatArt, content: Rect2 = Rect2()) -> void:
	_art = art if art != null and not art.is_empty() else null
	_art_bbox = _art.bounds() if _art != null else Rect2()
	_content = content if content.size.x > 0.0 and content.size.y > 0.0 else Rect2(Vector2.ZERO, _src_size)
	_redraw()


func set_busy(busy: bool) -> void:
	if busy == _busy:
		return
	_busy = busy
	_redraw()


func has_source() -> bool:
	return _source != null


func has_art() -> bool:
	return _art != null


func is_busy() -> bool:
	return _busy


# --- Mode and view --------------------------------------------------------------------------------------------

func set_mode(mode: int) -> void:
	mode = clampi(mode, 0, Mode.TRACED)
	if mode == _mode:
		return
	_mode = mode
	_layout()
	view_changed.emit()


func mode() -> int:
	return _mode


func split() -> float:
	return _split


## Back to the whole image in view.
func fit() -> void:
	_zoom = 1.0
	_pan = Vector2.ZERO
	_after_view_change()


## One source pixel per screen pixel.
func actual_size() -> void:
	var fit_scale: float = _fit_scale(_primary_area())
	_zoom = clampf(1.0 / fit_scale, MIN_ZOOM, MAX_ZOOM) if fit_scale > 0.0 else 1.0
	_pan = Vector2.ZERO
	_after_view_change()


## Screen px per source px in the primary pane (1.0 = actual size).
func view_scale() -> float:
	return _fit_scale(_primary_area()) * _zoom


func zoom() -> float:
	return _zoom


func pan() -> Vector2:
	return _pan


## Zooms by `factor` keeping the source point under `at` (view coordinates) where it is.
func zoom_at(at: Vector2, factor: float) -> void:
	if _source == null:
		return
	var layer: _Layer = _layer_at(at)
	var area: Rect2 = layer.area
	var p: Vector2 = at - layer.position
	var centre: Vector2 = area.get_center()
	var fit_scale: float = _fit_scale(area.size)
	var s_old: float = fit_scale * _zoom
	var new_zoom: float = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(new_zoom, _zoom) or s_old <= 0.0:
		return
	var anchor: Vector2 = (p - centre - _pan) / s_old
	_pan = p - centre - anchor * (fit_scale * new_zoom)
	_zoom = new_zoom
	_after_view_change()


func _after_view_change() -> void:
	_pan = _clamped_pan(_pan)
	_left.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if view_scale() >= NEAREST_ABOVE \
		else CanvasItem.TEXTURE_FILTER_LINEAR
	_redraw()
	view_changed.emit()


## A pan that keeps part of the image inside the pane however far it is dragged.
func _clamped_pan(p: Vector2) -> Vector2:
	var area: Vector2 = _primary_area()
	var limit: Vector2 = _src_size * view_scale() * 0.5 + area * 0.5
	return Vector2(clampf(p.x, -limit.x, limit.x), clampf(p.y, -limit.y, limit.y))


func _fit_scale(area: Vector2) -> float:
	if _src_size.x <= 0.0 or _src_size.y <= 0.0:
		return 1.0
	return minf(area.x / _src_size.x, area.y / _src_size.y) * FIT_MARGIN


## Size of one pane's view rectangle (the logical area the image is fitted to).
func _primary_area() -> Vector2:
	if _mode == Mode.SIDE_BY_SIDE:
		return Vector2(maxf((size.x - GAP) * 0.5, 1.0), size.y)
	return size


func _layer_at(at: Vector2) -> _Layer:
	if _right.visible and (not _left.visible or at.x >= _right.position.x):
		return _right
	return _left if _left.visible else _right


# --- Layout ---------------------------------------------------------------------------------------------------

func _layout() -> void:
	var w: float = size.x
	var h: float = size.y
	var full := Rect2(0.0, 0.0, w, h)
	match _mode:
		Mode.SIDE_BY_SIDE:
			var half: float = maxf((w - GAP) * 0.5, 1.0)
			_place(_left, Rect2(0.0, 0.0, half, h), Rect2(0.0, 0.0, half, h))
			_place(_right, Rect2(half + GAP, 0.0, half, h), Rect2(0.0, 0.0, half, h))
		Mode.SLIDER:
			var sx: float = roundf(w * _split)
			_place(_left, full, full)
			_place(_right, Rect2(sx, 0.0, w - sx, h), Rect2(-sx, 0.0, w, h))
		Mode.ORIGINAL:
			_place(_left, full, full)
			_place(_right, Rect2(), Rect2())
		_:
			_place(_left, Rect2(), Rect2())
			_place(_right, full, full)
	_marks.position = Vector2.ZERO
	_marks.size = size
	_pan = _clamped_pan(_pan)
	_redraw()


func _place(layer: _Layer, rect: Rect2, area: Rect2) -> void:
	layer.visible = rect.size.x >= 1.0 and rect.size.y >= 1.0
	layer.position = rect.position
	layer.size = rect.size
	layer.area = area


func _redraw() -> void:
	_left.queue_redraw()
	_right.queue_redraw()
	_marks.queue_redraw()
	queue_redraw()


## Where the source image's top-left lands in `layer`'s own coordinates, and the screen px per source px.
func _origin_and_scale(layer: _Layer) -> Dictionary:
	var s: float = _fit_scale(layer.area.size) * _zoom
	return {"origin": layer.area.get_center() + _pan - _src_size * s * 0.5, "scale": s}


# --- Drawing --------------------------------------------------------------------------------------------------

func _draw_pane(layer: _Layer, kind: int) -> void:
	_draw_checker(layer)
	if _source == null:
		return
	var xf: Dictionary = _origin_and_scale(layer)
	var origin: Vector2 = xf["origin"]
	var s: float = xf["scale"]
	if kind == _Kind.SOURCE:
		layer.draw_texture_rect(_source, Rect2(origin, _src_size * s), false)
	elif _art != null:
		var rect := Rect2(origin + _content.position * s, _content.size * s)
		ThumbnailPainter.draw_art(layer, _art, _art_bbox, rect, 0.4 if _busy else 1.0)


func _draw_checker(layer: Control) -> void:
	var sz: Vector2 = layer.size
	layer.draw_rect(Rect2(Vector2.ZERO, sz), COLOR_CHECK_A)
	var cols: int = ceili(sz.x / CHECK)
	var rows: int = ceili(sz.y / CHECK)
	for r in rows:
		for c in range(r % 2, cols, 2):
			layer.draw_rect(Rect2(c * CHECK, r * CHECK, CHECK, CHECK).intersection(Rect2(Vector2.ZERO, sz)), COLOR_CHECK_B)


func _draw_marks(layer: Control) -> void:
	if _source == null:
		return
	var font: Font = ThemeDB.fallback_font
	var fs: int = 11
	match _mode:
		Mode.SIDE_BY_SIDE:
			var half: float = maxf((size.x - GAP) * 0.5, 1.0)
			_chip(layer, font, fs, Vector2(8.0, 8.0), "ORIGINAL  %d x %d" % [int(_src_size.x), int(_src_size.y)])
			_chip(layer, font, fs, Vector2(half + GAP + 8.0, 8.0), "TRACED")
		Mode.SLIDER:
			var sx: float = roundf(size.x * _split)
			_chip(layer, font, fs, Vector2(8.0, 8.0), "ORIGINAL")
			_chip(layer, font, fs, Vector2(minf(sx + 8.0, size.x - 64.0), 8.0), "TRACED")
			_draw_divider(layer, sx)
		Mode.ORIGINAL:
			_chip(layer, font, fs, Vector2(8.0, 8.0), "ORIGINAL  %d x %d" % [int(_src_size.x), int(_src_size.y)])
		_:
			_chip(layer, font, fs, Vector2(8.0, 8.0), "TRACED")
	if _busy:
		var where: Rect2 = _traced_rect()
		layer.draw_string(font, Vector2(where.position.x, where.get_center().y + 5.0), "tracing...",
			HORIZONTAL_ALIGNMENT_CENTER, where.size.x, 13, ThemeProvider.COLOR_TEXT_BRIGHT)


## The screen rectangle the traced pane occupies (where "tracing..." is centred).
func _traced_rect() -> Rect2:
	match _mode:
		Mode.SIDE_BY_SIDE:
			var half: float = maxf((size.x - GAP) * 0.5, 1.0)
			return Rect2(half + GAP, 0.0, half, size.y)
		Mode.SLIDER:
			var sx: float = roundf(size.x * _split)
			return Rect2(sx, 0.0, size.x - sx, size.y)
		_:
			return Rect2(Vector2.ZERO, size)


func _chip(layer: Control, font: Font, fs: int, at: Vector2, text: String) -> void:
	var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x
	layer.draw_rect(Rect2(at, Vector2(tw + 12.0, fs + 9.0)), ThemeProvider.COLOR_KEYCAP_BG)
	layer.draw_string(font, at + Vector2(6.0, fs + 3.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs, ThemeProvider.COLOR_TEXT_BRIGHT)


func _draw_divider(layer: Control, sx: float) -> void:
	layer.draw_line(Vector2(sx, 0.0), Vector2(sx, size.y), ThemeProvider.COLOR_ACCENT, 2.0)
	var mid := Vector2(sx, size.y * 0.5)
	layer.draw_circle(mid, 11.0, ThemeProvider.COLOR_PANEL_BG)
	layer.draw_arc(mid, 11.0, 0.0, TAU, 24, ThemeProvider.COLOR_ACCENT, 2.0)
	layer.draw_colored_polygon(PackedVector2Array([mid + Vector2(-3.0, 0.0), mid + Vector2(-7.0, -4.0), mid + Vector2(-7.0, 4.0)]), ThemeProvider.COLOR_ACCENT)
	layer.draw_colored_polygon(PackedVector2Array([mid + Vector2(3.0, 0.0), mid + Vector2(7.0, -4.0), mid + Vector2(7.0, 4.0)]), ThemeProvider.COLOR_ACCENT)


# --- Input ----------------------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if _source == null:
		return
	if event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_on_motion(event as InputEventMouseMotion)
	elif event is InputEventMagnifyGesture:
		zoom_at((event as InputEventMagnifyGesture).position, (event as InputEventMagnifyGesture).factor)
		accept_event()
	elif event is InputEventPanGesture:
		_pan = _clamped_pan(_pan - (event as InputEventPanGesture).delta * 8.0)
		_after_view_change()
		accept_event()


func _on_button(mb: InputEventMouseButton) -> void:
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				zoom_at(mb.position, ZOOM_STEP)
			accept_event()
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				zoom_at(mb.position, 1.0 / ZOOM_STEP)
			accept_event()
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
			if not mb.pressed:
				_end_drag()
			elif mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
				fit()
			elif mb.button_index == MOUSE_BUTTON_LEFT and _near_divider(mb.position):
				_drag = _Drag.DIVIDER
			else:
				_drag = _Drag.PAN
				mouse_default_cursor_shape = Control.CURSOR_DRAG
			accept_event()


func _on_motion(mm: InputEventMouseMotion) -> void:
	match _drag:
		_Drag.PAN:
			_pan = _clamped_pan(_pan + mm.relative)
			_after_view_change()
		_Drag.DIVIDER:
			set_split(mm.position.x / maxf(size.x, 1.0))
		_:
			mouse_default_cursor_shape = Control.CURSOR_HSIZE if _near_divider(mm.position) else Control.CURSOR_ARROW


func _end_drag() -> void:
	_drag = _Drag.NONE
	mouse_default_cursor_shape = Control.CURSOR_ARROW


func _near_divider(at: Vector2) -> bool:
	return _mode == Mode.SLIDER and absf(at.x - roundf(size.x * _split)) <= GRAB


## Moves the SLIDER divider (0..1 of the width, kept off the very edges).
func set_split(fraction: float) -> void:
	_split = clampf(fraction, 0.02, 0.98)
	_layout()
	view_changed.emit()
