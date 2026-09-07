class_name SvgSelection
extends RefCounted
## What is selected in an SVG-model document: a set of SvgNode ids, plus (for node-level editing) a
## set of individual anchors within one node. Pure, no UI; emits `changed` so the canvas and the
## tree panel re-highlight, exactly like SelectionModel.
##
## A SIBLING of SelectionModel rather than a fourth Kind inside it. SelectionModel is read in
## hundreds of places as "vertices / edges / faces", and an SVG node is a different axis entirely --
## widening it would mean every one of those readers has to think about a kind that can never appear
## in a grid document. The two never coexist: a document is one kind or the other.
##
## Anchors are scoped to `anchor_node`, not stored per node. Dragging anchors across two different
## paths is not a thing (they have no shared geometry to move together, unlike grid vertices, which
## is the whole difference between the two models), so selecting an anchor in a second node replaces
## the first node's anchor selection rather than accumulating a set nothing can act on.

signal changed

var _nodes: Dictionary[int, bool] = {}
## The node whose anchors `_anchors` refers to, or -1 for none.
var anchor_node: int = -1
## Indices into `anchor_node`'s flattened anchor list -- see `anchor_key`/`anchor_index`.
var _anchors: Dictionary[int, bool] = {}


# --- Nodes ---------------------------------------------------------------------------------------

func has(id: int) -> bool:
	return _nodes.has(id)


func add(id: int) -> void:
	_nodes[id] = true
	changed.emit()


func remove(id: int) -> void:
	_nodes.erase(id)
	changed.emit()


func toggle(id: int) -> void:
	if _nodes.has(id):
		_nodes.erase(id)
	else:
		_nodes[id] = true
	changed.emit()


## Replaces the whole selection with one node (a plain click). Also drops any anchor selection --
## picking a different node cannot leave anchors of the previous one armed.
func select_only(id: int) -> void:
	_nodes.clear()
	_clear_anchors()
	_nodes[id] = true
	changed.emit()


## Replaces the whole selection with several nodes at once (a marquee, or a tree-panel range click).
func select_many(ids: PackedInt32Array) -> void:
	_nodes.clear()
	_clear_anchors()
	for id in ids:
		_nodes[id] = true
	changed.emit()


func ids() -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in _nodes:
		out.append(id)
	return out


func is_empty() -> bool:
	return _nodes.is_empty()


func count() -> int:
	return _nodes.size()


func clear() -> void:
	_nodes.clear()
	_clear_anchors()
	changed.emit()


## Drops ids the tree no longer has -- called after a delete or an undo, the same filtering
## EditorShell already does for the grid selection when restoring a history entry.
func retain_existing(tree: SvgTree) -> void:
	var dropped := false
	for id: int in _nodes.keys():
		if tree == null or not tree.has(id):
			_nodes.erase(id)
			dropped = true
	if anchor_node != -1 and (tree == null or not tree.has(anchor_node)):
		_clear_anchors()
		dropped = true
	if dropped:
		changed.emit()


# --- Anchors -------------------------------------------------------------------------------------

## One anchor's stable key within its node: subpath index and anchor index packed together, so a
## node with several subpaths needs no nested structure. Packed rather than a Vector2i because the
## set is a Dictionary[int, bool] like every other selection bucket here.
static func anchor_key(subpath: int, anchor: int) -> int:
	return subpath * ANCHORS_PER_SUBPATH + anchor


static func anchor_subpath(key: int) -> int:
	return key / ANCHORS_PER_SUBPATH


static func anchor_index(key: int) -> int:
	return key % ANCHORS_PER_SUBPATH


## Cap on anchors per subpath for the packing above. Far beyond anything hand-authored or emitted by
## a real tool; a path that exceeded it would simply mis-key an anchor selection, never corrupt
## geometry.
const ANCHORS_PER_SUBPATH := 100000


func has_anchor(node_id: int, key: int) -> bool:
	return anchor_node == node_id and _anchors.has(key)


func anchor_keys() -> PackedInt32Array:
	var out := PackedInt32Array()
	for key in _anchors:
		out.append(key)
	return out


func anchor_count() -> int:
	return _anchors.size()


## Selects one anchor, replacing whatever was selected before -- including switching which node owns
## the anchor selection.
func select_anchor_only(node_id: int, key: int) -> void:
	anchor_node = node_id
	_anchors.clear()
	_anchors[key] = true
	changed.emit()


## Shift-click on an anchor. Switching nodes still replaces rather than accumulating, since two
## nodes' anchors have nothing that could move them together.
func toggle_anchor(node_id: int, key: int) -> void:
	if anchor_node != node_id:
		select_anchor_only(node_id, key)
		return
	if _anchors.has(key):
		_anchors.erase(key)
	else:
		_anchors[key] = true
	changed.emit()


func clear_anchors() -> void:
	if anchor_node == -1 and _anchors.is_empty():
		return
	_clear_anchors()
	changed.emit()


func _clear_anchors() -> void:
	anchor_node = -1
	_anchors.clear()
