class_name CanvasEditScope
extends RefCounted
## The canvas's edit scope: the Layers panel's edit focus (which vertices the panel scopes editing to), the visibility / scope
## predicates every pick and hover asks, and the vertex-handle gate cache. No drawing. A friend of CanvasView: it reads the
## document, the selection and the art / selection serials. .claude/docs/CANVAS_PERFORMANCE.md, LAYERS_PANEL.md

var focus: Dictionary = {}  # vertex id -> true; union of the Layers panel's currently-selected layers/shapes/groups (empty = no restriction, everything in scope)

var rev := 0

## Vertex-handle gate cache (see `_vertex_gate`) and the edit-focus revision it is keyed on.
var gate: Dictionary[int, bool] = {}

var lock_set: Dictionary = {}

var gate_key := Vector3i(-1, -1, -1)

var _canvas: CanvasView


func _init(owner: CanvasView) -> void:
	_canvas = owner


## The Layers panel's current selection, resolved into every vertex of every selected layer/shape/
## Line, unioned together (`LayerRowsController.on_panel_selection_changed` recomputes and calls this on
## every LayersPanel.panel_selection_changed) -- vertex handles, the Edge/Curve wireframe
## (`_wire_in_focus`) and, via `is_in_edit_scope`, edit interaction are scoped to this set; empty
## means nothing is selected in the panel, so there's no restriction at all (see
## `_vertex_in_edit_scope`). A shape row contributes the shape itself, never the cluster of shapes
## sharing a vertex with it (`PanelSelection.resolve`).
func set_edit_focus(vertex_ids: Array[int]) -> void:
	var next: Dictionary[int, bool] = {}
	for vid in vertex_ids:
		next[vid] = true
	var changed := not _same_keys(next, focus)
	focus = next
	rev += 1
	_focus_redraw(changed)


## Read counterpart of set_edit_focus -- EditorShell captures this into each undo entry so a restore
## can put the same focus scope back (and, just as importantly, overwrite ids the restore killed).
func edit_focus_ids() -> Array[int]:
	var out: Array[int] = []
	for vid in focus:
		out.append(int(vid))
	return out


func clear_edit_focus() -> void:
	if focus.is_empty():
		return
	focus.clear()
	rev += 1
	_focus_redraw(true)


## Keeps a freshly-minted vertex (e.g. Vertex/Edge mode's edge-split insert) inside the active edit
## focus -- `_edit_focus_vertices` is a snapshot resolved before the insert, so it wouldn't otherwise
## know the new id belongs to the same focused shape. No-op when focus is empty (unrestricted --
## adding one id there would wrongly narrow scope down to just it).
func add_edit_focus_vertex(vid: int) -> void:
	if focus.is_empty():
		return
	var added := not focus.has(vid)
	focus[vid] = true
	rev += 1
	_focus_redraw(added)


## Repaints after the edit focus moved: always the screen-space layers (handles, outlines), and the ART
## too when it reads the focus -- the wireframe records only the in-focus shapes (`_wire_in_focus`) -- and
## the id set really changed. Full `queue_redraw()` because the art is the state's reader (the
## retained-layer rule, CANVAS_PERFORMANCE.md); without the wireframe a Vertex-mode pick never re-records it.
func _focus_redraw(changed: bool) -> void:
	if changed and _canvas.edge_wire_visible():
		_canvas.queue_redraw()
	else:
		_canvas._queue_overlay_redraw()


## Whether `a` and `b` hold exactly the same keys.
static func _same_keys(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k):
			return false
	return true


## Public wrapper for `_vertex_on_visible_layer` -- lets EditTool exclude a hidden shape's vertex
## from smart-alignment-guide candidates (drag/align-preview must ignore hidden geometry the same
## way rendering already does).
func vertex_visible(vid: int) -> bool:
	return vertex_on_visible_layer(vid)


## A vertex has no layer of its own -- see ShapeVisibility.vertex_visible, the shared predicate every
## pick/selection path answers this with.
func vertex_on_visible_layer(vid: int) -> bool:
	return ShapeVisibility.vertex_visible(_canvas._doc, vid)


## Which vertex handles are shown: everything, when the Layers panel has nothing selected
## (`_edit_focus_vertices` empty -- no restriction at all); otherwise the UNION of `_edit_focus_vertices`
## (every vertex of whatever's selected in the Layers panel -- a shape's OWN vertices, a layer's, a Line's;
## kept in sync by `LayerRowsController.on_panel_selection_changed`) with whatever `_selection` currently
## touches (a real on-canvas selection, or a Layers panel "Select ..." context menu action).
## Deliberately a union, not a priority chain: selecting one vertex of a focused shape (e.g. to drag
## it) must not hide the rest of that same shape's handles -- see DEVLOG 2026-08-02 (5).
func vertex_in_edit_scope(vid: int) -> bool:
	if focus.is_empty():
		return true
	if focus.has(vid):
		return true
	return _canvas._selection != null and not _canvas._selection.is_empty() and vertex_in_selection(vid)


func vertex_in_selection(vid: int) -> bool:
	if _canvas._selection.has(SelectionModel.Kind.VERTEX, vid):
		return true
	for eid in _canvas._doc.edges.using_vertex(vid):
		if _canvas._selection.has(SelectionModel.Kind.EDGE, eid):
			return true
	for fid in _canvas._doc.faces.using_vertex(vid):
		if _canvas._selection.has(SelectionModel.Kind.FACE, fid):
			return true
	return false


## Whether `kind`/`id` sits inside the current edit scope -- the interaction counterpart to
## `_vertex_in_edit_scope`'s vertex-handle rendering gate, used by EditTool (see edit_tool.gd's
## `_pick()` and box-select) so hover-preview/click/drag/right-click/box-select can't touch a layer
## or shape the Layers panel hasn't selected. Same union: an edge/face is in scope if
## `_edit_focus_vertices` is empty (nothing selected in the panel -- no restriction), or every vertex
## it touches is in that set, or (not priority -- union) `_selection` touches it (directly, or via
## every vertex it has).
func is_in_edit_scope(kind: int, id: int) -> bool:
	match kind:
		SelectionModel.Kind.VERTEX:
			return vertex_in_edit_scope(id)
		SelectionModel.Kind.EDGE:
			var e := _canvas._doc.edges.get_edge(id)
			if e == null:
				return false
			if focus.is_empty():
				return true
			if focus.has(e.a) and focus.has(e.b):
				return true
			return _canvas._selection != null and not _canvas._selection.is_empty() and (_canvas._selection.has(SelectionModel.Kind.EDGE, id) or (vertex_in_selection(e.a) and vertex_in_selection(e.b)))
		SelectionModel.Kind.FACE:
			var f := _canvas._doc.faces.get_face(id)
			if f == null:
				return false
			if focus.is_empty():
				return true
			var whole_in_focus := true
			for ring in f.rings():
				for v in ring:
					if not focus.has(int(v)):
						whole_in_focus = false
						break
				if not whole_in_focus:
					break
			if whole_in_focus:
				return true
			return _canvas._selection != null and not _canvas._selection.is_empty() and face_in_selection(f, id)
		_:
			return true


## Whether the Layers panel currently has anything selected (edit-focus non-empty). is_in_edit_scope
## has no public way to distinguish "focus is scoping down to specific shapes" from "nothing
## selected, no restriction" — EditTool's alignment-candidate gathering is the one caller that needs
## a DIFFERENT fallback (the active layer, not the whole document) specifically when this is false.
func has_edit_focus() -> bool:
	return not focus.is_empty()


func face_in_selection(f: FaceData, fid: int) -> bool:
	if _canvas._selection.has(SelectionModel.Kind.FACE, fid):
		return true
	for ring in f.rings():
		for v in ring:
			if not vertex_in_selection(int(v)):
				return false
	return true


## Whether vertex `vid`'s handle may draw at all -- on a visible layer, inside the edit scope, and
## not Component-locked (instance geometry is self-healing every resync tick, see
## .claude/docs/COMPONENTS.md, so its handle is never drawn -- grabbing it would only get silently
## reverted next tick; EditTool gates the pick itself the same way). None of that depends on the view
## or the hover, so each answer is kept until the document, the selection or the edit focus moves
## (`_sync_vertex_gates`): a hover or a wheel notch in Vertex mode re-asks nothing. Filled lazily, for
## the vertices actually on screen, so a drag on a huge zoomed-in asset still gates only those.
func vertex_gate(vid: int) -> bool:
	if gate.has(vid):
		return gate[vid]
	if lock_set.is_empty():
		# ONE sweep for the lock set rather than a per-vertex predicate: each of the three underlying
		# queries is a linear scan, which made a per-vertex loop quadratic.
		lock_set = {"set": ShapeComponentOps.instance_locked_vertices(_canvas._doc)}
	var locked: Dictionary = lock_set["set"]
	var ok := vertex_on_visible_layer(vid) and vertex_in_edit_scope(vid) and not locked.has(vid)
	gate[vid] = ok
	return ok


## Drops every cached `_vertex_gate` answer once what they depend on has moved.
func sync_vertex_gates() -> void:
	var key := Vector3i(_canvas._art_serial, _canvas._sel_rev, rev)
	if key == gate_key:
		return
	gate_key = key
	gate.clear()
	lock_set = {}
