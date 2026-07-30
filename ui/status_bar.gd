class_name StatusBar
extends PanelContainer
## Bottom status strip: cursor cell, zoom %, selection count, active layer, canvas size. Pure
## display — the shell pushes updates via the set_* methods.

signal export_requested  ## the pending-export pill button was clicked

var _cursor := Label.new()
var _zoom := Label.new()
var _selection := Label.new()
var _layer := Label.new()
var _canvas := Label.new()
var _reference := Label.new()
var _tiling := Label.new()
var _mirror := Label.new()
var _export := Label.new()
var _export_btn := Button.new()


func _ready() -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 18)
	add_child(hb)
	hb.add_child(_cursor)
	hb.add_child(_zoom)
	hb.add_child(_selection)
	hb.add_child(_layer)
	hb.add_child(_canvas)
	hb.add_child(_reference)
	hb.add_child(_tiling)
	hb.add_child(_mirror)
	hb.add_child(_export)
	hb.add_child(_export_btn)
	_setup_export_btn()
	set_cursor_cell(Vector2i.ZERO)
	set_zoom(1.0)
	set_selection_count(0)
	set_active_layer("")
	set_canvas_size(Vector2i.ZERO)
	set_reference_size(Vector2.ZERO)
	set_tiling(false)
	set_mirror(false)


## Camouflaged button, shown in place of the "export ✓ <time>" label while changes are queued but
## not yet baked (see set_export_pending) — click forces the debounced re-bake now. Deliberately
## blends into the status bar rather than calling attention to itself (a stray click during normal
## use just triggers the re-bake early, harmless — so it shouldn't beg to be clicked).
func _setup_export_btn() -> void:
	_export_btn.text = "changes not exported yet"
	_export_btn.focus_mode = Control.FOCUS_NONE
	_export_btn.pressed.connect(func() -> void: export_requested.emit())
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color.TRANSPARENT
	normal.content_margin_left = 0.0
	normal.content_margin_right = 0.0
	normal.content_margin_top = 0.0
	normal.content_margin_bottom = 0.0
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(1.0, 1.0, 1.0, 0.06)
	hover.set_corner_radius_all(4)
	_export_btn.add_theme_stylebox_override(&"normal", normal)
	_export_btn.add_theme_stylebox_override(&"hover", hover)
	_export_btn.add_theme_stylebox_override(&"pressed", hover)
	_export_btn.add_theme_stylebox_override(&"focus", normal)
	_export_btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_export_btn.add_theme_color_override(&"font_color_hover", ThemeProvider.COLOR_TEXT)
	_export_btn.hide()


func set_cursor_cell(c: Vector2i) -> void:
	_cursor.text = "cell  %d, %d" % [c.x, c.y]


func set_zoom(z: float) -> void:
	_zoom.text = "zoom  %d%%" % roundi(z * 100.0)


func set_selection_count(n: int) -> void:
	_selection.text = "selected  %d" % n


func set_active_layer(layer_name: String) -> void:
	_layer.text = "layer  %s" % layer_name


## `size` is the doc's export frame (ExportBounds.compute) in cells — `auto` marks a freeform
## (tile_period<=0) doc, whose size is computed from geometry rather than a fixed declared period.
func set_canvas_size(size: Vector2i, auto: bool = false) -> void:
	_canvas.text = "canvas  %d×%d%s" % [size.x, size.y, " (auto)" if auto else ""]


## `size` is the reference image's placement rect size, in fractional grid cells (ReferenceImage
## .rect.size) — blank when no reference is loaded.
func set_reference_size(size: Vector2) -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		_reference.text = ""
	else:
		_reference.text = "ref  %s×%s" % [_fmt_num(size.x), _fmt_num(size.y)]


func _fmt_num(v: float) -> String:
	return ("%d" % roundi(v)) if is_equal_approx(v, roundf(v)) else ("%.1f" % v)


## Tiling-preview indicator: a hint when on (T), blank when off.
func set_tiling(on: bool) -> void:
	_tiling.text = "tiling ⊞" if on else ""


## Mirror-mode indicator: a hint when live symmetry is on (M), blank when off.
func set_mirror(on: bool) -> void:
	_mirror.text = "mirror ⇋" if on else ""


## Autonomous atlas-export result — export now fires on a debounce with no dialog to watch, so a
## failure (unwritable/unmounted target dir, etc.) needs to surface somewhere persistent.
func set_export_status(ok: bool) -> void:
	set_export_pending(false)
	if ok:
		_export.remove_theme_color_override(&"font_color")
		_export.text = "export ✓ %s" % Time.get_time_string_from_system()
	else:
		_export.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
		_export.text = "export ✗ FAILED"


## Toggles between the passive "export ✓ <time>" label and a clickable pill button while an edit is
## queued for the atlas re-bake but hasn't been written yet (AUTO_EXPORT_DELAY_SEC debounce window).
func set_export_pending(pending: bool) -> void:
	_export_btn.visible = pending
	_export.visible = not pending
