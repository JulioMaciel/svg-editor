class_name PaintTool
extends Tool
## Paint tool — recolors existing entities with the current paint color, or (Gradient brush) paints
## a FaceGradient onto a face. Click a face to set its fill; click an edge to set its stroke
## (Vertices have no color; clicking one is a no-op. Gradients are faces-only — an edge hit always
## stays flat). Each paint is its own undo step.
##
## Also owns all of a gradient face's on-canvas interaction, Figma-style:
## - p0/p1 axis handle drag (HANDLE state, unchanged from before) repositions the whole axis.
## - Dragging an existing stop marker (STOP state) changes its offset along the axis.
## - Clicking an existing stop marker with NO drag emits stop_color_edit_requested — the shell
##   opens a plain color-picker popup for just that stop (PaintTool never owns popups itself).
## - Clicking empty space on the axis line inserts a new stop there (color interpolated from the
##   gradient at that point) and immediately starts dragging its offset, one undo step, mirroring
##   EditTool's "Vertex mode: press edge -> insert vertex, drag it" gesture.
## - Right-click on a stop marker removes it (mirrors right-click-dissolve-vertex/
##   right-click-straighten-curve elsewhere in this app); no-op below 2 stops.

signal stop_color_edit_requested(face_id: int, stop_idx: int)
## A color was actually committed to the model (flat face fill, pattern face fill, or edge
## stroke) — NOT gradients, which are multi-stop and don't reduce to one "last used" swatch. The
## shell uses this to feed the color bar's recent-colors history (see ui/color_bar.gd), instead of
## wiring history to the color picker's own noisy live-drag color_changed signal.
signal painted(c: Color)

enum PaintMode { FLAT, GRADIENT, PATTERN }
enum { IDLE, HANDLE, STOP }

var _state := IDLE
var _change_open := false
var _press_cell := Vector2i.ZERO
var _handle_face_id := -1
var _handle_idx := -1
var _stop_face_id := -1
var _stop_ref: FaceGradient.Stop


## Switching tools mid-drag (easy now that flat Paint and Gradient are separate toolbar buttons
## routing through this same instance's deactivate()/activate() cycle on every switch) must close
## any open change, or it'd leave an unbalanced begin_change() (a pushed undo snapshot with no
## matching commit) — mirrors cancel()'s existing behavior.
func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.clear_gradient_handles()
	if (_state == HANDLE or _state == STOP) and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false


## Activating the Gradient tool immediately shows handles for whatever's already hovered/selected,
## rather than waiting for the next mouse-motion event — "activating the tool always shows the
## handles" shouldn't depend on the user having moved the mouse first.
func activate() -> void:
	if ctx.canvas == null or ctx.paint_mode != PaintMode.GRADIENT:
		return
	var hit := ctx.canvas.pick_at_cursor()
	ctx.canvas.set_gradient_handles(_gradient_handle_target(hit))


## Esc — commit an in-progress handle/stop drag in place. Returns true if there was one to cancel.
func cancel() -> bool:
	var had_gesture := _state == HANDLE or _state == STOP
	if (_state == HANDLE or _state == STOP) and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false
	return had_gesture


func on_hover(_cell: Vector2i) -> void:
	if ctx.canvas == null or _state != IDLE:
		return
	if ctx.paint_mode != PaintMode.GRADIENT:
		ctx.canvas.clear_gradient_handles()
		return
	var hit := ctx.canvas.pick_at_cursor()
	ctx.canvas.set_gradient_handles(_gradient_handle_target(hit))


## Gradient handle/stop interaction (grab/drag/insert) only engages in Gradient mode — the flat
## Paint tool never shows or grabs them, even if the clicked face already has a leftover gradient
## (a flat click there always fully replaces it, per FaceStore.set_fill).
func on_pressed(cell: Vector2i, _additive: bool) -> void:
	_press_cell = cell
	if ctx.paint_mode == PaintMode.GRADIENT:
		if _try_grab_stop():
			return
		if _try_grab_handle():
			return
		if _try_add_stop_on_line():
			return
	var hit := ctx.canvas.pick_at_cursor()
	var kind: int = hit["kind"]
	var id: int = hit["id"]
	if kind == SelectionModel.Kind.FACE:
		match ctx.paint_mode:
			PaintMode.GRADIENT:
				_paint_gradient(id)
			PaintMode.PATTERN:
				_paint_pattern(id)
			_:
				ctx.begin_change()
				ctx.doc.faces.set_fill(id, ctx.color)
				ctx.end_change()
				painted.emit(ctx.color)
				DebugLog.line("[paint] face f%d" % id)
	elif kind == SelectionModel.Kind.EDGE:
		ctx.begin_change()
		var e := ctx.doc.edges.get_edge(id)
		if e != null:
			e.stroke = ctx.color
		ctx.end_change()
		painted.emit(ctx.color)
		DebugLog.line("[paint] edge e%d" % id)


func on_dragged(cell: Vector2i) -> void:
	if _state == HANDLE:
		_drag_handle()
	elif _state == STOP:
		_drag_stop(cell)


func on_released(_cell: Vector2i) -> void:
	if _state == HANDLE:
		if _change_open:
			ctx.end_change()
	elif _state == STOP:
		if _change_open:
			ctx.end_change()
		else:
			# Never actually dragged (pointer_dragged never fired) -- a plain click on an
			# existing stop, so hand off to the shell to open a color-only popup for it.
			var f := ctx.doc.faces.get_face(_stop_face_id)
			if f != null and f.gradient != null:
				var idx := f.gradient.stops.find(_stop_ref)
				if idx != -1:
					stop_color_edit_requested.emit(_stop_face_id, idx)
	_state = IDLE
	_change_open = false


## Right-click a stop marker to delete it (no-op below 2 stops, handled by FaceGradient itself).
## Ignored mid-gesture so a right-click during an active drag doesn't push a spurious undo step.
func on_secondary(_cell: Vector2i) -> void:
	if ctx.canvas == null or _state != IDLE or ctx.paint_mode != PaintMode.GRADIENT:
		return
	var fid := ctx.canvas.gradient_handle_face_id()
	if fid == -1:
		return
	var hit := ctx.canvas.pick_gradient_stop_at_cursor(fid)
	if hit["stop_idx"] == -1:
		return
	var f := ctx.doc.faces.get_face(fid)
	if f == null or f.gradient == null:
		return
	ctx.begin_change()
	f.gradient.remove_stop(hit["stop_idx"])
	ctx.end_change()
	DebugLog.line("[paint] remove gradient stop %d on f%d" % [hit["stop_idx"], fid])


## Applies the gradient brush to face `id`: always the current paint color fading to solid black —
## no separate "remembered template," so a gradient paint can never drift from whatever color the
## color bar is currently showing (and manual on-canvas stop edits on one face never leak into the
## next face painted elsewhere). If the face already has a gradient of the same kind, keeps its
## axis geometry and just replaces the stops; otherwise builds a fresh default gradient fit to the
## face's own bounding box. Selects the face afterward — its axis handle(s) often sit outside the
## polygon itself (e.g. any non-rectangular shape), so without a selection the "handles disappear
## the instant the cursor leaves the face to reach them" gap in _gradient_handle_target's
## hover-only fallback would make them ungrabbable in practice.
func _paint_gradient(id: int) -> void:
	var f := ctx.doc.faces.get_face(id)
	if f == null:
		return
	ctx.begin_change()
	var stops: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, ctx.color),
		FaceGradient.Stop.new(1.0, Color.BLACK),
	]
	if f.gradient != null and f.gradient.kind == ctx.gradient_kind:
		f.gradient.stops = stops
		ctx.doc.faces.set_gradient(id, f.gradient)
	else:
		ctx.doc.faces.set_gradient(id, FaceGradient.make_default(ctx.gradient_kind, stops, _face_bbox(id)))
	ctx.end_change()
	ctx.selection.select_only(SelectionModel.Kind.FACE, id)
	DebugLog.line("[paint] gradient face f%d" % id)


## Links face `id` to the active hand-painted-texture recipe (ctx.pattern_recipe), tinted by the
## current paint color — no-op (with a debug line) if no recipe has been picked yet, mirroring how
## there's simply nothing to paint with.
func _paint_pattern(id: int) -> void:
	if ctx.pattern_recipe == -1:
		DebugLog.line("[paint] pattern mode: no recipe picked yet, ignoring click on f%d" % id)
		return
	ctx.begin_change()
	ctx.doc.faces.set_pattern(id, ctx.pattern_recipe, ctx.color)
	ctx.end_change()
	painted.emit(ctx.color)
	DebugLog.line("[paint] pattern face f%d <- recipe #%d" % [id, ctx.pattern_recipe])


func _face_bbox(face_id: int) -> Rect2:
	var f := ctx.doc.faces.get_face(face_id)
	if f == null or f.loop.is_empty():
		return Rect2()
	var r := Rect2(Vector2(ctx.doc.vertices.get_pos(int(f.loop[0]))), Vector2.ZERO)
	for vid in f.loop:
		r = r.expand(Vector2(ctx.doc.vertices.get_pos(int(vid))))
	return r


## The face (if any) whose gradient handles should be shown right now. The lone selected face (if
## it has a gradient) wins whenever there is one — its handles/stops routinely sit well outside its
## own polygon (a large radius, a repositioned axis), so hovering empty space, another face, or
## anything else while reaching for them must never drop tracking. Only when nothing suitable is
## selected does the directly-hovered face's own gradient matter (previewing an unselected gradient
## face without needing to click it first).
func _gradient_handle_target(hit: Dictionary) -> int:
	var sel := ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if sel.size() == 1:
		var f := ctx.doc.faces.get_face(sel[0])
		if f != null and f.gradient != null:
			return sel[0]
	if hit["kind"] == SelectionModel.Kind.FACE:
		var f := ctx.doc.faces.get_face(hit["id"])
		if f != null and f.gradient != null:
			return hit["id"]
	return -1


## Tries to start a HANDLE drag on the face currently shown by the canvas overlay. Returns true
## (and switches state) if the press landed on one of its handles.
func _try_grab_handle() -> bool:
	if ctx.canvas == null:
		return false
	var fid := ctx.canvas.gradient_handle_face_id()
	if fid == -1:
		return false
	var hit := ctx.canvas.pick_gradient_handle_at_cursor(fid)
	if hit["handle_idx"] == -1:
		return false
	_handle_face_id = fid
	_handle_idx = hit["handle_idx"]
	_state = HANDLE
	_change_open = false
	return true


## Moves the dragged handle to the live cursor position. Lazily opens the undo step on the first
## actual move (mirrors EditTool's Curve-mode handle drag convention).
func _drag_handle() -> void:
	var f := ctx.doc.faces.get_face(_handle_face_id)
	if f == null or f.gradient == null:
		return
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	f.gradient.move_point(_handle_idx, ctx.canvas.cursor_world())
	ctx.doc.emit_changed()


## Tries to grab an existing stop marker on the face currently shown by the canvas overlay.
## Returns true (and switches state) if the press landed on one. The change stays lazily closed
## (mirrors _try_grab_handle) so a plain click-without-drag can be told apart from a real drag —
## see on_released.
func _try_grab_stop() -> bool:
	if ctx.canvas == null:
		return false
	var fid := ctx.canvas.gradient_handle_face_id()
	if fid == -1:
		return false
	var hit := ctx.canvas.pick_gradient_stop_at_cursor(fid)
	if hit["stop_idx"] == -1:
		return false
	var f := ctx.doc.faces.get_face(fid)
	if f == null or f.gradient == null:
		return false
	_stop_face_id = fid
	_stop_ref = f.gradient.stops[hit["stop_idx"]]
	_state = STOP
	_change_open = false
	return true


## Clicking empty space on the gradient axis line inserts a new stop there (color interpolated
## from the gradient at that point) and immediately starts dragging it — one undo step whether or
## not the user drags further, mirroring EditTool's Vertex-mode edge-insert gesture.
func _try_add_stop_on_line() -> bool:
	if ctx.canvas == null:
		return false
	var fid := ctx.canvas.gradient_handle_face_id()
	if fid == -1:
		return false
	var hit := ctx.canvas.pick_gradient_axis_at_cursor(fid)
	if not hit["hit"]:
		return false
	var f := ctx.doc.faces.get_face(fid)
	if f == null or f.gradient == null:
		return false
	ctx.begin_change()
	_change_open = true
	var t: float = hit["t"]
	var color: Color = f.gradient.to_gradient().sample(t)
	var idx := f.gradient.add_stop(t, color)
	_stop_face_id = fid
	_stop_ref = f.gradient.stops[idx]
	_state = STOP
	ctx.doc.emit_changed()
	DebugLog.line("[paint] insert gradient stop on f%d" % fid)
	return true


## Drags the grabbed/inserted stop's offset to the live cursor position. Ignores jitter (the same
## cell as the press) while the change hasn't opened yet, so a plain click-without-real-movement on
## an existing stop still resolves to on_released's "open the color popup" branch instead of being
## misread as a drag — CanvasView's pointer_dragged fires on every motion event, not gated on the
## cell actually changing, unlike EditTool's integer-snapped vertex moves.
func _drag_stop(cell: Vector2i) -> void:
	if not _change_open and cell == _press_cell:
		return
	var f := ctx.doc.faces.get_face(_stop_face_id)
	if f == null or f.gradient == null:
		return
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	var idx := f.gradient.stops.find(_stop_ref)
	if idx == -1:
		return
	var t := f.gradient.axis_t(ctx.canvas.cursor_world())
	f.gradient.set_stop(idx, t, _stop_ref.color)
	ctx.doc.emit_changed()
