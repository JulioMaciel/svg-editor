class_name BordersPanel
extends VBoxContainer
## Named border-style list (see CLAUDE.md "Border styles" / mirrors ui/texture_panel.gd). A row
## click sets the active style — used for new shapes (AddShapeTool) and "apply to selection" —
## double-click opens the style editor (ColorEditPopup.edit_border). "New style…" creates a blank
## draft and loads it for editing. Each row is a full-width line preview at the style's actual
## color/width rather than a flat swatch + name; a ✕ floats in on hover to delete (two clicks to
## confirm — see _Row).
##
## Collapsible like an accordion section, starting collapsed: only the header is visible until
## clicked, so it doesn't compete with LayersPanel for vertical space in the docked column. Expanded,
## the list isn't wrapped in a ScrollContainer — it sizes to its full content height (no scrollbar).

signal style_selected(id: int)
signal style_edit_requested(id: int)
signal style_delete_requested(id: int)
signal new_style_requested

var _list := VBoxContainer.new()
var _header_btn := Button.new()
var _new_btn := Button.new()
var _active_id := -1
var _collapsed := true
var _rows_by_id: Dictionary[int, _Row] = {}
var _texture_library: TextureLibrary
var _texture_baker: TextureBaker


func _ready() -> void:
	add_child(ThemeProvider.make_divider())

	_header_btn.flat = true
	_header_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header_btn.focus_mode = Control.FOCUS_NONE
	_header_btn.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_header_btn.add_theme_font_size_override("font_size", 15)
	_header_btn.pressed.connect(func() -> void: _set_collapsed(not _collapsed))
	add_child(_header_btn)

	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_list)

	_new_btn.text = "New style…"
	_new_btn.focus_mode = Control.FOCUS_NONE
	_new_btn.pressed.connect(func() -> void: new_style_requested.emit())
	add_child(_new_btn)

	_set_collapsed(true)


## Wires the game-wide TextureLibrary/TextureBaker so a row whose color matches a registered
## texture marker previews the recipe's baked pattern instead of a flat line.
func set_texture_resolver(library: TextureLibrary, baker: TextureBaker) -> void:
	if _texture_baker != null and _texture_baker.baked.is_connected(_on_texture_baked):
		_texture_baker.baked.disconnect(_on_texture_baked)
	_texture_library = library
	_texture_baker = baker
	if _texture_baker != null:
		_texture_baker.baked.connect(_on_texture_baked)


func _on_texture_baked(_recipe_id: int) -> void:
	for row: _Row in _rows_by_id.values():
		row.queue_preview_redraw()


## Rebuilds the style list from `library` (call after any add/remove/edit).
func refresh(library: BorderStyleLibrary) -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows_by_id.clear()
	var none_row := _NoneRow.new()
	none_row.selected.connect(_on_row_selected)
	_list.add_child(none_row)
	for s in library.styles():
		var row := _Row.new(s, _texture_library, _texture_baker)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(_on_row_delete)
		_list.add_child(row)
		_rows_by_id[s.id] = row
	_apply_active_highlight()
	_update_header_text()


## Highlights `id` as the active style (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()
	_update_header_text()


func _set_collapsed(collapsed: bool) -> void:
	_collapsed = collapsed
	_list.visible = not collapsed
	_new_btn.visible = not collapsed
	_update_header_text()


func _update_header_text() -> void:
	var arrow := "▸" if _collapsed else "▾"
	var active_name := "None"
	if _active_id != -1:
		var row: _Row = _rows_by_id.get(_active_id)
		if row != null:
			active_name = row.style_name()
	_header_btn.text = "%s Borders — %s" % [arrow, active_name]


func _on_row_selected(id: int) -> void:
	style_selected.emit(id)


func _on_row_edit(id: int) -> void:
	style_edit_requested.emit(id)


func _on_row_delete(id: int) -> void:
	style_delete_requested.emit(id)


func _apply_active_highlight() -> void:
	for child in _list.get_children():
		var sid := int(child.get("style_id"))
		child.modulate = ThemeProvider.COLOR_ACCENT if sid == _active_id else Color.WHITE


## Permanent first row representing "no border" (style id -1). No edit/delete buttons.
class _NoneRow extends HBoxContainer:
	signal selected(id: int)
	var style_id: int = -1

	func _init() -> void:
		var prev := _Preview.new()
		prev.color = Color(1.0, 1.0, 1.0, 0.15)
		prev.width = 1
		prev.custom_minimum_size = Vector2(48, 32)
		add_child(prev)
		var lbl := Label.new()
		lbl.text = "None"
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(lbl)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not event.double_click:
				selected.emit(-1)


## A small horizontal line drawn at the style's own color/width, so the row preview matches what
## painting with it will actually look like on canvas. `roughness`/`bowing` are authored in grid
## cells (see SketchStroke) — CELL_PX converts the sample line to/from cell-space around the call
## into SketchStroke.passes() the same way CanvasView's world/screen conversion does, so a style's
## wobble reads at roughly the same amplitude here as it will on an actual edge (feeding raw
## preview pixels straight into SketchStroke made cell-scale jitter look nearly flat).
class _Preview extends Control:
	const CELL_PX := 24.0  # matches CanvasView.BASE_CELL_PX

	var color := Color.WHITE
	var width := 2
	var roughness := 0.0
	var bowing := 0.0
	var sketch_passes := 1
	var dash_length := 0.0
	var dash_gap := 0.0
	var cap := StrokeRibbon.Cap.ROUND
	var join := StrokeRibbon.Join.ROUND
	var line_count := 1
	var line_gap := 0.0
	var seed_id := 0
	var library: TextureLibrary
	var baker: TextureBaker

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(48, 24)

	func _draw() -> void:
		var y := size.y * 0.5
		var recipe: TextureRecipe = library.recipe_for_color(color) if library != null else null
		if recipe == null and roughness <= 0.0 and bowing <= 0.0 and dash_length <= 0.0 and line_count <= 1:
			draw_line(Vector2(4, y), Vector2(size.x - 4, y), color, float(width))
			return
		var span_cells := (size.x - 8.0) / CELL_PX
		var base := PackedVector2Array([Vector2.ZERO, Vector2(span_cells, 0.0)])
		var lc := maxi(1, line_count)
		for pts in SketchStroke.passes(base, roughness, bowing, sketch_passes, seed_id):
			var screen_pts := PackedVector2Array()
			screen_pts.resize(pts.size())
			for i in pts.size():
				screen_pts[i] = Vector2(4.0 + pts[i].x * CELL_PX, y + pts[i].y * CELL_PX)
			for k in lc:
				var offset_dist := (float(k) - float(lc - 1) * 0.5) * line_gap
				var offset_pts := StrokeRibbon.offset(screen_pts, offset_dist)
				for seg in DashSplitter.split(offset_pts, dash_length, dash_gap):
					if recipe != null:
						var poly := StrokeRibbon.build_polygon(seg, float(width), cap, join)
						if poly.size() >= 3:
							var tex := baker.get_texture(recipe) if baker != null else null
							if tex != null:
								var uvs := PackedVector2Array()
								for p in poly:
									uvs.append(p / maxf(recipe.tiling, 0.0001))
								draw_colored_polygon(poly, Color.WHITE, uvs, tex)
							else:
								draw_colored_polygon(poly, color)
					else:
						draw_polyline(seg, color, float(width))


## One style row: a full-width line preview (its color/width sample) with a floating delete button
## that only appears on hover, so the sample gets the whole row instead of sharing it with a name
## label. Owns its own click handling (rather than relying on container input bubbling) — mirrors
## TexturePanel._Row. Click selects; double-click opens the style editor (no separate ✎ button).
class _Row extends Control:
	signal selected(id: int)
	signal edit_pressed(id: int)
	signal delete_pressed(id: int)

	const ROW_H := 32.0
	const DEL_W := 22.0
	const DEL_MARGIN := 4.0
	const COLOR_DANGER := Color("e57373")

	var style_id: int = -1
	var _name := ""
	var _preview := _Preview.new()
	var _delete_btn := Button.new()
	var _armed := false

	func _init(s: BorderStyle, texture_library: TextureLibrary = null, texture_baker: TextureBaker = null) -> void:
		style_id = s.id
		_name = s.name
		custom_minimum_size = Vector2(0.0, ROW_H)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(_on_mouse_entered)
		mouse_exited.connect(_on_mouse_exited)

		_preview.color = s.color
		_preview.width = s.width
		_preview.roughness = s.roughness
		_preview.bowing = s.bowing
		_preview.sketch_passes = s.sketch_passes
		_preview.dash_length = s.dash_length
		_preview.dash_gap = s.dash_gap
		_preview.cap = s.cap
		_preview.join = s.join
		_preview.line_count = s.line_count
		_preview.line_gap = s.line_gap
		_preview.seed_id = s.id
		_preview.library = texture_library
		_preview.baker = texture_baker
		_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_preview)

		_delete_btn.text = "✕"
		_delete_btn.focus_mode = Control.FOCUS_NONE
		_delete_btn.modulate.a = 0.0
		_delete_btn.anchor_left = 1.0
		_delete_btn.anchor_right = 1.0
		_delete_btn.anchor_top = 0.5
		_delete_btn.anchor_bottom = 0.5
		_delete_btn.offset_left = -DEL_W - DEL_MARGIN
		_delete_btn.offset_right = -DEL_MARGIN
		_delete_btn.offset_top = -(ROW_H - 4.0) * 0.5
		_delete_btn.offset_bottom = (ROW_H - 4.0) * 0.5
		_delete_btn.pressed.connect(_on_delete_pressed)
		add_child(_delete_btn)

	func style_name() -> String:
		return _name

	func queue_preview_redraw() -> void:
		_preview.queue_redraw()

	func _on_mouse_entered() -> void:
		_delete_btn.modulate.a = 1.0

	func _on_mouse_exited() -> void:
		_delete_btn.modulate.a = 0.0
		_disarm()

	func _on_delete_pressed() -> void:
		if _armed:
			delete_pressed.emit(style_id)
			_disarm()
		else:
			_armed = true
			_delete_btn.add_theme_color_override("font_color", COLOR_DANGER)
			_delete_btn.add_theme_color_override("font_hover_color", COLOR_DANGER)

	func _disarm() -> void:
		if not _armed:
			return
		_armed = false
		_delete_btn.remove_theme_color_override("font_color")
		_delete_btn.remove_theme_color_override("font_hover_color")

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if event.double_click:
				edit_pressed.emit(style_id)
				return
			selected.emit(style_id)
