class_name ShapeItem
extends LayersLeaf
## One shape unit in the Layers panel, whatever its layout: the list's `LayersPanel._ShapeRow` and the
## grid view's `ShapeTile` both extend this, so they carry the same signals, the same state and the
## same gestures, and `LayersPanel` wires, walks, highlights and flashes either through one code path
## (`_make_shape_item`, `_items`). A subclass owns only its geometry: where the eye, badges and drop
## marker sit and how the shape itself is drawn. The gestures every Layers leaf shares (press, eye,
## modifier clicks, context) live on `LayersLeaf`. See .claude/docs/LAYERS_PANEL.md "Grid view".

## A drag of this item actually began (`_begin_drag` returned a payload) -- lets LayersPanel keep a
## multi-select intact when the press that started the drag landed on one of its items.
signal drag_started
## Right-click landed on the eye icon specifically -- see LayersPanel.shape_preview_alpha_requested.
signal preview_alpha_requested(screen_pos: Vector2)
## Layer Border items only -- the colour swatch was clicked (`at` is a screen position for the colour popup
## to anchor on), or the width number (which opens the border's settings panel). See set_border_recipe.
signal border_color_requested(at: Vector2)
signal border_settings_requested
## dragged_layer_id/seed_id describe the item that was picked up; target_seed_id is this item's own
## -- LayersPanel resolves `before` into an actual reorder from these.
signal reorder_drop(dragged_layer_id: int, dragged_seed_id: int, target_layer_id: int, target_seed_id: int, before: bool)

enum { DROP_NONE, DROP_BEFORE, DROP_AFTER }

var seed_id := -1
var _border_color := Color.WHITE  # a Layer Border's recipe colour/width, see set_border_recipe
var _border_width_px := 0.0
var is_layer_border := false  # a generated Layer Border shape (FaceData.layer_border) -- dim italic to
	# read as generated, but a TOP-level item that stays renameable and draggable: the border is an
	# ordinary shape the user may edit freely (.claude/docs/LAYER_BORDERS.md)
var has_border := false  # this shape owns a per-shape Border (FaceData.border_of) -- folded into the row/tile
var _border_hidden := false  # ... and that Border is hidden (the badge dims), see set_border
var _tint_target := false
var _border_excluded := false  # the user left this shape out of its layer's Layer Border (FaceData.layer_border_excluded)
var _is_shape_component := false  # see ShapeComponentOps.is_shape_component
var _is_shape_instance := false  # see ShapeComponentOps.is_shape_instance
var _shape_instance_unlocked := false  # only meaningful when _is_shape_instance
var _side_h := ""  # horizontal axis: "", "left", "center", "right" -- see FaceData.side
var _side_v := ""  # vertical axis: "", "top", "center", "bottom" -- see FaceData.side_v
var _side_r := ""  # radial axis: "", "inner", "outer" -- see FaceData.side_r
var _uses_parent_name_pattern := false  # see TopologyOps.shape_uses_parent_name -- dims the
	# name text (_name_color) and notes it in the tooltip; the displayed _name itself is
	# already the composed text, computed by the caller (LayersPanel._make_shape_item).
var _drag_marker := DROP_NONE
## The unit's thumbnail state -- a grid tile draws it as the tile, a list row as its icon.
var look := TileLook.new()


## `selected` drives the base PanelRow "active" highlight -- true if this shape mirrors the canvas
## SelectionModel (owns a currently-selected element) OR is part of the Layers panel's own persistent
## multi-select (LayersPanel._selected_shape_keys) -- see LAYERS_PANEL.md "Edit focus ≠ selection".
func setup(p_layer_id: int, p_seed_id: int, p_name: String, hidden: bool, selected: bool = false, p_tint_target: bool = false,
		p_side_h: String = "", p_side_v: String = "", p_side_r: String = "", p_uses_parent_name_pattern: bool = false,
		p_is_shape_component: bool = false, p_is_shape_instance: bool = false, p_shape_instance_unlocked: bool = false) -> void:
	layer_id = p_layer_id
	seed_id = p_seed_id
	_name = p_name
	_visible_on = not hidden
	_is_active = selected
	_tint_target = p_tint_target
	_side_h = p_side_h
	_side_v = p_side_v
	_side_r = p_side_r
	_uses_parent_name_pattern = p_uses_parent_name_pattern
	_is_shape_component = p_is_shape_component
	_is_shape_instance = p_is_shape_instance
	_shape_instance_unlocked = p_shape_instance_unlocked


## A shape's eye also answers a right-click with the preview-alpha popup (`preview_alpha_requested`).
func _eye_tooltip() -> String:
	return PanelRow.eye_hint(true)


## The unit's thumbnail -- a `ShapeThumbnail` result.
func set_thumb(thumb: Dictionary) -> void:
	look.set_thumb(thumb)
	queue_redraw()


## Test/compat seam: art + bbox without a luminance.
func set_art(art: FlatArt, bbox: Rect2) -> void:
	set_thumb({"art": art, "bbox": bbox})


## A build is queued for this unit (keeps drawing its current art, or a placeholder).
func set_pending(on: bool) -> void:
	look.pending = on
	queue_redraw()


## Relative-scale mode: cells a whole tile spans (0 = fit its own bbox). Only a tile uses it.
func set_extent(cells: float) -> void:
	if is_equal_approx(look.extent, cells):
		return
	look.extent = cells
	queue_redraw()


func has_art() -> bool:
	return look.has_art()


## Layer Border items only: the layer's recipe colour and width (px). The recipe, not the shape's own
## paint: a hand-repainted border keeps showing the recipe colour, which is also what the popup edits.
func set_border_recipe(color: Color, width_px: float) -> void:
	_border_color = color
	_border_width_px = width_px


## Whether the user excluded this shape from its layer's Layer Border (`LayerBorderContent.is_excluded`) --
## marked by a slash across its picture, see `_draw_excluded_mark`.
func set_layer_border_excluded(excluded: bool) -> void:
	if _border_excluded == excluded:
		return
	_border_excluded = excluded
	queue_redraw()


## Whether this shape owns a per-shape Border (`TopologyOps.find_border`) and whether that Border is hidden.
## The Border has no row or tile of its own: its art is part of the shape's picture and this state is the
## badge (dimmed while hidden) -- see .claude/docs/BORDER_SHAPES.md.
func set_border(present: bool, border_hidden: bool) -> void:
	has_border = present
	_border_hidden = present and border_hidden
	queue_redraw()


## Grays out an auto-composed name (see TopologyOps.shape_uses_parent_name) so it visually reads as
## computed rather than hand-typed -- alpha-multiplies whatever color the item would otherwise use,
## matching this codebase's existing "dim via alpha, no new color constant" convention (e.g.
## ui/tool_button.gd's own dim).
func _name_color(base: Color) -> Color:
	if is_layer_border:
		return Color(base.r, base.g, base.b, base.a * 0.5)  # a derived/secondary item -- a generated Layer Border
	if _uses_parent_name_pattern:
		return Color(base.r, base.g, base.b, base.a * 0.6)
	return base


## A Layer Border's label draws in fake italic, reinforcing the dim gray of _name_color: the italic marks
## "generated" (its name stays user-editable). Built once, shared by every such item -- the slant MUST live
## in the x-axis' Y component: FreeType's outline space is Y-up and the engine feeds that component in as
## the matrix' xy term, so a positive value leans glyph tops right. Putting it on the y-axis' X component
## instead shears the glyphs vertically (taller, not slanted) -- verified against
## TextServer.font_get_glyph_size, which grows 21x25 -> 30x25 this way and 21x33 the other.
static var _italic_font: FontVariation


func _name_font(base: Font) -> Font:
	if not is_layer_border or base == null:
		return base
	if _italic_font == null:
		_italic_font = FontVariation.new()
		_italic_font.variation_transform = Transform2D(Vector2(1.0, 0.25), Vector2(0.0, 1.0), Vector2.ZERO)
	if _italic_font.base_font != base:
		_italic_font.base_font = base
	return _italic_font


func has_side_tag() -> bool:
	return _side_h != "" or _side_v != "" or _side_r != ""


## The badges' own explanation, joined in a fixed order (tint, component/instance, border, side tag,
## auto-named) -- the tooltip text, since there is no room for a label next to a glyph.
func _badge_tooltip() -> String:
	var t := "Tint target -- recolored per creature color variant at export" if _tint_target else ""
	if _border_excluded:
		t = "Excluded from its layer's border" if t == "" else t + " -- Excluded from its layer's border"
	if _is_shape_component:
		t = "Shape Component" if t == "" else t + " -- Shape Component"
	elif _is_shape_instance:
		t = "Shape Instance" if t == "" else t + " -- Shape Instance"
	if has_border:
		var border_label := "Border (hidden)" if _border_hidden else "Border"
		t = border_label if t == "" else t + " -- " + border_label
	if has_side_tag():
		var side_label := _side_label()
		t = side_label if t == "" else t + " " + side_label
	if _uses_parent_name_pattern:
		t = "auto-named" if t == "" else t + " auto-named"
	return t


## Human label for the tooltip -- joins whichever of the 3 axis tags are set (e.g. "Top Left",
## "Center", "Inner") -- see FaceData.side/side_v/side_r.
func _side_label() -> String:
	var parts := PackedStringArray()
	if _side_v != "":
		parts.append(_side_v.capitalize())
	if _side_h != "":
		parts.append(_side_h.capitalize())
	if _side_r != "":
		parts.append(_side_r.capitalize())
	return " ".join(parts)


## Compact badge text: first letter of each set axis, vertical-then-horizontal-then-radial order
## (e.g. "TL" for top-left, "I" for inner) -- a "center" on both the horizontal and vertical axis
## collapses to a single "C" instead of "CC".
func _side_badge_text() -> String:
	if _side_v == "center" and _side_h == "center":
		return "C"
	var t := ""
	if _side_v != "":
		t += _side_v.left(1).to_upper()
	if _side_h != "":
		t += _side_h.left(1).to_upper()
	if _side_r != "":
		t += _side_r.left(1).to_upper()
	return t


# --- Glyphs ---------------------------------------------------------------------
## A slash across `rect` (a row's thumbnail, a tile's art) -- "this shape is left out of its layer's
## border" -- under a dark stroke so it reads on any art. Draws nothing for an included shape.
func _draw_excluded_mark(rect: Rect2) -> void:
	if not _border_excluded:
		return
	var a := rect.position + Vector2(rect.size.x, 0.0)
	var b := rect.position + Vector2(0.0, rect.size.y)
	draw_line(a, b, Color(0.0, 0.0, 0.0, 0.6), 3.0)
	draw_line(a, b, ThemeProvider.COLOR_WARNING, 1.6)


## Small water-drop glyph (pointed top, round belly) marking a face tagged FaceData.tint_target --
## see .claude/docs/CREATURE_COLOR_VARIANTS.md.
func _draw_tint_badge(c: Vector2, r: float) -> void:
	var col := ThemeProvider.COLOR_ACCENT
	draw_circle(c + Vector2(0.0, r * 0.25), r * 0.75, col)
	var tri := PackedVector2Array([
		c + Vector2(0.0, -r * 1.3),
		c + Vector2(-r * 0.55, -r * 0.05),
		c + Vector2(r * 0.55, -r * 0.05),
	])
	draw_colored_polygon(tri, col)


## Small filled diamond marking a Shape Component master -- see ShapeComponentOps.is_shape_component /
## .claude/docs/COMPONENTS.md's "Shape Components" section. Same glyph as _Row._draw_component_badge.
func _draw_component_badge(c: Vector2, r: float) -> void:
	var col := ThemeProvider.COLOR_ACCENT
	var pts := PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0)])
	draw_colored_polygon(pts, col)


## Hollow diamond marking a Shape Instance -- filled center dot while locked (readonly), empty while
## unlocked (colors editable) -- see ShapeComponentOps.is_shape_instance/instance_unlocked.
func _draw_instance_badge(c: Vector2, r: float, unlocked: bool) -> void:
	var col := ThemeProvider.COLOR_ACCENT
	var pts := PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0), c + Vector2(0.0, -r)])
	draw_polyline(pts, col, 1.3)
	if not unlocked:
		draw_circle(c, r * 0.32, col)


## Whichever of the component/instance badges applies, centred on `c`.
func _draw_kind_badge(c: Vector2, r: float) -> void:
	if _is_shape_component:
		_draw_component_badge(c, r)
	elif _is_shape_instance:
		_draw_instance_badge(c, r, _shape_instance_unlocked)


## A small solid square inside an outlined one -- "a shape with a Border around it" -- marking a shape that
## owns a per-shape Border (`has_border`), dimmed while that Border is hidden. Draws nothing without one.
func _draw_border_badge(c: Vector2, r: float) -> void:
	if not has_border:
		return
	var col := ThemeProvider.COLOR_ACCENT
	if _border_hidden:
		col = Color(col.r, col.g, col.b, col.a * 0.4)
	draw_rect(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), col, false, 1.3)
	var inner := r * 0.45
	draw_rect(Rect2(c - Vector2(inner, inner), Vector2(inner, inner) * 2.0), col, true)


# --- Gestures -------------------------------------------------------------------
func _on_row_pressed() -> void:
	DebugLog.line("[layers] shape row pressed seed=%d" % seed_id)
	pressed.emit()


func _on_mouse_exited() -> void:
	_drag_marker = DROP_NONE
	super()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _drag_marker != DROP_NONE:
		_drag_marker = DROP_NONE
		queue_redraw()


## Starts a drag of this item: sets the preview, reports `drag_started`, returns the payload a layer
## row (move to layer) and a sibling item (reorder) both accept.
func _begin_drag() -> Variant:
	if is_inside_tree() and get_viewport().gui_is_dragging():  # a real drag; a direct call has none to preview
		var preview := Label.new()
		preview.text = _name
		preview.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
		set_drag_preview(preview)
	drag_started.emit()
	return {"shape_row": true, "layer_id": layer_id, "seed_id": seed_id}


## Whether `data` is a sibling item of the same layer (not this one) -- a reorder candidate.
func _is_reorder_payload(data: Variant) -> bool:
	if not (data is Dictionary) or not (data as Dictionary).has("shape_row"):
		return false
	var d := data as Dictionary
	return int(d["layer_id"]) == layer_id and int(d["seed_id"]) != seed_id


## Subclass hook: whether a drop at `at_position` lands BEFORE this item (above a row, left of a tile).
func _drop_before(_at_position: Vector2) -> bool:
	return true


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not _is_reorder_payload(data):
		return false
	_drag_marker = DROP_BEFORE if _drop_before(at_position) else DROP_AFTER
	queue_redraw()
	return true


func _drop_data(at_position: Vector2, data: Variant) -> void:
	var d := data as Dictionary
	var before := _drop_before(at_position)
	_drag_marker = DROP_NONE
	queue_redraw()
	reorder_drop.emit(int(d["layer_id"]), int(d["seed_id"]), layer_id, seed_id, before)
