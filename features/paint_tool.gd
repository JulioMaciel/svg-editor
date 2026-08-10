class_name PaintTool
extends Tool
## Paint tool — recolors existing entities with the current paint color, or (Gradient brush) paints
## a FaceGradient onto a face. Click a face to set its fill; click an edge to set its stroke.
## Gradients are faces-only — an edge hit is a no-op while the Gradient brush is active (Vertices
## have no color; clicking one is always a no-op). Each paint is its own undo step.
##
## Also owns a gradient face's on-canvas axis-handle interaction, Figma-style: p0/p1 axis handle
## drag (HANDLE state) repositions the whole axis. Everything else about a gradient (type, stops,
## colors, add/remove) is edited off-canvas in the floating GradientPanel — see gradient_target_changed
## below, which tells the shell which face's gradient (if any) that panel should be showing right now.
## A target locks in the moment it's shown (activate() or a paint click) and stays put — hovering
## elsewhere never hides it, only deactivate() does (see on_hover). Every paint-family mode (flat,
## gradient, pattern) also gives the hovered face a distinct cursor whenever a click there would
## CHANGE its paint style rather than just re-edit it in place — see _update_paint_cursor.

## Which face's gradient (if any) the shell's GradientPanel should currently show/edit -- mirrors
## which face's axis handles the canvas shows (see set_gradient_handles call sites below). -1: none.
signal gradient_target_changed(face_id: int)
## A color was actually committed to the model (flat face fill, pattern face fill, or edge
## stroke) — NOT gradients, which are multi-stop and don't reduce to one "last used" swatch. The
## shell uses this to feed the color bar's recent-colors history (see ui/color_bar.gd), instead of
## wiring history to the color picker's own noisy live-drag color_changed signal.
signal painted(c: Color)

enum PaintMode { FLAT, GRADIENT, PATTERN }
enum { IDLE, HANDLE }

var _state := IDLE
var _change_open := false
var _press_cell := Vector2i.ZERO
var _handle_face_id := -1
var _handle_idx := -1


## Switching tools mid-drag (easy now that flat Paint and Gradient are separate toolbar buttons
## routing through this same instance's deactivate()/activate() cycle on every switch) must close
## any open change, or it'd leave an unbalanced begin_change() (a pushed undo snapshot with no
## matching commit) — mirrors cancel()'s existing behavior.
func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.clear_gradient_handles()
		ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_ARROW
	gradient_target_changed.emit(-1)
	if _state == HANDLE and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false


## Activating any paint-family mode immediately reflects the style-change cursor (see
## _update_paint_cursor) for whatever's under it, rather than waiting for the next mouse-motion
## event. Gradient mode also immediately shows handles for whatever's already hovered/selected —
## "activating the tool always shows the handles" shouldn't depend on the user having moved the
## mouse first. Once shown, the target is locked (see on_hover below) and stays — panel + handles
## only ever go away on deactivate(), never by the mouse merely wandering off.
func activate() -> void:
	if ctx.canvas == null:
		return
	var hit := ctx.canvas.pick_at_cursor()
	_update_paint_cursor(hit)
	if ctx.paint_mode != PaintMode.GRADIENT:
		return
	var target := _gradient_handle_target(hit)
	ctx.canvas.set_gradient_handles(target)
	gradient_target_changed.emit(target)


## Esc — commit an in-progress handle drag in place. Returns true if there was one to cancel.
func cancel() -> bool:
	var had_gesture := _state == HANDLE
	if _state == HANDLE and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false
	return had_gesture


## Cursor feedback for every paint-family mode (see _update_paint_cursor), plus (Gradient only)
## locking onto a target the first time one becomes available (selected or hovered face already
## carrying a gradient). Once locked — canvas already showing handles for some face — further
## hovering never re-evaluates or clears the target: the panel + handles are meant to stay exactly
## where they are until the Gradient tool is deactivated; only a paint click (on_pressed ->
## _paint_gradient, which repaints/retargets whatever face it lands on) or deactivate() change it
## after that point.
func on_hover(_cell: Vector2i) -> void:
	if ctx.canvas == null or _state != IDLE:
		return
	var hit := ctx.canvas.pick_at_cursor()
	_update_paint_cursor(hit)
	if ctx.paint_mode != PaintMode.GRADIENT or ctx.canvas.gradient_handle_face_id() != -1:
		return
	var target := _gradient_handle_target(hit)
	if target != -1:
		ctx.canvas.set_gradient_handles(target)
		gradient_target_changed.emit(target)


## Gradient handle interaction (grab/drag) only engages in Gradient mode — the flat Paint tool never
## shows or grabs it, even if the clicked face already has a leftover gradient (a flat click there
## always fully replaces it, per FaceStore.set_fill). While the Gradient brush is active, clicking an
## edge is a no-op (gradients are faces-only) instead of falling through to a flat stroke recolor.
func on_pressed(cell: Vector2i, _additive: bool) -> void:
	_press_cell = cell
	if ctx.paint_mode == PaintMode.GRADIENT:
		if _try_grab_handle():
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
	elif kind == SelectionModel.Kind.EDGE and ctx.paint_mode != PaintMode.GRADIENT:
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


func on_released(_cell: Vector2i) -> void:
	if _state == HANDLE and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false


## Applies the gradient brush to face `id`: always the current paint color fading to solid black —
## no separate "remembered template," so a gradient paint can never drift from whatever color the
## color bar is currently showing. If the face already has a gradient of the same kind, keeps its
## axis geometry and just replaces the stops; otherwise builds a fresh default gradient fit to the
## face's own bounding box. Selects the face afterward — its axis handle(s) often sit outside the
## polygon itself (e.g. any non-rectangular shape), so without a selection the "handles disappear
## the instant the cursor leaves the face to reach them" gap in _gradient_handle_target's
## hover-only fallback would make them ungrabbable in practice. Also shows the handles and notifies
## the shell immediately (rather than waiting for the next hover tick) so the GradientPanel appears
## right on the paint click.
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
	ctx.canvas.set_gradient_handles(id)
	gradient_target_changed.emit(id)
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


## Straight vertex-loop bbox undersizes any face with bowed boundary edges (a curved side can bulge
## well beyond its own two endpoints) -- the default axis this seeds must span the shape as actually
## rendered, so it samples the curved boundary whenever doc.curved_faces is on, same "what you see is
## what gets fit" rule CanvasView._face_points itself follows.
func _face_bbox(face_id: int) -> Rect2:
	var f := ctx.doc.faces.get_face(face_id)
	if f == null or f.loop.is_empty():
		return Rect2()
	var pts: PackedVector2Array
	if ctx.doc.curved_faces:
		pts = FaceBoundarySampler.face_polygon(ctx.doc, f)
	else:
		pts = PackedVector2Array()
		for vid in f.loop:
			pts.append(ctx.doc.vertices.get_pos(int(vid)))
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


## Whenever the hovered face's current paint kind differs from ctx.paint_mode, clicking would
## CHANGE its style (flat <-> gradient <-> pattern) rather than just re-edit it in place — e.g. the
## Gradient brush hovering a flat/pattern face, or the flat Paint brush hovering a gradient face.
## CURSOR_CAN_DROP signals "this click applies/replaces something here", the same affordance a
## drag-drop target uses; plain CURSOR_ARROW otherwise (including edges/empty space — gradients
## being faces-only is already communicated by the click being a no-op, not a separate cursor).
func _update_paint_cursor(hit: Dictionary) -> void:
	if hit["kind"] == SelectionModel.Kind.FACE:
		var f := ctx.doc.faces.get_face(hit["id"])
		if f != null and _face_paint_kind(f) != ctx.paint_mode:
			ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_CAN_DROP
			return
	ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_ARROW


static func _face_paint_kind(f: FaceData) -> int:
	if f.gradient != null:
		return PaintMode.GRADIENT
	if f.pattern_recipe != -1:
		return PaintMode.PATTERN
	return PaintMode.FLAT


## The face (if any) whose gradient handles should be shown right now. The lone selected face (if
## it has a gradient) wins whenever there is one — its handles routinely sit well outside its own
## polygon (a large radius, a repositioned axis), so hovering empty space, another face, or anything
## else while reaching for them must never drop tracking. Only when nothing suitable is selected
## does the directly-hovered face's own gradient matter (previewing an unselected gradient face
## without needing to click it first).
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
