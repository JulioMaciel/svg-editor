class_name PaintTool
extends Tool
## Paint tool — recolors existing entities with the current paint color, or (Gradient brush) paints
## a FaceGradient onto a face. Click a face to set its fill; click an edge to set its stroke
## (Vertices have no color; clicking one is a no-op. Gradients are faces-only — an edge hit always
## stays flat). Each paint is its own undo step. Also owns the gradient axis handle drag: hovering
## a gradient-filled face shows its p0/p1 handles (mirrors EditTool's Curve-mode handle grab/drag),
## a lazy-undo gesture separate from the paint click itself.

enum PaintMode { FLAT, GRADIENT }
enum { IDLE, HANDLE }

var _state := IDLE
var _change_open := false
var _handle_face_id := -1
var _handle_idx := -1


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.clear_gradient_handles()
	_state = IDLE
	_change_open = false


## Esc — commit an in-progress handle drag in place. Returns true if there was one to cancel.
func cancel() -> bool:
	var had_gesture := _state == HANDLE
	if _state == HANDLE and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false
	return had_gesture


func on_hover(_cell: Vector2i) -> void:
	if ctx.canvas == null or _state != IDLE:
		return
	var hit := ctx.canvas.pick_at_cursor()
	ctx.canvas.set_gradient_handles(_gradient_handle_target(hit))


func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	if _try_grab_handle():
		return
	var hit := ctx.canvas.pick_at_cursor()
	var kind: int = hit["kind"]
	var id: int = hit["id"]
	if kind == SelectionModel.Kind.FACE:
		if ctx.paint_mode == PaintMode.GRADIENT:
			_paint_gradient(id)
		else:
			ctx.begin_change()
			ctx.doc.faces.set_fill(id, ctx.color)
			ctx.end_change()
			DebugLog.line("[paint] face f%d" % id)
	elif kind == SelectionModel.Kind.EDGE:
		ctx.begin_change()
		var e := ctx.doc.edges.get_edge(id)
		if e != null:
			e.stroke = ctx.color
		ctx.end_change()
		DebugLog.line("[paint] edge e%d" % id)


func on_dragged(_cell: Vector2i) -> void:
	if _state == HANDLE:
		_drag_handle()


func on_released(_cell: Vector2i) -> void:
	if _state == HANDLE and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false


## Applies the gradient brush to face `id`: if it already has a gradient of the same kind as the
## current template, keeps its geometry and only replaces the stops; otherwise builds a fresh
## default gradient fit to the face's own bounding box.
func _paint_gradient(id: int) -> void:
	var f := ctx.doc.faces.get_face(id)
	if f == null:
		return
	ctx.begin_change()
	if f.gradient != null and f.gradient.kind == ctx.gradient.kind:
		var new_stops: Array[FaceGradient.Stop] = []
		for s in ctx.gradient.stops:
			new_stops.append(s.clone())
		f.gradient.stops = new_stops
		ctx.doc.faces.set_gradient(id, f.gradient)
	else:
		ctx.doc.faces.set_gradient(id, FaceGradient.make_default(ctx.gradient.kind, ctx.gradient.stops, _face_bbox(id)))
	ctx.end_change()
	DebugLog.line("[paint] gradient face f%d" % id)


func _face_bbox(face_id: int) -> Rect2:
	var f := ctx.doc.faces.get_face(face_id)
	if f == null or f.loop.is_empty():
		return Rect2()
	var r := Rect2(Vector2(ctx.doc.vertices.get_pos(int(f.loop[0]))), Vector2.ZERO)
	for vid in f.loop:
		r = r.expand(Vector2(ctx.doc.vertices.get_pos(int(vid))))
	return r


## The face (if any) whose gradient handles should be shown right now: the directly-hovered face
## (if it has a gradient), or — so handles don't vanish as the cursor leaves the face to reach a
## handle sitting outside it — the lone selected face, if it has a gradient.
func _gradient_handle_target(hit: Dictionary) -> int:
	if hit["kind"] == SelectionModel.Kind.FACE:
		var f := ctx.doc.faces.get_face(hit["id"])
		if f != null and f.gradient != null:
			return hit["id"]
		return -1
	var sel := ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if sel.size() == 1:
		var f := ctx.doc.faces.get_face(sel[0])
		if f != null and f.gradient != null:
			return sel[0]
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
