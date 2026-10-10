class_name SvgTreePanel
extends VBoxContainer
## The dock panel for an SVG-model document's node tree -- the counterpart of LayersPanel, and
## deliberately a SIBLING of it rather than a mode inside it. LayersPanel is ~1900 lines and 51
## signals of topology semantics (shapes, Layer Outlines, components and instances, three side-tag axes,
## the parent-name pattern), and none of it has any meaning against an SVG node tree. What the two
## genuinely share is row drawing, hover, the trash glyph and inline rename -- which both get from
## PanelRow.
##
## Pure view, same contract every other panel here follows: it emits intent signals and never
## touches the document. The shell mutates SvgTree (with the undo pair) and calls `refresh()`.
##
## Nesting is unlimited, unlike LayersPanel's one level of sub-layers, because SVG groups nest
## arbitrarily and refusing that would mean restructuring imported artwork just to display it.

signal selection_changed(ids: PackedInt32Array)
signal visibility_toggled(id: int)
signal lock_toggled(id: int)
## Named node_renamed, not renamed: Node already has a built-in `renamed` signal, and shadowing it
## fails to resolve at parse time.
signal node_renamed(id: int, new_name: String)
signal delete_requested(id: int)
signal raise_requested(id: int)
signal lower_requested(id: int)
signal group_requested(ids: PackedInt32Array)
signal ungroup_requested(id: int)
## Flatten a group instead of dissolving it: every descendant path moves up into the clicked group
## and every group inside it goes away. See SvgTreeController.ungroup_all.
signal ungroup_all_requested(id: int)
## Make Hole / Release Holes from a node row's menu -- .claude/docs/HOLES.md; SvgTreeController acts.
signal make_hole_requested(ids: PackedInt32Array)
signal release_holes_requested(ids: PackedInt32Array)
## Hovering a row -- preview that node (or, for a group, its whole subtree) on canvas, same
## per-element hover styling CanvasView already draws for a Layers panel row. See
## SvgTreeController.hover.
signal node_hover_requested(id: int)
signal node_hover_cleared

const INDENT_PX := 14.0

var _scroll: ScrollContainer
var _rows: VBoxContainer
var _empty: Label
var _tree: SvgTree = null
var _selected: Dictionary[int, bool] = {}
## Group ids the user has folded shut. Keyed by node id, so it resets naturally on a document switch
## (ids restart per document) -- same reasoning as CanvasView's own per-document caches.
var _collapsed: Dictionary[int, bool] = {}
var _menu: PopupMenu
var _menu_target := -1


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows)
	_empty = Label.new()
	_empty.text = "  Nothing here yet — paste SVG (Ctrl+Shift+V)."
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.visible = false
	add_child(_empty)

	_menu = PopupMenu.new()
	_menu.id_pressed.connect(_on_menu_id)
	add_child(_menu)


## Rebuilds every row from `tree`. `selected` is the live selection so rows can paint their own
## active state without the panel keeping a second copy that could drift.
func refresh(tree: SvgTree, selected: PackedInt32Array = PackedInt32Array()) -> void:
	_tree = tree
	_selected.clear()
	for id in selected:
		_selected[id] = true
	if _rows == null:
		return
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	if _tree == null or _tree.is_empty():
		_empty.visible = true
		return
	_empty.visible = false
	# Top of the panel is the TOP of the picture: SvgTree paints in document order (later = on top),
	# so the rows read in reverse, matching how every layer panel in every editor is oriented.
	var order := _tree.roots()
	for i in range(order.size() - 1, -1, -1):
		_add_rows(order[i], 0)
	_scroll_to_selected_row()


## Scrolls the panel so the first selected row is visible -- a canvas click otherwise left the
## panel's highlight scrolled off-screen. ensure_control_visible no-ops when already in view.
## Awaits a real frame first: rows were just add_child'd this same call, so a plain call_deferred
## fires before layout settles and reads a stale zero-height rect, yanking the scroll to 0 (this
## WAS a bug -- see ui/layers_panel.gd's twin fix).
func _scroll_to_selected_row() -> void:
	for child in _rows.get_children():
		if child is PanelRow and (child as PanelRow).is_row_active():
			_scroll_row_into_view(child)
			return


func _scroll_row_into_view(row: Control) -> void:
	await get_tree().process_frame
	if is_instance_valid(row) and is_instance_valid(_scroll):
		_scroll.ensure_control_visible(row)


func _add_rows(id: int, depth: int) -> void:
	var node := _tree.get_node(id)
	if node == null:
		return
	var row := _NodeRow.new(node, depth, _selected.has(id), _collapsed.get(id, false))
	row.pressed_with.connect(_on_row_pressed)
	row.eye_pressed.connect(func() -> void: visibility_toggled.emit(id))
	row.lock_pressed.connect(func() -> void: lock_toggled.emit(id))
	row.chevron_pressed.connect(func() -> void: _toggle_collapsed(id))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(id))
	row.rename_committed.connect(func(t: String) -> void: node_renamed.emit(id, t))
	row.context_requested.connect(func() -> void: _open_menu(id))
	row.mouse_entered.connect(func() -> void: node_hover_requested.emit(id))
	row.mouse_exited.connect(func() -> void: node_hover_cleared.emit())
	_rows.add_child(row)
	if node.is_group() and not _collapsed.get(id, false):
		var kids := node.children
		for i in range(kids.size() - 1, -1, -1):
			_add_rows(kids[i], depth + 1)


func _toggle_collapsed(id: int) -> void:
	_collapsed[id] = not _collapsed.get(id, false)
	refresh(_tree, _selected_ids())


func _on_row_pressed(id: int, additive: bool) -> void:
	if additive:
		if _selected.has(id):
			_selected.erase(id)
		else:
			_selected[id] = true
	else:
		_selected.clear()
		_selected[id] = true
	selection_changed.emit(_selected_ids())


func _selected_ids() -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in _selected:
		out.append(id)
	return out


func _open_menu(id: int) -> void:
	if _tree == null:
		return
	var node := _tree.get_node(id)
	if node == null:
		return
	_menu_target = id
	_menu.clear()
	_menu.add_item("Rename", 0)
	_menu.add_item("Raise", 1)
	_menu.add_item("Lower", 2)
	_menu.add_separator()
	_menu.add_item("Group Selection", 3)
	_menu.set_item_disabled(_menu.get_item_index(3), _selected.size() < 2)
	_menu.add_item("Ungroup", 4)
	_menu.set_item_disabled(_menu.get_item_index(4), not node.is_group())
	_menu.add_item("Ungroup All", 6)
	_menu.set_item_disabled(_menu.get_item_index(6), not node.is_group())
	_menu.add_separator()
	var targets := _hole_targets(id)
	_menu.add_item("Make Hole", 7)
	var make_why: String = SvgHoles.plan_make(_tree, targets)["refusal"]
	if make_why != "":
		_menu.set_item_disabled(_menu.get_item_index(7), true)
		_menu.set_item_tooltip(_menu.get_item_index(7), make_why)
	if SvgHoles.count(node) > 0:
		_menu.add_item("Release Holes", 8)
	_menu.add_separator()
	_menu.add_item("Delete", 5)
	_menu.position = Vector2i(get_global_mouse_position()) + get_window().position
	_menu.reset_size()
	_menu.popup()


## What a hole action on `id`'s row applies to: the whole selection when the row is part of it, else the row alone.
func _hole_targets(id: int) -> PackedInt32Array:
	if _selected.has(id):
		return _selected_ids()
	return PackedInt32Array([id])


func _on_menu_id(id: int) -> void:
	var target := _menu_target
	if target == -1:
		return
	match id:
		0:
			for row in _rows.get_children():
				if row is _NodeRow and (row as _NodeRow).node_id == target:
					(row as _NodeRow).begin_rename()
		1:
			raise_requested.emit(target)
		2:
			lower_requested.emit(target)
		3:
			group_requested.emit(_selected_ids())
		4:
			ungroup_requested.emit(target)
		5:
			delete_requested.emit(target)
		6:
			ungroup_all_requested.emit(target)
		7:
			make_hole_requested.emit(_hole_targets(target))
		8:
			release_holes_requested.emit(_hole_targets(target))


## One tree row. Glyph columns left to right: chevron (groups only), eye, lock, then the name; the
## trash lives in PanelRow's own right-hand column.
class _NodeRow extends PanelRow:
	signal pressed_with(id: int, additive: bool)
	signal eye_pressed
	signal lock_pressed
	signal chevron_pressed
	signal context_requested

	## No COLOR_TEXT_DIM in the theme; dimming by alpha is the idiom the panels already use for a
	## de-emphasised row (see PanelRow._name_color callers).
	const DIM_ALPHA := 0.45

	const CHEVRON_W := 12.0
	const EYE_W := 18.0
	const LOCK_W := 16.0
	const HOLE_BADGE_W := 18.0

	var node_id := -1
	var _depth := 0
	var _visible_flag := true
	var _locked := false
	var _is_group := false
	var _collapsed := false
	var _swatch := Color.TRANSPARENT
	var _holes := 0  ## SvgHoles.count -- the hole badge's state

	func _init(node: SvgNode, depth: int, active: bool, collapsed: bool) -> void:
		super()
		node_id = node.id
		_depth = depth
		_visible_flag = node.visible
		_locked = node.locked
		_is_group = node.is_group()
		_collapsed = collapsed
		_is_active = active
		_holes = SvgHoles.count(node)
		_name = node.name if not node.name.is_empty() else ("Group" if _is_group else "Path")
		# A path's own fill is the fastest way to tell two similar rows apart; a group has no paint.
		if not _is_group and not node.fill_none:
			_swatch = node.gradient.stops[node.gradient.stops.size() - 1].color if node.gradient != null and not node.gradient.stops.is_empty() else node.fill

	func _indent() -> float:
		return 4.0 + float(_depth) * INDENT_PX

	## The hole badge sits just left of the trash column; the name clears it while it shows.
	func _right_reserved_w() -> float:
		return HOLE_BADGE_W if _holes > 0 else 0.0

	## A solid square with an empty square cut out of it, the Layers panel's hole badge.
	func _draw_hole_badge(c: Vector2) -> void:
		var col := ThemeProvider.COLOR_ACCENT
		var r := 5.0
		var t := r * 0.55
		var o := c - Vector2(r, r)
		draw_rect(Rect2(o, Vector2(r * 2.0, t)), col)
		draw_rect(Rect2(o + Vector2(0.0, r * 2.0 - t), Vector2(r * 2.0, t)), col)
		draw_rect(Rect2(o + Vector2(0.0, t), Vector2(t, r * 2.0 - t * 2.0)), col)
		draw_rect(Rect2(o + Vector2(r * 2.0 - t, t), Vector2(t, r * 2.0 - t * 2.0)), col)

	func _name_x() -> float:
		return _indent() + CHEVRON_W + EYE_W + LOCK_W + 8.0

	## A hidden or locked row reads dimmer, the same cue LayersPanel uses for a computed name.
	func _name_color(base: Color) -> Color:
		if not _visible_flag or _locked:
			return Color(base.r, base.g, base.b, base.a * 0.5)
		return base

	func _chevron_rect() -> Rect2:
		return Rect2(_indent(), 0.0, CHEVRON_W, size.y)

	func _eye_rect() -> Rect2:
		return Rect2(_indent() + CHEVRON_W, 0.0, EYE_W, size.y)

	func _lock_rect() -> Rect2:
		return Rect2(_indent() + CHEVRON_W + EYE_W, 0.0, LOCK_W, size.y)

	## Glyph columns claim the press before PanelRow's own trash/rename/select handling.
	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit()
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _is_group and _chevron_rect().has_point(mb.position):
			chevron_pressed.emit()
			return true
		if _eye_rect().has_point(mb.position):
			eye_pressed.emit()
			return true
		if _lock_rect().has_point(mb.position):
			lock_pressed.emit()
			return true
		return false

	func _on_row_pressed() -> void:
		pressed_with.emit(node_id, Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL))

	func _draw_content(mid_y: float) -> void:
		var col := ThemeProvider.COLOR_TEXT
		if _is_group:
			var cx := _chevron_rect().get_center()
			var pts := PackedVector2Array()
			if _collapsed:
				pts = PackedVector2Array([cx + Vector2(-3, -4), cx + Vector2(3, 0), cx + Vector2(-3, 4)])
			else:
				pts = PackedVector2Array([cx + Vector2(-4, -2), cx + Vector2(4, -2), cx + Vector2(0, 3)])
			draw_colored_polygon(pts, col)
		_draw_eye(_eye_rect().get_center(), _visible_flag)
		if _locked:
			_draw_lock(_lock_rect().get_center())
		if _holes > 0:
			_draw_hole_badge(Vector2(size.x - TRASH_MARGIN - TRASH_W - HOLE_BADGE_W * 0.5, mid_y))
			tooltip_text = "%s -- %d hole%s" % [_name, _holes, "" if _holes == 1 else "s"]
		if _swatch.a > 0.0:
			var sw := Rect2(_name_x() - 6.0, mid_y - 4.0, 0.0, 0.0)
			sw.position.x = _lock_rect().end.x + 2.0
			sw.size = Vector2(8, 8)
			draw_rect(sw, Color(_swatch.r, _swatch.g, _swatch.b, 1.0), true)
			draw_rect(sw, _dim(), false, 1.0)

	func _dim() -> Color:
		var c := ThemeProvider.COLOR_TEXT
		return Color(c.r, c.g, c.b, c.a * DIM_ALPHA)


	func _draw_eye(c: Vector2, on: bool) -> void:
		var col := ThemeProvider.COLOR_TEXT if on else _dim()
		draw_arc(c, 5.0, PI * 0.15, PI * 0.85, 10, col, 1.2)
		draw_arc(c, 5.0, PI * 1.15, PI * 1.85, 10, col, 1.2)
		if on:
			draw_circle(c, 1.8, col)
		else:
			draw_line(c + Vector2(-5, 4), c + Vector2(5, -4), col, 1.2)

	func _draw_lock(c: Vector2) -> void:
		var col := _dim()
		draw_rect(Rect2(c.x - 3.5, c.y - 1.0, 7.0, 6.0), col, false, 1.2)
		draw_arc(c + Vector2(0, -1), 2.5, PI, TAU, 8, col, 1.2)
