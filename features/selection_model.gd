class_name SelectionModel
extends RefCounted
## Multi-selection across entity kinds (vertices / edges / faces / lines). Stores ids per kind; pure,
## no UI. Emits `changed` so the canvas can re-highlight. Tools use `select_only` for a plain click
## and `toggle` for shift-click; box-select adds many ids.

signal changed

enum Kind { VERTEX, EDGE, FACE, LINE }

var _v: Dictionary[int, bool] = {}
var _e: Dictionary[int, bool] = {}
var _f: Dictionary[int, bool] = {}
## Lines (.claude/docs/LINES.md) -- a Line shares no geometry semantics with a face, so it gets its
## own bucket rather than aliasing onto `_f`.
var _l: Dictionary[int, bool] = {}
## The face a multi-face pick grew from: the one face selected ALONE (a plain click, a lone face from a
## bulk replace, or the first face added to none) before others were added to it -- the shape the Layers
## panel's edit focus scopes onto (ShellToolRouter.single_selected_shape). It no longer picks Grow's keeper:
## that is an explicit canvas pick now (TargetPick). -1 once it is deselected or a bulk replace selects 2+
## faces at once (a box, a Shape-mode flood), since no face in those was picked first. Always -1 or in `_f`.
var _face_anchor := -1


func _bucket(kind: int) -> Dictionary:
	match kind:
		Kind.VERTEX:
			return _v
		Kind.EDGE:
			return _e
		Kind.FACE:
			return _f
		_:
			return _l


func has(kind: int, id: int) -> bool:
	return _bucket(kind).has(id)


func add(kind: int, id: int) -> void:
	if kind == Kind.FACE and _f.is_empty():
		_face_anchor = id
	_bucket(kind)[id] = true
	changed.emit()


func remove(kind: int, id: int) -> void:
	_bucket(kind).erase(id)
	if kind == Kind.FACE and id == _face_anchor:
		_face_anchor = -1
	changed.emit()


func toggle(kind: int, id: int) -> void:
	var b := _bucket(kind)
	if b.has(id):
		b.erase(id)
		if kind == Kind.FACE and id == _face_anchor:
			_face_anchor = -1
	else:
		if kind == Kind.FACE and _f.is_empty():
			_face_anchor = id
		b[id] = true
	changed.emit()


## Replaces the whole selection with a single entity (a plain click).
func select_only(kind: int, id: int) -> void:
	_v.clear()
	_e.clear()
	_f.clear()
	_l.clear()
	_bucket(kind)[id] = true
	_face_anchor = id if kind == Kind.FACE else -1
	changed.emit()


func clear() -> void:
	_v.clear()
	_e.clear()
	_f.clear()
	_l.clear()
	_face_anchor = -1
	changed.emit()


## See `_face_anchor`: the face the current face selection grew from, or -1.
func face_anchor() -> int:
	return _face_anchor


## Replaces the whole selection with `ids` of one kind, emitting `changed` exactly ONCE -- the
## counterpart of SvgSelection.select_many. Every other mutator above emits per call, and
## EditorShell._on_selection_changed does 9 refreshes (including _queue_layers_refresh); the grid
## Filter panel narrows a selection on every criteria tick, so a per-id add() loop over a match set
## of a few thousand faces would be thousands of full refreshes per tick instead of one.
func select_many(kind: int, ids: PackedInt32Array) -> void:
	_v.clear()
	_e.clear()
	_f.clear()
	_l.clear()
	var b := _bucket(kind)
	for id in ids:
		b[id] = true
	_face_anchor = int(_f.keys()[0]) if _f.size() == 1 else -1
	changed.emit()


## Replaces ALL FOUR buckets at once, emitting `changed` exactly ONCE -- the multi-kind sibling of
## `select_many` above, for a caller resolving one gesture into several kinds together (e.g. a
## Layers-panel shape click, which selects that shape's own vertices, boundary edges AND face all at
## once). Without this, LayerRowsController.on_panel_selection_changed had to `clear()` then loop `add()`
## per id, each call re-running the full nine-refresh `_on_selection_changed` cascade -- a session
## log showed 25 individual full Layers-panel rebuilds for ONE multi-shape click. `anchor` names the face
## the gesture picked first among `faces` (a Shape-mode click's own shape); -1 leaves it to the count.
func select_sets(verts: PackedInt32Array, edges: PackedInt32Array, faces: PackedInt32Array, lines: PackedInt32Array,
		anchor := -1) -> void:
	_v.clear()
	_e.clear()
	_f.clear()
	_l.clear()
	for id in verts:
		_v[id] = true
	for id in edges:
		_e[id] = true
	for id in faces:
		_f[id] = true
	for id in lines:
		_l[id] = true
	_face_anchor = anchor if _f.has(anchor) else (int(_f.keys()[0]) if _f.size() == 1 else -1)
	changed.emit()


## UNIONS ids of all four kinds into the CURRENT selection, emitting `changed` exactly ONCE -- the
## additive sibling of `select_sets` (which replaces). For every bulk gesture that extends a
## selection rather than replacing it: a box select, a Shift+click on another whole shape, a Layer
## mode pick. A per-id `add()` loop re-ran EditorShell._on_selection_changed's whole refresh
## cascade -- including a full Layers panel rebuild -- once PER ID: selecting a 298-shape converted
## SVG asset's ~7k vertices/edges/faces that way queued so many deferred UI calls that Godot's
## 32 MB message queue overflowed and the app died (2026-09-22). Emits nothing when every array is
## empty, exactly like the per-id loop it replaces. `anchor`: as in `select_sets`, used only when this
## adds to no face.
func add_sets(verts: PackedInt32Array, edges: PackedInt32Array, faces: PackedInt32Array,
		lines: PackedInt32Array = PackedInt32Array(), anchor := -1) -> void:
	if verts.is_empty() and edges.is_empty() and faces.is_empty() and lines.is_empty():
		return
	if _f.is_empty():  # a lone face added to none was picked first; 2+ at once were not, bar `anchor`
		_face_anchor = anchor if faces.has(anchor) else (int(faces[0]) if faces.size() == 1 else -1)
	for id in verts:
		_v[id] = true
	for id in edges:
		_e[id] = true
	for id in faces:
		_f[id] = true
	for id in lines:
		_l[id] = true
	changed.emit()


func of_kind(kind: int) -> Array[int]:
	var out: Array[int] = []
	for id in _bucket(kind):
		out.append(int(id))
	return out


func is_empty() -> bool:
	return _v.is_empty() and _e.is_empty() and _f.is_empty() and _l.is_empty()


func count() -> int:
	return _v.size() + _e.size() + _f.size() + _l.size()
