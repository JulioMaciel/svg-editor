class_name LayersSelection
extends RefCounted
## The Layers panel's own multi-select: the three dicts (shapes, layers, Lines), the shift-range anchor and the shape drag flag,
## with every gesture that mutates them (plain / Ctrl / Alt / Shift click, programmatic select, clear, the highlight-adoption
## rule). A friend of the panel: it emits the panel's selection signals and asks it to persist and refresh.
## .claude/docs/LAYERS_PANEL.md

var shape_keys: Dictionary = {}  # "layer:seed" -> {"layer_id","seed_id"}, this panel's own persistent multi-select

var layer_ids: Dictionary = {}  # layer_id -> true; ONLY meaningful for a childless layer (nothing to expand a selection into)

## "layer:line" -> {"layer_id","line_id"}, this panel's own persistent multi-select for Line rows --
## a SEPARATE dict from sel.shape_keys since a line id and a face id are different id spaces
## (LineStore vs FaceStore both start at 1), so folding them into one dict risks a same-numbered
## line and face reading as the same key. See .claude/docs/LINES.md.
var line_keys: Dictionary = {}

## Ephemeral shift-range anchor -- {"kind": "layer"/"shape"/"line", "layer_id", ["seed_id"/"line_id"]}
## -- the last plain/ctrl/alt-clicked row, one end of the next shift-click's range. Not part of the
## persisted multi-select: it's interaction state, not selection, so it's never saved/restored by
## _persist_state/set_asset_key/selection_state. See sel.range_select.
var range_anchor: Dictionary = {}

## Set by a shape row's `drag_started` -- see _collapse_shape_select_on_release.
var drag_began := false

var _panel: LayersPanel


func _init(owner: LayersPanel) -> void:
	_panel = owner


## This panel's own multi-select, as a plain Dictionary -- the same pair _persist_state writes to
## Settings, exposed so EditorShell can stash it in an undo entry and put the row highlight back on
## a restore. Deliberately NOT `expanded`: which rows are folded open is a navigation state the user
## owns, not something an undo should rearrange.
func selection_state() -> Dictionary:
	return {
		"selected_shape_keys": shape_keys.duplicate(true),
		"selected_layer_ids": layer_ids.duplicate(),
	}


## Restores what selection_state() captured. Does NOT emit panel_selection_changed (unlike
## set_asset_key's sel.emit_selection): the shell writes the canvas edit focus and the real
## SelectionModel itself during a restore, so an emit here would just race its own caller. Callers
## refresh() afterwards to repaint the rows.
func set_selection_state(state: Dictionary) -> void:
	shape_keys = (state.get("selected_shape_keys", {}) as Dictionary).duplicate(true)
	layer_ids = (state.get("selected_layer_ids", {}) as Dictionary).duplicate()
	_panel._persist_state()


## Rebuilds `sel.shape_keys`/`sel.line_keys` from the given live-selection ids (the
## `SvgTreePanel._selected` mirror pattern, ported here for just these two dicts -- `sel.layer_ids`
## stays panel-owned, see update_selection's own doc comment). Used only from update_selection's cheap
## path; refresh() deliberately does NOT call this -- several internal callers pass `_last_sel_*` right
## after writing these dicts directly themselves (e.g. _on_shape_context's collapse-to-one-row branch),
## and a rebuild from those stale args there would clobber that same write moments later.
func reconcile(faces: Array[int], lines: Array[int]) -> void:
	shape_keys.clear()
	for fid in faces:
		var f := _panel._doc.faces.get_face(fid)
		if f != null:
			# A compound part has no row of its own -- it keys its primary's (.claude/docs/COMPOUND_SHAPES.md).
			var row_fid := CompoundOps.compound_primary(_panel._doc, fid)
			shape_keys[_panel._shape_key(f.layer, row_fid)] = {"layer_id": f.layer, "seed_id": row_fid}
	line_keys.clear()
	for lid in lines:
		var l := _panel._doc.lines.get_line(lid)
		if l != null:
			line_keys[_panel._line_key(l.layer, lid)] = {"layer_id": l.layer, "line_id": lid}
	if not shape_keys.is_empty() or not line_keys.is_empty():
		layer_ids.clear()


## Plain click on a Line row: replaces the whole multi-select with just this one Line -- the
## _on_shape_row_selected twin.
func on_line_selected(layer_id: int, line_id: int) -> void:
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	line_keys[_panel._line_key(layer_id, line_id)] = {"layer_id": layer_id, "line_id": line_id}
	_panel.line_select_requested.emit(layer_id, line_id)
	range_anchor = {"kind": "line", "layer_id": layer_id, "line_id": line_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Ctrl-click on a Line row: toggles just this line in/out of the multi-select -- the
## _on_shape_multi_toggle twin. Lines, shapes and layers are all mutually exclusive in this
## multi-select, matching the existing shape/layer rule.
func on_line_toggle(layer_id: int, line_id: int) -> void:
	var key := _panel._line_key(layer_id, line_id)
	if line_keys.has(key):
		line_keys.erase(key)
	else:
		shape_keys.clear()
		layer_ids.clear()
		line_keys[key] = {"layer_id": layer_id, "line_id": line_id}
	range_anchor = {"kind": "line", "layer_id": layer_id, "line_id": line_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Alt-click on a Line row: selects every sibling Line directly under this row's own layer -- the
## _on_shape_alt_select twin. Also becomes the new shift-range anchor.
func on_line_alt(layer_id: int, line_id: int) -> void:
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	for lid in _panel._doc.lines.ids_in_layer(layer_id):
		line_keys[_panel._line_key(layer_id, lid)] = {"layer_id": layer_id, "line_id": lid}
	range_anchor = {"kind": "line", "layer_id": layer_id, "line_id": line_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Resolves this panel's current multi-select into `panel_selection_changed` -- called after every
## selection mutation so editor_shell can recompute CanvasView's edit focus.
func emit_selection() -> void:
	var shapes: Array[Dictionary] = []
	for k in shape_keys:
		var d: Dictionary = shape_keys[k]
		shapes.append({"seed_id": int(d["seed_id"])})
	for lid in layer_ids:
		shapes.append({"layer_id": int(lid)})
	for k in line_keys:
		var d: Dictionary = line_keys[k]
		shapes.append({"line_id": int(d["line_id"])})
	_panel.panel_selection_changed.emit(shapes)


## Single-row select, keyed by the same identity dict sel.range_select uses -- the no-anchor fallback's
## way of reusing whichever plain-click handler `target`'s kind actually needs, without the caller
## having to know which one that is.
func select_single(target: Dictionary) -> void:
	match target["kind"]:
		"layer":
			on_layer_selected(int(target["layer_id"]))
		"shape":
			on_shape_selected(int(target["layer_id"]), int(target["seed_id"]))
		"line":
			on_line_selected(int(target["layer_id"]), int(target["line_id"]))


## Shift-click range-select, shared by layer/shape/Line rows (the standard file-manager gesture):
## selects every row currently visible on screen between `sel.range_anchor` (the last plain/ctrl/alt-
## clicked row) and `target`, inclusive, replacing the whole multi-select -- so the range can span
## mixed row kinds (e.g. a layer row and the shape rows nested under it), each landing in its own
## dict same as `sel.emit_selection` already tolerates. Falls back to a plain single-row select
## on `target` if there's no anchor yet, or the anchor's own row isn't currently on screen (its
## layer got collapsed since, or it was deleted) -- deliberately NOT updating `sel.range_anchor` here,
## so repeated shift-clicks keep extending/shrinking the range from the SAME original anchor, same
## as Explorer/VS Code.
func range_select(target: Dictionary) -> void:
	var rows := _panel._items()
	var anchor_idx := -1
	var target_idx := -1
	for i in rows.size():
		var id := LayersIdentity.of(rows[i])
		if LayersIdentity.same(id, range_anchor):
			anchor_idx = i
		if LayersIdentity.same(id, target):
			target_idx = i
	if anchor_idx == -1 or target_idx == -1:
		select_single(target)
		return
	var lo: int = min(anchor_idx, target_idx)
	var hi: int = max(anchor_idx, target_idx)
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	for i in range(lo, hi + 1):
		var id := LayersIdentity.of(rows[i])
		match id.get("kind", ""):
			"layer":
				layer_ids[int(id["layer_id"])] = true
			"shape":
				shape_keys[_panel._shape_key(int(id["layer_id"]), int(id["seed_id"]))] = {"layer_id": id["layer_id"], "seed_id": id["seed_id"]}
			"line":
				line_keys[_panel._line_key(int(id["layer_id"]), int(id["line_id"]))] = {"layer_id": id["layer_id"], "line_id": id["line_id"]}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Plain click on a layer row: also marks it the active layer (unrelated "new shapes go here"
## concept, unchanged) and replaces this panel's whole multi-select with just a direct marker in
## `sel.layer_ids` for the row itself. Layers and shapes are mutually exclusive in this
## multi-select -- clears `sel.shape_keys` outright rather than folding the layer's children
## into it.
func on_layer_selected(layer_id: int) -> void:
	_panel.select_requested.emit(layer_id)
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	layer_ids[layer_id] = true
	range_anchor = {"kind": "layer", "layer_id": layer_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Ctrl-click on a layer row: toggles just this layer (via `sel.layer_ids`) in/out of
## the multi-select, without touching other layers already selected. Layers and shapes are mutually
## exclusive -- turning a layer ON clears `sel.shape_keys` outright (any individually-selected
## shapes are dropped), same rule `_on_shape_multi_toggle` enforces in the other direction.
func on_layer_toggle(layer_id: int) -> void:
	if layer_ids.has(layer_id):
		layer_ids.erase(layer_id)
	else:
		shape_keys.clear()
		line_keys.clear()
		layer_ids[layer_id] = true
	range_anchor = {"kind": "layer", "layer_id": layer_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Plain press on a shape row: replaces the whole multi-select with just this one shape -- except
## when the row already sits in a 2+ multi-select, where the press may be the start of a drag of the
## WHOLE selection (Move-to-layer by drop), so the collapse waits for the release instead.
func on_shape_selected(layer_id: int, seed_id: int) -> void:
	if adopt_highlighted(_panel._shape_key(layer_id, seed_id)):
		collapse_on_release(layer_id, seed_id)
		return
	select_single_shape(layer_id, seed_id)


## Waits for the left button to come up, then collapses to just this row -- unless a drag began in
## the meantime (`sel.drag_began`, set by the row's `drag_started`), in which case the
## multi-select is left intact for the drop. Fire-and-forget coroutine, same idiom as
## _refresh_once_mouse_released; with the button already up (a synthetic click) it never awaits.
func collapse_on_release(layer_id: int, seed_id: int) -> void:
	drag_began = false
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await _panel.get_tree().process_frame
	if drag_began:
		return
	select_single_shape(layer_id, seed_id)


## Every shape row drawn selected -- this panel's own dict PLUS rows highlighted only because the
## canvas selection owns them (`_shape_selected`), which never land in `sel.shape_keys` -- as
## a "layer:seed" -> {"layer_id","seed_id"} dict. A panel key naming an Outline (the toolbar's Shape ->
## Vertex hand-off picks the Outline that was clicked, so the edit focus lands on it) stands for its
## SHAPE's row: an Outline has no row of its own, and must never count as a second selected shape beside
## the row it lights.
func highlighted_shapes() -> Dictionary:
	var lit: Dictionary = {}
	for k in shape_keys:
		var d: Dictionary = shape_keys[k]
		var layer_id := int(d["layer_id"])
		var seed_id := int(d["seed_id"])
		if _panel._doc != null:
			seed_id = CompoundOps.compound_primary(_panel._doc, seed_id)
		lit[_panel._shape_key(layer_id, seed_id)] = {"layer_id": layer_id, "seed_id": seed_id}
	for child in _panel._items():
		var row := child as ShapeItem
		if row == null or not row.is_row_active():
			continue
		lit[_panel._shape_key(row.layer_id, row.seed_id)] = {"layer_id": row.layer_id, "seed_id": row.seed_id}
	return lit


## The Line twin of `sel.highlighted_shapes`: every Line row drawn selected -- this panel's own dict
## plus rows lit only by the canvas selection -- as a "layer:line" -> {"layer_id","line_id"} dict.
func highlighted_lines() -> Dictionary:
	var lit: Dictionary = line_keys.duplicate()
	for child in _panel._items():
		var row := child as LineItem
		if row == null or not row.is_row_active():
			continue
		lit[_panel._line_key(row.layer_id, row.line_id)] = {"layer_id": row.layer_id, "line_id": row.line_id}
	return lit


## True when `key` is one of 2+ highlighted shape rows, first folding every highlighted row into
## `sel.shape_keys` -- so a multi-select made on the canvas (which the dock only mirrors as
## row highlights) is acted on as the multi-select it looks like, instead of collapsing to `key`.
func adopt_highlighted(key: String) -> bool:
	var lit := highlighted_shapes()
	if lit.size() < 2 or not lit.has(key):
		return false
	layer_ids.clear()
	shape_keys = lit
	return true


func select_single_shape(layer_id: int, seed_id: int) -> void:
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	shape_keys[_panel._shape_key(layer_id, seed_id)] = {"layer_id": layer_id, "seed_id": seed_id}
	_panel.shape_select_requested.emit(layer_id, seed_id)
	range_anchor = {"kind": "shape", "layer_id": layer_id, "seed_id": seed_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Ctrl-click on a shape row: toggles just this shape in/out of the multi-select. Layers and
## shapes are mutually exclusive -- selecting a shape clears `sel.layer_ids` outright (any
## selected layer is dropped), same rule `_on_layer_row_multi_toggle` enforces in the other
## direction.
func on_shape_toggle(layer_id: int, seed_id: int) -> void:
	var key := _panel._shape_key(layer_id, seed_id)
	if shape_keys.has(key):
		shape_keys.erase(key)
	else:
		layer_ids.clear()
		line_keys.clear()
		shape_keys[key] = {"layer_id": layer_id, "seed_id": seed_id}
	range_anchor = {"kind": "shape", "layer_id": layer_id, "seed_id": seed_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Alt-click on a shape row: selects every sibling shape directly under this row's own layer/
## sub-layer (`TopologyQueries.layer_shapes` -- direct shapes only, so a shape's Outline is never
## pulled in, matching what "same level as the clicked target" means for a plain shape). Layers and
## shapes stay mutually exclusive, same as a plain click; also becomes the new shift-range anchor.
func on_shape_alt(layer_id: int, seed_id: int) -> void:
	layer_ids.clear()
	line_keys.clear()
	shape_keys.clear()
	for shape in TopologyQueries.layer_shapes(_panel._doc, layer_id):
		var sid: int = shape["seed_id"]
		shape_keys[_panel._shape_key(layer_id, sid)] = {"layer_id": layer_id, "seed_id": sid}
	range_anchor = {"kind": "shape", "layer_id": layer_id, "seed_id": seed_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Replaces this panel's whole multi-select with just one shape row, exactly as a plain click on it
## would -- minus the click's `shape_select_requested` side effects (marking the row's layer active,
## settling the Edit mode). editor_shell calls this when a freshly-created shape should
## come up already selected (see _on_shape_created), which is also what scopes CanvasView's edit
## focus onto it via `panel_selection_changed`. The row may not exist yet in the current row list
## (its layer collapsed, or the refresh for the new shape still pending) -- harmless, the key is
## what `_shape_selected` reads, and it auto-expands the owning layer on the next refresh().
func select_shape(layer_id: int, seed_id: int) -> void:
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	shape_keys[_panel._shape_key(layer_id, seed_id)] = {"layer_id": layer_id, "seed_id": seed_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Programmatic twin of a plain click on a Line row -- select_shape's own Line counterpart.
func select_line(layer_id: int, line_id: int) -> void:
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	line_keys[_panel._line_key(layer_id, line_id)] = {"layer_id": layer_id, "line_id": line_id}
	emit_selection()
	_panel._persist_state()
	_panel._deferred_refresh()


## Clears this panel's multi-select entirely -- used after a one-shot context-menu action fires
## (Duplicate, Group, "Select ...") and by editor_shell when a canvas click lands on empty space.
func clear_selection() -> void:
	shape_keys.clear()
	layer_ids.clear()
	line_keys.clear()
	range_anchor = {}
	emit_selection()
	_panel._persist_state()
	_panel._refresh_local()
