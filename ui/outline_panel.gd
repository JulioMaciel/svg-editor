class_name OutlinePanel
extends VBoxContainer
## Named outline-style list (see CLAUDE.md "Outline styles" / mirrors ui/texture_panel.gd). A row
## click sets the active style — used for new shapes (AddShapeTool) and "apply to selection" —
## double-click opens the style editor (ColorEditPopup.edit_outline). "New style…" creates a blank
## draft and loads it for editing. Each row is a full-width line preview at the style's actual
## color/width rather than a flat swatch + name. Delete is a hover-reveal trash glyph via the shared
## `PanelRow` idiom (matching Layers/Files — F10), same as `ColorEditPopup`'s own "Delete style"
## button inside the editor popup — see CLAUDE.md "Outline styles".
##
## Plain content Control, no header/collapse of its own — the shell wraps it in a `DockSection`
## like every sibling right-dock section (Layers/Paint/Reference); `active_name_changed` lets that
## wrapper show the active style name via `DockSection.set_subtitle`, mirroring what this panel
## used to draw into its own hand-rolled header. The list isn't wrapped in a ScrollContainer — it
## sizes to its full content height (no scrollbar).

signal style_selected(id: int)
signal style_edit_requested(id: int)
signal style_delete_requested(id: int)
signal new_style_requested
signal active_name_changed(name: String)

var _list := VBoxContainer.new()
var _new_btn := Button.new()
var _active_id := -1
var _rows_by_id: Dictionary[int, _Row] = {}


func _ready() -> void:
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	add_child(_list)

	_new_btn.text = "New style…"
	_new_btn.focus_mode = Control.FOCUS_NONE
	_new_btn.pressed.connect(func() -> void: new_style_requested.emit())
	add_child(_new_btn)


## Rebuilds the style list from `library` (call after any add/remove/edit).
func refresh(library: OutlineStyleLibrary) -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows_by_id.clear()
	var none_row := _NoneRow.new()
	none_row.selected.connect(_on_row_selected)
	_list.add_child(none_row)
	for s in library.styles():
		var row := _Row.new(s)
		row.selected.connect(_on_row_selected)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(func() -> void: style_delete_requested.emit(s.id))
		_list.add_child(row)
		_rows_by_id[s.id] = row
	_apply_active_highlight()
	active_name_changed.emit(_active_name())


## Highlights `id` as the active style (-1 for none) without re-emitting selection.
func set_active(id: int) -> void:
	_active_id = id
	_apply_active_highlight()
	active_name_changed.emit(_active_name())


func _active_name() -> String:
	if _active_id != -1:
		var row: _Row = _rows_by_id.get(_active_id)
		if row != null:
			return row.style_name()
	return ""


func _on_row_selected(id: int) -> void:
	style_selected.emit(id)


func _on_row_edit(id: int) -> void:
	style_edit_requested.emit(id)


func _apply_active_highlight() -> void:
	for child in _list.get_children():
		var sid := int(child.get("style_id"))
		child.call("set_row_active", sid == _active_id)


## Permanent first row representing "no outline" (style id -1). No edit/delete buttons.
class _NoneRow extends HBoxContainer:
	signal selected(id: int)
	var style_id: int = -1
	var _is_active := false
	var _hovered := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(func() -> void: _hovered = true; queue_redraw())
		mouse_exited.connect(func() -> void: _hovered = false; queue_redraw())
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

	func set_row_active(active: bool) -> void:
		_is_active = active
		queue_redraw()

	func _draw() -> void:
		ThemeProvider.draw_row_state_bg(self, Rect2(Vector2.ZERO, size), _is_active, _hovered)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not event.double_click:
				selected.emit(-1)
			accept_event()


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

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(48, 24)

	func _draw() -> void:
		var y := size.y * 0.5
		if roughness <= 0.0 and bowing <= 0.0 and dash_length <= 0.0 and line_count <= 1:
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
					var poly := StrokeRibbon.build_polygon(seg, float(width), cap, join)
					if poly.size() >= 3:
						draw_colored_polygon(poly, color)
					else:
						draw_polyline(seg, color, float(width))


## One style row: a full-width line preview (its color/width sample) layered on the shared
## `PanelRow` idiom (hover/active painting, hover-only trash) — mirrors `LayersPanel._Row`. Click
## selects; double-click opens the style editor instead of PanelRow's inline rename (a style's name
## is edited in that popup, not on the row). No name text is drawn on the row itself, by design —
## `style_name()` still reports it (for the dock section's subtitle) via a private field so it never
## collides with PanelRow's own `_name`/rename machinery.
class _Row extends PanelRow:
	signal selected(id: int)
	signal edit_pressed(id: int)

	const STYLE_ROW_H := 32.0  # taller than PanelRow's default ROW_H — the line preview wants room

	var style_id: int = -1
	var _style_name := ""
	var _preview := _Preview.new()

	func _init(s: OutlineStyle) -> void:
		super()
		style_id = s.id
		_style_name = s.name
		custom_minimum_size = Vector2(0.0, STYLE_ROW_H)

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
		_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_preview.offset_right = -(TRASH_W + TRASH_MARGIN)  # leave room for the hover trash glyph
		add_child(_preview)

	func style_name() -> String:
		return _style_name

	func set_row_active(active: bool) -> void:
		_is_active = active
		queue_redraw()

	## Double-click opens the style editor rather than PanelRow's inline rename — caught here,
	## before the base class's rename branch would otherwise trigger.
	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT:
			edit_pressed.emit(style_id)
			return true
		return false

	func _on_row_pressed() -> void:
		selected.emit(style_id)
