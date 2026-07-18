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
var _asset_label := Label.new()
var _grid_size := Label.new()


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
	hb.add_child(_asset_label)
	hb.add_child(_grid_size)
	set_cursor_cell(Vector2i.ZERO)
	set_zoom(1.0)
	set_selection_count(0)
	set_active_layer("")
	set_canvas_size(0)
	set_tiling(false)
	set_mirror(false)
	set_asset_name("")
	set_grid_size(0, 0)
	set_shader_tile_context(false)


func set_cursor_cell(c: Vector2i) -> void:
	_cursor.text = "cell  %d, %d" % [c.x, c.y]


func set_zoom(z: float) -> void:
	_zoom.text = "zoom  %d%%" % roundi(z * 100.0)


func set_selection_count(n: int) -> void:
	_selection.text = "selected  %d" % n


func set_active_layer(layer_name: String) -> void:
	_layer.text = "layer  %s" % layer_name


func set_canvas_size(cells: int) -> void:
	_canvas.text = "canvas  %d×%d" % [cells, cells]


## Tiling-preview indicator: a hint when on (T), blank when off.
func set_tiling(on: bool) -> void:
	_tiling.text = "tiling ⊞" if on else ""


## Mirror-mode indicator: a hint when live symmetry is on (M), blank when off.
func set_mirror(on: bool) -> void:
	_mirror.text = "mirror ⇋" if on else ""


## Shader Tile workspace: name of the asset currently open for editing (blank when none).
func set_asset_name(name: String) -> void:
	_asset_label.text = "asset  %s" % name if not name.is_empty() else ""


## Shader Tile workspace: the open asset's grid dimensions — a dedicated setter rather than reusing
## set_canvas_size, since an asset's width/height are independent fields (unlike the square document
## canvas).
func set_grid_size(w: int, h: int) -> void:
	_grid_size.text = "grid  %d×%d" % [w, h] if w > 0 and h > 0 else ""


## Toggles which fields are relevant: Shader Tile has no zoom/selection/layer/document-canvas-size
## concept, so those Draw-only labels are hidden rather than left showing stale values (cursor cell
## stays shared/visible — "cell x, y" reads fine for either a document or an asset grid).
func set_shader_tile_context(on: bool) -> void:
	_zoom.visible = not on
	_selection.visible = not on
	_layer.visible = not on
	_canvas.visible = not on
	_asset_label.visible = on
	_grid_size.visible = on
