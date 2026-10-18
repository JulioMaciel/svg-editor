class_name LayerRow
extends PanelRow
## One layer row: chevron + name on the left (indent depth 0 of the tree), right-aligned eye/lock
## glyphs, drag-to-reorder -- layered on the shared PanelRow idiom (hover/active painting,
## hover-only trash, double-click inline rename).

signal selected
signal toggled_visible(on: bool)
## Ctrl+click on the eye -- see LayersPanel.visibility_solo_requested. Flips nothing locally.
signal solo_requested
signal toggled_lock(on: bool)
signal reorder_drop(dragged_id: int, target_id: int, before: bool)
## A LayerShapeRow from a DIFFERENT layer was dropped directly on this layer row (not on one of its
## shape children) -- moves the whole shape unit onto this layer, see LayerRow.shape_layer_drop_requested.
signal shape_layer_drop_requested(seed_id: int)
signal context_requested(screen_pos: Vector2)
## Right-click landed on the eye icon specifically -- see LayersPanel.layer_preview_alpha_requested.
signal preview_alpha_requested(screen_pos: Vector2)
signal chevron_toggled
signal multi_toggle_requested
## Shift-click -- range-select every row between the panel's current anchor and this one, see
## LayersSelection.range_select.
signal range_select_requested
signal hover_entered
signal hover_exited
## A click on the Layer Outline badge -- see LayersPanel.layer_outline_settings_requested. Selects nothing.
signal layer_outline_badge_pressed

const CHEVRON_X := 6.0
const CHEVRON_W := 14.0
const NAME_X := 24.0  # where the composite icon starts (the name follows it, see _name_x)
const ICON_SIZE := 18.0
const ICON_GAP := 6.0
const ICON_W := 18.0
const DOT_GAP := 6.0  # gap between the color-tag dot and the eye icon, see _dot_cx
const DOT_R := 6.0
const BADGE_ICON_R := 5.0
const BADGE_GAP := 6.0  # gap between the Component/Instance badge and the color-tag dot slot, see _badge_cx
const SIDE_LABEL_W := 22.0  # widened to fit up to 3 axis-letters, e.g. "TLI" -- same idiom as FileSystemPanel's creature-facing letter badge
const SIDE_FONT_SIZE := 9
const SIDE_GAP := 6.0  # gap between the side-tag letters and the Component/Instance badge slot, see _side_cx
const LAYER_OUTLINE_BADGE_R := 5.0  # the Layer Outline badge, see _layer_outline_badge_cx
const LAYER_OUTLINE_BADGE_GAP := 6.0  # gap between the Layer Outline badge and the Component/Instance badge slot
const Z_LABEL_W := 22.0  # the sub-layer z-index label in front of the name, e.g. "z2", see _name_x
enum { DROP_NONE, DROP_BEFORE, DROP_AFTER }

var layer_id := -1
var _visible_on := true
var _locked := false
var _preview_alpha := 1.0  # app-only, see LayersPanel._layer_preview_alpha
var _drag_marker := DROP_NONE
## Accent-outlines the row while a cross-layer shape drag hovers over it.
var _drop_hover := false
var _color_tag := Color(0, 0, 0, 0)
var _has_shapes := false
var _shape_expanded := false
var _is_component := false  # see ComponentOps.is_component / .claude/docs/COMPONENTS.md
var _is_instance_root := false  # see ComponentOps.is_instance
var _instance_unlocked := false  # only meaningful when _is_instance_root
var _side_h := ""  # horizontal axis: "", "left", "center", "right" -- see LayerData.side
var _side_v := ""  # vertical axis: "", "top", "center", "bottom" -- see LayerData.side_v
var _side_r := ""  # radial axis: "", "inner", "outer" -- see LayerData.side_r
## What this layer's Layer Outline is in a few words ("0.3 u", `OutlineRecipe.summary`), "" = it has
## none -- the badge is drawn only while this is set, see set_layer_outline.
var _layer_outline_tip := ""
## Extra indent (px) for a sub-layer row, one tree-depth step past a top-level layer -- see
## LayersPanel._SUBLAYER_INDENT. 0 for a top-level row.
var _indent := 0.0
## A sub-layer's Z-index in the whole layer stack (1 = bottom) and how many layers there are; `_stack_z` 0 =
## nothing to show (a top-level layer), see set_stack_z.
var _stack_z := 0
var _stack_n := 0


func setup(id: int, l_name: String, vis: bool, locked: bool, active: bool, color_tag: Color = Color(0, 0, 0, 0), has_shapes: bool = false, expanded: bool = false,
		is_component: bool = false, is_instance_root: bool = false, instance_unlocked: bool = false, side_h: String = "", side_v: String = "", side_r: String = "") -> void:
	layer_id = id
	_name = l_name
	_visible_on = vis
	_locked = locked
	_is_active = active
	_color_tag = color_tag
	_has_shapes = has_shapes
	_shape_expanded = expanded
	_is_component = is_component
	_is_instance_root = is_instance_root
	_instance_unlocked = instance_unlocked
	_side_h = side_h
	_side_v = side_v
	_side_r = side_r


func set_indent(v: float) -> void:
	_indent = v


## `summary` is the layer's outline recipe in words while it HAS an outline (the badge shows and its tooltip
## says so), "" while it has none.
func set_layer_outline(summary: String) -> void:
	_layer_outline_tip = summary
	queue_redraw()


## `z` is this sub-layer's Z-index among all `count` layers (1 = bottom), 0 = show none.
func set_stack_z(z: int, count: int) -> void:
	_stack_z = z
	_stack_n = count
	queue_redraw()


## The z-index label's explanation; "" while the row shows none.
func z_tooltip() -> String:
	if _stack_z <= 0:
		return ""
	return "Z-index %d of %d (1 = bottom)" % [_stack_z, _stack_n]


func has_layer_outline() -> bool:
	return not _layer_outline_tip.is_empty()


## The badge's explanation ("Layer Outline: 0.3 u -- click to edit"); "" while the layer has no outline.
func layer_outline_tooltip() -> String:
	return "Layer Outline: %s -- click to edit" % _layer_outline_tip if has_layer_outline() else ""


## Where the name starts -- past the sub-layer's "z2" label (`_draw_z_badge`) while it shows one.
func _name_x() -> float:
	return NAME_X + ICON_SIZE + ICON_GAP + _indent + (Z_LABEL_W if _stack_z > 0 else 0.0)


## The layer's composite icon: every unit and Line of the layer (and its sub-layers) in paint order,
## each `{"art", "bbox", "lum", "area"}` from the thumbnail cache -- see LayersPanel._thumb.fill_layer_icon.
## `pending` = some of its units are still building.
var _icon_parts: Array[Dictionary] = []
var _icon_pending := false


func set_icon(parts: Array[Dictionary], pending: bool) -> void:
	_icon_parts = parts
	_icon_pending = pending
	queue_redraw()


func icon_parts() -> Array[Dictionary]:
	return _icon_parts


func icon_rect() -> Rect2:
	return Rect2(NAME_X + _indent, (size.y - ICON_SIZE) * 0.5, ICON_SIZE, ICON_SIZE)


func _draw_icon() -> void:
	if _icon_parts.is_empty() and not _icon_pending:
		return  # an empty layer: nothing to picture
	var r := icon_rect()
	draw_rect(r, ThumbnailPainter.well_color(ThumbnailPainter.mean_lum(_icon_parts)))
	if ThumbnailPainter.union_bbox(_icon_parts).has_area():
		ThumbnailPainter.draw_arts(self, _icon_parts, r.grow(-1.0), 1.0 if _visible_on else TileLook.HIDDEN_ALPHA)
	elif _icon_pending:
		ThumbnailPainter.draw_placeholder(self, r)


func _font_size() -> int:
	return 15


func _show_trash() -> bool:
	return false  # delete moved to the right-click "Delete Layer" context-menu item, 2026-08-07


func _on_mouse_exited() -> void:
	_drag_marker = DROP_NONE
	_drop_hover = false
	super()
	hover_exited.emit()


func _on_mouse_entered() -> void:
	super()
	hover_entered.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and (_drag_marker != DROP_NONE or _drop_hover):
		_drag_marker = DROP_NONE
		_drop_hover = false
		queue_redraw()


func _draw_content(mid_y: float) -> void:
	tooltip_text = ""  # the row's name is already drawn in full/ellipsized -- a hover tooltip just repeats it, except for a Component/Instance badge below
	if _indent > 0.0:
		_draw_tree_guide(mid_y)
	if _has_shapes:
		_draw_chevron(Vector2(CHEVRON_X + _indent, mid_y - 3.0), 3.0, _shape_expanded)
	_draw_icon()
	_draw_eye(Vector2(_eye_x() + ICON_W * 0.5, mid_y), 6.0)
	_draw_lock(Vector2(_lock_x() + ICON_W * 0.5, mid_y), 6.0)
	if _color_tag.a > 0.001:
		draw_circle(Vector2(_dot_cx(), mid_y), DOT_R, _color_tag)
		draw_arc(Vector2(_dot_cx(), mid_y), DOT_R, 0.0, TAU, 16, Color(0.0, 0.0, 0.0, 0.55), 1.2)
	if _is_component:
		tooltip_text = "Component"
		_draw_component_badge(Vector2(_badge_cx(), mid_y))
	elif _is_instance_root:
		tooltip_text = "Instance -- " + ("unlocked (colors editable)" if _instance_unlocked else "locked (readonly)")
		_draw_instance_badge(Vector2(_badge_cx(), mid_y), _instance_unlocked)
	if has_layer_outline():
		var outline_text := layer_outline_tooltip()
		tooltip_text = outline_text if tooltip_text == "" else tooltip_text + " -- " + outline_text
		_draw_layer_outline_badge(Vector2(_layer_outline_badge_cx(), mid_y))
	if _side_h != "" or _side_v != "" or _side_r != "":
		var side_label := _side_label()
		tooltip_text = side_label if tooltip_text == "" else tooltip_text + " -- " + side_label
		_draw_side_badge(mid_y, _side_badge_text())
	if _stack_z > 0:
		var z_text := z_tooltip()
		tooltip_text = z_text if tooltip_text == "" else tooltip_text + " -- " + z_text
		_draw_z_badge(mid_y)
	if _drag_marker != DROP_NONE:
		var y := 0.0 if _drag_marker == DROP_BEFORE else size.y - 2.0
		draw_rect(Rect2(_name_x() - 4.0, y, size.x - _name_x(), 2.0), ThemeProvider.COLOR_ACCENT, true)
	if _drop_hover:
		draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_ACCENT, false, 2.0)


## A sub-layer row's own connector up to its top-level parent's chevron column -- same dashed-
## elbow idiom as LayerShapeRow's own copy (see the chevron-drawing precedent above for why a
## same-file duplicate beats a shared helper across these nested classes). Always drawn to the
## row's own full height (no "_is_last" stop-short) since a top-level layer row has no
## sibling-run concept the way shape rows do.
func _draw_tree_guide(mid_y: float) -> void:
	var t := ThemeProvider.COLOR_TEXT
	var col := Color(t.r, t.g, t.b, 0.25)
	var x := CHEVRON_X - 4.0 + _indent * 0.5
	draw_dashed_line(Vector2(x, 0.0), Vector2(x, size.y), col, 1.0, 3.0)
	draw_dashed_line(Vector2(x, mid_y), Vector2(icon_rect().position.x - 2.0, mid_y), col, 1.0, 3.0)


## See LayersPanel.set_layer_preview_alpha's doc -- app-only, purely a draw-time dim of the eye
## glyph itself, not a model mutation.
func set_preview_alpha(v: float) -> void:
	_preview_alpha = v
	queue_redraw()


func _draw_eye(c: Vector2, r: float) -> void:
	PanelRow.draw_eye_glyph(self, c, r, _visible_on, _preview_alpha)


func _draw_lock(c: Vector2, r: float) -> void:
	var t := ThemeProvider.COLOR_TEXT
	var col := t if _locked else Color(t.r, t.g, t.b, 0.35)
	var bw := r * 1.3
	var bh := r * 1.0
	var body := Rect2(c.x - bw * 0.5, c.y - bh * 0.1, bw, bh)
	draw_rect(body, col, false, 1.3)
	var sr := r * 0.6
	if _locked:
		draw_arc(Vector2(c.x, body.position.y), sr, PI, TAU, 12, col, 1.3)
	else:
		draw_arc(Vector2(c.x + sr * 0.45, body.position.y - sr * 0.3), sr, PI * 0.9, TAU * 0.8, 12, col, 1.3)


## Eye/lock sit right-aligned, flush against the row's right edge (just TRASH_MARGIN of
## clearance) -- always at the same X regardless of tree depth (only the name/chevron column
## indents). No trash slot to sit left of anymore (2026-08-07 -- the old hover-only trash glyph
## is gone, delete moved to the right-click menu, see _show_trash); these used to also reserve
## TRASH_W to its left, leaving a dead gap once trash stopped drawing there, so that reservation
## is dropped and the color-tag dot got its own slot instead (see _dot_cx).
func _eye_x() -> float:
	return size.x - TRASH_MARGIN - ICON_W * 2.0


func _lock_x() -> float:
	return size.x - TRASH_MARGIN - ICON_W


func _eye_rect() -> Rect2:
	return Rect2(_eye_x(), 0.0, ICON_W, size.y)


## Overrides the plain `tooltip_text` (set per-row in _draw_content, e.g. the Component/Instance/
## side badges below) with a hint specific to the eye icon while the mouse sits over it -- native
## Godot hover tooltip, not a custom Control, see PreviewAlphaPopup.
func _get_tooltip(at_position: Vector2) -> String:
	if _eye_rect().has_point(at_position):
		return PanelRow.eye_hint(true)
	return tooltip_text


func _lock_rect() -> Rect2:
	return Rect2(_lock_x(), 0.0, ICON_W, size.y)


## The color-tag dot's own slot, left of the eye icon -- always shown when a tag is set (no
## longer hover-gated: that used to dodge the hover-only trash glyph sharing the same spot, but
## trash doesn't draw there anymore either way, see _draw_content).
func _dot_cx() -> float:
	return _eye_x() - DOT_GAP - DOT_R


## The Component/Instance badge's own slot, left of the color-tag dot slot -- same "always
## reserved, only drawn when relevant" convention as _dot_cx (see _right_reserved_w).
func _badge_cx() -> float:
	return _dot_cx() - DOT_R - BADGE_GAP - BADGE_ICON_R


## The Layer Outline badge's own slot, left of the Component/Instance badge slot -- the same "always
## reserved, only drawn when relevant" convention (see _right_reserved_w).
func _layer_outline_badge_cx() -> float:
	return _badge_cx() - BADGE_ICON_R - LAYER_OUTLINE_BADGE_GAP - LAYER_OUTLINE_BADGE_R


## The badge's click target: its own slot, the row's full height.
func _layer_outline_badge_rect() -> Rect2:
	return Rect2(_layer_outline_badge_cx() - LAYER_OUTLINE_BADGE_R - 2.0, 0.0, LAYER_OUTLINE_BADGE_R * 2.0 + 4.0, size.y)


## The L/R side-tag letter's own slot (its right edge), left of the Layer Outline badge slot -- same
## "always reserved, only drawn when relevant" convention as _dot_cx (see _right_reserved_w).
func _side_label_right_x() -> float:
	return _layer_outline_badge_cx() - LAYER_OUTLINE_BADGE_R - SIDE_GAP


## "z2" in the accent colour, directly in front of the name -- the sub-layer's z-index among its siblings.
## It sits left of the name rather than in a right-hand slot because the right-hand slots are reserved
## through every slot to their right (`_right_reserved_w`), which would squeeze the name. The
## explanation is the row's tooltip_text (set in _draw_content), like every other badge.
func _draw_z_badge(mid_y: float) -> void:
	var font := get_theme_default_font()
	if font == null:
		return
	draw_string(font, Vector2(_name_x() - Z_LABEL_W, mid_y + 4.0), "z%d" % _stack_z,
		HORIZONTAL_ALIGNMENT_LEFT, Z_LABEL_W, SIDE_FONT_SIZE + 1, ThemeProvider.COLOR_ACCENT)


func _trash_reserved_w() -> float:
	return 0.0  # no trash column (see _show_trash): the eye/lock sit at TRASH_MARGIN


## The eye + lock, plus the badge slots up to the leftmost one this row actually draws -- the slots keep
## their fixed X, but the name only clears the used ones.
func _right_reserved_w() -> float:
	var widths: Array[float] = [DOT_GAP + DOT_R * 2.0, BADGE_GAP + BADGE_ICON_R * 2.0,
		LAYER_OUTLINE_BADGE_GAP + LAYER_OUTLINE_BADGE_R * 2.0, SIDE_GAP + SIDE_LABEL_W]
	var drawn: Array[bool] = [_color_tag.a > 0.001, _is_component or _is_instance_root, has_layer_outline(),
		_side_h != "" or _side_v != "" or _side_r != ""]
	return ICON_W * 2.0 + PanelRow.reach_through_drawn(widths, drawn)


## A ring around a solid core -- "a rim round the art" -- marking a layer that has a Layer Outline (the
## toolbar button's glyph, small). Explanation lives in the row's own tooltip_text (set in
## _draw_content) since there's no room for a label here; the per-shape Outline badge is a square.
func _draw_layer_outline_badge(c: Vector2) -> void:
	var col := ThemeProvider.COLOR_ACCENT
	draw_arc(c, LAYER_OUTLINE_BADGE_R - 0.8, 0.0, TAU, 16, col, 1.6)
	draw_circle(c, LAYER_OUTLINE_BADGE_R * 0.38, col)


## Small filled diamond marking a Component master row -- see ComponentOps.is_component /
## .claude/docs/COMPONENTS.md. Explanation lives in the row's own tooltip_text (set in
## _draw_content) since there's no room for a label here.
func _draw_component_badge(c: Vector2) -> void:
	var col := ThemeProvider.COLOR_ACCENT
	var r := BADGE_ICON_R
	var pts := PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0)])
	draw_colored_polygon(pts, col)


## Human label for the row's own tooltip -- joins whichever of the 3 axis tags are set (e.g.
## "Top Left", "Center", "Inner") -- see LayerData.side/side_v/side_r.
func _side_label() -> String:
	var parts := PackedStringArray()
	if _side_v != "":
		parts.append(_side_v.capitalize())
	if _side_h != "":
		parts.append(_side_h.capitalize())
	if _side_r != "":
		parts.append(_side_r.capitalize())
	return " ".join(parts)


## Compact badge text: first letter of each set axis, vertical-then-horizontal-then-radial
## order (e.g. "TL" for top-left, "I" for inner) -- a "center" on both the horizontal and
## vertical axis collapses to a single "C" instead of "CC".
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


## Compact multi-letter glyph marking an explicit side tag -- same idiom as FileSystemPanel's
## creature-facing badge letter. Explanation lives in the row's own tooltip_text (set in
## _draw_content) since there's no room for a label here.
func _draw_side_badge(mid_y: float, text: String) -> void:
	var font := get_theme_default_font()
	if font == null:
		return
	draw_string(font, Vector2(_side_label_right_x() - SIDE_LABEL_W, mid_y + 4.0), text,
		HORIZONTAL_ALIGNMENT_CENTER, SIDE_LABEL_W, SIDE_FONT_SIZE, ThemeProvider.COLOR_TEXT)


## Hollow diamond marking an Instance root row -- filled center dot while locked (readonly),
## empty while unlocked (colors editable) -- see ComponentOps.is_instance/instance_unlocked.
func _draw_instance_badge(c: Vector2, unlocked: bool) -> void:
	var col := ThemeProvider.COLOR_ACCENT
	var r := BADGE_ICON_R
	var pts := PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0), c + Vector2(0.0, -r)])
	draw_polyline(pts, col, 1.3)
	if not unlocked:
		draw_circle(c, r * 0.32, col)


func _chevron_rect() -> Rect2:
	return Rect2(CHEVRON_X - 4.0 + _indent, 0.0, CHEVRON_W, size.y)


## Same 3-point-triangle chevron as FileSystemPanel's folder rows (copied, not shared, to keep
## this a same-file change): rotated between pointing down (expanded) and right (collapsed).
func _draw_chevron(origin: Vector2, r: float, is_expanded: bool) -> void:
	var col := ThemeProvider.COLOR_TEXT
	var pts := PackedVector2Array()
	if is_expanded:
		pts.append(origin + Vector2(0.0, r * 0.5))
		pts.append(origin + Vector2(r * 1.6, r * 0.5))
		pts.append(origin + Vector2(r * 0.8, r * 1.8))
	else:
		pts.append(origin + Vector2(r * 0.4, 0.0))
		pts.append(origin + Vector2(r * 0.4, r * 2.0))
		pts.append(origin + Vector2(r * 1.8, r * 1.0))
	draw_colored_polygon(pts, col)


## Eye/lock/chevron hit-rects get first shot so toggling them doesn't also select/drag the row. A
## right-click on the eye icon specifically opens PreviewAlphaPopup instead of the row's normal
## context menu (checked first, since it's a narrower rect within the row this right-click branch
## would otherwise always win); right-click anywhere else on the row opens the layer actions
## context menu as before (checked before the left-button-only eye/lock/chevron logic below).
func _pre_input(mb: InputEventMouseButton) -> bool:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if _eye_rect().has_point(mb.position):
			preview_alpha_requested.emit(get_screen_position() + mb.position)
			return true
		context_requested.emit(get_screen_position() + mb.position)
		return true
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	if has_layer_outline() and _layer_outline_badge_rect().has_point(mb.position):
		layer_outline_badge_pressed.emit()  # opens the settings panel; never selects or drags the row
		return true
	if _eye_rect().has_point(mb.position):
		if mb.ctrl_pressed:
			solo_requested.emit()
			return true
		_visible_on = not _visible_on
		toggled_visible.emit(_visible_on)
		queue_redraw()
		return true
	if _lock_rect().has_point(mb.position):
		_locked = not _locked
		toggled_lock.emit(_locked)
		queue_redraw()
		return true
	if _has_shapes and _chevron_rect().has_point(mb.position):
		chevron_toggled.emit()
		return true
	if mb.shift_pressed:
		range_select_requested.emit()
		return true
	if mb.ctrl_pressed:
		multi_toggle_requested.emit()
		return true
	return false


## Grab-on-press, like the canvas tools: a press selects (and may become a drag).
func _on_row_pressed() -> void:
	selected.emit()


func _get_drag_data(at_position: Vector2) -> Variant:
	if at_position.x < icon_rect().position.x or _trash_rect().has_point(at_position) \
			or _eye_rect().has_point(at_position) or _lock_rect().has_point(at_position) \
			or (has_layer_outline() and _layer_outline_badge_rect().has_point(at_position)):
		return null  # dragging from the chevron/eye/lock/badge glyphs shouldn't start a reorder
	var preview := Label.new()
	preview.text = _name
	preview.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	set_drag_preview(preview)
	return {"layer_row_id": layer_id}


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary):
		_drop_hover = false
		return false
	var d := data as Dictionary
	if d.has("shape_row"):
		if int(d["layer_id"]) == layer_id:
			_drop_hover = false
			return false  # already on this layer -- drop onto a shape row to reorder instead
		_drop_hover = true
		queue_redraw()
		return true
	_drop_hover = false
	if not d.has("layer_row_id"):
		return false
	if int(d["layer_row_id"]) == layer_id:
		return false
	_drag_marker = DROP_BEFORE if at_position.y < size.y * 0.5 else DROP_AFTER
	queue_redraw()
	return true


func _drop_data(at_position: Vector2, data: Variant) -> void:
	var d := data as Dictionary
	if d.has("shape_row"):
		_drop_hover = false
		queue_redraw()
		shape_layer_drop_requested.emit(int(d["seed_id"]))
		return
	var before := at_position.y < size.y * 0.5
	_drag_marker = DROP_NONE
	queue_redraw()
	reorder_drop.emit(int(d["layer_row_id"]), layer_id, before)
