class_name RecolorSession
extends RefCounted
## Live recolor of the current selection with commit/cancel. begin() snapshots the selected faces'
## fills + edges' strokes; preview(c) live-applies the color WITHOUT touching history (so dragging
## the picker doesn't spam undo); commit(c) lands the change as a single undo step; cancel() restores
## the originals. Pure logic over the document + history (via ToolContext) so it stays unit-testable;
## the shell drives it from the color-editor popup's signals.

var _ctx: ToolContext
var _faces: Dictionary[int, Color] = {}
var _edges: Dictionary[int, Color] = {}
var _active := false
var _dirty := false  # true once preview() has actually run since the last begin() -- see commit()


func _init(ctx: ToolContext) -> void:
	_ctx = ctx


func active() -> bool:
	return _active


## Snapshots the originals of the given face/edge ids and starts a session. Returns true if there is
## anything recolorable (otherwise the caller should fall back to editing the current paint color).
func begin(faces: Array[int], edges: Array[int]) -> bool:
	_faces.clear()
	_edges.clear()
	for fid in faces:
		var f := _ctx.doc.faces.get_face(fid)
		if f != null:
			_faces[fid] = f.fill
	for eid in edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e != null:
			_edges[eid] = e.stroke
	_active = not (_faces.is_empty() and _edges.is_empty())
	_dirty = false
	return _active


## The color to seed the picker with: the first selected face's fill, else the first edge's stroke,
## else the current paint color.
func seed_color() -> Color:
	for fid in _faces:
		return _faces[fid]
	for eid in _edges:
		return _edges[eid]
	return _ctx.color


func preview(c: Color) -> void:
	if not _active:
		return
	_dirty = true
	_apply(c)
	_ctx.doc.emit_changed()  # canvas redraw only; no history, no dirty flag


## No-ops (no restore, no history) if preview() never actually ran since begin() -- e.g. a caller
## that re-syncs the session on every selection change (see editor_shell._resync_flat_recolor) must
## not silently stamp the color bar's current color onto a shape the user merely selected/deselected
## without ever touching the picker; nothing was mutated to begin with, so there's nothing to commit.
func commit(c: Color) -> void:
	if not _active:
		return
	_active = false
	if not _dirty:
		return
	if _is_unchanged(c):
		_restore()
		_ctx.doc.emit_changed()
		return
	# Rewind to the originals so begin_change snapshots the pre-recolor state, then apply once — the
	# live preview already mutated the model, so this collapses the whole drag into one undo step.
	_restore()
	_ctx.begin_change()
	_apply(c)
	_ctx.end_change()


func cancel() -> void:
	if not _active:
		return
	_active = false
	_restore()
	_ctx.doc.emit_changed()


func _apply(c: Color) -> void:
	for fid in _faces:
		_ctx.doc.faces.set_fill(fid, c)
	for eid in _edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e != null:
			e.stroke = c


func _restore() -> void:
	for fid in _faces:
		_ctx.doc.faces.set_fill(fid, _faces[fid])
	for eid in _edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e != null:
			e.stroke = _edges[eid]


func _is_unchanged(c: Color) -> bool:
	for fid in _faces:
		if _faces[fid] != c:
			return false
	for eid in _edges:
		if _edges[eid] != c:
			return false
	return true
