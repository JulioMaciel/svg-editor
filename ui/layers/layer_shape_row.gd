class_name LayerShapeRow
extends ShapeItem
## One shape child row under an expanded layer row (a top-level layer, or a sub-layer -- a "Group"
## is a sub-layer, see CLAUDE.md "Groups are sub-layers"). Name indented one tree-depth step past its
## layer (chevron/name column only -- the eye toggle stays right-aligned at the same X as every other
## row, tree depth or not). A shape that carries a live outline wears a badge (`has_outline()`). Renameable
## (double-click, same PanelRow inline LineEdit as a layer row) and
## drag-to-reorder within its own layer (see ZOrderOps.reorder_shape). Dragged onto a DIFFERENT
## layer's own row instead moves the whole shape unit there (see LayerEditOps.move_shape_to_layer,
## `LayerRow.shape_layer_drop_requested`) -- the same path a drag into a "Group" sub-layer's own row
## uses, no special-casing needed. Not trash-deletable -- a shape is deleted via its geometry, not
## this row. Ctrl/shift-click toggles this row into LayersPanel's local multi-select set (for
## grouping, see `_is_active` reused as the "multi-selected" highlight) instead of selecting on
## canvas; right-click offers "Group" once ≥2 rows are multi-selected (see
## LayersPanel._on_shape_context), or the outline items ("Add Outline", "Remove Outline") for a
## lone selected row (see LayersShapeMenu._add_outline_items).
##
## The shared signals, state, glyphs and gestures live on `ShapeItem` (the grid view's `ShapeTile`
## extends it too); this class owns only the list geometry.

const EYE_W := 16.0
const NAME_X := 40.0  # where the icon starts (the name follows it, see _name_x)
const ICON_SIZE := 18.0  # the unit's thumbnail icon, left of the name (see ShapeItem.look)
const ICON_GAP := 6.0
const TINT_ICON_R := 5.0
const TINT_GAP := 6.0  # gap between the tint-target badge and the eye icon
const BADGE_ICON_R := 5.0
const BADGE_GAP := 6.0  # gap between the Shape Component/Instance badge and the tint-target badge slot
const SIDE_LABEL_W := 22.0  # widened to fit up to 3 axis-letters, e.g. "TLI" -- same idiom as FileSystemPanel's creature-facing letter badge
const SIDE_FONT_SIZE := 9
const SIDE_GAP := 6.0  # gap between the side-tag letters and the Shape Component/Instance badge slot, see _side_label_right_x
const _TREE_GUIDE_X0 := 12.0  # guide-line X for an indent-0 (top-level) row; a sub-layer's own indent shifts it right by exactly its indent, see _draw_tree_guide
const OUTLINE_BADGE_R := 5.0  # the live-outline badge (ShapeItem.has_outline), see _outline_badge_cx
const OUTLINE_BADGE_GAP := 6.0  # gap between the Outline badge and the Shape Component/Instance badge slot
const HOLE_BADGE_R := 5.0  # the hole-count badge (ShapeItem.has_holes), see _hole_badge_cx
const HOLE_BADGE_GAP := 6.0  # gap between the Hole badge and the Outline badge slot

var _indent := 0.0
var _is_last := true


## Extra indent (px) for a row nested one level deeper than usual (a sub-layer's own shapes).
func set_indent(v: float) -> void:
	_indent = v


## Whether this is the last row at its own sibling level (last shape under the layer) -- stops
## its tree-guide line at its own midpoint instead of running its full height, see
## _draw_tree_guide.
func set_is_last(v: bool) -> void:
	_is_last = v


## Right-aligned, same X regardless of tree depth -- only the name/chevron column indents.
func _eye_x() -> float:
	return size.x - TRASH_MARGIN - EYE_W


## Tint-target badge's own slot, left of the eye icon.
func _tint_cx() -> float:
	return _eye_x() - TINT_GAP - TINT_ICON_R


## The Shape Component/Instance badge's own slot, left of the tint-target badge slot -- same
## "always reserved, only drawn when relevant" convention as _tint_cx.
func _badge_cx() -> float:
	return _tint_cx() - TINT_ICON_R - BADGE_GAP - BADGE_ICON_R


## The Outline badge's own slot, left of the Shape Component/Instance badge slot -- same
## "always reserved, only drawn when relevant" convention as _tint_cx.
func _outline_badge_cx() -> float:
	return _badge_cx() - BADGE_ICON_R - OUTLINE_BADGE_GAP - OUTLINE_BADGE_R


## The Hole badge's own slot, left of the Outline badge slot -- same "always reserved, only drawn when relevant" convention.
func _hole_badge_cx() -> float:
	return _outline_badge_cx() - OUTLINE_BADGE_R - HOLE_BADGE_GAP - HOLE_BADGE_R


## The L/R side-tag letter's own slot (its right edge), left of the Hole badge slot -- same
## "always reserved, only drawn when relevant" convention as _tint_cx.
func _side_label_right_x() -> float:
	return _hole_badge_cx() - HOLE_BADGE_R - SIDE_GAP


## The eye, plus the badge slots up to the leftmost one this row
## actually draws -- the slots keep their fixed X, but the name only clears the used ones.
func _right_reserved_w() -> float:
	var widths: Array[float] = [TINT_GAP + TINT_ICON_R * 2.0, BADGE_GAP + BADGE_ICON_R * 2.0,
		OUTLINE_BADGE_GAP + OUTLINE_BADGE_R * 2.0, HOLE_BADGE_GAP + HOLE_BADGE_R * 2.0, SIDE_GAP + SIDE_LABEL_W]
	var drawn: Array[bool] = [_tint_target, _is_shape_component or _is_shape_instance, has_outline(), has_holes(), has_side_tag()]
	return EYE_W + PanelRow.reach_through_drawn(widths, drawn)


func _name_x() -> float:
	return NAME_X + ICON_SIZE + ICON_GAP + _indent


## The thumbnail icon's square, between the tree guide and the name -- also what the hover card
## answers to on a list row.
func icon_rect() -> Rect2:
	return Rect2(NAME_X + _indent, (size.y - ICON_SIZE) * 0.5, ICON_SIZE, ICON_SIZE)


func _font_size() -> int:
	return 15


func _draw_content(mid_y: float) -> void:
	# the row's name is already drawn in full/ellipsized -- a hover tooltip would just repeat it,
	# except when a badge is showing, where the tooltip is its own explanation
	tooltip_text = _badge_tooltip()
	_draw_tree_guide(mid_y)
	look.draw_icon(self, icon_rect(), (1.0 if _visible_on else TileLook.HIDDEN_ALPHA) * _preview_alpha)
	_draw_excluded_mark(icon_rect())
	_draw_eye(Vector2(_eye_x() + EYE_W * 0.5, mid_y), 6.0, _visible_on)
	if _tint_target:
		_draw_tint_badge(Vector2(_tint_cx(), mid_y), TINT_ICON_R)
	_draw_kind_badge(Vector2(_badge_cx(), mid_y), BADGE_ICON_R)
	_draw_outline_badge(Vector2(_outline_badge_cx(), mid_y), OUTLINE_BADGE_R)
	_draw_hole_badge(Vector2(_hole_badge_cx(), mid_y), HOLE_BADGE_R)
	if has_side_tag():
		_draw_side_badge(mid_y, _side_badge_text())
	if _drag_marker != DROP_NONE:
		var y := 0.0 if _drag_marker == DROP_BEFORE else size.y - 2.0
		draw_rect(Rect2(_name_x() - 4.0, y, size.x - _name_x(), 2.0), ThemeProvider.COLOR_ACCENT, true)


## Dashed "elbow" connecting this row up to its parent layer's own chevron column -- copied from
## `LayerRow`'s own copy (same duplicate-glyph-code precedent as _draw_eye). `_is_last` stops the
## vertical outline at this row's own midpoint instead of running its full height, so a run of
## siblings reads as one continuous line down to (but not past) the last one.
func _draw_tree_guide(mid_y: float) -> void:
	var t := ThemeProvider.COLOR_TEXT
	var col := Color(t.r, t.g, t.b, 0.25)
	var x := _TREE_GUIDE_X0 + _indent
	draw_dashed_line(Vector2(x, 0.0), Vector2(x, mid_y if _is_last else size.y), col, 1.0, 3.0)
	var elbow_end := icon_rect().position.x - 2.0
	draw_dashed_line(Vector2(x, mid_y), Vector2(elbow_end, mid_y), col, 1.0, 3.0)


func _eye_rect() -> Rect2:
	return Rect2(_eye_x(), 0.0, EYE_W, size.y)


## Compact multi-letter glyph marking an explicit side tag -- same idiom as FileSystemPanel's
## creature-facing badge letter. Explanation lives in the row's own tooltip_text.
func _draw_side_badge(mid_y: float, text: String) -> void:
	var font := get_theme_default_font()
	if font == null:
		return
	draw_string(font, Vector2(_side_label_right_x() - SIDE_LABEL_W, mid_y + 4.0), text,
		HORIZONTAL_ALIGNMENT_CENTER, SIDE_LABEL_W, SIDE_FONT_SIZE, ThemeProvider.COLOR_TEXT)


## Right-click on the eye icon specifically opens PreviewAlphaPopup instead of the normal shape
## context menu (checked first, same reasoning as LayerRow._pre_input) -- landing on the eye skips the
## implicit select a body right-click makes via _on_shape_context.
func _pre_input(mb: InputEventMouseButton) -> bool:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if _eye_rect().has_point(mb.position):
			preview_alpha_requested.emit(get_screen_position() + mb.position)
			return true
		context_requested.emit(get_screen_position() + mb.position)
		return true
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	if _eye_rect().has_point(mb.position):
		_eye_pressed(mb)
		return true
	return _modifier_click(mb)


func _get_drag_data(at_position: Vector2) -> Variant:
	if at_position.x < icon_rect().position.x or _eye_rect().has_point(at_position):
		return null  # dragging from the eye glyph shouldn't start a reorder
	return _begin_drag()


func _drop_before(at_position: Vector2) -> bool:
	return at_position.y < size.y * 0.5
