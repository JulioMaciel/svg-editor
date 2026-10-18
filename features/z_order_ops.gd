class_name ZOrderOps
extends RefCounted
## Z-order edits: a shape dragged to a new slot in its layer, a selection (faces + their boundary edges) sent to the
## front / back / one step either way, and a whole LAYER moved in the layer stack. Pure statics over a document.

## Drag-and-drop reorder of a Layers panel shape row, dropped before (behind, in paint order) or
## after (in front of) `target_seed_id` within `layer_id`. Moves the row's whole UNIT -- every
## member face of a compound shape (.claude/docs/COMPOUND_SHAPES.md), internal order preserved -- so it lands directly behind the target unit's
## backmost face or directly in front of its frontmost one.
##
## An explicit splice, not the old one-notch-at-a-time bring_selection_forward/send_selection_backward
## stepping: those swap with the next same-layer FACE, and the faces between two rows are not rows --
## a compound's parts -- so a step count taken from row indices landed the shape
## short (or inside another compound's block) as soon as any of those existed.
static func reorder_shape(doc: AssetDocument, layer_id: int, seed_id: int, target_seed_id: int, before: bool) -> void:
	if seed_id == target_seed_id:
		return
	var has_seed := false
	var has_target := false
	for shape in TopologyQueries.layer_shapes(doc, layer_id):
		var sid := int(shape["seed_id"])
		has_seed = has_seed or sid == seed_id
		has_target = has_target or sid == target_seed_id
	if not has_seed or not has_target:
		return
	var seed_unit := _unit_face_set(doc, seed_id)
	var target_unit := _unit_face_set(doc, target_seed_id)
	var moving: Array[int] = []  # the dragged unit, back to front
	var rest: Array[int] = []  # every other face of the layer, back to front
	for fid in doc.faces.ids_in_layer(layer_id):
		if seed_unit.has(fid):
			moving.append(fid)
		else:
			rest.append(fid)
	# The face the unit lands directly behind; -1 = the very front of the layer.
	var anchor := -1
	if before:
		for fid in rest:
			if target_unit.has(fid):
				anchor = fid
				break
	else:
		var last := -1
		for i in rest.size():
			if target_unit.has(rest[i]):
				last = i
		if last != -1 and last + 1 < rest.size():
			anchor = rest[last + 1]
	for fid in moving:  # back to front, so each lands in front of the one before it
		if anchor == -1:
			doc.faces.bring_to_front(fid)
		else:
			doc.faces.place_behind(fid, anchor)


static func _unit_face_set(doc: AssetDocument, seed_id: int) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for fid in TopologyQueries.shape_component(doc, seed_id)["faces"]:
		out[int(fid)] = true
	return out


## Z-order ops on a selection (faces + edges) -- a face's boundary edges move with it, so a
## "shape" (face + its boundary outlines, per the standing shape definition) stays visually intact
## when reordered, even though FaceStore/EdgeStore keep independent orders. `touched` dedupes an
## edge that's both a selected face's boundary AND separately selected (e.g. Shape mode's
## connected_component already selects both).
static func bring_selection_to_front(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.bring_to_front, doc.edges.bring_to_front)


static func send_selection_to_back(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.send_to_back, doc.edges.send_to_back)


static func bring_selection_forward(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.bring_forward, doc.edges.bring_forward)


static func send_selection_backward(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int]) -> void:
	_reorder_selection(doc, face_ids, edge_ids, doc.faces.send_backward, doc.edges.send_backward)


static func _reorder_selection(doc: AssetDocument, face_ids: Array[int], edge_ids: Array[int],
		face_op: Callable, edge_op: Callable) -> void:
	var touched: Dictionary[int, bool] = {}
	for fid in face_ids:
		face_op.call(fid)
		for eid in TopologyQueries.boundary_edge_ids(doc, fid):
			if not touched.has(eid):
				edge_op.call(eid)
				touched[eid] = true
	for eid in edge_ids:
		if not touched.has(eid):
			edge_op.call(eid)
			touched[eid] = true


## Z-order ops on a whole LAYER, the Layer-mode counterpart to the bring/send_selection_* family
## above (which reorders faces/edges WITHIN their layer and so does nothing visible when a whole
## layer is selected -- everything in it moves together). Backs the Layer-mode canvas right-click
## menu; the Layers panel's own drag-reorder goes through the same LayerStore.reorder, which is
## already family-aware, so a top-level layer carries its sub-layer block along and a sub-layer
## stays inside its parent's block for free. Each returns whether the order actually changed (false
## when the layer is unknown or already at that end), so a caller can skip a pointless undo step.
##
## `reorder` erases before it inserts, so "one step" is index_of ± 1, not ± 2.
static func bring_layer_to_front(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, doc.layers.count())


static func send_layer_to_back(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, 0)


static func bring_layer_forward(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, doc.layers.index_of(layer_id) + 1)


static func send_layer_backward(doc: AssetDocument, layer_id: int) -> bool:
	return _reorder_layer(doc, layer_id, doc.layers.index_of(layer_id) - 1)


static func _reorder_layer(doc: AssetDocument, layer_id: int, to_index: int) -> bool:
	if not doc.layers.has(layer_id):
		return false
	var before := doc.layers.order()
	doc.layers.reorder(layer_id, to_index)
	return doc.layers.order() != before


## `fid`'s slot in TRUE paint order (layer by layer, then z-slot), back = smallest -- `doc.faces.ids()`
## is store order, not paint order across layers.
static func paint_rank(doc: AssetDocument, fid: int) -> Vector2i:
	var layer := doc.faces.get_face(fid).layer
	return Vector2i(doc.layers.order().find(layer), doc.faces.ids_in_layer(layer).find(fid))
