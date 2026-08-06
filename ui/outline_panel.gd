class_name OutlinePanel
extends VBoxContainer
## Named outline TEMPLATE list (see CLAUDE.md "Outline styles" / mirrors ui/texture_panel.gd) —
## templates only, no "active style" concept: a row click (or double-click) opens the style editor
## (ColorEditPopup.edit_outline). Setting a shape's outline is a Layers-panel action ("Set Outline"
## on a shape row's context menu, see TopologyOps.apply_outline_style) — this dock is purely CRUD
## over the template library. "New style…" creates a blank draft and loads it for editing. Each row
## is a full-width line preview at the style's actual color/width rather than a flat swatch + name.
## Delete is a hover-reveal trash glyph via the shared `PanelRow` idiom (matching Layers/Files —
## F10), same as `ColorEditPopup`'s own "Delete style" button inside the editor popup.
##
## Plain content Control, no header/collapse of its own — the shell wraps it in a `DockSection`
## like every sibling right-dock section (Layers/Paint/Reference). The list isn't wrapped in a
## ScrollContainer — it sizes to its full content height (no scrollbar).

signal style_edit_requested(id: int)
signal style_delete_requested(id: int)
signal new_style_requested

var _list := VBoxContainer.new()
var _new_btn := Button.new()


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
	for s in library.styles():
		var row := _Row.new(s)
		row.edit_pressed.connect(_on_row_edit)
		row.delete_pressed.connect(func() -> void: style_delete_requested.emit(s.id))
		_list.add_child(row)


func _on_row_edit(id: int) -> void:
	style_edit_requested.emit(id)


## A small bent (L-shaped) line sample drawn at the style's own color/width, so the row preview
## matches what painting with it will actually look like on canvas. The bend is deliberate, not
## decorative — a straight 2-point chord has no corner for `join` to act on and reads identically
## regardless of `cap` at this size, so a flat preview silently hid both controls (and `roughness`
## /`dash`/multi-line only showed up once one of those happened to be non-default) — same reasoning
## as ColorEditPopup._StylePreview's own bent sample, just scaled to this compact row instead of the
## full editor popup. `width` is grid-cell units (same convention as EdgeData.width) — scaled by
## CELL_PX for this widget's own raw-pixel drawing space, same as `roughness`/`bowing` (grid cells,
## converted to/from cell-space around the call into SketchStroke.passes() the same way CanvasView's
## world/screen conversion does, so a style's wobble reads at roughly the same amplitude here as it
## will on an actual edge).
class _Preview extends Control:
	const CELL_PX := 24.0  # matches CanvasView.BASE_CELL_PX
	## This row is only ~32px tall -- a style anywhere near the width slider's own 2.0-cell max
	## (48px) would already swallow the whole L-corner whole, let alone a pre-rework legacy value
	## (grid-cell-unit reinterpretation can leave an old style far outside the slider's range).
	## Capping the drawn thickness keeps the corner/cap/join sample legible at any stored width --
	## a "clear sample" rather than a to-scale render, same as ColorEditPopup._StylePreview's own
	## generously-sized box gets to skip worrying about this entirely.
	const MAX_STROKE_PX := 12.0

	var color := Color.WHITE
	var width := 0.1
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
		# A width predating the grid-cell-unit rework (or any other out-of-range value) must
		# never paint outside its own row -- clip rather than trust the stored magnitude.
		clip_contents = true

	func _draw() -> void:
		var pad := 5.0
		var v := size.y - pad * 2.0  # vertical room for the short diagonal leg
		# A shallow diagonal down to a 45-degree corner, then a long horizontal tail -- 45 degrees
		# (vs. a plain 90-degree right angle) makes MITER's spike, ROUND's arc, and BEVEL's flat
		# cut read as three clearly different shapes instead of three similarly-blunt corners;
		# still comfortably short of StrokeRibbon.MITER_LIMIT's fallback-to-bevel threshold, so
		# MITER stays a true point here. Ends show `cap`, the long tail shows color/width/dash/
		# multi-line. Always drawn, regardless of roughness/dash/line_count.
		var base := PackedVector2Array([
			Vector2(pad + v, pad) / CELL_PX,
			Vector2(pad, size.y - pad) / CELL_PX,
			Vector2(size.x - pad, size.y - pad) / CELL_PX,
		])
		var stroke_px := minf(width * CELL_PX, MAX_STROKE_PX)
		var lc := maxi(1, line_count)
		for pts in SketchStroke.passes(base, roughness, bowing, sketch_passes, seed_id):
			var screen_pts := PackedVector2Array()
			screen_pts.resize(pts.size())
			for i in pts.size():
				screen_pts[i] = pts[i] * CELL_PX
			for k in lc:
				var offset_dist := (float(k) - float(lc - 1) * 0.5) * line_gap
				var offset_pts := StrokeRibbon.offset(screen_pts, offset_dist)
				for seg in DashSplitter.split(offset_pts, dash_length, dash_gap):
					var poly := StrokeRibbon.build_polygon(seg, stroke_px, cap, join)
					if poly.size() >= 3:
						draw_colored_polygon(poly, color)
					else:
						draw_polyline(seg, color, stroke_px)


## One style row: a full-width line preview (its color/width sample) layered on the shared
## `PanelRow` idiom (hover painting, hover-only trash) — mirrors `LayersPanel._Row`. A single click
## (or double-click) opens the style editor — there's nothing else for a click to mean now that
## rows have no "active" state and don't apply anything. No name text is drawn on the row itself, by
## design — `style_name()` still exists for callers that want it, via a private field so it never
## collides with PanelRow's own `_name`/rename machinery.
class _Row extends PanelRow:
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

	## No inline rename on this row (a style's name is edited in the popup, not here) -- without
	## this override, PanelRow's base double-click-to-rename would fire once _pre_input's old
	## intercept is gone.
	func _rename_enabled() -> bool:
		return false

	func _on_row_pressed() -> void:
		edit_pressed.emit(style_id)
