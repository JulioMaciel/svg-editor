class_name GradientEditSession
extends RefCounted
## Live editing of a single face's gradient stops/kind (not its axis geometry — that's the
## on-canvas handle drag, its own separate undo step). begin() snapshots the face's gradient via
## clone(); preview(kind, stops) live-applies WITHOUT touching history; commit(kind, stops) lands
## the change as a single undo step; cancel() restores the snapshot. Mirrors RecolorSession's shape.

var _ctx: ToolContext
var _face_id := -1
var _original: FaceGradient
var _active := false


func _init(ctx: ToolContext) -> void:
	_ctx = ctx


func active() -> bool:
	return _active


## Snapshots `face_id`'s gradient and starts a session. Returns true if the face has a gradient to
## edit (otherwise there's nothing for the popup to show).
func begin(face_id: int) -> bool:
	var f := _ctx.doc.faces.get_face(face_id)
	if f == null or f.gradient == null:
		_active = false
		return false
	_face_id = face_id
	_original = f.gradient.clone()
	_active = true
	return true


func seed_kind() -> int:
	return _original.kind if _active else FaceGradient.Kind.LINEAR


func seed_stops() -> Array[FaceGradient.Stop]:
	return _original.stops if _active else []


func preview(kind: int, stops: Array[FaceGradient.Stop]) -> void:
	if not _active:
		return
	_apply(kind, stops)
	_ctx.doc.emit_changed()  # canvas redraw only; no history, no dirty flag


func commit(kind: int, stops: Array[FaceGradient.Stop]) -> void:
	if not _active:
		return
	_active = false
	# Rewind to the original so begin_change snapshots the pre-edit state, then apply once — the
	# live preview already mutated the model, so this collapses the whole session into one undo step.
	_restore()
	_ctx.begin_change()
	_apply(kind, stops)
	_ctx.end_change()
	var f := _ctx.doc.faces.get_face(_face_id)
	if f != null and f.gradient != null:
		_ctx.sync_gradient_template(f.gradient)


func cancel() -> void:
	if not _active:
		return
	_active = false
	_restore()
	_ctx.doc.emit_changed()


## Mutates the face's gradient kind/stops in place — geometry (p0/p1) is untouched, since only the
## stop-editing popup drives this, never the axis handle drag.
func _apply(kind: int, stops: Array[FaceGradient.Stop]) -> void:
	var f := _ctx.doc.faces.get_face(_face_id)
	if f == null or f.gradient == null:
		return
	f.gradient.kind = kind
	var out: Array[FaceGradient.Stop] = []
	for s in stops:
		out.append(s.clone())
	f.gradient.stops = out


func _restore() -> void:
	_ctx.doc.faces.set_gradient(_face_id, _original.clone())
