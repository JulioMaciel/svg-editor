class_name StatusBar
extends PanelContainer
## Bottom status strip: cursor cell, zoom %, selection count, active layer, canvas size. Pure
## display — the shell pushes updates via the set_* methods.

var _cursor := Label.new()
var _zoom := Label.new()
var _selection := Label.new()
var _layer := Label.new()
var _canvas := Label.new()
var _tiling := Label.new()
var _mirror := Label.new()
var _export := Label.new()


func _ready() -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 18)
	add_child(hb)
	hb.add_child(_cursor)
	hb.add_child(_zoom)
	hb.add_child(_selection)
	hb.add_child(_layer)
	hb.add_child(_canvas)
	hb.add_child(_tiling)
	hb.add_child(_mirror)
	hb.add_child(_export)
	set_cursor_cell(Vector2i.ZERO)
	set_zoom(1.0)
	set_selection_count(0)
	set_active_layer("")
	set_canvas_size(Vector2i.ZERO)
	set_tiling(false)
	set_mirror(false)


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


## Tiling-preview indicator: a hint when on (T), blank when off.
func set_tiling(on: bool) -> void:
	_tiling.text = "tiling ⊞" if on else ""


## Mirror-mode indicator: a hint when live symmetry is on (M), blank when off.
func set_mirror(on: bool) -> void:
	_mirror.text = "mirror ⇋" if on else ""


## Autonomous atlas-export result — export now fires on a debounce with no dialog to watch, so a
## failure (unwritable/unmounted target dir, etc.) needs to surface somewhere persistent.
func set_export_status(ok: bool) -> void:
	if ok:
		_export.remove_theme_color_override(&"font_color")
		_export.text = "export ✓ %s" % Time.get_time_string_from_system()
	else:
		_export.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
		_export.text = "export ✗ FAILED"
