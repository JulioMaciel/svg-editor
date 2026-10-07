class_name LineTool
extends Tool
## Line tool: a press-drag-release makes a straight 2-point Line (Figma's own gesture);
## click-click-click... chains anchors into an N-point open path, finished by clicking the
## last-placed point again, pressing Enter, or switching tools (Esc abandons instead). Each click/
## drag endpoint reuses/shares an existing vertex at that cell's position, same as every other
## creation tool. Wheel resizes the in-progress Line's outline width. Commits a real standalone open
## path (TopologyOps.add_line, .claude/docs/LINES.md) -- NOT the ribbon-shape face this tool used to
## commit (TopologyOps.add_line_shape/ribbon_loop_points, removed -- a Line is now a first-class
## live-resolved outline, the SHAPE_OUTLINES.md alternative to a derived-geometry Border, one feature over).
##
## Drag-vs-chain is decided ONLY on the very first point: on_pressed always just records the press
## point without appending it yet; on_dragged watches the live point for moving more than a small
## world-space epsilon away from the press point (world-space, not cell/pixel, so it works
## correctly under the decimal-grid toggle too) and switches into drag mode the first time that
## happens, previewing a straight 2-point line from press to cursor; on_released either commits that
## 2-point line (drag mode triggered) or, for a plain click, appends the press point as the chain's
## first anchor and falls into the click-chain behavior every subsequent press already had. Once the
## chain holds 1+ points, every further press is an unconditional "append a point" click -- Figma's
## own pen tool never lets you drag-extend an already-started chain either.
##
## Sticky defaults (width/colour/join/cap) live on `ctx.line_default_*`, ShapeOutlinePanel's own
## 3-touch-point pattern (field on ToolContext + SettingsKeys.UI_LINE_DEFAULT_* + loaded at boot in
## editor_shell._ready) -- but unlike ShapeOutlinePanel's controls, THIS tool's own scroll-resize gesture
## does NOT write them back (matching AddShapeTool's own `_half`/DEFAULT_HALF precedent: a transient
## per-session scroll adjustment, reset on deactivate, never persisted); only the Outline panel's own
## width/colour/join/cap controls (once armed on a selected Line, see ShapeOutlinePanel) actually change
## the sticky default. A fresh Line always starts at whatever `ctx.line_default_*` currently holds.
##
## Before any point is placed (and right after activating), hovering shows a short idle stub
## straddling the cursor -- a live "this is where/how wide a line would be" preview, same idiom
## AddShapeTool's ghost gives from the moment the tool is picked.
##
## The View Options decimal-grid toggle (CanvasView.is_pref_decimal_grid) switches point placement
## (and its live preview) to the 0.1 decimal grid, reading the canvas's live fractional cursor
## position instead of the pre-rounded whole cell -- same "read cursor_world() instead of the
## snapped cell" idiom EditTool's decimal-drag path uses.

const MAX_WIDTH := 32.0  # upper clamp for scroll-resizing
const DRAG_EPSILON := 0.05  # world-space (grid cells) -- press/drag noise below this stays a click

var _cells: Array[Vector2] = []
var _cursor_point := Vector2.ZERO
var _width: float = 1.0  # current preview/placement width in cells; scroll-adjusted, reseeded from ctx.line_default_width_px on (re)activate
var _press_pt := Vector2.ZERO
var _pressed := false  # a button is down and this press hasn't been resolved into a chain point yet
var _dragging := false  # this press crossed DRAG_EPSILON -- committed to the 2-point-drag gesture
var _modifier_override = null  # test seam: null = read CanvasView.is_pref_decimal_grid, true/false = forced result


func activate() -> void:
	_width = ctx.px_to_cells(ctx.line_default_width_px)
	if ctx.canvas != null:
		_cursor_point = _point_for(ctx.canvas.cursor_cell())
		_refresh_preview()


func deactivate() -> void:
	_finish_chain()
	_width = ctx.px_to_cells(ctx.line_default_width_px)


## Esc: abandon the in-progress chain (or an armed-but-not-yet-dragging press) without creating
## anything. Returns true when there was something to abandon.
func cancel() -> bool:
	var had_something := not _cells.is_empty() or _pressed
	_cells.clear()
	_pressed = false
	_dragging = false
	if ctx.canvas != null:
		ctx.canvas.clear_line_preview()
	return had_something


## Enter: commit the in-progress chain.
func confirm() -> void:
	_finish_chain()


func on_hover(cell: Vector2i) -> void:
	_cursor_point = _point_for(cell)
	_refresh_preview()


## First point of a fresh Line: just records the press -- on_dragged/on_released decide whether
## this becomes a 2-point drag or the first anchor of a click-chain. Mid-chain (1+ points already
## placed): an ordinary "append a point" click, same as before -- clicking the last-placed point
## again (incl. a double-click landing on the same cell) finishes the chain instead of adding a
## degenerate zero-length segment.
func on_pressed(cell: Vector2i, _additive: bool) -> void:
	var pt := _point_for(cell)
	if not _cells.is_empty():
		if pt == _cells[_cells.size() - 1]:
			_finish_chain()
			return
		_cells.append(pt)
		_refresh_preview()
		return
	_press_pt = pt
	_pressed = true
	_dragging = false


func on_dragged(cell: Vector2i) -> void:
	if not _pressed:
		return
	var pt := _point_for(cell)
	if not _dragging and pt.distance_to(_press_pt) > DRAG_EPSILON:
		_dragging = true
	if _dragging:
		_cursor_point = pt
		_refresh_drag_preview()


func on_released(cell: Vector2i) -> void:
	if not _pressed:
		return
	var pt := _point_for(cell)
	_pressed = false
	if _dragging:
		_dragging = false
		_commit_two_point(_press_pt, pt)
		return
	# Below the drag threshold the whole press-release reads as a plain click -- start the
	# click-chain with the press point (the cursor may have moved a hair since; the PRESS point is
	# what the user meant to place).
	_cells.append(_press_pt)
	_refresh_preview()


## Right-click: undo the last placed point.
func on_secondary(_cell: Vector2i) -> void:
	if _cells.is_empty():
		return
	_cells.remove_at(_cells.size() - 1)
	_refresh_preview()


## Wheel while previewing: widens/narrows the Line by 1 export pixel per notch (clamped to
## [1 px, MAX_WIDTH cells]) -- transient for this session only, see this file's own class doc.
func on_scroll(delta: int) -> void:
	var px := ctx.px_to_cells(1.0)
	_width = clampf(_width + float(delta) * px, px, MAX_WIDTH)
	_refresh_preview()


func _finish_chain() -> void:
	if _cells.size() >= 2:
		_commit(_cells)
	_cells.clear()
	_pressed = false
	_dragging = false
	if ctx.canvas != null:
		ctx.canvas.clear_line_preview()


func _commit_two_point(a: Vector2, b: Vector2) -> void:
	if a != b:
		_commit([a, b])
	if ctx.canvas != null:
		ctx.canvas.clear_line_preview()


func _commit(pts: Array[Vector2]) -> void:
	ctx.begin_change()
	var lid := TopologyOps.add_line(ctx.doc, pts, ctx.active_layer, _width, ctx.line_default_color, ctx.line_default_join, ctx.line_default_cap)
	ctx.end_change()
	# Keep the freshly-drawn Line inside the Layers panel's edit-focus scope, if one is active --
	# same reasoning as AddShapeTool: a stale focus snapshot has no way to know about ids that
	# didn't exist before this Line was drawn.
	if ctx.canvas != null and lid != -1:
		for v in ctx.doc.lines.get_line(lid).chain:
			ctx.canvas.add_edit_focus_vertex(int(v))
	DebugLog.line("[line] ln%d L%d pts=%d width=%s" % [lid, ctx.active_layer, pts.size(), DebugLog.num(_width)])
	if lid != -1:
		DebugLog.verbose_line("[line] chain=%s" % DebugLog.ids("v", Array(ctx.doc.lines.get_line(lid).chain)))


## Live ghost while chaining: the chain placed so far plus the current cursor point as a
## provisional last point -- or, with no points placed yet, a degenerate 2-point stub (the cursor
## point doubled) which renders as a short stub straddling it, so the tool always shows a preview
## matching the current width from the moment it's activated/hovered.
func _refresh_preview() -> void:
	if ctx.canvas == null:
		return
	var pts: Array[Vector2] = _cells.duplicate()
	if pts.is_empty():
		pts.append(_cursor_point)
	pts.append(_cursor_point)
	ctx.canvas.set_line_preview(PackedVector2Array(pts), _width, ctx.line_default_join, ctx.line_default_cap)


## Live ghost while dragging out the first point's 2-point line -- press point to current cursor.
func _refresh_drag_preview() -> void:
	if ctx.canvas == null:
		return
	ctx.canvas.set_line_preview(PackedVector2Array([_press_pt, _cursor_point]), _width, ctx.line_default_join, ctx.line_default_cap)


## This press/hover's point: whole-cell normally, or the live 0.1-cell fractional cursor position
## while the decimal grid toggle is on -- see _decimal_active.
func _point_for(cell: Vector2i) -> Vector2:
	if _decimal_active() and ctx.canvas != null:
		return (ctx.canvas.cursor_world() * 10.0).round() / 10.0
	return Vector2(cell)


func _decimal_active() -> bool:
	if _modifier_override != null:
		return _modifier_override
	return ctx.canvas != null and ctx.canvas.is_pref_decimal_grid()


## Test seam: forces _decimal_active()'s result instead of depending on the live
## CanvasView.is_pref_decimal_grid() state.
func set_modifier_override_for_test(v) -> void:
	_modifier_override = v
